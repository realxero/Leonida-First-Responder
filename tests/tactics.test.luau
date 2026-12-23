local T = require("vise_test")

-- The pursuit tactics on their own, with a pretend suspect car.
local function world(roll: number)
    local w = { v = 20, yaw = 0, hit = false, calls = {}, hints = {}, xp = {}, bailed = 0, dist = 30, player_car = "patrol" }
    local C = {}
    local V: any = { backups = {}, is_armed = function() return false end }
    V.bail_out = function(s, _me) w.bailed += 1; s.stage = "armed_exit" end
    local M = {
        C = C, V = V, log = function() end,
        hint = function(title, body) table.insert(w.hints, title .. ": " .. body) end,
        call = function(name, _sig, ...)
            table.insert(w.calls, name)
            if name == "ENTITY::GET_ENTITY_FORWARD_VECTOR" then
                local r = math.rad(w.yaw); return true, math.cos(r), math.sin(r), 0
            elseif name == "ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY" then
                return true, w.hit
            elseif name == "ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY" then
                w.hit = false
            end
            return true
        end,
        rand = function() return roll end,
        vehicle_of = function(h) return if h == "me" then w.player_car else nil end,
        speed = function() return w.v end,
        dist_between = function() return w.dist end,
        add_xp = function(n, why) table.insert(w.xp, { n, why }) end,
    }
    require("leonida_responder/suspects/tactics")(M)
    local s = { stage = "pursuit", vehicle = "suspect", record = { warrant = false } }
    return w, V, s
end

T.test("tactics: spiked car limps, is halted, and an honest driver gives up", function()
    local w, V, s = world(0.0) -- every roll succeeds
    s.spike_hit = true
    for _ = 1, 80 do V.update_tactics(s, "me", 0.1, w.v) end -- 8 s: past the longest wait (7 s at roll 0: 3 s)
    T.truthy(table.find(w.calls, "VEHICLE::BRING_VEHICLE_TO_HALT") ~= nil)
    T.truthy(string.find(w.hints[1], "jantes", 1, true) ~= nil)
    w.v = 2
    V.update_tactics(s, "me", 0.1, w.v)
    T.truthy(s.tactic_stop)
    T.equal(w.bailed, 0) -- nothing to hide: no foot chase
end)

T.test("tactics: a wanted driver bails out after spikes", function()
    local w, V, s = world(0.0)
    s.record.warrant = true
    s.spike_hit = true
    for _ = 1, 40 do V.update_tactics(s, "me", 0.1, w.v) end
    w.v = 2
    V.update_tactics(s, "me", 0.1, w.v)
    T.equal(w.bailed, 1)
    T.equal(s.stage, "armed_exit")
end)

T.test("tactics: contact, then the suspect turns sideways and slows: a PIT, once", function()
    local w, V, s = world(0.0)
    w.dist, w.hit = 5, true
    V.update_tactics(s, "me", 0.1, w.v) -- contact noticed at 20 m/s, heading 0
    T.truthy(s.tactic.contact ~= nil)
    w.yaw, w.v = 85, 6
    V.update_tactics(s, "me", 0.3, w.v)
    T.truthy(s.tactic.pit_done)
    T.equal(#w.xp, 1)
    T.equal(w.xp[1][2], "manoeuvre PIT reussie")
    T.truthy(s.tactic_stop) -- roll 0: gives up at once
end)

T.test("tactics: a bump that does not spin the car is not a PIT", function()
    local w, V, s = world(0.0)
    w.dist, w.hit = 5, true
    V.update_tactics(s, "me", 0.1, w.v)
    w.yaw = 10
    for _ = 1, 30 do V.update_tactics(s, "me", 0.1, w.v) end
    T.equal(#w.xp, 0)
    T.equal(s.tactic.contact, nil)
end)

T.test("tactics: a long pursuit with no chase unit gets one; the air unit keeps the suspect found", function()
    local w, V, s = world(1.0) -- no roll succeeds
    for _ = 1, 360 do V.update_tactics(s, "me", 0.1, w.v) end
    T.equal(V.want_unit, "chase")
    T.equal(V.tactics_air_has_visual(s), false)
    V.air_support = { phase = "flight", target = "suspect" }
    T.truthy(V.tactics_air_has_visual(s))
end)
