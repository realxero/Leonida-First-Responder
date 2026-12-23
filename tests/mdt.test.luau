local T = require("vise_test")

-- The on-board computer on its own: the radar's car, the record it keeps for a stop, the shift history.
local function world()
    local w = { hints = {}, said = {} }
    local C = {}
    local V: any = {}
    V.radar = { tgt = nil }
    V.plate_of = function(h) return "ABC " .. h end
    V.plate_text = function(r) return "Plaque " .. r.plate .. " au nom de " .. r.owner .. "." end
    V.id_text = function(r) return r.name .. ". Permis : VALIDE." end
    V.radio_id = function(r) table.insert(w.said, r.name) end
    V.run_plate = function(r) r.plate_run = true end
    V.booking_report = function(name) V.card = { band = "RAPPORT D'ARRESTATION", name = name, lines = {} } end
    local made = 0
    require("leonida_responder/radio/mdt")({
        C = C, V = V, log = function() end,
        hint = function(title, body) table.insert(w.hints, title .. ": " .. body) end,
        valid = function(h) return h ~= nil end, rand = function() return 0.99 end,
        make_record = function(kind)
            made += 1
            return { name = "Ana Cruz", owner = "Ana Cruz", license = "Suspended", registration = "Valid", insurance = "Valid",
                warrant = false, stolen = kind.stolen == true }
        end,
    })
    return w, V, function() return made end
end

T.test("mdt: runs the radar's car, flags it, and the stop on that car gets the same record", function()
    local w, V, made = world()
    T.equal(V.mdt_run_plate(), "Aucun vehicule devant vous au radar.")
    V.radar.tgt = { h = "C9", plate = "ABC C9" }
    T.equal(V.mdt_run_plate(), "Signalement : permis du proprietaire suspendu.")
    V.mdt_run_plate() -- the same car again: the same record
    T.equal(made(), 1)
    local r = V.mdt_take("C9", { id = "traffic" })
    T.equal(r.name, "Ana Cruz")
    T.truthy(r.plate_run) -- counts as the plate check
    T.equal(V.mdt_take("C9", { id = "traffic" }), nil) -- used up
    -- a call with its own facts about the driver does not take it
    V.mdt_run_plate()
    T.equal(V.mdt_take("C9", { stolen = true }), nil)
end)

T.test("mdt: the shift history keeps plates, IDs and reports, newest first", function()
    local w, V = world()
    V.radio_id({ name = "Bo Lee", warrant = true })
    T.equal(w.said[1], "Bo Lee") -- the dispatch answer still happens
    V.run_plate({ plate = "XYZ A12", owner = "Bo Lee" })
    V.booking_report("Bo Lee", nil, false)
    T.equal(V.mdt_log[1].label, "RAPPORT Bo Lee")
    T.equal(V.mdt_log[2].label, "PLAQUE XYZ A12")
    T.equal(V.mdt_log[3].label, "ID Bo Lee")
    T.equal(V.mdt_log[3].more, "Mandat d'arret actif.")
    V.card = nil
    T.equal(V.mdt_action("mdt_entry", 1), "Rapport d'arrestation rouvert.")
    T.truthy(V.card ~= nil and V.card.keep > 0)
    local rows = V.mdt_rows(function(label, id, desc, enabled, value) return { label = label, id = id, value = value } end, true)
    T.equal(#rows, 3)
end)

T.test("mdt in English", function()
    local L = require("leonida_responder/langues/locale")
    T.truthy(L.select("en"))
    T.equal(L.text("ORDINATEUR DE BORD"), "ON-BOARD COMPUTER")
    T.equal(L.text("PLAQUE XYZ A12"), "PLATE XYZ A12")
    T.equal(L.text("permis du proprietaire suspendu"), "owner's license suspended")
    T.equal(L.text("Signalement : owner's license suspended, no insurance."), "Flags: owner's license suspended, no insurance.")
    T.equal(L.text("SIGNALEMENT"), "FLAGS")
end)
