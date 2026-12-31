-- Generates race tracks from the pieces of the racing kit.
--
-- Every track has a start straight with pits and a bridge across it. The two ways around,
-- from the straight to the bridge and from the bridge back to the straight, are found by
-- a search for the cheapest route over ground with random costs, which makes them wind.
-- Then the space that is left is decorated.
--
-- Places are given as frames {x, z, r}: a corner and a direction (0: +z, 1: +x, 2: -z,
-- 3: -x). A road that goes through a frame is the TILE nodes to the right of the corner.
-- Frames are in nodes relative to the area of the track, and corners lie between nodes.

local TILE = 10 -- width of the road pieces
local SQUARE = 5 -- the space that is taken is kept track of in squares of this size
local SIZE = 180 -- of the area, which starts at x = 0, z = 0
local SQUARES = SIZE / SQUARE
local GROUND = 3 -- y of the grass
local TOP = 31 -- y up to which old tracks are cleared
local ROUTES = 6 -- how many are compared
local MAX_TRIES = 150

local rotate = mk_racing_kit.rotate

local function frame(x, z, r)
    return {x = x, z = z, r = r or 0}
end

-- Returns b, which is relative to a, relative to what a is relative to
local function compose(a, b)
    local x, z = rotate(b.x, b.z, a.r)
    return frame(a.x + x, a.z + z, (a.r + b.r) % 4)
end

local function inverse(a)
    local r = (4 - a.r) % 4
    local x, z = rotate(-a.x, -a.z, r)
    return frame(x, z, r)
end

-- The same place on the road, but looking back
local function reverse(a)
    return compose(a, frame(TILE, 0, 2))
end

-- Calls func(x, z) for every square of a rectangle. Returns false once func does
local function each_square(area, x, z, width, depth, func)
    for sx = x / SQUARE, (x + width) / SQUARE - 1 do
        for sz = z / SQUARE, (z + depth) / SQUARE - 1 do
            local cx, cz = rotate(sx + 0.5, sz + 0.5, area.r)
            if func(math.floor(area.x / SQUARE + cx), math.floor(area.z / SQUARE + cz)) == false then
                return false
            end
        end
    end
    return true
end

---------------
--road pieces--
---------------

-- ends: frames to enter the piece at, relative to the piece
-- cost: compared to the space the piece takes, lower ones are used more
local ROADS = {
    {name = "road_straight", ends = {frame(0, 0), frame(10, 10, 2)}, cost = 1.1},
    {name = "road_straight_long", ends = {frame(0, 0), frame(10, 20, 2)}, cost = 1},
    {name = "road_bump", ends = {frame(0, 0), frame(10, 20, 2)}, cost = 1.3},
    {name = "road_curved", ends = {frame(0, 0), frame(5, 20, 2)}, cost = 0.7},
    {name = "road_straight_skew", ends = {frame(0, 0), frame(20, 20, 2)}, cost = 1},
    {name = "road_corner_small", ends = {frame(0, 0), frame(10, 0, 3)}, cost = 2.2},
    {name = "road_corner_large", ends = {frame(0, 0), frame(20, 10, 3)}, cost = 0.8},
    {name = "road_corner_larger", ends = {frame(0, 0), frame(30, 20, 3)}, cost = 0.75},
    {name = "road_half_circle", ends = {frame(0, 0), frame(20, 0)}, cost = 0.8},
}

