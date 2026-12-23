local T = require("vise_test")

-- Ambient events, the badge and evidence markers, with a pretend world.
local function world()
    local w = { at = { me = { 0, 0 }, a = { 0, 40 }, b = { 3, 42 }, c = { -60, 0 } }, hints = {}, xp = {}, found = {},
        stop = nil, busy = false, clock = 0, ai = {}, n = 0 }
    local C: any = { CALLOUTS = { { id = "fight", party_title = "AUTRE PARTIE", party_says = { guilty = { "x" }, clean = { "y" } } } },
        COLOR_YELLOW = 1 }
    local V: any = {}
    V.nearby_peds = function() return { "a", "b", "c" } end
    V.is_person = function() return true end
    V.keep_driver = function() end
    V.ai = function(_g, _n, _s, a, b) table.insert(w.ai, a .. ">" .. b); return true end
    V.foot_found = function(me, kind, ped)
        table.insert(w.found, { ped = ped, kind = kind, mood = V.force_mood })
        V.force_mood = nil
        w.stop = { kind = kind, driver = ped, vehicle = ped, foot = true, stage = "locate", record = { name = "Ana Cruz" } }
    end
    local function pos(h) local p = w.at[h]; if p == nil then return nil end; return p[1], p[2], 0 end
    local function dist(a, b)
        local ax, ay = pos(a); local bx, by = pos(b)
        if ax == nil or bx == nil then return math.huge end
        return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
    end
    local M = {
        C = C, V = V, log = function() end,
        hint = function(title, body) table.insert(w.hints, title .. ": " .. body) end,
        call = function() return true end, valid = function(h) return h ~= nil and w.at[h] ~= nil end,
        is_dead = function() return false end, vehicle_of = function() return nil end, dist_between = dist, pos = pos,
        rand = function() w.n += 1; return ((w.n * 0.31) % 1) end, pick = function(list) return list[1] end,
        follow_blip = function() return 5 end, move_blip = function() end, remove_blip = function() end,
        handle_buf = function(h) return h end, is_cop_quiet = function() return false end,
        add_xp = function(n, why) table.insert(w.xp, { n, why }) end,
        stop = function() return w.stop end, prisoners = function() return {} end, busy = function() return w.busy end,
        clock = function() return w.clock end,
    }
    require("leonida_responder/missions/ambient")(M)
    require("leonida_responder/affichage/evidence")(M)
    return w, V, C
end

T.test("ambient: a fight starts between two people near each other, and becomes a stop when you get close", function()
    local w, V, C = world()
    C.AMBIENT[1].weight, C.AMBIENT[2].weight, C.AMBIENT[3].weight = 1, 0, 0 -- a fight
    V.amb_timer = 0
    V.update_ambient("me", 0.1)
    T.truthy(V.ambient ~= nil)
    T.equal(V.ambient.ped, "a")
    T.equal(V.ambient.other, "b") -- 3.6 m from "a"
    T.equal(w.ai[1], "a>b")
    T.truthy(string.find(w.hints[1], "Deux personnes se battent", 1, true) ~= nil)
    V.update_ambient("me", 1) -- 40 m away: still just an event
    T.equal(#w.found, 0)
    w.at.me = { 0, 15 }
    V.update_ambient("me", 0.1)
    T.equal(#w.found, 1)
    T.equal(w.found[1].kind.id, "amb_fight")
    T.equal(w.found[1].kind.party_title, "AUTRE PARTIE") -- the fight call's statements
    T.equal(w.xp[1][1], 20)
    T.equal(V.ambient, nil)
end)

T.test("ambient: a bag snatcher runs, and an ignored event fades", function()
    local w, V, C = world()
    C.AMBIENT[1].weight, C.AMBIENT[2].weight, C.AMBIENT[3].weight = 0, 1, 0
    V.amb_timer = 0
    V.update_ambient("me", 0.1)
    w.at.me = { 0, 20 }
    V.update_ambient("me", 0.1)
    T.equal(w.found[1].mood, "flee_early")
    local w2, V2 = world()
    V2.amb_timer = 0
    V2.update_ambient("me", 0.1)
    for _ = 1, 100 do V2.update_ambient("me", 1) end
    T.equal(V2.ambient, nil)
    T.equal(#w2.found, 0)
end)

T.test("evidence: a find is marked where it was, and the marker goes when you leave", function()
    local w, V = world()
    local r = { name = "Ana Cruz" }
    w.stop = { record = r, vehicle = "a", driver = "b", foot = false }
    V.evidence_found(r, "car")
    T.equal(#V.evidence, 1)
    T.equal(V.evidence[1].y, 40) -- at the car
    V.evidence_found({ name = "someone else" }, "car") -- not this stop's record: nothing
    T.equal(#V.evidence, 1)
    w.at.me = { 0, 500 }
    V.update_evidence("me", 1)
    T.equal(#V.evidence, 0)
end)

T.test("phase 3 in English", function()
    local L = require("leonida_responder/langues/locale")
    T.truthy(L.select("en"))
    T.equal(L.text("Une voiture grille les feux rouges devant vous. Arretez-la."), "A car is running red lights ahead. Pull it over.")
    T.equal(L.text("Deux personnes se battent devant vous. Approchez-vous pour intervenir."), "Two people are fighting ahead of you. Get close to step in.")
    T.equal(L.text("MONTRER L'INSIGNE"), "SHOW BADGE")
    T.equal(L.text("SUR LE TERRAIN"), "ON PATROL")
end)
