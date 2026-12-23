-- Leonida First Responder: pointing a gun at a person, and shouting commands (user wish 2026-12-11, untested).
-- While the officer holds a gun (WEAPON::IS_PED_ARMED, verified) and aims (CAMERA::IS_AIM_CAM_ACTIVE,
-- research signature) at the person of the stop or the accident scene, the person gets scared: by
-- personality they raise their hands (TASK_HANDS_UP "h,i32,h,i32,i32->", research signature, group
-- "hands") or they stand defiant. The HUD then offers the command button (D-pad Down, Alt+G):
--   1 "Police ! Montrez vos mains !"   2 "Sortez du vehicule!" (car)   3 "Ne bougez pas!"
-- Each press shouts the line (officer voice clip, text) and makes a scared person obey.
-- A person who obeys does not attack or run (the armed module skips them).
-- Aiming is judged from the officer's facing: forward vector against the direction to the person.

type Stop = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid, is_dead = M.log, M.hint, M.call, M.valid, M.is_dead
    local dist_between, vehicle_of, rand, pos = M.dist_between, M.vehicle_of, M.rand, M.pos
    local GameUI = M.GameUI

    C.AIM_RANGE_M = 25
    C.AIM_DOT = 0.9 -- cos of about 25 degrees
    C.AIM_HOLD_S = 0.4 -- aiming this long counts as a threat
    C.AIM_LOSE_S = 6 -- the threat lasts this long after the gun comes down
    C.HANDS_MS = 10000
    -- surrender clips on foot (dictionaries and clips as in github.com/ItsMK1/florinida-fr)
    C.HANDS_DICT_M, C.HANDS_DICT_F = 0x4E8AA0C8, 0x9B529090
    C.HANDS_INTRO, C.HANDS_IDLE = 0xDA8F5F53, 0x4C633D07
    C.HANDS_INTRO_S = 2.667
    C.HANDS_LOAD_S = 2.2
    C.EXIT_SETTLE_S = 2.5 -- the person gets out and stands
    C.ARREST_NEAR_WAIT_S = 15 -- the pair clip waits this long for the officer to step up
    C.ARREST_ANIM_S = 6 -- stand_arrest_v1 (6.03 s)
    C.ARREST_LOAD_S = 3
    C.ARREST_HOLSTER_S = 0.5
    C.ARREST_DICT = 0xF89EC4E3 -- gameplay@grapple@unarmed@arrest@combat
    C.ARREST_VIC = 0x9BD7A810 -- stand_arrest_v1_vic
    C.ARREST_ATT = 0x70DE28AD -- stand_arrest_v1_att

    -- stand_arrest_v1 starts both from one layout: the person this far right / ahead of the officer,
    -- turned by this many degrees (values from github.com/ItsMK1/florinida-fr)
    C.ARREST_SIDE, C.ARREST_AHEAD, C.ARREST_TURN = -0.16349, 0.16430, 91.38
    C.UNARMED = 0xA2719263
    C.BONE_R, C.BONE_L = 0xB35ABA83, 0xA49BBD43 -- SKEL_R_Hand, SKEL_L_Hand
    C.CUFF_MODEL = "prop_am_ped_handcuffs_01a"
    C.CUFF_WAIT_S = 1.5 -- the hands are behind the back by then

    local has_prop, BodyProp = pcall(require, "body_prop") -- ships with the VISE bundle
    if not has_prop then
        log("cuffs: no body_prop module, no visible handcuffs")
    end
    V.cuff_props = {} :: { [string]: any } -- ped -> { t, prop, gone }

    C.COMMANDS = {
        { text = "Police ! Montrez vos mains !", clip = "j_cmd_hands", label = "Montrez vos mains" },
        { text = "Sortez du vehicule, lentement ! Gardez les mains visibles !", clip = "j_cmd_out",
            label = "Sortez du vehicule", short = "Conducteur, sortez du vehicule", car = true },
        { text = "Ne bougez pas ! Restez ou vous etes !", clip = "j_cmd_still", label = "Ne bougez pas" },
    }

    -- the chance a person raises their hands when a gun is pointed at them, by personality
    C.HANDS_CHANCE = { panicked = 0.95, polite = 0.85, tired = 0.8, chatty = 0.8, drunk = 0.6, annoyed = 0.55, cocky = 0.35 }

    V.threat = nil :: any -- { ped, rec, s, t, lost, n, hands, said }
    V.want_command = false
    V.aim_debug_t = 0.0
    V.cuff_want = {} :: { [string]: any } -- arrest in progress: { stage, t, car }
    V.cuff_done = {} :: { [string]: boolean }

    local function officer_armed(me: string): boolean
        local ok, armed = call("WEAPON::IS_PED_ARMED", "h,i32->b", me, 4)
        return ok and armed == true
    end

    local function aim_active(): boolean
        local ok, on = call("CAMERA::IS_AIM_CAM_ACTIVE", "->b")
        return ok and on == true
    end

    local function facing(me: string, target: string): (boolean, number)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", me)
        local mx, my = pos(me)
        local tx, ty = pos(target)
        if not ok or type(fx) ~= "number" or mx == nil or tx == nil then
            return false, 0
        end
        local dx, dy = (tx :: number) - (mx :: number), (ty :: number) - (my :: number)
        local len = math.sqrt(dx * dx + dy * dy)
        if len < 0.5 then
            return true, 1
        end
        local dot = (fx :: number * dx + (fy :: number) * dy) / len
        return dot >= C.AIM_DOT, dot
    end

    V.aim_helpers = { armed = officer_armed, active = aim_active, facing = facing } -- controles/stop_anyone.luau

    -- who the officer could be pointing at: the person of the stop, or the people of an accident
    local function candidates(): { any }
        local list: { any } = {}
        local s = M.stop()
        if s ~= nil and valid(s.driver) and not is_dead(s.driver) and s.stage ~= "pursuit" and s.stage ~= "foot_chase"
            and s.stage ~= "armed_fight" then
            table.insert(list, { ped = s.driver, rec = s.record, s = s })
        end
        local sc = V.scene
        if sc ~= nil then
            for _, a in sc.actors do
                if a.ped ~= nil and valid(a.ped) and not is_dead(a.ped) then
                    table.insert(list, { ped = a.ped, rec = a.rec, actor = a })
                end
            end
        end
        return list
    end

    -- the game's ScriptedAnimParams (0x90 bytes): dict 08, clip 0C, rates 14/18, blend 20/24,
    -- duration ms 28 (-1 = until replaced), flags 38 (1 = loop), 50 = -1
    local function play(ped: string, dict: number, clip: number, ms: number, flags: number): boolean
        local p = buffer.create(0x90)
        buffer.writeu32(p, 0x08, dict)
        buffer.writeu32(p, 0x0C, clip)
        buffer.writef32(p, 0x14, 1)
        buffer.writef32(p, 0x18, 1)
        buffer.writef32(p, 0x20, 0.125)
        buffer.writef32(p, 0x24, 0.125)
        buffer.writei32(p, 0x28, ms)
        buffer.writeu32(p, 0x38, flags)
        buffer.writef32(p, 0x50, -1)
        return V.ai("anim", "TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,sbuf->", ped, p)
    end

    V.play_anim = play

    -- someone else owns the person's body: the arrest, a chase, a fight
    local function taken(th: any): boolean
        local s = th.s
        return V.cuff_want[th.ped] ~= nil or V.cuff_done[th.ped] == true
            or (s ~= nil and (s.cuffed or s.stage == "pursuit" or s.stage == "foot_chase" or s.stage == "armed_fight"))
    end

    function V.hands_up(th: any, me: string)
        th.hands = true
        if th.s ~= nil then
            th.s.compliant = true
        end
        if taken(th) then
            return
        end
        if vehicle_of(th.ped) == nil then
            -- on foot the task showed nothing in game: play the clips ourselves
            if th.anim == nil then
                local ok, male = call("PED::IS_PED_MALE", "h->b", th.ped)
                th.dict = if ok and male == false then C.HANDS_DICT_F else C.HANDS_DICT_M
                if V.ai("anim", "STREAMING::REQUEST_ANIM_DICT", "u32->", th.dict) then
                    th.anim, th.anim_t = "load", 0
                end
            end
        elseif th.hands_t == nil then
            -- 4th argument -1 as the game's own scripts pass it
            local ok = V.ai("hands", "TASK::TASK_HANDS_UP", "h,i32,h,i32,i32->", th.ped, C.HANDS_MS, me, -1, 0)
            th.hands_t = if ok then 0 else nil
            log(string.format("hands: up %s call %s, in car", th.rec.name, if ok then "ok" else "FAILED"))
        end
    end

    -- load -> intro -> looped idle
    function V.hands_tick(th: any, dt: number)
        if th.anim == nil then
            return
        end
        if not valid(th.ped) or is_dead(th.ped) or taken(th) then
            th.anim = nil
            return
        end
        th.anim_t += dt
        if th.anim == "load" then
            local ok, loaded = call("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", th.dict)
            if ok and loaded then
                local played = play(th.ped, th.dict, C.HANDS_INTRO, math.floor(C.HANDS_INTRO_S * 1000), 0)
                log(string.format("hands: intro %s call %s", th.rec.name, if played then "ok" else "FAILED"))
                th.anim, th.anim_t, th.probed = if played then "intro" else "failed", 0, false
            elseif th.anim_t > C.HANDS_LOAD_S then
                log("hands: clips did not load")
                th.anim = "failed"
            end
            return
        end
        if th.anim == "failed" then
            return
        end
        if not th.probed and th.anim_t >= 0.45 then
            th.probed = true
            local ok, on = call("ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", th.ped, th.dict,
                if th.anim == "intro" then C.HANDS_INTRO else C.HANDS_IDLE, 1)
            log(string.format("hands: %s playing %s", th.anim, if ok then tostring(on) else "?"))
        end
        if th.anim == "intro" and th.anim_t >= C.HANDS_INTRO_S then
            play(th.ped, th.dict, C.HANDS_IDLE, -1, 1)
            th.anim, th.anim_t, th.probed = "idle", 0, false
        end
    end

    -- the looped clip never ends by itself
    function V.hands_drop(th: any)
        if (th.anim == "intro" or th.anim == "idle") and valid(th.ped) and not taken(th)
            and vehicle_of(th.ped) == nil then
            call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", th.ped, false, false)
        end
        th.anim = nil
    end

    -- in a car, while aimed: start the task again only after it ran out
    local function keep_hands(th: any, me: string, dt: number)
        if th.hands_t == nil then
            return
        end
        th.hands_t += dt
        if th.hands_t >= C.HANDS_MS / 1000 then
            th.hands_t = nil
            V.hands_up(th, me)
        end
    end

    -- The arrest: a driver gets out of the car, then both play the game's
    -- stand_arrest clips (TASK::PLAY_ENTITY_SCRIPTED_ANIM, struct layout checked against the game's code), then
    -- the game's handcuff switch (PED::SET_ENABLE_HANDCUFFS, 2nd bool unknown). All research signatures: each
    -- step that fails is logged and skipped.
    function V.cuff_ped(ped: string, car: string?)
        if not V.cuff_done[ped] and V.cuff_want[ped] == nil then
            V.cuff_want[ped] = { stage = "wait", t = 0, car = car }
        end
    end

    -- the prisoner gets no new task while the arrest runs
    function V.cuffs_busy(ped: string): boolean
        return V.cuff_want[ped] ~= nil
    end

    local function release_officer(me: string)
        if vehicle_of(me) == nil then
            call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", me, false, false)
        end
    end

    local function handcuffs(ped: string, on: boolean)
        local ok = V.ai("cuffs", "PED::SET_ENABLE_HANDCUFFS", "h,b,b->", ped, on, false)
        log(string.format("cuffs: %s call %s", if on then "on" else "off", if ok then "ok" else "FAILED"))
    end

    -- put the person where the pair clip expects them
    local function place(me: string, ped: string)
        local mx, my = pos(me)
        local px, py, pz = pos(ped)
        local ok, hdg = call("ENTITY::GET_ENTITY_HEADING", "h->f32", me)
        if not ok or type(hdg) ~= "number" or mx == nil or px == nil then
            return
        end
        local h = math.rad(hdg)
        local x = (mx :: number) + C.ARREST_SIDE * math.cos(h) - C.ARREST_AHEAD * math.sin(h)
        local y = (my :: number) + C.ARREST_SIDE * math.sin(h) + C.ARREST_AHEAD * math.cos(h)
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x, y, pz, false, false, false, 0.0)
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, (hdg + C.ARREST_TURN) % 360)
    end

    -- where the wrists are now, in the person's own frame, and the right hand's bone
    local function wrists(ped: string): (number?, number?, number?, number?)
        local at: { any } = {}
        local bone: number? = nil
        for i = 1, 2 do
            local ok, b = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", ped,
                if i == 1 then C.BONE_R else C.BONE_L)
            if not ok or type(b) ~= "number" or b <= 0 then
                return nil
            end
            local good, x, y, z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, b)
            if not good or type(x) ~= "number" then
                return nil
            end
            at[i] = { x, y, z }
            bone = bone or b
        end
        local px, py, pz = pos(ped)
        local ok, hdg = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
        if not ok or type(hdg) ~= "number" or px == nil then
            return nil
        end
        local h = math.rad(hdg)
        local dx = (at[1][1] + at[2][1]) / 2 - (px :: number)
        local dy = (at[1][2] + at[2][2]) / 2 - (py :: number)
        return dx * math.cos(h) + dy * math.sin(h), -dx * math.sin(h) + dy * math.cos(h),
            (at[1][3] + at[2][3]) / 2 - (pz :: number), bone
    end

    local function drop_prop(ped: string)
        local c = V.cuff_props[ped]
        if c ~= nil and c.gone == nil then
            c.gone = 0
            if c.prop ~= nil then
                pcall(function() c.prop:remove() end)
            end
        end
    end

    local function prop_tick(dt: number)
        for ped, c in V.cuff_props do
            if c.gone == nil and (not valid(ped) or is_dead(ped)) then
                drop_prop(ped)
            end
            c.t += dt
            if c.gone ~= nil then
                c.gone += dt
                if c.prop ~= nil then
                    pcall(function() c.prop:update(dt, false, ped) end)
                end
                if c.gone > 5 then
                    V.cuff_props[ped] = nil
                end
            elseif c.prop == nil then
                -- c.t is rewound below until the hands hold still behind the back
                if c.t >= C.CUFF_WAIT_S then
                    local side, forward, height, bone = wrists(ped)
                    local last = c.last
                    c.last, c.t = forward, C.CUFF_WAIT_S - 0.5 -- next look in 0.5 s
                    c.waited = (c.waited or 0) + 0.5
                    if side == nil then
                        log("cuffs: wrists not found, no visible handcuffs")
                        V.cuff_props[ped] = nil
                    -- body_prop keeps the place as an offset from the hand: measured while the hands
                    -- are still in front, the cuffs float there for good
                    elseif forward > -0.05 or last == nil or math.abs(forward - last) > 0.03 then
                        if c.waited > 10 then
                            log(string.format("cuffs: hands never behind the back (forward %.2f), no visible handcuffs", forward))
                            V.cuff_props[ped] = nil
                        end
                    else
                        c.t = C.CUFF_WAIT_S
                        log(string.format("cuffs: prop at %.2f %.2f %.2f", side, forward, height))
                        c.prop = BodyProp.new({ models = { C.CUFF_MODEL }, side = side, forward = forward,
                            height = height, bone = bone, looks = 1, place_key = "lp_cuff_place",
                            log = function(line: string) log("cuffs: " .. line) end })
                    end
                end
            else
                local ok, err = pcall(function() c.prop:update(dt, true, ped) end)
                if not ok then
                    log("cuffs: prop failed: " .. tostring(err))
                    V.cuff_props[ped] = nil
                elseif not c.gave_up and c.prop.obj == nil and c.t > C.CUFF_WAIT_S + 5 then
                    -- a refused spawn is asked again every 2 s for ever, each time a 16-40 ms hitch
                    c.gave_up = true
                    c.prop:give_up()
                    log("cuffs: the game does not take the object, no visible handcuffs")
                end
            end
        end
    end

    function V.uncuff_ped(ped: string)
        V.cuff_want[ped], V.cuff_done[ped] = nil, nil
        drop_prop(ped)
        if valid(ped) then
            handcuffs(ped, false)
        end
    end

    local function finish(ped: string)
        if has_prop then
            V.cuff_props[ped] = { t = 0 }
        end
        local e = V.cuff_want[ped]
        if e ~= nil and e.att then
            release_officer(e.me)
        end
        V.cuff_want[ped] = nil
        V.cuff_done[ped] = true
        handcuffs(ped, true)
    end

    -- diagnosis only: where both stand; head_diff = way to the person from the officer's facing,
    -- turn = person's heading minus the officer's (place() sets C.ARREST_TURN)
    local function log_pos(t: number, me: string, ped: string)
        local mx, my, mz = pos(me)
        local px, py, pz = pos(ped)
        local ok_m, mh = call("ENTITY::GET_ENTITY_HEADING", "h->f32", me)
        local ok_p, ph = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
        if mx == nil or px == nil or not ok_m or type(mh) ~= "number" or not ok_p or type(ph) ~= "number" then
            log(string.format("arrest pos: t=%.1f unreadable", t))
            return
        end
        local to = math.deg(math.atan2((mx :: number) - (px :: number), (py :: number) - (my :: number)))
        log(string.format("arrest pos: t=%.1f dist=%.2f head_diff=%.0f turn=%.0f officer=%.2f,%.2f,%.2f person=%.2f,%.2f,%.2f",
            t, dist_between(me, ped), (to - mh + 180) % 360 - 180, (ph - mh + 180) % 360 - 180,
            mx :: number, my :: number, mz :: number, px :: number, py :: number, pz :: number))
    end

    local function log_weapon(when: string, me: string)
        local ok, armed = call("WEAPON::IS_PED_ARMED", "h,i32->b", me, 4)
        log(string.format("arrest weapon: %s armed=%s", when, if ok then tostring(armed) else "?"))
    end

    local function arrest_step(me: string, ped: string, e: any)
        local on_foot = vehicle_of(me) == nil
        if e.stage == "wait" then
            if vehicle_of(ped) == nil then
                e.stage, e.t = "settle", 0
            elseif not e.asked then
                -- no pulling out: jacking him with TASK_ENTER_VEHICLE put the officer in the driver seat (in game)
                e.asked, e.exits = true, true
                V.ai("leave", "TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", ped, 0, 0)
            end
        elseif e.stage == "settle" then
            if e.exits and e.t < C.EXIT_SETTLE_S then
                return
            end
            if (not on_foot or dist_between(me, ped) >= 3) and e.t < C.ARREST_NEAR_WAIT_S then
                if not e.told then
                    e.told = true
                    hint("ARRESTATION", "Approchez-vous de la personne a pied.", 4)
                end
                return
            end
            local known, exists = call("STREAMING::DOES_ANIM_DICT_EXIST", "u32->b", C.ARREST_DICT)
            log("arrest anim: dictionary exists " .. tostring(known and exists))
            if V.ai("arrest_anim", "STREAMING::REQUEST_ANIM_DICT", "u32->", C.ARREST_DICT) then
                e.stage, e.t = "load", 0
            else
                finish(ped)
            end
        elseif e.stage == "load" then
            local ok, loaded = call("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", C.ARREST_DICT)
            if ok and loaded then
                local near = on_foot and dist_between(me, ped) < 3
                -- the gun goes away first, the clips start C.ARREST_HOLSTER_S later
                if near and e.holster_t == nil then
                    log_weapon("before", me)
                    -- research signature (user approved): the game's own "unarmed" for this character
                    local ok_u, own = call("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH", "h->u32", me)
                    local unarmed = if ok_u and type(own) == "number" and own ~= 0 then own else C.UNARMED
                    log(string.format("arrest weapon: default unarmed %s, using 0x%08X",
                        if ok_u then tostring(own) else "FAILED", unarmed))
                    local put = call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", me, unarmed, true, 0,
                        false, false, 0)
                    log("arrest weapon: put away call " .. (if put then "ok" else "FAILED"))
                    place(me, ped) -- turned early: a heading set in the clip's own tick did not stick (in game)
                    e.holster_t = e.t
                end
                if near and e.t - e.holster_t < C.ARREST_HOLSTER_S then
                    return
                end
                log(string.format("arrest weapon: branch %s (on_foot=%s dist=%.2f)", if near then "on" else "off",
                    tostring(on_foot), dist_between(me, ped)))
                log_weapon("at clip start", me)
                if near then
                    log_pos(-C.ARREST_HOLSTER_S, me, ped) -- did the early turn stick? (turn should be C.ARREST_TURN)
                    place(me, ped) -- the person is set in front of the hands
                end
                log_pos(0, me, ped)
                local vic = play(ped, C.ARREST_DICT, C.ARREST_VIC, 6033, 0)
                local att = on_foot and dist_between(me, ped) < 3 and play(me, C.ARREST_DICT, C.ARREST_ATT, 6033, 0)
                e.att, e.me = att, me
                log(string.format("arrest anim: person %s, officer %s", tostring(vic), tostring(att)))
                e.stage, e.t = "play", 0
            elseif e.t > C.ARREST_LOAD_S then
                log("arrest anim: clips did not load")
                finish(ped)
            end
        elseif e.t >= C.ARREST_ANIM_S then
            finish(ped)
        else
            if e.att then
                V.ai("apart", "ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", me, ped, true)
            end
            -- does the game really run the clip? (flag bit 0 must be set, else it always says no)
            local n = e.probes or 0
            if (n == 0 and e.t >= 0.5) or (n == 1 and e.t >= 3) then
                e.probes = n + 1
                local function playing(h: string, clip: number): string
                    local ok, on = call("ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", h, C.ARREST_DICT, clip, 1)
                    return if ok then tostring(on) else "?"
                end
                log(string.format("arrest anim: after %.1f s playing: person %s, officer %s", e.t,
                    playing(ped, C.ARREST_VIC), playing(me, C.ARREST_ATT)))
                log_pos(e.t, me, ped)
                log_weapon(string.format("after %.1f s", e.t), me)
            end
        end
    end

    function V.update_cuffs(me: string, dt: number)
        prop_tick(dt)
        for ped, e in V.cuff_want do
            if not valid(ped) or is_dead(ped) then
                V.cuff_want[ped] = nil
            else
                e.t += dt
                arrest_step(me, ped, e)
            end
        end
    end

    local function scared(th: any, me: string)
        local persona = if V.persona_of ~= nil then V.persona_of(th.rec) else "polite"
        local chance = C.HANDS_CHANCE[persona] or 0.6
        if V.is_armed ~= nil and V.is_armed(th.rec) then
            chance -= 0.2
        end
        if rand() < chance then
            V.hands_up(th, me)
            hint(string.upper(th.rec.name), "(leve les mains, les yeux ecarquilles)", 4)
            log("command: " .. th.rec.name .. " is scared (" .. persona .. ") and raises their hands")
        else
            hint(string.upper(th.rec.name), "(te regarde, ne bouge pas)", 4)
            log("command: " .. th.rec.name .. " stays defiant (" .. persona .. ")")
        end
    end

    local function obey(th: any, me: string)
        local persona = if V.persona_of ~= nil then V.persona_of(th.rec) else "polite"
        local chance = (C.HANDS_CHANCE[persona] or 0.6) + 0.25 -- an order helps
        if th.hands or rand() < math.min(chance, 0.97) then
            V.hands_up(th, me)
            return true
        end
        return false
    end

    -- a command only fits "leave the car" while the person of the stop still sits in one
    local function fits(c: any, th: any): boolean
        return not (c.car and (th.s == nil or th.s.foot or th.s.driver_out or vehicle_of(th.ped) == nil))
    end

    -- The commands as the game's own group, bottom right. vise.gameui.group is called directly and NEVER polled:
    -- VISE's group_poll cost 5-90 ms every tick in game (2026-12-19). We read the keys the group shows ourselves.
    -- The game shows two rows (Shift, Space); the pad keeps X (the next command).
    local GROUP_KEYS = { 0x10, 0x20 } -- VK: row 1 Shift, row 2 Space
    local function game_ui(): any
        local g = (vise :: any).gameui
        return if type(g) == "table" and type(g.group) == "function" then g else nil
    end

    local function key_down(vk: number): boolean
        local ok, down = pcall(vise.input.is_key_down, vk)
        return ok and down == true
    end

    function V.drop_command_prompt()
        local g = game_ui()
        if V.cmd_group and g ~= nil then
            pcall(g.group_close, V.cmd_group)
        end
        V.cmd_group, V.cmd_key = nil, nil
    end

    local function command_prompt_tick(th: any)
        if V.panel ~= nil or (V.radio_active ~= nil and V.radio_active()) then
            V.drop_command_prompt()
            return
        end
        if th == nil or not th.said or not valid(th.ped) or is_dead(th.ped) then
            V.drop_command_prompt()
            return
        end
        local picks: { number } = {}
        for i, c in C.COMMANDS do
            if #picks < #GROUP_KEYS and fits(c, th) then
                table.insert(picks, i)
            end
        end
        local key = th.ped .. ":" .. table.concat(picks, ",")
        if V.cmd_key ~= key then
            V.drop_command_prompt()
            local texts: { string } = {}
            V.cmd_down = {}
            for row, i in picks do
                table.insert(texts, V.locale.text(C.COMMANDS[i].short or C.COMMANDS[i].label)) -- the game draws these: translate first
                V.cmd_down[row] = key_down(GROUP_KEYS[row]) -- a key already held does not count
            end
            local g = game_ui()
            local ok, id = false, nil
            if g ~= nil then
                local t0 = vise.time.clock()
                ok, id = pcall(g.group, "", texts)
                log(string.format("command: group made in %.1f ms", (vise.time.clock() - t0) * 1000))
            end
            V.cmd_group, V.cmd_key = ok and type(id) == "number" and id, key
            return
        end
        for row, i in picks do
            local down = key_down(GROUP_KEYS[row])
            if down and not V.cmd_down[row] and V.cmd_group then
                V.pick_n, V.want_command = i, true
                V.cmd_down[row] = true -- the group stays: making one costs 40 ms
                return
            end
            V.cmd_down[row] = down
        end
    end

    local function run_command(me: string)
        local th = V.threat
        if th == nil or not valid(th.ped) then
            return
        end
        -- skip a command that does not fit (leaving a car when nobody is in one)
        local picked = V.pick_n
        local n = picked or th.n
        V.pick_n = nil
        if picked ~= nil and (C.COMMANDS[picked] == nil or not fits(C.COMMANDS[picked], th)) then
            hint("COMMANDE", "Cet ordre n'est plus disponible.", 3)
            return
        end
        local tries = 0
        while tries < #C.COMMANDS do
            local c = C.COMMANDS[n]
            if not fits(c, th) then
                n = n % #C.COMMANDS + 1
                tries += 1
            else
                break
            end
        end
        local cmd = C.COMMANDS[n]
        th.n = n % #C.COMMANDS + 1
        V.say({ cmd.clip })
        hint("OFFICIER", cmd.text, 4)
        local ok = obey(th, me) and not (cmd.car and th.s ~= nil and V.type_stays_in(th.s))
        if ok then
            hint(string.upper(th.rec.name), if cmd.car then "(ouvre lentement la porte)" else "(garde les mains levees)", 4)
            if cmd.car and th.s ~= nil and not th.s.driver_out then
                V.order_out(th.s)
                th.hands_after_exit = true
            end
        else
            hint(string.upper(th.rec.name), "(n'obeit pas)", 4)
        end
        log(string.format("command: '%s' -> %s %s", cmd.label, th.rec.name, if ok then "obeys" else "refuses"))
    end

    -- every tick on duty
    function V.update_command(me: string, dt: number)
        V.update_cuffs(me, dt)
        local th = V.threat
        -- the stop ended: the person lowers the hands
        if th ~= nil and th.s ~= nil and M.stop() ~= th.s then
            V.hands_drop(th)
            V.threat, th = nil, nil
        end
        local radio_target = th ~= nil and th.said and V.radio_holds_target ~= nil and V.radio_holds_target()
            and valid(th.ped) and not is_dead(th.ped) and dist_between(me, th.ped) <= C.AIM_RANGE_M
        local aimed: any = nil
        if not radio_target and officer_armed(me) and aim_active() then
            for _, cnd in candidates() do
                if dist_between(me, cnd.ped) <= C.AIM_RANGE_M then
                    local f, dot = facing(me, cnd.ped)
                    if f then
                        aimed = cnd
                        break
                    elseif V.aim_debug_t <= 0 then
                        V.aim_debug_t = 5
                        log(string.format("command: aiming but not at %s (dot %.2f)", cnd.rec.name, dot))
                    end
                end
            end
        end
        V.aim_debug_t -= dt
        if aimed ~= nil then
            if th == nil or th.ped ~= aimed.ped then
                if th ~= nil then
                    V.hands_drop(th)
                end
                th = { ped = aimed.ped, rec = aimed.rec, s = aimed.s, t = 0, lost = 0, n = 1, hands = false }
                V.threat = th
            end
            th.lost = 0
            th.t += dt
            keep_hands(th, me, dt)
            if not th.said and th.t >= C.AIM_HOLD_S then
                th.said = true
                log("command: gun pointed at " .. th.rec.name)
                scared(th, me)
            end
        elseif th ~= nil then
            if not radio_target then th.lost += dt end
            if th.lost > C.AIM_LOSE_S or not valid(th.ped) or is_dead(th.ped) then
                V.hands_drop(th)
                V.threat = nil
                th = nil
            end
        end
        if th ~= nil and th.hands_after_exit and th.s ~= nil and th.s.leaving == nil then
            th.hands_after_exit = false
            th.hands_t = nil -- leaving the car replaced the task
            V.hands_up(th, me)
        end
        if th ~= nil then
            V.hands_tick(th, dt)
        end
        if V.want_command then
            V.want_command = false
            if th ~= nil and th.said then
                run_command(me)
            else
                hint("COMMANDE", "Pointez d'abord votre arme sur la personne, puis donnez l'ordre.", 3)
            end
        end
        command_prompt_tick(th)
    end

    -- the button label for the HUD while a threat is active
    function V.command_prompt(): any
        local th = V.threat
        if th == nil or not th.said then
            return nil
        end
        local cmd = C.COMMANDS[th.n]
        return { key = "command", label = cmd.label }
    end
end
