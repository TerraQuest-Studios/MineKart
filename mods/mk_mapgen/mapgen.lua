-- This runs in the mapgen environment, so chunks are complete before they get into the map.
-- Changing them afterwards would also write to the chunks around them.

local layers = {
    [0] = core.get_content_id("mk_mapgen:bedrock"),
    [1] = core.get_content_id("mk_mapgen:dirt"),
    [2] = core.get_content_id("mk_mapgen:dirt"),
    [3] = core.get_content_id("mk_mapgen:dirt_with_grass"),
}
local LOWEST, HIGHEST = 0, 3

core.register_on_generated(function(vm, minp, maxp)
    -- Everything is in the open. Without this some chunks end up with dark patches.
    vm:set_lighting({day = 15, night = 0}, minp, maxp)
    if minp.y > HIGHEST or maxp.y < LOWEST then return end

    local emin, emax = vm:get_emerged_area()
    local area = VoxelArea:new({MinEdge = emin, MaxEdge = emax})
    local data = vm:get_data()

    for y = math.max(minp.y, LOWEST), math.min(maxp.y, HIGHEST) do
        for z = minp.z, maxp.z do
            for vi in area:iter(minp.x, y, z, maxp.x, y, z) do
                data[vi] = layers[y]
            end
        end
    end

    vm:set_data(data)
end)
