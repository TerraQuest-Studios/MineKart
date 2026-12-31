-- A black screen when joining: the logo fades in, then the credit below it. Both fade out,
-- and then the black does, which shows the track and lets the crowd be heard.
-- Players cannot move or use cars until then, and start in a car on the grid.

-- When things happen, in seconds
local LOGO_IN = 0.5
local CREDIT_IN = 2.3
local ALL_OUT = 5.3
local BLACK_OUT = 6.5 -- or later, if there is no track yet
local FADE = 1.2 -- how long every fade takes

local MAX_STEP = 0.2 -- making the track can take a moment, which must not skip a fade
local OPACITY_STEP = 8 -- the client keeps a texture for every opacity, so limit how many there are

-- The size of the screen in pixels of the logo, which are always a whole number of real pixels
local SCREEN_W, SCREEN_H = 130, 130

-- y: of the center, in pixels of the logo from the center of the screen
local images = {
    {texture = "mk_intro_flags.png", y = -17, scale = 1, fade_in = LOGO_IN},
    {texture = "mk_intro_title.png", y = 21, scale = 1, fade_in = LOGO_IN},
    {texture = "mk_intro_credit.png", y = 38, scale = 0.7, fade_in = CREDIT_IN},
}

local intros = {} -- player name -> state

-- Returns how far a fade that starts at the given time is, from 0 to 1
local function get_progress(time, start)
    return math.max(0, math.min(1, (time - start) / FADE))
end

local function with_opacity(texture, opacity)
    opacity = math.min(255, math.floor(opacity * 255 / OPACITY_STEP + 0.5) * OPACITY_STEP)
    return texture .. "^[opacity:" .. opacity
end

-- hud_change sends a packet every time, so only use it for changes
local function change(player, element, stat, value)
    if element[stat] ~= value then
        element[stat] = value
        player:hud_change(element.id, stat, value)
    end
end

-- The window can change its size at any time
local function update_size(player, intro)
    local window = core.get_player_window_information(player:get_player_name())
    local pixel, hud_scaling = 4, 1
    if window and window.size.x > 0 and window.real_hud_scaling > 0 then
        pixel = math.max(1, math.floor(math.min(window.size.x / SCREEN_W, window.size.y / SCREEN_H)))
        hud_scaling = window.real_hud_scaling
    end
    if intro.pixel == pixel and intro.hud_scaling == hud_scaling then return end
    intro.pixel, intro.hud_scaling = pixel, hud_scaling

    for index, image in ipairs(images) do
        local scale = math.max(1, math.floor(pixel * image.scale)) / hud_scaling
        local id = intro.images[index].id
        player:hud_change(id, "scale", {x = scale, y = scale})
        player:hud_change(id, "offset", {x = 0, y = image.y * pixel / hud_scaling})
    end
end

local function update(player, intro, dtime)
    local time = intro.time + math.min(dtime, MAX_STEP)
    if not mk_track_manager.is_ready() then
        time = math.min(time, BLACK_OUT)
    end
    intro.time = time

    update_size(player, intro)
    for index, image in ipairs(images) do
        local opacity = get_progress(time, image.fade_in) - get_progress(time, ALL_OUT)
        change(player, intro.images[index], "text", with_opacity(image.texture, opacity))
    end
    change(player, intro.black, "text", with_opacity("[fill:1x1:#000000", 1 - get_progress(time, BLACK_OUT)))

    -- The time stays at BLACK_OUT until there is a track
    if time > BLACK_OUT and not intro.has_crowd then
        intro.has_crowd = true
        mk_crowd.set_muted(player, false)
        mk_track_manager.move_to_grid(player)
    end

    if time >= BLACK_OUT + FADE then
        player:hud_remove(intro.black.id)
        for _, element in ipairs(intro.images) do
            player:hud_remove(element.id)
        end
        player:hud_set_flags({chat = intro.chat})
        player:set_physics_override({speed = intro.speed, jump = intro.jump})
        intros[player:get_player_name()] = nil
    end
end

core.register_on_joinplayer(function(player)
    local physics = player:get_physics_override()
    local intro = {
        time = 0,
        chat = player:hud_get_flags().chat,
        speed = physics.speed,
        jump = physics.jump,
        images = {},
    }
    intro.black = {id = player:hud_add({
        type = "image",
        position = {x = 0.5, y = 0.5},
        scale = {x = -101, y = -101},
        text = "[fill:1x1:#000000",
        z_index = 1000,
    })}
    for index, image in ipairs(images) do
        intro.images[index] = {id = player:hud_add({
            type = "image",
            position = {x = 0.5, y = 0.5},
            scale = {x = 1, y = 1},
            text = with_opacity(image.texture, 0),
            z_index = 1001,
        })}
    end
    -- The chat is the only thing that is drawn above the black
    player:hud_set_flags({chat = false})
    player:set_physics_override({speed = 0, jump = 0})
    mk_crowd.set_muted(player, true)
    intros[player:get_player_name()] = intro
end)

core.register_on_leaveplayer(function(player)
    intros[player:get_player_name()] = nil
end)

core.register_globalstep(function(dtime)
    for name, intro in pairs(intros) do
        local player = core.get_player_by_name(name)
        if player then
            update(player, intro, dtime)
        end
    end
end)

-- Driving is not affected by the physics of the player, so keep them out of cars as well
local function is_in_intro(player)
    local intro = player and player:is_player() and intros[player:get_player_name()]
    return intro and not intro.has_crowd
end

local place_car = core.registered_items["d240z:car"].on_place

core.override_item("d240z:car", {
    on_place = function(itemstack, placer, pointed_thing)
        if is_in_intro(placer) then return itemstack end
        return place_car(itemstack, placer, pointed_thing)
    end,
})

local car_entity = core.registered_entities["d240z:car"]
local rightclick_car = car_entity.on_rightclick

function car_entity:on_rightclick(clicker, ...)
    if is_in_intro(clicker) then return end
    return rightclick_car(self, clicker, ...)
end
