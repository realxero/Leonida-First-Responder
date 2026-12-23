-- Leonida First Responder: bodies and the coroner.
--
-- A suspect who dies in a shootout or a stop is no longer removed at once: the body stays where it fell, is kept
-- by the script (mission entity) and marked on the map. From the radio (Backup and emergency services -> Coroner)
-- the player calls the coroner: a white Speedo with a medical examiner comes like the other scene units (spawn
-- behind, drive up: missions/scene.luau), the examiner walks to each body within C.CORONER_RANGE_M, examines it
-- for a few seconds and the body is taken away. Dead people lying near the player who were never ours (traffic,
-- bystanders) are collected too. A body nobody collects is removed after C.BODY_KEEP_S or once the player is
-- C.BODY_FAR_M away, so nothing piles up. Untested in game.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, pos, valid = M.log, M.hint, M.call, M.pos, M.valid
    local dist_between, vehicle_of, is_dead = M.dist_between, M.vehicle_of, M.is_dead
    local follow_blip, remove_blip, add_xp = M.follow_blip, M.remove_blip, M.add_xp

    V.bodies = {} :: { any } -- { ped, t, blip, claimed }
    local poll = 0.0
    local last_hint = -999.0
    local clock = 0.0

    local function forget(i: number)
        local b = V.bodies[i]
        remove_blip(b.blip)
        table.remove(V.bodies, i)
    end

    local function index_of(ped: string): number?
        for i, b in V.bodies do
            if b.ped == ped then return i end
        end
        return nil
    end

    -- A body to leave for the coroner. Returns false when the ped is gone or alive (the caller removes it as before).
    function V.leave_body(ped: string?, why: string?): boolean
        if ped == nil or not valid(ped) or not is_dead(ped) then return false end
        if index_of(ped) ~= nil then return true end
        if #V.bodies >= C.BODY_MAX then
            local oldest = V.bodies[1]
            if valid(oldest.ped) then V.delete_entity(oldest.ped) end
            forget(1)
        end
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        if V.keep_driver ~= nil then V.keep_driver(ped, false) end
        local b = { ped = ped, t = 0, blip = follow_blip(ped, C.COLOR_WHITE, "body"), claimed = false }
        table.insert(V.bodies, b)
        log(string.format("bodies: kept for the coroner (%s), %d on the map", tostring(why), #V.bodies))
        if clock - last_hint > 60 then
            last_hint = clock
            hint("DISPATCH", "Corps sur place. Demandez le coroner a la radio (Renforts et secours).", 7)
        end
        return true
    end

    -- Bodies within r of (x, y): ours first, then anyone else lying dead near the player.
    function V.bodies_near(me: string, x: number, y: number, r: number): { string }
        local out: { string } = {}
        local seen: { [string]: boolean } = {}
        for _, b in V.bodies do
            local bx, by = pos(b.ped)
            if bx ~= nil and valid(b.ped) and ((bx :: number) - x) ^ 2 + ((by :: number) - y) ^ 2 <= r * r then
                table.insert(out, b.ped)
                seen[b.ped] = true
            end
        end
        for _, ped in V.nearby_peds(me) do
            if ped ~= me and not seen[ped] and valid(ped) and is_dead(ped) and vehicle_of(ped) == nil then
                local px, py = pos(ped)
                if px ~= nil and ((px :: number) - x) ^ 2 + ((py :: number) - y) ^ 2 <= r * r then
                    table.insert(out, ped)
                    seen[ped] = true
                end
            end
        end
        return out
    end

    local function take(ped: string)
        local i = index_of(ped)
        if i ~= nil then forget(i) end
        if valid(ped) then
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
            V.delete_entity(ped)
        end
    end

    -- Bodies age out, are dropped when they vanish, and are removed when nobody comes for them.
    function V.update_bodies(me: string, dt: number)
        clock += dt
        poll -= dt
        if poll > 0 then return end
        local step = 1.0 - poll
        poll = 1.0
        for i = #V.bodies, 1, -1 do
            local b = V.bodies[i]
            b.t += step
            if not valid(b.ped) then
                forget(i)
            elseif not b.claimed and (b.t > C.BODY_KEEP_S or dist_between(me, b.ped) > C.BODY_FAR_M) then
                log("bodies: nobody collected one, removed")
                V.delete_entity(b.ped)
                forget(i)
            end
        end
    end

    -- gone: the script is unloading or the shift ends, so the bodies go with it
    function V.clear_bodies(gone: boolean)
        for _, b in V.bodies do
            remove_blip(b.blip)
            if valid(b.ped) then
                if gone then
                    V.delete_entity(b.ped)
                else
                    call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", M.handle_buf(b.ped))
                end
            end
        end
        V.bodies = {}
    end

    -- The examiner's job once the van has stopped (called by the scene unit update in its "work" phase).
    -- Steps: out -> walk -> examine -> (next body) -> back -> board -> gone.
    function V.coroner_work(sc: any, u: any, me: string, dt: number)
        u.task_t = (u.task_t or 99) + dt
        local again = u.task_t >= 3
        if again then u.task_t = 0 end
        if u.step == nil then
            call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", u.ped)
            u.targets = V.bodies_near(me, sc.x, sc.y, C.CORONER_RANGE_M)
            u.taken, u.index, u.t, u.task_t = 0, 1, 0, 99
            for _, ped in u.targets do
                local i = index_of(ped)
                if i ~= nil then V.bodies[i].claimed = true end
            end
            if #u.targets == 0 then
                hint("CORONER", "Aucun corps a emporter ici.", 5)
                u.step = "back"
            else
                u.step = "walk"
            end
            log(string.format("coroner: %d bod%s to collect", #u.targets, if #u.targets == 1 then "y" else "ies"))
            return
        end
        if u.step == "walk" then
            local body = u.targets[u.index]
            if body == nil or not valid(body) then
                u.index += 1
                if u.targets[u.index] == nil then u.step, u.t, u.task_t = "back", 0, 99 end
                return
            end
            if again then call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", u.ped, body, 20000, 1.6, 1.2) end
            if dist_between(u.ped, body) < 2.2 or u.t > C.CORONER_WALK_S then
                call("TASK::TASK_TURN_PED_TO_FACE_ENTITY", "h,h,i32,f32,f32,f32->", u.ped, body, -1, 0.0, 0.0, 0.0)
                u.step, u.t = "examine", 0
            end
            return
        end
        if u.step == "examine" then
            if u.t < C.CORONER_EXAMINE_S then return end
            take(u.targets[u.index])
            u.taken += 1
            u.index += 1
            u.t, u.task_t = 0, 99
            u.step = if u.targets[u.index] ~= nil then "walk" else "back"
            return
        end
        if u.step == "back" then
            if again then call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", u.ped, u.car, 20000, 2.0, 1.4) end
            if dist_between(u.ped, u.car) < 4 or u.t > 15 then
                call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", u.ped, u.car, 20000, -1, 1.0, 1)
                u.step, u.t = "board", 0
            end
            return
        end
        if u.step == "board" then
            if vehicle_of(u.ped) == u.car or u.t > 8 then
                if vehicle_of(u.ped) ~= u.car then call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", u.ped, u.car, -1) end
                if u.taken == 1 then
                    hint("CORONER", "Le corps a ete emporte par le coroner.", 5)
                elseif u.taken > 1 then
                    hint("CORONER", string.format("%d corps ont ete emportes par le coroner.", u.taken), 5)
                end
                if u.taken > 0 then add_xp(10, "scene remise au coroner") end
                log(string.format("coroner: %d taken, leaving", u.taken))
                u.step = "gone"
            end
        end
    end
end
