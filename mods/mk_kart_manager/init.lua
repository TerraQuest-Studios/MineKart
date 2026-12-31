mk_kart_manager = {}

dofile(core.get_modpath("mk_kart_manager") .. "/slopes.lua")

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

-- Cars belong to the track they were made on. Those in parts of the map that are not
-- active cannot be removed with it, so they are once they get loaded.
local storage = core.get_mod_storage()

local get_car_staticdata = car_entity.get_staticdata
function car_entity:get_staticdata()
    local data = core.deserialize(get_car_staticdata(self), true) or {}
    data.track = self.track
    return core.serialize(data)
end

local activate_car = car_entity.on_activate
function car_entity:on_activate(staticdata, ...)
    activate_car(self, staticdata, ...)
    local track = storage:get_int("track")
    if staticdata and staticdata ~= "" then
        local data = core.deserialize(staticdata, true) or {}
        if data.track ~= track then
            self.object:remove()
            return
        end
    end
    self.track = track
end

-- Removes every car, for a new track
function mk_kart_manager.remove_cars()
    storage:set_int("track", storage:get_int("track") + 1)
    local cars = {}
    for _, entity in pairs(core.luaentities) do
        if entity.name == "d240z:car" then
            table.insert(cars, entity)
        end
    end
    for _, car in ipairs(cars) do
        for _, occupant in pairs(table.copy(car.seats)) do
            local player = core.get_player_by_name(occupant.name)
            if player then
                player:set_detach()
            end
        end
        car.object:remove()
    end
end

-- Places a car for every position, all in different colors
function mk_kart_manager.add_cars(positions, yaw)
    local unused = table.copy(colors)
    for _, pos in ipairs(positions) do
        local color = table.remove(unused, math.random(#unused))
        local object = core.add_entity(pos, "d240z:car")
        if object then
            object:set_yaw(yaw)
            object:get_luaentity():set_paint(paint.normalize(color))
        end
    end
end

-- Returns the car at a position if nobody is in it
local function get_empty_car(pos)
    for _, object in ipairs(core.get_objects_inside_radius(pos, 1.5)) do
        local entity = object:get_luaentity()
        if entity and entity.name == "d240z:car" and not next(entity.seats) then
            return entity
        end
    end
end

-- Puts the player into the first empty car at one of the positions, which gets their
-- color, and starts it. Returns whether they are in a car now.
function mk_kart_manager.enter_car(player, positions)
    local cars = {}
    for _, pos in ipairs(positions) do
        cars[#cars + 1] = get_empty_car(pos)
    end
    local car = cars[1]
    if not car or player:get_attach() then
        return false
    end
    car:on_rightclick(player)
    if not player:get_attach() then
        return false -- something keeps them out of cars, like the intro
    end

    local old_paint = car.paint
    local new_paint = paint.normalize(colors[player:get_meta():get_int("cart_color") + 1])
    for _, other in ipairs(cars) do
        if other ~= car and other.paint == new_paint then
            other:set_paint(old_paint) -- so that all colors stay different
        end
    end
    car:set_paint(new_paint)
    car:set_engine(true) -- otherwise it only starts once they drive
    return true
end

-- The inventory: a preview on the left, and a tile for every choice on the right.
-- Clicking a tile applies it right away.
local TILE = 1.35
local TILE_DISTANCE = 1.5
local TILES_PER_ROW = 6
local TILES_X = 14.6

local esc = core.formspec_escape

local function get_color_description(color)
    local name = paint.normalize(color)
    return name and paint.get_description(name) or "Black"
end

-- Adds a grid of buttons to the formspec. tiles: list of {name, texture, description}
local function add_tiles(formspec, y, tiles, selected)
    for index, tile in ipairs(tiles) do
        local tile_x = TILES_X + (index - 1) % TILES_PER_ROW * TILE_DISTANCE
        local tile_y = y + math.floor((index - 1) / TILES_PER_ROW) * TILE_DISTANCE
        local border = index == selected and 0.1 or 0.03
        local texture = esc(tile.texture)
        table.insert_all(formspec, {
            ("box[%f,%f;%f,%f;%s]"):format(tile_x - border, tile_y - border,
                TILE + 2 * border, TILE + 2 * border, index == selected and "#ffc233ff" or "#ffffff40"),
            ("style[%s;border=false;fgimg_hovered=%s]"):format(tile.name, texture .. esc("^[brighten")),
            ("image_button[%f,%f;%f,%f;%s;%s;]"):format(tile_x, tile_y, TILE, TILE, texture, tile.name),
            ("tooltip[%s;%s]"):format(tile.name, esc(tile.description)),
        })
    end
end

local color_tiles = {}
for index, color in ipairs(colors) do
    color_tiles[index] = {
        name = "color_" .. index,
        -- the part of the texture that has the paint
        texture = paint.get_texture(paint.normalize(color)) .. "^[sheet:4x4:3,3",
        description = get_color_description(color),
    }
end

local character_tiles = {}
for index, character in ipairs(mk_player.characters) do
    character_tiles[index] = {
        name = "character_" .. index,
        texture = character.texture .. "^[sheet:8x8:1,1", -- the face
        description = character.description,
    }
end

local function generate_formspec(player)
    local color = player:get_meta():get_int("cart_color") + 1
    local character = mk_player.get_character(player)

    local textures = table.copy(car_textures)
    textures[1] = paint.get_texture(paint.normalize(colors[color]))
    table.insert(textures, character.texture) -- the driver
    for index, texture in ipairs(textures) do
        textures[index] = esc(texture)
    end

    local formspec = {
        "formspec_version[6]",
        "size[24,13.6]",
        "no_prepend[]",
        "bgcolor[#16181df8]",
        --preview
        "box[0,0;13.8,13.6;#6b7688]",
        "model[0,0;13.8,13.6;car;mk_car_preview.glb;", table.concat(textures, ","), ";-20,165;false;true;1,1]",
        --choices
        --the files in fonts/ replace the regular and bold fonts of the whole game with Kenney Future
        "style_type[label;font=bold;font_size=*1.4]",
        "label[", TILES_X, ",0.9;Car color]",
        "label[", TILES_X, ",7.5;Driver]",
        "style_type[label;font=bold;font_size=*0.85;textcolor=#b8c0cc]",
        "label[", TILES_X, ",1.5;", esc(color_tiles[color].description), " - for your next car]",
        "label[", TILES_X, ",8.1;", esc(character.description), "]",
    }
    add_tiles(formspec, 2, color_tiles, color)
    add_tiles(formspec, 8.6, character_tiles, mk_player.get_index(character.name))

    return table.concat(formspec)
end

core.register_on_joinplayer(function(player)
    player:set_inventory_formspec(generate_formspec(player))
end)

core.register_on_player_receive_fields(function(player, formname, fields)
    if formname ~= "" then return end

    for index in ipairs(colors) do
        if fields["color_" .. index] then
            player:get_meta():set_int("cart_color", index - 1)
        end
    end
    for index, character in ipairs(mk_player.characters) do
        if fields["character_" .. index] then
            mk_player.set_character(player, character.name)
        end
    end

    -- this also updates the inventory while it is open
    if not fields.quit then
        player:set_inventory_formspec(generate_formspec(player))
    end
end)
