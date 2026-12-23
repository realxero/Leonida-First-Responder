-- Leonida First Responder: impound and booking.
--
-- Impound: when the tow truck takes a pulled-over or arrested driver's car, the tow is judged like a ticket. A
-- legal reason (driver arrested, stolen car, no license or a suspended one, drunk driver, no insurance, expired
-- registration) pays XP and names the impound lot the car goes to; towing a clean driver's car costs XP.
-- Booking: at the station door the prisoner gets a mugshot (the face close-up of affichage/facecam.luau), then an
-- arrest report card shows each charge with the evidence behind it, the impounded car and the case number. The
-- court result (carriere/career.luau) follows as before. A prisoner taken by the transport van gets the report too.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, add_xp = M.log, M.hint, M.add_xp

    C.REPORT_CARD_S = 9
    C.MUGSHOT_S = 2.6 -- the close-up holds 2.4 s
    C.IMPOUND_XP = 20
    C.IMPOUND_BAD_XP = -15

    V.impounded = V.impounded or {} -- person name -> the lot their car went to (for the report)
    V.case_no = tonumber(V.store.get("case_no")) or 1040

    -- the legal reason to impound this person's car, or nil
    function V.impound_reason(r: any, in_custody: boolean): string?
        if r == nil then return nil end
        if r.stolen then return "voiture volee" end
        if in_custody then return "conducteur arrete" end
        if r.license == "None" then return "conduite sans permis" end
        if r.license == "Suspended" then return "permis de conduire suspendu" end
        if r.dui then return "conduite en etat d'ivresse" end
        if r.insurance == "None" then return "pas d'assurance" end
        if r.registration == "Expired" then return "carte grise perimee" end
        return nil
    end

    -- the place name of the impound lot nearest to a point (C.IMPOUNDS, main script)
    function V.nearest_impound(x: number, y: number): string
        local best, best_d = nil, math.huge
        for _, imp in C.IMPOUNDS or {} do
            local d = (imp.x - x) ^ 2 + (imp.y - y) ^ 2
            if d < best_d then best, best_d = imp, d end
        end
        return if best ~= nil then best.place else "Leonida"
    end

    -- the tow truck has just taken the car of the person with record r (from missions/scene.luau)
    function V.judge_impound(r: any, x: number, y: number, in_custody: boolean)
        local lot = V.nearest_impound(x, y)
        local why = V.impound_reason(r, in_custody)
        if why ~= nil then
            V.impounded[r.name] = lot
            add_xp(C.IMPOUND_XP, "vehicule mis en fourriere : " .. why)
            hint("FOURRIERE", string.format("La voiture de %s part a la fourriere de %s (%s).", r.name, lot, why), 6)
        else
            add_xp(C.IMPOUND_BAD_XP, "mise en fourriere sans motif")
            hint("FOURRIERE", string.format("La voiture de %s part a la fourriere de %s, sans motif legal.", r.name, lot), 6)
            if V.note ~= nil then V.note("impound_bad") end
        end
        log(string.format("impound: %s -> %s (%s)", r.name, lot, why or "no reason"))
    end

    -- the arrest report card: charges and their evidence, the car, the case number
    function V.booking_report(name: string, case: any, by_transport: boolean)
        V.case_no += 1
        V.store.set("case_no", V.case_no)
        local lines: { string } = {}
        local charges = if case ~= nil then case.charges else {}
        local proven = 0
        for i, c in charges do
            if c.proven then proven += 1 end
            if i <= 3 then
                table.insert(lines, string.format(if c.proven then "%s : prouve" else "%s : sans preuve", c.text))
            end
        end
        if #charges > 3 then
            table.insert(lines, string.format("et %d autre(s) chef(s)", #charges - 3))
        elseif #charges == 0 then
            table.insert(lines, "Aucun chef d'accusation")
        end
        local lot = V.impounded[name]
        table.insert(lines, if lot ~= nil then "Vehicule : fourriere de " .. lot else "Vehicule : non saisi")
        V.impounded[name] = nil
        local stamp, bad = "ECROUE", false
        if #charges == 0 then
            stamp, bad = "SANS CHARGES", true
        elseif proven == 0 then
            stamp, bad = "SANS PREUVES", true
        end
        local first, last = string.match(name, "^(%S+)%s+(.+)$")
        V.card = {
            band = "RAPPORT D'ARRESTATION",
            name = string.upper((last or name) .. ", " .. (first or "")),
            lines = lines,
            stamp = stamp,
            stamp_bad = bad,
            foot_l = if by_transport then "Transport des detenus" else "Ecroue au poste",
            foot_l_bad = false,
            foot_r = "Dossier " .. tostring(V.case_no),
            keep = C.REPORT_CARD_S, -- shown on its own, outside a stop (counted down in the main tick)
        }
        log(string.format("booking report: %s, %d charge(s), %d proven, car %s", name, #charges, proven, lot or "none"))
    end
end
