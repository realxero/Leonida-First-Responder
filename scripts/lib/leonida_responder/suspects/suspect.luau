-- Leonida First Responder: own suspects (user wish 2026-12-13). A call no longer picks a random car out of the traffic or a
-- person standing around: dispatch makes its own suspect (VISE::_CREATE_VEHICLE / _CREATE_PED, as the backup unit),
-- a civilian car with a driver (sporty ones for speed calls) on the road near the call, or a person at the place of a
-- call on foot. When anything fails (model, spawn, entity not found) the old search of the traffic takes over, so a
-- call never dies because of this module. Untested in game. Log prefix: "suspect:".
--   V.spawn_suspect(me, kind, place) -> true when a job was started (false: use the old search)
--   V.update_spawn_suspect(me, dt)   every tick on duty

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, pos, valid = M.log, M.call, M.pos, M.valid
    local vehicle_of, driver_of, dist_between, is_dead = M.vehicle_of, M.driver_of, M.dist_between, M.is_dead
    local rand, pick, nearby_vehicles, speed = M.rand, M.pick, M.nearby_vehicles, M.speed

    C.SUSPECT_OWN = vise.storage.get("own_suspects") ~= false -- F4 switch, on by default
    C.SPAWN_AHEAD_M = 60 -- centre of a local road search, ahead of the player
    C.SPAWN_ANCHOR_MIN_M, C.SPAWN_ANCHOR_MAX_M = 35, 110
    C.SPAWN_PREP_FOOT_M = 63 -- use the loaded ground on the approach side of the site
    C.SPAWN_PREP_M = 130 -- a call on the map: the suspect is made at the place when the officer gets this close and waits there
    C.PRE_SNAP_M = 70 -- a waiting suspect hangs frozen until the officer is this close (ground loaded), then it is put on the ground
    C.SPAWN_GROUND_MAX_M = 5 -- vehicle height tolerance
    local foot_offset = 0.8
    C.SPAWN_LOAD_S = 8
    C.SPAWN_FIND_S = 6
    C.SPAWN_FIND_R_M = 60 -- the spawned car is looked for this far around the spot (traffic snaps it to a lane)
    -- kinds that get a fast car
    C.SPAWN_SPORTY = { reckless = true, racing = true, hitrun = true, robbery = true, pursuit = true, pursuit_join = true, fugitive = true, shooter = true }

    local pool: any = nil
    do
        local ok, p = pcall(require, "leonida_responder/suspects/pool")
        if ok and type(p) == "table" then
            pool = p
        else
            log("suspect: pool not available, old search stays: " .. tostring(p))
        end
    end

    V.sp = nil :: any

    -- Height of the ground under (x, y), searched downwards from 1.5 m above `zref`, so a roof, a sign or a tree above the
    -- place is not taken for the ground (2026-12-14: people and cars hung over palm trees / stood on roofs). nil = not known
    -- (collision not loaded yet, typical 100+ m away) or the native failed. MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD is in
    -- natives-verified-1.0.2.1.md as v3,u64,u64->b (out f32*, out aligned vec3*); here both out pointers are buffers.
    local gz_out, gn_out = buffer.create(16), buffer.create(16)
    V.ground_broken = false
    V.ground_logged = 0
    function V.ground_z(x: number, y: number, zref: number): number?
        if V.ground_broken then
            return nil
        end
        buffer.fill(gz_out, 0, 0)
        buffer.fill(gn_out, 0, 0)
        local ok, found = pcall(vise.native.call, "MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b",
            x, y, zref + 1.5, gz_out, gn_out)
        if not ok then
            V.ground_broken = true
            log("ground: probe off for this session: " .. tostring(found))
            return nil
        end
        local gz = buffer.readf32(gz_out, 0)
        if V.ground_logged < 6 then
            V.ground_logged += 1
            log(string.format("ground: probe at (%.0f, %.0f) from z %.1f: found %s, z %.2f", x, y, zref + 1.5, tostring(found), gz))
        end
        if found ~= true or gz ~= gz or gz < -300 or gz > 3000 then
            return nil
        end
        return gz
    end

    -- Where a helper unit (tow truck, ambulance, backup car) appears. 2026-12-13: units made 40 m (tow) and 70 m (backup) behind
    -- a scene were never found ("backup: car not found"): the game's nearby lists only reach 50-66 m around the PLAYER, and the
    -- spawned vehicle can only be picked up from them. So the unit appears on a road close to the player: behind a moving
    -- traffic car (same lane = a road), else behind the officer's own / last car. x, y, z, heading, how (for the log).
    C.UNIT_ANCHOR_MIN_M, C.UNIT_ANCHOR_MAX_M, C.UNIT_BEHIND_M = 12, 28, 14
    function V.unit_spot(me: string): (number?, number?, number?, number?, string?)
        local best, best_score = nil, math.huge
        local mine = vehicle_of(me)
        for _, veh in nearby_vehicles(me) do
            local d = dist_between(me, veh)
            if veh ~= mine and not V.is_cycle(veh) and d >= C.UNIT_ANCHOR_MIN_M and d <= C.UNIT_ANCHOR_MAX_M and speed(veh) > 3 and driver_of(veh) ~= nil then
                local sc = math.abs(d - 20)
                if sc < best_score then
                    best, best_score = veh, sc
                end
            end
        end
        local how = "behind a traffic car"
        local src = best
        if src == nil then
            how = "behind your car"
            src = mine
            if src == nil then
                local ok, last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
                if ok and last ~= nil and valid(last) and dist_between(me, last) <= 30 then
                    src = last
                end
            end
        end
        if src == nil then
            return nil, nil, nil, nil, "no road near you (no traffic, no car of yours)"
        end
        local x, y, z = pos(src)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", src)
        if x == nil or not ok or type(fx) ~= "number" or type(fy) ~= "number" then
            return nil, nil, nil, nil, "no position"
        end
        return (x :: number) - (fx :: number) * C.UNIT_BEHIND_M, (y :: number) - (fy :: number) * C.UNIT_BEHIND_M,
            (z :: number) + 0.5, math.atan2(-(fx :: number), fy :: number), how
    end

    -- A start point on the player's own way: about 90 m of driving back along the recorded trail, facing the way the player
    -- drove. By straight distance alone it could be a side street, and the unit had to turn round. nil = no usable trail.
    function V.trail_back(pts: { { number } }, x: number, y: number): { number }?
        local n = #pts
        if n < 2 or (pts[n][1] - x) ^ 2 + (pts[n][2] - y) ^ 2 > 60 * 60 then
            return nil
        end
        local along, found = 0, nil :: { number }?
        for i = n - 1, 1, -1 do
            local a, b = pts[i], pts[i + 1]
            local dx, dy = b[1] - a[1], b[2] - a[2]
            local seg = math.sqrt(dx * dx + dy * dy)
            along += seg
            if seg > 30 or along > 200 then
                break -- a gap (teleport, reload) or too far back
            end
            if (a[1] - x) ^ 2 + (a[2] - y) ^ 2 >= 60 * 60 then
                found = { a[1], a[2], a[3], math.deg(math.atan2(-dx, dy)) }
                if along >= 90 then
                    break
                end
            end
        end
        return found
    end

    local function hash(key: string): string
        return "0x" .. key
    end

    local function pick_car(kind: any): string?
        if pool == nil then
            return nil
        end
        local sporty = C.SPAWN_SPORTY[kind.id] == true
        local weights = if sporty
            then { { "sport", 4 }, { "muscle", 3 }, { "coupe", 2 }, { "sedan", 1 } }
            else { { "sedan", 4 }, { "compact", 2 }, { "suv", 3 }, { "pickup", 2 }, { "coupe", 1 }, { "muscle", 1 }, { "sport", 0.5 }, { "van", 1 } }
        for _ = 1, 8 do
            local total = 0
            for _, w in weights do
                total += w[2]
            end
            local roll, acc, group = rand() * total, 0, "sedan"
            for _, w in weights do
                acc += w[2]
                if roll <= acc then
                    group = w[1]
                    break
                end
            end
            local list = pool.cars[group]
            if list ~= nil and #list > 0 then
                local m = hash(pick(list))
                if not V.police_models[m] and not V.police_models[string.upper(m)] then -- never a model that is a patrol car too
                    return m
                end
            end
        end
        return nil
    end

    local function pick_ped(): string?
        if pool == nil then
            return nil
        end
        local list = if rand() < 0.6 then pool.peds_m else pool.peds_f
        if list == nil or #list == 0 then
            return nil
        end
        return hash(pick(list))
    end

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

    -- Use the value-only road query documented for 1.0.2.1. The node query
    -- takes aligned out-pointers and is not needed here.
    function V.is_on_road(x: number, y: number, z: number): boolean
        local ok, road = call("PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z)
        return ok and road == true
    end

    local function car_spot(me: string, place: any?): (number?, number?, number?, number?)
        local px, py, pz = pos(me)
        if px == nil or py == nil or pz == nil then
            return nil
        end
        local tx, ty, tz = px, py, pz
        local player_car = vehicle_of(me)
        local _, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", player_car or me)
        if type(fx) ~= "number" or type(fy) ~= "number" then
            fx, fy = 0, 1
        end
        if place ~= nil then
            tx, ty, tz = place.x, place.y, place.z
        else
            tx, ty = px + fx * C.SPAWN_AHEAD_M, py + fy * C.SPAWN_AHEAD_M
        end

        local traffic = nearby_vehicles(me)
        local occupied = {}
        local anchor, best = nil, math.huge
        for _, v in traffic do
            local x, y, z = pos(v)
            if x ~= nil and y ~= nil and z ~= nil then
                table.insert(occupied, { x, y, z })
                local d2 = (x - px) ^ 2 + (y - py) ^ 2
                if v ~= player_car and d2 >= C.SPAWN_ANCHOR_MIN_M ^ 2 and d2 <= C.SPAWN_ANCHOR_MAX_M ^ 2
                    and speed(v) > 3 and driver_of(v) ~= nil and not V.is_cycle(v) then
                    local score = (x - tx) ^ 2 + (y - ty) ^ 2
                    if score < best and score <= 60 ^ 2 and math.abs(z - tz) <= C.SPAWN_GROUND_MAX_M
                        and V.is_on_road(x, y, z) then
                        anchor, best = v, score
                    end
                end
            end
        end

        local function road_height(x: number, y: number, zref: number): number?
            if (x - px) ^ 2 + (y - py) ^ 2 < 18 ^ 2 or not V.is_on_road(x, y, zref) then
                return nil
            end
            local z = V.ground_z(x, y, zref)
            if z == nil or math.abs(z - zref) > C.SPAWN_GROUND_MAX_M or not V.is_on_road(x, y, z) then
                return nil
            end
            for _, p in occupied do
                if math.abs(p[3] - z) < 3 and (p[1] - x) ^ 2 + (p[2] - y) ^ 2 < 9 ^ 2 then
                    return nil
                end
            end
            return z
        end
        local function road_heading(x: number, y: number, z: number, heading: number): number?
            for i = 0, 3 do
                local h = heading + i * math.pi / 4
                local dx, dy = -math.sin(h) * 7, math.cos(h) * 7
                if V.is_on_road(x + dx, y + dy, z) and V.is_on_road(x - dx, y - dy, z) then
                    return h
                end
            end
            return nil
        end

        local preferred = math.atan2(-fx, fy)
        if anchor ~= nil then
            local x, y, z = pos(anchor)
            local ok, ax, ay = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", anchor)
            if x ~= nil and y ~= nil and z ~= nil and ok and type(ax) == "number" and type(ay) == "number" then
                preferred = math.atan2(-ax, ay)
                local rx, ry = x - ax * 22, y - ay * 22
                local rz = road_height(rx, ry, z)
                if rz ~= nil then
                    local h = road_heading(rx, ry, rz, preferred)
                    if h ~= nil then return rx, ry, rz + 0.6, h end
                end
            end
        end
        for _, radius in { 0, 12, 24, 42 } do
            for i = 0, (if radius == 0 then 0 else 7) do
                local angle = i * math.pi / 4
                local x, y = tx + math.cos(angle) * radius, ty + math.sin(angle) * radius
                local z = road_height(x, y, tz)
                if z ~= nil then
                    local h = road_heading(x, y, z, preferred)
                    if h ~= nil then return x, y, z + 0.6, h end
                end
            end
        end
        log("suspect: no clear road with loaded ground; using traffic instead")
        return nil
    end

    -- The POI marker can sit above street level. Use the officer's ground and, when available,
    -- a vehicle already driving on the road near the scene to follow the local slope.
    function V.foot_street_z(me: string, place: any?): number?
        local px, py, pz = pos(me)
        if px == nil or py == nil or pz == nil then
            return nil
        end
        local ground = V.ground_z(px, py, pz)
        local level = if ground ~= nil and ground <= pz + 0.3 and pz - ground <= 3 then ground else pz - foot_offset
        if place == nil then
            return level
        end
        local closest, road_z = 36 ^ 2, nil
        for _, car in nearby_vehicles(me) do
            local x, y, z = pos(car)
            if x ~= nil and y ~= nil and z ~= nil and math.abs(z - level) <= 3 then
                local d2 = (x - place.x) ^ 2 + (y - place.y) ^ 2
                if d2 < closest and speed(car) > 2 and V.is_on_road(x, y, z) then
                    local floor = V.ground_z(x, y, z)
                    if floor ~= nil and math.abs(floor - z) <= 1.5 then
                        closest, road_z = d2, floor
                    end
                end
            end
        end
        return road_z or level
    end

    function V.foot_ground_z(x: number, y: number, street: number): number?
        -- The probe starts 1.5 m above its input. Keep it close to the street so it cannot pick a roof above.
        local z = V.ground_z(x, y, street - 0.4)
        return if z ~= nil and z >= street - 2 and z <= street + 1.0 then z else nil
    end

    -- 1.1.3 foot-search uses the same verified street level as the FR spawn rules.
    V.street_at = setmetatable({}, { __mode = "k" })
    function V.street_spot(me: string, place: any): (number?, number?, number?)
        local street = V.foot_street_z(me, place)
        if street == nil then return nil end
        V.street_at[place] = street
        local z = V.foot_ground_z(place.x, place.y, street)
        if z ~= nil then return place.x, place.y, z end
        return nil
    end

    local view_x, view_y = buffer.create(16), buffer.create(16)
    function V.spawn_in_view(x: number, y: number, z: number): boolean
        local ok, visible = call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", x, y, z, view_x, view_y)
        if not ok or visible ~= true then
            return false
        end
        local sx, sy = buffer.readf32(view_x, 0), buffer.readf32(view_y, 0)
        return sx >= 0 and sx <= 1 and sy >= 0 and sy <= 1
    end

    local function foot_spot(me: string, place: any?, wait: boolean?): (number?, number?, number?, number?)
        local px, py = pos(me)
        local street = V.foot_street_z(me, place)
        if px == nil or py == nil or street == nil then
            return nil
        end
        local tx, ty, heading = px, py, 0
        if place ~= nil then
            tx, ty = place.x, place.y
            heading = math.atan2(py - ty, px - tx) -- favour the approach side of the building
        else
            local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", vehicle_of(me) or me)
            heading = if ok and type(fx) == "number" and type(fy) == "number" then math.atan2(fy, fx) else math.pi / 2
        end
        local distances = if place ~= nil then { 8, 15, 23 } else { 28, 40, 18 }
        for _, radius in distances do
            for _, turn in { 0, 1, -1, 2, -2 } do
                local a = heading + turn * math.pi / 4
                local x, y = tx + math.cos(a) * radius, ty + math.sin(a) * radius
                local d2 = (x - px) ^ 2 + (y - py) ^ 2
                if d2 >= 14 ^ 2 and (not wait or d2 <= 53 ^ 2) then
                    local z = V.foot_ground_z(x, y, street)
                    if z ~= nil and not V.is_on_road(x, y, z) and (d2 >= 28 ^ 2 or not V.spawn_in_view(x, y, z + 1.0)) then
                        return x, y, z + foot_offset, rand() * 6.28
                    end
                end
            end
        end
        return nil
    end

    -- Peds made by _CREATE_PED can arrive hidden. Do not snap them from above:
    -- that can move a pedestrian inside a building back up to its roof.
    function V.show_spawned_ped(ped: string)
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
        call("ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", ped, 255, false)
    end

    function V.place_spawned_ped(ped: string, x: number, y: number, z: number): boolean
        return call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x, y, z, false, false, false, 0.0)
    end

    function V.ped_on_spawn_level(ped: string, x: number, y: number, z: number): boolean
        local px, py, pz = pos(ped)
        return px ~= nil and py ~= nil and pz ~= nil and (px - x) ^ 2 + (py - y) ^ 2 <= 5 ^ 2
            and math.abs(pz - z) <= 1.25
    end

    local function release_models(j: any)
        for _, m in { j.model, j.ped_model } do
            if m ~= nil then
                call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", m)
            end
        end
    end

    local function fail(me: string, j: any, why: string)
        release_models(j)
        for _, h in { j.ped, j.car } do -- nothing of a failed try stays in the world
            if h ~= nil and valid(h) then
                V.keep_driver(h, false)
                V.delete_entity(h)
            end
        end
        V.sp = nil
        if j.wait then
            -- made ahead of time at the place: nothing to take over now; on arrival the normal hunt runs
            log("suspect: spawn at the place failed (" .. why .. "), the hunt runs on arrival")
            V.pre_failed = true
            return
        end
        log("suspect: spawn failed (" .. why .. "), old search takes over")
        if not M.fallback(me, j.kind, j.place) then
            M.fail_call()
        end
    end

    -- wait: made at the place ahead of the officer's arrival; it stands there (V.pre) until V.use_pre_suspect
    function V.spawn_suspect(me: string, kind: any, place: any?, wait: boolean?): boolean
        if not C.SUSPECT_OWN or pool == nil or V.sp ~= nil or V.spawn_broken then
            return false
        end
        local foot = kind.on_foot == true
        local x, y, z, h
        if foot then
            x, y, z, h = foot_spot(me, place, wait)
        else
            x, y, z, h = car_spot(me, place)
        end
        V.pre_failed = false
        local ped_model = pick_ped()
        local model = if foot then nil else pick_car(kind)
        if x == nil or ped_model == nil or (not foot and model == nil) then
            log("suspect: no spot or model, old search")
            return false
        end
        call("STREAMING::REQUEST_MODEL", "u64->", ped_model)
        if model ~= nil then
            call("STREAMING::REQUEST_MODEL", "u64->", model)
        end
        V.sp = { kind = kind, place = place, foot = foot, model = model, ped_model = ped_model, x = x, y = y, z = z, h = h,
            phase = "load", t = 0.0, known = {}, wait = wait == true }
        log(string.format("suspect: spawning %s%s at (%.0f, %.0f)", if foot then "a person" else "a car ", tostring(model or ""), x :: number, y :: number))
        return true
    end

    function V.update_spawn_suspect(me: string, dt: number)
        local j = V.sp
        if j == nil then
            return
        end
        j.t += dt
        if j.phase == "load" then
            local ok_p, ped_ok = call("STREAMING::HAS_MODEL_LOADED", "u64->b", j.ped_model)
            local car_ok = true
            if j.model ~= nil then
                local ok_c, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", j.model)
                car_ok = ok_c and loaded == true
            end
            if ok_p and ped_ok == true and car_ok then
                for _, v in nearby_vehicles(me) do
                    j.known[v] = true
                end
                for _, p in V.nearby_peds(me) do
                    j.known[p] = true
                end
                local ok, taken
                if j.foot then
                    if V.create_ped then ok, taken = pcall(V.create_ped, j.ped_model, j.x, j.y, j.z, j.h)
                    else ok, taken = call("VISE::_CREATE_PED", "u64,v3,f32->i32", j.ped_model, j.x, j.y, j.z, j.h) end
                    j.phase = "find_ped"
                else
                    ok, taken = pcall(vise.native.call, "VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", j.model, j.x, j.y, j.z, j.h)
                    j.phase = "find_car"
                end
                if ok and taken == 0 then
                    j.phase = "load" -- the queue is busy: again next tick
                    return
                end
                if not ok or taken ~= 1 then
                    fail(me, j, "create answered " .. tostring(if ok then taken else "an error"))
                    return
                end
                j.t = 0.0
            elseif j.t > C.SPAWN_LOAD_S then
                fail(me, j, "model did not load")
            end
            return
        end
        if j.phase == "find_car" then
            local cars = nearby_vehicles(me)
            local car = find_near(cars, j.model, j.x, j.y, C.SPAWN_FIND_R_M, true, j.known)
            j.cars_seen = #cars
            if car ~= nil then
                j.car = car
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
                -- the car may have snapped to a lane: the driver appears beside where it really is
                local cx, cy, cz = pos(car)
                if cx == nil or cy == nil or cz == nil or math.abs(cz - j.z) > C.SPAWN_GROUND_MAX_M
                    or not V.is_on_road(cx, cy, cz) then
                    fail(me, j, "spawned car did not settle on the road")
                    return
                end
                j.x, j.y, j.z = cx, cy, cz
                local ok, taken
                if V.create_ped then ok, taken = pcall(V.create_ped, j.ped_model, j.x + 2.5, j.y, j.z + 0.3, 0.0)
                else ok, taken = pcall(vise.native.call, "VISE::_CREATE_PED", "u64,v3,f32->i32", j.ped_model, j.x + 2.5, j.y, j.z + 0.3, 0.0) end
                if ok and taken == 1 then
                    j.phase, j.t = "find_ped", 0.0
                else
                    fail(me, j, "driver refused: " .. tostring(taken))
                end
            elseif j.t > C.SPAWN_FIND_S then
                -- diagnosis: is the model in the list anywhere (any distance), how many cars does the list hold
                local anywhere = find_near(nearby_vehicles(me), j.model, pos(me), select(2, pos(me)), 100000, false, j.known)
                fail(me, j, string.format("car not found within %d m of the spot (list: %d cars, model anywhere in it: %s)",
                    C.SPAWN_FIND_R_M, j.cars_seen or 0, tostring(anywhere ~= nil)))
            end
            return
        end
        if j.phase == "find_ped" then
            local peds = V.nearby_peds(me)
            local ped = find_near(peds, j.ped_model, j.x, j.y, if j.foot then 12 else 40, false, j.known)
            j.peds_seen = #peds
            if ped ~= nil and (j.foot or j.car ~= nil) then
                if j.foot then
                    j.ped = ped
                    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
                    if not V.place_spawned_ped(ped, j.x, j.y, j.z) then
                        fail(me, j, "pedestrian placement refused")
                        return
                    end
                    V.show_spawned_ped(ped)
                    j.phase, j.t = "foot_ground", 0
                    return
                end
                if j.car == nil or not valid(j.car) then
                    fail(me, j, "car vanished")
                    return
                end
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
                V.show_spawned_ped(ped)
                V.keep_driver(ped, true)
                call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, j.car, -1)
                call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", j.car, true, true, false)
                j.ped = ped
                j.phase, j.t = "seat", 0.0
            elseif j.t > C.SPAWN_FIND_S then
                fail(me, j, string.format("person not found (list: %d peds, model anywhere in it: %s)", j.peds_seen or 0,
                    tostring(find_near(V.nearby_peds(me), j.ped_model, 0, 0, 1e9, false, j.known) ~= nil)))
            end
            return
        end
        if j.phase == "foot_ground" then
            if j.t < 0.3 then
                return
            end
            if not valid(j.ped) or is_dead(j.ped) or not V.ped_on_spawn_level(j.ped, j.x, j.y, j.z) then
                fail(me, j, "person left the verified street level")
                return
            end
            release_models(j)
            V.sp = nil
            if j.wait then
                V.keep_driver(j.ped, true)
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", j.ped, true)
                V.pre = { kind = j.kind, ped = j.ped, foot = true, x = j.x, y = j.y, z = j.z }
                log(string.format("suspect: pedestrian staged at street level (z %.2f)", j.z))
            else
                log(string.format("suspect: person ready at street level (z %.2f)", j.z))
                V.foot_found(me, j.kind, j.ped)
            end
            return
        end
        if j.phase == "seat" then
            -- a frame after the seat change: the car drives off like traffic
            if j.t < 0.3 then
                return
            end
            if j.ped == nil or j.car == nil or not valid(j.ped) or not valid(j.car) or vehicle_of(j.ped) ~= j.car then
                fail(me, j, "driver did not get in")
                return
            end
            if j.wait then
                call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", j.car, true)
                release_models(j)
                V.sp = nil
                V.pre = { kind = j.kind, car = j.car, ped = j.ped, zref = j.z }
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", j.car, true)
                log(string.format("suspect: car waits at the place, model %s", tostring(j.model)))
                return
            end
            local sporty = C.SPAWN_SPORTY[j.kind.id] == true
            V.ai("release", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", j.ped, j.car, if sporty then 30.0 else 17.0, C.STYLE_NORMAL, false)
            release_models(j)
            V.sp = nil
            log(string.format("suspect: car ready, model %s", tostring(j.model)))
            M.found(me, j.kind, j.car, j.ped)
        end
    end

    -- a waiting suspect was made 130 m away, where the ground is not loaded (2026-12-13: it hung in the air): it stays
    -- frozen, the collision at its spot is requested every tick, and once the officer is C.PRE_SNAP_M away it is put on the ground
    function V.snap_pre(me: string, force: boolean?)
        local p = V.pre
        if p == nil or p.foot or p.snapped then
            return
        end
        local e = p.car
        if e == nil or not valid(e) then
            return
        end
        local x, y, z = pos(e)
        local mx, my = pos(me)
        if x == nil or mx == nil then
            return
        end
        call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", x, y, z)
        local snap_distance = if p.kind.join_pursuit then 90 else C.PRE_SNAP_M
        if not force and math.sqrt(((x :: number) - (mx :: number)) ^ 2 + ((y :: number) - (my :: number)) ^ 2) > snap_distance then
            return
        end
        -- the ground under the waiting suspect, looked for from the height of the place (not from the roof / the tree top above):
        -- not known yet = keep it frozen and ask again next tick (the officer is still on the way), unless the officer is there
        local zref = p.zref or (z :: number)
        local gz = V.ground_z(x :: number, y :: number, zref)
        if gz == nil and not force then
            return
        end
        if gz ~= nil and math.abs(gz - zref) <= C.SPAWN_GROUND_MAX_M then
            call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", e, x, y, gz + 0.6, false, false, false, 0.0)
            log(string.format("suspect: waiting suspect moved to the ground (was %.1f m %s)", math.abs((z :: number) - gz),
                if (z :: number) > gz then "above it" else "below it"))
        else
            log(string.format("suspect: ground at the waiting suspect is %s (place height %.1f), it stays where it is",
                if gz == nil then "unknown" else string.format("%.1f", gz), zref))
        end
        p.snapped = true
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", e, false)
        call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", e, false, 0, false)
        call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", e, true)
        log("suspect: waiting suspect put on the ground")
    end

    -- the officer is at the place: the waiting suspect becomes the call's suspect. false: none (the normal hunt runs)
    V.pre = nil :: any
    V.pre_failed = false
    function V.use_pre_suspect(me: string, kind: any): boolean
        local p = V.pre
        if p == nil or p.kind ~= kind then
            return false
        end
        if p.foot then
            if not valid(p.ped) or is_dead(p.ped) or not V.ped_on_spawn_level(p.ped, p.x, p.y, p.z) then
                V.drop_pre_suspect()
                return false
            end
            V.pre = nil
            V.keep_driver(p.ped, false)
            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p.ped, false)
            V.foot_found(me, kind, p.ped)
            return true
        end
        V.snap_pre(me, true)
        if p.car ~= nil and valid(p.car) then
            local x, y, z = pos(p.car)
            if x == nil or y == nil or z == nil or not V.is_on_road(x, y, z) then
                V.drop_pre_suspect()
                return false
            end
        end
        V.pre = nil
        if p.ped == nil or not valid(p.ped) or is_dead(p.ped) then
            return false
        end
        if p.car == nil or not valid(p.car) or vehicle_of(p.ped) ~= p.car then
            return false
        end
        call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", p.car, false)
        local sporty = C.SPAWN_SPORTY[kind.id] == true
        V.ai("release", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", p.ped, p.car, if sporty then 30.0 else 17.0, C.STYLE_NORMAL, false)
        M.found(me, kind, p.car, p.ped)
        return true
    end

    -- the call is over before the officer arrived: the waiting suspect goes away
    function V.drop_pre_suspect()
        local p = V.pre
        V.pre, V.pre_failed = nil, false
        if p ~= nil then
            for _, h in { p.ped, p.car } do
                if h ~= nil and valid(h) then
                    V.keep_driver(h, false)
                    V.delete_entity(h)
                end
            end
        end
    end

    -- the job is dropped when the call goes away (end of duty, cancelled call)
    function V.cancel_spawn_suspect()
        local j = V.sp
        if j ~= nil then
            for _, entity in { j.ped, j.car } do
                if entity ~= nil and valid(entity) then
                    V.keep_driver(entity, false)
                    V.delete_entity(entity)
                end
            end
            release_models(j)
            V.sp = nil
        end
        V.drop_pre_suspect()
    end
end
