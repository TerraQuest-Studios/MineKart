--builtin chat commands to keep, every other builtin one gets removed
local keep = {
    clearinv = true,
    clearobjects = true,
    deleteblocks = true,
    emergeblocks = true,
    fixlight = true,
    give = true,
    giveme = true,
    grant = true,
    grantme = true,
    help = true,
    privs = true,
    revoke = true,
    revokeme = true,
    spawnentity = true,
    time = true,
}

--mod_origin check so commands from mods are left alone, regardless of load order
for name, def in pairs(core.registered_chatcommands) do
    if def.mod_origin == "*builtin*" and not keep[name] then
        core.unregister_chatcommand(name)
    end
end

--builtin privileges to remove, privileges have no mod_origin so these are listed by name
for _, name in ipairs({
    "ban",
    "basic_privs",
    "bring",
    "kick",
    "password",
    "protection_bypass",
    "rollback",
}) do
    core.registered_privileges[name] = nil
end

--keep the chat clear when joining, no server status line or join message
function core.get_server_status()
    return nil
end

function core.send_join_message()
end
