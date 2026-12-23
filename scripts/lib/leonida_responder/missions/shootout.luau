-- Multi-suspect dispatch calls. Queue one spawn and one weapon request at a time.
-- Armed actors can engage the officer while the rest of the scene is still being prepared.
return function(M: any)
    local V = M.V
    local call, hint, log = M.call, M.hint, M.log
    local pos, valid, is_dead = M.pos, M.valid, M.is_dead
    local pool = require("leonida_responder/suspects/pool")

    local close_distance = 55
    local max_prepare_time = 35
    local hostile_group = 0xC9FFCC0C -- joaat("lp_shootout_hostiles")
    local rival_group = 0xA7A36997
    local cleanup_pending = {}
    local ped_probe = buffer.create(16)

    -- The player's nearby array is incomplete when the requested entity is
    -- still at the far end of the streamed area. Probe the actual spawn point.
    local function ped_at(p: any): string?
        buffer.fill(ped_probe, 0, 0)
        local ok, found = call("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,i32->b",
            p.x, p.y, p.z, 7.0, true, false, ped_probe, false, false, true, -1)
        if not ok or found ~= true then return nil end
        local ped = buffer.readstring(ped_probe, 0, 16)
        return if valid(ped) then ped else nil
    end

    local function spawned_near(me: string, pending: any): string?
        local best, score = nil, math.huge
        local candidates = V.nearby_peds(me)
        local at = ped_at(pending)
        if at ~= nil then table.insert(candidates, at) end
        for _, ped in candidates do
            if ped ~= me and not pending.known[ped] and valid(ped) then
                local x, y, z = pos(ped)
                if x ~= nil and y ~= nil and z ~= nil then
                    local horizontal = (x - pending.x) ^ 2 + (y - pending.y) ^ 2
                    local distance = horizontal + (z - pending.z) ^ 2
                    if horizontal < 10 ^ 2 and math.abs(z - pending.z) <= 3.5 and distance < score then
                        local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
                        if ok and type(model) == "string" and string.upper(model) == string.upper(pending.model) then
                            best, score = ped, distance
                        end
                    end
                end
            end
        end
        return best
    end

    local function erase(ped: string)
        if valid(ped) then
            V.keep_driver(ped, false)
            V.delete_entity(ped)
        end
    end

    local function unmark(actor: any)
        if actor.blip~=nil then
            if M.remove_enemy~=nil then M.remove_enemy(actor.blip) end
            actor.blip=nil
        end
    end

    local function retire(actor: any, unloading: boolean?)
        unmark(actor)
        if actor.retired then return end
        if actor.old_group ~= nil and valid(actor.ped) then
            call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", actor.ped, actor.old_group)
        end
        if valid(actor.ped) and not is_dead(actor.ped) then
            call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", actor.ped, false, false)
        end
        if V.scene_friendly ~= nil then V.scene_friendly[actor.ped] = nil end
        -- the dead stay where they fell for the coroner (missions/coroner.luau); the living go
        local kept = not unloading and V.leave_body ~= nil and valid(actor.ped) and is_dead(actor.ped)
            and V.leave_body(actor.ped, "shootout")
        if not kept then erase(actor.ped) end
        actor.neutralized, actor.retired = true, true
    end

    local function release_model(pending: any)
        if pending.model_held then
            call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", pending.model)
            pending.model_held = false
        end
    end

    local function discard_pending(s: any, me: string?, unloading: boolean?)
        local pending = s.pending
        s.pending = nil
        if pending == nil then
            return
        end
        release_model(pending)
        if pending.ped ~= nil then
            erase(pending.ped)
        elseif pending.phase == "find" and me ~= nil then
            local ped = spawned_near(me, pending)
            if ped ~= nil then
                erase(ped)
            elseif not unloading then
                pending.timer, pending.poll = 8, 0
                if #cleanup_pending < 4 then table.insert(cleanup_pending, pending) end
            end
        end
    end

    function V.clear_shootout(me: string?, reason: string?, unloading: boolean?)
        local s = V.shootout
        if s == nil then
            return
        end
        if V.finish_incident_backups ~= nil then V.finish_incident_backups(s) end
        if V.cancel_park_support~=nil then V.cancel_park_support(s,me,unloading) end
        V.shootout = nil
        discard_pending(s, me, unloading)
        if s.phase == "search" then
            M.remove_blip(s.search_blip)
        end
        for _, actor in s.actors do retire(actor, unloading) end
        if s.hostile_group ~= nil then
            call("PED::REMOVE_RELATIONSHIP_GROUP", "u32->", s.hostile_group)
        end
        if s.rival_group ~= nil then
            call("PED::REMOVE_RELATIONSHIP_GROUP", "u32->", s.rival_group)
        end
        if reason ~= nil then
            hint("DISPATCH", reason, 6)
        end
        if not unloading then
            M.next_call()
        end
    end

    local function find_spots(me: string, place: any, street: number): { any }
        local spots = {}
        local lead = M.rand() * math.pi * 2
        for i = 0, 39 do
            local ring = math.floor(i / 8)
            local angle = lead + (i % 8) * math.pi / 4 + ring * math.pi / 12
            local radius = 10 + ring * 6
            local x, y = place.x + math.cos(angle) * radius, place.y + math.sin(angle) * radius
            local z = V.foot_ground_z(x, y, street)
            if z ~= nil then
                local gap = true
                for _, other in spots do
                    if (x - other.x) ^ 2 + (y - other.y) ^ 2 < 5 ^ 2 then
                        gap = false
                        break
                    end
                end
                if gap then
                    table.insert(spots, { x = x, y = y, z = z + 0.8, h = angle + math.pi })
                end
            end
        end
        local mx, my = pos(me)
        if mx ~= nil and my ~= nil then
            table.sort(spots, function(a, b)
                return (a.x - mx) ^ 2 + (a.y - my) ^ 2 < (b.x - mx) ^ 2 + (b.y - my) ^ 2
            end)
        end
        return spots
    end

    function V.begin_shootout(me: string, kind: any, place: any): boolean
        if V.shootout ~= nil or V.native_give == nil or is_dead(me) then
            return false
        end
        local street = V.foot_street_z(me, place)
        if street == nil then
            return false
        end
        local planned = kind.shootout[1] + kind.shootout[2]
        local allies = if kind.officerdown or kind.scene_support ~= nil then 2 elseif M.rand() < 0.30 then 1 else 0
        local spots = find_spots(me, place, street)
        allies = math.min(allies, math.max(0, #spots - 1))
        local count = math.min(planned, #spots - allies)
        if count <= 0 then
            log("shootout: no usable ground near " .. tostring(place.name))
            return false
        end
        local team_two = if kind.shootout[2] == 0 or count == 1 then 0
            else math.clamp(math.round(count * kind.shootout[2] / planned), 1, count - 1)
        local swat = V.duty_mode == "swat"
        local reserve = if swat then math.min(2, math.max(0, #spots - count - allies)) else 0
        local support = kind.scene_support or (if kind.officerdown then "police" elseif allies > 0 and M.rand() < 0.4 then "swat" else "police")
        V.shootout = { kind = kind, place = place, street = street, spots = spots, actors = {}, elapsed = 0, phase = "prepare",
            left = 0, team_two = team_two, goal = count + allies, attempt = 0, prep_time = 0, prep_done = false,
            swat = swat, reserve = reserve, allies = allies, allies_spawned = 0, hostiles_spawned = 0,
            support = support, arrival_support = kind.scene_support ~= nil or kind.officerdown or M.rand() < 0.35 }
        log(string.format("shootout: %s, staging %d of %d actors", kind.id, count, planned))
        hint("DISPATCH", "Plusieurs suspects armes ont ete signales. Approchez du secteur.", 6)
        return true
    end

    local function request_weapon(pending: any, weapon: string): boolean
        pending.weapon, pending.armed, pending.timer = weapon, nil, 0
        return V.native_give(pending.ped, weapon, { timeout = 5, on_done = function(has) pending.armed = has end })
    end

    local function retry_actor(me: string, s: any, why: string)
        log(string.format("shootout: %s, point %d: %s; trying another spot", s.kind.id, s.attempt, why))
        discard_pending(s, me)
    end

    local function add_armed_actor(s: any, pending: any)
        local i = (s.hostiles_spawned or 0) + 1
        local team = if pending.ally then 3 elseif i % 2 == 0 and i / 2 <= s.team_two then 2 else 1
        local ok, health = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", pending.ped)
        local actor = { ped = pending.ped, team = team, x = pending.x, y = pending.y, z = pending.z,
            focus_player = not pending.ally and (s.reinforcements == true or (s.team_two == 0 and s.allies == 0 and not s.kind.officerdown) or i % 4 ~= 0), weapon = pending.weapon,
            health = if ok and type(health) == "number" and health > 0 then health else nil }
        table.insert(s.actors, actor)
        if pending.ally then
            s.allies_spawned += 1
            V.scene_friendly = V.scene_friendly or {}
            V.scene_friendly[pending.ped] = true
        else
            s.hostiles_spawned += 1
            s.left += 1
            if M.mark_enemy~=nil then actor.blip=M.mark_enemy(pending.ped) end
        end
        if not pending.ally then
            s.search_point = { x = pending.x, y = pending.y, z = pending.z }
            if s.first_search_point == nil then
                s.first_search_point = s.search_point
            end
        end
        s.pending = nil
    end

    local function update_prepare(me: string, s: any, dt: number)
        if s.prep_done then
            return
        end
        if s.pending ~= nil or M.place_dist(me, s.place) <= 95 then s.prep_time += dt end
        if s.prep_time >= max_prepare_time or #s.actors == s.goal then
            discard_pending(s, me)
            s.prep_done = true
            return
        end
        local pending = s.pending
        if pending == nil then
            if #s.spots == 0 then
                s.prep_done = true
                return
            end
            local mx, my = pos(me)
            if mx == nil or my == nil then
                return
            end
            s.spot_poll = (s.spot_poll or 0) - dt
            if s.spot_poll > 0 then
                return
            end
            s.spot_poll = 0.2
            local index = nil
            for i, spot in s.spots do
                local distance = (spot.x - mx) ^ 2 + (spot.y - my) ^ 2
                if distance >= 22 ^ 2 and distance <= 78 ^ 2
                    and (distance >= 58 ^ 2 or not V.spawn_in_view(spot.x, spot.y, spot.z)) then
                    index = i
                    break
                end
            end
            if index == nil then
                if M.place_dist(me, s.place) <= close_distance then
                    s.no_spot = (s.no_spot or 0) + 0.2
                    if s.no_spot >= 8 then s.prep_done = true end
                end
                return -- keep these spots for when the officer has approached
            end
            s.no_spot = 0
            local spot = table.remove(s.spots, index)
            s.attempt += 1
            local ally = not s.reinforcements and s.hostiles_spawned >= 1 and s.allies_spawned < s.allies
            local model = if ally then (if s.support == "swat" then "0xE30935864A8FDB5A" elseif s.allies_spawned == 0 then "0x36CB5213A45139F9" else "0x48FA43A3052A9F80") else "0x" .. M.pick(pool.peds_m) -- vise-validate: model-hash
            call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", spot.x, spot.y, spot.z)
            local requested = call("STREAMING::REQUEST_MODEL", "u64->", model)
            if requested then
                s.pending = { x = spot.x, y = spot.y, z = spot.z, h = spot.h, model = model,
                    phase = "load", timer = 0, poll = 0, model_held = true, ally = ally }
            else
                log("shootout: model request failed at attempt " .. tostring(s.attempt))
            end
            return
        end
        pending.timer += dt
        if pending.phase == "arm" then
            if not valid(pending.ped) or is_dead(pending.ped) then
                retry_actor(me, s, "ped disappeared before arming")
            elseif pending.armed == true then
                if V.ped_on_spawn_level(pending.ped, pending.x, pending.y, pending.z) then
                    add_armed_actor(s, pending)
                else
                    retry_actor(me, s, "ped moved away from the verified street level")
                end
            elseif pending.armed == false then
                if pending.weapon == "pistol" or not request_weapon(pending, "pistol") then
                    retry_actor(me, s, "weapon unavailable")
                end
            elseif pending.timer > 6 then
                retry_actor(me, s, "weapon request timed out")
            end
            return
        end
        pending.poll -= dt
        if pending.poll > 0 then
            return
        end
        pending.poll = 0.10
        if pending.phase == "load" then
            local mx, my = pos(me)
            if mx ~= nil and my ~= nil then
                local distance = (pending.x - mx) ^ 2 + (pending.y - my) ^ 2
                if distance < 22 ^ 2 or (distance < 58 ^ 2 and V.spawn_in_view(pending.x, pending.y, pending.z)) then
                    retry_actor(me, s, "officer approached the spawn point")
                    return
                end
            end
            if pending.timer > 6 then
                retry_actor(me, s, "model load or create queue timed out")
                return
            end
            local ok, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", pending.model)
            if not ok or loaded ~= true then
                return
            end
            pending.known = {}
            for _, ped in V.nearby_peds(me) do
                pending.known[ped] = true
            end
            local existing = ped_at(pending)
            if existing ~= nil then pending.known[existing] = true end
            for _, actor in s.actors do pending.known[actor.ped] = true end
            local accepted, taken
            if V.create_ped ~= nil then
                accepted, taken = pcall(V.create_ped, pending.model, pending.x, pending.y, pending.z, pending.h)
            else
                accepted, taken = call("VISE::_CREATE_PED", "u64,v3,f32->i32", pending.model, pending.x, pending.y, pending.z, pending.h)
            end
            if not accepted or (taken ~= 0 and taken ~= 1) then
                retry_actor(me, s, "create queue rejected the ped")
            elseif taken == 1 then
                pending.phase, pending.timer, pending.poll = "find", 0, 0
            end
            return
        end
        local ped = spawned_near(me, pending)
        if ped == nil then
            if pending.timer > 5 then
                retry_actor(me, s, "spawned ped was not found in the nearby list")
            end
            return
        end
        pending.phase, pending.ped = "arm", ped
        release_model(pending)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        if not V.place_spawned_ped(ped, pending.x, pending.y, pending.z) then
            retry_actor(me, s, "could not place ped on verified ground")
            return
        end
        V.show_spawned_ped(ped)
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
        V.keep_driver(ped, true)
        if pending.ally and V.calmed ~= nil then V.calmed[ped] = true end
        local weapons = s.kind.weapons
        local weapon = if weapons ~= nil then weapons[#s.actors % #weapons + 1] else "pistol"
        if pending.ally then weapon = if s.support == "swat" then "rifle" else "pistol"
        elseif s.reinforcements then
            weapon = if #s.actors == s.first_wave_count then "rifle" else "smg"
        elseif s.swat and #s.actors == 0 then
            weapon = "rifle"
        end
        if not request_weapon(pending, weapon) and (weapon == "pistol" or not request_weapon(pending, "pistol")) then
            retry_actor(me, s, "weapon request rejected")
        end
    end

    local function relationship_of(ped: string): number?
        local ok, group = call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32", ped)
        return if ok and type(group) == "number" and group ~= 0 then group % 0x100000000 else nil
    end

    local function make_hostile(s: any, me: string)
        local officer_group = relationship_of(me)
        if officer_group == nil then
            return
        end
        local out = buffer.create(16)
        local ok, added = call("PED::ADD_RELATIONSHIP_GROUP", "u32,buf->b", hostile_group, out)
        if not ok or added ~= true then
            return
        end
        local group = buffer.readu32(out, 0)
        s.hostile_group = if group ~= 0 then group else hostile_group
        call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 5, s.hostile_group, officer_group)
        if s.team_two > 0 then
            local other = buffer.create(16)
            local ok2, added2 = call("PED::ADD_RELATIONSHIP_GROUP", "u32,buf->b", rival_group, other)
            if ok2 and added2 == true then
                local hash = buffer.readu32(other, 0)
                s.rival_group = if hash ~= 0 then hash else rival_group
                call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 5, s.rival_group, officer_group)
                call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 5, s.hostile_group, s.rival_group)
                call("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 5, s.rival_group, s.hostile_group)
            end
        end
    end

    local function release_actor(s: any, actor: any)
        local ped = actor.ped
        V.show_spawned_ped(ped)
        V.keep_driver(ped, false)
        call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 7, true) -- always fight
        call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 8, false) -- always flee
        call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 43, true) -- do not flee from combat
        if actor.team ~= 3 and s.hostile_group ~= nil then
            actor.old_group = relationship_of(ped)
            if actor.old_group ~= nil then
                local group = if actor.team == 2 and s.rival_group ~= nil then s.rival_group else s.hostile_group
                call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, group)
            end
        end
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
        if V.native_arm ~= nil then V.native_arm(ped, actor.weapon) end
        call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 5, true)
        actor.released = true
    end

    local function in_range(me: string, s: any, distance: number): boolean
        if distance <= close_distance then
            return true
        end
        for _, actor in s.actors do
            if actor.team ~= 3 and valid(actor.ped) and M.dist_between(me, actor.ped) <= 42 then
                return true
            end
        end
        return false
    end

    local function update_casualty(actor: any): boolean
        local ped = actor.ped
        if actor.neutralized or not valid(ped) or is_dead(ped) then
            return true
        end
        local ok_fatal, fatal = call("PED::IS_PED_FATALLY_INJURED", "h->b", ped)
        local ok_writhe, writhe = call("TASK::IS_PED_IN_WRITHE", "h->b", ped)
        if (ok_fatal and fatal == true) or (ok_writhe and writhe == true) then
            actor.neutralized = true
            return true
        end
        local ok_ragdoll, ragdoll = call("PED::IS_PED_RAGDOLL", "h->b", ped)
        if ok_ragdoll and ragdoll == true and actor.health ~= nil then
            local ok_hp, hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
            if ok_hp and type(hp) == "number" and hp <= actor.health * 0.25 then
                actor.down_checks = (actor.down_checks or 0) + 1
                actor.neutralized = actor.down_checks >= 2
                return actor.neutralized
            end
        end
        actor.down_checks = 0
        return false
    end

    -- A valid handle alone does not mean a gunman is reachable. A streamed-out
    -- entity, an invisible model or a ped far outside the encounter cannot hold
    -- the objective open indefinitely. Try restoring visibility before retiring it.
    local function unreachable(s: any, actor: any): boolean
        local x, y, z = pos(actor.ped)
        local absent = x == nil or y == nil or z == nil
        if not absent then
            absent = (x - s.place.x)^2 + (y - s.place.y)^2 > 130^2
                or (s.street ~= nil and math.abs(z - s.street) > 10)
        end
        local ok_v, shown = call("ENTITY::IS_ENTITY_VISIBLE", "h->b", actor.ped)
        local ok_a, alpha = call("ENTITY::GET_ENTITY_ALPHA", "h->i32", actor.ped)
        local hidden = (ok_v and shown == false) or (ok_a and type(alpha) == "number" and alpha < 32)
        if hidden then V.show_spawned_ped(actor.ped) end
        actor.missing = if absent or hidden then (actor.missing or 0) + 0.6 else 0
        if actor.missing >= 9 then
            log("shootout: retiring unreachable actor in " .. tostring(s.kind.id))
            retire(actor)
            return true
        end
        return false
    end

    function V.check_shootout_scene(me: string): boolean
        local s = V.shootout
        if s == nil or s.phase ~= "search" then
            return false
        end
        local point = s.search_point
        local _, _, z = pos(me)
        if is_dead(me) or M.vehicle_of(me) ~= nil or z == nil or math.abs(z - point.z) > 3
            or M.place_dist(me, point) > 6 then
            hint("DISPATCH", "Rejoignez le repere a pied pour terminer la verification.", 4)
            return true
        end
        if s.next_search_point ~= nil then
            M.remove_blip(s.search_blip)
            s.search_point, s.next_search_point = s.next_search_point, nil
            s.search_blip = M.mark_search(s.search_point)
            s.search_stage = 2
            hint("DISPATCH", "Armes saisies. Verifiez le second point du perimetre.", 6)
            return true
        end
        M.add_xp(if s.swat then 130 else 80, "intervention terminee")
        V.clear_shootout(me, "Armes saisies. Code 4, le secteur est securise.")
        return true
    end

    function V.update_shootout(me: string, dt: number)
        for i = #cleanup_pending, 1, -1 do
            local late = cleanup_pending[i]
            late.timer -= dt
            late.poll -= dt
            if late.poll <= 0 then
                late.poll = 0.35
                local ped = spawned_near(me, late)
                if ped ~= nil then
                    local claimed = false
                    local active = V.shootout
                    if active ~= nil then
                        local pending = active.pending
                        if pending ~= nil and (pending.ped == ped or (pending.phase == "find" and pending.model == late.model and (pending.x-late.x)^2 + (pending.y-late.y)^2 < 20^2)) then
                            claimed = true
                        end
                        for _, actor in active.actors do if actor.ped == ped then claimed = true; break end end
                    end
                    if not claimed then erase(ped) end
                    table.remove(cleanup_pending, i)
                elseif late.timer <= 0 then
                    table.remove(cleanup_pending, i)
                end
            end
        end
        local s = V.shootout
        if s == nil then
            return
        end
        s.elapsed += dt
        local distance = M.place_dist(me, s.place)
        local time_limit = if s.phase == "search" then 120 elseif s.phase == "fight" then 180 else 200
        if is_dead(me) or s.elapsed > time_limit or distance > 230 then
            V.clear_shootout(me, "Intervention interrompue. Le central reprend le secteur.")
            return
        end
        if s.phase == "search" then
            return
        end
        update_prepare(me, s, dt)
        if s.support=="swat" and (s.allies_spawned or 0)>0 and s.parked_unit==nil and V.request_park_support~=nil then
            V.request_park_support(s,s.place,"0x0BB9FDEFC4BDE3DB",false) -- vise-validate: model-hash; NOOSE Riot
        end
        if s.phase ~= "fight" then
            local has_hostile = false
            for _, actor in s.actors do if actor.team ~= 3 then has_hostile = true; break end end
            if not has_hostile then
                if s.prep_done then
                    V.clear_shootout(me, "Aucun suspect arme n'a pu etre place. Appel clos.")
                end
                return
            end
            if s.phase == "prepare" then
                s.phase = "ready"
                if not in_range(me, s, distance) then
                    hint("DISPATCH", "Suspects armes reperes. Approchez-vous de la scene.", 5)
                end
            end
            if not in_range(me, s, distance) then
                return
            end
            s.phase, s.elapsed, s.check = "fight", 0, 0
            make_hostile(s, me)
            log(string.format("shootout: fight started %.0f m from the scene, %d armed", distance, #s.actors))
            hint("DISPATCH", "Coups de feu sur place. Les suspects vous prennent pour cible.", 6)
        end
        s.check -= dt
        if s.check > 0 then
            return
        end
        s.check = 0.6
        local remaining = {}
        s.left = 0
        for _, actor in s.actors do
            if update_casualty(actor) then
                unmark(actor)
                if actor.neutralized and not actor.released then
                    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", actor.ped, false)
                    actor.released = true
                end
            elseif not unreachable(s, actor) then
                if actor.team ~= 3 then s.left += 1 end
                if (actor.down_checks or 0) == 0 then
                    table.insert(remaining, actor)
                end
            end
        end
        -- A last weapon request or a wave without a streamed spawn point must
        -- never leave the player waiting for enemies that do not exist.
        if not s.prep_done and s.left == 0 then
            s.no_hostiles = (s.no_hostiles or 0) + 0.6
            if s.no_hostiles >= 12 then
                discard_pending(s, me)
                s.prep_done, s.reserve = true, 0
            end
        else
            s.no_hostiles = 0
        end
        if s.prep_done then
            if s.reserve > 0 and #s.spots > 0 and (s.left <= 1 or s.elapsed >= 22) then
                s.first_wave_count = #s.actors
                s.goal, s.reserve = #s.actors + s.reserve, 0
                s.prep_done, s.prep_time, s.reinforcements = false, 0, true
                s.no_spot, s.no_hostiles = 0, 0
                hint("DISPATCH", "De nouveaux suspects armes approchent. Restez attentif.", 6)
            elseif s.left == 0 then
                if s.search_point ~= nil then
                    for _, actor in s.actors do
                        if actor.team == 3 and valid(actor.ped) and not is_dead(actor.ped) then
                            call("TASK::CLEAR_PED_TASKS", "h,b->", actor.ped, true)
                        end
                    end
                    s.phase, s.elapsed = "search", 0
                    s.search_stage = 1
                    local first, last = s.first_search_point, s.search_point
                    if (first.x - last.x) ^ 2 + (first.y - last.y) ^ 2 >= 12 ^ 2 then
                        if M.place_dist(me, first) < M.place_dist(me, last) then
                            s.search_point, s.next_search_point = first, last
                        else
                            s.next_search_point = first
                        end
                    end
                    s.search_blip = M.mark_search(s.search_point)
                    hint("DISPATCH", "Menace neutralisee. Rejoignez le repere et saisissez les armes.", 7)
                else
                    M.add_xp(80, "secteur securise")
                    V.clear_shootout(me, "Code 4. Le secteur est securise.")
                end
                return
            end
        end
        local active = {}
        for _, actor in remaining do
            if not actor.released then
                release_actor(s, actor)
            end
            if actor.released then
                table.insert(active, actor)
            end
        end
        -- Dispatch an additional police patrol on selected calls. Existing
        -- units take the job and their arrival follows the regular backup AI.
        if s.arrival_support and not s.support_sent and V.request_backup ~= nil and V.unit_refusal ~= nil then
            local unit=if s.support=="swat" then "swat" else "assist"
            if V.unit_refusal(unit) == nil then
                s.support_sent = true
                V.request_backup(me, unit)
            end
        end
        for _, task in { "assist", "assist2", "assist3", "swat" } do
            local unit = if V.backups ~= nil then V.backups[task] else nil
            if not (s.prep_done and s.pending == nil and unit ~= nil and unit.phase == "scene") then continue end
            unit.scene_orders = unit.scene_orders or {}
            local sent = false
            for _, member in (if V.backup_members ~= nil then V.backup_members(unit, true) else { { ped = unit.ped } }) do
                local ped = member.ped
                if not valid(ped) or is_dead(ped) or M.vehicle_of(ped) ~= nil then continue end
                local best, target = math.huge, nil
                for _, actor in active do
                    if actor.team ~= 3 then
                        local d = M.dist_between(ped, actor.ped)
                        if d < best then best, target = d, actor.ped end
                    end
                end
                local order = unit.scene_orders[ped] or { refresh = 0 }
                unit.scene_orders[ped] = order
                if target ~= nil and (order.target ~= target or order.refresh <= s.elapsed)
                    and (V.native_fighting == nil or not V.native_fighting(ped)) then
                    V.native_give(ped, if task == "swat" then "rifle" else "pistol", { fight = true, target = target, seconds = 12 })
                    order.target, order.refresh = target, s.elapsed + 3
                    sent = true
                    break
                end
            end
            if sent then break end -- one weapon request per tick
        end
        for _, actor in active do
            local target = if actor.team == 3 then nil else me
            if not actor.focus_player then
                local best = math.huge
                for _, other in active do
                    if other.team ~= actor.team and (actor.team == 3 or not s.kind.officerdown or other.team == 3) then
                        local d = M.dist_between(actor.ped, other.ped)
                        if d < best then target, best = other.ped, d end
                    end
                end
            end
            if target == nil then continue end
            if actor.target ~= target then
                local ok = V.ai("shootout", "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", actor.ped, target, 0, 16, 6000, 0)
                if ok then actor.target, actor.refresh = target, s.elapsed + 0.8 end
            elseif s.elapsed >= (actor.refresh or 0) then
                local ok, fighting = call("PED::IS_PED_IN_COMBAT", "h,h->b", actor.ped, target)
                if not ok or fighting ~= true then
                    if V.native_arm ~= nil then
                        V.native_arm(actor.ped, actor.weapon)
                    end
                    V.ai("shootout", "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", actor.ped, target, 0, 16, 6000, 0)
                end
                actor.refresh = s.elapsed + 1.0
            end
        end
    end
end
