-- Leonida First Responder: the in-car computer for the person you stopped.
--
-- Alt+C (pad: hold D-pad Down) during a stop opens a full screen instead of the radio: the person's photo
-- (affichage/photo.luau, or a silhouette until one is taken), identity and licence, the car's plate, registration
-- and insurance, warrants and priors once checked, what was found and noticed, and the last answers. On the right,
-- the stop's actions (V.stop_actions / V.foot_actions, the same list as the radio's), with questions, tickets and
-- the car search as pages of their own. Drawn like the radio: by our renderer (affichage/ownui.luau) when it runs,
-- else by the UI kit. Input: up/down, accept, back (back on a page returns to the actions; on the actions, closes).
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint = M.log, M.hint

    local INK = { 236, 240, 248, 1 }
    local MUTED = { 150, 160, 180, 1 }
    local DIM = { 95, 104, 122, 1 }
    local BG = { 10, 14, 22, 0.95 }
    local PANEL = { 20, 27, 40, 1 }
    local LINE = { 52, 62, 82, 1 }
    local HEAD = { 34, 82, 160, 1 }
    local FOCUS = { 46, 98, 182, 1 }
    local GREEN = { 120, 205, 135, 1 }
    local RED = { 232, 92, 92, 1 }
    local AMBER = { 240, 190, 80, 1 }
    C.COMPUTER_ROWS = 11 -- action rows shown at once

    local function UI(): any return V.UI end

    local function rows_of(p: any): { any }
        local s = p.s
        if p.page == "questions" then
            local list = {}
            for i, q in (if s.foot then C.FOOT_QUESTIONS else C.QUESTIONS) do
                table.insert(list, { label = q, enabled = true, q = i })
            end
            return list
        elseif p.page == "tickets" then
            local list = {}
            for _, o in (if s.foot then C.FOOT_OFFENSES else C.OFFENSES) do
                local done = s.cited ~= nil and s.cited[o.text]
                table.insert(list, { label = o.text, enabled = not done, badge = if done then "Fait" else string.format("$%d", o.fine), o = o })
            end
            return list
        elseif p.page == "search" then
            local list = {}
            local r: any = s.record
            for _, area in C.SEARCH_ORDER or {} do
                local done = r.searched or (r.areas ~= nil and r.areas[area])
                table.insert(list, { label = C.SEARCH_AREAS[area], enabled = not done, area = area, badge = if done then "Fait" else nil })
            end
            return list
        end
        return if s.foot then V.foot_actions(s) else V.stop_actions(s)
    end

    local function remember(p: any, q: string, a: string)
        table.insert(p.talk, { q = q, a = a })
        while #p.talk > 3 do table.remove(p.talk, 1) end
    end

    -- the record, as label / value / colour lines (once a check was made; "non verifie" before)
    local function record_lines(s: any): { any }
        local r: any = s.record
        local lines = {}
        if r.checked then
            table.insert(lines, { "Mandat", if r.warrant then "ACTIF" else "aucun mandat", if r.warrant then RED else GREEN })
        end
        for _, l in V.card_lines(r) do
            if not (s.foot and (l[1] == "Immatriculation" or l[1] == "Assurance" or l[1] == "Vehicule" or l[1] == "Recherche de voiture")) then
                table.insert(lines, { l[1], l[2], l[3] or INK })
            end
        end
        return lines
    end

    local function step(p: any, dt: number): boolean
        p.t += dt
        local s = p.s
        if M.stop() ~= s or s.stage ~= "stopped" or p.leave then
            return false
        end
        if V.block_controls ~= nil then V.block_controls() end
        local I = UI().input
        local rows = rows_of(p)
        local n = #rows
        if n == 0 then return false end
        p.sel = math.clamp(p.sel, 1, n)
        if I.pressed("up") then
            p.sel = if p.sel > 1 then p.sel - 1 else n
        elseif I.pressed("down") then
            p.sel = if p.sel < n then p.sel + 1 else 1
        elseif I.pressed("back") then
            if p.page == "main" then return false end
            p.page, p.sel = "main", p.main_sel or 1
        elseif I.pressed("accept") then
            local row = rows[p.sel]
            if row == nil or not row.enabled then
                p.notice = "Indisponible pour le moment."
                return true
            end
            p.notice = nil
            if p.page == "main" then
                if row.page ~= nil and not (row.page == "search" and s.foot) then
                    p.main_sel, p.page, p.sel = p.sel, row.page, 1
                    return true
                end
                row.run()
                V.menu_next = nil -- the radio's menus stay shut: the computer is the menu now
                V.talk_open = false
            elseif p.page == "questions" then
                local r = s.record
                local answer = if s.foot then V.foot_answer(r, row.q) else V.answer(r, s.kind, row.q)
                hint(string.upper(r.name), answer, 7)
                remember(p, row.label, answer) -- V.answer also speaks it (radio/npc_voice.luau)
            elseif p.page == "tickets" then
                V.write_ticket(s, row.o)
            elseif p.page == "search" then
                V.begin_vehicle_search(s, row.area)
                return false -- the officer walks to that part of the car
            end
        end
        return true
    end

    -- ---------------------------------------------------------------------------------------------------------
    -- Drawing (kit units: 1080 high)
    -- ---------------------------------------------------------------------------------------------------------
    local function silhouette(Draw: any, x: number, y: number, w: number, h: number)
        Draw.round_rect(x, y, w, h, 10, { 40, 50, 68, 1 })
        Draw.shape("circle", x + w * 0.3, y + h * 0.14, w * 0.4, w * 0.44, { 70, 82, 104, 1 })
        Draw.round_rect(x + w * 0.14, y + h * 0.56, w * 0.72, h * 0.44, w * 0.2, { 70, 82, 104, 1 })
    end

    local function paint_computer(p: any)
        local Draw = UI().draw
        local s = p.s
        local r: any = s.record
        local W, H = Draw.width(), Draw.height()
        local k = math.min(H / 1080, W / 1920) * 1.0
        local PW, PH = 1280 * k, 660 * k
        local x0, y0 = (W - PW) / 2, (H - PH) / 2 - 20 * k
        local function put(t: string, x: number, y: number, size: number, col: any, maxw: number?, align: string?)
            V.put(t, x0 + x * k, y0 + y * k, size * k, "condensed", col, align, if maxw then maxw * k else nil)
        end
        local function box(x: number, y: number, w: number, h: number, col: any, radius: number?)
            Draw.round_rect(x0 + x * k, y0 + y * k, w * k, h * k, (radius or 0) * k, col)
        end
        box(0, 0, 1280, 660, BG, 14)
        box(0, 0, 1280, 52, HEAD, 14)
        box(0, 30, 1280, 22, HEAD)
        local title = if V.locale ~= nil then V.locale.text("ORDINATEUR DE BORD") else "ORDINATEUR DE BORD"
        put((if V.agency ~= nil then V.agency.short .. "  ·  " else "") .. title, 24, 16, 20, INK, 700)
        put(if s.foot then "CONTROLE DE PIETON" else "CONTROLE ROUTIER", 1256, 18, 16, INK, 400, "right")

        -- left: photo and identity
        box(20, 70, 300, 570, PANEL, 10)
        local px, py, pw, ph = 50, 90, 240, 296
        local photo = if V.photo_of ~= nil then V.photo_of(r) else nil
        if photo ~= nil then
            box(px - 3, py - 3, pw + 6, ph + 6, LINE, 8)
            V.picture(photo, x0 + px * k, y0 + py * k, pw * k, ph * k, { 255, 255, 255, 1 })
        else
            silhouette(Draw, x0 + px * k, y0 + py * k, pw * k, ph * k)
            put("PHOTO A VENIR", 170, 360, 12, DIM, 230, "center")
        end
        put(string.upper(r.name), 36, 404, 20, INK, 270)
        if r.checked then
            local d = V.doc_data(r)
            put("NE LE " .. d.dob .. "   AGE " .. tostring(r.age), 36, 438, 14, MUTED, 270)
            put(r.address, 36, 464, 14, MUTED, 270)
            put((if r.license == "None" then "ID " else "PERMIS ") .. d.dl, 36, 490, 14, MUTED, 270)
            local ok = r.license == "Valid"
            put(if r.license == "None" then "SANS PERMIS" else V.document_status(r.license), 36, 522, 16, if ok then GREEN else RED, 270)
            if r.checked and r.warrant then put("MANDAT : " .. tostring(r.warrant_for or ""), 36, 552, 14, RED, 270) end
        else
            put("Identite non verifiee", 36, 438, 14, DIM, 270)
            put("Demandez les papiers pour l'afficher.", 36, 464, 13, DIM, 270)
        end

        -- middle: the file
        box(336, 70, 500, 570, PANEL, 10)
        put("DOSSIER", 356, 88, 16, MUTED, 300)
        local ly = 118
        if not s.foot then
            put("PLAQUE", 356, ly, 14, MUTED, 200)
            put(r.plate or "?", 816, ly, 14, INK, 260, "right")
            ly += 28
            if r.plate_run then
                put("PROPRIETAIRE", 356, ly, 14, MUTED, 200)
                put(r.owner or "?", 816, ly, 14, if r.stolen then RED else INK, 260, "right")
                ly += 28
            end
        end
        for _, l in record_lines(s) do
            if ly > 470 then break end
            put(string.upper(l[1]), 356, ly, 14, MUTED, 220)
            put(l[2], 816, ly, 14, l[3], 250, "right")
            ly += 28
        end
        box(356, 486, 460, 1, LINE)
        put("DERNIERES REPONSES", 356, 498, 14, MUTED, 300)
        local ty = 524
        if #p.talk == 0 then
            put("Aucune question posee.", 356, ty, 13, DIM, 460)
        end
        for i = #p.talk, 1, -1 do
            local e = p.talk[i]
            if ty > 610 then break end
            put(e.a, 356, ty, 13, if i == #p.talk then INK else MUTED, 460)
            ty += 38
        end

        -- right: actions or a page
        box(852, 70, 408, 570, PANEL, 10)
        local titles = { main = "ACTIONS", questions = "QUESTIONS", tickets = "CONTRAVENTION", search = "FOUILLER LE VEHICULE" }
        put(titles[p.page] or "ACTIONS", 872, 88, 16, MUTED, 360)
        local rows = rows_of(p)
        local n = #rows
        local first = math.clamp(p.sel - math.floor(C.COMPUTER_ROWS / 2), 1, math.max(1, n - C.COMPUTER_ROWS + 1))
        local ry = 116
        for i = first, math.min(n, first + C.COMPUTER_ROWS - 1) do
            local row = rows[i]
            local sel = i == p.sel
            box(866, ry, 380, 40, if sel then FOCUS else { 28, 36, 52, 1 }, 6)
            local badge = row.badge or (if p.page == "main" and row.page ~= nil then ">" else nil)
            put(row.label, 882, ry + 13, 15, if row.enabled then INK else DIM, if badge ~= nil then 270 else 340)
            if badge ~= nil then put(badge, 1232, ry + 14, 13, if sel then INK else MUTED, 90, "right") end
            ry += 44
        end
        local foot = if p.notice ~= nil then p.notice
            elseif V.pad then (if p.page == "main" then "A  VALIDER     B  FERMER" else "A  VALIDER     B  RETOUR")
            else (if p.page == "main" then "ENTREE  VALIDER     ECHAP  FERMER" else "ENTREE  VALIDER     ECHAP  RETOUR")
        put(foot, 1056, 618, 13, if p.notice ~= nil then AMBER else MUTED, 380, "center")
    end

    local function paint(p: any, is_top: boolean)
        if not is_top then return end
        if V.record ~= nil then V.record(paint_computer, p) else paint_computer(p) end
    end

    -- pad: hold D-pad Down (every LB/RB combo is taken, RB + Left belongs to VISE)
    local down_since: number? = nil
    function V.computer_held(free: boolean): boolean
        local inp = vise.input
        local clean = not inp.pad_is_down("LB") and not inp.pad_is_down("RB")
        if free and clean and inp.pad_just_pressed("DPAD_DOWN") then
            down_since = vise.time.clock()
        end
        if down_since == nil or not inp.pad_is_down("DPAD_DOWN") or not clean then
            down_since = nil
            return false
        end
        if vise.time.clock() - (down_since :: number) < C.BK_HOLD_S then
            return false
        end
        down_since = nil
        return true
    end

    function V.open_computer(me: string): boolean
        local s = M.stop()
        if s == nil or s.stage ~= "stopped" then
            hint("ORDINATEUR DE BORD", "Aucun controle en cours. Arretez d'abord quelqu'un.", 4)
            return false
        end
        if V.panel ~= nil or (UI() ~= nil and UI().busy()) then
            return false
        end
        local p = { id = "computer", s = s, page = "main", sel = 1, t = 0, talk = {}, step = step, paint = paint }
        if V.panel_open(p) then
            log("computer: open for " .. s.record.name)
            return true
        end
        return false
    end
end
