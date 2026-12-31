unused_args = false
allow_defined_top = true

exclude_files = {".luacheckrc"}

globals = {
    "minetest", "core",

    --mod provided
    "mk_track_manager",
    "mk_kart_manager",
    "mk_crowd",
    "mk_player",
    "mk_racing_kit",
}

read_globals = {
    string = {fields = {"split"}},
    table = {fields = {"copy", "getn", "insert_all"}},

    --luac
    "math", "table",

    -- Builtin
    "vector", "ItemStack", "dump", "DIR_DELIM", "VoxelArea", "Settings", "PcgRandom", "VoxelManip", "PseudoRandom",

}