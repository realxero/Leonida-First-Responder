local T = require("vise_test")

-- Impound judgement and the arrest report, on their own.
local function world()
    local w = { xp = {}, hints = {}, stored = {} }
    local C = { IMPOUNDS = {
        { place = "Vice City", x = -1253.7, y = -1382.9 },
        { place = "Key Lento", x = -2779.9, y = -6201.7 },
    } }
    local V: any = { store = { get = function(k) return w.stored[k] end, set = function(k, v) w.stored[k] = v end } }
    require("leonida_responder/carriere/booking")({
        C = C, V = V, log = function() end,
        hint = function(title, body) table.insert(w.hints, title .. ": " .. body) end,
        add_xp = function(n, why) table.insert(w.xp, { n, why }) end,
    })
    return w, V
end

T.test("impound: a legal reason pays and names the nearest lot; a clean driver's car costs XP", function()
    local w, V = world()
    T.equal(V.impound_reason({ license = "Valid", insurance = "Valid", registration = "Valid" }, false), nil)
    T.equal(V.impound_reason({ license = "Valid", stolen = true }, true), "voiture volee") -- stolen comes first
    T.equal(V.impound_reason({ license = "Valid" }, true), "conducteur arrete")
    T.equal(V.impound_reason({ license = "Suspended" }, false), "permis de conduire suspendu")
    V.judge_impound({ name = "Ana Cruz", license = "None" }, -2700, -6100, false)
    T.equal(w.xp[1][1], 20)
    T.truthy(string.find(w.hints[1], "Key Lento", 1, true) ~= nil)
    V.judge_impound({ name = "Bo Lee", license = "Valid", insurance = "Valid", registration = "Valid" }, -1200, -1300, false)
    T.equal(w.xp[2][1], -15)
    T.truthy(string.find(w.hints[2], "Vice City", 1, true) ~= nil)
end)

T.test("booking report: each charge with its evidence, the impounded car, a case number on a timer", function()
    local _w, V = world()
    V.judge_impound({ name = "Ana Cruz", license = "Valid", stolen = true }, -1200, -1300, true)
    V.booking_report("Ana Cruz", { charges = {
        { text = "Vehicle theft", proven = true },
        { text = "Driving under the influence", proven = false },
    } }, false)
    local c = V.card
    T.equal(c.name, "CRUZ, ANA")
    T.equal(c.stamp, "ECROUE")
    T.equal(c.lines[1], "Vehicle theft : prouve")
    T.equal(c.lines[2], "Driving under the influence : sans preuve")
    T.equal(c.lines[3], "Vehicule : fourriere de Vice City")
    T.truthy(c.keep > 0)
    local first = c.foot_r
    V.booking_report("Bo Lee", nil, true)
    T.equal(V.card.stamp, "SANS CHARGES")
    T.equal(V.card.lines[2], "Vehicule : non saisi")
    T.truthy(V.card.foot_r ~= first)
end)

T.test("booking report in English", function()
    local L = require("leonida_responder/langues/locale")
    T.truthy(L.select("en"))
    T.equal(L.text("Vehicle theft : prouve"), "Vehicle theft: proven")
    T.equal(L.text("Vehicule : fourriere de Vice City"), "Vehicle: Vice City impound lot")
    T.equal(L.text("vehicule mis en fourriere : permis de conduire suspendu"), "vehicle impounded: suspended license")
    T.equal(L.text("La voiture de Ana Cruz part a la fourriere de Key Lento (conduite sans permis)."),
        "Ana Cruz's car is going to the Key Lento impound lot (driving without a license).")
    T.equal(L.text("RAPPORT D'ARRESTATION"), "ARREST REPORT")
end)
