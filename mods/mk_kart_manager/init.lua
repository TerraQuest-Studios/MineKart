-- d240z does not export its paint module, so load it for the textures
local paint = dofile(core.get_modpath("d240z") .. "/paint.lua")

-- d240z paint names, black is the original paint
local colors = {
    "black", "white", "light_grey", "grey", "dark_grey", "red", "orange", "yellow", "lime",
    "green", "dark_green", "cyan", "light_blue", "blue", "violet", "magenta", "pink", "brown",
}

-- players from before the kart was replaced still have the old item
core.register_alias("kartcar:kart", "d240z:car")

local car_textures = core.registered_entities["d240z:body"].initial_properties.textures
local place_car = core.registered_items["d240z:car"].on_place

core.override_item("d240z:car", {
    on_place = function(itemstack, placer, pointed_thing)
        if placer and placer:is_player() then
            local color = colors[placer:get_meta():get_int("cart_color")+1]
            itemstack:get_meta():set_string("paint", paint.normalize(color) or "")
        end
        place_car(itemstack, placer, pointed_thing)

        --players always keep their car item
        return ItemStack("d240z:car")
    end
})

-- As players keep their car item, picking up a car must not give them another one.
-- d240z only checks for an identical item, which a painted car never matches, and
-- drops what does not fit in the inventory.
local car_entity = core.registered_entities["d240z:car"]
local punch_car = car_entity.on_punch

function car_entity:on_punch(puncher, ...)
    self.puncher_has_car = puncher and puncher:is_player()
        and puncher:get_inventory():contains_item("main", "d240z:car")
    return punch_car(self, puncher, ...)
end

-- The paint is set when placing the car, so the item does not need to keep it
function car_entity:get_item()
    return ItemStack(self.puncher_has_car and "" or "d240z:car")
end

local function generate_formspec(player)
    local cv = player:get_meta():get_int("inv_cart_color")+1
    --if cv > #colors then
        --cv = 1
        --player:get_meta():set_int("inv_cart_color", 0)
    --end

    local display_color = colors[cv]
    if display_color:find("_") then
        local split = string.split(display_color, "_")
        display_color = table.concat(split, " ")
    end

    local kt = table.copy(car_textures)
    kt[1] = paint.get_texture(paint.normalize(colors[cv]))
    for index, texture in ipairs(kt) do
        kt[index] = core.formspec_escape(texture)
    end

    local tr180 = "^[transformR180"
    local formspec = {
        "formspec_version[4]",
        "size[28,15]",
        "no_prepend[]",
        "bgcolor[black;neither]",
        --panel one
        "background[0,0;7,15;[combine:1x1^\\[noalpha\\^[colorize:#00000070;false]",
        "image_button[0.5,1;0.3,0.3;mk_next.png"..tr180..";"..cv.."_cln;;true;false;mk_next_hover.png"..tr180.."]",
        "style_type[label;font_size=20]",
        "label[1.5,1.15;"..display_color.."]",
        "image_button[3.5,1;0.3,0.3;mk_next.png;"..cv.."_crn;;true;false;mk_next_hover.png]",
        "box[4.5,0.9;2,0.5;#808080]",
        "style_type[button;border=false]",
        "button[4.5,0.9;2,0.5;Apply;Apply]",
        --middle
        "background[7,0;14,15;[combine:1x1^\\[noalpha\\^[colorize:#00000010;false]",
        "model[8.5,1.5;10,10;test;d240z.glb;"..table.concat(kt, ",")..";-45,135;false;false;1,1]",
        --panel two
        "background[21,0;7,15;[combine:1x1^\\[noalpha\\^[colorize:#00000070;false]",
    }

    return formspec
end

core.register_on_joinplayer(function(player)
    local formspec = generate_formspec(player)
    player:set_inventory_formspec(table.concat(formspec, ""))
end)

core.register_on_player_receive_fields(function(player, formname, fields)
    if formname ~= "" then return end

    for key in pairs(fields) do
        if key:find("cln") then
            local split = key:split("_")
            local index = tonumber(split[1])
            if index == 1 then
                index = #colors
            else
                index = index-1
            end
            player:get_meta():set_int("inv_cart_color", index-1)
            local formspec = generate_formspec(player)
            core.show_formspec(player:get_player_name(), "", table.concat(formspec, ""))
        elseif key:find("crn") then
            local split = key:split("_")
            local index = tonumber(split[1])
            if index == #colors then
                index = 1
            else
                index = index+1
            end
            player:get_meta():set_int("inv_cart_color", index-1)
            local formspec = generate_formspec(player)
            core.show_formspec(player:get_player_name(), "", table.concat(formspec, ""))
        elseif key == "Apply" then
            player:get_meta():set_int("cart_color", player:get_meta():get_int("inv_cart_color"))
        end
    end

    --yay, packet spam
    --however as formspecs are strings, need to update as cart changes
    local formspec = generate_formspec(player)
    player:set_inventory_formspec(table.concat(formspec, ""))
end)