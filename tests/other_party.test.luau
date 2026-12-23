local T = require("vise_test")

-- The second person of a fight or domestic call, with a pretend world.
local function world()
    local w = { at = { me = { 100, 0 }, sus = { 0, 0 }, other = { 6, 0 }, far = { 60, 0 } }, ai = {}, hints = {}, xp = {}, kept = {}, calls = {} }
    local C = { COLOR_WHITE = 1 }
    local V: any = {}
    V.nearby_peds = function() return { "sus", "other", "far" } end
    V.is_person = function() return true end
    V.keep_driver = function(h, on) w.kept[h] = on end
    V.ai = function(_g, name, _sig, a, b) table.insert(w.ai, a .. ">" .. b); return true end
    local function dist(a, b)
        local p, q = w.at[a], w.at[b]
        return math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2)
    end
    require("leonida_responder/suspects/other_party")({
        C = C, V = V, log = function() end,
        hint = function(title, body) table.insert(w.hints, title .. ": " .. body) end,
        pick = function(list) return list[1] end,
        call = function(name) table.insert(w.calls, name); return true end,
        valid = function(h) return w.at[h] ~= nil end, is_dead = function() return false end,
        vehicle_of = function() return nil end, dist_between = dist, is_cop_quiet = function() return false end,
        add_xp = function(n, why) table.insert(w.xp, { n, why }) end,
        follow_blip = function() return 7 end, remove_blip = function() end, handle_buf = function(h) return h end,
        prisoners = function() return {} end,
    })
    return w, V
end

local KIND = { other_party = true, fight = true, party_title = "AUTRE PARTIE",
    party_says = { guilty = { "Il m'a frappe le premier, sans raison. Je veux porter plainte." },
        clean = { "On s'est bouscules, ca va. Je ne porte pas plainte." } } }

T.test("other party: the nearest person fights the suspect until the officer arrives", function()
    local w, V = world()
    local s: any = { driver = "sus", stage = "locate", record = { crime_arrest = true } }
    V.party_begin(s, "me", KIND)
    T.equal(s.party.ped, "other") -- "far" is 60 m away
    T.equal(w.ai[1], "sus>other")
    T.equal(w.ai[2], "other>sus")
    T.truthy(w.kept.other)
    V.party_tick(s, "me", 0.1) -- officer 94 m away: still fighting
    T.truthy(s.party.fighting)
    w.at.me = { 20, 0 }
    V.party_tick(s, "me", 0.1)
    T.equal(s.party.fighting, false)
    T.truthy(string.find(w.hints[1], "BAGARRE", 1, true) ~= nil)
end)

T.test("other party: the statement tells whether there is a reason to arrest, and they are let go", function()
    local w, V = world()
    local s: any = { driver = "sus", stage = "stopped", record = { crime_arrest = false } }
    V.party_begin(s, "me", KIND)
    w.at.me = { 8, 0 }
    V.party_tick(s, "me", 0.1)
    T.truthy(string.find(w.hints[#w.hints], "Je ne porte pas plainte", 1, true) ~= nil)
    T.equal(w.xp[1][1], 5)
    V.party_end(s)
    T.equal(s.party, nil)
    T.equal(w.kept.other, false)
end)

T.test("other party in English", function()
    local L = require("leonida_responder/langues/locale")
    T.truthy(L.select("en"))
    T.equal(L.text("VIOLENCE CONJUGALE"), "DOMESTIC DISTURBANCE")
    T.equal(L.text("Il m'a frappe le premier, sans raison. Je veux porter plainte."), "He hit me first, for no reason. I want to press charges.")
    T.equal(L.text("Possession: un pied-de-biche et des bijoux voles"), "Possession: a crowbar and stolen jewelry")
end)
