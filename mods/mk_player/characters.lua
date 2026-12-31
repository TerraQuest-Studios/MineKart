local DEFAULT = "crash_test_dummy"

-- Frames of mk_character.glb, in seconds
local ANIMATIONS = {
    stand = {x = 0, y = 1.3333},
    walk = {x = 2, y = 2.6667},
    sit = {x = 4, y = 4.1667},
    drive = {x = 5, y = 5.1667},
}

mk_player = {
    model = "mk_character.glb",
    animations = ANIMATIONS,
    -- In the order they are shown in the inventory
    characters = {
        {name = DEFAULT, description = "Crash test dummy"},
        {name = "red_robot", description = "Red robot"},
        {name = "purple_robot", description = "Purple robot"},
        {name = "businessman", description = "Businessman"},
        {name = "cowboy", description = "Cowboy"},
        {name = "gamer", description = "Gamer"},
        {name = "geisha", description = "Geisha"},
        {name = "man_in_red", description = "Man in red"},
        {name = "ninja", description = "Ninja"},
        {name = "orc", description = "Orc"},
        {name = "pirate", description = "Pirate"},
        {name = "police_officer", description = "Police officer"},
        {name = "professor", description = "Professor"},
        {name = "shirtless_man", description = "Shirtless man"},
        {name = "soldier", description = "Soldier"},
        {name = "student", description = "Student"},
        {name = "woman_in_purple", description = "Woman in purple"},
        {name = "zombie", description = "Zombie"},
    },
}

local indexes = {}
for index, character in ipairs(mk_player.characters) do
    character.texture = "mk_character_" .. character.name .. ".png"
    indexes[character.name] = index
end

-- Returns the index in mk_player.characters of the character with that name, or
-- of the default one if there is none
function mk_player.get_index(name)
    return indexes[name] or indexes[DEFAULT]
end

-- Returns the definition of the character the player uses
function mk_player.get_character(player)
    return mk_player.characters[mk_player.get_index(player:get_meta():get_string("character"))]
end

-- Returns whether there is a character with that name
function mk_player.set_character(player, name)
    if not indexes[name] then
        return false
    end
    player:get_meta():set_string("character", name)
    player:set_properties({textures = {mk_player.get_character(player).texture}})
    return true
end

local current_animations = {} -- player name -> key in ANIMATIONS

local function get_animation(player)
    local parent = player:get_attach()
    if parent then
        local entity = parent:get_luaentity()
        local car = entity and entity.name == "d240z:seat" and entity.car
        -- the first seat is the driver's
        return car and car:find_seat(player:get_player_name()) == 1 and "drive" or "sit"
    end
    local controls = player:get_player_control()
    if controls.up or controls.down or controls.left or controls.right then
        return "walk"
    end
    return "stand"
end

local function update_animation(player)
    local name = player:get_player_name()
    local animation = get_animation(player)
    if current_animations[name] ~= animation then
        current_animations[name] = animation
        -- frames of glTF models are seconds, so the speed is 1
        player:set_animation(ANIMATIONS[animation], 1, 0.1, true)
    end
end

core.register_on_joinplayer(function(player)
    player:set_properties({
        visual = "mesh",
        mesh = mk_player.model,
        textures = {mk_player.get_character(player).texture},
        visual_size = vector.new(1, 1, 1),
    })
    update_animation(player)
end)

core.register_on_leaveplayer(function(player)
    current_animations[player:get_player_name()] = nil
end)

core.register_globalstep(function()
    for _, player in ipairs(core.get_connected_players()) do
        update_animation(player)
    end
end)
