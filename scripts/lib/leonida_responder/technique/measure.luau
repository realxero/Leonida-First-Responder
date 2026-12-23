-- Messung (ohne Spielwirkung): Laufzeiten der Tick-Funktionen und Längen der Nearby-Listen.
-- Die Zeilen gehen nur ins vise.log (nicht über den Befehlskanal des Plugins: der behält nur den letzten Befehl).
-- Die Wrapper rufen die Originalfunktion unverändert auf; Fehler laufen wie vorher durch.
return function(M)
    local C, V, log = M.C, M.V, M.log
    local vt: any = (vise :: any).time
    local clk: any = nil
    if vt ~= nil and vt.clock ~= nil then
        clk = vt.clock
    end
    -- Optional diagnostic mode for testers. Normal patrols do not collect timings.
    local on = clk ~= nil and vise.storage.get("measure_performance") == true

    local MT: any = {}
    local acc: any = {}          -- name -> { n, sum, max, items }
    local tick_acc: any = {}     -- name -> ms in this tick
    local tick_sum = 0.0         -- ms of the wrapped tick functions in this tick
    local since_flush = 0.0
    local since_spike = 9.0
    local run_s = 0.0
    local ticks = 0
    local tick_total = 0.0
    local tick_max = 0.0
    local slow_frames = 0
    local installed = false

    local function now(): number
        return if clk ~= nil then (clk :: any)() else 0
    end

    local function out(text: string)
        log("measure: " .. text)
    end

    local function add(name: string, t0: number, items: number, in_tick: boolean)
        local ms = (now() - t0) * 1000
        local a = acc[name]
        if a == nil then
            a = { n = 0, sum = 0.0, max = 0.0, items = 0 }
            acc[name] = a
        end
        a.n += 1
        a.sum += ms
        if ms > a.max then
            a.max = ms
        end
        a.items += items
        if in_tick then
            tick_acc[name] = (tick_acc[name] or 0) + ms
            tick_sum += ms
        end
    end

    -- books the time and hands on EVERY return value (keeping only the first broke V.unit_spot: tick handler dead)
    local function done(name: string, t0: number, ...: any): ...any
        add(name, t0, 0, true)
        return ...
    end

    -- a tick function: timed, same results and same errors as before
    function MT.timed(name: string, f: any, ...: any): ...any
        if not on then
            return f(...)
        end
        return done(name, now(), f(...))
    end

    -- the whole tick in blocks, so no code stays unmeasured: lap() starts, lap(name) books the time since the last one.
    -- The longest block of a tick is always kept (one clock read per block): a slow tick names it in the log.
    local lap_t = 0.0
    local lap_sum = 0.0
    local lap_top, lap_top_ms = "", 0.0
    function MT.lap(name: string?)
        if clk == nil then
            return
        end
        local t = now()
        if name ~= nil then
            local ms = (t - lap_t) * 1000
            if on then
                add("block." .. name, lap_t, 0, false)
            end
            lap_sum += ms
            if ms > lap_top_ms then
                lap_top, lap_top_ms = name, ms
            end
        else
            lap_sum, lap_top, lap_top_ms = 0.0, "", 0.0
        end
        lap_t = t
    end

    C.SLOW_TICK_MS = 100
    -- one line for a tick the player felt; `ms` = the whole tick
    function MT.slow_tick(ms: number)
        if ms >= C.SLOW_TICK_MS then
            log(string.format("perf: slow tick %.0f ms, longest block '%s' %.0f ms", ms, lap_top, lap_top_ms))
        end
    end

    -- a nearby list: its length and its cost (not added to the tick sum, the caller is timed already)
    function MT.list(label: string, f: any): any
        if not on then
            return f
        end
        return function(me: string)
            local t0 = now()
            local r = f(me)
            add("nearby." .. label, t0, #r, false)
            return r
        end
    end

    local TICK_FUNCS = {
        "update_respond", "update_locker", "update_backup", "update_scene", "update_yield", "update_command",
        "update_native", "update_radar", "update_events", "update_partner", "update_uniform", "update_voice",
        "update_drive_on", "update_group", "update_closeup", "update_screens", "update_intro", "update_teleport",
        "update_spawn_suspect", "update_places", "menu_build", "menu_tick", "snap_pre", "find_foot_suspect",
        "spawn_suspect", "flee_brake", "request_backup", "begin_scene", "update_services", "unit_spot",
        "update_station_icons", "update_station_prompts", "update_hud",
    }

    -- the parts inside GameUI.update (shared library tables, wrapped from outside; one return pair is enough here)
    local ui_parts: any = {} -- name -> ms in this tick
    local function sub(name: string, f: any): any
        return function(...: any): ...any
            local t0 = now()
            local function finish(...: any): ...any
                add("ui." .. name, t0, 0, false)
                ui_parts[name] = (ui_parts[name] or 0) + (now() - t0) * 1000
                return ...
            end
            return finish(f(...))
        end
    end

    local function install_ui()
        local function lib(ok: boolean, m: any): any
            return if ok and type(m) == "table" and not table.isfrozen(m) then m else nil
        end
        local prompt = lib(pcall(require, "prompt_helpers"))
        local list = lib(pcall(require, "list_menu_helpers"))
        local native = lib(pcall(require, "game_ui_native"))
        if prompt ~= nil then
            prompt.pressed = sub("prompt_pressed", prompt.pressed)
            prompt.exists = sub("prompt_exists", prompt.exists)
        end
        if list ~= nil then
            list.update = sub("list_menu", list.update)
        end
        if native ~= nil then
            local from = sub("provider", native.provider_from)
            native.provider_from = function(g: any): any
                local provider = from(g)
                if provider ~= nil then
                    provider.update = sub("bridge_update", provider.update)
                end
                return provider
            end
        end
    end

    -- called once, after all modules are loaded and before the first tick
    function MT.install()
        if installed or not on then
            return
        end
        installed = true
        for _, name in TICK_FUNCS do
            local f = V[name]
            if type(f) == "function" then
                V[name] = function(...: any): ...any
                    return done(name, now(), f(...))
                end
            end
        end
        V.nearby_peds = MT.list("peds", V.nearby_peds)
        install_ui()
        out(string.format("START Leonida First Responder measurement, no gameplay effect, clock %s", if on then "ok" else "missing"))
    end

    -- called at the end of each tick (after the mod's tick body), with the frame time dt in seconds
    function MT.tick_end(dt: number)
        if not on then
            return
        end
        ticks += 1
        tick_total += tick_sum
        if tick_sum > tick_max then
            tick_max = tick_sum
        end
        run_s += dt
        since_flush += dt
        since_spike += dt
        if dt > 0.04 then
            slow_frames += 1
        end

        local top = {}
        for name, ms in tick_acc do
            table.insert(top, { name = name, ms = ms })
        end
        table.sort(top, function(a: any, b: any) return a.ms > b.ms end)
        local parts = {}
        for i = 1, math.min(3, #top) do
            table.insert(parts, string.format("%s %.1f", top[i].name, top[i].ms))
        end
        local who = table.concat(parts, ", ")

        if since_spike >= 0.5 and (tick_sum >= 4 or lap_sum >= 4 or dt > 0.04) then
            since_spike = 0
            local ui = {}
            for name, ms in ui_parts do
                if ms >= 0.5 then
                    table.insert(ui, string.format("%s %.1f", name, ms))
                end
            end
            out(string.format("SPIKE t=%.1f s frame=%.1f ms ours=%.1f ms top: %s | whole tick %.1f ms, block %s %.1f | ui %s", run_s, dt * 1000,
                tick_sum, who, lap_sum, lap_top, lap_top_ms, table.concat(ui, ", ")))
        end

        ui_parts = {}
        tick_acc = {}
        tick_sum = 0.0
        lap_sum, lap_top, lap_top_ms = 0.0, "", 0.0

        if since_flush >= 30 then
            local avg = if ticks > 0 then tick_total / ticks else 0
            out(string.format("SUMMARY t=%.0f s ticks=%d our tick avg=%.2f ms max=%.1f ms frames>40ms=%d",
                run_s, ticks, avg, tick_max, slow_frames))
            local names = {}
            for name, _ in acc do
                table.insert(names, name)
            end
            table.sort(names, function(x: string, y: string) return acc[x].sum > acc[y].sum end)
            for i, name in names do
                if i > 13 then
                    break
                end
                local a = acc[name]
                out(string.format("  %s n=%d avg=%.3f max=%.2f sum=%.1f items avg=%.1f",
                    name, a.n, a.sum / math.max(a.n, 1), a.max, a.sum, a.items / math.max(a.n, 1)))
            end
            acc = {}
            since_flush = 0
            ticks = 0
            tick_total = 0.0
            tick_max = 0.0
            slow_frames = 0
        end
    end

    return MT
end
