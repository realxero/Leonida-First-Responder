local T = require("vise_test")

-- The coroner module on its own, with a pretend world: positions, dead flags and the natives it calls.
local function world()
    local w = { at = {}, dead = {}, gone = {}, calls = {}, hints = {}, xp = {}, blips = 0, removed_blips = 0, inside = {} }
    local C = { COLOR_WHITE = 1, BODY_MAX = 3, BODY_KEEP_S = 900, BODY_FAR_M = 300, CORONER_RANGE_M = 70,
        CORONER_EXAMINE_S = 5, CORONER_WALK_S = 20 }
    local V: any = {}
    V.delete_entity = function(h) w.gone[h] = true; return true end
    V.nearby_peds = function(_me) local out = {}; for h in w.at do table.insert(out, h) end; return out end
    local function pos(h)
        local p = w.at[h]
        if p == nil or w.gone[h] then return nil end
        return p[1], p[2], 0
    end
    local M = {
        C = C, V = V, log = function() end,
        hint = function(title, body) table.insert(w.hints, title .. ": " .. body) end,
        call = function(name, _sig, ...)
            table.insert(w.calls, name)
            if name == "PED::SET_PED_INTO_VEHICLE" then local args = { ... }; w.inside[args[1]] = args[2] end
            return true
        end,
        pos = pos,
        valid = function(h) return h ~= nil and w.at[h] ~= nil and not w.gone[h] end,
        is_dead = function(h) return w.dead[h] == true end,
        dist_between = function(a, b)
            local ax, ay = pos(a); local bx, by = pos(b)
            if ax == nil or bx == nil then return math.huge end
            return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
        end,
        vehicle_of = function(h) return w.inside[h] end,
        follow_blip = function() w.blips += 1; return w.blips end,
        remove_blip = function(id) if id ~= nil then w.removed_blips += 1 end end,
        add_xp = function(n, why) table.insert(w.xp, { n, why }) end,
        handle_buf = function(h) return h end,
    }
    require("leonida_responder/missions/coroner")(M)
    return w, V, C
end

T.test("coroner: bodies are kept, collected one by one, and the examiner drives off", function()
    local w, V = world()
    w.at.me = { 0, 0 }
    w.at.a, w.at.b = { 10, 0 }, { 20, 5 }
    w.dead.a, w.dead.b = true, true
    w.at.alive = { 5, 5 }
    T.truthy(V.leave_body("a", "test"))
    T.equal(V.leave_body("alive", "test"), false) -- the living are not bodies
    T.equal(#V.bodies, 1)
    T.equal(#V.bodies_near("me", 0, 0, 70), 2) -- ours plus the stranger lying near the player

    -- the van has stopped beside the scene
    w.at.van, w.at.examiner = { 0, -10 }, { 0, -9 }
    local sc, u = { x = 0, y = 0 }, { ped = "examiner", car = "van", t = 0 }
    local function step(dt) u.t += dt; V.coroner_work(sc, u, "me", dt) end
    step(0.1)
    T.equal(u.step, "walk")
    T.equal(#u.targets, 2)
    T.truthy(V.bodies[1].claimed)
    w.at.examiner = { 9, 0 } -- walked up to the first body
    step(0.1)
    T.equal(u.step, "examine")
    for _ = 1, 60 do step(0.1) end -- 6 s of examining
    T.truthy(w.gone.a)
    T.equal(#V.bodies, 0) -- off the map too
    T.equal(u.step, "walk")
    w.at.examiner = { 19, 5 }
    step(0.1)
    for _ = 1, 60 do step(0.1) end
    T.truthy(w.gone.b)
    T.equal(u.step, "back")
    w.at.examiner = { 0, -9 }
    step(0.1)
    T.equal(u.step, "board")
    for _ = 1, 90 do step(0.1) end -- not in by itself: put in after 8 s
    T.equal(u.step, "gone")
    T.equal(#w.xp, 1)
    T.equal(w.xp[1][2], "scene remise au coroner")
    T.truthy(string.find(w.hints[#w.hints], "2 corps", 1, true) ~= nil)
end)

T.test("coroner: nobody comes for a body far away, it is removed; the list never grows past its cap", function()
    local w, V = world()
    w.at.me = { 0, 0 }
    for i, name in { "a", "b", "c", "d" } do
        w.at[name] = { i * 3, 0 }
        w.dead[name] = true
        V.leave_body(name, "test")
    end
    T.equal(#V.bodies, 3) -- the oldest made room
    T.truthy(w.gone.a)
    w.at.me = { 1000, 0 } -- the player drives off
    V.update_bodies("me", 1.5)
    T.equal(#V.bodies, 0)
    T.truthy(w.gone.b and w.gone.c and w.gone.d)
    T.equal(w.removed_blips, w.blips)
end)

T.test("coroner: with no body at the scene the examiner says so and leaves", function()
    local w, V = world()
    w.at.me, w.at.van, w.at.examiner = { 0, 0 }, { 0, -10 }, { 0, -9 }
    local sc, u = { x = 0, y = 0 }, { ped = "examiner", car = "van", t = 0 }
    V.coroner_work(sc, u, "me", 0.1)
    T.equal(u.step, "back")
    T.truthy(string.find(w.hints[1], "Aucun corps", 1, true) ~= nil)
end)
