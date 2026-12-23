-- Leonida First Responder: checks at a traffic stop (plate, ID, questions, breath test, frisk) and the document cards.
-- Part of leonida_responder.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.

type Record = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local rand_int = M.rand_int
    local pick = M.pick
    local hint = M.hint

    -- ---------------------------------------------------------------------------
    -- Checks at a stop: plate, ID, questions, breath test, frisk
    -- ---------------------------------------------------------------------------

    local status_fr = {
        Valid = "VALIDE",
        Expired = "EXPIRE",
        Suspended = "SUSPENDU",
        None = "NON RENSEIGNE",
    }

    function V.document_status(value: string): string
        return status_fr[value] or string.upper(value)
    end

    function V.plate_text(r: Record): string
        local t = string.format("Plaque %s au nom de %s. Immatriculation : %s. Assurance : %s.", r.plate, r.owner,
            if r.registration == "Valid" then "valide" else "expiree",
            if r.insurance == "Valid" then "valide" else "non renseignee")
        if r.stolen then
            t ..= " Vehicule signale vole."
        end
        return t
    end

    function V.run_plate(r: Record)
        r.plate_run = true
        hint("VERIFICATION DES PLAQUES", V.plate_text(r), 9)
        V.show_registration(r)
    end

    -- ---------------------------------------------------------------------------
    -- Document cards (top right): the driver's license after "Ask for license and
    -- ID", the registration after a plate check. Built on the tick as plain text,
    -- drawn by the HUD; cleared when the stop ends.
    -- ---------------------------------------------------------------------------
    V.card = nil
    V.doc_extra = {} -- record -> { dob, dl, exp, reg_exp } (made once per driver)
    C.GAME_YEAR = 2026

    function V.doc_data(r: Record): { [string]: string }
        local d = V.doc_extra[r]
        if d ~= nil then
            return d
        end
        local m, day = rand_int(1, 12), rand_int(1, 28)
        local born = C.GAME_YEAR - r.age
        local last = string.match(r.name, "(%S+)$") or "X"
        local exp_year = if r.license == "Expired" then C.GAME_YEAR - rand_int(1, 2) else C.GAME_YEAR + rand_int(1, 6)
        local reg_year = if r.registration == "Expired" then C.GAME_YEAR - 1 else C.GAME_YEAR + 1
        d = {
            dob = string.format("%02d/%02d/%d", m, day, born),
            dl = string.format("%s%03d-%03d-%02d-%03d-%d", string.upper(string.sub(last, 1, 1)), rand_int(100, 999),
                rand_int(100, 999), born % 100, rand_int(0, 999), rand_int(0, 9)),
            exp = string.format("%02d/%02d/%d", m, day, exp_year),
            reg_exp = string.format("%02d/%02d/%d", rand_int(1, 12), rand_int(1, 28), reg_year),
        }
        V.doc_extra[r] = d
        return d
    end

    -- what the officer noticed walking up (suspects/traffic.luau and foot.luau roll it), told once per stop
    function V.observations(r: any): string?
        if r.obs_told then return nil end
        r.obs_told = true
        local seen = {}
        if r.no_seatbelt then table.insert(seen, "pas de ceinture") end
        if r.phone then table.insert(seen, "telephone a la main") end
        if r.tint then table.insert(seen, "vitres tres teintees") end
        if r.broken_light then table.insert(seen, "un feu ne marche pas") end
        if r.jaywalk then table.insert(seen, "a traverse hors des passages") end
        if r.litter then table.insert(seen, "a jete un dechet par terre") end
        if #seen == 0 then return nil end
        if V.locale ~= nil then -- each item in the player's language: a list inside a template is not split
            for i, s in seen do seen[i] = V.locale.text(s) end
        end
        return "Vous avez remarque : " .. table.concat(seen, ", ") .. "."
    end

    -- ped: the person handing over the license (the view cuts to their face: affichage/facecam.luau)
    function V.show_license(r: Record, ped: string?)
        local seen = V.observations(r)
        if seen ~= nil then hint("OBSERVATION", seen, 8) end
        if ped ~= nil and V.face_cam ~= nil then V.face_cam(ped, V.tick_me, r) end
        local d = V.doc_data(r)
        local first, last = string.match(r.name, "^(%S+)%s+(.+)$")
        local none = r.license == "None"
        local stamp, bad = "VALIDE", false
        if none then
            stamp, bad = "SANS PERMIS", true
        elseif r.license ~= "Valid" then
            stamp, bad = V.document_status(r.license), true
        end
        V.card = {
            rec = r,
            photo = true,
            band = if none then "CARTE D'IDENTITE" else "PERMIS DE CONDUIRE",
            name = string.upper((last or r.name) .. ", " .. (first or "")),
            lines = {
                r.address,
                "NE LE " .. d.dob .. "   AGE " .. tostring(r.age),
                (if none then "ID " else "PERMIS ") .. d.dl,
                "EXPIRE LE " .. d.exp,
            },
            stamp = stamp,
            stamp_bad = bad,
            foot_l = "Leonida DMV",
            foot_l_bad = false,
            foot_r = "Antecedents : " .. tostring(#r.priors),
        }
    end

    function V.show_registration(r: Record)
        local d = V.doc_data(r)
        local stamp, bad = "VALIDE", false
        if r.stolen then
            stamp, bad = "VOLE", true
        elseif r.registration ~= "Valid" then
            stamp, bad = "EXPIREE", true
        elseif r.insurance ~= "Valid" then
            stamp, bad = "SANS ASSURANCE", true
        end
        V.card = {
            rec = r,
            photo = false,
            band = "CARTE GRISE",
            name = "PLAQUE " .. r.plate,
            lines = {
                "Titulaire : " .. r.owner,
                "Immatriculation : " .. (if r.registration == "Valid" then "valide jusqu'au " else "expiree le ") .. d.reg_exp,
                "Assurance : " .. (if r.insurance == "Valid" then "valide" else "non renseignee"),
            },
            stamp = stamp,
            stamp_bad = bad,
            foot_l = if r.stolen then "SIGNALE VOLE" else "Leonida DMV",
            foot_l_bad = r.stolen,
            foot_r = "",
        }
    end

    -- ---------------------------------------------------------------------------
    -- Glass design (V3, 2026-12-14, design/glass/02-05/Design.md): tokens RGBA 0-255 with the alpha as 0..1 for the kit.
    -- The mock-up is absolute 2560 x 1440 pixels; V.gs() scales by the real screen height. Set C.UI_GLASS = false for the old card.
    -- ---------------------------------------------------------------------------
    C.UI_GLASS = true

    -- scale of the glass mock-up (2560 x 1440): the kit draws in its own space (Draw.height()), NOT in game pixels
    -- (screen_h made the first showroom panel twice as big, 2026-12-14)
    function V.gs(): number
        local h = V.UI.draw.height()
        return if type(h) == "number" and h > 0 then h / 1440 else 1
    end

    -- the document card in the glass look: head (icon, title, status chip), rows, footer. Same data as the old card.
    local function draw_doc_glass(left: number?, top: number?)
        local c = V.card
        local Draw = V.UI.draw
        local s = V.gs()
        local W = 512 * s
        local pad = 24 * s
        local x, y = left or (Draw.width() - W - 52), top or ((V.unit_bottom or 28) + 12)
        local put = function(text: string, tx: number, ty: number, n: number, face: string, col: any, align: string?, mw: number?)
            V.put(text, tx, ty, n * s, face, col, align, mw)
        end
        local head_h = 62 * s
        local body_h = if c.photo then (18 + 124 + 18) * s else (20 + 38 + #c.lines * 31 + 8) * s
        local foot_h = 52 * s
        local H = head_h + body_h + foot_h
        Draw.round_rect(x, y, W, H, 12 * s, C.G_D)
        -- head: ID outline icon, title, status chip
        local ix, iy = x + pad, y + 18 * s
        Draw.round_rect(ix, iy, 34 * s, 26 * s, 5 * s, C.G_P)
        Draw.round_rect(ix + 2 * s, iy + 2 * s, 30 * s, 22 * s, 4 * s, C.G_INK)
        Draw.rect(ix + 7 * s, iy + 8 * s, 9 * s, 9 * s, C.G_P)
        Draw.rect(ix + 20 * s, iy + 9 * s, 8 * s, 2 * s, C.G_P)
        Draw.rect(ix + 20 * s, iy + 15 * s, 8 * s, 2 * s, C.G_P)
        local chip_col = if c.stamp_bad then C.G_H else C.G_C
        local scap = V.cap(14 * s, "bold")
        local sw = Draw.measure(c.stamp, scap, "bold", 0.6) + 24 * s + 20 * s
        local cx = x + W - pad - sw
        Draw.round_rect(cx, y + 14 * s, sw, 34 * s, 7 * s, C.G_S)
        if c.stamp_bad then
            put("!", cx + 20 * s, y + 24 * s, 14, "bold", chip_col, "center")
        else
            Draw.shape("check", cx + 10 * s, y + 24 * s, 14 * s, 14 * s, chip_col)
        end
        put(c.stamp, cx + 32 * s, y + 24 * s, 14, "bold", chip_col, nil, sw - 38 * s)
        put(c.band, ix + 46 * s, y + 21 * s, 18, "bold", C.G_W, nil, cx - ix - 56 * s)
        Draw.rect(x + 20 * s, y + head_h, W - 40 * s, 2 * s, C.G_T)
        -- body
        local by = y + head_h + 18 * s
        local tx = x + pad
        if c.photo then
            local pic = if V.photo_of ~= nil then V.photo_of(c.rec) else nil -- affichage/photo.luau
            if pic ~= nil then
                V.picture(pic, tx, by, 100 * s, 124 * s, { 255, 255, 255, 1 })
            else
                Draw.round_rect(tx, by, 100 * s, 124 * s, 8 * s, C.G_S)
                Draw.shape("circle", tx + 30 * s, by + 18 * s, 40 * s, 44 * s, C.G_T)
                Draw.round_rect(tx + 14 * s, by + 68 * s, 72 * s, 56 * s, 22 * s, C.G_T)
            end
            tx += 120 * s
        else
            by += 2 * s
        end
        local room = x + W - pad - tx
        local ncap = if Draw.measure(c.name, V.cap(18 * s, "bold"), "bold") > room then 14 else 18
        put(c.name, tx, by, ncap, "bold", C.G_W, nil, room)
        local ly = by + 38 * s
        for _, line in c.lines do
            put(line, tx, ly, 14, "plain", C.G_M, nil, room)
            ly += (if c.photo then 27 else 31) * s
        end
        -- footer
        local fy = y + head_h + body_h
        Draw.rect(x + 20 * s, fy, W - 40 * s, 2 * s, C.G_T)
        local fx = x + pad
        local ty = fy + 19 * s
        if c.foot_l_bad then
            Draw.shape("circle", fx, ty - 3 * s, 22 * s, 22 * s, C.G_H)
            put("!", fx + 11 * s, ty, 14, "bold", C.G_INK, "center")
            fx += 32 * s
        end
        put(c.foot_l, fx, ty, 14, if c.foot_l_bad then "bold" else "plain", if c.foot_l_bad then C.G_H else C.G_M, nil, W * 0.6)
        if c.foot_r ~= "" then
            put(c.foot_r, x + W - pad, ty, 14, "plain", C.G_M, "right")
        end
    end

    -- draws V.card top right with the UI kit (game font; called from V.kit_hud)
    local function draw_doc_classic(left: number?, top: number?)
        local c = V.card
        if c == nil then
            return
        end
        local UI = V.UI
        local Draw = UI.draw
        local ink = { 28, 40, 60, 1 }
        local W = 480
        local band_h, foot_h = 40, 38
        local body_h = if c.photo then 174 else 56 + #c.lines * 28
        local H = band_h + body_h + foot_h
        local x, y = left or (Draw.width() - W - 52), top or ((V.unit_bottom or 28) + 12) -- under the patrol computer
        Draw.rect(x, y, W, H, { 245, 240, 226, 0.97 })
        Draw.rect(x, y, W, band_h, { 31, 79, 140, 1 })
        Draw.rect(x, y + H - foot_h, W, foot_h, { 227, 220, 202, 0.97 })
        local cond = function(cap: number): number
            return Draw.cap_size(cap, "condensed")
        end
        UI.text("LEONIDA", x + 18, y + 13, { size = cond(15), face = "condensed", capline = true, tracking = 1.5 })
        UI.text(c.band, x + W - 18, y + 13, { size = cond(15), face = "condensed", capline = true, tracking = 1.5, align = "right" })
        local tx = x + 20
        local ty = y + band_h + 16
        if c.photo then
            local px, py = x + 18, ty
            local pic = if V.photo_of ~= nil then V.photo_of(c.rec) else nil
            if pic ~= nil then
                V.picture(pic, px, py, 100, 124, { 255, 255, 255, 1 })
            else
                Draw.rect(px, py, 100, 124, { 201, 194, 178, 1 })
                Draw.shape("circle", px + 30, py + 18, 40, 44, { 143, 135, 120, 1 })
                Draw.round_rect(px + 14, py + 68, 72, 56, 22, { 143, 135, 120, 1 })
            end
            tx = x + 134
        end
        local ncap = if Draw.measure(c.name, cond(22), "condensed") > x + W - tx - 16 then 17 else 22
        UI.text(c.name, tx, ty + (22 - ncap), { size = cond(ncap), face = "condensed", capline = true, color = ink, max_width = x + W - tx - 16 })
        local ly = ty + 36
        local small = Draw.cap_size(14, "plain")
        for _, line in c.lines do
            UI.text(line, tx, ly, { size = small, capline = true, color = ink, max_width = x + W - tx - 16 })
            ly += 25
        end
        local scap = cond(14)
        -- stamp and footer say good / bad with a sign too (tick, "!"), not only green / red
        local mark = 18
        local sw = Draw.measure(c.stamp, scap, "condensed", 1.2) + 24 + mark + 6
        local sx, sy = x + W - sw - 16, y + band_h + body_h - 38
        Draw.round_rect(sx, sy, sw, 28, 4, if c.stamp_bad then { 166, 45, 45, 1 } else { 47, 107, 43, 1 })
        if c.stamp_bad then
            UI.text("!", sx + 12 + mark / 2, sy + 7, { size = scap, face = "condensed", capline = true, align = "center" })
        else
            Draw.shape("check", sx + 10, sy + 5, mark, mark, { 255, 255, 255, 1 })
        end
        UI.text(c.stamp, sx + 12 + mark + 6, sy + 7, { size = scap, face = "condensed", capline = true, tracking = 1.2 })
        local fy = y + H - foot_h + 12
        local fx = x + 18
        if c.foot_l_bad then
            Draw.shape("circle", fx, fy - 4, 22, 22, { 168, 30, 30, 1 })
            UI.text("!", fx + 11, fy, { size = small, face = "bold", capline = true, align = "center" })
            fx += 30
        end
        local foot_color = if c.foot_l_bad then { 168, 30, 30, 1 } else ink
        local foot_face = if c.foot_l_bad then "bold" else "plain"
        UI.text(c.foot_l, fx, fy, { size = small, capline = true, color = foot_color, face = foot_face })
        if c.foot_r ~= "" then
            UI.text(c.foot_r, x + W - 18, fy, { size = small, capline = true, color = ink, align = "right" })
        end
    end

    function V.draw_doc(left: number?, top: number?)
        if V.card == nil then
            return
        end
        if C.UI_GLASS then
            draw_doc_glass(left, top)
        else
            draw_doc_classic(left, top)
        end
    end

    function V.id_text(r: Record): string
        local lic = if r.license == "None" then "AUCUN PERMIS" else V.document_status(r.license)
        -- short on purpose: the card shows age and address, and the kit draws only ~360 pieces a
        -- frame (a long text lost its letters during a stop, 2026-12-11)
        local t = string.format("%s. Permis : %s.", r.name, lic)
        if #r.priors > 0 then
            t ..= " Antecedents : " .. tostring(#r.priors) .. "."
        else
            t ..= " Aucun antecedent."
        end
        return t -- a warrant is not on the card: dispatch tells it (V.radio_id)
    end

    C.QUESTIONS = {
        "Sais-tu pourquoi je t'ai arrete ?",
        "Ou vas-tu ?",
        "As-tu bu ce soir ?",
        "Y a-t-il quelque chose d'illegal dans la voiture ?",
        "Est-ce votre voiture ?",
    }

    -- the driver's answer to question `q`
    function V.answer(r: Record, kind: any, q: number): string
        local tell = if r.nervous then " (avoids eye contact)" else ""
        if q == 1 then
            if kind.violation and r.honest then
                return "Ouais... le feu etait deja rouge, desole officier."
            end
            return pick({ "Aucune idee, officier.", "Etais-je en exces de vitesse ?", "Je n'ai rien fait de mal." }) .. tell
        elseif q == 2 then
            return pick({ "Je rentre juste a la maison.", "Je vais travailler.", "Aller chercher un ami.", "Prendre de la nourriture." }) .. tell
        elseif q == 3 then
            if r.bac >= 0.05 then
                local slur = " (probleme d'elocution, odeur d'alcool)"
                return (if r.honest then "Juste quelques bieres." else "Non, rien, je le jure.") .. slur
            elseif r.bac > 0 then
                return "Une biere avec le diner, il y a des heures."
            end
            return "Non, officier."
        elseif q == 4 then
            local item = r.contraband or r.carry
            if item ~= nil and r.honest then
                return "...there's " .. item.text .. "."
            end
            return "Non, rien." .. tell
        end
        if r.stolen then
            return (if r.honest then "C'est... la voiture d'un ami." else "Ouais, c'est le mien.") .. " (je ne peux pas nommer le proprietaire)"
        end
        return "Oui, c'est le mien."
    end

    function V.breath_test(r: Record)
        r.breath_tested = true
        local verdict = if r.bac >= C.LEGAL_BAC then "OVER the legal limit" else "under the legal limit"
        V.result("ALCOCOLYSEUR", string.format("%.2f %% BAC : %s (%.2f).", r.bac, verdict, C.LEGAL_BAC))
    end

    -- Saliva drug test. Whether the person is on something is rolled the first time it is needed (more likely with drugs
    -- on them or a drug call); a positive result is a reason to arrest (arrest_justified) and to cite, proven by this test.
    function V.drug_test(r: Record)
        if r.drugs == nil then
            local chance = 0.07
            if r.carry ~= nil and r.carry.arrest then
                chance += 0.4
            end
            if r.contraband ~= nil and r.contraband.arrest then
                chance += 0.3
            end
            if r.crime == "dealing" or r.crime == "drunk" then
                chance += 0.25
            end
            if r.bac >= C.LEGAL_BAC then
                chance += 0.1
            end
            r.drugs = rand_int(1, 100) <= math.floor(chance * 100)
            r.drug_kind = pick({ "cannabis", "cocaine", "opioids", "amphetamine" })
        end
        r.drug_tested = true
        if r.drugs then
            V.result("TEST DE DROGUES", "POSITIF pour " .. r.drug_kind .. ".")
        else
            V.result("TEST DE DROGUES", "Negatif.")
        end
    end

    function V.frisk(r: Record)
        r.frisked = true
        if r.carry ~= nil then
            V.result("Fouille", "Vous avez trouve " .. r.carry.text .. ".")
            if V.evidence_found ~= nil then V.evidence_found(r, "person") end -- affichage/evidence.luau
        else
            V.result("Fouille", "Rien sur eux.")
        end
    end
end
