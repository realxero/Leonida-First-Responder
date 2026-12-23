-- Leonida First Responder: ambient world events on foot (Phase 3).
--
-- Between calls, on duty and free, the street does things by itself every C.AMBIENT_MIN_S-C.AMBIENT_MAX_S:
--   fight   two people nearby start fighting (TASK_COMBAT_PED, group "combat", as suspects/other_party.luau)
--   snatch  someone grabs a bag and is about to run
--   drunk   a drunk person bothers passers-by
-- The person is marked in yellow and a hint says what you see. Go within C.AMBIENT_START_M and it becomes a stop
-- on foot (suspects/foot.luau V.foot_found): the fight's other person gives a statement, the thief runs, and so on.
-- Ignore it and it fades after C.AMBIENT_LIFE_S. The traffic events (missions/radar.luau) are the same idea in cars;
-- only one event runs at a time. Untested in game.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid, is_dead = M.log, M.hint, M.call, M.valid, M.is_dead
    local vehicle_of, dist_between, rand, pick = M.vehicle_of, M.dist_between, M.rand, M.pick

    C.AMBIENT_MIN_S = 240
    C.AMBIENT_MAX_S = 480
    C.AMBIENT_LIFE_S = 90
    C.AMBIENT_START_M = 30
    C.AMBIENT_SPOT_MIN_M = 25
    C.AMBIENT_SPOT_MAX_M = 80
    C.AMBIENT_PAIR_M = 8 -- the two people of a fight stand this close
    C.AMBIENT_XP = 20
    C.AMBIENT_REISSUE_S = 5

    local function call_kind(id: string): any
        for _, k in C.CALLOUTS do
            if k.id == id then return k end
        end
        return {}
    end

    C.AMBIENT = {
        { id = "fight", weight = 1.2, pair = true, see = "Deux personnes se battent devant vous.",
            kind = { id = "amb_fight", title = "Bagarre", on_foot = true, crime = "disturbance", arrest_chance = 0.6,
                other_party = true, fight = true, warrant = 0.15, contraband = 0.15, moods = { stall = 0.3, flee_early = 0.15 } } },
        { id = "snatch", weight = 1.0, run = true, see = "Au voleur ! Quelqu'un vient d'arracher un sac pres de vous.",
            kind = { id = "amb_snatch", title = "Vol a l'arrache", on_foot = true, crime = "theft", arrest_chance = 1,
                warrant = 0.2, contraband = 0.1,
                carry_item = { text = "un sac a main vole", arrest = true, theft = true, chance = 1 } } },
        { id = "drunk", weight = 0.8, see = "Une personne ivre importune les passants.",
            kind = { id = "amb_drunk", title = "Ivresse publique", on_foot = true, crime = "drunk", drunk = true,
                arrest_chance = 0.2, warrant = 0.05, contraband = 0.1, moods = { stall = 0.4 } } },
    }
    -- the fight's statements are the fight call's (missions/calls.luau)
    C.AMBIENT[1].kind.party_title = call_kind("fight").party_title
    C.AMBIENT[1].kind.party_says = call_kind("fight").party_says

    V.ambient = nil :: any
    V.amb_timer = 120.0

    local function next_time()
        V.amb_timer = C.AMBIENT_MIN_S + rand() * (C.AMBIENT_MAX_S - C.AMBIENT_MIN_S)
    end

    local function release(ped: string?)
        if ped == nil or not valid(ped) then return end
        V.keep_driver(ped, false)
        if not is_dead(ped) then call("TASK::CLEAR_PED_TASKS", "h,b->", ped, false) end
        call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", M.handle_buf(ped))
    end

    local function end_ambient(why: string, keep_people: boolean?)
        local a = V.ambient
        if a == nil then return end
        M.remove_blip(a.blip)
        if not keep_people then
            release(a.ped)
            release(a.other)
        end
        log("ambient: " .. a.def.id .. " ended (" .. why .. ")")
        V.ambient = nil
        next_time()
    end
    V.end_ambient = end_ambient

    local function free(): boolean
        return M.stop() == nil and not M.busy() and V.event == nil
    end

    local function people(me: string): { string }
        local skip: { [string]: boolean } = {}
        if V.partner ~= nil then skip[(V.partner :: any).ped] = true end
        for _, p in M.prisoners() do skip[p.ped] = true end
        local list = {}
        for _, h in V.nearby_peds(me) do
            if h ~= me and not skip[h] and not is_dead(h) and vehicle_of(h) == nil and not M.is_cop_quiet(h) then
                local d = dist_between(me, h)
                if d >= C.AMBIENT_SPOT_MIN_M and d <= C.AMBIENT_SPOT_MAX_M and V.is_person(me, h, nil) then
                    table.insert(list, h)
                end
            end
        end
        return list
    end

    local function pick_def(): any
        local total = 0
        for _, d in C.AMBIENT do total += d.weight end
        local at = rand() * total
        for _, d in C.AMBIENT do
            at -= d.weight
            if at < 0 then return d end
        end
        return C.AMBIENT[#C.AMBIENT]
    end

    local function combat(a: string, b: string)
        V.ai("combat", "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", a, b, 0, 16, 6000, 0)
    end

    local function start(me: string)
        local list = people(me)
        if #list == 0 then
            V.amb_timer = 30
            return
        end
        local def = pick_def()
        local ped = pick(list)
        local other: string? = nil
        if def.pair then
            for _, h in list do
                if h ~= ped and dist_between(ped, h) <= C.AMBIENT_PAIR_M then other = h; break end
            end
            if other == nil then
                def = C.AMBIENT[3] -- nobody close enough to fight with: a drunk instead
            end
        end
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        V.keep_driver(ped, true)
        if other ~= nil then
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", other, true, true)
            V.keep_driver(other, true)
            combat(ped, other)
            combat(other, ped)
        end
        V.ambient = { def = def, ped = ped, other = other, t = 0.0, again = 0.0,
            blip = M.follow_blip(ped, C.COLOR_YELLOW, "suspect_foot") }
        log(string.format("ambient: %s started, %.0f m away", def.id, dist_between(me, ped)))
        hint("SUR LE TERRAIN", def.see .. " Approchez-vous pour intervenir.", 7)
    end

    -- every tick on duty
    function V.update_ambient(me: string, dt: number)
        local a = V.ambient
        if a == nil then
            if not free() then return end
            V.amb_timer -= dt
            if V.amb_timer <= 0 then start(me) end
            return
        end
        a.t += dt
        if not valid(a.ped) or is_dead(a.ped) then
            end_ambient("person gone")
            return
        end
        if M.stop() ~= nil or M.busy() then
            end_ambient("other work")
            return
        end
        if a.other ~= nil then
            a.again += dt
            if a.again >= C.AMBIENT_REISSUE_S and valid(a.other) then
                a.again = 0
                combat(a.ped, a.other)
                combat(a.other, a.ped)
            end
        end
        M.move_blip(a.blip, a.ped)
        local d = dist_between(me, a.ped)
        if d <= C.AMBIENT_START_M then
            -- the officer is here: it is a stop now
            M.remove_blip(a.blip)
            if a.other ~= nil and valid(a.other) then release(a.other) end -- suspects/other_party.luau picks them up again
            V.keep_driver(a.ped, false)
            if a.def.run then V.force_mood = "flee_early" end
            V.ambient = nil
            next_time()
            V.foot_found(me, a.def.kind, a.ped)
            M.add_xp(C.AMBIENT_XP, "intervention sur le terrain")
            log("ambient: " .. a.def.id .. " became a stop")
        elseif a.t > C.AMBIENT_LIFE_S or d > C.AMBIENT_SPOT_MAX_M * 2 then
            end_ambient(if a.t > C.AMBIENT_LIFE_S then "timeout" else "too far")
        end
    end
end
