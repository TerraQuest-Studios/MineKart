core.register_node("mk_track_nodes:asphalt", {
    description = "asphalt",
    tiles = {"mk_asphalt.png"},
    groups = {oddly_breakable_by_hand = 3}
})

core.register_node("mk_track_nodes:asphalt_with_line", {
    description = "asphalt with line",
    paramtype2 = "facedir",
    tiles = {"mk_asphalt.png^mk_asphalt_line.png"},
    groups = {oddly_breakable_by_hand = 3}
})

core.register_node("mk_track_nodes:track_edge", {
    description = "track edge",
    tiles = {"mk_track_edge.png"},
    paramtype = "light",
    paramtype2 = "color",
    --sunlight_propagates = true,
    palette = "mk_palette.png",
    groups = {oddly_breakable_by_hand = 3},
})

-- From trackelements by APercy (https://github.com/APercy/trackelements), MIT
core.register_node("mk_track_nodes:tyres_pile", {
    description = "tyres pile",
    drawtype = "mesh",
    mesh = "mk_tyres.obj",
    tiles = {"[fill:16x16:#232323"},
    paramtype = "light",
    paramtype2 = "facedir",
    on_place = core.rotate_node,
    -- higher than it looks, the car climbs everything below 1.1 nodes
    collision_box = {type = "fixed", fixed = {-0.5, -0.5, -0.5, 0.5, 1, 0.5}},
    groups = {oddly_breakable_by_hand = 1},
})

-- Maps and schematics from before it was moved here
core.register_alias("trackelements:tyres_pile", "mk_track_nodes:tyres_pile")
