-- Finding a suspect in the traffic: the people and cars around a point, the best candidate, and the record
-- (licence, priors, plate, what is in the car) that dispatch makes up for the driver.
-- Part of leonida_responder.luau; the main script calls the returned function once with the helpers it needs.

return function(M: any): any
    local C: any, V: any = M.C, M.V
    local MT: any = M.MT
    local rand, rand_int, pick, log, call, valid, pos = M.rand, M.rand_int, M.pick, M.log, M.call, M.valid, M.pos
    local vehicle_of, is_dead, speed, driver_of, is_cop_quiet, hint = M.vehicle_of, M.is_dead, M.speed, M.driver_of, M.is_cop_quiet, M.hint

    -- ---------------------------------------------------------------------------
    -- Finding a suspect in traffic
    -- ---------------------------------------------------------------------------

    -- VEHICLE::GET_CLOSEST_VEHICLE crashes the game in 1.0.2.1: model 0 always,
    -- and real model hashes too when that model is not loaded (null CModelInfo
    -- read at +0x4AAD563, seen twice). So we never call it. Instead we ask for the
    -- closest ped at points around the search area (PED::GET_CLOSEST_PED, confirmed
    -- in game) and take the car that ped is driving.
    C.POINTS_PER_TICK = 6
    C.PED_ANY = -1
    V.traffic_search_broken = false -- set if the search native ever errors
    V.traffic_buf = buffer.create(16)

    -- GET_CLOSEST_PED's five bool flags decide who it returns; one set may skip
    -- people in cars. If a search finds no driver, the mod tries the other 31 sets
    -- (one per pass) and keeps the first that finds one (storage "traffic_ped_flags").
    V.saved_tflags = vise.storage.get("traffic_ped_flags")
    V.traffic_flags = { true, false, false, false, true }
    V.traffic_flags_known = false
    if type(V.saved_tflags) == "table" and #V.saved_tflags == 5 then
        V.traffic_flags = V.saved_tflags :: any
        V.traffic_flags_known = true
    end

    local function mask_flags(mask: number): { boolean }
        local f = {}
        for bit = 0, 4 do
            table.insert(f, (mask // (2 ^ bit)) % 2 == 1)
        end
        return f
    end

    local function tflags_text(f: { boolean }): string
        local t = {}
        for _, v in f do
            table.insert(t, if v then "1" else "0")
        end
        return table.concat(t)
    end

    local function traffic_ped_at(x: number, y: number, z: number, radius: number, f: { boolean }): string?
        buffer.fill(V.traffic_buf, 0, 0)
        local ok, found = pcall(vise.native.call, "PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,i32->b",
            x, y, z, radius, f[1], f[2], V.traffic_buf, f[3], f[4], f[5], C.PED_ANY)
        if not ok then
            V.traffic_search_broken = true
            log("traffic search stopped for this session: " .. tostring(found))
            return nil
        end
        if found ~= true then
            return nil
        end
        local h = buffer.readstring(V.traffic_buf, 0, 16)
        return if valid(h) then h else nil
    end

    type Search = {
        mode: string, -- "callout" | "ahead"
        kind: any,
        x: number, y: number, z: number, radius: number,
        fx: number, fy: number, -- player facing (for "ahead")
        px: number, py: number,
        my_car: string?,
        index: number,
        points: { { number } },
        best_veh: string?, best_drv: string?, best_score: number,
        flags: { boolean },
        probe: number, -- -1 = normal pass, 0..31 = trying flag set `probe`
        hits: number, people: number, in_cars: number, drivers: number,
        seen: { [string]: boolean },
    }
    V.search = nil

    -- PED::GET_PED_NEARBY_VEHICLES ("h,u64->", research note) writes a pointer to
    -- a game-managed array of vehicle handles into the u64 we pass. The array's
    -- layout is not documented, so we read it with vise.memory.read (checked, it
    -- cannot crash) and keep every 16-byte slot that is a live vehicle
    -- (ENTITY::GET_ENTITY_TYPE == 2). GET_CLOSEST_PED never returns people in cars.
    V.nearby_out = buffer.create(8)
    V.nearby_broken = false
    V.nearby_dumped = false -- the "none found" dump is logged once

    -- Bicycles are no suspects, no event cars, no anchors (user wish 2026-12-14). VEHICLE::GET_VEHICLE_CLASS h->i32 is NOT in the
    -- verified list (user approved 2026-12-14): class 13 = cycles. An error switches the filter off for the session.
    V.cycle_filter_broken = false
    function V.is_cycle(veh: string): boolean
        if V.cycle_filter_broken then
            return false
        end
        local ok, cls = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_CLASS", "h->i32", veh)
        if not ok then
            V.cycle_filter_broken = true
            log("cycle filter off for this session: " .. tostring(cls))
            return false
        end
        if cls == 13 and not V.cycle_logged then
            V.cycle_logged = true
            log("cycle filter: a bicycle was left out of the suspect search")
        end
        return cls == 13
    end

    local function nearby_vehicles(me: string): { string }
        local list: { string } = {}
        if V.nearby_broken then
            return list
        end
        buffer.fill(V.nearby_out, 0, 0)
        local ok, err = pcall(vise.native.call, "PED::GET_PED_NEARBY_VEHICLES", "h,buf->", me, V.nearby_out)
        if not ok then
            V.nearby_broken = true
            log("nearby vehicles stopped for this session: " .. tostring(err))
            return list
        end
        local lo, hi = buffer.readu32(V.nearby_out, 0), buffer.readu32(V.nearby_out, 4)
        local addr = hi * 4294967296 + lo
        if addr < 65536 then
            log("nearby vehicles: no array (" .. string.format("0x%08X%08X", hi, lo) .. ")")
            return list
        end
        local mem = vise.memory.read(addr, 1024) or vise.memory.read(addr, 256)
        if mem == nil then
            log(string.format("nearby vehicles: array at 0x%X not readable", addr))
            return list
        end
        local seen: { [string]: boolean } = {}
        local size = buffer.len(mem)
        local off = 0
        while off + 16 <= size do
            local h = buffer.readstring(mem, off, 16)
            if not seen[h] then
                seen[h] = true
                -- The nearby array can still contain a retired preview's handle after deletion.
                if not (V.shop_is_stashed ~= nil and V.shop_is_stashed(h)) and valid(h) then
                    local ok_t, kind = pcall(vise.native.call, "ENTITY::GET_ENTITY_TYPE", "h->u32", h)
                    if ok_t and kind == 2 then
                        table.insert(list, h)
                    end
                end
            end
            off += 8
        end
        if #list == 0 and not V.nearby_dumped then
            V.nearby_dumped = true
            local hex = {}
            for i = 0, math.min(63, size - 1) do
                table.insert(hex, string.format("%02X", buffer.readu8(mem, i)))
            end
            log("nearby vehicles: none found; array starts " .. table.concat(hex))
        end
        return list
    end

    nearby_vehicles = MT.list("veh", nearby_vehicles) -- measurement only

    -- The same for people: PED::GET_PED_NEARBY_PEDS ("h,buf,i32->", research sig
    -- "h,u64,i32->" corroborated: ped, out array pointer, ped type to ignore) fills
    -- a game array like the vehicle list above. Slots with GET_ENTITY_TYPE == 1.
    V.nearby_peds_broken = false

    function V.nearby_peds(me: string): { string }
        local list: { string } = {}
        if V.nearby_peds_broken then
            return list
        end
        buffer.fill(V.nearby_out, 0, 0)
        local ok, err = pcall(vise.native.call, "PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", me, V.nearby_out, -1)
        if not ok then
            V.nearby_peds_broken = true
            log("nearby peds stopped for this session: " .. tostring(err))
            return list
        end
        local lo, hi = buffer.readu32(V.nearby_out, 0), buffer.readu32(V.nearby_out, 4)
        local addr = hi * 4294967296 + lo
        if addr < 65536 then
            log("nearby peds: no array")
            return list
        end
        local mem = vise.memory.read(addr, 1024) or vise.memory.read(addr, 256)
        if mem == nil then
            return list
        end
        local seen: { [string]: boolean } = {}
        local off = 0
        while off + 16 <= buffer.len(mem) do
            local h = buffer.readstring(mem, off, 16)
            if h ~= me and not seen[h] and vise.native.handle_valid(h) then
                seen[h] = true
                local ok_e, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", h)
                if ok_e and exists == true then
                    local ok_t, kind = pcall(vise.native.call, "ENTITY::GET_ENTITY_TYPE", "h->u32", h)
                    if ok_t and kind == 1 then
                        table.insert(list, h)
                    end
                end
            end
            off += 8
        end
        return list
    end

    -- where to look: a grid of small circles over the area
    local function search_points(mode: string, cx: number, cy: number, fx: number, fy: number): { { number } }
        local pts: { { number } } = {}
        if mode == "ahead" then
            for _, d in { -14, -7, 0, 7, 14 } do -- along the player's facing
                table.insert(pts, { cx + fx * d, cy + fy * d, 8 })
            end
            return pts
        end
        for ring = 1, 4 do
            local r = ring * 50
            local n = ring * 6
            for i = 0, n - 1 do
                local a = (i + rand()) / n * math.pi * 2
                table.insert(pts, { cx + math.cos(a) * r, cy + math.sin(a) * r, 30 })
            end
        end
        return pts
    end

    -- how good a candidate is (lower is better), or nil when it does not qualify
    local function score_candidate(s: any, veh: string): number?
        local vx, vy, vz = pos(veh)
        if vx == nil or V.is_cycle(veh) then
            return nil
        end
        local dx, dy = (vx :: number) - s.px, (vy :: number) - s.py
        local d = math.sqrt(dx * dx + dy * dy)
        if s.mode == "ahead" then
            if d < 3 or d > 45 then
                return nil
            end
            local along = (dx * s.fx + dy * s.fy) / d
            if along < 0.8 then
                return nil -- not in front of the player
            end
            return d
        end
        -- the game's nearby-vehicle list only reaches a few dozen metres, so a
        -- callout takes any driven car from 12 m out, preferring moving ones ~60 m away
        if d < 12 or d > 250 then
            return nil
        end
        -- a parked or standing car is no suspect for a callout (2026-12-14); a car that waits at a light for a moment is passed over too
        local v = speed(veh)
        if v < C.SUSPECT_MIN_MPS or (V.is_on_road ~= nil and not V.is_on_road(vx :: number, vy :: number, vz :: number)) then
            return nil
        end
        return math.abs(d - 60) + rand() * 30 + (if v > 2 then 0 else 80)
    end

    C.SUSPECT_MIN_MPS = 0.6 -- a callout suspect car moves at least this fast

    local function start_search(me: string, mode: string, kind: any): boolean
        if V.traffic_search_broken then
            return false
        end
        local px, py, pz = pos(me)
        if px == nil then
            return false
        end
        local my_car = vehicle_of(me)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", my_car or me)
        if not ok or type(fx) ~= "number" then
            fx, fy = 0, 1
        end
        local cx, cy, radius = px :: number, py :: number, 220
        if mode == "ahead" then
            cx, cy, radius = (px :: number) + fx * 22, (py :: number) + fy * 22, 26
        end
        V.search = {
            mode = mode, kind = kind,
            x = cx, y = cy, z = pz :: number, radius = radius,
            fx = fx, fy = fy :: number, px = px :: number, py = py :: number,
            my_car = my_car, index = 1, points = search_points(mode, cx, cy, fx, fy :: number),
            best_veh = nil, best_drv = nil, best_score = math.huge,
            flags = V.traffic_flags, probe = 31, -- no flag set returns people in cars (all 32 tried in game)
            hits = 0, people = 0, in_cars = 0, drivers = 0, seen = {},
        }
        -- first choice: the game's own list of vehicles near the player
        local s = V.search :: any
        local cars = nearby_vehicles(me)
        for _, veh in cars do
            if veh ~= my_car then
                s.in_cars += 1
                local drv = driver_of(veh)
                if drv ~= nil and drv ~= me and not is_dead(drv) and not is_cop_quiet(drv) then
                    s.drivers += 1
                    -- the list's slots may be short-lived handles; ask the game for
                    -- the car again through its driver to get a lasting one
                    local car = vehicle_of(drv) or veh
                    local sc = score_candidate(s, car)
                    if sc ~= nil and sc < s.best_score then
                        s.best_veh, s.best_drv, s.best_score = car, drv, sc
                    end
                end
            end
        end
        log(string.format("nearby vehicles: %d cars, %d with a driver, suspect %s", s.in_cars, s.drivers,
            if s.best_veh ~= nil then "yes" else "no"))
        if s.best_veh ~= nil then
            s.points = {} -- done: no ped probing needed
            s.probe = 31
        end
        return true
    end


    -- runs part of the search; returns true when it has finished
    -- runs part of the search; returns true when it has finished
    local function step_search(me: string): boolean
        local s = V.search
        if s == nil then
            return true
        end
        local done = 0
        while done < C.POINTS_PER_TICK and s.index <= #s.points do
            local pt = s.points[s.index]
            s.index += 1
            done += 1
            local ped = traffic_ped_at(pt[1], pt[2], s.z, pt[3], s.flags)
            if V.traffic_search_broken then
                return true
            end
            if ped ~= nil then
                s.hits += 1
            end
            if ped ~= nil and ped ~= me and not s.seen[ped] and not is_dead(ped) then
                s.seen[ped] = true
                s.people += 1
                local veh = vehicle_of(ped)
                if veh ~= nil then
                    s.in_cars += 1
                end
                if veh ~= nil and veh ~= s.my_car and driver_of(veh) == ped and not is_cop_quiet(ped) then
                    s.drivers += 1
                    local sc = score_candidate(s, veh)
                    if sc ~= nil and sc < s.best_score then
                        s.best_veh, s.best_drv, s.best_score = veh, ped, sc
                    end
                end
            end
        end
        return s.index > #s.points
    end

    C.STREETS = {
        "Palm Avenue", "Bayview Road", "Coral Way", "Mangrove Lane", "Pelican Drive",
        "Harbor Street", "Sawgrass Court", "Cypress Boulevard", "Sunset Terrace", "Marlin Road",
        "Orange Grove Drive", "Seagrape Lane", "Heron Way", "Key Street", "Lighthouse Road",
    }
    C.PRIORS = {
        "Petit vol", "Conduite sous influence", "Possession d'une substance controlee",
        "Conduite desordonnee", "Conduite imprudente", "Conduire avec un permis suspendu",
        "Batterie simple", "Intrusion", "Vandalisme", "Resister a un officier",
    }
    C.WARRANTS = {
        "Defaut de comparaitre devant le tribunal", "Violation de la probation", "Agression aggravee",
        "Grand vol de voiture", "Pension alimentaire pour enfants impayee", "Cambriolage",
    }
    -- found on the driver in a frisk
    C.CARRY = {
        { text = "un couteau pliant", arrest = false },
        { text = "un sac de cocaine", arrest = true },
        { text = "un rouleau de billets et une balance", arrest = true },
        { text = "une arme de poing chargee sans permis", arrest = true },
        { text = "quelques pilules en vrac", arrest = true },
    }
    C.LEGAL_BAC = 0.08

    -- a Florida-style tag "ABC D12" (no I, O, Q: easy to read out)
    C.PLATE_LETTERS = "ABCDEFGHJKLMNPRSTUVWXYZ"
    function V.make_plate(): string
        local function letter(): string
            local k = rand_int(1, #C.PLATE_LETTERS)
            return string.sub(C.PLATE_LETTERS, k, k)
        end
        return letter() .. letter() .. letter() .. " " .. letter() .. tostring(rand_int(0, 9)) .. tostring(rand_int(0, 9))
    end

    local function make_record(kind: any): any
        local license = "Valid"
        local roll = rand()
        if roll < 0.10 then
            license = "Suspended"
        elseif roll < 0.18 then
            license = "Expired"
        elseif roll < 0.22 then
            license = "None"
        end
        local contraband = nil
        if rand() < (kind.contraband or 0) then
            contraband = pick(C.CONTRABAND)
        end
        local carry = nil
        if rand() < (kind.contraband or 0) * 0.6 then
            carry = pick(C.CARRY)
        end
        local priors = {}
        for _ = 1, (if rand() < 0.35 then rand_int(1, 3) else 0) do
            table.insert(priors, string.format("%s (%d)", pick(C.PRIORS), rand_int(2012, 2025)))
        end
        local bac = 0.0
        if (kind.dui == true or kind.drunk == true) and rand() < 0.85 then
            bac = 0.08 + rand() * 0.12
        elseif rand() < 0.08 then
            bac = 0.02 + rand() * 0.09
        end
        bac = math.floor(bac * 100 + 0.5) / 100
        local name = pick(C.FIRST_NAMES) .. " " .. pick(C.LAST_NAMES)
        local stolen = kind.stolen == true
        local warrant = rand() < (kind.warrant or 0)
        local guilty = warrant or stolen or bac >= C.LEGAL_BAC or contraband ~= nil or carry ~= nil
        local rec: any = {
            name = name,
            plate = V.make_plate(),
            age = rand_int(18, 74),
            address = string.format("%d %s", rand_int(100, 9899), pick(C.STREETS)),
            license = license,
            priors = priors,
            warrant = warrant,
            warrant_for = if warrant then pick(C.WARRANTS) else nil,
            stolen = stolen,
            owner = if stolen then pick(C.FIRST_NAMES) .. " " .. pick(C.LAST_NAMES) else name,
            registration = if rand() < 0.12 then "Expired" else "Valid",
            insurance = if rand() < 0.12 then "None" else "Valid",
            bac = bac,
            dui = bac >= C.LEGAL_BAC,
            contraband = contraband,
            carry = carry,
            honest = not guilty or rand() < 0.35,
            nervous = guilty and rand() < 0.7,
            evaded = false,
            checked = false,
            searched = false,
            plate_run = false,
            breath_tested = false,
            frisked = false,
            -- what the officer can see at the window (told at the ID check: controles/checks.luau V.observations)
            no_seatbelt = rand() < 0.15, phone = rand() < 0.10, tint = rand() < 0.08, broken_light = rand() < 0.07,
        }
        if type(kind.record) == "table" then -- fixed fields from the call (lib/leonida_responder/missions/calls.luau)
            for k, v in kind.record do
                rec[k] = v
            end
        end
        return rec
    end

    local function arrest_justified(r: any): boolean
        return r.warrant or r.stolen or r.dui or r.evaded or r.drugs == true
            or (r.contraband ~= nil and r.contraband.arrest)
            or (r.carry ~= nil and r.carry.arrest)
            or (V.foot_arrest_ok ~= nil and V.foot_arrest_ok(r))
    end

    -- Fine catalog. `applies` says whether the offence really happened; `proof`
    -- names the check that shows it (a ticket backed by a check earns more).
    C.OFFENSES = {
        { text = "Passer un feu rouge", fine = 150, proof = nil,
            applies = function(r: any, kind: any): boolean
                return kind.violation == true or (kind.id == "self" and (r.event_kind == nil or r.event_kind == "redlight"))
            end },
        { text = "Exces de vitesse", fine = 180, proof = nil,
            applies = function(r: any, kind: any): boolean
                return kind.id == "self" and (r.event_kind == nil or r.event_kind == "speed")
            end },
        { text = "Conduite imprudente", fine = 350, proof = nil,
            applies = function(r: any, kind: any): boolean return kind.id == "dui" or r.evaded or r.event_kind == "reckless" end },
        { text = "Conduire avec un permis suspendu", fine = 500, proof = "checked",
            applies = function(r: any, kind: any): boolean return r.license == "Suspended" end },
        { text = "Permis de conduire expire", fine = 120, proof = "checked",
            applies = function(r: any, kind: any): boolean return r.license == "Expired" end },
        { text = "Conduire sans permis", fine = 300, proof = "checked",
            applies = function(r: any, kind: any): boolean return r.license == "None" end },
        { text = "Aucune preuve d'assurance", fine = 300, proof = "plate_run",
            applies = function(r: any, kind: any): boolean return r.insurance ~= "Valid" end },
        { text = "Immatriculation expiree", fine = 100, proof = "plate_run",
            applies = function(r: any, kind: any): boolean return r.registration ~= "Valid" end },
        { text = "Conteneur ouvert", fine = 200, proof = "searched",
            applies = function(r: any, kind: any): boolean
                return r.contraband ~= nil and not r.contraband.arrest
            end },
        { text = "Conduite sous influence", fine = 1000, proof = "breath_tested",
            applies = function(r: any, kind: any): boolean return r.dui end },
        { text = "Conduite sous l'emprise de drogues", fine = 1000, proof = "drug_tested",
            applies = function(r: any, kind: any): boolean return r.drugs == true end },
        -- seen at the window (records get these at random; the ID check says what you notice)
        { text = "Ceinture de securite non bouclee", fine = 75, proof = nil,
            applies = function(r: any, kind: any): boolean return r.no_seatbelt == true end },
        { text = "Telephone au volant", fine = 150, proof = nil,
            applies = function(r: any, kind: any): boolean return r.phone == true end },
        { text = "Vitres trop teintees", fine = 100, proof = nil,
            applies = function(r: any, kind: any): boolean return r.tint == true end },
        { text = "Feu defectueux", fine = 60, proof = nil,
            applies = function(r: any, kind: any): boolean return r.broken_light == true end },
        -- what the call or a witnessed event was about
        { text = "Delit de fuite apres un accident", fine = 500, proof = nil,
            applies = function(r: any, kind: any): boolean return kind.id == "hitrun" end },
        { text = "Course de rue", fine = 800, proof = nil,
            applies = function(r: any, kind: any): boolean return kind.id == "racing" end },
        { text = "Conduite a contresens", fine = 400, proof = nil,
            applies = function(r: any, kind: any): boolean return kind.id == "wrongway" end },
        { text = "Vol de carburant", fine = 300, proof = nil,
            applies = function(r: any, kind: any): boolean return kind.id == "driveoff" end },
        { text = "Refus d'obtemperer", fine = 750, proof = nil,
            applies = function(r: any, kind: any): boolean return r.evaded == true end },
        { text = "Distance de securite non respectee", fine = 120, proof = nil,
            applies = function(r: any, kind: any): boolean return r.event_kind == "reckless" or kind.id == "roadrage" end },
    }

    local function citation_justified(r: any, kind: any): boolean
        for _, o in (if kind.on_foot then C.FOOT_OFFENSES else C.OFFENSES) do
            if o.applies(r, kind) then
                return true
            end
        end
        return false
    end

    -- Checks at a traffic stop (plate, ID, questions, breath test, frisk) and the document cards: lib/leonida_responder/controles/checks.luau
    require("leonida_responder/controles/checks")({ C = C, V = V, rand_int = rand_int, pick = pick, hint = hint })

    return {
        mask_flags = mask_flags, tflags_text = tflags_text, nearby_vehicles = nearby_vehicles, start_search = start_search,
        step_search = step_search, make_record = make_record, arrest_justified = arrest_justified, citation_justified = citation_justified,
    }
end
