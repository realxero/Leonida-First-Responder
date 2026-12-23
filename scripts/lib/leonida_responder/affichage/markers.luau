-- What is marked on the screen: station icons, the suspect and call markers, the learned police cars, and what
-- dispatch tells about the direction of a chase.
-- Part of leonida_responder.luau; the main script calls the returned function once with the helpers it needs.

local store = require("leonida_responder/technique/store")

return function(M: any): any
    local C: any, V: any = M.C, M.V
    local log, call, valid, pos, dist, vehicle_of, speed = M.log, M.call, M.valid, M.pos, M.dist, M.vehicle_of, M.speed
    local driver_of, hint, stations, follow_blip, move_blip, remove_blip, nearby_vehicles = M.driver_of, M.hint, M.stations, M.follow_blip, M.move_blip, M.remove_blip, M.nearby_vehicles
    local nearest_station = M.nearest_station

    C.ICON_MAX_M = 100 -- icons show up to this far away (only near the station)
    C.ICON_MIN_M = 6 -- and hide when you stand at the station (the prompt is there)
    local ICON_NEAR_PX, ICON_FAR_PX = 56, 26
    local proj_x, proj_y = buffer.create(8), buffer.create(8)

    V.screen_check_t = 0.0
    V.screen_from = ""
    -- Auto: the size of the overlay window (vise.ui.viewport_size) is what icons are drawn in. The game's own number is a
    -- render target (3840x2160 on LarpCity and VODKA) and put icons 1.5x too far right/down on a 2560x1440 screen (2026-12-14).
    local function read_screen_size()
        local bw, bh = buffer.create(8), buffer.create(8)
        local ok, err = pcall(vise.native.call, "GRAPHICS::GET_ACTUAL_SCREEN_RESOLUTION", "buf,buf->", bw, bh)
        local w, h = buffer.readi32(bw, 0), buffer.readi32(bh, 0)
        local preset = C.SCREEN_PRESETS[V.screen_preset]
        local old_w, old_h, old_from, from = V.screen_w, V.screen_h, V.screen_from, V.screen_from
        local okv, vw, vh = pcall(vise.ui.viewport_size)
        if preset.w > 0 then
            V.screen_w, V.screen_h, from = preset.w, preset.h, "preset"
        elseif okv and type(vw) == "number" and type(vh) == "number" and vw >= 320 and vh >= 200 and vw <= 16384 and vh <= 16384 then
            V.screen_w, V.screen_h, from = vw, vh, "overlay window"
        elseif ok and w >= 320 and h >= 200 and w <= 16384 and h <= 16384 then
            V.screen_w, V.screen_h, from = w, h, "game"
        end
        V.screen_from = from
        if old_w ~= V.screen_w or old_h ~= V.screen_h or from ~= old_from then
            log(string.format("screen size: game says %s, overlay says %s, icons use %dx%d (%s)",
                if ok then string.format("%dx%d", w, h) else "error " .. tostring(err),
                if okv then string.format("%sx%s", tostring(vw), tostring(vh)) else "error", V.screen_w, V.screen_h, from))
        end
    end

    V.icon_log_accum = 0.0

    -- where each station's icon goes on screen this frame
    -- every 0.25 s: map markers follow the suspect and prisoners; the on-screen
    -- suspect marker is placed every tick
    -- On duty, police cars near you are unlocked, so you get in instead of
    -- breaking a window. No police model list exists for 1.0.2.1, so the mod
    -- learns models: any car a cop is driving is a police model (storage
    -- "police_models"), and empty cars parked at one of your stations count too.
    V.saved_models = store.get("police_models")
    V.police_models = {}
    -- the two patrol cars of the car shop (also backup and locker) are known from the start (a fresh install has seen no patrol car yet, 2026-12-14)
    C.PATROL_CARS = { "0xAB8A9425D879B1C4", "0xE72C86983FEF4C16" } -- vise-validate: model-hash
    for _, m in C.PATROL_CARS do
        V.police_models[m] = true
    end
    C.NOT_PATROL_CAR = "0x6D2E53BDC0867BE1" -- vise-validate: model-hash; our transport Burrito: its officer must not teach it
    if type(V.saved_models) == "table" then
        for _, m in V.saved_models do
            if type(m) == "string" and m ~= C.NOT_PATROL_CAR then
                V.police_models[m] = true
            end
        end
    end
    V.unlock_accum = 0.0
    V.unlocked = {}
    -- Parked police cars stay locked; yours comes from the patrol car shop.
    V.owned_models = {}
    do
        local saved = store.get("owned_models")
        if type(saved) == "table" then
            for _, m in saved do
                if type(m) == "string" then
                    V.owned_models[m] = true
                end
            end
        end
    end
    function V.own_model(model: string)
        V.owned_models[model] = true
        local list = {}
        for m in V.owned_models do
            table.insert(list, m)
        end
        table.sort(list)
        store.set("owned_models", list)
        V.unlocked = {} -- every parked car of the model is looked at again
    end
    C.STATION_LOT_M = 70

    local function learn_police_model(model: string)
        if V.police_models[model] or model == C.NOT_PATROL_CAR then
            return
        end
        V.police_models[model] = true
        local list = {}
        for m in V.police_models do
            table.insert(list, m)
        end
        table.sort(list)
        store.set("police_models", list)
        log("learned police car model " .. model)
    end

    -- police car? (a learned police model, or its light bar is on right now)
    function V.is_police_car(veh: string): boolean
        if veh ~= nil and veh == V.my_car then
            return true
        end
        local ok_m, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
        if ok_m and type(model) == "string" and V.police_models[model] then
            return true
        end
        local ok, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", veh)
        return ok and on == true
    end

    function V.learn_car(veh: string)
        local ok_m, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
        if ok_m and type(model) == "string" then
            learn_police_model(model)
        end
    end

    local function update_police_cars(me: string, dt: number)
        V.unlock_accum += dt
        if not M.on_duty() or V.unlock_accum < 1.0 or vehicle_of(me) ~= nil then
            return
        end
        V.unlock_accum = 0
        local _, station_d = nearest_station(me)
        for _, veh in nearby_vehicles(me) do
            local ok_m, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
            if ok_m and type(model) == "string" then
                local drv = driver_of(veh)
                if drv ~= nil then
                    local ok_c, cop = pcall(vise.native.call, "PED::_IS_PED_A_COP", "h->b", drv)
                    if ok_c and cop == true then
                        learn_police_model(model)
                    end
                elseif not V.unlocked[veh] and not (V.is_backup_car ~= nil and V.is_backup_car(veh)) then -- its officer must get back in
                    if V.police_models[model] then
                        -- parked patrol cars stay locked; only your car from the shop (or the one you drove last) is open
                        local ok_v, last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
                        local want = if veh == V.my_car or (ok_v and veh == last) then 1 else 2
                        local ok_l, lock = call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", veh)
                        if not ok_l or lock ~= want then
                            call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", veh, want)
                            log(string.format("police car %s: %s (lock was %s)", model,
                                if want == 1 then "unlocked, your car" else "locked",
                                if ok_l then tostring(lock) else "?"))
                        end
                        V.unlocked[veh] = true
                    end
                end
            end
        end
    end

    -- target not on screen and far away: a dot at the screen edge with the distance
    function V.edge_draw(x: number, y: number, z: number, d: number, name: string): any
        if d <= C.MARKER_NEAR_M or V.edge_off then
            return nil
        end
        local ok_c, cx, cy = pcall(vise.native.call, "CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
        local ok_r, _rx, _ry, yaw = pcall(vise.native.call, "CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2) -- radians
        if not ok_c or not ok_r then
            V.edge_off = true
            log("edge marker off: " .. tostring(if ok_c then _rx else cx))
            return nil
        end
        local fx, fy = V.edge_point(yaw, x - cx, y - cy)
        return { x = fx * V.screen_w, y = fy * V.screen_h, fx = fx, fy = fy, d = d, edge = true,
            label = name .. "  " .. V.fmt_dist(d), klabel = name .. "  ·  " .. V.fmt_dist(d) }
    end

    local function update_targets(me: string, dt: number)
        V.follow_accum += dt
        if V.follow_accum >= 0.25 then
            V.follow_accum = 0
            local st = M.stop()
            if st ~= nil and st.blip ~= nil then
                local h = if st.driver_out then st.driver else st.vehicle
                V.followed[st.blip] = h
                -- a suspect on foot (or out of the car) must not wear the car symbol
                local foot = st.driver_out == true or st.vehicle == st.driver
                if foot ~= (st.blip_foot == true) then
                    local id = follow_blip(h, C.COLOR_RED, if foot then "suspect_foot" else "suspect")
                    if id ~= nil then
                        remove_blip(st.blip)
                        st.blip, st.blip_foot = id, foot
                    end
                end
            end
            -- every follow_blip: partner, backup, service units, prisoners, events
            for id, h in V.followed do
                move_blip(id, h)
            end
        end
        local st = M.stop()
        local rc = V.respond
        if st == nil and rc ~= nil then
            local pl = rc.place
            local ok, on = pcall(vise.native.call, "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b",
                pl.x, pl.y, pl.z + 6, proj_x, proj_y)
            if ok and on == true then
                local sx, sy = buffer.readf32(proj_x, 0), buffer.readf32(proj_y, 0)
                if sx >= 0 and sx <= 1 and sy >= 0 and sy <= 1 then
                    local d = V.place_dist(me, pl)
                    V.suspect_draw = { x = sx * V.screen_w, y = sy * V.screen_h, fx = sx, fy = sy, call = true, d = d,
                        label = "APPEL  " .. V.fmt_dist(d), klabel = "CALL  ·  " .. V.fmt_dist(d) }
                    return
                end
            end
            V.suspect_draw = nil
            return
        end
        if st == nil or not valid(st.vehicle) then
            V.suspect_draw = nil
            return
        end
        local target = if st.driver_out and valid(st.driver) then st.driver else st.vehicle
        local tx, ty, tz = pos(target)
        local px, py, pz = pos(me)
        if tx == nil or px == nil then
            V.suspect_draw = nil
            return
        end
        local d = dist(px :: number, py :: number, pz :: number, tx :: number, ty :: number, tz :: number)
        local ok, on = pcall(vise.native.call, "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b",
            tx, ty, (tz :: number) + 2.2, proj_x, proj_y)
        if ok and on == true then
            local sx, sy = buffer.readf32(proj_x, 0), buffer.readf32(proj_y, 0)
            if sx >= 0 and sx <= 1 and sy >= 0 and sy <= 1 then
                V.suspect_draw = { x = sx * V.screen_w, y = sy * V.screen_h, fx = sx, fy = sy, d = d,
                    label = "SUSPECT  " .. V.fmt_dist(d),
                    klabel = "SUSPECT  ·  " .. V.fmt_dist(d) }
                return
            end
        end
        V.suspect_draw = V.edge_draw(tx :: number, ty :: number, tz :: number, d, "SUSPECT")
    end

    local function update_station_icons(me: string, dt: number)
        V.icon_log_accum += dt
        if not M.show_icons() or #stations == 0 then
            V.icon_draws = {}
            return
        end
        local x, y, z = pos(me)
        if x == nil then
            V.icon_draws = {}
            return
        end
        local draws: { IconDraw } = {}
        for _, s in stations do
            local d = dist(x :: number, y :: number, z :: number, s.x, s.y, s.z)
            if d >= C.ICON_MIN_M and d <= C.ICON_MAX_M then
                local ok, on = pcall(vise.native.call, "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b",
                    s.x, s.y, s.z + 4.0, proj_x, proj_y)
                if ok and on == true then
                    local sx, sy = buffer.readf32(proj_x, 0), buffer.readf32(proj_y, 0)
                    if V.icon_log_accum > 3 then -- diagnostics for the icon position, every 3 s
                        V.icon_log_accum = 0
                        log(string.format("icon: %.0f m away, projected (%.3f, %.3f) -> pixel (%.0f, %.0f)",
                            d, sx, sy, sx * V.screen_w, sy * V.screen_h))
                    end
                    if sx >= 0 and sx <= 1 and sy >= 0 and sy <= 1 then
                        local t = math.clamp((d - 20) / 80, 0, 1)
                        local label = V.fmt_dist(d)
                        table.insert(draws, {
                            x = sx * V.screen_w,
                            y = sy * V.screen_h,
                            size = ICON_NEAR_PX + (ICON_FAR_PX - ICON_NEAR_PX) * t,
                            image = if s.kind == "sheriff" then "leonida_responder/sheriff_station.png" else "leonida_responder/police_station.png",
                            label = label,
                            fx = sx,
                            fy = sy,
                            klabel = (if s.kind == "sheriff" then "SHERIFF  ·  " else "POLICE  ·  ") .. string.upper(label),
                        })
                    end
                end
            end
        end
        V.icon_draws = draws
    end

    -- Dispatch talks during a chase: every C.NEWS_S the suspect's heading, area and
    -- speed (from its own movement since the last update).
    C.NEWS_S = 15
    C.COMPASS = { "est", "nord-est", "nord", "nord-ouest", "ouest", "sud-ouest", "sud", "sud-est" }
    -- the flee style never stops for cars (that got it boxed in), so it rear-ends them at speed:
    -- brake by hand for a car right ahead, but stay fast enough to steer around it
    V.brake = { t = 0, allowed = math.huge }

    function V.flee_brake(s: any, me: string, v: number, dt: number): boolean
        local b = V.brake
        b.t -= dt
        if b.t <= 0 then
            b.t, b.allowed = 0.15, math.huge
            local x, y, z = pos(s.vehicle)
            local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", s.vehicle)
            if x ~= nil and ok and type(fx) == "number" and type(fy) == "number" then
                local look = v * 2 + 10
                -- the driver's and the officer's lists: either one alone may miss a car
                for _, list in { nearby_vehicles(s.driver), nearby_vehicles(me) } do
                    for _, o in list do
                        local ox, oy, oz = pos(o)
                        if o ~= s.vehicle and ox ~= nil then
                            local dx, dy = (ox :: number) - (x :: number), (oy :: number) - (y :: number)
                            local ahead = dx * fx + dy * fy
                            if ahead > 0 and ahead < look and math.abs(dx * fy - dy * fx) < 2.2
                                and math.abs((oz :: number) - (z :: number)) < 3 then
                                local ok_o, gx, gy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", o)
                                local lead = 0
                                if ok_o and type(gx) == "number" and type(gy) == "number" then
                                    lead = math.max(0, speed(o) * (gx * fx + gy * fy))
                                end
                                -- 6 m = two half car lengths, 12 m/s2 = a hard but believable stop
                                b.allowed = math.min(b.allowed, math.max(10, lead + math.sqrt(24 * math.max(0, ahead - 6))))
                            end
                        end
                    end
                end
            end
        end
        local allowed = math.min(if V.type_reckless(s) then math.huge else b.allowed, V.type_cap(s, me, dt))
        if v <= allowed then
            return false
        end
        local ok_w, grounded = call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS", "h->b", s.vehicle)
        if ok_w and grounded == true then
            call("VEHICLE::SET_VEHICLE_FORWARD_SPEED", "h,f32,b->", s.vehicle, math.max(allowed, v - 25 * dt), false)
        end
        return true
    end

    function V.pursuit_news(s: any, dt: number)
        s.news_timer -= dt
        if s.news_timer > 0 then
            return
        end
        s.news_timer = C.NEWS_S
        local x, y = pos(s.vehicle)
        if x == nil then
            return
        end
        local lx, ly = s.news_x, s.news_y
        s.news_x, s.news_y = x, y
        if lx == nil or ly == nil then
            return
        end
        local dx, dy = (x :: number) - lx, (y :: number) - ly
        if dx * dx + dy * dy < 400 then
            if s.stage == "pursuit" then
                hint("DISPATCH", "Le vehicule suspect a arrete de rouler. Abordez avec prudence.", 5)
            end
            return
        end
        local a = math.atan2(dy, dx) -- 0 = east (+x), counter-clockwise; +y is north on the map
        local i = (math.floor(a / (math.pi / 4) + 0.5) % 8) + 1
        local place = V.voice_place(x :: number, y :: number)
        local area = C.PLACE_NAMES[place] or "le secteur"
        hint("DISPATCH", string.format("Le suspect se dirige vers %s via %s, a environ %d mph.", C.COMPASS[i], area,
            math.floor(speed(s.vehicle) * 2.23694 / 5 + 0.5) * 5), 5)
    end

    return {
        read_screen_size = read_screen_size, update_police_cars = update_police_cars, update_targets = update_targets, update_station_icons = update_station_icons,
    }
end
