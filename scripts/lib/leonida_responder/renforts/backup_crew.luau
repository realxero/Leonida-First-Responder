-- Leonida First Responder: which patrol car and uniform a backup unit gets, and the crew of a NOOSE vehicle.
-- Loaded by lib/leonida_responder/renforts/backup.luau with the same helpers. The Rust plugin only knows the car and its driver:
-- the two other tactical officers are spawned, armed, taken out and put back here.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, pos, valid = M.log, M.call, M.pos, M.valid
    local dist_between, vehicle_of, is_dead, rand = M.dist_between, M.vehicle_of, M.is_dead, M.rand

    -- ---------------------------------------------------------------------
    -- Patrol fleet: mostly Stanier and Lowline, each with a uniform that fits its livery
    -- ---------------------------------------------------------------------
    local UNIFORMS = { -- the dispatch officers of the game, men and women
        vice_city = { "0x905A787467808668", "0xD7514B926F90F07D" }, -- vise-validate: model-hash
        vice_beach = { "0x94158A5F6B0C450A", "0x1A9F44711FCC6BCE" }, -- vise-validate: model-hash
        vice_dale = { "0x201899B2A249F0FC", "0x1DBEF8DDE258D670" }, -- vise-validate: model-hash
        leonida = { "0xB626FC185E068812", "0x51E85DCDE2E476A1" }, -- vise-validate: model-hash
        west_side = { "0xBC5F27FD146C4DC7", "0x1D37423FBF83F041" }, -- vise-validate: model-hash
        kalaga = { "0x48FA43A3052A9F80", "0x36CB5213A45139F9" }, -- vise-validate: model-hash
    }
    local CITY = { "vice_city", "vice_beach", "west_side", "kalaga" }
    local STANIER, LOWLINE = "0xBF0A70C52349C98F", "0xE72C86983FEF4C16" -- vise-validate: model-hash
    local BUFFALO, MONTAGNE = "0x006FB8715D528CAE", "0xAB8A9425D879B1C4" -- vise-validate: model-hash
    C.BACKUP_FLEET = {
        { model = STANIER, preset = 0x8BDE041C, weight = 3, uniforms = CITY },
        { model = STANIER, preset = 0x7F8AE636, weight = 3, uniforms = { "leonida" } },
        { model = STANIER, preset = 0x2CA274DE, weight = 2, uniforms = CITY },
        { model = LOWLINE, preset = 0x8FAD92A8, weight = 3, uniforms = { "vice_city" } },
        { model = LOWLINE, preset = 0xAA183385, weight = 3, uniforms = { "vice_dale" } },
        { model = LOWLINE, preset = 0xA8CE1EF9, weight = 2, uniforms = CITY },
        { model = BUFFALO, preset = 0x84F29776, weight = 1, uniforms = CITY },
        { model = MONTAGNE, preset = 0x38332F67, weight = 1, uniforms = CITY },
    }
    local last_offer: any, last_ped: string? = nil, nil

    -- { model, preset, ped }: never the same car and livery, nor the same officer, as the last unit or one still with you
    -- area: the officer group of the agency whose area this is (data/agencies.luau `backup`), or nil
    function V.pick_patrol_unit(area: string?): any
        local busy: { [any]: boolean } = {}
        if last_offer ~= nil then busy[last_offer.preset] = true end
        if last_ped ~= nil then busy[last_ped] = true end
        for _, b in V.backups or {} do
            if b.preset ~= nil then busy[b.preset] = true end
            if b.ped_model ~= nil then busy[b.ped_model] = true end
        end
        local free, total = {}, 0
        if area ~= nil and UNIFORMS[area] == nil then area = nil end
        for _, offer in C.BACKUP_FLEET do
            if not busy[offer.preset] then
                -- the local agency's cars come first: 4 times as likely
                local w = if area ~= nil and table.find(offer.uniforms, area) ~= nil then offer.weight * 4 else offer.weight
                table.insert(free, { offer = offer, weight = w })
                total += w
            end
        end
        if #free == 0 then -- every car busy: any of them
            for _, offer in C.BACKUP_FLEET do
                table.insert(free, { offer = offer, weight = offer.weight })
                total += offer.weight
            end
        end
        local at, offer = rand() * total, free[#free].offer
        for _, o in free do
            at -= o.weight
            if at < 0 then
                offer = o.offer
                break
            end
        end
        local peds, fresh = {}, {}
        -- a car of the local agency is crewed by its officers
        local groups = if area ~= nil and table.find(offer.uniforms, area) ~= nil then { area } else offer.uniforms
        for _, name in groups do
            for _, ped in UNIFORMS[name] do
                table.insert(peds, ped)
                if not busy[ped] then table.insert(fresh, ped) end
            end
        end
        if #fresh > 0 then peds = fresh end
        last_offer = offer
        last_ped = peds[math.min(#peds, math.floor(rand() * #peds) + 1)]
        return { model = offer.model, preset = offer.preset, ped = last_ped }
    end

    -- ---------------------------------------------------------------------
    -- Everyone of a unit
    -- ---------------------------------------------------------------------
    C.SWAT_CREW = 2 -- officers besides the driver
    C.SWAT_CREW_WAIT_S = 14 -- the vehicle leaves after this, even with a smaller crew
    local LAST_SEAT = 3
    local strays: { any } = {} -- asked for, but the unit was gone before they appeared

    -- { ped, seat } of the driver and the crew that still exist; living = only those alive
    function V.backup_members(b: any, living: boolean?): { any }
        local list = {}
        local function add(ped: string?, seat: number)
            if ped ~= nil and valid(ped) and not (living and is_dead(ped)) then
                table.insert(list, { ped = ped, seat = seat })
            end
        end
        add(b.ped, -1)
        for _, m in b.crew or {} do
            add(m.ped, m.seat)
        end
        return list
    end

    local function find_officer(me: string, ask: any): string?
        for _, h in V.nearby_peds(me) do
            if not ask.known[h] and valid(h) and vehicle_of(h) == nil and not is_dead(h)
                and not (V.scene_friendly ~= nil and V.scene_friendly[h]) then
                local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
                local x, y = pos(h)
                if ok and type(model) == "string" and model:upper() == ask.model:upper() and x ~= nil and y ~= nil
                    and (x - ask.x) ^ 2 + (y - ask.y) ^ 2 < 12 ^ 2 then
                    return h
                end
            end
        end
        return nil
    end

    -- the unit goes before its next officer has appeared: he is removed when he does
    function V.backup_crew_cancel(b: any)
        if b.crew_ask ~= nil then
            b.crew_ask.t = 0
            table.insert(strays, b.crew_ask)
            b.crew_ask = nil
        end
    end

    function V.update_backup_strays(me: string, dt: number)
        for i = #strays, 1, -1 do
            local ask = strays[i]
            ask.t += dt
            local ped = find_officer(me, ask)
            if ped ~= nil then V.delete_entity(ped) end
            if ped ~= nil or ask.t > 6 then table.remove(strays, i) end
        end
    end

    -- ---------------------------------------------------------------------
    -- The crew gets in: one officer after the other, near the player like the driver. True once the vehicle can leave.
    -- ---------------------------------------------------------------------
    function V.backup_crew_spawn(me: string, dt: number, b: any): boolean
        b.crew = b.crew or {}
        b.crew_t = (b.crew_t or 0) + dt
        local last = b.crew[#b.crew]
        if last ~= nil and not last.seated then
            last.t += dt
            if vehicle_of(last.ped) == b.car then
                last.seated = true
            elseif last.t < 0.6 then
                return false
            elseif last.seat < LAST_SEAT then
                last.seat, last.t = last.seat + 1, 0 -- this seat is taken or missing
                call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", last.ped, b.car, last.seat)
                return false
            else
                table.remove(b.crew)
                V.delete_entity(last.ped)
                log("backup: no seat left for the crew")
                return true
            end
        end
        if #b.crew >= C.SWAT_CREW or b.crew_t > C.SWAT_CREW_WAIT_S or (b.crew_fails or 0) >= 2 then
            V.backup_crew_cancel(b)
            log(string.format("backup: NOOSE vehicle leaves with %d officers", #b.crew + 1))
            return true
        end
        local ask = b.crew_ask
        if ask == nil then
            if V.parked_spawn_busy or (V.shootout ~= nil and V.shootout.pending ~= nil) then
                return false
            end
            local px, py = pos(me)
            local x, y, z = b.x, b.y, b.z
            if px ~= nil and py ~= nil and (px - x) ^ 2 + (py - y) ^ 2 > 40 ^ 2 and V.unit_spot ~= nil then
                local nx, ny, nz = V.unit_spot(me) -- you drove on: the nearby list only reaches 50 m
                if nx ~= nil then x, y, z = nx, ny, nz end
            end
            ask = { model = b.ped_model, x = x + 2.5, y = y, t = 0, known = {} }
            for _, h in V.nearby_peds(me) do
                ask.known[h] = true
            end
            local ok, taken = pcall(V.create_ped, b.ped_model, ask.x, y, z, 0.0)
            if ok and taken == 1 then
                b.crew_ask = ask
            elseif not ok or taken ~= 0 then
                b.crew_fails = (b.crew_fails or 0) + 1
            end
            return false
        end
        ask.t += dt
        local ped = find_officer(me, ask)
        if ped ~= nil then
            b.crew_ask = nil
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
            call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true) -- only until the unit is on the road
            call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, false)
            V.keep_driver(ped, true)
            local seat = if last ~= nil then last.seat + 1 else 0
            call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, b.car, seat)
            table.insert(b.crew, { ped = ped, seat = seat, t = 0 })
        elseif ask.t > 4 then
            V.backup_crew_cancel(b)
            b.crew_fails = (b.crew_fails or 0) + 1
        end
        return false
    end

    -- ---------------------------------------------------------------------
    -- A Duke 556 for each of them. The weapon channel carries one request at a time.
    -- ---------------------------------------------------------------------
    function V.backup_crew_arm(dt: number, b: any)
        if V.native_give == nil then return end
        b.arms = b.arms or {}
        local waiting = b.arming
        if waiting ~= nil then
            waiting.t += dt
            if waiting.t < 7 then return end
            b.arming = nil -- its answer was lost
        end
        if #(V.native_jobs or {}) > 0 or (V.shootout ~= nil and V.shootout.pending ~= nil) then return end
        for _, m in V.backup_members(b, true) do
            local arms = b.arms[m.ped] or { tries = 0, has = false }
            b.arms[m.ped] = arms
            if not arms.has and arms.tries < 3 then
                arms.tries += 1
                b.arming = { t = 0 }
                local asked = V.native_give(m.ped, "rifle", { timeout = 5, on_done = function(has: boolean)
                    arms.has, b.arming = has, nil
                end })
                if not asked then b.arming = nil end
                return
            end
        end
    end

    -- ---------------------------------------------------------------------
    -- On scene they get out with the weapon in hand; when the unit drives on they are back in their seats
    -- ---------------------------------------------------------------------
    function V.backup_crew_scene(dt: number, b: any)
        for _, m in b.crew or {} do
            if not valid(m.ped) or is_dead(m.ped) then continue end
            local inside = vehicle_of(m.ped) == b.car
            if b.phase == "scene" and b.join ~= "leave" then
                if V.shootout ~= nil then
                    V.scene_friendly = V.scene_friendly or {}
                    V.scene_friendly[m.ped] = true
                end
                if not m.out and b.t > 1 then
                    m.out, m.out_t, m.ready = true, 0, false
                    V.keep_driver(m.ped, false)
                    V.ai("leave", "TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", m.ped, 0, 0)
                elseif m.out and not m.ready then
                    m.out_t += dt
                    if not inside then
                        m.ready = true
                        if V.native_arm ~= nil and b.arms ~= nil and b.arms[m.ped] ~= nil and b.arms[m.ped].has then
                            V.native_arm(m.ped, "rifle")
                        end
                    elseif m.out_t > 4 then
                        m.out_t = 0
                        call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", m.ped)
                    end
                end
            elseif b.phase == "drive" and m.out then
                m.out = false
                V.keep_driver(m.ped, true)
                if not inside then call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", m.ped, b.car, m.seat) end
            elseif b.join == "leave" and m.out then
                m.out = false
                if not inside then
                    call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", m.ped, b.car, 10000, m.seat, 2.0, 1)
                end
            end
        end
    end

    -- the driver was shot on scene: the next officer takes over his place in the unit
    function V.backup_crew_promote(b: any): boolean
        if b.phase ~= "scene" or b.join ~= "scene" then return false end
        for i, m in b.crew or {} do
            if valid(m.ped) and not is_dead(m.ped) then
                m.ped, b.ped = b.ped, m.ped -- the body stays in the list, it is removed with the unit
                m.out, m.ready = true, true
                log("backup: the driver is down, officer " .. (i + 1) .. " takes over")
                return true
            end
        end
        return false
    end
end
