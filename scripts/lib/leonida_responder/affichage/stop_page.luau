-- The traffic stop page (UI kit): actions on the left, the driver record on the right, with the question and
-- citation menus.
-- Part of leonida_responder.luau; the main script calls the returned function once with the helpers it needs.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, valid, wrap, hint, finish_with_arrest, finish_with_citation, finish_with_release = M.log, M.valid, M.wrap, M.hint, M.finish_with_arrest, M.finish_with_citation, M.finish_with_release
    local open_talk_menu = M.open_talk_menu

    -- ---------------------------------------------------------------------------
    -- Traffic stop page (UI kit): actions on the left, the driver's record on the
    -- right. Fields stay "non verifie" until the matching action was used.
    -- ---------------------------------------------------------------------------
    V.stop_page = nil -- the open page tree (main page), or nil
    V.stop_result = nil -- { title, text }: the last answer / finding, shown on the card
    V.ui_busy = false -- cached on the tick for the render-thread HUD

    C.CARD_RED = { 232, 92, 92, 1 }
    C.CARD_AMBER = { 240, 190, 80, 1 }
    C.CARD_GREEN = { 140, 210, 140, 1 }

    function V.result(title: string, text: string)
        V.stop_result = { title = title, text = text }
        hint(title, text, 8) -- also in the log and as a notice once the page closes
    end

    -- label, value, colour for each line of the record card
    function V.card_lines(r: any): { { any } }
        local grey = V.UI.look.colors.footer
        local function unknown(label: string): { any }
            return { label, "non verifie", grey }
        end
        local lines = {}
        if r.checked then
            table.insert(lines, { "Permis", V.document_status(r.license), if r.license == "Valid" then C.CARD_GREEN else C.CARD_RED })
            table.insert(lines, { "Antecedents", if #r.priors > 0 then tostring(#r.priors) .. " au dossier" else "none",
                if #r.priors > 0 then C.CARD_AMBER else nil })
        else
            table.insert(lines, unknown("Permis"))
            table.insert(lines, unknown("Mandat"))
            table.insert(lines, unknown("Antecedents"))
        end
        if r.plate_run then
            table.insert(lines, { "Immatriculation", V.document_status(r.registration), if r.registration == "Valid" then nil else C.CARD_AMBER })
            table.insert(lines, { "Assurance", if r.insurance == "Valid" then "VALABLE" else "AUCUN", if r.insurance == "Valid" then nil else C.CARD_AMBER })
            table.insert(lines, { "Vehicule", if r.stolen then "SIGNALE VOLE" else "pas vole", if r.stolen then C.CARD_RED else nil })
        else
            table.insert(lines, unknown("Immatriculation"))
            table.insert(lines, unknown("Assurance"))
            table.insert(lines, unknown("Vehicule"))
        end
        if r.breath_tested then
            table.insert(lines, { "Alcoolemie", string.format("%.2f %%", r.bac), if r.dui then C.CARD_RED else C.CARD_GREEN })
        else
            table.insert(lines, { "Alcoolemie", "non teste", grey })
        end
        if r.drug_tested then -- a line only once tested (the kit draws about 360 pieces a frame)
            table.insert(lines, { "Test de depistage", if r.drugs then "POSITIF" else "NEGATIF", if r.drugs then C.CARD_RED else C.CARD_GREEN })
        end
        if r.frisked then
            table.insert(lines, { "Fouille", if r.carry ~= nil then "OBJET TROUVE" else "RIEN", if r.carry ~= nil then C.CARD_RED else nil })
        else
            table.insert(lines, { "Fouille", "pas fait", grey })
        end
        if r.searched then
            table.insert(lines, { "Recherche de voiture", if r.contraband ~= nil then "OBJET TROUVE" else "RIEN",
                if r.contraband ~= nil then C.CARD_RED else nil })
        else
            table.insert(lines, { "Recherche de voiture", "pas fait", grey })
        end
        return lines
    end

    -- draws the record card on the right of the screen (inside the kit's frame)
    function V.draw_card(s: any)
        local UI = V.UI
        local Draw, Look, Parts = UI.draw, UI.look, UI.parts
        local r = s.record
        local P = Look.pause
        local w = 600
        local x = Draw.width() - w - 70
        local y = 120
        local pad = 28
        local pitch = 40
        local lines = V.card_lines(r)
        local res = V.stop_result
        local body_size = Draw.cap_size(P.text_cap * 0.85, "plain")
        local res_h = 0
        if res ~= nil then
            local _, th = Draw.text(res.text, 0, 0, { size = body_size, wrap = w - pad * 2, measure = true })
            res_h = 70 + th
        end
        local h = pad + 74 + #lines * pitch + 16 + res_h + pad
        Draw.rect(x, y, w, h, Look.colors.panel)
        Draw.rect(x, y, w, 4, Look.colors.pink)
        local cy = y + pad
        Parts.heading(r.name, x + pad, cy, P.text_cap * 1.3)
        Draw.text(string.format("%d · %s · ETIQUETTE %s", r.age, string.upper(r.address), r.plate), x + pad, cy + 40,
            { size = body_size, color = Look.colors.footer, capline = true })
        cy += 74
        local row_size = Draw.cap_size(P.text_cap, "plain")
        for _, ln in lines do
            Draw.rect(x + pad, cy + pitch - 8, w - pad * 2, 1.5, Look.colors.divider)
            Draw.text(ln[1], x + pad, cy + 8, { size = row_size, color = Look.colors.footer, capline = true })
            Draw.text(ln[2], x + w - pad, cy + 8, { size = row_size, color = ln[3] or Look.colors.text, capline = true,
                align = "right", face = if ln[3] ~= nil then "bold" else "plain" })
            cy += pitch
        end
        if res ~= nil then
            cy += 24
            Parts.heading(res.title, x + pad, cy, P.text_cap)
            Draw.text(res.text, x + pad, cy + 38, { size = body_size, color = Look.colors.text, wrap = w - pad * 2 })
        end
    end

    -- a kit page that also draws the card
    function V.with_card(page: any, s: any): any
        local base = page.draw
        page.draw = function(self_: any, on_top: boolean?)
            base(self_, on_top)
            if M.stop() == s then
                local ok, err = pcall(V.draw_card, s)
                if not ok and not V.card_failed then
                    V.card_failed = true
                    log("stop card: " .. tostring(err))
                end
            end
        end
        return page
    end

    function V.close_stop_page()
        if V.stop_page ~= nil and V.UI ~= nil then
            V.UI.close_all()
        end
        V.stop_page = nil
        V.talk_open = false
    end

    -- the rows of the main page (rebuilt after every action: badges, locks)
    function V.stop_rows(s: any, questions: any, tickets: any): { any }
        local UI = V.UI
        local r = s.record
        local function act(label: string, fn: () -> (), opts: { [string]: any }?): { [string]: any }
            return UI.action(label, function()
                if M.stop() ~= s then
                    V.close_stop_page()
                    return
                end
                fn()
                if V.stop_page ~= nil and M.stop() == s then
                    V.stop_page:set_rows(V.stop_rows(s, questions, tickets))
                end
            end, opts)
        end
        local function done(flag: boolean): { [string]: any }?
            return if flag then { badge = "Fait" } else nil
        end
        local rows: { any } = {
            act("Demander le permis et les papiers", function()
                r.checked = true
                V.result("VERIFICATION DU CONDUCTEUR", V.id_text(r))
                if V.face_cam ~= nil then V.face_cam(s.driver, V.tick_me) end
                V.radio_id(r)
            end, done(r.checked)),
            act("Verifier la plaque", function()
                r.plate_run = true
                V.result("VERIFICATION DES PLAQUES", V.plate_text(r))
            end, done(r.plate_run)),
            UI.submenu("Poser des questions", questions),
            act("Test d'alcoolemie", function()
                V.breath_test(r)
            end, done(r.breath_tested)),
            act("Test de depistage", function()
                V.drug_test(r)
            end, done(r.drug_tested)),
            act("Palper le conducteur", function()
                V.frisk(r)
            end, { disabled = not s.driver_out, badge = if r.frisked then "Fait" elseif not s.driver_out then "Faire sortir d'abord" else nil }),
            act("Fouiller le vehicule", function()
                r.searched = true
                local c = r.contraband
                V.result("RECHERCHE", if c ~= nil then "Vous avez trouve " .. c.text .. " dans la voiture." else "Rien d'illegal dans la voiture.")
                if c ~= nil and V.evidence_found ~= nil then V.evidence_found(r, "car") end
            end, done(r.searched)),
            act("Faire sortir du vehicule", function()
                if V.type_stays_in(s) then
                    V.result("ARRET DE CIRCULATION", r.name .. " refuse de sortir. Endommager la voiture ou les menotter.")
                    return
                end
                V.order_out(s)
                V.result("ARRET DE CIRCULATION", r.name .. " sort de la voiture.")
            end, { disabled = s.driver_out, badge = if s.driver_out then "Fait" else nil }),
            UI.action(if s.ticketed then "Terminer et laisser repartir" else "Laisser repartir", function()
                V.close_stop_page()
                if M.stop() == s then
                    finish_with_release(s)
                end
            end),
        }
        -- before the arrest: citation and arrest; after it (cuffed): take into custody, no citation
        local let_go = table.remove(rows)
        if s.cuffed then
            table.insert(rows, UI.action("Placer en garde a vue", function()
                V.close_stop_page()
                if M.stop() == s then
                    finish_with_arrest(s)
                end
            end))
            table.insert(rows, UI.action("Demander un transport de detenus", function()
                V.close_stop_page()
                if M.stop() == s then
                    V.arrest_to_transport(s)
                end
            end))
        else
            table.insert(rows, UI.submenu("Dresser une contravention", tickets))
            table.insert(rows, act("Arreter", function()
                V.cuff(s)
            end))
        end
        table.insert(rows, let_go)
        for _, row in rows do
            row.id = row.label -- without an id the kit jumps back to the first row after every action
        end
        return rows
    end

    -- opens the stop page (kit); false when the kit is missing or failed
    function V.open_stop_page(s: any): boolean
        local UI = V.UI
        if UI == nil then
            return false
        end
        local r = s.record
        local ok, err = pcall(function()
            local qrows = {}
            for i, q in C.QUESTIONS do
                table.insert(qrows, UI.action(q, function()
                    if M.stop() == s then
                        V.result(string.upper(r.name), V.answer(r, s.kind, i))
                    end
                end))
            end
            local questions = V.with_card(UI.menu("Questions", qrows), s)
            local trows = {}
            local tickets: any = nil
            for _, o in C.OFFENSES do
                table.insert(trows, UI.action(o.text, function()
                    if M.stop() == s then
                        finish_with_citation(s, o)
                        if V.stop_page ~= nil and tickets ~= nil then
                            V.stop_page:set_rows(V.stop_rows(s, questions, tickets))
                        end
                    end
                end, { badge = string.format("$%d", o.fine) }))
            end
            tickets = V.with_card(UI.menu("Contravention", trows), s)
            local area = V.voice_place_name()
            local page = UI.menu("Controle routier", {}, {
                footer = string.upper(area) .. "  ·  TAG " .. r.plate,
                on_close = function()
                    -- B on the main page: the whole page closes
                    if V.stop_page ~= nil and not UI.is_open(V.stop_page) then
                        V.stop_page = nil
                        V.talk_open = false
                    end
                end,
            })
            page:set_rows(V.stop_rows(s, questions, tickets))
            V.with_card(page, s)
            V.stop_page = page
            V.stop_result = nil
            page:open()
        end)
        if not ok then
            log("stop page failed, plain menu instead: " .. tostring(err))
            V.UI = nil
            V.stop_page = nil
            return false
        end
        V.talk_open = true
        return true
    end

    -- back to the main talk menu after a sub menu
    function V.back_to_talk()
        V.menu_next = function()
            open_talk_menu()
        end
    end

    function V.questions_menu(s: any)
        if M.stop() ~= s or V.talk_open then
            return
        end
        local rows: { any } = table.clone(C.QUESTIONS)
        table.insert(rows, "Retour")
        local ok, err = V.radio_dialog("QUESTIONS", rows, {
            valid = function() return M.stop() == s and s.stage == "stopped" end,
            on_select = function(index: number)
                V.talk_open = false
                if M.stop() ~= s then
                    return
                end
                if index <= #C.QUESTIONS then
                    hint(string.upper(s.record.name), V.answer(s.record, s.kind, index), 7)
                    V.menu_next = function()
                        V.questions_menu(s)
                    end
                else
                    V.back_to_talk()
                end
            end,
            on_cancel = function()
                V.talk_open = false
                V.back_to_talk()
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("questions menu: " .. tostring(err))
        end
    end

    function V.citation_menu(s: any)
        if M.stop() ~= s or V.talk_open then
            return
        end
        local rows: { any } = {}
        for _, o in C.OFFENSES do
            table.insert(rows, string.format("%s ($%d)", o.text, o.fine))
        end
        table.insert(rows, "Retour")
        local ok, err = V.radio_dialog("CONTRAVENTION", rows, {
            valid = function() return M.stop() == s and s.stage == "stopped" end,
            on_select = function(index: number)
                V.talk_open = false
                if M.stop() ~= s then
                    return
                end
                local o = C.OFFENSES[index]
                if o ~= nil then
                    finish_with_citation(s, o)
                end
                V.back_to_talk()
            end,
            on_cancel = function()
                V.talk_open = false
                V.back_to_talk()
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("citation menu: " .. tostring(err))
        end
    end
end
