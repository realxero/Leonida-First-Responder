-- Leonida First Responder: the other person in a fight or a domestic call.
--
-- A call with `other_party` (missions/calls.luau) picks a second person on foot near the suspect. With `fight` the
-- two brawl (TASK_COMBAT_PED, the research signature of renforts/partner.luau; group "combat" switches it off on an
-- error) until the officer comes close, then separate. Walking up to the other person on foot gets their statement:
-- it tells whether the suspect did something to arrest for (the record's crime_arrest, rolled by the call's
-- arrest_chance). The person is let go when the stop ends. Untested in game.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid, is_dead = M.log, M.hint, M.call, M.valid, M.is_dead
    local vehicle_of, dist_between, pick = M.vehicle_of, M.dist_between, M.pick

    C.PARTY_PICK_M = 25 -- the other person stands this close to the suspect
    C.PARTY_BREAK_M = 30 -- a fight stops when the officer is this close
    C.PARTY_TALK_M = 4 -- walk this close to hear their statement
    C.PARTY_REISSUE_S = 5
    C.PARTY_DROP_M = 200 -- let go when the officer leaves them this far behind

    local function combat(a: string, b: string)
        V.ai("combat", "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", a, b, 0, 16, 6000, 0)
    end

    function V.party_begin(s: any, me: string, kind: any)
        local taken: { [string]: boolean } = { [me] = true, [s.driver] = true }
        if V.partner ~= nil then taken[(V.partner :: any).ped] = true end
        for _, p in M.prisoners() do taken[p.ped] = true end
        local best, best_d = nil, C.PARTY_PICK_M
        for _, h in V.nearby_peds(me) do
            if not taken[h] and not is_dead(h) and vehicle_of(h) == nil and not M.is_cop_quiet(h) and V.is_person(me, h, nil) then
                local d = dist_between(s.driver, h)
                if d < best_d then best, best_d = h, d end
            end
        end
        if best == nil then
            log("other party: nobody near the suspect, the call goes on with the suspect alone")
            return
        end
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", best, true, true)
        V.keep_driver(best, true)
        s.party = {
            ped = best, t = 0.0, said = false, fighting = kind.fight == true, again = 0.0,
            blip = M.follow_blip(best, C.COLOR_WHITE, nil),
            title = kind.party_title or "AUTRE PARTIE", says = kind.party_says,
        }
        if s.party.fighting then
            combat(s.driver, best)
            combat(best, s.driver)
        end
        log(string.format("other party: picked, %.0f m from the suspect, fighting %s", best_d, tostring(s.party.fighting)))
    end

    function V.party_tick(s: any, me: string, dt: number)
        local p = s.party
        if p == nil then return end
        if not valid(p.ped) or is_dead(p.ped) then
            V.party_end(s)
            return
        end
        p.t += dt
        local d = dist_between(me, p.ped)
        if p.fighting then
            if d <= C.PARTY_BREAK_M or dist_between(me, s.driver) <= C.PARTY_BREAK_M then
                p.fighting = false
                call("TASK::CLEAR_PED_TASKS", "h,b->", p.ped, false)
                if s.stage == "locate" then call("TASK::CLEAR_PED_TASKS", "h,b->", s.driver, false) end
                hint("BAGARRE", "Les deux parties se separent en vous voyant arriver.", 4)
            else
                p.again += dt
                if p.again >= C.PARTY_REISSUE_S then
                    p.again = 0
                    combat(s.driver, p.ped)
                    combat(p.ped, s.driver)
                end
            end
        end
        if not p.said and d <= C.PARTY_TALK_M and vehicle_of(me) == nil then
            p.said = true
            local guilty = s.record.crime_arrest == true
            local list = if p.says ~= nil then (if guilty then p.says.guilty else p.says.clean) else nil
            local text = if list ~= nil and #list > 0 then pick(list)
                elseif guilty then "Il m'a agresse, je veux porter plainte." else "Ce n'etait qu'une dispute, personne n'a ete blesse."
            hint(p.title, text, 9)
            if V.npc_say_text ~= nil then V.npc_say_text(p.ped, nil, text) end -- radio/npc_voice.luau
            M.add_xp(5, "declaration de l'autre partie recueillie")
            log("other party: statement, arrest reason " .. tostring(guilty))
        elseif p.said and d > C.PARTY_DROP_M then
            V.party_end(s)
        end
    end

    function V.party_end(s: any)
        local p = s.party
        if p == nil then return end
        s.party = nil
        M.remove_blip(p.blip)
        if valid(p.ped) then
            V.keep_driver(p.ped, false)
            if not is_dead(p.ped) then call("TASK::CLEAR_PED_TASKS", "h,b->", p.ped, false) end
            call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", M.handle_buf(p.ped))
        end
        log("other party: let go")
    end
end
