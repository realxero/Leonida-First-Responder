-- Leonida First Responder: backup menu along the bottom of the screen (hold D-pad Up), design "Backup-HUD" (2026-12-17).
-- It does NOT take the UI focus: steering and gas stay with the player, only D-pad, A and B are read.
-- Panel, text and icons are drawn by the UI kit (V.draw_backup_menu).
-- Part of leonida_responder.luau; the main script calls the returned function once with the helpers it needs.

return function(M: any)
    local C: any, V: any = M.C, M.V

    C.BK_HOLD_S = 0.35 -- D-pad Up held this long opens the menu
    C.BK_CLOSE_S = 10 -- closes by itself
    C.BK_UNITS = {
        { text = "RENFORT POLICE", image = "police", unit = "assist" },
        { text = "RENFORT SWAT", image = "police", unit = "swat" },
        { text = "POURSUITE (2)", image = "pursuit", unit = "chase", why = "Uniquement en poursuite." },
        { text = "SECURISER LA VOIE", image = "lane", unit = "lane", why = "Vehicule arrete requis." },
        { text = "AMBULANCE", image = "ambulance", service = "ems" },
        { text = "DEPANNEUSE", image = "tow", service = "tow" },
    }
    -- the design's 2560x1440 mockup x 0.75 = the kit's 1080 lines
    local S = 0.62 -- size against the mockup (full size was far too big in game, 2026-12-17)
    local PANEL_W, PANEL_H, BOTTOM = 1863 * S, 402 * S, 1030
    local CARD_W, CARD_H, PITCH = 281 * S, 179 * S, 303 * S
    local LABEL = 28 * S -- the game font runs wider than the mockup's: 34 made titles and locks overlap
    local ACCENT, PANEL, PICKED = { 255, 204, 112, 1 }, { 33, 43, 53, 0.7 }, { 79, 72, 57, 0.75 }
    local WHITE, GREY, INK = { 255, 255, 255, 1 }, { 138, 144, 149, 1 }, { 20, 20, 20, 1 }
    local held: number? = nil
    V.bk = nil :: any -- { sel, t0, born, a, on = { boolean } } while the menu is open

    local function clock(): number
        return vise.time.clock()
    end

    local function allowed(): { boolean }
        local s = M.stop()
        local pursuit = s ~= nil and not s.foot and s.stage == "pursuit"
        return { true, true, pursuit, V.can_secure(s), true, true }
    end

    -- false = no kit: the caller shows the old list menu
    function V.open_backup_panel(): boolean
        if V.bk_off or not V.kit_hud_on or V.hud_failed or V.panel ~= nil or V.show ~= nil then
            return false
        end
        if V.bk == nil then
            V.bk = { sel = 1, t0 = clock(), born = clock(), a = 0, on = allowed() }
            M.log("backup: menu requested")
        end
        return true
    end

    -- true once when D-pad Up alone has been held long enough (a short press stays the game's)
    function V.up_held(free: boolean): boolean
        local inp = vise.input
        if free and V.bk == nil and not inp.pad_is_down("LB") and not inp.pad_is_down("RB") and inp.pad_just_pressed("DPAD_UP") then
            held = clock()
        end
        if held == nil or not inp.pad_is_down("DPAD_UP") or inp.pad_is_down("LB") or inp.pad_is_down("RB") then
            held = nil
            return false
        end
        if clock() - (held :: number) < C.BK_HOLD_S then
            return false
        end
        held = nil
        return true
    end

    -- every tick: the menu's own buttons
    function V.backup_menu_keys(on_duty: boolean)
        local m = V.bk
        if m == nil then
            return
        end
        local inp = vise.input
        local function hit(pad: string, key: string): boolean
            return inp.pad_just_pressed(pad) or inp.just_pressed(key)
        end
        if not on_duty or V.panel ~= nil or V.show ~= nil or clock() - m.t0 > C.BK_CLOSE_S
            or hit("B", "BACKSPACE") or inp.pad_just_pressed("DPAD_DOWN") then
            V.bk = nil
            return
        end
        m.on = allowed()
        m.a = math.clamp((clock() - m.born) / 0.14, 0, 1) -- slide-in; the draw functions only read it
        local n = #C.BK_UNITS
        local step = (if hit("DPAD_RIGHT", "RIGHT") then 1 else 0) - (if hit("DPAD_LEFT", "LEFT") then 1 else 0)
        if step ~= 0 then
            m.sel = (m.sel - 1 + step) % n + 1
            m.t0 = clock()
        elseif hit("A", "ENTER") and m.on[m.sel] then
            local u = C.BK_UNITS[m.sel]
            if u.unit ~= nil then
                V.want_unit = u.unit
            else
                V.want_service = u.service
            end
            V.bk = nil
        end
    end

    -- panel's left edge and top in UI units, and the centre of card i
    local function origin(m: any): (number, number)
        return (V.UI.draw.width() - PANEL_W) / 2, BOTTOM - PANEL_H + (1 - m.a) * 160
    end

    local function centre(x0: number, i: number): number
        return x0 + 189 * S + (i - 1) * PITCH
    end

    -- an error in here closes the menu for good (old list menu), it must not take the HUD down with it
    local function guard(fn: (any) -> ())
        local m = V.bk
        if m == nil then
            return
        end
        local ok, err = pcall(fn, m)
        if not ok then
            V.bk, V.bk_off = nil, true
            M.log("backup menu failed, old list from now on: " .. tostring(err))
        end
    end

    local function label_w(text: string, n: number, face: string): number
        return V.UI.draw.measure(text, V.cap(n, face), face)
    end

    local function round_key(x: number, y: number, letter: string, color: any, label: string): number
        V.UI.draw.shape("circle", x, y - 25 * S, 50 * S, 50 * S, color)
        V.put(letter, x + 25 * S, y - 9 * S, 19 * S, "bold", INK, "center")
        V.put(label, x + 67 * S, y - 9 * S, 19 * S, "bold")
        return 67 * S + label_w(label, 19 * S, "bold")
    end

    local function pictures(m: any)
        local x0, y = origin(m)
        local function image(name: string, x: number, iy: number, w: number, h: number, c: any)
            V.picture("leonida_responder/backup/" .. name .. ".png", x, iy, w, h, c)
        end
        image("emblem", x0 + 45 * S, y + 14 * S, 54 * S, 54 * S, WHITE)
        for i, u in C.BK_UNITS do
            local cx = centre(x0, i)
            local ink = if not m.on[i] then GREY elseif i == m.sel then ACCENT else WHITE
            image(u.image, cx - 111 * S, y + 104 * S, 223 * S, 125 * S, ink) -- 512x288 file, the icon sits in its middle
            if not m.on[i] then
                image("lock", cx - 10 * S + label_w(u.text, LABEL, "condensed") / 2, y + 234 * S, 30 * S, 33 * S, GREY)
            end
        end
    end

    local function paint(m: any)
        local Draw = V.UI.draw
        local x0, y = origin(m)
        Draw.round_rect(x0, y, PANEL_W, PANEL_H, 26 * S, PANEL)
        V.put("DEMANDER DES RENFORTS", x0 + 124 * S, y + 23 * S, 35 * S, "condensed")
        V.put((V.hud ~= nil and V.hud.area) or "LEONIDA", x0 + PANEL_W - 62 * S, y + 23 * S, 35 * S, "condensed", WHITE, "right")
        Draw.rect(x0 + 40 * S, y + 80 * S, PANEL_W - 80 * S, 4 * S, ACCENT)
        for i, u in C.BK_UNITS do
            local cx, cy = centre(x0, i), y + 108 * S
            local sel = i == m.sel
            if sel then
                Draw.round_rect(cx - CARD_W / 2, cy, CARD_W, CARD_H, 20 * S, PICKED)
                -- the design's frame as four lines: a filled frame would show through the see-through card
                local l, r, k = cx - CARD_W / 2, cx + CARD_W / 2, 20 * S
                Draw.rect(l + k, cy, CARD_W - 2 * k, 3, ACCENT)
                Draw.rect(l + k, cy + CARD_H - 3, CARD_W - 2 * k, 3, ACCENT)
                Draw.rect(l, cy + k, 3, CARD_H - 2 * k, ACCENT)
                Draw.rect(r - 3, cy + k, 3, CARD_H - 2 * k, ACCENT)
            end
            local ink = if not m.on[i] then GREY elseif sel then ACCENT else WHITE
            V.put(u.text, cx - (if m.on[i] then 0 else 16 * S), y + 237 * S, LABEL, "condensed", ink, "center")
        end
        local hy = y + 347 * S -- hints
        local x = x0 + 40 * S
        if V.pad then
            Draw.rect(x, hy - 9 * S, 56 * S, 18 * S, WHITE)
            Draw.rect(x + 19 * S, hy - 28 * S, 18 * S, 56 * S, GREY)
            V.put("Choisissez", x + 77 * S, hy - 9 * S, 19 * S, "bold")
            x += 77 * S + label_w("Choose", 19 * S, "bold") + 48 * S
            x += round_key(x, hy, "A", { 105, 214, 100, 1 }, "Confirmer") + 55 * S
            round_key(x, hy, "B", { 250, 88, 80, 1 }, "Fermer")
        else
            x += V.draw_prompt({ key = "ui_ok", label = "Confirmer" }, x, hy - 11, 22) + 22
            V.draw_prompt({ key = "ui_back", label = "Fermer" }, x, hy - 11, 22)
        end
        if not m.on[m.sel] then
            V.put(C.BK_UNITS[m.sel].why, x0 + PANEL_W - 40 * S, hy - 8 * S, 19 * S, "plain", GREY, "right")
        end
        pictures(m)
    end


    local function draw(m: any)
        V.record(paint, m) -- our renderer when leonida_ui is there
    end

    function V.draw_backup_menu()
        guard(draw)
    end

end
