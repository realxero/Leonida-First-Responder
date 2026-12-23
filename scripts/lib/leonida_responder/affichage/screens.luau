-- Leonida First Responder: full panels in the style of the patrol computer (design C, 2026-12-12): locker room, weapon store,
-- shift report. They take the UI kit's focus, so the game ignores the buttons while one is open (the character does
-- not walk or shoot). The panels only show and pick: a pick goes to the same code as the old list menus
-- (V.locker_pick / V.store_pick). Without the kit, or after an error here, the old list menus and the text notice
-- come back.
-- Part of leonida_responder.luau; the main script calls the returned function once with the helpers it needs.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log = M.log
    local toasts = M.toasts

    C.REPORT_OPEN_S = 30 -- the shift report closes by itself after this long
    C.REPORT_DRIVE_S = 12 -- at the wheel it is only shown, the controls stay with the player

    V.panel = nil -- the open panel (has the controls)
    V.panel_off = false -- true after an error: old menus from now on
    local WHITE = { 255, 255, 255, 1 }

    local function ready(): boolean
        return V.UI ~= nil and V.ui_ready == true and not V.panel_off and not V.hud_failed
    end

    local function input(): any
        return V.UI.input
    end

    -- Wraps a panel's update and draw: an error closes it and switches the panels off (never leave the player locked).
    local function open(p: any): boolean
        local function guard(name: string, fn: any): any
            return function(self: any, a: any)
                if self.dead then
                    return false
                end
                local ok, res = pcall(fn, self, a)
                if not ok then
                    self.dead = true
                    V.panel_off = true
                    pcall(function()
                        V.UI.draw.set_alpha(1)
                        V.UI.draw.clip(nil)
                    end)
                    log("panel " .. p.id .. " failed (" .. name .. "), old menus from now on: " .. tostring(res))
                    return false
                end
                return res
            end
        end
        p.update, p.draw = guard("update", p.step), guard("draw", p.paint)
        p._closed = function(self: any)
            for _, t in toasts do
                if t.panel == self then
                    t.expires = 0 -- read in the panel already
                end
            end
            if V.panel == self then
                V.panel = nil
            end
        end
        p.t = 0.0
        p.born = M.clock_s()
        local old = V.panel
        local ok, err = pcall(V.UI.focus, p)
        if not ok then
            V.panel_off = true
            log("panel " .. p.id .. " did not open: " .. tostring(err))
            return false
        end
        V.panel = p
        if old ~= nil then
            pcall(V.UI.unfocus, old)
        end
        log("panel: " .. p.id .. " open")
        return true
    end

    -- ---------------------------------------------------------------------
    -- Locker room and weapon store: a full-height panel on the left
    -- ---------------------------------------------------------------------
    local function store_item(p: any): (any, string?)
        local item = p.rows[p.sel]
        return item, if p.id == "store" then V.loadout_lock(item, p.rank) else nil
    end

    local function list_step(p: any, dt: number): boolean
        p.t += dt
        if p.leave or not M.on_duty() then
            return false
        end
        local I = input()
        local n = #p.rows
        V.block_controls() -- locker panels: no walking, shooting, weapon wheel
        if p.id == "store" then
            if not p.rows[p.sel].swat_kit then V.closeup(p.rows[p.sel].id) end
        end
        if I.pressed("up") or (p.id == "store" and I.pressed("left")) then
            p.sel = if p.sel > 1 then p.sel - 1 else n
            p.said = nil
        elseif I.pressed("down") or (p.id == "store" and I.pressed("right")) then
            p.sel = if p.sel < n then p.sel + 1 else 1
            p.said = nil
        elseif p.id == "shop" and (I.pressed("left") or I.pressed("right")) then
            V.shop_pick = { row = p.rows[p.sel], dir = if I.pressed("left") then -1 else 1 }
            p.said = nil
        elseif p.id == "store" and I.pressed("alt") then
            if not p.rows[p.sel].swat_kit and V.open_modify ~= nil and V.open_modify(p.rows[p.sel], p.sel, p.rank) then
                return true -- the modify panel took this one's place
            end
        elseif I.pressed("back") then
            if p.id ~= "locker" then
                V.open_panel("locker", 0)
                return true -- the locker took this one's place
            end
            return false
        elseif I.pressed("accept") then
            local item, locked = store_item(p)
            if p.id == "store" and item.swat_kit then
                V.store_pick = p.sel
                return false -- close the preview so the kit can be issued immediately
            end
            if p.id == "shop" then
                V.shop_pick = { row = item, dir = 1 }
                return true
            end
            local owned = p.id == "store" and V.armory.owned[item.id]
            locked = locked and not owned
            if locked or (not owned and item.price ~= nil and V.pay < item.price) then
                p.shake = M.clock_s()
            end
            if p.id == "store" then
                V.store_pick = p.sel
                p.said = nil
                return true
            end
            V.locker_pick = p.sel
            -- the store opens on top of this panel; everything else that leads away closes it
            return item.id == "weapons" or item.id == "controls" or item.id == "uniform" or not item.closes
        end
        -- what the shop code answered (it uses the normal messages)
        local t = toasts[1]
        if t ~= nil and (t.born or 0) >= p.born and t ~= p.said_t
            and (t.title == "VESTIAIRE" or t.title == "ARMURERIE" or t.title == "GARAGE" or t.title == "UNIFORME") then
            t.panel = p
            p.said_t, p.said = t, table.concat(t.lines, " ")
        end
        return true
    end

    local function list_paint(p: any, is_top: boolean)
        if not is_top then
            return
        end
        local Draw = V.UI.draw
        local W, H = 560, Draw.height()
        local a = math.clamp(p.t / 0.14, 0, 1)
        Draw.set_alpha(a)
        local x = (a - 1) * 24
        Draw.rect(x, 0, W, H, C.UI_PANEL)
        Draw.rect(x, 0, W, 4, C.UI_BLUE)
        local ix = x + 56
        V.put(p.title, ix + V.put_star(ix, 72, 34), 76, 26, "condensed")
        V.put(p.sub, ix, 130, 15, "plain", C.UI_SOFT, nil, 448)
        local ry = 184
        local step = math.min(60, 600 // #p.rows) -- the text below has to fit
        for i, item in p.rows do
            local on = i == p.sel
            local y = ry + (i - 1) * step
            local ink = if on then C.UI_INK else WHITE
            if on then
                Draw.round_rect(x + 36, y, 488, step - 6, 7, C.G_P) -- focus row: pink, dark ink
            else
                Draw.round_rect(x + 36, y, 488, step - 6, 7, C.G_S)
            end
            local right: string? = nil
            local rcol = if on then C.UI_INK else C.UI_SOFT
            if item.price ~= nil then
                right = V.money(item.price)
                if V.pay < item.price then
                    rcol = if on then C.UI_RED else C.UI_HOT
                end
            end
            if p.id == "shop" then
                right = V.piece_label(item.id)
            end
            local ty = y + (step - 24) // 2
            V.put(item.text, x + 56, ty, 18, "condensed", ink)
            if right ~= nil then
                V.put(right, x + 504, ty, 18, "condensed", rcol, "right")
            elseif item.closes then
                Draw.shape("chevron_right", x + 486, ty - 1, 20, 20, ink)
            end
        end
        local y = ry + #p.rows * step + 22
        local item = p.rows[p.sel]
        local text = p.said or item.info
        Draw.text(text, ix, y, { size = V.cap(15, "plain"), capline = true, wrap = 448, line_gap = 4,
            color = if p.said ~= nil then WHITE else C.UI_SOFT })
        Draw.rect(ix, 866, 448, 2, C.UI_LINE)
        V.put("PAIEMENT DES DROITS", ix, 892, 14, "condensed", C.UI_DIM)
        local short = p.shake ~= nil and M.clock_s() - p.shake < 0.8
        V.put(V.money(V.pay), ix, 920, 32, "condensed", if short then C.UI_HOT else WHITE)
        local pw = V.draw_prompt({ key = "ui_ok", label = if p.id == "shop" then (if item.id == "reapply" then "Equiper" else "Suivant") elseif item.price ~= nil then "Acheter" else "Selectionnez" }, ix, 992, 30)
        V.draw_prompt({ key = "ui_back", label = if p.id == "locker" then "Partir" else "Retour" }, ix + pw + 34, 992, 30)
        Draw.set_alpha(1)
    end

    -- ---------------------------------------------------------------------
    -- Weapon store: full screen, design "Weapon-Store-v2" (ChatGPT, 2560 x 1440). The kit draws on 1920 x 1080, so
    -- every number of the design goes through at() (x 0.75, centred on wider screens). The silhouettes and state
    -- icons are our own PNGs, drawn in on_hud like the backup menu's pictures.
    -- ---------------------------------------------------------------------
    local CARD_W, PITCH = 227, 241 -- seven cards in the design's row
    local SLOTS = {
        { id = "side", text = "ARME DE FACE", x = 90, w = CARD_W },
        { id = "taser", text = "TASER", x = 90 + PITCH, w = CARD_W },
        { id = "long", text = "ARME LONGUE", x = 90 + 2 * PITCH, w = CARD_W + 2 * PITCH },
        { id = "melee", text = "MELEE", x = 90 + 5 * PITCH, w = CARD_W + PITCH },
    }
    -- width of the big picture's 2:1 file, design px (the shotgun has its own coloured drawing)
    local BIG_W = { pistol = 1200, smg = 1440, rifle = 1440, baton = 1320, knife = 1320 }

    local function at(x: number, y: number): (number, number)
        return (V.UI.draw.width() - 1920) / 2 + x * 0.75, y * 0.75
    end

    local function box(x: number, y: number, w: number, h: number, c: any, r: number?)
        local Draw = V.UI.draw
        local bx, by = at(x, y)
        if r == nil then
            Draw.rect(bx, by, w * 0.75, h * 0.75, c)
        else
            Draw.round_rect(bx, by, w * 0.75, h * 0.75, r * 0.75, c)
        end
    end

    -- y = top of the capitals, cap = their height, both in design px
    local function write(text: string, x: number, y: number, cap: number, c: any, align: string?, face: string?)
        local wx, wy = at(x, y)
        V.put(text, wx, wy, cap * 0.75, face or "condensed", c, align)
    end

    -- "locked", "price", "poor", "owned", "equipped"
    local function card_state(p: any, w: any): string
        if w.swat_kit then return "swat" end
        if V.duty_mode == "swat" and (w.id == "rifle" or w.id == "pistol") then return "equipped" end
        if V.armory.owned[w.id] then
            return if V.armory.carry[w.slot] == w.id then "equipped" else "owned"
        end
        return if p.rank < w.rank then "locked" elseif V.pay < w.price then "poor" else "price"
    end

    local function store_pictures(p: any)
        local Draw = V.UI.draw
        local function image(name: string, x: number, y: number, w: number, h: number, c: any)
            local ix, iy = at(x, y)
            V.picture("leonida_responder/weapons/" .. name .. ".png", ix, iy, w * 0.75, h * 0.75, { c[1], c[2], c[3], 1 })
        end
        local item = p.rows[p.sel]
        if V.closeup_live then -- the real one is behind the window
        elseif item.id == "taser" then -- no picture of it yet: the bolt stands in
            image("bolt", 1280 - 150, 578 - 150, 300, 300, C.G_C)
        elseif item.id == "shotgun" then
            image("shotgun_big", 505, 455, 1550, 245, WHITE)
        else
            local w = BIG_W[item.id]
            image(item.id, 1280 - w / 2, 578 - w / 4, w, w / 2, C.G_W)
        end
        for i, w in p.rows do
            local on = i == p.sel
            local st = card_state(p, w)
            local x = 90 + PITCH * (i - 1)
            local tint = if on then C.G_INK elseif st == "locked" then C.G_M else C.G_W
            if w.id == "taser" then
                image("bolt", x + CARD_W / 2 - 40, 1036, 80, 80, tint)
            else
                image(w.id, x + CARD_W / 2 - 120, 1017, 240, 120, tint)
            end
            if st == "locked" or st == "poor" then
                image(if st == "locked" then "lock" else "warn", x + 20, 1173, 36, 36, if on then C.G_INK else C.G_H)
            end
        end
    end

    local function store_paint(p: any, is_top: boolean)
        if not is_top then
            return
        end
        local Draw = V.UI.draw
        Draw.set_alpha(math.clamp(p.t / 0.14, 0, 1))
        if V.closeup_live then -- a window between header and name: the weapon in the hand shows through
            local _, top = at(0, 228)
            local _, bottom = at(0, 815)
            Draw.rect(0, 0, Draw.width(), top, C.G_D)
            Draw.rect(0, bottom, Draw.width(), Draw.height() - bottom, C.G_D)
        else
            Draw.rect(0, 0, Draw.width(), Draw.height(), C.G_D)
        end
        local item = p.rows[p.sel]
        local state = card_state(p, item)

        box(90, 84, 9, 124, C.G_C)
        write("ARMURERIE", 127, 88, 54, C.G_W)
        write("GRADE " .. tostring(p.rank), 128, 174, 32, C.G_C)
        local short = p.shake ~= nil and M.clock_s() - p.shake < 0.8
        write("PAIEMENT DES DROITS", 2470, 77, 28, C.G_M, "right")
        write(V.money(V.pay), 2470, 128, 62, if short then C.G_H else C.G_C, "right")

        write(string.upper(item.text), 90, 840, 55, C.G_W)
        write(string.format("%02d / %02d", p.sel, #p.rows), 1770, 866, 28, C.G_M, "right")
        for _, sl in SLOTS do
            local on = sl.id == item.slot
            write(sl.text, sl.x, 958, 25, if on then C.G_C else C.G_M)
            box(sl.x, 1000, sl.w, 3, if on then C.G_C else C.G_T)
        end

        for i, w in p.rows do
            local on = i == p.sel
            local st = card_state(p, w)
            local x = 90 + PITCH * (i - 1)
            box(x, 1022, CARD_W, 204, if on then C.G_P else C.G_S, 14)
            local ink = if on then C.G_INK elseif st == "locked" then C.G_M else C.G_W
            write(w.text, x + CARD_W / 2, 1131, 21, ink, "center")
            local icon = st == "locked" or st == "poor"
            local text = if st == "swat" then "GRATUIT" elseif st == "equipped" then "EQUIPE" elseif st == "owned" then "PROPRIETE"
                elseif st == "locked" then "RANG " .. tostring(w.rank) else V.money(w.price)
            local col = if on then C.G_INK elseif icon then C.G_H elseif st == "equipped" then C.G_C
                elseif st == "owned" then C.G_M else C.G_W
            write(text, x + CARD_W / 2 + (if icon then 14 else 0), 1180, 21, col, "center")
        end

        box(1830, 932, 640, 294, C.G_S, 18)
        local slot_text = ""
        for _, sl in SLOTS do
            if sl.id == item.slot then
                slot_text = sl.text
            end
        end
        write(slot_text, 1872, 980, 26, C.G_C)
        write(V.money(item.price), 2428, 969, 42, C.G_W, "right")
        box(1872, 1048, 556, 2, C.G_T)
        local text = p.said
        if text == nil then
            text = if state == "locked" then item.info .. " Vous avez besoin d'un rang " .. tostring(item.rank) .. "."
                else item.info
        end
        local tx, ty = at(1872, 1092)
        Draw.text(text, tx, ty, { size = V.cap(21, "plain"), capline = true, wrap = 417, line_gap = 6, color = C.G_W })

        box(90, 1276, 2380, 2, C.G_T)
        local label = if state == "swat" then "Equiper le kit" elseif state == "equipped" then "Ranger" elseif state == "owned" then "Equiper" else "Acheter"
        local back = { key = "ui_back", label = "Retour" }
        local rx, ry = at(2420, 1316)
        local bx = rx - V.draw_prompt(back, 0, ry - 16, 32, true)
        V.draw_prompt(back, bx, ry - 16, 32)
        if state ~= "locked" and state ~= "poor" then
            local accept = { key = "ui_ok", label = label }
            bx -= 40 + V.draw_prompt(accept, 0, ry - 16, 32, true)
            V.draw_prompt(accept, bx, ry - 16, 32)
        end
        if state == "owned" or state == "equipped" then
            if not V.mods_off and C.WEAPON_MODS ~= nil and C.WEAPON_MODS[item.id] ~= nil then
                local modify = { key = "ui_alt", label = "Modifier" }
                V.draw_prompt(modify, bx - 40 - V.draw_prompt(modify, 0, ry - 16, 32, true), ry - 16, 32)
            end
        end
        store_pictures(p)
        Draw.set_alpha(1)
    end



    -- for lib/leonida_responder/carriere/modify.luau: the same guarded panel and the design's coordinates
    V.panel_open, V.store_at, V.store_box, V.store_write = open, at, box, write

    local function store_recorded(p: any, is_top: boolean)
        V.record(store_paint, p, is_top)
    end

    -- which = "locker" or "store"; false when the old list menu has to do it
    function V.open_panel(which: string, rank: number): boolean
        if not ready() or (V.panel == nil and V.UI.busy()) then
            return false
        end
        local rows = if which == "store" then (if V.armory_rows ~= nil then V.armory_rows() else C.ARMORY) elseif which == "shop" then (if V.uniform_rows ~= nil then V.uniform_rows() else C.SHOP) else (if V.locker_rows ~= nil then V.locker_rows() else C.LOCKER)
        local sel = 1
        if which == "store" and V.duty_mode == "swat" then
            for i, item in rows do if item.swat_kit then sel = i; break end end
        end
        if which == "locker" and V.panel ~= nil then -- back from the store or the controls
            local from = if V.panel.id == "controls" then "controls" elseif V.panel.id == "shop" then "uniform" else "weapons"
            for i, item in rows do
                if item.id == from then
                    sel = i
                end
            end
        end
        return open({
            id = which, rows = rows, sel = sel, rank = rank, step = list_step, paint = if which == "store" then store_recorded else list_paint,
            title = if which == "store" then "ARMURERIE" elseif which == "shop" then "UNIFORME" else "VESTIAIRE",
            sub = if which == "store" then "Votre grade : " .. C.RANKS[rank].name elseif which == "shop" then (if V.duty_mode == "swat" then "Tenues tactiques NOOSE." else "Uniformes de police.") else "Equipez-vous avant de partir.",
        })
    end

    -- ---------------------------------------------------------------------
    -- Controls: every button of the mod, for the device in use
    -- ---------------------------------------------------------------------
    C.CONTROL_ROWS = {
        { "RADIO DE SERVICE" },
        { "Ouvrir la radio", "radio" },
        { "EN SERVICE" },
        { "Entrer en/hors service", "duty" }, { "Accepter un appel", "accept" }, { "Refuser un appel", "decline" }, { "Arretez-vous, parlez", "stop" },
        { "Terminer l'intervention ou le controle", "finish" }, { "Levez les mains (visez d'abord)", "command" },
        { "Transport de prisonniers", "transport" }, { "Appel de secours", "backup" },
        { "DANS LA VOITURE" },
        { "Lumieres", "lights" }, { "Lumieres et sirene", "siren" },
        { "AFFICHAGE" },
        { "Afficher ou masquer le HUD", "hud" },
    }

    function V.open_controls(): boolean
        if not ready() or (V.panel == nil and V.UI.busy()) then
            return false
        end
        local from = V.panel ~= nil and V.panel.id == "locker"
        return open({
            id = "controls",
            step = function(p: any, dt: number): boolean
                p.t += dt
                if from then
                    V.block_controls()
                end
                if input().pressed("back") then
                    if from and M.on_duty() then
                        V.open_panel("locker", 0)
                        return true -- the locker took this one's place
                    end
                    return false
                end
                return true
            end,
            paint = function(p: any, is_top: boolean)
                if not is_top then
                    return
                end
                local Draw = V.UI.draw
                local a = math.clamp(p.t / 0.14, 0, 1)
                Draw.set_alpha(a)
                local x = (a - 1) * 24
                Draw.rect(x, 0, 560, Draw.height(), C.UI_PANEL)
                Draw.rect(x, 0, 560, 4, C.UI_BLUE)
                local ix = x + 56
                V.put("COMMANDES", ix + V.put_star(ix, 72, 34), 76, 26, "condensed")
                local y = 136
                for _, row in C.CONTROL_ROWS do
                    if row[2] == nil then
                        y += 22
                        V.put(row[1], ix, y, 13, "condensed", C.UI_DIM)
                        y += 30
                    else
                        Draw.round_rect(x + 36, y, 488, 44, 7, C.G_S)
                        V.put(row[1], ix, y + 15, 14, "plain")
                        local w = V.draw_prompt({ key = row[2], label = "" }, 0, 0, 28, true) - 28 * 0.4
                        V.draw_prompt({ key = row[2], label = "" }, x + 504 - w, y + 8, 28)
                        y += 49
                    end
                end
                V.draw_prompt({ key = "ui_back", label = "Retour" }, ix, 992, 30)
                Draw.set_alpha(1)
            end,
        })
    end

    -- ---------------------------------------------------------------------
    -- Shift report: a card in the middle. On foot it waits for the button, at the wheel it only shows for a while.
    -- ---------------------------------------------------------------------
    V.report = nil :: any

    -- called when the shift ends; false when the text notice has to do it
    function V.want_report(sh: any): boolean
        if not ready() then
            return false
        end
        local xp = M.get_xp()
        local idx = 1
        for i, r in C.RANKS do
            if xp >= r.xp then
                idx = i
            end
        end
        local nxt = C.RANKS[idx + 1]
        local mins = math.floor((sh.secs or 0) / 60)
        local rows: { any } = {}
        table.insert(rows, { "Indemnite de droits", (if sh.pay >= 0 then "+" else "") .. V.money(sh.pay), sh.pay < 0 })
        local rep0 = sh.rep0 or V.rep
        table.insert(rows, { "Reputation", if rep0 == V.rep then tostring(V.rep) else string.format("%d, etait %d", V.rep, rep0), V.rep < rep0 })
        if sh.cases_ok + sh.cases_lost > 0 then
            table.insert(rows, { "Affaires judiciaires", string.format("%d gagne, %d perdu", sh.cases_ok, sh.cases_lost), sh.cases_lost > 0 })
        end
        if sh.mistakes > 0 then
            table.insert(rows, { "Erreurs", tostring(sh.mistakes), true })
        end
        V.report = {
            state = "new", t = 0.0, rows = rows,
            time = if mins >= 60 then string.format("%d H %d MIN", mins // 60, mins % 60) else string.format("%d MIN", mins),
            big = { { sh.arrests, "ARRESTS" }, { sh.citations, "CITATIONS" }, { sh.pursuits, "PURSUITS" } },
            rank = string.upper(C.RANKS[idx].name), next = if nxt ~= nil then string.upper(nxt.name) else nil,
            frac = if nxt ~= nil then math.clamp(xp / nxt.xp, 0, 1) else 1,
            gain = if nxt ~= nil then math.clamp(sh.xp / nxt.xp, 0, math.clamp(xp / nxt.xp, 0, 1)) else 0,
            line = (if nxt ~= nil then string.format("%d of %d XP", xp, nxt.xp) else string.format("%d XP, highest rank", xp))
                .. string.format(", %s%d this shift", if sh.xp >= 0 then "+" else "", sh.xp),
        }
        return true
    end

    local function paint_report(r: any, with_button: boolean)
        local Draw = V.UI.draw
        local a = math.clamp(r.t / 0.18, 0, 1)
        if r.life ~= nil then
            a = math.min(a, math.clamp((r.life - r.t) / 0.2, 0, 1))
        end
        Draw.set_alpha(a)
        local W = 860
        local H = 84 + 176 + 2 + 20 + #r.rows * 42 + 12 + 2 + 130 + (if with_button then 62 else 0)
        local x = (Draw.width() - W) / 2
        local y = if with_button then (Draw.height() - H) / 2 else 120
        if with_button then
            Draw.rect(0, 0, Draw.width(), Draw.height(), { 11, 13, 21, 0.6 })
        end
        V.card_box(x, y, W, H, 84, C.UI_BLUE, C.UI_PANEL)
        local ix, rx = x + 32, x + W - 32
        V.put("RAPPORT DE SERVICE", ix + V.put_star(ix, y + 24, 36), y + 29, 27, "condensed")
        V.put(r.time, rx, y + 32, 20, "condensed", nil, "right")
        local cy = y + 84 + 36
        for i, b in r.big do
            local cx = x + W / 3 * (i - 0.5)
            V.put(tostring(b[1]), cx, cy, 64, "condensed", if b[1] == 0 then C.UI_DIM else WHITE, "center")
            V.put(b[2], cx, cy + 64 + 22, 15, "condensed", C.UI_DIM, "center")
        end
        cy = y + 84 + 176
        Draw.rect(ix, cy, W - 64, 2, C.UI_LINE)
        cy += 2 + 20
        for _, row in r.rows do
            V.put(row[1], ix, cy + 6, 17, "plain", C.UI_SOFT)
            V.put(row[2], rx, cy + 4, 20, "condensed", if row[3] then C.UI_HOT else WHITE, "right")
            cy += 42
        end
        cy += 12
        Draw.rect(ix, cy, W - 64, 2, C.UI_LINE)
        cy += 2 + 24
        V.put(r.rank, ix, cy, 20, "condensed")
        if r.next ~= nil then
            V.put(r.next, rx, cy, 20, "condensed", C.UI_DIM, "right")
        end
        cy += 20 + 18
        local bw = W - 64
        Draw.round_rect(ix, cy, bw, 14, 7, C.UI_LINE)
        local fw = math.max(14, bw * r.frac * math.clamp((r.t - 0.2) / 0.5, 0, 1))
        Draw.round_rect(ix, cy, fw, 14, 7, WHITE)
        if r.gain > 0.01 and fw > 20 then
            local gw = math.min(fw, bw * r.gain)
            Draw.rect(ix + fw - gw, cy, math.max(0, gw - 7), 14, { 127, 164, 255, 1 })
        end
        V.put(r.line, ix, cy + 14 + 18, 15, "plain", C.UI_SOFT)
        if with_button then
            V.draw_prompt({ key = "ui_ok", label = "Fermer" }, ix, y + H - 54, 30)
        end
        Draw.set_alpha(1)
    end

    -- shown at the wheel (part of V.kit_hud)
    function V.draw_report_card()
        local r = V.report
        if r ~= nil and r.state == "show" then
            paint_report(r, false)
        end
    end

    -- every tick, after V.ui_busy is known
    function V.update_screens(me: string, dt: number)
        if V.panel ~= nil and (V.UI == nil or not V.UI.busy()) then
            V.panel = nil -- closed by somebody else, or the kit stopped
        end
        if V.controls_want then
            V.controls_want = nil
            if not V.open_controls() then
                log("controls: the panel is not available")
            end
        end
        local r = V.report
        if r == nil then
            return
        end
        if not ready() then
            V.report = nil
            return
        end
        if r.state == "new" then
            if V.panel ~= nil or V.UI.busy() then
                return -- the locker closes first
            end
            if M.vehicle_of(me) ~= nil then
                r.state, r.life = "show", C.REPORT_DRIVE_S
            else
                r.state = "open"
                local opened = open({
                    id = "report",
                    step = function(_p: any, d: number): boolean
                        r.t += d
                        local I = input()
                        if r.t > C.REPORT_OPEN_S or (r.t > 0.3 and (I.pressed("accept") or I.pressed("back"))) then
                            V.report = nil
                            return false
                        end
                        return true
                    end,
                    paint = function(_p: any, _top: boolean)
                        paint_report(r, true)
                    end,
                })
                if not opened then
                    V.report = nil
                end
            end
        elseif r.state == "show" then
            r.t += dt
            if r.t >= r.life then
                V.report = nil
            end
        elseif V.panel == nil then
            V.report = nil
        end
    end
end
