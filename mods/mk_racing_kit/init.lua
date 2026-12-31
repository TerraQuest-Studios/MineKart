-- Every piece of the kit is a mesh node, the anchor, that shows the whole model. As nodes
-- only collide close to themselves, the space around it is filled with invisible nodes.
--
-- Positions: a piece is put somewhere by the node where its cell (0, 0, 0) goes and a
-- rotation of 0-3, which is the same as facedir. Cells are those in pieces.lua.

mk_racing_kit = {}

local modpath = core.get_modpath("mk_racing_kit")
local pieces = dofile(modpath .. "/pieces.lua")
mk_racing_kit.pieces = pieces

local STEPS = 4 -- parts of a shape, along z
local FULL = "gggg"

-- Rotates a horizontal offset. 1 turns forward (+z) to the right (+x)
local function rotate(x, z, rot)
    if rot == 1 then
        return z, -x
    elseif rot == 2 then
        return -x, -z
    elseif rot == 3 then
        return -z, x
    end
    return x, z
end
mk_racing_kit.rotate = rotate

--------------------
--collision shapes--
--------------------

-- A shape is the heights of its steps in 1/16 node, one character each (g is 16)
local function get_heights(shape)
    local heights = {}
    for i = 1, STEPS do
        heights[i] = tonumber(shape:sub(i, i), 17) / 16
    end
    return heights
end

local function get_node_box(shape)
    local heights = get_heights(shape)
    local fixed = {}
    local first = 1
    for i = 1, STEPS do
        if heights[i + 1] ~= heights[i] then
            if heights[i] > 0 then
                table.insert(fixed, {
                    -0.5, -0.5, (first - 1) / STEPS - 0.5,
                    0.5, heights[i] - 0.5, i / STEPS - 0.5,
                })
            end
            first = i + 1
        end
    end
    return {type = "fixed", fixed = fixed}
end

local function register_shape(shape)
    local name = "mk_racing_kit:shape_" .. shape
    if core.registered_nodes[name] then return end
    local is_guard = shape == "guard"
    core.register_node(name, {
        description = "racing kit collision",
        drawtype = "airlike",
        paramtype = "light",
        paramtype2 = "facedir",
        sunlight_propagates = true,
        pointable = not is_guard,
        collision_box = get_node_box(is_guard and FULL or shape),
        selection_box = get_node_box(is_guard and FULL or shape),
        drop = "",
        groups = {not_in_creative_inventory = 1, mk_racing_shape = 1},
        _mk_heights = not is_guard and get_heights(shape) or nil,
    })
end

-- Calls func(x, y, z, shape) for every cell of a piece, relative to its cell (0, 0, 0)
local function for_each_cell(piece, rot, func)
    for _, box in ipairs(piece.cells or {}) do
        for z = box[3], box[6] do
            for x = box[1], box[4] do
                local rx, rz = rotate(x, z, rot)
                for y = box[2], box[5] do
                    func(rx, y, rz, box[7])
                end
            end
        end
    end
end

local function get_anchor_shape(piece)
    local shape
    for_each_cell(piece, 0, function(x, y, z, cell_shape)
        if x == piece.anchor[1] and y == piece.anchor[2] and z == piece.anchor[3] then
            shape = cell_shape
        end
    end)
    return shape
end

----------
--pieces--
----------

-- Puts a piece in a map. pos: where its cell (0, 0, 0) goes
-- get_node(x, y, z): returns the name of a node
-- set_node(x, y, z, name, param2)
-- Returns whether there was room for the anchor.
function mk_racing_kit.write_piece(name, pos, rot, get_node, set_node)
    local piece = pieces[name]
    local ax, az = rotate(piece.anchor[1], piece.anchor[3], rot)
    ax, az = pos.x + ax, pos.z + az
    local ay = pos.y + piece.anchor[2]
    local old = get_node(ax, ay, az)
    if old ~= "air" and core.get_item_group(old, "mk_racing_shape") == 0 then
        return false
    end
    set_node(ax, ay, az, "mk_racing_kit:" .. name, rot)
    for_each_cell(piece, rot, function(x, y, z, shape)
        x, y, z = pos.x + x, pos.y + y, pos.z + z
        if get_node(x, y, z) == "air" then
            set_node(x, y, z, "mk_racing_kit:shape_" .. shape, rot)
        end
    end)
    return true
