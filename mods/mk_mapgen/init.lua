core.register_node("mk_mapgen:bedrock", {
    description = "bedrock",
    tiles = {"mk_bedrock.png"}
})

core.register_node("mk_mapgen:dirt", {
    description = "bedrock",
    tiles = {"mk_dirt.png"},
    groups = {oddly_breakable_by_hand = 3}
})

core.register_node("mk_mapgen:dirt_with_grass", {
    description = "bedrock",
    tiles = {"mk_grass.png"},
    groups = {oddly_breakable_by_hand = 3}
})

core.register_mapgen_script(core.get_modpath("mk_mapgen") .. "/mapgen.lua")
