-- Animal filter (VISE 0.5.0 spawn interception): while on duty, animals do not spawn.
-- One declarative C++ rule (block_model on "ped" with C.ANIMAL_MODELS), so no Luau runs per spawn.
-- Off by default (F4 switch, storage "animal_filter"); the rule is removed when off duty or the
-- switch goes off, and VISE removes it by itself on reload / unload. Animals already in the world stay.
return function(M)
    local C, V, log = M.C, M.V, M.log
    V.animal_filter = vise.storage.get("animal_filter") == true
    V.animal_rule = nil :: number?
    V.animal_err = nil :: string?
    local SpawnHooks = nil
    do
        local ok, lib = pcall(require, "spawn_hooks")
        if ok then
            SpawnHooks = lib
        else
            log("animal filter: spawn_hooks not available (VISE older than 0.5.0?): " .. tostring(lib))
        end
    end

    local function hashes(): { string }
        local list = {}
        for key, on in C.ANIMAL_MODELS do
            if on then
                table.insert(list, "0x" .. key)
            end
        end
        return list
    end

    -- called every tick; only does work when the wanted state changes
    function V.update_animal_filter(on_duty: boolean)
        if SpawnHooks == nil or V.animal_err ~= nil then
            return
        end
        local want = V.animal_filter and on_duty
        if want and V.animal_rule == nil then
            if not SpawnHooks.available() then
                V.animal_err = "spawn bridge unavailable"
                log("animal filter: " .. V.animal_err)
                return
            end
            local tok, err = SpawnHooks.block_model("ped", hashes(), { priority = 5 })
            if type(tok) == "number" then
                V.animal_rule = tok
                log("animal filter: on (" .. #hashes() .. " models blocked)")
            else
                V.animal_err = tostring(err)
                log("animal filter: rule failed, switched off: " .. V.animal_err)
            end
        elseif not want and V.animal_rule ~= nil then
            SpawnHooks.remove(V.animal_rule)
            V.animal_rule = nil
            log("animal filter: off")
        end
    end
end