-- The ways through the pieces, relative to where the road enters
-- at: where the piece goes, out: where the road goes on, squares: what it takes
local ways = {}
for _, road in ipairs(ROADS) do
    for i, entry in ipairs(road.ends) do
        local at = inverse(entry)
        local way = {
            name = road.name,
            cost = road.cost,
            at = at,
            out = reverse(compose(at, road.ends[3 - i])),
            squares = {},
        }
        for _, square in ipairs(mk_racing_kit.pieces[road.name].squares) do
            each_square(at, square[1] * SQUARE, square[2] * SQUARE, SQUARE, SQUARE, function(x, z)
                table.insert(way.squares, {x + 0.5, z + 0.5})
            end)
        end
        -- Straight pieces are the same from both ends
        local first = ways[#ways]
        local is_same = first and first.name == way.name and first.out.x == way.out.x
            and first.out.z == way.out.z and first.out.r == way.out.r
        if not is_same then
            table.insert(ways, way)
        end
    end
end

----------
--search--
----------

local function square_key(x, z)
    return z * SQUARES + x
end

local function frame_key(a)
    return (a.z / SQUARE * (SQUARES + 1) + a.x / SQUARE) * 4 + a.r
end

-- Ground costs that change smoothly
local function make_costs(random)
    local BLOB = 5
    local points = {}
    for i = 1, (SQUARES / BLOB + 2) ^ 2 do
        points[i] = 0.15 + 5 * random() ^ 2
    end
    local row = math.floor(SQUARES / BLOB) + 2
    local costs = {}
    for z = 0, SQUARES - 1 do
        for x = 0, SQUARES - 1 do
            local px, pz = math.floor(x / BLOB), math.floor(z / BLOB)
            local fx, fz = x / BLOB - px, z / BLOB - pz
            local i = pz * row + px + 1
            costs[square_key(x, z)] = (points[i] * (1 - fx) + points[i + 1] * fx) * (1 - fz)
                + (points[i + row] * (1 - fx) + points[i + row + 1] * fx) * fz
        end
    end
    return costs
end

local function heap_push(heap, item)
    local i = #heap + 1
    while i > 1 do
        local parent = math.floor(i / 2)
        if heap[parent].total <= item.total then break end
        heap[i] = heap[parent]
        i = parent
    end
    heap[i] = item
end

local function heap_pop(heap)
    local first = heap[1]
    local item = table.remove(heap)
    local count = #heap
    if count > 0 then
        local i = 1
        while true do
            local child = i * 2
            if child > count then break end
            if child < count and heap[child + 1].total < heap[child].total then
                child = child + 1
            end
            if heap[child].total >= item.total then break end
            heap[i] = heap[child]
            i = child
        end
        heap[i] = item
    end
    return first
end

-- Returns the squares a way takes from a frame, or nil if it cannot go there
local function get_way_squares(start, way, taken)
    local keys = {}
    for i, square in ipairs(way.squares) do
        local x, z = rotate(square[1], square[2], start.r)
        x = math.floor(start.x / SQUARE + x)
        z = math.floor(start.z / SQUARE + z)
        -- The outermost squares are left free for curbs and trees
        if x < 1 or z < 1 or x >= SQUARES - 1 or z >= SQUARES - 1 then return end
        local key = square_key(x, z)
        if taken[key] then return end
        keys[i] = key
    end
    return keys
end

-- Returns a list of {way, from, squares}, or nil. The squares are added to taken.
local function find_route(start, goal, taken, costs)
    local goal_key = frame_key(goal)
    local done = {}
    local best = {[frame_key(start)] = 0}
    local heap = {{at = start, total = 0}}
    while #heap > 0 do
        local step = heap_pop(heap)
        local key = frame_key(step.at)
        if key == goal_key then
            local route = {}
            while step.previous do
                table.insert(route, 1, {way = step.way, from = step.previous.at, squares = step.squares})
                step = step.previous
            end
            -- The search does not know where it came from, so a route can cross itself
            local added = {}
            for _, part in ipairs(route) do
                for _, square in ipairs(part.squares) do
                    if added[square] then return end
                    added[square] = true
                end
            end
            for square in pairs(added) do
                taken[square] = true
            end
            return route
        end
        if not done[key] then
            done[key] = true
            for _, way in ipairs(ways) do
                local squares = get_way_squares(step.at, way, taken)
                if squares then
                    local total = 0
                    for _, square in ipairs(squares) do
                        total = total + costs[square]
                    end
                    total = step.total + total * way.cost
                    local out = compose(step.at, way.out)
                    local out_key = frame_key(out)
                    if not done[out_key] and total < (best[out_key] or math.huge) then
                        best[out_key] = total
                        heap_push(heap, {
                            at = out, total = total, previous = step, way = way, squares = squares,
                        })
                    end
                end
            end
        end
    end
end

----------------------
--start and crossing--
----------------------

-- Relative to the start of the straight. The main road moves over by one lane at the
-- end of the pits, where the pit lane was.
local START = {
    {"road_pit_entry", frame(0, 0)},
    {"road_start_positions", frame(0, 20)},
    {"road_start", frame(0, 40)},
    {"road_pit_garage", frame(10, 20)},
    {"road_pit_garage", frame(10, 30)},
    {"road_pit_garage", frame(10, 40)},
    {"road_pit_garage", frame(10, 50)},
    {"road_pit_entry", frame(20, 80, 2)},
    {"road_straight_arrow", frame(10, 80)},
    {"road_straight", frame(10, 90)}, -- below the bridge
}
local START_OUT = frame(10, 100)
local BRIDGE_LEFT, BRIDGE_RIGHT = -20, 50
local BRIDGE_Z = 90
-- From the front to the back
local GRID = {{6.8, 37.5}, {3.2, 32.5}, {6.8, 27.5}, {3.2, 22.5}}

local function get_bridge(ramp)
    return {
        {ramp, frame(BRIDGE_LEFT, BRIDGE_Z + 10, 1)},
        {"road_straight_bridge_start", frame(0, BRIDGE_Z + 10, 1)},
        {"road_straight_bridge_mid", frame(10, BRIDGE_Z + 10, 1)},
        {"road_straight_bridge_start", frame(30, BRIDGE_Z, 3)},
        {ramp, frame(BRIDGE_RIGHT, BRIDGE_Z, 3)},
    }
end

-- Where a rectangle in an area turned by r has its corner, so that it starts at x, z
local function turned(x, z, width, depth, r)
    if r == 1 then
        return frame(x, z + width, 1)
    elseif r == 2 then
        return frame(x + width, z + depth, 2)
    elseif r == 3 then
        return frame(x + depth, z, 3)
    end
    return frame(x, z)
end

-- Returns a track without decorations: {base, pieces, tyres, taken, route, corners}
local function find_track(random)
    local area = turned(0, 0, SIZE, SIZE, random(0, 3))
    local base = compose(area, frame(random(9, 21) * SQUARE, random(5, 11) * SQUARE))
    local track = {base = base, pieces = {}, tyres = {}, taken = {}, route = {}}

    local fixed = table.copy(START)
    table.insert_all(fixed, get_bridge(random(1, 3) == 1 and "road_ramp_long_wall"
        or "road_ramp_long_curved_wall"))
    for _, piece in ipairs(fixed) do
        table.insert(track.pieces, {name = piece[1], at = compose(base, piece[2])})
    end
    -- Stands, road and pits, then the bridge and the way to it
    local function take(x, z, width, depth)
        each_square(base, x, z, width, depth, function(sx, sz)
            track.taken[square_key(sx, sz)] = true
        end)
    end
    take(0, 0, 10, 20)
    take(10, 0, 10, 20)
    take(-15, 20, 45, 40)
    take(0, 60, 20, 20)
    take(5, 80, 20, 20)
    take(BRIDGE_LEFT, BRIDGE_Z, BRIDGE_RIGHT - BRIDGE_LEFT, 10)

    local bridge_in = frame(BRIDGE_LEFT, BRIDGE_Z + 10, 1)
    local bridge_out = frame(BRIDGE_RIGHT, BRIDGE_Z + 10, 1)
    if random(0, 1) == 1 then
        bridge_in, bridge_out = reverse(bridge_out), reverse(bridge_in)
    end
    local costs = make_costs(random)
    for _, leg in ipairs({{START_OUT, bridge_in}, {bridge_out, frame(0, 0)}}) do
        local from, to = compose(base, leg[1]), compose(base, leg[2])
        -- A detour. If there is no way to it the direct one will do.
        if random(1, 4) > 1 then
            local via = frame(random(4, SQUARES - 4) * SQUARE, random(4, SQUARES - 4) * SQUARE, random(0, 3))
            local before = table.copy(track.taken)
            local first = find_route(from, via, track.taken, costs)
            local second = first and find_route(via, to, track.taken, costs)
            if second then
                table.insert_all(track.route, first)
                table.insert_all(track.route, second)
                from = nil
            else
                track.taken = before
            end
        end
        if from then
            local route = find_route(from, to, track.taken, costs)
            if not route then return end
            table.insert_all(track.route, route)
        end
    end

    track.corners = 0
    for _, part in ipairs(track.route) do
        part.at = compose(part.from, part.way.at)
        table.insert(track.pieces, {name = part.way.name, at = part.at})
        if part.way.out.r ~= 0 then
            track.corners = track.corners + 1
        end
    end
    return track
end

---------------
--decorations--
---------------

-- center: of the bend, relative to the piece. radius: where the outer curb starts
local CURBS = {
    road_corner_small = {center = 10, radius = 10, outer = "road_corner_small_border"},
    road_corner_large = {center = 20, radius = 20, outer = "road_corner_large_border",
        inner = "road_corner_large_border_inner"},
    road_corner_larger = {center = 30, radius = 30, outer = "road_corner_larger_border",
        inner = "road_corner_larger_border_inner"},
    road_half_circle = {center = 15, radius = 15, outer = "road_half_circle_border", half = true},
}

local TYRE_DISTANCE = 2.8 -- from the edge of the road piece, so behind the curbs

local STANDS = {"grand_stand", "grand_stand_covered"}
local TENTS = {"tent", "tent_closed"}
local LONG_TENTS = {"tent_long", "tent_closed_long"}
local BILLBOARDS = {"billboard", "billboard_low"}
local OVERHEADS = {"overhead", "overhead_lights", "overhead_round", "overhead_round_colored"}
local FLAGS = {"flag_checkers", "flag_green", "flag_red", "flag_tankco"}
local TREES = {"tree_large", "tree_small"}

local function decorate(track, random)
    local base, taken = track.base, track.taken
    local roads = table.copy(taken)

    local function pick(list)
        return list[random(1, #list)]
    end
    local function add(name, at, y)
        table.insert(track.pieces, {name = name, at = at, y = y})
    end
    local function is_free(area, x, z, width, depth, map)
        return each_square(area, x, z, width, depth, function(sx, sz)
            return sx >= 0 and sz >= 0 and sx < SQUARES and sz < SQUARES
                and not (map or taken)[square_key(sx, sz)]
        end)
    end
    local function take(area, x, z, width, depth)
        each_square(area, x, z, width, depth, function(sx, sz)
            taken[square_key(sx, sz)] = true
        end)
    end

    -- Players start here
    take(frame(0, 0), 0, 0, 10, 10)

    -- Pits, with offices on top of the garages, and stands on the other side
    for i = 0, 3 do
        local z = 20 + i * TILE
        local pit = compose(base, turned(20, z, TILE, TILE, 1))
        add(i == 0 and "pits_garage_corner" or "pits_garage", pit)
        if i < 3 then
            add(i == 0 and "pits_office_corner" or "pits_office", pit, 7)
        else
            add("radar_equipment", pit, 7)
        end
        -- leaves room for the post of the start gate
        add(pick(STANDS), compose(base, turned(-12, z, TILE, TILE, 3)))
    end
    add(random(0, 1) == 1 and "overhead_round" or "overhead_round_colored", compose(base, frame(10, 82)))
    for i, z in ipairs({19, 61, 64, 67}) do
        add(FLAGS[i], compose(base, frame(-1, z, 3)))
    end
    add("light_red_double", compose(base, frame(-1, 39, 0)))
    for i = 0, 2 do
        add("pylon", compose(base, frame(20, 62 + i * 3)))
    end
    if is_free(base, 20, 60, 10, 10) then
        add("billboard_low", compose(base, turned(22, 60, TILE, TILE, 1)))
        take(base, 20, 60, 10, 10)
    end

    -- A wall of tyres around the outside of a bend, except where another road is
    local function add_tyres(part, curb)
        local radius = curb.radius + TYRE_DISTANCE
        local last = curb.half and 180 or 90
        local steps = math.ceil(math.rad(last) * radius * 2)
        for i = 0, steps do
            local a = math.rad(180 - last * i / steps)
            local x, z = rotate(curb.center + radius * math.cos(a), radius * math.sin(a), part.at.r)
            x, z = math.floor(part.at.x + x), math.floor(part.at.z + z)
            local sx, sz = math.floor(x / SQUARE), math.floor(z / SQUARE)
            local key = square_key(sx, sz)
            if x >= 0 and z >= 0 and x < SIZE and z < SIZE
                    and (not roads[key] or table.indexof(part.squares, key) ~= -1) then
                table.insert(track.tyres, {x = x, z = z})
                taken[key] = true
            end
        end
    end

    -- Curbs and tyres
    for _, part in ipairs(track.route) do
        local curb = CURBS[part.way.name]
        if curb then
            local squares = {}
            local fits = true
            for angle = 0, curb.half and 180 or 90, 3 do
                local a = math.rad(180 - angle)
                for _, radius in ipairs({curb.radius + 0.5, curb.radius + 2}) do
                    local x, z = rotate(curb.center + radius * math.cos(a), radius * math.sin(a), part.at.r)
                    x = math.floor((part.at.x + x) / SQUARE)
                    z = math.floor((part.at.z + z) / SQUARE)
                    local key = square_key(x, z)
                    -- The ends reach into the squares of the piece itself or the next one
                    local own = angle < 9 or angle > (curb.half and 171 or 81)
                    if not own and roads[key] and table.indexof(part.squares, key) == -1 then
                        fits = false
                    end
                    squares[key] = true
                end
            end
            if fits then
                add(curb.outer, part.at)
                for key in pairs(squares) do
                    taken[key] = true
                end
            end
            if curb.inner then
                add(curb.inner, part.at)
            end
            add_tyres(part, curb)
        end
    end

    -- Along the straights
    for _, part in ipairs(track.route) do
        local size = mk_racing_kit.pieces[part.way.name].size
        if part.way.name:find("^road_straight") and part.way.name ~= "road_straight_skew" then
            if random(1, 4) == 1 and is_free(part.from, -5, 0, 5, 5) and is_free(part.from, 10, 0, 5, 5) then
                add(pick(OVERHEADS), compose(part.from, frame(0, 3)))
                take(part.from, -5, 0, 5, 5)
                take(part.from, 10, 0, 5, 5)
            end
            for z = 0, size[2] - TILE, TILE do
                for _, side in ipairs({{x = -10, near = -5, r = 3}, {x = 10, near = 10, r = 1}}) do
                    local choice = random(1, 12)
                    if choice <= 5 and is_free(part.from, side.x, z, TILE, TILE) then
                        if choice <= 2 then
                            add(pick(STANDS), compose(part.from, turned(side.x, z, TILE, TILE, side.r)))
                        elseif choice == 3 then
                            add(pick(TENTS), compose(part.from, turned(side.x, z, TILE, TILE, side.r)))
                        else
                            -- a bit away from the road
                            local x = side.x + (side.r == 1 and 2 or -2)
                            add(pick(BILLBOARDS), compose(part.from, turned(x, z, TILE, TILE, side.r)))
                        end
                        take(part.from, side.x, z, TILE, TILE)
                    elseif choice <= 11 and is_free(part.from, side.near, z, 5, TILE) then
                        -- These stand on the edge of the road piece
                        local left = side.r == 3
                        if choice <= 8 then
                            add("rail", compose(part.from, left and frame(0, z + TILE, 1) or frame(TILE, z, 3)))
                        else
                            add(choice <= 10 and "barrier_wall" or "fence_straight",
                                compose(part.from, left and frame(0, z, 3) or frame(TILE, z + TILE, 1)))
                        end
                        take(part.from, side.near, z, 5, TILE)
                    end
                end
            end
        end
    end

    -- Things in the middle of nowhere
    local origin = frame(0, 0)
    local function scatter(count, width, depth, get_name)
        for _ = 1, count * 8 do
            if count == 0 then return end
            local r = random(0, 3)
            local w, d = width, depth
            if r % 2 == 1 then
                w, d = depth, width
            end
            local x, z = random(0, SQUARES - w / SQUARE) * SQUARE, random(0, SQUARES - d / SQUARE) * SQUARE
            if is_free(origin, x, z, w, d) then
                add(get_name(), turned(x, z, width, depth, r))
                take(origin, x, z, w, d)
                count = count - 1
            end
        end
    end
    scatter(3, 20, 10, function() return pick(LONG_TENTS) end)
    scatter(3, 10, 10, function() return pick(TENTS) end)
    scatter(2, 10, 10, function() return "ramp" end)

    -- Trees grow in groups
    for _ = 1, 45 do
        local cx, cz = random(0, SQUARES - 1), random(0, SQUARES - 1)
        for _ = 1, random(2, 5) do
            local x, z = cx + random(-2, 2), cz + random(-2, 2)
            if is_free(origin, x * SQUARE, z * SQUARE, SQUARE, SQUARE) then
                add(pick(TREES), frame(x * SQUARE + random(1, 3), z * SQUARE + random(1, 3)))
                taken[square_key(x, z)] = true
            end
        end
    end
end

-----------
--the map--
-----------

-- Returns a function like math.random
local function make_random(seed)
    local generator = PcgRandom(seed)
    return function(low, high)
        if low then
            return generator:next(low, high)
        end
        return generator:next(0, 2 ^ 24 - 1) / 2 ^ 24
    end
end

-- Returns the node that is in the corner of a frame
local function frame_to_node(at, y)
    return vector.new(
        at.r >= 2 and at.x - 1 or at.x,
        GROUND + 1 + (y or 0),
        (at.r == 1 or at.r == 2) and at.z - 1 or at.z
    )
end

local layers = {
    [0] = "mk_mapgen:bedrock",
    [1] = "mk_mapgen:dirt",
    [2] = "mk_mapgen:dirt",
    [3] = "mk_mapgen:dirt_with_grass",
}

local function write_track(track)
    local pos1, pos2 = vector.new(0, 0, 0), vector.new(SIZE - 1, TOP, SIZE - 1)
    local vm = core.get_voxel_manip()
    local emin, emax = vm:read_from_map(pos1, pos2)
    local area = VoxelArea:new({MinEdge = emin, MaxEdge = emax})
    local data, param2, light = vm:get_data(), vm:get_param2_data(), vm:get_light_data()

    for y = 0, TOP do
        local id = core.get_content_id(layers[y] or "air")
        for z = 0, SIZE - 1 do
            for i in area:iter(0, y, z, SIZE - 1, y, z) do
                data[i] = id
                param2[i] = 0
                -- Nothing in here keeps out sunlight, which is the lower 4 bits
                light[i] = y > GROUND and 15 or 0
            end
        end
    end

    local names = {} -- content id -> name
    local ids = {}
    local function get_node(x, y, z)
        if not area:contains(x, y, z) then return "ignore" end
        local id = data[area:index(x, y, z)]
        names[id] = names[id] or core.get_name_from_content_id(id)
        return names[id]
    end
    local function set_node(x, y, z, name, rot)
        if not area:contains(x, y, z) then return end
        ids[name] = ids[name] or core.get_content_id(name)
        local i = area:index(x, y, z)
        data[i] = ids[name]
        param2[i] = rot
    end
    for _, piece in ipairs(track.pieces) do
        local pos = frame_to_node(piece.at, piece.y)
        if not mk_racing_kit.write_piece(piece.name, pos, piece.at.r, get_node, set_node) then
            core.log("warning", "[mk_track_manager] no room for " .. piece.name
                .. " at " .. core.pos_to_string(pos))
        end
    end

    for _, pos in ipairs(track.tyres) do
        if get_node(pos.x, GROUND + 1, pos.z) == "air" then
            set_node(pos.x, GROUND + 1, pos.z, "mk_track_nodes:tyres_pile", 0)
        end
    end

    vm:set_data(data)
    vm:set_param2_data(param2)
    vm:set_light_data(light)
    vm:write_to_map(false)
    vm:close()
end

-- The same seed always gets the same spectators
local function fill_stands(track, seed)
    local random = make_random(seed)
    mk_crowd.clear()
    for _, piece in ipairs(track.pieces) do
        if mk_crowd.is_stand(piece.name) then
            mk_crowd.add_stand(frame_to_node(piece.at, piece.y), piece.at.r, random)
        end
    end
end

-- Returns a position on the road of a frame in the world, and the yaw to look along it
local function get_world_pos(base, x, z)
    local rx, rz = rotate(x, z, base.r)
    return vector.new(base.x + rx - 0.5, GROUND + 0.7, base.z + rz - 0.5), -base.r * math.pi / 2
end

local function move_player_to_start(player, track)
    local pos, yaw = get_world_pos(track.base, 5, 22)
    player:set_pos(pos)
    player:set_look_horizontal(yaw % (2 * math.pi))
    player:set_look_vertical(0)
end

-- Returns the positions of the grid in the world, from the back to the front, and the yaw
local function get_grid(track)
    local positions, yaw = {}, nil
    for index = #GRID, 1, -1 do
        local pos
        pos, yaw = get_world_pos(track.base, GRID[index][1], GRID[index][2])
        table.insert(positions, pos)
    end
    return positions, yaw
end

-- Returns the best of a few tracks: {base, pieces, tyres, taken, route, corners}
function mk_track_manager.make_track(seed)
    local random = make_random(seed)
    local best
    local found = 0
    for _ = 1, MAX_TRIES do
        local track = find_track(random)
        if track then
            found = found + 1
            track.score = track.corners + #track.route / 3
            if not best or track.score > best.score then
                best = track
            end
            if found == ROUTES then break end
        end
    end
    if best then
        decorate(best, random)
    end
    return best
end

local current_track -- nil until the first one is in the world

function mk_track_manager.is_ready()
    return current_track ~= nil
end

-- Puts the player into the car farthest back on the grid that is still free. Without one,
-- or while they cannot use cars, they stand at the start instead.
function mk_track_manager.move_to_grid(player)
    if not current_track or player:get_attach() then return end
    move_player_to_start(player, current_track)
    mk_kart_manager.enter_car(player, (get_grid(current_track)))
end

-- Replaces the track in the world. callback(track) is called when it is done, with nil
-- if there is no track for this seed.
function mk_track_manager.generate_track(seed, callback)
    local track = mk_track_manager.make_track(seed)
    if not track then
        return callback(nil)
    end
    mk_track_manager.emerge_area(vector.new(0, 0, 0), vector.new(SIZE - 1, TOP, SIZE - 1), function()
        write_track(track)
        fill_stands(track, seed)
        current_track = track
        mk_kart_manager.remove_cars()
        mk_kart_manager.add_cars(get_grid(track))
        for _, player in ipairs(core.get_connected_players()) do
            mk_track_manager.move_to_grid(player)
        end
        callback(track)
    end)
end

local function get_random_seed()
    -- In the browser the seed from the engine is always the same one, as it does not fit into 32 bits.
    -- Every thread that starts sets it again for all of them, so this cannot be done any earlier.
    math.randomseed((os.time() * 1000 + core.get_us_time()) % 2 ^ 31)
    return math.random(1, 999999)
end

-- There is a new track every time the game starts
local function generate_first_track()
    local seed = get_random_seed()
    mk_track_manager.generate_track(seed, function(track)
        if not track then
            return core.after(0, generate_first_track)
        end
        core.log("action", "[mk_track_manager] starting with track " .. seed)
    end)
end

core.after(0, generate_first_track)

-- They get into a car after the intro
core.register_on_joinplayer(function(player)
    if current_track then
        move_player_to_start(player, current_track)
    end
end)

core.register_chatcommand("gen_map", {
    params = "[<seed>]",
    description = "generate a new race track, the same seed makes the same track",
    func = function(name, param)
        local seed = tonumber(param) or (param == "" and get_random_seed())
        if not seed then
            return false, "the seed has to be a number"
        end
        seed = math.floor(seed) % 2 ^ 31
        mk_track_manager.generate_track(seed, function(track)
            core.chat_send_player(name, track and "track " .. seed .. " is ready"
                or "no track found for seed " .. seed .. ", try another one")
        end)
        return true, "generating track " .. seed .. " ..."
    end,
})
