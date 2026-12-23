-- Leonida First Responder: world records and BOLOs (Phase 2).
--
-- * Everyone you deal with keeps the same record for the rest of the session: a person stopped twice, or a car pulled
--   over again, is the same name, licence and history (V.known_record, used by begin_stop in the main script).
-- * A suspect who gets away (a lost pursuit, a foot chase they win) gets a warrant for fleeing and a BOLO ("be on
--   the lookout"). While it lasts:
--     - the patrol radar flags their car when it shows up ahead (a plate-reader hit),
--     - you are told when you walk or drive past them,
--     - stopping them again finds the warrant, and the arrest is lawful.
--   Booking them clears the BOLO; otherwise it ends after C.BOLO_LIFE_S or when the game has removed them.
-- * The MDT lists the BOLOs (radio/mdt.luau). Handles only live for the session, so nothing here is saved.
-- Untested in game.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, valid, is_dead, dist_between = M.log, M.hint, M.valid, M.is_dead, M.dist_between

    C.BOLO_MAX = 8
    C.BOLO_LIFE_S = 1800
    C.BOLO_NEAR_M = 35 -- "you recognise them" on foot
    C.BOLO_CHECK_S = 1.0
    C.BOLO_REMIND_S = 90 -- the same hit is not announced again before this
    C.KNOWN_MAX = 120
    C.BOLO_WARRANT = "Refus d'obtemperer et fuite"

    V.known = {} :: { [string]: any } -- ped or car handle -> record
    V.known_n = 0
    V.bolos = {} :: { any }

    local check_t = 0.0

    function V.remember(handle: string?, r: any)
        if handle == nil or r == nil then return end
        if V.known[handle] == nil then
            V.known_n += 1
            if V.known_n > C.KNOWN_MAX then
                V.known, V.known_n = {}, 1 -- a long session: start over rather than grow without end
            end
        end
        V.known[handle] = r
    end

    -- the record a stop on this car and driver should use, or nil for a new one
    function V.known_record(veh: string?, drv: string?, kind: any): any
        if kind ~= nil and (kind.record ~= nil or kind.stolen or kind.dui) then return nil end -- the call's own facts win
        local r = (if drv ~= nil then V.known[drv] else nil) or (if veh ~= nil and veh ~= drv then V.known[veh] else nil)
        if r ~= nil then
            log("records: " .. r.name .. " met again")
            -- what this stop proves is checked again; who they are and what they did stays
            for _, f in { "checked", "searched", "plate_run", "breath_tested", "drug_tested", "frisked", "obs_told" } do r[f] = false end
        end
        return r
    end

    function V.bolo_of(handle: string?): any
        if handle == nil then return nil end
        for _, b in V.bolos do
            if b.ped == handle or b.veh == handle then return b end
        end
        return nil
    end

    -- a suspect got away: warrant, BOLO, and the radio says so
    function V.bolo_add(s: any, how: string)
        local r = s.record
        if r == nil then return end
        r.warrant, r.evaded = true, true
        r.warrant_for = r.warrant_for or C.BOLO_WARRANT
        local veh = if not s.foot and s.vehicle ~= s.driver then s.vehicle else nil
        V.remember(s.driver, r)
        V.remember(veh, r)
        local existing = V.bolo_of(s.driver) or V.bolo_of(veh)
        if existing ~= nil then
            existing.t = M.clock()
            return
        end
        if #V.bolos >= C.BOLO_MAX then table.remove(V.bolos, 1) end
        local b = { name = r.name, plate = if veh ~= nil then r.plate else nil, ped = s.driver, veh = veh, rec = r,
            t = M.clock(), told = -math.huge, how = how }
        table.insert(V.bolos, b)
        log(string.format("bolo: %s (%s), plate %s", r.name, how, tostring(b.plate)))
        if b.plate ~= nil then
            hint("AVIS DE RECHERCHE", string.format("Avis de recherche lance : %s, plaque %s. Le radar vous previendra.", r.name, b.plate), 7)
        else
            hint("AVIS DE RECHERCHE", string.format("Avis de recherche lance : %s, en fuite a pied.", r.name), 7)
        end
    end

    local function drop(i: number, why: string)
        local b = table.remove(V.bolos, i)
        if b ~= nil then log(string.format("bolo: %s cleared (%s)", b.name, why)) end
    end

    -- booked: their BOLO is done
    local note = V.note
    V.note = function(event: string, a: any, b: any)
        note(event, a, b)
        if event == "booked" and type(a) == "table" then
            for i = #V.bolos, 1, -1 do
                if V.bolos[i].name == a.name then
                    drop(i, "booked")
                    if M.add_xp ~= nil then M.add_xp(30, "avis de recherche resolu") end
                end
            end
        end
    end

    -- every tick on duty: plate-reader hits and people you pass
    function V.update_bolos(me: string, dt: number)
        check_t -= dt
        if check_t > 0 or #V.bolos == 0 then return end
        check_t = C.BOLO_CHECK_S
        local now = M.clock()
        local s = M.stop()
        for i = #V.bolos, 1, -1 do
            local b = V.bolos[i]
            local ped_ok = valid(b.ped) and not is_dead(b.ped)
            local veh_ok = b.veh ~= nil and valid(b.veh)
            if now - b.t > C.BOLO_LIFE_S then
                drop(i, "expired")
            elseif not ped_ok and not veh_ok then
                drop(i, "gone from the world")
            elseif s == nil or (s.driver ~= b.ped and s.vehicle ~= b.veh) then
                local tgt = V.radar ~= nil and V.radar.tgt or nil
                local hit: string? = nil
                if veh_ok and tgt ~= nil and tgt.h == b.veh then
                    hit = string.format("Alerte lecteur de plaques : %s, avis de recherche contre %s.", b.plate or "?", b.name)
                elseif ped_ok and M.vehicle_of(b.ped) == nil and dist_between(me, b.ped) <= C.BOLO_NEAR_M then
                    hit = string.format("Vous reconnaissez %s, recherche pour fuite.", b.name)
                end
                if hit ~= nil and now - b.told >= C.BOLO_REMIND_S then
                    b.told = now
                    hint("AVIS DE RECHERCHE", hit, 8)
                    if V.say ~= nil then V.say({ "kind_fugitive" }) end -- "Wanted driver spotted. Active warrant."
                    log("bolo: hit on " .. b.name)
                end
            end
        end
    end

    function V.bolo_rows(row: any, duty: boolean): { any }
        local list = {}
        for i = #V.bolos, 1, -1 do
            local b = V.bolos[i]
            local desc = if b.plate ~= nil then string.format("Plaque %s. Recherche pour fuite.", b.plate) else "En fuite a pied."
            table.insert(list, row(b.name, "mdt_bolo", desc, duty, i))
        end
        if #list == 0 then
            table.insert(list, row("Aucun avis de recherche", "mdt_bolo", "Les suspects en fuite apparaitront ici.", false))
        end
        return list
    end
end
