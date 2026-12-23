-- Leonida First Responder: stop anyone on foot (Phase 2).
--
-- On duty, on foot and free of other work, the officer can stop any person, not only a call's suspect:
--   * walk up to them (C.STOP_ANYONE_M, in front of the officer) and press the stop key (the one that talks to a
--     driver), or
--   * point a gun at them (the aim check of controles/command.luau) for C.GUNPOINT_HOLD_S.
-- Either way the person becomes a stop on foot (suspects/foot.luau V.foot_found with C.SELF_FOOT): their record is
-- rolled, they may lie, run or comply (suspects/mind.luau), and the usual talk menu, frisk, ID check, citation and
-- arrest all work. At gunpoint the gun commands of controles/command.luau take over at once. Someone already stopped
-- or released this session keeps their record (suspects/bolo.luau V.known_record). Untested in game.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, valid, is_dead = M.log, M.hint, M.valid, M.is_dead
    local vehicle_of, dist_between, pos = M.vehicle_of, M.dist_between, M.pos

    C.STOP_ANYONE_M = 4.5 -- how close, for the stop key
    C.STOP_ANYONE_DOT = 0.5 -- in front of the officer (forward vector against the direction to them)
    C.GUNPOINT_HOLD_S = 0.8 -- aim this long at someone to stop them at gunpoint
    C.SELF_FOOT = {
        id = "self_foot", title = "Controle de pieton", on_foot = true, crime = "suspicious",
        warrant = 0.08, contraband = 0.15, moods = { stall = 0.2 },
    }

    C.GUNPOINT_SCAN_S = 0.25 -- look for the person in the sights this often
    local gun = { ped = nil :: string?, t = 0.0, scan = 0.0 }

    local function taken(): { [string]: boolean }
        local t: { [string]: boolean } = {}
        if V.partner ~= nil then t[(V.partner :: any).ped] = true end
        for _, p in M.prisoners() do t[p.ped] = true end
        return t
    end

    -- the person straight in front of the officer, closest first: nil when nobody fits
    function V.person_in_front(me: string, range: number, min_dot: number): string?
        local ok, fx, fy = M.call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", me)
        local mx, my = pos(me)
        if not ok or type(fx) ~= "number" or mx == nil then return nil end
        local skip = taken()
        local best, best_d = nil, range
        for _, h in V.nearby_peds(me) do
            if h ~= me and not skip[h] and not is_dead(h) and vehicle_of(h) == nil and not M.is_cop_quiet(h) then
                local d = dist_between(me, h)
                if d <= best_d then
                    local hx, hy = pos(h)
                    if hx ~= nil then
                        local dx, dy = (hx :: number) - (mx :: number), (hy :: number) - (my :: number)
                        local len = math.max(math.sqrt(dx * dx + dy * dy), 0.01)
                        if ((fx :: number) * dx + (fy :: number) * dy) / len >= min_dot and V.is_person(me, h, nil) then
                            best, best_d = h, d
                        end
                    end
                end
            end
        end
        return best
    end

    local function free(): boolean
        return M.stop() == nil and not M.busy()
    end

    local function begin(me: string, ped: string, how: string)
        V.foot_found(me, C.SELF_FOOT, ped)
        local s = M.stop()
        if s == nil then return end
        s.self_foot = how
        log(string.format("stop anyone: %s stopped (%s), %.1f m", s.record.name, how, dist_between(me, ped)))
    end

    -- the stop key with nothing else to do: true when someone was stopped
    function V.stop_anyone(me: string): boolean
        if vehicle_of(me) ~= nil or not free() then return false end
        local ped = V.person_in_front(me, C.STOP_ANYONE_M, C.STOP_ANYONE_DOT)
        if ped == nil then return false end
        begin(me, ped, "talk")
        hint("CONTROLE DE PIETON", "Vous interpellez cette personne. Restez pres d'elle pour lui parler.", 5)
        return true
    end

    -- show the badge: a person you are walking up to stops (a guilty one may run instead); anyone else in front of
    -- you is stopped as by the stop key
    C.BADGE_M = 15
    C.BADGE_RUN = 0.35 -- chance someone with something to hide runs when they see the badge
    function V.flash_badge(me: string): string
        local s = M.stop()
        if s ~= nil and s.foot and s.stage == "locate" and valid(s.driver) and dist_between(me, s.driver) <= C.BADGE_M then
            local r = s.record
            local guilty = r.warrant == true or r.crime_arrest == true or (r.carry ~= nil and r.carry.arrest)
            if guilty and M.rand() < C.BADGE_RUN then
                s.foot_flee = true -- suspects/foot.luau: they bolt as you come closer
                log("badge: " .. r.name .. " sees the badge and gets ready to run")
                return "La personne voit votre insigne et regarde autour d'elle..."
            end
            V.foot_contact(s, me)
            log("badge: " .. r.name .. " stops")
            return "La personne voit votre insigne et s'arrete."
        end
        if s == nil and V.stop_anyone(me) then
            return "Police ! Vous montrez votre insigne."
        end
        return "Personne a qui montrer votre insigne."
    end

    -- every tick on duty: a gun held on someone for a moment stops them
    function V.update_gunpoint(me: string, dt: number)
        local A = V.aim_helpers
        if A == nil or vehicle_of(me) ~= nil or not free() or not A.armed(me) or not A.active() then
            gun.ped, gun.t = nil, 0
            return
        end
        gun.scan -= dt
        if gun.scan > 0 then
            if gun.ped ~= nil then gun.t += dt end
            return
        end
        gun.scan = C.GUNPOINT_SCAN_S
        local ped = V.person_in_front(me, C.AIM_RANGE_M or 20, C.AIM_DOT or 0.95)
        if ped == nil or ped ~= gun.ped then
            gun.ped, gun.t = ped, 0
            return
        end
        gun.t += dt
        if gun.t >= C.GUNPOINT_HOLD_S and valid(ped) then
            gun.ped, gun.t = nil, 0
            begin(me, ped, "gunpoint")
        end
    end
end
