-- Leonida First Responder: the running work survives a script reload (every mod update used to throw the running stop away).
-- The tick saves the stop, the prisoners, the partner and the call being driven to into storage "work" (writes made in
-- on_unload are lost). On a reload the old version keeps the people (cleanup with reason "reload") and the new one takes
-- them over on its first tick when the session stamp says "same game".
-- Handles are 16 raw bytes; storage is JSON, so they are kept as hex.
-- Every vise.storage.set writes the whole file and waits for the disk (8 ms on an idle NVMe drive, 150 to 500 ms while
-- the game itself writes): only what changed is saved.
-- Part of leonida_responder.luau; the main script calls the returned function once with the helpers it needs.

local store = require("leonida_responder/technique/store")

return function(M: any)
    local C: any, V: any = M.C, M.V
    local GameUI, log, hint, call = M.GameUI, M.log, M.hint, M.call
    local valid, is_dead, begin_stop, clear_stop = M.valid, M.is_dead, M.begin_stop, M.clear_stop
    local move_blip, follow_blip, hold_vehicle, lock_vehicle = M.move_blip, M.follow_blip, M.hold_vehicle, M.lock_vehicle

    C.WORK_SAVE_S = 1 -- how often the work is looked at
    C.STAMP_SAVE_MS = 40000 -- well inside C.SESSION_GAP_MS
    local work_timer = 0.0
    local saved_work: string? = nil -- what storage "work" holds, "" = nothing
    local stamp_saved: number? = nil

    -- a table as text, keys in order: the same content gives the same text
    local function content(v: any): string
        if type(v) ~= "table" then
            return tostring(v)
        end
        local keys = {}
        for k in v do
            table.insert(keys, k)
        end
        table.sort(keys, function(a: any, b: any) return tostring(a) < tostring(b) end)
        local parts = {}
        for _, k in keys do
            table.insert(parts, tostring(k) .. "=" .. content(v[k]))
        end
        return "{" .. table.concat(parts, ";") .. "}"
    end

    V.last_stamp = nil -- the last game timer this run saw
    V.save_loaded = false -- set when the timer went back (save loaded while running)

    function V.stamp_session()
        local ok, now_ms = call("MISC::GET_GAME_TIMER", "->i32")
        if ok and type(now_ms) == "number" then
            -- the timer counts from the save load: going back means a save was
            -- loaded while the script ran, which put the own clothes back on
            local last = V.last_stamp
            if type(last) == "number" and now_ms + 1000 < last and V.forget_uniform ~= nil then
                log("session: game timer went back, a save was loaded")
                V.save_loaded = true
            end
            V.last_stamp = now_ms
            if stamp_saved == nil or now_ms < stamp_saved or now_ms - stamp_saved >= C.STAMP_SAVE_MS then
                stamp_saved = now_ms
                store.set("session_ms", now_ms)
            end
        end
    end

    -- first tick: same game as the last stamp?
    function V.same_session(): boolean
        local ok, now_ms = call("MISC::GET_GAME_TIMER", "->i32")
        local saved = V.session_stamp
        local same = ok and type(now_ms) == "number" and type(saved) == "number"
            and now_ms >= saved and now_ms - saved < C.SESSION_GAP_MS
        log(string.format("session: game timer %s, last stamp %s -> %s", tostring(now_ms), tostring(saved),
            if same then "script reload" else "new game"))
        return same
    end

    function V.hex(h: string): string
        return (h:gsub(".", function(c: string): string
            return string.format("%02x", string.byte(c))
        end))
    end

    function V.unhex(t: any): string?
        if type(t) ~= "string" or #t ~= 32 then
            return nil
        end
        local ok, h = pcall(function()
            return (t:gsub("%x%x", function(b: string): string
                return string.char(tonumber(b, 16) :: number)
            end))
        end)
        return if ok then h else nil
    end

    function V.kind_by_id(id: any): any
        for _, k in C.CALLOUTS do
            if k.id == id then
                return k
            end
        end
        if id == "self_foot" and C.SELF_FOOT ~= nil then return C.SELF_FOOT end
        for _, a in C.AMBIENT or {} do -- a stop that came from an ambient event (missions/ambient.luau)
            if a.kind.id == id then return a.kind end
        end
        return C.SELF_STOP
    end

    function V.save_work()
        local data: { [string]: any } = {}
        local s = M.stop()
        if s ~= nil then
            data.stop = {
                kind = s.kind.id, stage = s.stage, veh = V.hex(s.vehicle), drv = V.hex(s.driver),
                record = s.record, doc = V.doc_extra and V.doc_extra[s.record], mood = s.mood,
                mood_done = s.mood_done, stall_tries = s.stall_tries, driver_out = s.driver_out, max_v = math.floor(s.max_v or 0),
                foot = s.foot, twist_done = s.twist_done, cuffed = s.cuffed, stype = s.stype,
            }
        end
        local prisoners = M.prisoners()
        if #prisoners > 0 then
            local list = {}
            for _, p in prisoners do
                table.insert(list, { ped = V.hex(p.ped), stage = p.stage, name = p.name, seat_try = p.seat_try })
            end
            data.prisoners = list
        end
        local pt = V.partner
        if pt ~= nil then
            data.partner = { ped = V.hex(pt.ped), name = pt.name, stage = pt.stage, waiting = pt.waiting,
                at_wheel = pt.at_wheel }
        end
        local r = V.respond
        if r ~= nil then
            data.respond = { kind = r.kind.id, place = r.place, timer = math.floor((r.timer or 0) / 10) * 10 }
        end
        if next(data) == nil then
            if saved_work ~= "" then
                saved_work = ""
                store.remove("work")
            end
            return
        end
        local now = content(data)
        if now ~= saved_work then
            if store.set("work", data) ~= false then
                saved_work = now
            end
        end
    end

    function V.save_work_tick(dt: number)
        work_timer -= dt
        if work_timer <= 0 then
            work_timer = C.WORK_SAVE_S
            V.save_work()
        end
    end

    function V.load_work(me: string)
        local data = store.get("work")
        store.remove("work")
        if type(data) ~= "table" then
            return
        end
        local told = {}
        local sd = data.stop
        if type(sd) == "table" then
            local veh, drv = V.unhex(sd.veh), V.unhex(sd.drv)
            if veh ~= nil and drv ~= nil and valid(veh) and valid(drv) and not is_dead(drv) then
                local kind = V.kind_by_id(sd.kind)
                begin_stop(kind, veh, drv, sd.stage or "locate")
                local st = M.stop()
                if type(sd.record) == "table" then
                    st.record = sd.record
                    if V.doc_extra ~= nil and type(sd.doc) == "table" then
                        V.doc_extra[st.record] = sd.doc
                    end
                end
                st.mood = sd.mood or st.mood
                st.stype = sd.stype
                st.mood_done = sd.mood_done == true
                st.stall_tries = sd.stall_tries or 0
                st.driver_out = sd.driver_out == true
                st.max_v = sd.max_v or 0
                st.foot = sd.foot == true
                st.twist_done = sd.twist_done == true
                st.cuffed = sd.cuffed == true
                if st.driver_out then
                    move_blip(st.blip, drv)
                end
                if kind ~= C.SELF_STOP and not V.call_allowed_on_duty(kind) then
                    clear_stop(true)
                elseif st.stage == "pursuit" then
                    st.ai_ok = V.flee(veh, drv, me)
                elseif st.stage == "halting" then
                    hold_vehicle(veh)
                    st.held = true
                elseif st.stage == "stopped" and not st.foot then
                    lock_vehicle(veh)
                end
                if M.stop() ~= nil then
                    table.insert(told, "the stop")
                end
            else
                log("work: the stopped car or driver is gone")
            end
        end
        if type(data.prisoners) == "table" then
            local prisoners = M.prisoners()
            for _, pd in data.prisoners do
                local ped = V.unhex(pd.ped)
                if ped ~= nil and valid(ped) and not is_dead(ped) then
                    table.insert(prisoners, {
                        ped = ped, stage = pd.stage or "cuffed", blip = follow_blip(ped, C.COLOR_YELLOW, "prisoner"), timer = 0,
                        seat_try = pd.seat_try or 1, name = pd.name or "Prisoner", task_timer = nil,
                    })
                end
            end
            if #prisoners > 0 then
                table.insert(told, string.format("%d prisoner(s)", #prisoners))
            end
        end
        local pd = data.partner
        if type(pd) == "table" then
            local ped = V.unhex(pd.ped)
            if ped ~= nil and valid(ped) and not is_dead(ped) then
                V.partner = {
                    ped = ped, name = pd.name or "Officer", stage = pd.stage or "follow", timer = 0, task_timer = 99,
                    seat_try = 1, blip = follow_blip(ped, C.COLOR_WHITE, "partner"), waiting = pd.waiting == true,
                    at_wheel = pd.at_wheel,
                }
                table.insert(told, pd.name or "your partner")
            end
        end
        local rd = data.respond
        if type(rd) == "table" and type(rd.place) == "table" and M.stop() == nil and V.call_allowed_on_duty(V.kind_by_id(rd.kind)) then
            local pl = rd.place
            local id = GameUI.blip({ coords = { x = pl.x, y = pl.y, z = pl.z }, style = C.BLIP_STYLE_WAYPOINT,
                color = C.BLIP_YELLOW, icon = "callout" })
            V.respond = { kind = V.kind_by_id(rd.kind), place = pl, blip = id, timer = rd.timer or 0 }
            V.set_route(pl.x, pl.y, pl.z)
            table.insert(told, "the call")
        end
        if #told > 0 then
            log("work resumed: " .. table.concat(told, ", "))
            hint("PATROUILLE", "Mod mis a jour : vous avez conserve " .. table.concat(told, ", ") .. ".", 5)
        end
    end
end
