-- Leonida First Responder: accident scene (a call with a staged scene, not a suspect), tow truck and
-- ambulance. Part of leonida_responder.luau; the main script calls the returned function once.
--
-- The accident is built from two real traffic cars near the player (no spawn needed): the
-- second car is moved against the first, both are frozen where they stand, damaged
-- (engine health) and the drivers get out and wait beside them. The player talks to both
-- drivers (what happened, ID, breath test, injuries), examines the scene, cites the
-- driver at fault, and asks for an ambulance and a tow truck. Those two units are spawned
-- 40 m behind the scene (VISE::_CREATE_VEHICLE / _CREATE_PED, as the backup unit), drive up
-- with TASK_VEHICLE_DRIVE_TO_COORD, work for a while and leave. A tow truck that cannot be
-- spawned still takes the cars (they are deleted after a delay). Experimental, untested.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local GameUI = M.GameUI
    local log, hint, call, pos, valid = M.log, M.hint, M.call, M.pos, M.valid
    local dist_between, vehicle_of, is_dead, handle_buf = M.dist_between, M.vehicle_of, M.is_dead, M.handle_buf
    local follow_blip, remove_blip, driver_of, rand, pick = M.follow_blip, M.remove_blip, M.driver_of, M.rand, M.pick
    local add_xp, make_record, is_cop_quiet = M.add_xp, M.make_record, M.is_cop_quiet

    C.SCENE_TALK_M = 4.5 -- walk this close to a driver and the stop key talks
    C.SCENE_MAX_S = 900 -- a scene nobody clears is reassigned after this
    C.SCENE_ABANDON_M = 350
    C.SCENE_UNIT_BEHIND_M = 40
    C.SCENE_TOW_DELAY_S = 30
    C.SCENE_EMS_DELAY_S = 20
    C.SCENE_TOW_WORK_S = 7
    C.SCENE_EMS_WORK_S = 15
    C.SCENE_FINE = 350
    C.VAN_DELAY_S = 2
    C.VAN_MIN_M, C.VAN_WANT_M, C.VAN_MAX_M = 80, 110, 180 -- the transport starts this far away and drives up
    C.VAN_BOARD_S = 15 -- a walk or boarding step that takes longer is forced
    C.VAN_STUCK_S = 6 -- standing this long on the way: moved to a nearer road point
    C.VAN_SEAT = 1 -- rear seat
    C.VAN_MODEL = "0x6D2E53BDC0867BE1" -- vise-validate: model-hash; '98 Declasse Burrito
    -- Library Vehicle-options.csv: factory configuration 67 of the Burrito (police livery), slot and part
    -- first: white base paint (PAINT1; item read from a car in game), else the game picks a colour
C.VAN_PARTS = { { 0xFDB508CB, 0xBF536A49 }, { 0x3F7F3587, 0x5264ED3A }, { 0xD418625E, 0x05387FDE }, { 0xE6190438, 0x00D34C67 }, { 0x5FBD8E4D, 0x080175B2 },
        { 0x85BE39BE, 0x56544852 }, { 0xA239AC32, 0x65BFE5E1 }, { 0xC98DBEA6, 0x84D34F89 }, { 0x814A6407, 0xABAFCCFF },
        { 0xE2F7859B, 0xB980334C }, { 0x805D8F10, 0x8CBAE860 }, { 0x07BE9004, 0x05DDEC30 }, { 0xDDB76582, 0x4EA635DB } }
    -- the '80 Yankee gets a random body (a box truck in game). Library Vehicle-options.csv: factory configuration 1, truck bed,
