-- Leonida First Responder: bridge to our own native plugin (plugins/leonida_native.asi 0.4.23; outfits and SWAT weapons: leonida_fr_swat.asi, plugins-source/leonida_fr_swat).
-- Luau cannot give weapons itself (the async give native needs a script task token). The plugin does it:
-- we write a command into our own storage (key "native_cmd", file scripts/.data/leonida_responder.json) and the
-- plugin picks it up within ~100 ms. The result is read from game state (HAS_PED_GOT_WEAPON), so the mod
-- works the same when the plugin is missing: the job just times out with a log line.
-- Untested in game (2026-12-11). Log prefix: "native:".

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, valid, pos, dist_between = M.log, M.call, M.valid, M.pos, M.dist_between
    local is_cop_quiet = M.is_cop_quiet
    local hint = M.hint

    -- Verified weapon keys (vise-menu kCuratedWeaponKits, 1.0.2.1).
    C.NATIVE_WEAPONS = {
        pistol = { key = 0x5875B5DC, name = "Klose K17", ammo = 120 },
        smg = { key = 0x9B877501, name = "Vom Feuer VF5", ammo = 250 },
        shotgun = { key = 0x2E40179C, name = "Girardi AZ1200", ammo = 80 },
        knife = { key = 0x4969611C, name = "Combat Knife", ammo = 1 },
        -- Research Library keys (Kerosene + ViceHook lists), untested in game. The Duke 556 is the game's M4.
        rifle = { key = 0x298D4E30, name = "Duke 556", ammo = 240 },
        baton = { key = 0x304358ED, name = "Baton", ammo = 1 },
        -- the script give refuses it for Jason and Lucia: it goes through the inventory (plugin 0.4.17)
        taser = { key = 0xF591E1D5, name = "Coil Shocker", ammo = 20, via = "inv" },
    }
    C.NATIVE_GIVE_TIMEOUT_S = 8

    -- the highest number used so far: it is in the commands themselves, so a command costs one write to disk, not two
    -- ("native_seq" is only read: older versions kept it on its own)
    V.native_seq = tonumber(vise.storage.get("native_seq")) or 0
    for _, key in { "native_cmd", "swat_weapon_cmd", "uniform_cmd" } do
        local old = vise.storage.get(key)
        if type(old) == "table" then
            V.native_seq = math.max(V.native_seq, tonumber(old.seq) or 0)
        end
    end
    V.native_jobs = {} :: { any }
    V.native_test_want = false
    V.native_ping_want = false
    V.native_fight_want = false
    V.native_fights = {} :: { any }
    C.NATIVE_FIGHT_S = 5.0

    -- HAS_PED_GOT_WEAPON alone misses some weapons. vise-menu accepts either one,
    -- so do we (2026-12-12).
    local function owns_weapon(ped: string, key: number): boolean
        local ok, has = call("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", ped, key, 0, false)
        if ok and has == true then
            return true
        end
        local okc, carry = call("WEAPON::IS_PED_CARRYING_WEAPON", "h,u32->b", ped, key)
        return okc and carry == true
    end

    local function send(cmd: any, channel: string?)
        V.native_seq += 1
        cmd.seq = V.native_seq
        vise.storage.set(channel or "native_cmd", cmd)
    end

    -- VISE::_CREATE_PED; when it says 0 (VISE 0.8.0 does not find its task token) the plugin spawns instead.
    -- Same answer as VISE: 1 = asked for. The ped is found by its model, as before.
    V.spawn_seq = tonumber(vise.storage.get("native_spawn_seq")) or 0
    for i = 0, 3 do
        local old = vise.storage.get("native_spawn" .. i)
        if type(old) == "table" then
            V.spawn_seq = math.max(V.spawn_seq, tonumber(old.seq) or 0)
        end
    end
    function V.create_ped(model: string, x: number, y: number, z: number, heading: number): number
        local taken = vise.native.call("VISE::_CREATE_PED", "u64,v3,f32->i32", model, x, y, z, heading)
        if taken ~= 0 or type(model) ~= "string" then
            return taken
        end
        call("STREAMING::REQUEST_MODEL", "u64->", model)
        V.spawn_seq += 1
        vise.storage.set("native_spawn" .. (V.spawn_seq % 4),
            { seq = V.spawn_seq, model = model, x = x, y = y, z = z, h = heading })
        log("native: VISE gave 0, ped asked from the plugin (spawn " .. V.spawn_seq .. ")")
        return 1
    end

    -- Ask the plugin to put a weapon into a ped's inventory. Returns false if there is nothing to do.
    -- opts (all optional): fight = true -> the ped attacks `target` (default: the officer) for C.NATIVE_FIGHT_S seconds
    -- fit: "swap" (default) throws out what is in the weapon's carry class, "keep" only takes a free place.
    -- once armed; target = ped handle; on_done = function(has) called once the weapon is there (or the wait ran out).
    -- timeout = seconds to wait (default C.NATIVE_GIVE_TIMEOUT_S); with it the weapon is not taken in hand blindly.
    function V.native_give(ped: string, id: string, opts: any?): boolean
        opts = opts or {}
        local w = C.NATIVE_WEAPONS[id]
        if w == nil or not valid(ped) then
            return false
        end
        if owns_weapon(ped, w.key) then
            log("native: ped already has " .. w.name)
            table.insert(V.native_jobs, { ped = ped, id = id, t = 0.0, fight = opts.fight == true, target = opts.target, on_done = opts.on_done, seconds = opts.seconds, timeout = opts.timeout })
            return true
        end
        local via = if V.story_ped == nil then w.via else nil -- an officer body takes the normal give
        send({ op = "give", ped = M.hex(ped), item = string.format("%08X", w.key), fit = opts.fit or "swap", via = via,
            qty = if via ~= nil then w.ammo else nil })
        table.insert(V.native_jobs, { ped = ped, id = id, t = 0.0, fight = opts.fight == true, target = opts.target, on_done = opts.on_done, seconds = opts.seconds, timeout = opts.timeout })
        log("native: give " .. w.name .. " requested (seq " .. tostring(V.native_seq) .. ")")
        return true
    end

    -- A plain inventory item (same give as the weapons); takes a free place only.
    -- qty: counted items (consumables) only, plugin 0.4.16
    function V.native_item(ped: string, item: number, qty: number?)
        send({ op = "give", ped = M.hex(ped), item = string.format("%08X", item), fit = "keep", qty = qty })
        log(string.format("native: give item %08X requested (seq %d)", item, V.native_seq))
    end

    -- Any native by hash through the plugin (op "call", plugin 0.3.0). args = "h:<32 hex> i:-1 u:7 f:1.5 b:1 q:<hex>",
    -- no pointer arguments. The return value only appears in the log ("leonida_native: call seq N ... ret 0x...").
    function V.native_call(hash: string, args: string)
        send({ op = "call", hash = hash, args = args })
        log("native: call " .. hash .. " " .. args .. " (seq " .. tostring(V.native_seq) .. ")")
    end

    -- The uniform on the player's own body: dst = a copy of the player as they are now, own = their own clothes (says what
    -- is body), src = a copy of an officer (the clothes). leonida_fr_swat does it in a few ms and answers with an event;
    -- without an answer the same job goes to leonida_native, which froze the game for 2-3 s (one memory check per item tag).
    C.UNIFORM_ANSWER_S = 1.0
    V.uniform_pending = nil :: any -- { seq, t, job, old = the old plugin has it }
    function V.native_uniform(own: number, dst: number, src: number, pieces: string?)
        local job = { op = "uniform", own = own, dst = dst, src = src, pieces = pieces or "" }
        send(table.clone(job), "uniform_cmd")
        V.uniform_pending = { seq = V.native_seq, t = 0.0, job = job, old = false }
        log(string.format("native: uniform own %d, officer %d -> %d (seq %d)", own, src, dst, V.native_seq))
    end

    -- each tick while a uniform is being put together: true once it can be put on
    function V.uniform_ready(dt: number): boolean
        local p = V.uniform_pending
        if p == nil then
            return true
        end
        p.t += dt
        if not p.old and p.t >= C.UNIFORM_ANSWER_S then
            log("native: no answer for uniform seq " .. tostring(p.seq) .. ", asking leonida_native")
            send(p.job)
            p.old, p.t = true, 0.0
        elseif p.old and p.t >= C.HEAD_WAIT_S then
            V.uniform_pending = nil
            return true
        end
        return false
    end

    function V.native_ping()
        send({ op = "ping" })
        V.native_call_test_t = 0.6 -- then one harmless call: GET_ENTITY_HEALTH of the player (the log shows 'call ... ret')
        log("native: ping sent (seq " .. tostring(V.native_seq) .. "), look for 'leonida_native: ping' in the log")
    end

    local function arm(ped: string, w: any)
        -- ammo to the maximum, then take the weapon in hand (same steps vise-menu does after a give)
        local okt, ammo_type = call("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", ped, w.key)
        if okt and type(ammo_type) == "number" and ammo_type ~= 0 then
            call("WEAPON::SET_PED_AMMO_BY_TYPE", "h,u32,i32,u32->", ped, ammo_type, w.ammo, 0)
        end
        call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, w.key, true, 0, false, false, 4)
    end

    V.native_arm = function(ped: string, id: string)
        arm(ped, C.NATIVE_WEAPONS[id])
    end
    function V.native_swat_kit(ped: string): boolean
        if not valid(ped) or not owns_weapon(ped, C.NATIVE_WEAPONS.rifle.key) then
            return false
        end
        send({ op = "swat_weapon", ped = M.hex(ped) }, "swat_weapon_cmd")
        V.swat_object_fallback = false
        V.swat_weapon_pending = { seq = V.native_seq, t = 43 }
        log("native: Duke 556 SWAT configuration requested (seq " .. tostring(V.native_seq) .. ")")
        return true
    end
    function V.native_cancel_swat()
        if V.swat_weapon_pending ~= nil then
            send({ op = "swat_cancel" }, "swat_weapon_cmd")
            V.swat_weapon_pending = nil
        end
        V.swat_object_fallback = false
    end
    if vise.events ~= nil and type(vise.events.on) == "function" then
        vise.events.on("leonida.uniform.finished", function(payload: any)
            local p = V.uniform_pending
            if p == nil or p.old or type(payload) ~= "table" or payload.seq ~= p.seq then return end
            if payload.ok == true then
                V.uniform_pending = nil
            else
                p.t = C.UNIFORM_ANSWER_S -- could not read the outfits: the old plugin gets its try
            end
        end)
        vise.events.on("leonida.swat_weapon.finished", function(payload: any)
            local pending = V.swat_weapon_pending
            if pending == nil or type(payload) ~= "table" or payload.seq ~= pending.seq then return end
            V.swat_weapon_pending = nil
            if payload.fitted == payload.total and payload.total == 8 then
                V.swat_object_fallback = false
                M.hint("ARMURERIE", "Duke 556 SWAT : configuration complete.", 4)
            else
                V.swat_object_fallback = V.duty_mode == "swat"
                M.hint("ARMURERIE", "Montage des accessoires sur l'arme en cours.", 5)
            end
        end)
    end
    function V.native_has(ped: string, id: string): boolean
        return owns_weapon(ped, C.NATIVE_WEAPONS[id].key)
    end

    -- Experiment (user approved 2026-12-12): the armed ped attacks the officer for a few seconds.
    -- TASK_COMBAT_PED signature is unverified; V.ai switches group "combat" off on an error.
    -- true while this ped has a fight task from us (other code must not give it new orders: the partner's follow/cover
    -- tasks overwrote the combat task, 2026-12-12: in_combat=false after 2 s, the partner only drew the gun)
    function V.native_fighting(ped: string): boolean
        for _, f in V.native_fights do
            if f.ped == ped then
                return true
            end
        end
        return false
    end

    local function start_fight(j: any, me: string, has: boolean)
        if j.on_done ~= nil then
            pcall(j.on_done, has)
        end
        if not j.fight then
            return
        end
        -- one fight task per ped: a second click only restarts the timer
        for _, f in V.native_fights do
            if f.ped == j.ped then
                f.t = 0.0
                log("native: fight already running for this ped")
                return
            end
        end
        local target = j.target or me
        if not valid(target) then
            log("native: fight target is gone")
            return
        end
        local ok = V.ai("combat", "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", j.ped, target, 0, 16, 6000, 0)
        log("native: fight task " .. (ok and "started" or "FAILED (group combat now off)"))
        if ok then
            table.insert(V.native_fights, { ped = j.ped, target = target, t = 0.0, logged = false, dur = j.seconds })
        end
    end

    -- Controls off while a locker panel is open (not the pause menu). Action hashes as in ui_kit_game's BLOCK list, plus
    -- walking. PAD::DISABLE_CONTROL_ACTION lasts one tick: call it every tick.
    C.LOCKER_BLOCK = {
        0x4D8FB4C1, 0xFDA83190, 0x8FD015D8, 0xD27782E3, 0x7065027D, 0xB4E465B5, -- move
        0xD9D0E1C0, 0x8FFC75D6, 0xDB096B85, 0xDE794E3E, 0x06052D11, -- jump, sprint, duck, cover, dive
        0x07CE1E61, 0xF84FA74F, 0xB2F377E8, 0xE30CD707, -- attack, aim, melee, reload
        0xAC4BD4F1, 0x9469BE68, 0xD0842EDF, 0xF78D7337, -- weapon wheel, draw, next, previous
        0xCEFD9220, 0xB73BCA77, 0xF19BE385, 0x7DCA9C75, 0x4CF871D0, 0x972F8D1E, -- enter, context, talk, phone, character
        0x7F8D09B8, 0x9959A6F0, -- camera
    }
    function V.block_controls()
        for _, h in C.LOCKER_BLOCK do
            call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, false)
        end
    end

    -- Weapon store close-up: the officer takes the selected weapon in hand, the camera moves up to the hand.
    -- The store panel calls V.closeup(id) every tick it is open; silence ends the close-up (any way it closed).
    -- A weapon shown but not carried is taken away again by handing out the loadout anew.
    local CLOSE_LONG = { shotgun = true, smg = true, rifle = true, baton = true }
    local close: any = nil
    local want_id: string? = nil
    local want_age = 1.0
    V.closeup_live = false -- the store leaves a window in its backdrop
    V.closeup_dirty = false -- a buy or equip in the store: hand out the loadout when it closes

    function V.closeup(id: string)
        want_id, want_age = id, 0.0
    end

    local function camera_off(cam: any)
        call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 600, true, false, 0)
        call("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, false)
        call("CAMERA::DESTROY_CAM", "i32,b->", cam, false)
    end

    -- Test tools only (user-approved 2026-12-18): a part on the held weapon, and an inspect animation.
    -- _ADD_WEAPON_OBJECT_COMPONENTS is unverified; array layout read from the game code (ReverseEngineering/FINDINGS.md).
    -- slot-mod ids (struct a5791c62, mapped to models via presets), NOT model or component hashes: unknown ones are dropped
    local PARTS = {
        { "suppressor", 0xa789560f }, { "flashlight", 0x7fdafdbc }, { "holo sight", 0x3fb2591a }, { "long magazine", 0xc341b5d9 },
    }
    local CLIPS = { "base", "idle_a", "enter", "exit", "idle_b" }
    local INSPECT = vise.joaat("ambient@iteminteraction@inspection@weapons@shortarms@revolver@righthand@male@1h")
    local part_at, clip_at = 0, 0
    local anim_wait: number? = nil

    -- a script array: count at +0x08, stride at +0x10, items from +0x28
    function V.part_array(hash: number): buffer
        local a = buffer.create(0x30)
        buffer.writeu32(a, 0x08, 1)
        buffer.writeu32(a, 0x10, 4)
        buffer.writeu32(a, 0x28, hash)
        return a
    end

    -- part test with diagnosis (plugin 0.4.22): read the list, 1.5 s later change it, 1.5 s later read again
    local job: any = nil
    local ASK = "A789560F 7FDAFDBC 3FB2591A C341B5D9 82896332"

    local function run_job(dt: number)
        if job == nil then
            return
        end
        job.t += dt
        if job.step == 1 and job.t >= 1.5 then
            job.step = 2
            if job.part[1] == "long magazine" then -- the stock magazine holds the slot (_REMOVE is unverified)
                local ran, removed = call("0x6F96CA1470CDD36D", "h,sbuf->b", job.gun, V.part_array(0x82896332))
                log("weapon test: remove stock magazine call " .. tostring(ran) .. ", result " .. tostring(removed))
            end
            local done, added = call("0x7EB4D8252084C7E1", "h,sbuf->b", job.gun, V.part_array(job.part[2]))
            log("weapon test: " .. job.part[1] .. " call " .. tostring(done) .. ", result " .. tostring(added))
            hint("ESSAI D'ARME", job.part[1] .. ": envoye", 4)
        elseif job.step == 2 and job.t >= 3.0 then
            send({ op = "wparts", weapon = M.hex(job.gun), ask = ASK, tag = "after " .. job.part[1] })
            job = nil
        end
    end

    function V.weapon_test(me: string, dt: number)
        run_job(dt)
        local want = V.weapon_test_want
        V.weapon_test_want = nil
        if want == "part" then
            local ok, gun = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", me, 0)
            if not (ok and valid(gun)) then
                log("weapon test: no weapon in hand (" .. tostring(gun) .. ")")
                return
            end
            part_at = part_at % #PARTS + 1
            local part = PARTS[part_at]
            log("weapon test: adding " .. part[1])
            send({ op = "wparts", weapon = M.hex(gun), ask = ASK, tag = "before " .. part[1] })
            job = { gun = gun, part = part, t = 0.0, step = 1 }
        elseif want == "anim" then
            clip_at = clip_at % #CLIPS + 1
            anim_wait = 3.0
            V.ai("anim", "STREAMING::REQUEST_ANIM_DICT", "u32->", INSPECT)
        end
        if anim_wait ~= nil then
            anim_wait -= dt
            local ok, loaded = call("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", INSPECT)
            if ok and loaded then
                anim_wait = nil
                local played = V.play_anim(me, INSPECT, vise.joaat(CLIPS[clip_at]), 6000, 0)
                log("weapon test: clip " .. CLIPS[clip_at] .. " sent " .. tostring(played))
                hint("ESSAI D'ARME", "extrait d'animation : " .. CLIPS[clip_at], 4)
            elseif anim_wait <= 0 then
                anim_wait = nil
                log("weapon test: animation dictionary did not load")
                hint("ESSAI D'ARME", "l'animation ne s'est pas chargee", 4)
            end
        end
    end

    local function held_weapon(me: string): string?
        local ok, gun = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", me, 0)
        return if ok and valid(gun) then gun else nil
    end

    -- The store takes the real weapon object (with its parts) out of the hand and freezes it in the air in front of
    -- the officer. On close the loadout is handed out anew, which replaces it.
    -- the place: ahead of the officer at chest height; fx, fy = the way the officer faces
    local function float_spot(me: string): any
        local ok_p, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
        local ok_f, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", me)
        if not (ok_p and ok_f) then
            return nil
        end
        return { x = x + fx * 1.8, y = y + fy * 1.8, z = z + 0.35, fx = fx, fy = fy }
    end

    -- broadside: the barrel (the model's X axis) along the officer's forward
    local function float_weapon(gun: string, a: any)
        call("ENTITY::DETACH_ENTITY", "h,b,b->", gun, false, false)
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", gun, true)
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", gun, a.x, a.y, a.z, false, false, false, 0.0)
        call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", gun, 0.0, 0.0, math.atan2(-a.fx, a.fy) + math.pi / 2, 2, true) -- radians
    end

    -- to the officer's right of the weapon, looking left at it; the pitch puts it into the design's window
    local function float_view(a: any, long: boolean): (number, number, number, number, number)
        local far, along = if long then 1.15 else 0.58, if long then -0.08 else 0.0 -- from screenshots
        local x = a.x + a.fx * along + a.fy * far
        local y = a.y + a.fy * along - a.fx * far
        return x, y, a.z, -0.115, math.atan2(a.fy, a.fx)
    end

    function V.update_closeup(me: string, dt: number)
        -- a reload with the camera up leaves it behind: its handle is in storage
        if close == nil then
            local left = vise.storage.get("closeup_cam")
            if type(left) == "number" and left > 0 then
                camera_off(left)
                vise.storage.set("closeup_cam", 0)
                log("closeup: removed the camera of an earlier load")
            end
        end
        want_age += dt
        if want_id == nil or want_age > 0.5 then -- the store is closed
            if close ~= nil then
                if close.cam ~= nil then
                    camera_off(close.cam)
                    vise.storage.set("closeup_cam", 0)
                end
                for h in close.hidden or {} do -- an object the game uses again must not stay invisible
                    if valid(h) then
                        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
                    end
                end
                -- off duty the weapons are gone already and must stay gone
                if (close.gave or close.gun ~= nil or V.closeup_dirty) and M.on_duty() then
                    V.request_loadout()
                end
                close, V.closeup_live, V.closeup_dirty = nil, false, false
                V.closeup_gun, V.closeup_gun_id = nil, nil
                log("closeup: done")
            end
            want_id = nil
            return
        end
        if close == nil then
            close = { id = "", t = 0.0, gave = false }
        end
        local v = close
        if v.id ~= want_id then
            v.id, v.t, v.asked, v.armed = want_id, 0.0, false, 0
        end
        v.t += dt
        if v.t > 0.35 then -- not for every card scrolled past
            if V.native_has(me, v.id) then
                -- twice: a late give of the card before may have taken the hand
                if v.armed == 0 or (v.armed == 1 and v.t > 1.8) then
                    V.native_arm(me, v.id)
                    v.armed += 1
                end
            elseif not v.asked then
                v.asked, v.gave = true, true
                V.native_give(me, v.id, {}) -- "swap": only one weapon of a carry class fits
            end
        end
        if v.anchor == nil then
            if v.t < 1.0 then
                return -- time to draw the weapon
            end
            v.anchor = float_spot(me)
            if v.anchor == nil then
                return
            end
        end
        local long = CLOSE_LONG[v.id] == true
        local x, y, z, pitch, yaw = float_view(v.anchor, long)
        if v.cam == nil then
            local ok, cam = call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
                C.SHOW_CAM_HASH, x, y, z, pitch, 0.0, yaw, 45.0, true, 2)
            if not ok or type(cam) ~= "number" or cam <= 0 then
                return
            end
            v.cam = cam
            vise.storage.set("closeup_cam", cam)
            call("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
            call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 800, true, false, 0)
            V.closeup_live = true
        else
            call("CAMERA::SET_CAM_COORD", "i32,v3,b->", v.cam, x, y, z, false)
            call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", v.cam, pitch, 0.0, yaw, 2, false)
        end
        local gun = held_weapon(me)
        -- once detached the game may not report it as held any more: keep the handle and keep placing it
        if gun ~= nil and v.gun ~= gun then
            -- the weapon of the card before, if the game left it hanging there
            if v.gun ~= nil and valid(v.gun) then
                call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", v.gun, false)
                v.hidden = v.hidden or {}
                v.hidden[v.gun] = true
                log("closeup: the weapon before is still there, hidden")
            end
            v.gun = gun
            V.closeup_gun, V.closeup_gun_id = gun, v.id
            -- the game may hand back an object an earlier card hid
            call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", gun, true)
            if v.hidden then
                v.hidden[gun] = nil
            end
            if V.fit_mods ~= nil then
                V.fit_mods(v.id, gun) -- while it is still in the hand
            end
            log("closeup: weapon taken out of the hand and floated")
        end
        if v.t > 3.0 and v.warned ~= v.id and V.closeup_gun_id ~= v.id then
            v.warned = v.id
            log("closeup: no new weapon object for " .. v.id .. ", held " .. tostring(gun) .. ", shown " .. tostring(v.gun))
        end
        if v.gun ~= nil and valid(v.gun) then
            float_weapon(v.gun, v.anchor)
        end
    end

    function V.update_native(me: string, dt: number)
        local pending = V.swat_weapon_pending
        if pending ~= nil then
            pending.t -= dt
            if pending.t <= 0 then
                V.swat_weapon_pending = nil
                V.swat_object_fallback = V.duty_mode == "swat"
                M.hint("ARMURERIE", "Montage des accessoires sur l'arme en cours.", 5)
            end
        end
        if V.native_call_test_t ~= nil then
            V.native_call_test_t -= dt
            if V.native_call_test_t <= 0 then
                V.native_call_test_t = nil
                V.native_call("0x158C3F087DC97878", "h:" .. M.hex(me))
            end
        end
        if V.modscan_want then
            V.modscan_want = false
            pcall(V.modscan, me)
        end
        V.weapon_test(me, dt)
        if V.mod_tick ~= nil then
            V.mod_tick(me, dt)
        end
        if V.modtest_want ~= nil then
            local w = V.modtest_want
            V.modtest_want = nil
            local ok, err = pcall(V.modtest_run, me, w)
            if not ok then
                log("modtest: ERROR: " .. tostring(err))
            end
        end
        if V.part_want ~= nil then
            local at = V.part_want
            V.part_want = nil
            local ok, err = pcall(V.part_toggle, me, at)
            if not ok then
                log("part: ERROR: " .. tostring(err))
            end
        end
        if V.modcmp ~= nil then
            local ok, err = pcall(V.modcmp_tick, me, dt)
            if not ok then
                V.modcmp = nil
                log("modcmp: ERROR: " .. tostring(err))
            end
        end
        if V.modtest_auto ~= nil then
            local ok, err = pcall(V.modtest_auto_tick, me, dt)
            if not ok then
                V.modtest_auto = nil
                log("modtest: ERROR, run ended: " .. tostring(err))
            end
        end
        if V.modscan_job ~= nil then
            pcall(V.modscan_tick)
        end
        if V.native_ping_want then
            V.native_ping_want = false
            V.native_ping()
        end
        if V.native_test_want or V.native_fight_want then
            local mode = V.native_fight_want -- true: attacks the officer, "ped": attacks another person nearby
            V.native_test_want = false
            V.native_fight_want = false
            -- the nearest persons within 25 m (never the player, never a cop)
            local mx, my, mz = pos(me)
            local first: string? = nil
            local second: string? = nil
            local d1, d2 = 25.0, 25.0
            if mx ~= nil then
                for _, h in V.nearby_peds(me) do
                    if h ~= V.group_ped and V.is_person(me, h) and not is_cop_quiet(h) then
                        local d = dist_between(me, h)
                        if d ~= nil and d < d1 then
                            second, d2 = first, d1
                            first, d1 = h, d
                        elseif d ~= nil and d < d2 then
                            second, d2 = h, d
                        end
                    end
                end
            end
            if first == nil then
                log("native: test, no ped within 25 m")
            elseif mode == "ped" and second == nil then
                log("native: test, need two people within 25 m")
            else
                log("native: test, giving a pistol to a ped " .. string.format("%.1f", d1) .. " m away" ..
                    (if mode == "ped" then ", it attacks another person" else ", it attacks you"))
                V.native_give(first, "pistol", { fight = mode ~= false, target = if mode == "ped" then second else nil })
            end
        end

        local fights = V.native_fights
        for i = #fights, 1, -1 do
            local f = fights[i]
            f.t += dt
            local stop = not valid(f.ped) or f.t >= (f.dur or C.NATIVE_FIGHT_S)
            if valid(f.ped) and not f.logged and f.t >= 2.0 then
                f.logged = true
                local ok, inc = call("PED::IS_PED_IN_COMBAT", "h,h->b", f.ped, f.target or me)
                log("native: fight check at 2 s: in_combat=" .. tostring(ok and inc))
            end
            if stop then
                if valid(f.ped) then
                    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", f.ped, false, false)
                end
                log("native: fight over")
                table.remove(fights, i)
            end
        end

        local jobs = V.native_jobs
        for i = #jobs, 1, -1 do
            local j = jobs[i]
            j.t += dt
            local w = C.NATIVE_WEAPONS[j.id]
            local done = false
            if not valid(j.ped) then
                done = true
                log("native: " .. w.name .. " job dropped (ped gone)")
            else
                if owns_weapon(j.ped, w.key) then
                    arm(j.ped, w)
                    log("native: " .. w.name .. " given and armed after " .. string.format("%.1f", j.t) .. " s")
                    start_fight(j, me, true)
                    done = true
                elseif j.timeout ~= nil and j.t >= j.timeout then
                    log("native: " .. w.name .. " did not arrive within " .. tostring(j.timeout) .. " s")
                    start_fight(j, me, false)
                    done = true
                elseif j.t >= C.NATIVE_GIVE_TIMEOUT_S then
                    -- The check was unreliable once (2026-12-12: ped held the pistol, check said no): arm anyway.
                    arm(j.ped, w)
                    log("native: " .. w.name .. " not confirmed by HAS_PED_GOT_WEAPON after " ..
                        tostring(C.NATIVE_GIVE_TIMEOUT_S) .. " s, armed anyway (see 'leonida_native:' lines)")
                    start_fight(j, me, false)
                    done = true
                end
            end
            if done then
                table.remove(jobs, i)
            end
        end
    end
end
