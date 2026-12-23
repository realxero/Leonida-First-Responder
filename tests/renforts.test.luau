-- Backup units from the request to their departure: fleet, NOOSE crew, vulnerable officers, nothing left behind.
local T = require("vise_test")

local SWAT_CAR, SWAT_PED = "0x0BB9FDEFC4BDE3DB", "0xE30935864A8FDB5A"
local STANIER, LOWLINE = "0xBF0A70C52349C98F", "0xE72C86983FEF4C16"

-- the runner hands a model back as a rounded number
local function exact(n)
    for _, m in { SWAT_CAR, STANIER, LOWLINE, "0x006FB8715D528CAE", "0xAB8A9425D879B1C4" } do
        if math.abs(tonumber(m) / n - 1) < 1e-9 then return m end
    end
    return "?"
end

local function world(opts)
    opts = opts or {}
    local C = { GHOST_MODEL = "0x48FA43A3052A9F80", STYLE_NORMAL = 1, SHOP_PRESETS = {} }
    local V = { ai_off = {}, native_jobs = {}, native_fights = {}, road_pts = { 1, 2, 3 }, shop_touched = {}, tick_me = "me" }
    local w = { C = C, V = V, at = { me = { 0, 0, 0 } }, model = {}, kind = {}, seat = {}, dead = {}, tough = {}, presets = {}, weapon = {},
        locked = {}, handed = {}, deleted = {}, tasks = {}, logs = {}, now = 0, rolls = 0, n = 0 }
    local function add(kind, model, x, y, z)
        w.n += 1
        local h = kind .. w.n
        w.at[h], w.model[h], w.kind[h] = { x, y, z }, model, kind
        return h
    end
    w.add = add
    local function list(kind)
        local out = {}
        for h, k in w.kind do if k == kind and w.at[h] ~= nil then table.insert(out, h) end end
        table.sort(out)
        return out
    end
    w.list = list
    local function driver_of(car)
        for ped, s in w.seat do if s[1] == car and s[2] == -1 and w.at[ped] ~= nil then return ped end end
        return nil
    end
    w.driver_of = driver_of
    local function vehicle_of(h) return if w.seat[h] ~= nil then w.seat[h][1] else nil end
    local function call(name, _, ...)
        local a = { ... }
        if name == "ENTITY::GET_ENTITY_MODEL" then return true, w.model[a[1]] end
        if name == "STREAMING::HAS_MODEL_LOADED" then return true, a[1] ~= opts.never end
        if name == "ENTITY::SET_ENTITY_INVINCIBLE" then w.tough[a[1]] = a[2]; return true end
        if name == "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH" then w.presets[a[1]] = a[2]; return true end
        if name == "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE" then return true, 7 end
        if name == "VEHICLE::SET_VEHICLE_DOORS_LOCKED" then w.locked[a[1]] = a[2]; return true end
        if name == "PED::SET_PED_INTO_VEHICLE" then
            if a[3] ~= opts.no_seat then w.seat[a[1]] = { a[2], a[3] } end
            return true
        end
        if name == "TASK::TASK_ENTER_VEHICLE" then
            table.insert(w.tasks, a[1])
            if not opts.cannot_enter then w.seat[a[1]] = { a[2], a[4] } end
            return true
        end
        if name == "PED::_WARP_PED_OUT_OF_VEHICLE" then w.seat[a[1]] = nil; return true end
        if name == "PED::_IS_PED_A_COP" then return true, true end
        if name == "ENTITY::IS_ENTITY_A_MISSION_ENTITY" then return true, false end
        if name == "ENTITY::GET_ENTITY_FORWARD_VECTOR" then return true, 0, 1, 0 end
        if string.find(name, "NO_LONGER_NEEDED") and string.find(name, "ENTITY::") then table.insert(w.handed, a[1]); return true end
        return true, true
    end
    V.ai = function(_, name, _, h, car)
        if name == "TASK::TASK_LEAVE_ANY_VEHICLE" then w.seat[h] = nil end
        if name == "TASK::TASK_VEHICLE_DRIVE_WANDER" then w.driving = car end
        return true
    end
    V.keep_driver = function() end
    V.hex = function(h) return string.gsub(h, "%a", "0") end
    V.say = function() end
    V.is_cycle = function() return false end
    V.unit_spot = function() return 20, -20, 0, 0, "test" end
    V.trail_back = function() return { 100, 0, 0 } end
    V.jump_to_far = function(car, far) w.at[car] = { far[1], far[2], far[3] }; return 100 end
    V.shop_dress_cancel = function() end
    V.nearby_peds = function() return list("ped") end
    V.create_ped = function(model, x, y, z) if not w.no_peds then add("ped", model, x, y, z) end; return 1 end
    V.delete_entity = function(h) w.deleted[h] = true; w.at[h] = nil; w.seat[h] = nil; return true end
    V.spawn_in_view = function() return w.seen == true end
    V.native_give = function(ped, id, o) w.weapon[ped] = id; o.on_done(true); return true end
    V.native_arm = function() end
    T.fake("VISE::_CREATE_VEHICLE", "i32", 1)
    -- the car appears a moment after the game took the request
    local made = #T.calls("VISE::_CREATE_VEHICLE", "u64,v3,f32")
    local function cars()
        local asked = T.calls("VISE::_CREATE_VEHICLE", "u64,v3,f32")
        while made < #asked do
            made += 1
            local c = asked[made]
            add("car", exact(c[1]), c[2].x, c[2].y, c[2].z)
        end
        return list("car")
    end
    require("leonida_responder/renforts/backup")({ C = C, V = V, log = function(t) table.insert(w.logs, t) end, hint = function() end, call = call,
        valid = function(h) return h ~= nil and w.at[h] ~= nil end,
        pos = function(h) local p = w.at[h]; if p == nil then return nil end; return p[1], p[2], p[3] end,
        clock = function() return w.now end, stop = function() return nil end, speed = function() return 10 end,
        dist_between = function(a, b) local p, q = w.at[a], w.at[b]; return if p and q then math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) else 1e9 end,
        vehicle_of = vehicle_of, driver_of = driver_of, is_dead = function(h) return w.dead[h] == true end,
        handle_buf = function(h) return h end, nearby_vehicles = cars,
        follow_blip = function() return 1 end, remove_blip = function() end, pick = function(l) return l[1] end,
        rand = function() w.rolls += 0.37; return w.rolls % 1 end })
    vise.events.emit("lp.rs.pong", "backup")
    function w.run(seconds, fn)
        for _ = 1, math.ceil(seconds / 0.25) do
            w.now += 0.25
            for _, b in V.backups do
                if b.rs and b.phase == "lights" then b.rs_out = "drive" end -- the plugin drives off
            end
            V.update_backup("me", 0.25)
            V.update_backup_retiring("me", 0.25)
            if fn ~= nil then fn() end
        end
    end
    -- the plugin says the unit is there
    function w.arrive(task)
        local b = V.backups[task]
        w.at[b.car] = { 15, 0, 0 }
        for _, m in V.backup_members(b) do w.at[m.ped] = { 15, 0, 0 } end
        b.phase, b.t = "scene", 0
        return b
    end
    return w