end

-- Where the cell (0, 0, 0) of a piece is
local function get_origin(piece, anchor_pos, rot)
    local ax, az = rotate(piece.anchor[1], piece.anchor[3], rot)
    return vector.offset(anchor_pos, -ax, -piece.anchor[2], -az)
end

local function get_map_node(x, y, z)
    return core.get_node(vector.new(x, y, z)).name
end

local function set_map_node(x, y, z, name, param2)
    core.set_node(vector.new(x, y, z), {name = name, param2 = param2})
end

-- When placed by hand, the piece stands on the ground that was pointed at
local function place(itemstack, placer, pointed_thing)
    if pointed_thing.type ~= "node" then return itemstack end
    local name = itemstack:get_name():gsub("^mk_racing_kit:", "")
    local pos = pointed_thing.above
    if placer and placer:is_player() and core.is_protected(pos, placer:get_player_name()) then
        return itemstack
    end
    local rot = placer and core.dir_to_facedir(placer:get_look_dir()) or 0
    if mk_racing_kit.write_piece(name, pos, rot, get_map_node, set_map_node)
            and not (placer and core.is_creative_enabled(placer:get_player_name())) then
        itemstack:take_item()
    end
    return itemstack
end

local function after_dig(pos, oldnode)
    local piece = pieces[oldnode.name:gsub("^mk_racing_kit:", "")]
    local rot = oldnode.param2 % 4
    local origin = get_origin(piece, pos, rot)
    for_each_cell(piece, rot, function(x, y, z, shape)
        local cell = vector.offset(origin, x, y, z)
        local node = core.get_node(cell)
        if node.name == "mk_racing_kit:shape_" .. shape and node.param2 == rot then
            core.remove_node(cell)
        end
    end)
end

for name, piece in pairs(pieces) do
    for _, box in ipairs(piece.cells or {}) do
        register_shape(box[7])
    end
    local shape = get_anchor_shape(piece)
    local is_guard = shape == "guard"
    -- Flags and fences have a back side in the same place as the front, which flickers
    -- if both are drawn. By default mesh nodes do that.
    local tiles = {}
    for i, texture in ipairs(piece.tiles) do
        tiles[i] = {name = texture, backface_culling = true}
    end
    core.register_node("mk_racing_kit:" .. name, {
        description = name:gsub("_", " "),
        drawtype = "mesh",
        mesh = "mk_racing_" .. name .. ".obj",
        tiles = tiles,
        use_texture_alpha = "clip",
        inventory_image = "mk_racing_inv_" .. name .. ".png",
        wield_image = "mk_racing_inv_" .. name .. ".png",
        paramtype = "light",
        paramtype2 = "facedir",
        sunlight_propagates = true,
        walkable = shape ~= nil,
        collision_box = shape and get_node_box(is_guard and FULL or shape) or nil,
        selection_box = {type = "fixed", fixed = {-0.5, -0.5, -0.5, 0.5, 0.5, 0.5}},
        groups = {oddly_breakable_by_hand = 3},
        on_place = place,
        after_dig_node = after_dig,
        _mk_heights = shape and not is_guard and get_heights(shape) or nil,
    })
end

-- Returns the height of the ground at a position, looking from 1.5 nodes above it to 2
-- nodes below it. nil if there is none
function mk_racing_kit.get_ground_height(pos)
    local x, z = math.floor(pos.x + 0.5), math.floor(pos.z + 0.5)
    local top = math.floor(pos.y + 0.5)
    for y = top + 1, top - 2, -1 do
        local node = core.get_node(vector.new(x, y, z))
        local def = core.registered_nodes[node.name]
        if def and def.walkable then
            local height = 1
            if def._mk_heights then
                -- Undo the rotation to find the step
                local _, local_z = rotate(pos.x - x, pos.z - z, (4 - node.param2 % 4) % 4)
                local step = math.floor((local_z + 0.5) * STEPS) + 1
                height = def._mk_heights[math.max(1, math.min(STEPS, step))]
            end
            if height > 0 and y - 0.5 + height <= pos.y + 1.5 then
                return y - 0.5 + height
            end
        end
    end
end
