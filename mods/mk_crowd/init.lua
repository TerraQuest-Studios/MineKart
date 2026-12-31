-- Fills grand stands with spectators, and plays cheering to the players close to them.
--
-- The spectators are not saved in the map. Seats remember who sits there, and the entity
-- is put back whenever the map around the seat becomes active.

mk_crowd = {}

local FULLNESS = 0.75 -- part of the seats that is taken
local STANDING = 0.35 -- part of the spectators who stand up
local ARMS_UP = 0.6 -- part of those who also have their arms in the air
local ARMS_APART = 25 -- degrees, so the arms do not hide the face

local HEAR_DISTANCE = 40 -- from the middle of a stand
local STOP_DISTANCE = 48 -- further away, so it does not start and stop all the time
local GAIN = 0.8
local FADE_TIME = 1.5
local LOOP_LENGTH = 12 -- seconds in mk_crowd_cheer.ogg

local INTERVAL = 0.5

-- Both stands have the same steps. Positions are relative to the cell (0, 0, 0) of the
-- piece, and the front is at -z. Every other step is a row, the others are for the feet.
local SEATS_PER_ROW = 8
local FIRST_X, LAST_X = 0.6, 8.4
local ROWS = {
    {y = 2.56, z = 0.95},
    {y = 3.72, z = 2.24},
    {y = 4.88, z = 3.52},
    {y = 6.04, z = 4.81},
}
local MIDDLE = {x = 4.5, y = 4, z = 3}

local STAND_NAMES = {grand_stand = true, grand_stand_covered = true}

local rotate = mk_racing_kit.rotate

local stands = {} -- list of {pos, middle, seats}

--------------
--spectators--
--------------

core.register_entity("mk_crowd:spectator", {
    initial_properties = {
        visual = "mesh",
        mesh = mk_player.model,
        textures = {mk_player.characters[1].texture},
        physical = false,
        pointable = false,
        static_save = false,
    },
    on_activate = function(self)
        self.object:set_armor_groups({immortal = 1})
    end,
    on_deactivate = function(self)
        if self.seat then
            self.seat.object = nil
        end
    end,
})

local function add_spectator(seat)
    local object = core.add_entity(seat.pos, "mk_crowd:spectator")
    if not object then return end
    object:get_luaentity().seat = seat
    seat.object = object
    object:set_yaw(seat.yaw)
    object:set_properties({textures = {seat.texture}})
    object:set_animation(mk_player.animations[seat.animation], seat.speed, 0, true)
    if seat.arms_up then
        for bone, side in pairs({["arm-left"] = -1, ["arm-right"] = 1}) do
            object:set_bone_override(bone, {
                rotation = {
                    vec = vector.new(math.rad(seat.arms_up), 0, side * math.rad(ARMS_APART)),
                    absolute = true,
                },
            })
        end
    end
end

local function update_spectators()
    for _, stand in ipairs(stands) do
        for _, seat in ipairs(stand.seats) do
            if not seat.object and core.compare_block_status(seat.pos, "active") then
                add_spectator(seat)
            end
        end
    end
end

local function remove_spectators(stand)
    for _, seat in ipairs(stand.seats) do
        if seat.object then
            seat.object:remove()
        end
    end
end

---------
--sound--
---------

local sounds = {} -- player name -> stand -> handle, no entry for muted players

local function update_sounds(player)
    local pos = player:get_pos()
    local playing = sounds[player:get_player_name()]
    if not playing then return end
    for _, stand in ipairs(stands) do
        local distance = vector.distance(pos, stand.middle)
        if not playing[stand] and distance < HEAR_DISTANCE then
            playing[stand] = core.sound_play("mk_crowd_cheer", {
                to_player = player:get_player_name(),
                pos = stand.middle,
                gain = GAIN,
                fade = GAIN / FADE_TIME,
                loop = true,
                -- stands next to each other must not cheer in unison
                start_time = math.random() * LOOP_LENGTH,
                pitch = 0.95 + math.random() * 0.1,
            })
        elseif playing[stand] and distance > STOP_DISTANCE then
            core.sound_fade(playing[stand], GAIN / FADE_TIME, 0)
            playing[stand] = nil
        end
    end
end

local function stop_sounds(stand)
    for _, playing in pairs(sounds) do
        if playing[stand] then
            core.sound_fade(playing[stand], GAIN / FADE_TIME, 0)
            playing[stand] = nil
        end
    end
end

-- Muted players hear no cheering. When unmuted, it fades in right away.
function mk_crowd.set_muted(player, is_muted)
    local name = player:get_player_name()
    if is_muted then
        for _, handle in pairs(sounds[name] or {}) do
            core.sound_fade(handle, GAIN / FADE_TIME, 0)
        end
        sounds[name] = nil
    elseif not sounds[name] then
        sounds[name] = {}
        update_sounds(player)
    end
end

core.register_on_joinplayer(function(player)
    sounds[player:get_player_name()] = {}
end)

core.register_on_leaveplayer(function(player)
    sounds[player:get_player_name()] = nil
end)

local timer = 0
core.register_globalstep(function(dtime)
    timer = timer + dtime
    if timer < INTERVAL then return end
    timer = 0
    update_spectators()
    for _, player in ipairs(core.get_connected_players()) do
        update_sounds(player)
    end
end)

----------
--stands--
----------

local function remove_stand(index)
    local stand = table.remove(stands, index)
    remove_spectators(stand)
    stop_sounds(stand)
end

function mk_crowd.clear()
    for index = #stands, 1, -1 do
        remove_stand(index)
    end
end

function mk_crowd.is_stand(name)
    return STAND_NAMES[name] == true
end

-- Fills a stand. pos, rot: as for mk_racing_kit.write_piece
-- random: works like math.random
function mk_crowd.add_stand(pos, rot, random)
    local function to_world(x, y, z)
        local rx, rz = rotate(x, z, rot)
        return vector.offset(pos, rx, y, rz)
    end

    local seats = {}
    for _, row in ipairs(ROWS) do
        for i = 0, SEATS_PER_ROW - 1 do
            local x = FIRST_X + (LAST_X - FIRST_X) * i / (SEATS_PER_ROW - 1)
            table.insert(seats, {
                pos = to_world(x, row.y, row.z),
                yaw = (math.pi - rot * math.pi / 2) % (2 * math.pi),
            })
        end
    end
    for _ = 1, math.floor(#seats * (1 - FULLNESS) + 0.5) do
        table.remove(seats, random(1, #seats))
    end
    for _, seat in ipairs(seats) do
        local is_standing = random() < STANDING
        seat.texture = mk_player.characters[random(1, #mk_player.characters)].texture
        seat.animation = is_standing and "stand" or "sit"
        seat.speed = 0.7 + random() * 0.8 -- so they do not move in unison
        seat.arms_up = is_standing and random() < ARMS_UP and random(140, 175) or nil
    end
    table.insert(stands, {
        pos = pos,
        middle = to_world(MIDDLE.x, MIDDLE.y, MIDDLE.z),
        seats = seats,
    })
end

-- The spectators leave with their stand
core.register_on_dignode(function(pos, oldnode)
    if not STAND_NAMES[oldnode.name:gsub("^mk_racing_kit:", "")] then return end
    for index, stand in ipairs(stands) do
        if vector.equals(stand.pos, pos) then
            return remove_stand(index)
        end
    end
end)
