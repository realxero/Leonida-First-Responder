-- Optional aerial support for the coordinated pursuit. No repeated helicopter
-- requests: if the models or an unobstructed approach are unavailable, the
-- ground units continue the mission.
return function(M: any)
    local V, call, pos, valid = M.V, M.call, M.pos, M.valid
    local pilot_model = "0x7D2042290C6283EF" -- vise-validate: model-hash; Vice City police pilot
    local heli_model = "0x58FC7079F9A30ABA" -- vise-validate: model-hash; Police Maverick
    local late_cleanup = nil
    local NO_ENTITY = string.rep("\0", 16) -- a null 16-byte handle (no target vehicle / ped)
    -- TASK_HELI_CHASE is untested in GTA VI. TASK_HELI_MISSION with mission 4 (fly to a point) was seen working in
    -- game by the gta6-mod-team notes (ViceHook test "drive", 2026-12-18): 21 cells, the last two vectors new in VI.
    -- When the chase task does not bring the helicopter closer, it is sent to a point above the suspect instead,
    -- again every few seconds.
    local GOTO_SIG = "h,h,h,h,v3,i32,f32,f32,f32,i32,f32,i32,v3,v3->"
    local CHASE_STUCK_S = 6 -- not closing in for this long (and still far): switch to the fly-to-point task
    local CHASE_FAR_M = 120
    local HOVER_M = 35 -- height above the suspect
    -- A crew asked for just before a script reload appears after the old version is gone. What was asked, and who was
    -- there before, is kept in storage "air_pending" until both have been found; the next version removes them.
    local pending_saved = false
    local function forget_pending()
        if pending_saved then
            pending_saved = false
            vise.storage.remove("air_pending")
        end
    end

    local function matching(list: { string }, known: any, model: string, job: any, range: number): string?
        local best, score = nil, math.huge
        for _, h in list do
            if not known[h] and valid(h) then
                local ok, actual = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
                local x, y, z = pos(h)
                if ok and type(actual) == "string" and actual:upper() == model:upper() and x ~= nil and y ~= nil and z ~= nil then
                    local d = (x - job.x)^2 + (y - job.y)^2
                    if d < range^2 and d < score and math.abs(z - job.z) < 70 then best, score = h, d end
                end
            end
        end
        return best
    end

    local function known(list: { string }): any
        local set = {}
        for _, h in list do set[h] = true end
        return set
    end

    local function save_pending(job: any, me: string)
        local peds, cars = {}, {}
        for h in job.ped_known do table.insert(peds, V.hex(h)) end
        for _, h in M.nearby_vehicles(me) do table.insert(cars, V.hex(h)) end
        pending_saved = true
        vise.storage.set("air_pending", { x = job.x, y = job.y, z = job.z, peds = peds, cars = cars })
    end

    local first_update = true
    local function take_over_pending()
        first_update = false
        local old = vise.storage.get("air_pending")
        if type(old) ~= "table" then return end
        pending_saved = true
        if type(old.x) ~= "number" or type(old.y) ~= "number" or type(old.z) ~= "number" or not V.same_session() then
            forget_pending()
            return
        end
        local job = { x = old.x, y = old.y, z = old.z, ped_known = {}, car_known = {} }
        for _, t in old.peds or {} do local h = V.unhex(t); if h ~= nil then job.ped_known[h] = true end end
        for _, t in old.cars or {} do local h = V.unhex(t); if h ~= nil then job.car_known[h] = true end end
        late_cleanup = { job = job, t = 8, poll = 0 }
    end

    -- also called when the script goes away: an aircraft in the air would stay there without anyone to steer it
    function V.clear_air_support(me: string?)
        V.air_support_want = false
        local job = V.air_support
        V.air_support = nil
        if job == nil then return end
        if me ~= nil and job.pilot == nil and job.ped_known ~= nil then
            job.pilot = matching(V.nearby_peds(me), job.ped_known, pilot_model, job, 12)
        end
        if me ~= nil and job.heli == nil and job.car_known ~= nil then
            job.heli = matching(M.nearby_vehicles(me), job.car_known, heli_model, job, 30)
        end
        if job.blip ~= nil then M.remove_blip(job.blip) end
        if job.pilot ~= nil then
            if V.scene_friendly ~= nil then V.scene_friendly[job.pilot] = nil end
            if valid(job.pilot) then V.delete_entity(job.pilot) end
        end
        if job.heli ~= nil and valid(job.heli) then V.delete_entity(job.heli) end
        if (job.ped_known ~= nil and job.pilot == nil) or (job.car_known ~= nil and job.heli == nil) then
            late_cleanup = { job = job, t = 6, poll = 0 }
        else
            forget_pending()
        end
        M.log("air support: cleared")
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", pilot_model)
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", heli_model)
    end

    local function unavailable(me: string, text: string, why: string)
        M.log("air support: " .. why)
        M.hint("RADIO", text, 5)
        V.clear_air_support(me)
    end

    local function fly_to_target(job: any): boolean
        local x, y, z = pos(job.target)
        if x == nil or y == nil or z == nil then return false end
        return V.ai("air_support", "TASK::TASK_HELI_MISSION", GOTO_SIG, job.pilot, job.heli, NO_ENTITY, NO_ENTITY,
            x, y, z + HOVER_M, 4, 35.0, 15.0, -1.0, 40, -1.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    end

    local function night(): boolean
        local ok, hour = call("CLOCK::GET_CLOCK_HOURS", "->i32")
        return ok and type(hour) == "number" and (hour >= 20 or hour < 6)
    end

    local function spawn_point(me: string): any
        local x,y,z = pos(me)
        if x == nil or y == nil or z == nil then return nil end
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", M.vehicle_of(me) or me)
        if not ok or type(fx) ~= "number" or type(fy) ~= "number" then return nil end
        local cars = M.nearby_vehicles(me)
        for _, distance in { 42, 52, 62 } do
            for _, side in { -14, 14, 0 } do
                local ax, ay = x - fx * distance + fy * side, y - fy * distance - fx * side
                local gz = V.ground_z(ax, ay, z)
                if gz ~= nil and V.is_on_road(ax, ay, gz) and not V.spawn_in_view(ax, ay, gz + 20) then
                    local clear = true
                    for _, car in cars do
                        local cx, cy = pos(car)
                        if cx ~= nil and cy ~= nil and (cx-ax)^2 + (cy-ay)^2 < 9^2 then clear = false; break end
                    end
                    if clear then return { x=ax, y=ay, z=gz+0.8, h=math.atan2(-fx,fy), phase="load", t=0, poll=0 } end
                end
            end
        end
        return nil
    end

    function V.update_air_support(me: string, dt: number)
        if first_update then take_over_pending() end
        if late_cleanup ~= nil then
            local cleanup = late_cleanup
            local job = cleanup.job
            cleanup.t -= dt
            cleanup.poll -= dt
            if cleanup.poll <= 0 then
                cleanup.poll = 0.4
                if job.pilot == nil and job.ped_known ~= nil then
                    job.pilot = matching(V.nearby_peds(me), job.ped_known, pilot_model, job, 12)
                    if job.pilot ~= nil then V.delete_entity(job.pilot) end
                end
                if job.heli == nil and job.car_known ~= nil then
                    job.heli = matching(M.nearby_vehicles(me), job.car_known, heli_model, job, 30)
                    if job.heli ~= nil then V.delete_entity(job.heli) end
                end
                if cleanup.t <= 0 or ((job.pilot ~= nil or job.ped_known == nil) and (job.heli ~= nil or job.car_known == nil)) then
                    late_cleanup = nil
                    forget_pending()
                end
            end
        end
        local stop = M.stop()
        if not M.on_duty() or stop == nil or stop.stage ~= "pursuit" or stop.foot or not valid(stop.vehicle) then
            if V.air_support ~= nil or V.air_support_want then V.clear_air_support(me) end
            return
        end
        local job = V.air_support
        if job == nil then
            if not V.air_support_want or late_cleanup ~= nil then return end
            V.air_support_wait = (V.air_support_wait or 0) - dt
            if V.air_support_wait > 0 then return end
            V.air_support_wait = 2
            for _, b in V.backups or {} do
                if b.phase == "load" or b.phase == "find_car" or b.phase == "find_ped" or b.phase == "crew" then return end
            end
            V.air_support_want = false
            job = spawn_point(me)
            if job == nil then
                M.log("air support: no suitable spawn point")
                M.hint("RADIO", "Unite aerienne indisponible : aucune zone de decollage degagee pres de vous.", 5)
                return
            end
            V.air_support = job
            job.target = stop.vehicle
            call("STREAMING::REQUEST_MODEL", "u64->", pilot_model)
            call("STREAMING::REQUEST_MODEL", "u64->", heli_model)
        end
        if job.target ~= stop.vehicle then V.clear_air_support(me); return end
        job.t += dt
        job.poll -= dt
        if job.poll > 0 then return end
        job.poll = if job.phase == "flight" then 1.5 else 0.15
        if job.phase == "flight" then
            if not valid(job.heli) or not valid(job.pilot) or M.is_dead(job.pilot) or M.vehicle_of(job.pilot) ~= job.heli then
                unavailable(me, "Unite aerienne : appareil perdu.", "aircraft or pilot lost"); return
            end
            if M.dist_between(me, job.heli) > 400 then
                unavailable(me, "Unite aerienne : visuel perdu, retour a la base.", "more than 400 m away"); return
            end
            -- is the helicopter closing in? (polled every 1.5 s)
            local d = M.dist_between(job.heli, job.target)
            if job.mode == "chase" then
                if d > CHASE_FAR_M and d > (job.last_d or math.huge) - 3 then
                    job.stuck = (job.stuck or 0) + 1.5
                else
                    job.stuck = 0
                end
                job.last_d = d
                if job.stuck >= CHASE_STUCK_S and fly_to_target(job) then
                    job.mode, job.t = "goto", 0
                    M.log(string.format("air support: chase task not closing in (%.0f m), flying to the suspect instead", d))
                end
            end
            if job.t >= (if job.mode == "goto" then 3 else 4) then
                job.t = 0
                if job.mode == "goto" then
                    fly_to_target(job)
                else
                    V.ai("air_support", "TASK::TASK_HELI_CHASE", "h,h,v3->", job.pilot, job.target, 0, 0, HOVER_M)
                end
            end
            return
        end
        if job.t > 7 then
            unavailable(me, "Unite aerienne indisponible pour le moment.", "timed out at " .. job.phase); return
        end
        if job.phase == "load" then
            local _, a = call("STREAMING::HAS_MODEL_LOADED", "u64->b", pilot_model)
            local _, b = call("STREAMING::HAS_MODEL_LOADED", "u64->b", heli_model)
            if a ~= true or b ~= true then return end
            job.ped_known = known(V.nearby_peds(me))
            save_pending(job, me)
            local ok, taken = pcall(V.create_ped, pilot_model, job.x, job.y, job.z, job.h)
            if not ok or taken ~= 1 then unavailable(me, "Unite aerienne indisponible pour le moment.", "pilot spawn refused"); return end
            job.phase, job.t = "pilot", 0
        elseif job.phase == "pilot" then
            local ped = matching(V.nearby_peds(me), job.ped_known, pilot_model, job, 12)
            if ped == nil then return end
            job.pilot = ped
            V.show_spawned_ped(ped)
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
            V.keep_driver(ped, true)
            V.scene_friendly = V.scene_friendly or {}
            V.scene_friendly[ped] = true
            job.car_known = known(M.nearby_vehicles(me))
            local ok, taken = call("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", heli_model, job.x, job.y, job.z+18, job.h)
            if not ok or taken ~= 1 then unavailable(me, "Unite aerienne indisponible pour le moment.", "helicopter spawn refused"); return end
            job.phase, job.t = "heli", 0
        elseif job.phase == "heli" then
            local heli = matching(M.nearby_vehicles(me), job.car_known, heli_model, job, 30)
            if heli == nil then return end
            job.heli = heli
            forget_pending()
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", heli, true, true)
            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", heli, true)
            call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", heli, job.x, job.y, job.z+38, false, false, false, 0.0)
            call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", heli, true)
            call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", job.pilot, heli, -1)
            call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", heli, true, true, false)
            call("VEHICLE::SET_HELI_BLADES_FULL_SPEED", "h->", heli)
            job.phase, job.t = "board", 0
        elseif job.phase == "board" and M.vehicle_of(job.pilot) == job.heli then
            V.keep_driver(job.pilot, false)
            if not V.ai("air_support", "TASK::TASK_HELI_CHASE", "h,h,v3->", job.pilot, job.target, 0, 0, HOVER_M) then
                unavailable(me, "Unite aerienne indisponible pour le moment.", "chase task refused"); return
            end
            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", job.heli, false)
            job.phase, job.t, job.mode = "flight", 0, "chase"
            if night() then -- the searchlight on the suspect at night (sig from VISE's catalogue: h,b,b,b)
                pcall(vise.native.call, "VEHICLE::SET_VEHICLE_SEARCHLIGHT", "h,b,b,b->", job.heli, true, true, false)
            end
            job.blip = M.mark(job.heli)
            M.hint("RADIO", "Unite aerienne : visuel sur le suspect.", 6)
            if V.say ~= nil then V.say({ "air_tracking" }, true) end
            M.log("air support: Police Maverick is tracking the pursuit")
            call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", pilot_model)
            call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", heli_model)
        end
    end
end