end

local function scenario(name, opts, fn)
    T.test(name, function() fn(world(opts)) end)
end

scenario("renforts: Stanier and Lowline come most, the car and the uniform change every time", nil, function(w)
    local count, uniforms, before = {}, {}, nil
    local seed = 7
    for _ = 1, 400 do
        seed = (seed * 1103515245 + 12345) % 2147483648
        w.rolls = seed / 2147483648
        local unit = w.V.pick_patrol_unit()
        count[unit.model] = (count[unit.model] or 0) + 1
        uniforms[unit.ped] = true
        if before ~= nil then
            T.truthy(unit.preset ~= before.preset)
            T.truthy(unit.ped ~= before.ped)
        end
        before = unit
    end
    T.truthy(count[STANIER] + count[LOWLINE] > 300)
    T.truthy(count[STANIER] > 100 and count[LOWLINE] > 100)
    local n = 0
    for _ in uniforms do n += 1 end
    T.truthy(n >= 8)
end)

scenario("renforts: a patrol unit gets its own livery and its officer can be hurt once it is on the road", nil, function(w)
    w.V.request_backup("me", "assist")
    w.run(3)
    local b = w.V.backups.assist
    T.equal(w.presets[b.car], b.preset)
    T.equal(w.model[b.ped], b.ped_model)
    T.equal(w.tough[b.ped], true)
    b.phase = "drive"
    w.run(9)
    T.equal(w.tough[b.ped], false)
end)

scenario("renforts: a uniform that does not load is replaced, the unit still comes", { never = "0x905A787467808668" }, function(w)
    w.V.pick_patrol_unit = function() return { model = STANIER, preset = 1, ped = "0x905A787467808668" } end
    w.V.request_backup("me", "assist")
    w.run(8)
    T.equal(w.model[w.V.backups.assist.ped], w.C.GHOST_MODEL)
end)

