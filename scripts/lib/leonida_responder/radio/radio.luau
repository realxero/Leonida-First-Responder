-- Leonida First Responder: a single handheld police radio using VISE's own UI kit.
-- The UI handler only records a selection. The gameplay tick verifies and executes it once.
return function(M: any)
    local C, V = M.C, M.V
    local UI = function() return V.UI end
    local palette = {
        body = { 17, 23, 31, 0.98 }, rim = { 43, 55, 68, 1 },
        screen = { 12, 27, 38, 1 }, header = { 23, 44, 58, 1 },
        row = { 27, 42, 54, 1 }, focus = { 38, 109, 144, 1 },
        white = { 244, 249, 253, 1 }, muted = { 162, 187, 200, 1 },
        dim = { 111, 130, 142, 1 }, cyan = { 126, 223, 236, 1 },
        green = { 126, 219, 164, 1 }, amber = { 255, 202, 111, 1 },
    }
    local categories = {
        central = "CENTRAL ET MISSIONS", citizen = "INTERACTION CITOYEN",
        support = "RENFORTS ET SECOURS", duty = "SERVICE ET EQUIPEMENT",
        vehicle = "VEHICULE", settings = "PARAMETRES", bindings = "RACCOURCIS CLAVIER",
        missions = "CHOISIR UNE MISSION", codes = "CODES RADIO", orders = "ORDRES AU SUSPECT", languages = "LANGUES", transmissions = "TRANSMISSIONS RADIO",
        mdt = "ORDINATEUR DE BORD", mdt_log = "HISTORIQUE DU SERVICE", mdt_bolos = "AVIS DE RECHERCHE",
    }
    local parents = { languages = "settings", bindings = "settings", missions = "central", codes = "central", orders = "citizen", transmissions = "central", mdt_log = "mdt", mdt_bolos = "mdt" }
    local transition_allowed = false
    local expected_dialog = false
    local processing_dialog = false
    local active: any = nil
    local pending: any = nil
    local transmissions = {}

    local binding_rows = {
        { "radio", "Ouvrir la radio" }, { "duty", "Prendre / quitter le service" },
        { "accept", "Accepter un appel" }, { "decline", "Refuser un appel" }, { "stop", "Faire ranger / interagir" },
        { "finish", "Terminer une intervention" }, { "command", "Donner un ordre" },
        { "backup", "Renforts" }, { "transport", "Transport de detenus" }, { "computer", "Ordinateur de bord (MDT)" },
        { "lights", "Gyrophares" }, { "pattern", "Mode lumineux" }, { "hud", "Afficher le HUD" },
    }

    local function row(label: string, id: string, description: string, enabled: boolean?, value: any?, badge: string?): any
        return { label = label, id = id, description = description, enabled = enabled ~= false, value = value, badge = badge }
    end

    local function rows_for(category: string, s: any): { any }
        if category == "root" then
            return {
                row("Central et missions", "page", "Appels, statut de l'unite et codes radio.", s.duty, "central", if s.offer then "APPEL" else nil),
                row("Interaction citoyen", "page", "Controles, suspects, agents et scenes.", s.duty, "citizen"),
                row("Renforts et secours", "page", "Police, poursuite, secours et depannage.", s.duty, "support"),
                row("Service et equipement", "page", "Prise de service, vestiaire et garage.", true, "duty"),
                row("Vehicule", "page", "Gyrophares, sirene et modes lumineux.", s.duty, "vehicle"),
                row("Parametres", "page", "Reglages et raccourcis modifiables.", true, "settings"),
                row("Ordinateur de bord (MDT)", "page", "Plaques, identites et rapports du service.", s.duty, "mdt"),
            }
        elseif category == "central" then
            return {
                row("Accepter l'appel", "accept", s.offer_title or "Aucun appel en attente.", s.duty and s.offer),
                row("Refuser l'appel", "decline", "Confier l'appel a une autre unite.", s.duty and s.offer),
                row("Demander une intervention", "callout", "Demander un nouvel appel au central.", s.duty and not s.busy and not s.offer),
                row("Choisir une mission", "page", "Catalogue des interventions de votre service.", s.duty and not s.busy and not s.offer, "missions"),
                row("Terminer l'intervention", "end", "Cloturer ou abandonner l'intervention en cours.", s.duty and s.busy),
                row("Codes radio", "page", "Statut, code 4, disponible, bien recu.", s.duty, "codes"),
                row(if V.radio_hold_dispatch then "Se declarer disponible" else "Se declarer occupe", "availability", "Suspendre ou reprendre les nouveaux appels automatiques.", s.duty and not s.busy and not s.offer),
                row("Historique radio", "page", "Relire les dernieres transmissions du central et des unites.", s.duty, "transmissions"),
            }
        elseif category == "transmissions" then
            local list = {}
            for _,t in transmissions do table.insert(list,row(t.body,"read_transmission",t.body,true,t.body)) end
            if #list==0 then table.insert(list,row("Aucune transmission", "read_transmission", "Les messages recents apparaitront ici.", false)) end
            return list
        elseif category == "mdt" then -- lib/leonida_responder/radio/mdt.luau
            local tgt = V.radar ~= nil and V.radar.tgt or nil
            return {
                row("Verifier la plaque devant vous", "mdt_plate", if tgt ~= nil and tgt.plate ~= nil
                    then "Radar : " .. tostring(tgt.plate) .. ". Interroger le fichier sans l'arreter."
                    else "Le vehicule montre par le radar, sans l'arreter.", s.duty and tgt ~= nil),
                row("Historique du service", "page", "Plaques, identites et rapports de ce service.", s.duty, "mdt_log"),
                row("Avis de recherche", "page", "Suspects en fuite et leurs vehicules.", s.duty, "mdt_bolos",
                    if V.bolos ~= nil and #V.bolos > 0 then tostring(#V.bolos) else nil),
            }
        elseif category == "mdt_bolos" then
            return if V.bolo_rows ~= nil then V.bolo_rows(row, s.duty) else {}
        elseif category == "mdt_log" then
            return if V.mdt_rows ~= nil then V.mdt_rows(row, s.duty) else {}
        elseif category == "missions" then
            local list = {}
            for _, k in C.CALLOUTS do
                if V.call_allowed_on_duty(k) then
                    table.insert(list, row(k.title, "mission", k.brief, s.duty and not s.busy and not s.offer, k.id))
                end
            end
            return list
        elseif category == "codes" then
            return {
                row("Code 4 - scene securisee", "code", "Liberer les unites de renfort.", s.duty, "code4"),
                row("Demander mon statut", "code", "Interroger le central.", s.duty, "status"),
                row("10-8 - retour en service", "code", "Signaler que l'unite est disponible.", s.duty, "inservice"),
                row("10-4 - bien recu", "code", "Accuser reception.", s.duty, "copy"),
            }
        elseif category == "citizen" then
            return {
                row(s.interaction or "Interagir avec le citoyen", "stop", s.interaction_info or "Approchez-vous d'une personne ou faites ranger un vehicule.", s.duty),
                row("Donner un ordre", "page", "Visez d'abord un suspect pour choisir un ordre.", s.duty and s.threat, "orders"),
                row("Montrer l'insigne", "badge", "Arreter la personne devant vous ou celle que vous approchez.", s.duty and not s.in_car),
                row("Transport de detenus", "transport", "Demander la prise en charge d'un detenu.", s.duty and s.prisoners > 0),
                row("Parler a mon partenaire", "partner", "Gerer le collegue qui vous accompagne.", s.duty and s.partner),
                row("Renvoyer le partenaire", "dismiss", "Mettre fin a la patrouille en binome.", s.duty and s.partner),
            }
        elseif category == "orders" then
            local list = {}
            for i, command in C.COMMANDS or {} do
                table.insert(list, row(command.label, "command", "Donner cet ordre au suspect vise.", s.duty and s.threat and (not command.car or s.threat_car), i))
            end
            return list
        elseif category == "support" then
            return {
                row("Renfort de police", "unit", "Une unite vient vous assister.", s.duty, "assist"),
                row("Unites de poursuite (2)", "unit", "Mobiliser deux vehicules en poursuite.", s.duty and s.pursuit, "chase"),
                row("Securiser la voie", "unit", "Proteger un controle sur la route.", s.duty and s.secure, "lane"),
                row("Ambulance", "service", "Demander une assistance medicale.", s.duty, "ems"),
                row("Depanneuse", "service", "Faire enlever un vehicule.", s.duty, "tow"),
                row("Coroner", "service", "Faire enlever les corps sur place.", s.duty, "coroner"),
                row("Transport de detenus", "transport", "Demander un vehicule de transport.", s.duty and s.prisoners > 0),
                row("Renfort SWAT", "unit", "Une unite tactique NOOSE vient en renfort.", s.duty, "swat"),
                row("Soutien aerien", "air", "Demander un helicoptere pour suivre le suspect.", s.duty and s.pursuit),
                row("Barrage avec herses", "roadblock", "Installer un barrage sur la route du suspect.", s.duty and s.pursuit and V.roadblock==nil, "auto"),
                row("Poser une herse", "roadblock", "Deployer une herse devant vous, a pied.", s.duty and not s.in_car and V.roadblock==nil, "manual"),
                row("Retirer le barrage", "roadblock_clear", "Retirer les herses et les equipements du barrage.", s.duty and V.roadblock~=nil),
                row("Liberer les renforts", "dismiss_units", "Renvoyer les unites de police et le soutien aerien.", s.duty),
            }
        elseif category == "duty" then
            return {
                row(if s.duty then "Quitter le service" else "Prendre son service", "duty",
                    if s.duty then "Terminer la patrouille et consulter le bilan." else "Choisir patrouille classique ou SWAT au poste.",
                    s.duty or s.station),
                row("Vestiaire", "locker", "Uniformes, protection, munitions et soins.", s.duty and s.station),
                row("Armurerie", "armory", "Equiper et personnaliser les armes de service.", s.duty and s.station and not s.in_car),
                row("Garage de police", "garage", "Choisir un vehicule ou rejoindre le garage.", s.duty and not s.in_car),
                row("Lever une suspension", "suspension", "Autoriser la reprise de service au poste.", s.suspended),
            }
        elseif category == "vehicle" then
            return {
                row("Gyrophares", "lights", "Allumer ou eteindre les gyrophares.", s.duty and s.in_car),
                row("Sirene", "siren", "Activer ou couper la sirene.", s.duty and s.in_car),
                row("Mode lumineux", "pattern", "Changer le motif des gyrophares.", s.duty and s.in_car),
                row("Garage de police", "garage", "Rejoindre le garage ou choisir un vehicule.", s.duty and not s.in_car),
            }
        elseif category == "settings" then
            return {
                row("Raccourcis clavier", "page", "Modifier les touches directement en jeu.", true, "bindings"),
                row("Langue", "page", "Choisir la langue du mod.", true, "languages"),
                row("Clavier AZERTY", "preset", "Gyrophares A, mode lumineux Shift+A.", true, "azerty"),
                row("Clavier QWERTY", "preset", "Gyrophares Q, mode lumineux Shift+Q.", true, "qwerty"),
                row("Appels automatiques", "toggle", "Activer les appels du central.", true, "callouts", if s.callouts then "ON" else "OFF"),
                row("Voix du central", "toggle", "Activer les voix de la radio.", true, "voice", if V.voice_enabled then "ON" else "OFF"),
                row("Trafic radio", "toggle", "Ecouter les autres unites.", true, "chatter", if V.radio_chatter then "ON" else "OFF"),
                row("Interface de patrouille", "toggle", "Afficher le HUD.", true, "hud", if s.hud then "ON" else "OFF"),
                row("Priorite de passage", "toggle", "Les vehicules font place aux gyrophares.", true, "yield", if C.YIELD_ON then "ON" else "OFF"),
                row("Uniforme de service", "toggle", "Equiper automatiquement l'uniforme au debut du service.", true, "uniform", if V.uniform_enabled then "ON" else "OFF"),
                row("Generer les suspects", "toggle", "Creer des suspects pour les interventions.", true, "suspects", if C.SUSPECT_OWN then "ON" else "OFF"),
                row("Icones des commissariats", "toggle", "Afficher les reperes des postes.", true, "icons", if s.icons then "ON" else "OFF"),
                row("Filtrer les animaux", "toggle", "Empecher leur nouvelle apparition en service.", true, "animals", if V.animal_filter then "ON" else "OFF"),
                row("Voix des citoyens", "toggle", "Les personnes controlees repondent a voix haute (anglais).", true, "npc_voice", if V.npc_voice_enabled then "ON" else "OFF"),
                row("Gros plan sur le permis", "toggle", "Montrer le visage de la personne lors du controle des papiers.", true, "face_cam", if V.face_cam_enabled then "ON" else "OFF"),
                row("Diagnostic performances", "toggle", "Activer le journal facultatif au prochain lancement.", true, "performance", if s.performance then "ON" else "OFF"),
                row("Aide et commandes", "help", "Consulter toutes les commandes du mod.", true),
            }
        elseif category == "languages" then
            local list = {}
            if V.locale ~= nil then
                for _, language in V.locale.languages do
                    table.insert(list, row(language.name, "language", "Choisissez votre langue.", true, language.id,
                        if V.locale.current() == language.id then "ON" else nil))
                end
            end
            return list
        elseif category == "bindings" then
            local list = {}
            for _, b in binding_rows do
                local text = V.binding_text(b[1])
                table.insert(list, row(b[2], "bind", "Validez puis appuyez sur la nouvelle touche, avec les modificateurs souhaites.", true, b[1], text))
            end
            table.insert(list, row("Reinitialiser les touches", "reset", "Restaurer les raccourcis par defaut.", true))
            return list
        end
        return {}
    end

    local function ready(): boolean
        return UI() ~= nil and V.ui_ready == true and not V.panel_off and not V.hud_failed
    end

    local function can_open(): boolean
        return ready() and V.show == nil and V.bk == nil and V.panel == nil
            and not UI().busy() and not M.GameUI.is_menu_open()
    end

    local function select_index(p: any, n: number)
        if #p.rows == 0 then return end
        p.sel = math.clamp(n, 1, #p.rows)
    end

    local function refresh(p: any, state: any)
        p.state = state
        if p.dialog == nil then
            p.rows = rows_for(p.category, state)
            select_index(p, p.sel)
        end
    end

    local function change_page(p: any, category: string)
        if p.category == "root" then p.root_sel = p.sel end
        p.category = category
        M.log("radio: page " .. category)
        p.sel, p.notice, p.capture = if category == "root" then (p.root_sel or 1) else 1, nil, nil
        refresh(p, p.state)
    end

    local function press(p: any, dt: number): boolean
        p.t += dt
        if p.invalid or p.closing then return false end
        local I = UI().input
        if p.waiting then return true end
        if p.capture then
            if I.pressed("back") or vise.input.just_pressed("ESCAPE") then
                p.capture, p.notice = nil, "Modification annulee."
            else
                local captured = V.capture_binding()
                if captured ~= nil then
                    local ok, why = V.set_binding(p.capture, captured)
                    p.notice = why
                    if ok then
                        M.log("radio: binding saved " .. tostring(p.capture))
                        p.capture = nil
                        refresh(p, p.state)
                    end
                end
            end
            return true
        end
        local close = p.t > 0.10 and (V.bind_hit("radio")
                or (vise.input.pad_is_down("LB") and vise.input.pad_just_pressed("DPAD_DOWN")))
        if close then
            return false
        elseif I.pressed("back") or vise.input.just_pressed("ESCAPE") then
            if p.dialog ~= nil then
                pending = { panel = p, cancel = true }
                p.waiting = true
                return true
            elseif p.category ~= "root" then
                change_page(p, parents[p.category] or "root")
                return true
            end
            return false
        elseif I.pressed("up") then
            if #p.rows > 0 then p.sel = (p.sel - 2) % #p.rows + 1 end
            p.notice = nil
        elseif I.pressed("down") then
            if #p.rows > 0 then p.sel = p.sel % #p.rows + 1 end
            p.notice = nil
        elseif I.pressed("accept") then
            local r = p.rows[p.sel]
            if r == nil then return true end
            if not r.enabled then
                p.notice = "Indisponible dans cette situation."
            elseif r.id == "page" then
                change_page(p, r.value)
            elseif r.id == "bind" then
                M.log("radio: remap " .. tostring(r.value))
                p.capture, p.notice = r.value, "Appuyez sur une nouvelle touche. Echap pour annuler."
            else
                local handoff = r.id == "locker" or r.id == "armory" or r.id == "garage"
                    or r.id == "help" or (r.id == "duty" and p.state.duty)
                pending = { panel = p, row = r, index = p.sel, handoff = handoff }
                p.waiting, p.notice = true, nil
                if handoff then
                    p.closing = true
                    return false
                end
            end
        end
        return true
    end

    -- The radio uses a compact layout. Latin text is drawn as complete text
    -- runs in the overlay, avoiding the expensive per-glyph image path.
    local function translated(value: string): string
        return if V.locale ~= nil then V.locale.text(value) else value
    end

    local function short(value: string, limit: number): string
        if V.locale == nil then
            return if #value > limit then string.sub(value, 1, limit - 3) .. "..." else value
        end
        local chars = V.locale.characters(value)
        local width = 0
        for _, ch in chars do width += ch[3] end
        if width <= limit then return value end
        local result = {}
        width = 0
        for _, ch in chars do
            if width + ch[3] > limit - 3 then break end
            width += ch[3]
            table.insert(result, ch[1])
        end
        return table.concat(result) .. "..."
    end

    local function layout(p: any): any
        local language = if V.locale ~= nil then V.locale.current() else "en"
        local old = p.display
        if old ~= nil and old.rows == p.rows and old.sel == p.sel and old.notice == p.notice
            and old.language == language and old.capture == p.capture and old.offer == p.state.offer then
            return old
        end
        local count = #p.rows
        local first = math.clamp(p.sel - 4, 1, math.max(1, count - 4))
        local visible = {}
        for index = first, math.min(count, first + 4) do
            local item = p.rows[index]
            local badge = item.badge or (if item.id == "page" then ">" elseif not item.enabled then "-" else "")
            table.insert(visible, {
                label = short(translated(item.label), if badge ~= "" then 27 else 33),
                badge = short(translated(badge), 9),
                enabled = item.enabled, selected = index == p.sel,
            })
        end
        local chosen = p.rows[p.sel]
        local detail = p.notice or (if chosen ~= nil then chosen.description else "Aucune action disponible.")
        if p.capture then detail = "Appuyez sur une nouvelle touche. Echap pour annuler." end
        local detail_lines = if V.locale ~= nil then V.locale.wrap(translated(detail), 36) else { translated(detail) }
        p.display = {
            rows = p.rows, sel = p.sel, notice = p.notice, language = language, capture = p.capture, offer = p.state.offer,
            entries = visible, detail = detail_lines,
            title = short(translated(p.title or categories[p.category] or "RADIO DE SERVICE"), 33),
            status = translated(if p.state.duty then (if p.state.swat then "NOOSE / SWAT" else "EN SERVICE") else "HORS SERVICE"),
            page = string.format("%02d / %02d", p.sel, count),
        }
        return p.display
    end

    local function render(p: any, box: any, text: any, native: boolean)
        local data = layout(p)
        box(0, 0, 364, 506, palette.body)
        box(6, 6, 352, 494, palette.rim)
        box(11, 11, 342, 484, palette.body)
        box(26, -24, 16, 29, palette.rim)
        box(304, -12, 30, 17, palette.rim)
        text("LEONIDA FIRST RESPONDER", 23, 24, 17, palette.white)
        box(19, 53, 326, 350, palette.screen)
        text(data.status, 29, 65, 14, if p.state.duty then palette.green else palette.dim)
        if p.state.offer then text(translated("APPEL"), 271, 65, 14, palette.amber) end
        text(data.title, 29, 89, 17, palette.white, 305)
        box(29, 114, 306, 1, palette.rim)
        for i, item in data.entries do
            local ry = 124 + (i - 1) * 40
            box(29, ry, 306, 35, if item.selected then palette.focus else palette.row)
            if item.selected then box(29, ry + 4, 3, 27, palette.cyan) end
            text(item.label, 38, ry + 10, 15, if item.enabled then palette.white else palette.dim, if item.badge ~= "" then 224 else 290)
            if item.badge ~= "" then text(item.badge, 272, ry + 11, 12, palette.muted, 61) end
        end
        text(data.page, 270, 327, 12, palette.muted, 63)
        box(29, 347, 306, 1, palette.rim)
        for i = 1, math.min(#data.detail, if native then 1 else 2) do
            text(data.detail[i], 32, 357 + (i - 1) * 18, 12, if p.notice ~= nil then palette.amber else palette.muted, 298)
        end
        box(19, 418, 155, 40, palette.row)
        box(190, 418, 155, 40, palette.row)
        text(translated(if V.pad then "B  RETOUR" else "ECHAP / RETOUR"), 29, 431, 14, palette.muted, 136)
        text(translated(if V.pad then "A  VALIDER" else "ENTREE  VALIDER"), 200, 431, 14, palette.white, 136)
        for i = 1, 3 do box(111, 474 + (i - 1) * 6, 142, 3, palette.rim) end
    end

    local function native_radio(): boolean
        -- The game's text atlas is required for the Chinese language. Other
        -- languages use VISE's inexpensive Latin text overlay.
        return V.locale ~= nil and V.locale.current() == "zh-CN"
    end

    local function paint_radio(p: any, detailed: boolean)
        local d = UI().draw
        do
            local scale = math.min(d.height() / 1080, d.width() / 900, 1)
            local x, y = d.width() - 364 * scale - 24 * scale, math.max(36, (d.height() - 506 * scale) / 2 - 35 * scale)
            local function box(rx, ry, rw, rh, color) d.rect(x + rx * scale, y + ry * scale, rw * scale, rh * scale, color) end
            local function text(value, rx, ry, size, color, max_width)
                if d.count == nil or d.count() < 334 then
                    V.put(value, x + rx * scale, y + ry * scale, size * scale, "condensed", color, nil, if max_width then max_width * scale else nil)
                end
            end
            render(p, box, text, not detailed)
        end
    end

    local function paint(p: any, is_top: boolean)
        if not is_top then return end
        local d = UI().draw
        -- Notifications and documents continue to use their existing game HUD.
        if V.draw_radio_toast ~= nil then V.draw_radio_toast(p.toast) end
        if V.own_ui_ready ~= nil and V.own_ui_ready() then
            V.record(paint_radio, p, true)
        elseif native_radio() then
            paint_radio(p, false)
        end
        -- Keep the original document card separate from the radio. A long result
        -- has priority; the card can appear as soon as the sprite budget permits.
        if p.dialog ~= nil and V.card ~= nil and V.draw_doc ~= nil and (d.count == nil or d.count() < 120) then
            V.draw_doc(30, 120)
        end
    end

    local function store_response(p: any, t: any)
        p.response = { title = t.title, text = t.body or table.concat(t.lines, " "), lines = t.lines }
        p.toast = t
    end

    function V.radio_message(t: any)
        if t.body~=nil and (t.title=="RADIO" or t.title=="DISPATCH" or t.title=="CENTRAL" or t.title=="PURSUIT") then
            table.insert(transmissions,1,{title=t.title,body=t.body})
            if #transmissions>15 then table.remove(transmissions) end
        end
        if active ~= nil and V.panel == active and (processing_dialog or active.dialog == nil) then
            if t.prompt == nil then store_response(active, t) end
        end
    end

    function V.radio_draw_panel(w: number, h: number): boolean
        local p = active
        if p == nil or V.panel ~= p then return false end
        if native_radio() or (V.own_ui_ready ~= nil and V.own_ui_ready()) then return true end
        local scale = math.clamp(math.min(h / 1080, w / 1500), 0.8, 1.15)
        local x, y = w - 388 * scale, math.max(32, (h - 506 * scale) / 2 - 35 * scale)
        local ui = M.overlay or vise.ui
        local function box(rx, ry, rw, rh, c)
            ui.draw_rect(x + rx * scale, y + ry * scale, rw * scale, rh * scale, c[1] / 255, c[2] / 255, c[3] / 255, c[4], 3)
        end
        local function text(value, rx, ry, _size, c, _max_width)
            -- VISE's default Latin font renders one text run, not one image per character.
            ui.draw_text(x + rx * scale, y + ry * scale, value, c[1] / 255, c[2] / 255, c[3] / 255, c[4])
        end
        render(p, box, text, false)
        return true
    end

    local function open(p: any, state: any): boolean
        p.id, p.state, p.sel, p.step, p.paint = "radio", state, p.sel or 1, press, paint
        if p.rows == nil then refresh(p, state) end
        if V.panel_open(p) then
            active = p
            return true
        end
        return false
    end

    function V.open_radio(category: string?): boolean
        if active ~= nil and V.panel == active then
            if category ~= nil and active.dialog == nil then change_page(active, category) end
            return true
        end
        if not can_open() then return false end
        local state = M.context()
        local page = category or "root"
        local sel = if page == "root" and not state.duty then 4 else 1
        return open({ category = page, sel = sel }, state)
    end

    function V.radio_may_open_dialog(): boolean
        return active ~= nil and V.panel == active and (transition_allowed or expected_dialog)
    end

    function V.radio_dialog(title: string, entries: { any }, opts: any): (boolean, string?)
        local reuse = V.radio_may_open_dialog()
        if not reuse and not can_open() then
            if active ~= nil or V.panel ~= nil or (UI() ~= nil and UI().busy()) then return false, "radio occupee" end
            return M.GameUI.menu(entries, opts)
        end
        local list = {}
        for i, entry in entries do
            local label = if type(entry) == "table" then entry.text else entry
            local enabled = type(entry) ~= "table" or entry.enabled ~= false
            table.insert(list, row(tostring(label), "dialog", if enabled then "Selectionnez pour executer cette action." else "Action momentanement indisponible.", enabled, i))
        end
        if reuse then
            local p = active
            p.dialog_selections = p.dialog_selections or {}
            if p.title ~= nil then p.dialog_selections[p.title] = p.sel end
            p.category, p.title, p.rows, p.dialog = opts.return_to or "citizen", title, list, opts
            p.sel, p.notice = math.clamp(p.dialog_selections[title] or 1, 1, math.max(1, #list)), nil
            M.log("radio: dialogue " .. title)
            return true, nil
        end
        local p = { category = opts.return_to or "citizen", title = title, rows = list, dialog = opts,
            dialog_selections = {}, sel = 1 }
        if open(p, M.context()) then return true, nil end
        return M.GameUI.menu(entries, opts)
    end

    function V.radio_active(): boolean
        return active ~= nil or pending ~= nil
    end

    -- Y is a contextual shortcut to the same action as the Citizen page.
    -- Outside a nearby interaction it leaves the game's Y input untouched.
    function V.radio_quick_talk(me: string, stopped: any, scene_near: any, cop_near: any): boolean
        if M.vehicle_of(me) ~= nil or V.talk_open or V.cop_menu_open then return false end
        local near = false
        if stopped ~= nil and stopped.stage == "stopped" then
            local driver_distance = if M.valid(stopped.driver) then M.distance(me, stopped.driver) else 999
            local car_distance = if M.valid(stopped.vehicle) then M.distance(me, stopped.vehicle) else 999
            near = math.min(driver_distance, car_distance) <= C.TALK_KEY_M
        else
            near = scene_near ~= nil or (cop_near ~= nil and M.valid(cop_near))
        end
        if near then
            M.action("stop", nil, me)
            return true
        end
        return false
    end

    function V.radio_shortcuts(): boolean
        return active ~= nil and V.panel == active and not active.capture and not active.waiting and not active.closing
    end

    function V.radio_holds_target(): boolean
        return active ~= nil and active.t < 14 and (active.category == "root" or active.category == "citizen" or active.category == "orders")
    end

    local function return_from_dialog(p: any)
        local category = p.dialog.return_to or "citizen"
        p.dialog, p.title, p.dialog_selections = nil, nil, {}
        V.talk_open, V.cop_menu_open, V.duty_menu_open = false, false, false
        change_page(p, category)
    end

    function V.close_radio_dialog()
        if active ~= nil and active.dialog ~= nil then
            if pending ~= nil and pending.panel == active then pending = nil end
            return_from_dialog(active)
        end
    end

    local function valid_dialog(opts: any): boolean
        return opts.valid == nil or opts.valid()
    end

    local function run_dialog(p: any, job: any)
        local opts = p.dialog
        if not valid_dialog(opts) then
            return_from_dialog(p)
            return
        end
        local before = if M.latest_message ~= nil then M.latest_message() else nil
        processing_dialog = true
        local callback = if job.cancel then opts.on_cancel else opts.on_select
        local ok, err = true, nil
        if callback ~= nil then ok, err = pcall(callback, job.index) end
        processing_dialog = false
        local after = if M.latest_message ~= nil then M.latest_message() else nil
        if after ~= nil and after ~= before then store_response(p, after) end
        local next_menu = V.menu_next
        V.menu_next = nil
        if not ok then
            M.log("radio interaction: " .. tostring(err))
            if p.dialog ~= nil then return_from_dialog(p) end
            p.notice = "Interaction impossible."
            return
        end
        if p.dialog ~= opts then return end
        if not valid_dialog(opts) then return_from_dialog(p); return end
        if not job.cancel and next_menu == nil then next_menu = opts.reopen end
        if next_menu ~= nil then
            transition_allowed = true
            local reopened, why = pcall(next_menu)
            transition_allowed = false
            if not reopened then M.log("radio dialogue: " .. tostring(why)) end
            if p.dialog ~= opts then return end
        end
        return_from_dialog(p)
    end

    -- Execute the queued action once, on the gameplay tick rather than the UI callback.
    function V.radio_tick(me: string, dt: number)
        expected_dialog = false
        local p = active
        if p == nil then return end
        local job = pending
        pending = nil
        if not M.available(me) then
            if V.panel == p and UI() ~= nil then pcall(UI().unfocus, p) end
            if p.dialog ~= nil then return_from_dialog(p) end
            active = nil
            return
        end
        if V.panel ~= p and (job == nil or not job.handoff) then
            if p.dialog ~= nil then return_from_dialog(p) end
            active = nil
            return
        end
        if job ~= nil and job.panel == p then
            p.waiting = false
            if p.dialog ~= nil then
                run_dialog(p, job)
            elseif job.row ~= nil then
                local r, state = job.row, M.context()
                local valid_row = false
                for _, candidate in rows_for(p.category, state) do
                    if candidate.id == r.id and candidate.value == r.value and candidate.enabled then
                        valid_row = true
                        break
                    end
                end
                if job.handoff then active = nil end
                if valid_row then
                    expected_dialog = r.id == "stop" or r.id == "partner" or (r.id == "duty" and not state.duty)
                    if expected_dialog then
                        p.response, p.toast, p.dialog_selections = nil, nil, {}
                    end
                    local ok, note = pcall(M.action, r.id, r.value, me)
                    if not ok then M.log("radio action: " .. tostring(note)) end
                    if V.panel == p then
                        p.notice = if ok then note else "Operation impossible."
                        refresh(p, M.context())
                    end
                elseif V.panel == p then
                    p.notice = "Indisponible dans cette situation."
                    refresh(p, state)
                end
            end
        elseif p.dialog ~= nil and not valid_dialog(p.dialog) then
            return_from_dialog(p)
        end
        if active == p then
            p.refresh_t = (p.refresh_t or 0) + dt
            if p.refresh_t >= 0.5 then
                p.refresh_t = 0
                refresh(p, M.context())
            end
        end
    end
end
