local T = require("vise_test")

-- Stop anyone, records and BOLOs, on their own with a pretend world.
local function world()
    local w = { at = { me = { 0, 0 }, a = { 0, 3 }, b = { 2, -3 }, cop = { 0, 2 } }, hints = {}, xp = {}, found = {}, stop = nil,
        busy = false, armed = true, aiming = true, clock = 0, inside = {} }
    local C: any = { AIM_RANGE_M = 25, AIM_DOT = 0.9 }
    local V: any = { note = function() end }
    V.nearby_peds = function() return { "a", "b", "cop" } end
    V.is_person = function() return true end
    V.foot_found = function(me, kind, ped)
        table.insert(w.found, ped)
        w.stop = { kind = kind, driver = ped, vehicle = ped, foot = true, record = { name = "Ana Cruz" } }
    end
    V.aim_helpers = { armed = function() return w.armed end, active = function() return w.aiming end }
    local function pos(h) local p = w.at[h]; if p == nil then return nil end; return p[1], p[2], 0 end
    local function dist(a, b)
        local ax, ay = pos(a); local bx, by = pos(b)
        if ax == nil or bx == nil then return math.huge end
        return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
    end
    local M = {
        C = C, V = V, log = function() end,
        hint = function(title, body) table.insert(w.hints, title .. ": " .. body) end,
        call = function(name) if name == "ENTITY::GET_ENTITY_FORWARD_VECTOR" then return true, 0, 1, 0 end; return true end,
        valid = function(h) return h ~= nil and w.at[h] ~= nil end, is_dead = function() return false end,
        vehicle_of = function(h) return w.inside[h] end, dist_between = dist, pos = pos,
        is_cop_quiet = function(h) return h == "cop" end,
        stop = function() return w.stop end, prisoners = function() return {} end, busy = function() return w.busy end,
        add_xp = function(n, why) table.insert(w.xp, { n, why }) end, clock = function() return w.clock end,
    }
    require("leonida_responder/controles/stop_anyone")(M)
    require("leonida_responder/suspects/bolo")(M)
    return w, V, C
end

T.test("stop anyone: the person in front, never a cop, not while busy or in a car", function()
    local w, V = world()
    w.busy = true
    T.equal(V.stop_anyone("me"), false)
    w.busy = false
    w.inside.me = "car"
    T.equal(V.stop_anyone("me"), false)
    w.inside.me = nil
    T.equal(V.stop_anyone("me"), true)
    T.equal(w.found[1], "a") -- "cop" is closer but an officer; "b" is behind
    T.equal(w.stop.self_foot, "talk")
end)

T.test("stop anyone: a gun held on someone stops them at gunpoint", function()
    local w, V = world()
    for _ = 1, 10 do V.update_gunpoint("me", 0.1) end -- 1 s
    T.equal(w.found[1], "a")
    T.equal(w.stop.self_foot, "gunpoint")
    local w2, V2 = world()
    w2.aiming = false
    for _ = 1, 20 do V2.update_gunpoint("me", 0.1) end
    T.equal(#w2.found, 0)
end)

T.test("records and BOLOs: a suspect who got away is wanted, flagged by the radar, cleared at booking", function()
    local w, V = world()
    w.at.car = { 50, 0 }
    local r = { name = "Bo Lee", plate = "XYZ A12", warrant = false, checked = true }
    V.bolo_add({ record = r, driver = "b", vehicle = "car", foot = false }, "car")
    T.equal(r.warrant, true)
    T.equal(r.warrant_for, "Refus d'obtemperer et fuite")
    T.equal(#V.bolos, 1)
    -- met again: same record, this stop's checks to do again
    local again = V.known_record("car", "b", { id = "self" })
    T.equal(again, r)
    T.equal(again.checked, false)
    T.equal(V.known_record("car", "b", { stolen = true }), nil) -- a call's own facts win
    -- the radar shows the car ahead
    V.radar = { tgt = { h = "car" } }
    V.update_bolos("me", 1)
    T.truthy(string.find(w.hints[#w.hints], "Alerte lecteur de plaques : XYZ A12", 1, true) ~= nil)
    local n = #w.hints
    w.clock = 10
    V.update_bolos("me", 1)
    T.equal(#w.hints, n) -- not again so soon
    V.note("booked", { name = "Bo Lee", charges = {} })
    T.equal(#V.bolos, 0)
    T.equal(w.xp[1][1], 30)
end)

T.test("phase 2 in English", function()
    local L = require("leonida_responder/langues/locale")
    T.truthy(L.select("en"))
    T.equal(L.text("Alerte lecteur de plaques : XYZ A12, avis de recherche contre Bo Lee."), "Plate reader hit: XYZ A12, BOLO for Bo Lee.")
    T.equal(L.text("Plaque XYZ A12. Mandat : Refus d'obtemperer et fuite."), "Plate XYZ A12. Warrant: Evading a police officer.")
    T.equal(L.text("Vous perdez le suspect de vue ! Rattrapez-le dans les 8 secondes."), "You're losing sight of the suspect! Catch up within 8 seconds.")
    T.equal(L.text("CONTROLE DE PIETON"), "PEDESTRIAN STOP")
end)

T.test("tiered backup: units in an agency's area come from that agency, with its badge on the radio", function()
    local C: any, V: any = {}, { backups = {} }
    local n = 0
    require("leonida_responder/renforts/backup_crew")({
        C = C, V = V, log = function() end, call = function() return true end, pos = function() return 0, 0, 0 end,
        valid = function() return true end, dist_between = function() return 0 end, vehicle_of = function() return nil end,
        is_dead = function() return false end,
        rand = function() n += 1; return ((n * 0.37) % 1) end,
    })
    local kalaga = { ["0x48FA43A3052A9F80"] = true, ["0x36CB5213A45139F9"] = true }
    local local_crew = 0
    for _ = 1, 40 do
        V.backups = {}
        local u = V.pick_patrol_unit("kalaga")
        if kalaga[u.ped] then local_crew += 1 end
    end
    T.truthy(local_crew >= 20) -- most units in Key Lento's area are its own officers
    local u = V.pick_patrol_unit("nowhere") -- an unknown group is ignored
    T.truthy(u.model ~= nil)
    local L = require("leonida_responder/langues/locale")
    T.truthy(L.select("en"))
    T.equal(L.text("KLPD 2-Adam-12: 10-4, en route vers votre position."), "KLPD 2-Adam-12: 10-4, en route to your location.")
end)
