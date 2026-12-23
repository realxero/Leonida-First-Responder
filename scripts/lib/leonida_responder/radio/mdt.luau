-- Leonida First Responder: the on-board computer (MDT), a page of the radio.
--
-- * Run the plate of the car the radar shows ahead, without pulling it over. The answer is that car's own record,
--   kept until a stop on that car uses it (begin_stop in the main script), so what the computer said is what the
--   driver turns out to be; the plate check then counts as done (evidence for a stolen-car charge).
-- * The shift's history: plates run, people checked (V.radio_id) and the arrest reports (carriere/booking.luau);
--   pick an entry to read it again or reopen the report card.
-- Untested in game.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, valid, rand, make_record = M.log, M.hint, M.valid, M.rand, M.make_record

    C.MDT_LOG_MAX = 15
    C.MDT_CARD_S = 9
    C.MDT_STOLEN = 0.04 -- chances for a car run at random
    C.MDT_WARRANT = 0.06

    V.pre_records = {} :: { [string]: any } -- car handle -> the record the computer gave for it
    V.mdt_log = {} :: { any }

    local function add(entry: any)
        table.insert(V.mdt_log, 1, entry)
        if #V.mdt_log > C.MDT_LOG_MAX then table.remove(V.mdt_log) end
    end

    -- what is wrong with the car or its owner, as reasons to pull it over
    local function flags(r: any): { string }
        local out = {}
        if r.stolen then table.insert(out, "vehicule signale vole") end
        if not r.stolen then
            if r.warrant then table.insert(out, "mandat d'arret contre le proprietaire") end
            if r.license == "Suspended" then table.insert(out, "permis du proprietaire suspendu")
            elseif r.license == "None" then table.insert(out, "proprietaire sans permis") end
        end
        if r.registration ~= "Valid" then table.insert(out, "carte grise perimee") end
        if r.insurance ~= "Valid" then table.insert(out, "pas d'assurance") end
        return out
    end

    function V.mdt_flags_text(r: any): string
        local f = flags(r)
        if #f == 0 then
            return "Aucun signalement."
        end
        if V.locale ~= nil then -- each item in the player's language: a list inside a template is not split
            for i, item in f do f[i] = V.locale.text(item) end
        end
        return "Signalement : " .. table.concat(f, ", ") .. "."
    end

    -- the radar's car: run its plate
    function V.mdt_run_plate(): string
        local tgt = V.radar ~= nil and V.radar.tgt or nil
        if tgt == nil or tgt.h == nil or not valid(tgt.h) then
            return "Aucun vehicule devant vous au radar."
        end
        local veh = tgt.h
        local r = V.pre_records[veh]
        if r == nil then
            r = make_record({ warrant = C.MDT_WARRANT, contraband = 0.1, stolen = rand() < C.MDT_STOLEN })
            r.plate = V.plate_of(veh)
            V.pre_records[veh] = r
        end
        r.plate_run = true
        local plate, flagged = V.plate_text(r), V.mdt_flags_text(r)
        hint("MDT", plate, 10)
        hint("SIGNALEMENT", flagged, 10)
        add({ kind = "plate", label = "PLAQUE " .. r.plate, text = plate, more = flagged })
        log(string.format("mdt: plate %s run, %d flag(s)", r.plate, #flags(r)))
        return flagged
    end

    -- the record kept for a car, for a stop that begins on it (nil when the plate was never run)
    function V.mdt_take(veh: string, kind: any): any
        local r = V.pre_records[veh]
        if r == nil then return nil end
        V.pre_records[veh] = nil
        -- a call's own facts about the driver win: a fixed record, a stolen car, a drunk driver
        if kind ~= nil and (kind.record ~= nil or kind.stolen or kind.dui) then return nil end
        return r
    end

    -- the shift's history ------------------------------------------------------------------------
    local radio_id = V.radio_id
    if radio_id ~= nil then
        V.radio_id = function(r: any, ...: any)
            add({ kind = "id", label = "ID " .. r.name, text = V.id_text(r), more = if r.warrant then "Mandat d'arret actif." else nil })
            return radio_id(r, ...)
        end
    end
    local run_plate = V.run_plate
    if run_plate ~= nil then
        V.run_plate = function(r: any, ...: any)
            add({ kind = "plate", label = "PLAQUE " .. r.plate, text = V.plate_text(r) })
            return run_plate(r, ...)
        end
    end
    local booking_report = V.booking_report
    if booking_report ~= nil then
        V.booking_report = function(name: string, ...: any)
            booking_report(name, ...)
            local card = table.clone(V.card)
            add({ kind = "report", label = "RAPPORT " .. name, card = card })
        end
    end

    function V.mdt_rows(row: any, duty: boolean): { any }
        local list = {}
        for i, e in V.mdt_log do
            table.insert(list, row(e.label, "mdt_entry", if e.text ~= nil then e.text else "Rouvrir le rapport d'arrestation.", duty, i))
        end
        if #list == 0 then
            table.insert(list, row("Aucune entree", "mdt_entry", "Les plaques, identites et rapports de ce service apparaitront ici.", false))
        end
        return list
    end

    function V.mdt_action(id: string, value: any): string?
        if id == "mdt_plate" then
            return V.mdt_run_plate()
        end
        if id == "mdt_bolo" then -- suspects/bolo.luau
            local b = if V.bolos ~= nil then V.bolos[value] else nil
            if b == nil then return nil end
            local r = b.rec
            hint("AVIS DE RECHERCHE", V.id_text(r), 10)
            local why = if b.plate ~= nil then string.format("Plaque %s. Mandat : %s.", b.plate, r.warrant_for or "?")
                else string.format("En fuite a pied. Mandat : %s.", r.warrant_for or "?")
            hint("SIGNALEMENT", why, 10)
            return why
        end
        local e = V.mdt_log[value]
        if e == nil then return nil end
        if e.card ~= nil then
            V.card = table.clone(e.card)
            V.card.keep = C.MDT_CARD_S
            return "Rapport d'arrestation rouvert."
        end
        hint("MDT", e.text, 10)
        if e.more ~= nil then hint("SIGNALEMENT", e.more, 10) end
        return e.more or e.text
    end
end