-- footboard and side guard. Which bed is the wrecker is not named there: not confirmed in game yet.
C.TOW_PARTS = { { 0x1C9DD6FE, 0x68A0F7A2 }, { 0x428C78D4, 0xC5B4142F }, { 0xE8EA14FC, 0xCA4EF52A } }
-- vise-validate: model-hash (vehicle catalog of vise-menu: Declasse Ambulance, '80 Interstate Yankee tow truck)
    C.EMS_MODEL = "0x3B0670BEA7102573" -- vise-validate: model-hash
    C.TOW_MODEL = "0xA8E5B3B75595F855" -- vise-validate: model-hash; Rubble tow truck
    C.MEDIC_PED = "0x7462BBDCEB2B8C3B" -- vise-validate: model-hash; s_m_x_aa_medicalstaff_00
    C.TOW_PED = "0x4A2710A23AF0756A" -- vise-validate: model-hash; s_m_x_aa_towtruckdriver_00 (vise-menu ped catalog)
    -- Coroner: GTA VI has no coroner van; a white Vapid Speedo with medical staff stands in for the medical examiner.
    C.CORONER_MODEL = "0xFBE64412FD712CE6" -- vise-validate: model-hash; speedo (MurmurHash3 x64 low 64 bits, as the others)
    C.CORONER_DELAY_S = 25
    C.CORONER_EXAMINE_S = 5 -- seconds spent at each body
    C.CORONER_WALK_S = 20 -- a walk to a body that takes longer is ended (the body is taken anyway)
    C.CORONER_RANGE_M = 70 -- bodies this close to where the coroner was called are collected
    C.BODY_MAX = 12 -- bodies kept for the coroner at once
    C.BODY_KEEP_S = 900 -- a body nobody collects is removed after this...
    C.BODY_FAR_M = 300 -- ...or once you are this far away

    require("leonida_responder/missions/coroner")(M) -- bodies and the coroner unit's job

    V.scene = nil :: any
    V.scene_near = nil :: any -- the driver the player stands next to (talk key)

    local function delete(h: string?)
        if h ~= nil and valid(h) then
            V.keep_driver(h, false)
            V.delete_entity(h)
        end
    end

    local function release_ped(h: string?)
        if h ~= nil and valid(h) and not is_dead(h) then
            V.keep_driver(h, false)
            call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(h))
        end
    end

    -- ---------------------------------------------------------------------
    -- Service units (ambulance, tow truck)
    -- ---------------------------------------------------------------------
    local function find_near(list: { string }, model: string, x: number, y: number, r: number, want_empty: boolean, skip: { [string]: boolean }?): string?
        for _, h in list do
            local ok_m, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
            if ok_m and type(m) == "string" and m:upper() == model:upper() and not (skip ~= nil and skip[h]) then
                local hx, hy = pos(h)
                if hx ~= nil and ((hx :: number) - x) ^ 2 + ((hy :: number) - y) ^ 2 < r * r then
                    if not want_empty or driver_of(h) == nil then
                        return h
                    end
                end
            end
        end
        return nil
    end

    local function lights_on(car: string)
        local ok, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", car)
        if ok and on ~= true then
            call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS", "h,b->", car, true) -- toggle
        end
        pcall(vise.native.call, "VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE", "h,i32,i32,i32->", car, 1, 0, 0)
        call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", car, true)
    end

    local function end_unit(u: any, gone: boolean)
        if u.dress ~= nil then V.shop_dress_cancel(u.dress) end
        remove_blip(u.blip)
        for _, m in { u.model, u.ped_model } do
            if m ~= nil then
                call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", m)
            end
        end
        if gone or not u.ready or u.car == nil or u.ped == nil or not valid(u.car) or not valid(u.ped) then
            delete(u.ped)
            delete(u.car)
        else
            call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", u.car, false)
            V.ai("release", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", u.ped, u.car, 12.0, C.STYLE_NORMAL, false)
            V.keep_driver(u.ped, false)
            call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(u.ped))
            call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", handle_buf(u.car))
        end
    end

    -- a unit on its way: waits `delay` s (the ETA), then spawns behind the scene and drives up
    local function new_unit(sc: any, role: string)
        local d = if role == "ems" then { C.SCENE_EMS_DELAY_S, C.EMS_MODEL, C.MEDIC_PED, "Une ambulance" }
            elseif role == "van" then { C.VAN_DELAY_S, C.VAN_MODEL, C.GHOST_MODEL, "Transport de prisonniers" }
            elseif role == "coroner" then { C.CORONER_DELAY_S, C.CORONER_MODEL, C.MEDIC_PED, "Le coroner" }
            else { C.SCENE_TOW_DELAY_S, C.TOW_MODEL, C.TOW_PED, "Une depanneuse" }
        local u: any = { role = role, phase = "wait", t = 0, delay = d[1], model = d[2], ped_model = d[3], task_t = 99 }
        sc.units[role] = u
        hint("DISPATCH", if role == "van" then d[4] .. " est en route."
            else string.format("%s est en route, environ %d secondes.", d[4], u.delay), 6)
        V.say({ "j_enroute" })
        return u
    end

    -- A unit that cannot be sent is a failure, said out loud (2026-12-14: the old "fake" finish removed the cars after a delay as if
    -- a truck had come, which hid that nothing was ever spawned). Nothing is towed / treated, the request can be made again.
    local function fail_unit(sc: any, u: any, text: string)
        log(string.format("scene: %s unit FAILED in phase '%s' after %.1f s: %s", u.role, tostring(u.phase), u.t, text))
        end_unit(u, true)
        u.car, u.ped = nil, nil
        u.phase = "failed"
        if sc.units[u.role] == u then
            sc.units[u.role] = nil -- the menu offers it again
        end
        hint("DISPATCH", string.format("Aucun %s n'a pu etre envoye (%s). Reessayez dans un instant.",
            if u.role == "tow" then "vehicule de depannage" elseif u.role == "van" then "transport de detenus"
                elseif u.role == "coroner" then "coroner" else "ambulance", text), 6)
    end

    local function tow_away(sc: any)
        for _, a in sc.actors do
            if a.car ~= nil and valid(a.car) then
                -- a stopped car that was let go meanwhile is somewhere else: never delete it there
                local cx, cy = pos(a.car)
                if sc.service and cx ~= nil and ((cx :: number) - sc.x) ^ 2 + ((cy :: number) - sc.y) ^ 2 > 30 * 30 then
                    log("service: tow: the car has left, nothing removed")
                    hint("DISPATCH", "Depanneuse : cette voiture est deja partie.", 4)
                    return
                end
                if V.detach_car ~= nil and not V.detach_car(a.car) then
                    hint("DISPATCH", "Faites sortir le conducteur avant le remorquage.", 5)
                    return
                end
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", a.car, false)
                delete(a.car)
                a.car = nil
            end
        end
        sc.towed = true
        if sc.service and sc.rec ~= nil and V.judge_impound ~= nil then
            V.judge_impound(sc.rec, sc.x, sc.y, sc.custody) -- impound reason, XP and the lot (carriere/booking.luau)
            return
        end
        hint("DISPATCH", if sc.service then "La voiture a ete remorquee." else "Les deux voitures ont ete remorquees.", 4)
    end

    local function treat(sc: any)
        if sc.service then
            sc.heal()
            return
        end
        for _, a in sc.actors do
            if a.injured then
                a.treated = true
            end
        end
        sc.ems_done = true
        hint("PARAMEDICAUX", "Le conducteur blesse a ete soigne sur place.", 5)
    end

    local function update_unit(sc: any, u: any, me: string, dt: number)
        u.t += dt
        if u.phase == "wait" then
            if u.t < u.delay then
                return
            end
            -- on a road close to the PLAYER: the game's nearby lists (where the new vehicle is picked up) only reach 50-66 m
            local sx, sy, sz, sh, how = V.unit_spot(me)
            if sx == nil then
                -- on foot with no traffic near: a road point of the trail 15-45 m away (the unit must start close to be found)
                local mx0, my0 = pos(me)
                if mx0 ~= nil then
                    local best = V.trail_spot(mx0 :: number, my0 :: number)
                    if best ~= nil then
                        sx, sy, sz, how = best[1], best[2], best[3] + 0.3, "at a road point of your trail"
                        sh = math.atan2(-((mx0 :: number) - best[1]), (my0 :: number) - best[2])
                    end
                end
            end
            if sx == nil then
                fail_unit(sc, u, tostring(how))
                return
            end
            u.x, u.y, u.z, u.h = sx :: number, sy :: number, sz :: number, sh :: number
            u.far = if u.role == "van" then V.far_road_spot(me, C.VAN_WANT_M, C.VAN_MIN_M, C.VAN_MAX_M) elseif u.role == "tow" then V.far_road_spot(me, 60, 40, 90) else V.far_road_spot(me) -- the unit starts there and drives up (needs some road driven first)
            u.known = {}
            for _, v in M.nearby_vehicles(me) do
                u.known[v] = true
            end
            for _, p in V.nearby_peds(me) do
                u.known[p] = true
            end
            call("STREAMING::REQUEST_MODEL", "u64->", u.model)
            call("STREAMING::REQUEST_MODEL", "u64->", u.ped_model)
            u.phase, u.t = "load", 0
            local mx, my = pos(me)
            log(string.format("scene: %s unit: spawn spot %s, %.0f m from you, models requested (%s / %s)", u.role, tostring(how),
                if mx ~= nil then math.sqrt((u.x - (mx :: number)) ^ 2 + (u.y - (my :: number)) ^ 2) else -1, u.model, u.ped_model))
            return
        end
        if u.phase == "load" then
            local ok_l, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", u.model)
            local ok_p, ped_loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", u.ped_model)
            if ok_l and loaded == true and ok_p and ped_loaded == true then
                local ok, taken = pcall(vise.native.call, "VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", u.model, u.x, u.y, u.z, u.h)
                if ok and taken == 0 then
                    return
                end
                if ok and taken == 1 then
                    u.phase, u.t = "find_car", 0
                    log(string.format("scene: %s unit: models loaded, vehicle request taken by the game", u.role))
                    return
                end
                fail_unit(sc, u, "the game refused the vehicle (" .. tostring(if ok then taken else "error") .. ")")
            elseif u.t > 8 then
                fail_unit(sc, u, string.format("model did not load (vehicle %s, driver %s)", tostring(ok_l and loaded), tostring(ok_p and ped_loaded)))
            end
            return
        end
        if u.phase == "find_car" then
            local cars = M.nearby_vehicles(me)
            local car = find_near(cars, u.model, u.x, u.y, 30, true, u.known)
            if car ~= nil then
                u.car = car
                V.stage_unit_vehicle(car, true)
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
                for _, ped in V.nearby_peds(me) do
                    u.known[ped] = true
                end
                local cx, cy, cz = pos(car)
                if cx ~= nil then
                    u.x, u.y, u.z = cx :: number, cy :: number, cz :: number -- it may have snapped to a lane
                end
                local ok, taken = pcall(V.create_ped, u.ped_model, u.x + 2.5, u.y, u.z + 0.3, 0.0)
                if ok and taken == 1 then
                    u.phase, u.t = "find_ped", 0
                    log(string.format("scene: %s unit: vehicle found after the request, driver requested", u.role))
                    if u.far ~= nil then
                        local len = V.jump_to_far(car, u.far, me)
                        V.stage_unit_vehicle(car, true)
                        u.jumped = true
                        log(string.format("scene: %s unit: moved to a road point %.0f m away", u.role, len))
                    end
                else
                    fail_unit(sc, u, "the game refused the driver (" .. tostring(if ok then taken else "error") .. ")")
                end
            elseif u.t > 10 then
                fail_unit(sc, u, string.format("vehicle not found within 30 m of the spawn spot (list: %d cars, model anywhere in it: %s)",
                    #cars, tostring(find_near(cars, u.model, 0, 0, 1e9, false, u.known) ~= nil)))
            end
            return
        end
        if u.phase == "find_ped" then
            local peds = V.nearby_peds(me)
            local ped = find_near(peds, u.ped_model, u.x, u.y, 40, false, u.known)
            if ped ~= nil and vehicle_of(ped) == nil then
                u.ped = ped
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
                call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
                call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, false)
                V.keep_driver(ped, true)
                call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, u.car, -1)
                u.phase, u.t = "seat", 0
            elseif u.t > 10 then
                fail_unit(sc, u, string.format("driver not found within 40 m of the vehicle (list: %d people)", #peds))
            end
            return
        end
        if u.phase == "done" or u.phase == "failed" then
            return
        end
        if u.ped == nil or u.car == nil or not valid(u.ped) or not valid(u.car) or is_dead(u.ped) then
            fail_unit(sc, u, "unit lost")
            return
        end
        if u.phase == "seat" then
            if driver_of(u.car) == u.ped then
                call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", u.car, true, true, false)
                u.phase, u.t, u.task_t = "lights", 0, 99
            elseif u.t > 5 then
                fail_unit(sc, u, "driver did not take the seat")
            end
            return
        end
        if u.phase == "dress" then
            local okd, done = pcall(V.shop_dress_fast_step, u.dress, 1)
            if not okd then
                log("scene: " .. u.role .. " unit: fitting the parts failed: " .. tostring(done))
            end
            if not okd or done == true or u.t > 30 then
                V.shop_dress_cancel(u.dress) -- nothing to do when it is finished
                u.phase, u.t, u.dress = "lights", 0, nil
            end
            return
        end
        if u.phase == "lights" and u.role == "van" and not u.dressed then
            u.dressed = true
            V.shop_touched[u.car] = true
            local ops = {}
            for _, part in C.VAN_PARTS do
                table.insert(ops, { slot = part[1], item = part[2], replace = true })
            end
            u.dress, u.phase, u.t = { car = u.car, ops = ops, at = 1, fast = true }, "dress", 0
            return
        end
        if u.phase == "lights" then
            V.stage_unit_vehicle(u.car, false)
            call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", u.ped, true)
            if u.blip == nil then u.blip = follow_blip(u.car, C.COLOR_WHITE, u.role) end
            if u.role ~= "tow" and u.role ~= "coroner" then
                lights_on(u.car)
            end
            u.phase, u.t, u.log_t = "drive", 0, 0
            log(string.format("scene: %s unit: driving to the scene (car %s)", u.role,
                if V.hex ~= nil and type(u.car) == "string" then V.hex(u.car) else tostring(u.car)))
            return
        end
        local tx, ty, tz = sc.x - sc.fx * 12, sc.y - sc.fy * 12, sc.z
        if u.phase == "drive" and u.jumped and u.t < 6 and not u.checked then
            local _, _, cz = pos(u.car)
            if cz ~= nil and (cz :: number) < u.far[3] - 8 then
                u.checked = true
                call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", u.car, u.x, u.y, u.z + 0.3, false, false, false, 0.0)
                log("scene: " .. u.role .. " unit: the ground was not loaded at the far point, vehicle put back near you")
            end
        end
        if u.phase == "drive" then
            local d = math.huge
            local cx, cy = pos(u.car)
            if cx ~= nil then
                d = math.sqrt(((cx :: number) - tx) ^ 2 + ((cy :: number) - ty) ^ 2)
            end
            u.near = if d <= 25 and M.speed(u.car) < 1 then (u.near or 0) + dt else 0
            if d <= 10 or u.near >= 4 then
                call("VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", u.car, 8.0, 5, false, false)
                call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", u.car, true)
                u.phase, u.t = "work", 0
                log(string.format("scene: %s unit: arrived, %.0f m from the target", u.role, d))
                hint("RADIO", if u.role == "ems" then "Les ambulanciers sont sur place."
                    elseif u.role == "van" then "Le transport des prisonniers est la."
                    elseif u.role == "coroner" then "Le coroner est sur place." else "La depanneuse est sur place.", 4)
                return
            end
            -- in game 2026-12-17: the car stood 40 s at 0 m/s on the far point; its ground is loaded now, and if it
            -- still stands it starts again nearer. Every unit since 2026-12-22 (a tow truck stood 40 s the same way).
            if cx ~= nil then
                local _, _, cz = pos(u.car)
                call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", cx, cy, cz)
                u.stand = if M.speed(u.car) < 1 then (u.stand or 0) + dt else 0
                if u.stand > C.VAN_STUCK_S then
                    u.stand, u.hops = 0, (u.hops or 0) + 1
                    local nearer = V.far_road_spot(me, d * 0.6, 60, d - 30)
                    if u.hops > 2 or nearer == nil then
                        fail_unit(sc, u, "the car does not drive")
                        return
                    end
                    V.jump_to_far(u.car, nearer, me)
                    u.task_t = 99
                    log(string.format("scene: %s unit: standing %.0f m away, moved to a nearer road point", u.role, d))
                end
            end
            u.log_t = (u.log_t or 0) + dt
            if u.log_t >= 10 then
                u.log_t = 0
                log(string.format("scene: %s unit: %.0f m to go, %.0f s on the way, speed %.1f m/s", u.role, d, u.t, M.speed(u.car)))
            end
            if u.t > 120 then
                fail_unit(sc, u, string.format("could not reach the scene in 120 s, %.0f m short", d))
                return
            end
            u.task_t += dt
            if u.task_t >= 5 then
                u.task_t = 0
                V.ai("pull", "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
                    u.ped, u.car, tx, ty, tz, if d > 60 then 26.0 else 20.0, 1, 0, if u.role == "van" and d > 40 then C.STYLE_FLEE -- goes round traffic instead of queuing (70 s for 200 m in game)
                        else if d > 60 then C.STYLE_RUSHED else C.STYLE_NORMAL, 6.0, 12.0)
            end
            return
        end
        -- officer gets out, walks to the prisoner, leads them to the car, both get in
        if u.phase == "work" and u.role == "van" then
            local p = sc.prisoner
            if not valid(p) or is_dead(p) then
                fail_unit(sc, u, "no prisoner")
                return
            end
            local function walk(ped: string, to: string)
                call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, to, 20000, 1.2, 1.2)
            end
            u.task_t += dt
            local again = u.task_t >= 3
            if again then
                u.task_t = 0
            end
            if u.step == nil then
                call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", u.ped)
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p, false)
                u.step, u.t, u.task_t = "fetch", 0, 99
            elseif u.step == "fetch" then
                if again then
                    walk(u.ped, p)
                end
                if dist_between(u.ped, p) < 2.5 or u.t > C.VAN_BOARD_S then
                    u.step, u.t, u.task_t = "back", 0, 99
                    hint("OFFICIER", "Je les ai d'ici.", 4)
                    log("transport: officer has the prisoner")
                end
            elseif u.step == "back" then
                if again then
                    walk(u.ped, u.car)
                    walk(p, u.ped)
                end
                if dist_between(u.ped, u.car) < 4 or u.t > C.VAN_BOARD_S then
                    call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", p, u.car, 20000, C.VAN_SEAT, 1.0, 1)
                    call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", u.ped, u.car, 20000, -1, 1.0, 1)
                    u.step, u.t = "board", 0
                end
            elseif u.step == "board" then
                local p_in, o_in = vehicle_of(p) == u.car, vehicle_of(u.ped) == u.car
                if u.t >= C.VAN_BOARD_S and not u.forced then
                    u.forced = true
                    if not p_in then
                        call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p, u.car, C.VAN_SEAT)
                    end
                    if not o_in then
                        call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", u.ped, u.car, -1)
                    end
                elseif u.t >= C.VAN_BOARD_S + 2 and not p_in and not u.front then
                    u.front = true
                    log("transport: no rear seat, prisoner put in front")
                    call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p, u.car, 0)
                elseif (p_in and o_in) or u.t >= C.VAN_BOARD_S + 4 then
                    if not p_in then
                        V.delete_entity(p)
                    end
                    sc.picked_up()
                    log("transport: prisoner taken, car leaving")
                    end_unit(u, false)
                    u.phase = "done"
                    u.car, u.ped = nil, nil
                end
            end
            return
        end
        if u.phase == "work" and u.role == "coroner" then
            V.coroner_work(sc, u, me, dt)
            if u.step == "gone" then
                end_unit(u, false)
                u.phase = "done"
                u.car, u.ped = nil, nil
            end
            return
        end
        if u.phase == "work" then
            local work = if u.role == "tow" then C.SCENE_TOW_WORK_S else C.SCENE_EMS_WORK_S
            if u.t >= work then
                if u.role == "tow" then
                    tow_away(sc)
                else
                    treat(sc)
                end
                log("scene: " .. u.role .. " unit: job done, leaving")
                end_unit(u, false)
                u.phase = "done"
                u.car, u.ped = nil, nil
            end
        end
    end

    -- ---------------------------------------------------------------------
    -- The scene
    -- ---------------------------------------------------------------------
    C.SCENE_BLAME = {
        "He braked out of nowhere!",
        "The light was green for me, I swear.",
        "She cut me off, I had no time to react.",
        "I didn't even see them.",
    }

    local function new_actor(car: string, ped: string, at_fault: boolean): any
        local rec = make_record({ contraband = 0.05, warrant = 0.06 })
        if at_fault then
            if rand() < 0.28 then
                rec.bac = math.floor((0.09 + rand() * 0.09) * 100 + 0.5) / 100
                rec.dui = true
            end
            if rand() < 0.15 then
                rec.license = "Suspended"
            end
            rec.honest = rand() < 0.25
            rec.nervous = rand() < 0.7
        else
            rec.bac, rec.dui = 0.0, false
            rec.honest, rec.nervous = true, false
        end
        return { car = car, ped = ped, rec = rec, at_fault = at_fault, injured = false, treated = false,
            cited = false, out = false, told = false, examined = false }
    end

    function V.begin_scene(me: string, kind: any, _place: any?): boolean
        if V.scene ~= nil then
            return false
        end
        local mine = vehicle_of(me)
        local cands: { any } = {}
        for _, h in M.nearby_vehicles(me) do
            if h ~= mine and valid(h) and not V.is_backup_car(h) then
                local drv = driver_of(h)
                if drv ~= nil and drv ~= me and not is_cop_quiet(drv) then
                    local d = dist_between(me, h)
                    if d >= 8 and d <= 95 then
                        table.insert(cands, { h = h, drv = drv, d = d })
                    end
                end
            end
        end
        if #cands < 2 then
            log(string.format("scene: only %d usable cars near, no accident", #cands))
            return false
        end
        table.sort(cands, function(a: any, b: any): boolean return a.d < b.d end)
        local A, B = cands[1], cands[2]
        local ax, ay, az = pos(A.h)
        local ok_f, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", A.h)
        if ax == nil or not ok_f or type(fx) ~= "number" or type(fy) ~= "number" then
            return false
        end
        local f_x, f_y = fx :: number, fy :: number
        local heading = math.deg(math.atan2(-f_x, f_y))
        for _, c in { A, B } do
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", c.h, true, true)
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", c.drv, true, true)
            V.keep_driver(c.drv, true)
        end
        -- car B ends up against the back of car A, a little turned and to the right
        local bx = (ax :: number) - f_x * 6.2 + f_y * 0.4
        local by = (ay :: number) - f_y * 6.2 - f_x * 0.4
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", B.h, bx, by, (az :: number) + 0.3, false, false, false, 0.0)
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", B.h, heading + 7)
        -- not frozen yet (2026-12-13: a car frozen at the old height hung in the air): both cars drop onto their wheels
        -- first, settle() freezes them 0.6 s later
        for _, c in { A, B } do
            call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", c.h, false, true, true)
            call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", c.h, true)
            call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", c.h, false, 0, false)
        end
        call("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", A.h, 250.0)
        call("VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", B.h, 400.0)

        local rear = rand() < 0.7 -- B hit A from behind, else A backed into B
        local fault_i = if rear then 2 else 1
        local actors = {
            new_actor(A.h, A.drv, fault_i == 1),
            new_actor(B.h, B.drv, fault_i == 2),
        }
        -- somebody may be hurt, more likely the driver who is not at fault
        local hurt = if rand() < 0.65 then (if rand() < 0.7 then 3 - fault_i else fault_i) else 0
        if hurt > 0 then
            actors[hurt].injured = true
        end
        V.scene = {
            kind = kind, actors = actors, rear = rear, fault_i = fault_i, t = 0, phase = "settle",
            x = ax :: number, y = ay :: number, z = az :: number, fx = f_x, fy = f_y, heading = heading,
            units = {}, towed = false, ems_done = false, blip = follow_blip(A.h, C.COLOR_RED, "accident"), mistakes = 0,
        }
        log(string.format("scene: accident staged, %s, fault %d, hurt %d", if rear then "rear-end" else "reversed", fault_i, hurt))
        hint("ACCIDENT DE LA CIRCULATION", "Deux voitures sont entrees en collision. Parlez aux deux conducteurs.", 7)
        return true
    end

    local function actor_label(sc: any, i: number): string
        return sc.actors[i].rec.name
    end

    -- drivers get out through the door a moment after the cars were put in place
    -- (TASK_LEAVE_ANY_VEHICLE, group "leave"); anyone still inside after 5 s is warped out
    local function settle(sc: any)
        for _, a in sc.actors do
            if a.car ~= nil and valid(a.car) then
                call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", a.car, false, 0, false)
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", a.car, true)
            end
            if valid(a.ped) and not is_dead(a.ped) then
                V.keep_driver(a.ped, true)
                if not V.ai("leave", "TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", a.ped, 0, 0) then
                    call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", a.ped)
                    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", a.ped, false, false)
                end
            end
        end
        sc.phase, sc.t = "exiting", 0
    end

    local function finish_exit(sc: any)
        for _, a in sc.actors do
            if valid(a.ped) and not is_dead(a.ped) then
                if vehicle_of(a.ped) ~= nil then
                    call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", a.ped)
                    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", a.ped, false, false)
                    V.keep_driver(a.ped, true)
                end
                a.out = true
            end
            if a.car ~= nil and valid(a.car) then
                call("VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", a.car, 0, false, false)
            end
        end
        sc.phase = "active"
    end

    -- the scene ends: persons and cars are handed back to the game (frozen cars must be unfrozen!)
    function V.clear_scene(gone: boolean, why: string?)
        local sc = V.scene
        if sc == nil then
            return
        end
        if V.finish_incident_backups ~= nil then V.finish_incident_backups(sc) end
        V.scene, V.scene_near = nil, nil
        remove_blip(sc.blip)
        for _, a in sc.actors do
            if a.car ~= nil and valid(a.car) then
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", a.car, false)
                call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", a.car, false)
                call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", handle_buf(a.car))
            end
            release_ped(a.ped)
        end
        for _, u in sc.units do
            if u.phase ~= "done" and u.phase ~= "failed" and u.phase ~= "fake" and u.phase ~= "wait" then
                end_unit(u, gone)
            end
        end
        log("scene: cleared (" .. tostring(why) .. ")")
        if why ~= nil then
            hint("DISPATCH", why, 5)
        end
    end

    -- the player says the scene is done: rate what was done
    local function finish(sc: any)
        local fa = sc.actors[sc.fault_i]
        local xpv, notes = 30, {}
        if fa.cited then
            xpv += 40
            table.insert(notes, "right driver cited")
        else
            local wrong = false
            for i, a in sc.actors do
                if i ~= sc.fault_i and a.cited then
                    wrong = true
                end
            end
            if wrong then
                xpv -= 60
                table.insert(notes, "wrong driver cited")
            else
                V.change_rep(-2, "pas de citation lors d'un accident")
                table.insert(notes, "nobody cited")
            end
        end
        for _, a in sc.actors do
            if a.injured and not a.treated then
                xpv -= 50
                V.change_rep(-6, "laisse une personne blessee sans ambulance")
                table.insert(notes, "injured driver not treated")
                break
            elseif a.injured then
                xpv += 30
            end
        end
        if sc.towed then
            xpv += 20
        end
        log("scene: finished, " .. table.concat(notes, ", ") .. string.format(", %d XP", xpv))
        add_xp(xpv, "scene d'accident degagee")
        V.clear_scene(false, "Scene degagee. La depeche vous remercie, officier.")
        V.say({ "j_clear" })
    end

    local function cite(sc: any, i: number)
        local a = sc.actors[i]
        if a.cited then
            hint("CONTRAVENTION", a.rec.name .. " a deja une citation.", 4)
            return
        end
        a.cited = true
        local right = i == sc.fault_i
        V.note("ticket", right, right and a.examined)
        hint("CONTRAVENTION", string.format("%s : non-controle du vehicule ($%d).%s", a.rec.name, C.SCENE_FINE,
            if right then "" else " (the other driver was at fault)"), 6)
    end

    local function story(sc: any, i: number): string
        local a = sc.actors[i]
        local other = sc.actors[3 - i]
        local text: string
        if a.at_fault then
            text = if a.rec.honest then "J'ai regarde mon telephone pendant une seconde. C'est ma faute."
                else pick(C.SCENE_BLAME)
        elseif sc.rear then
            text = "J'ai ete arrete pour la lumiere et " .. other.rec.name .. " est entre directement dans mon dos."
        else
            text = other.rec.name .. " soudainement recule dans ma voiture. Je ne pouvais pas m'ecarter."
        end
        if a.injured then
            text ..= " (holds their neck)"
        end
        if a.rec.bac >= 0.05 and a.at_fault then
            text ..= " (smells of alcohol)"
        end
        if V.npc_say_text ~= nil then V.npc_say_text(a.ped, a.rec, text) end -- radio/npc_voice.luau
        return text
    end

    local function dialog(title: string, rows: { any }, opts: any): (boolean, string?)
        if V.radio_dialog ~= nil then return V.radio_dialog(title, rows, opts) end
        return GameUI.menu(rows, opts)
    end

    local function open_scene_menu(i: number)
        local sc = V.scene
        if sc == nil or V.talk_open then
            return
        end
        local a = sc.actors[i]
        local rows = {
            "Que s'est-il passe ?",
            "Demander le permis et les papiers",
            "Test d'alcoolemie",
            "Test de depistage",
            "Verifiez les blessures",
            "Examinez la scene",
            { text = "Envoyez une ambulance", enabled = sc.units.ems == nil and not sc.ems_done },
            { text = "Demander une depanneuse", enabled = sc.units.tow == nil and not sc.towed },
            { text = string.format("Verbaliser le conducteur ($%d)", C.SCENE_FINE), enabled = not a.cited },
            { text = "Arreter pour conduite en etat d'ivresse", enabled = a.rec.bac >= C.LEGAL_BAC and not a.arrested },
            "Cloturer l'intervention",
        }
        local ok, err = dialog("ENQUETE SUR LA SCENE", rows, {
            valid = function() return V.scene == sc and a.ped ~= nil end,
            reopen = function() open_scene_menu(i) end,
            on_select = function(index: number)
                V.talk_open = false
                local cur = V.scene
                if cur == nil or cur ~= sc then
                    return
                end
                if index == 1 then
                    a.told = true
                    hint(string.upper(a.rec.name), story(sc, i), 9)
                elseif index == 2 then
                    a.rec.checked = true
                    hint("VERIFICATION D'IDENTITE", V.id_text(a.rec), 12)
                    V.show_license(a.rec, a.ped)
                    V.radio_id(a.rec)
                elseif index == 3 then
                    V.breath_test(a.rec)
                elseif index == 4 then
                    V.drug_test(a.rec)
                elseif index == 5 then
                    if a.injured then
                        hint("BLESSURES", a.rec.name .. " a des douleurs au cou et une coupure a la tete. Il faut une ambulance.", 7)
                    else
                        hint("BLESSURES", a.rec.name .. " dit qu'ils ne sont pas blesses.", 5)
                    end
                elseif index == 6 then
                    for _, x in sc.actors do
                        x.examined = true
                    end
                    local n1, n2 = actor_label(sc, 1), actor_label(sc, 2)
                    if sc.rear then
                        hint("LA SCENE", string.format("L'avant du %s est ecrase et les traces de derapage se terminent derriere la voiture du %s. %s a frappe %s par derriere.",
                            n2, n1, n2, n1), 10)
                    else
                        hint("LA SCENE", string.format("L'arriere du %s est ecrase contre l'avant du %s et il n'y a aucune trace de derapage. %s sauvegarde dans %s.",
                            n1, n2, n1, n2), 10)
                    end
                elseif index == 7 then
                    new_unit(sc, "ems")
                elseif index == 8 then
                    new_unit(sc, "tow")
                elseif index == 9 then
                    cite(sc, i)
                elseif index == 10 then
                    a.arrested = true
                    V.note("arrest", a.rec.breath_tested == true)
                    add_xp(if a.rec.breath_tested then 80 else 20, "Arrestation pour conduite en etat d'ebriete lors d'un accident")
                    hint("ARRESTATION", a.rec.name .. " est emporte par transport.", 5)
                    release_ped(a.ped)
                    delete(a.ped)
                    a.ped = nil
                    V.scene_near = nil
                elseif index == 11 then
                    finish(sc)
                end
            end,
            on_cancel = function()
                V.talk_open = false
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("scene menu: " .. tostring(err))
        end
    end

    -- ---------------------------------------------------------------------
    -- Services on request (menu "Demander des renforts"): an ambulance comes to the officer, a tow truck takes the car of the
    -- current stop or of the last arrest. They reuse the scene units (same spawn, drive, work and leave steps) with a
    -- small scene of their own (V.services); one of each at a time.
    -- ---------------------------------------------------------------------
    V.services = {} :: { any }
    V.last_arrest_car = nil :: string?

    local function service_active(role: string): boolean
        for _, sv in V.services do
            if sv.units[role] ~= nil then
                return true
            end
        end
        return false
    end

    function V.request_service(me: string, role: string)
        if V.scene ~= nil and role ~= "coroner" then
            hint("DISPATCH", "Utilisez le menu scene lors de l'accident : parlez a un conducteur.", 5)
            return
        end
        if service_active(role) then
            hint("DISPATCH", if role == "ems" then "Une ambulance est deja en route."
                elseif role == "coroner" then "Le coroner est deja en route." else "Une depanneuse est deja en route.", 4)
            return
        end
        local x, y, z = pos(me)
        if x == nil then
            return
        end
        if role == "coroner" and #V.bodies_near(me, x :: number, y :: number, C.CORONER_RANGE_M) == 0 then
            log("service: coroner refused, no body nearby")
            hint("DISPATCH", "Aucun corps a proximite. Le coroner n'a rien a emporter.", 5)
            return
        end
        local target = nil :: string?
        if role == "tow" then
            local st = M.stop()
            if st ~= nil and not st.foot and st.vehicle ~= nil and valid(st.vehicle) then
                target = st.vehicle
                V.tow_rec, V.tow_custody = st.record, st.cuffed == true
            elseif V.last_arrest_car ~= nil and valid(V.last_arrest_car) and driver_of(V.last_arrest_car) == nil
                and dist_between(me, V.last_arrest_car) < 150 then
                target = V.last_arrest_car
                V.tow_rec, V.tow_custody = V.last_arrest_rec, true
            end
            if target == nil then
                log("service: tow refused, no pulled-over or arrested driver's car")
                hint("DISPATCH", "Pas de voiture a remorquer : arretez un conducteur ou arretez-le d'abord.", 5)
                return
            end
            x, y, z = pos(target)
            if x == nil then
                return
            end
        end
        local src = if target ~= nil then target else (vehicle_of(me) or me)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", src)
        if not ok or type(fx) ~= "number" or type(fy) ~= "number" then
            fx, fy = 0, 1
        end
        local sv: any = {
            service = true, t = 0, units = {}, towed = false, ems_done = false,
            x = x :: number, y = y :: number, z = z :: number, fx = fx :: number, fy = fy :: number,
            heading = math.atan2(-(fx :: number), fy :: number),
            actors = if target ~= nil then { { car = target } } else {},
            rec = if target ~= nil then V.tow_rec else nil, custody = V.tow_custody == true,
            heal = function()
                local ok_max, max_hp = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", me)
                if ok_max and type(max_hp) == "number" and max_hp > 0 then
                    call("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", me, max_hp,
                        "0x0000000000000000", "0x0000000000000000", false, false)
                end
                hint("PARAMEDICAUX", "Vous avez ete rafistole sur place.", 5)
            end,
        }
        table.insert(V.services, sv)
        new_unit(sv, role)
        log("service: " .. role .. " requested")
    end

    -- prisoner transport: the van comes to the prisoner, takes them and drives off
    function V.request_van(ped: string, picked_up: () -> ())
        local x, y, z = pos(ped)
        if x == nil then
            return
        end
        local sv: any = { service = true, t = 0, units = {}, actors = {}, prisoner = ped, picked_up = picked_up,
            x = x :: number, y = y :: number, z = z :: number, fx = 0, fy = 0 }
        table.insert(V.services, sv)
        new_unit(sv, "van")
        log("transport: van requested")
    end

    function V.van_coming(ped: string): boolean
        for _, sv in V.services do
            local u = sv.units.van
            if sv.prisoner == ped and u ~= nil and u.phase ~= "done" then
                return true
            end
        end
        return false
    end

    function V.update_services(me: string, dt: number)
        V.update_bodies(me, dt)
        local keep = {}
        for _, sv in V.services do
            local live = false
            for _, u in sv.units do
                update_unit(sv, u, me, dt)
                if u.phase ~= "done" and u.phase ~= "failed" then
                    live = true
                end
            end
            if live then
                table.insert(keep, sv)
            end
        end
        V.services = keep
    end

    function V.clear_services(gone: boolean)
        for _, sv in V.services do
            for _, u in sv.units do
                if u.phase ~= "done" and u.phase ~= "failed" and u.phase ~= "fake" and u.phase ~= "wait" then
                    end_unit(u, gone)
                end
            end
        end
        V.services = {}
        V.clear_bodies(gone)
    end

    -- Alt+B, LB + D-pad Down in the field, or the F4 service menu.
    function V.open_backup_menu(me: string)
        if V.talk_open or GameUI.is_menu_open() then
            return
        end
        if V.open_radio ~= nil and V.open_radio("support") then return end
        if V.open_backup_panel() then return end
        local s = M.stop()
        local car_stop = s ~= nil and not s.foot
        local ok, err = GameUI.menu({
            "Renforts de police",
            "Renfort SWAT",
            { text = "Unites de poursuite (2)", enabled = car_stop and s.stage == "pursuit" },
            { text = "Securiser la voie", enabled = V.can_secure(s) },
            "Ambulance",
            "Depanneuse",
            "Coroner",
        }, {
            on_select = function(index: number)
                V.talk_open = false
                if index == 1 then
                    V.want_unit = "assist"
                elseif index == 2 then
                    V.want_unit = "swat"
                elseif index == 3 then
                    V.want_unit = "chase"
                elseif index == 4 then
                    V.want_unit = "lane"
                elseif index == 5 then
                    V.want_service = "ems"
                elseif index == 6 then
                    V.want_service = "tow"
                elseif index == 7 then
                    V.want_service = "coroner"
                end
            end,
            on_cancel = function()
                V.talk_open = false
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("backup menu: " .. tostring(err))
        end
    end

    -- the stop key next to a driver of the scene
    function V.open_scene_talk()
        local sc = V.scene
        local near = V.scene_near
        if sc == nil or near == nil then
            return false
        end
        for i, a in sc.actors do
            if a == near then
                open_scene_menu(i)
                return true
            end
        end
        return false
    end

    -- the HUD block of an active scene
    function V.scene_hud(h: any, me: string)
        local sc = V.scene
        if sc == nil then
            return
        end
        h.head = "ACCIDENT DE LA CIRCULATION"
        local parts = {}
        local function unit_text(role: string, name: string, done: boolean)
            local u = sc.units[role]
            if done then
                table.insert(parts, V.locale.text(name .. " DONE"))
            elseif u ~= nil then
                table.insert(parts, V.locale.text(name .. (if u.phase == "work" then " ON SCENE" else " EN ROUTE")))
            end
        end
        unit_text("ems", "AMBULANCE", sc.ems_done)
        unit_text("tow", "TOW", sc.towed)
        local px, py = pos(me)
        local dm = if px ~= nil then math.sqrt(((px :: number) - sc.x) ^ 2 + ((py :: number) - sc.y) ^ 2) else 0
        h.sub = if #parts > 0 then table.concat(parts, "  ·  ") else nil
        h.dist = V.fmt_dist(dm)
        if V.scene_near ~= nil then
            local near: any = V.scene_near
            h.status = "Parlez a " .. near.rec.name
            h.prompt = { key = if V.pad then "talk" else "stop", label = "Parler au conducteur" }
        else
            h.status = "Approchez-vous des conducteurs a cote des voitures"
        end
        h.prompt2 = { key = "finish", label = "Quitter l'appel" }
    end

    function V.update_scene(me: string, dt: number)
        if V.want_service ~= nil then
            local role = V.want_service
            V.want_service = nil
            V.request_service(me, role)
        end
        V.update_services(me, dt)
        local sc = V.scene
        if sc == nil then
            return
        end
        sc.t += dt
        if sc.phase == "settle" then
            if sc.t >= 0.6 then
                settle(sc)
            end
            return
        end
        if sc.phase == "exiting" then
            local all_out = true
            for _, a in sc.actors do
                if valid(a.ped) and not is_dead(a.ped) and vehicle_of(a.ped) ~= nil then
                    all_out = false
                end
            end
            if all_out or sc.t > 5 then
                finish_exit(sc)
            end
            return
        end
        if sc.t > C.SCENE_MAX_S then
            V.clear_scene(false, "L'accident a ete gere par une autre unite.")
            return
        end
        local mx, my = pos(me)
        if mx ~= nil and math.sqrt(((mx :: number) - sc.x) ^ 2 + ((my :: number) - sc.y) ^ 2) > C.SCENE_ABANDON_M and sc.t > 30 then
            V.clear_scene(false, "Vous avez quitte l'accident. Une autre unite a pris le relais.")
            V.change_rep(-3, "a quitte une scene d'accident")
            return
        end
        for _, u in sc.units do
            update_unit(sc, u, me, dt)
        end
        -- which driver is the player next to (on foot)
        local near = nil
        if vehicle_of(me) == nil then
            local best = C.SCENE_TALK_M
            for _, a in sc.actors do
                if a.ped ~= nil and valid(a.ped) and not is_dead(a.ped) then
                    local d = dist_between(me, a.ped)
                    if d <= best then
                        best, near = d, a
                    end
                end
            end
        end
        V.scene_near = near
    end
end
