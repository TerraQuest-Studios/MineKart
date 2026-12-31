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

-- Maps from before it was moved here
core.register_alias("trackelements:tyres_pile", "mk_track_nodes:tyres_pile")