scenario("renforts: a NOOSE vehicle brings three officers with the Duke 556, who get out and go home together", nil, function(w)
    w.V.request_backup("me", "swat")
    w.run(6)
    local b = w.V.backups.swat
    T.equal(w.model[b.car], SWAT_CAR)
    T.equal(#w.list("ped"), 3)
    local seats = {}
    for _, m in w.V.backup_members(b) do
        T.equal(w.model[m.ped], SWAT_PED)
        T.equal(w.weapon[m.ped], "rifle")
        seats[w.seat[m.ped][2]] = true
    end
    T.truthy(seats[-1] and seats[0] and seats[1])
    w.V.shootout = { kind = {} }
    b.incident = w.V.shootout
    w.arrive("swat")
    w.run(6)
    for _, m in w.V.backup_members(b) do
        T.equal(w.seat[m.ped], nil)
        T.equal(w.tough[m.ped], false)
        T.truthy(w.V.scene_friendly[m.ped])
    end
    local crew = w.V.backup_members(b)
    w.V.finish_incident_backups(w.V.shootout)
    w.V.shootout = nil
    w.run(2)
    T.equal(w.driving, b.car)
    for _, m in crew do T.equal(w.seat[m.ped][1], b.car) end
    w.run(60)
    T.equal(#w.list("ped"), 0)
    T.equal(#w.list("car"), 0)
end)

scenario("renforts: an occupied seat is skipped, the crew is still complete", { no_seat = 0 }, function(w)
    w.V.request_backup("me", "swat")
    w.run(8)
    local crew = w.V.backups.swat.crew
    T.equal(#crew, 2)
    T.equal(crew[1].seat, 1)
    T.equal(crew[2].seat, 2)
end)

scenario("renforts: a crew that does not appear never holds the vehicle back, late officers are removed", nil, function(w)
    w.V.request_backup("me", "swat")
    w.run(8, function()
        local b = w.V.backups.swat
        if b ~= nil and b.phase == "crew" and b.ped ~= nil then w.no_peds = true end
    end)
    w.run(12)
    local b = w.V.backups.swat
    T.truthy(b.phase ~= "crew")
    T.equal(w.V.unit_refusal("assist"), nil)
    -- one asked for just before the end
    b.crew_ask = { model = SWAT_PED, x = 5, y = 5, t = 0, known = {} }
    w.V.release_backup("test", false, b)
    local late = w.add("ped", SWAT_PED, 5, 5, 0)
    w.run(1)
    T.truthy(w.deleted[late])
end)

scenario("renforts: a fallen SWAT driver is replaced on scene, his body goes with the unit", nil, function(w)
    w.V.request_backup("me", "swat")
    w.run(6)
    w.V.shootout = { kind = {} }
    local b = w.arrive("swat")
    w.run(4)
    local fallen = b.ped
    w.dead[fallen] = true
    w.run(1)
    T.equal(w.V.backups.swat, b)
    T.truthy(b.ped ~= fallen)
    T.truthy(w.at[fallen] ~= nil)
    w.V.release_backup("test", false, b)
    w.run(60)
    T.truthy(w.deleted[fallen])
    T.equal(#w.list("car"), 0)
end)

scenario("renforts: a shot patrol officer stays where he fell while you look, then the unit is cleared", nil, function(w)
    w.V.request_backup("me", "assist")
    w.run(3)
    local b = w.arrive("assist")
    w.seen = true
    w.dead[b.ped] = true
    w.run(20)
    T.equal(w.V.backups.assist, nil)
    T.truthy(w.at[b.car] ~= nil and w.at[b.ped] ~= nil)
    w.seen = false
    w.run(2)
    T.truthy(w.deleted[b.car] and w.deleted[b.ped])
end)

scenario("renforts: a unit whose officer vanished or cannot get in is never left on the road", { cannot_enter = true }, function(w)
    for _, recruited in { false, true } do
        w.V.request_backup("me", "assist")
        w.run(3)
        local b = w.arrive("assist")
        b.recruited = recruited
        w.seat[b.ped] = nil
        if recruited then w.at[b.ped] = nil end -- taken back by the game
        w.V.release_backup("test", false, b)
        w.run(1)
        T.equal(w.locked[b.car], if recruited then nil else 1)
        w.run(25)
        T.truthy(w.deleted[b.car])
        T.equal(#w.handed, 0)
        w.now += 200
    end
end)

scenario("renforts: a police car of the traffic drives on with its officer", nil, function(w)
    local car, cop = w.add("car", LOWLINE, 20, 0, 0), w.add("ped", "0xD7514B926F90F07D", 20, 0, 0)
    w.seat[cop] = { car, -1 }
    w.V.request_backup("me", "assist")
    T.truthy(w.V.backups.assist.recruited)
    w.V.release_backup("test", false, w.V.backups.assist)
    w.run(2)
    T.equal(w.driving, car)
    T.truthy(table.find(w.handed, car) ~= nil and table.find(w.handed, cop) ~= nil)
    T.equal(w.deleted[car], nil)
end)

scenario("renforts: the end of the service removes a unit in any phase", nil, function(w)
    for i = 0, 29 do
        local wait, unloading = 0.25 * (1 + i // 2), i % 2 == 0
        w.V.request_backup("me", "swat")
        w.run(wait)
        local phase = w.V.backups.swat.phase
        w.V.release_backup("off duty", unloading)
        w.run(if unloading then 1 else 70)
        if #w.list("car") + #w.list("ped") > 0 then error("left behind after phase " .. phase) end
        T.wait(0)
        w.now += 200
    end
end)

scenario("renforts: a car you drive away in is never taken from you", { cannot_enter = true }, function(w)
    w.V.request_backup("me", "assist")
    w.run(3)
    local b = w.arrive("assist")
    w.seat[b.ped] = nil
    w.seen = true
    w.V.release_backup("test", false, b)
    w.run(20)
    w.seat.me = { b.car, -1 }
    w.seen = false
    w.run(80)
    T.equal(w.deleted[b.car], nil)
    T.truthy(table.find(w.handed, b.car) ~= nil)
end)
