-- Leonida First Responder: patrol HUD, messages and screen markers (drawn by the UI kit).
-- Part of leonida_responder.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.

type Toast = any
type Station = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log = M.log
    local toasts = M.toasts

    -- ---------------------------------------------------------------------------
    -- Patrol HUD: the patrol computer top right, messages bottom
    -- centre: the newest message. Drawn by the UI kit on the tick (V.kit_hud),
    -- in the game's font. Our own overlay fonts (vise.ui.load_font) are NOT used:
    -- in game they drew as blue/white blocks (2026-12-11).
    -- ---------------------------------------------------------------------------
    C.HUD_BLUE = { 84, 136, 255, 1 }
    C.HUD_RED = { 255, 110, 110, 1 }
    C.HUD_GREY = { 200, 206, 218, 1 }
    V.hud_failed = false
    V.kit_hud_on = false

    C.HUD_SOFT = { 230, 234, 242, 1 } -- second-level text: near white, readable over bright sky
    C.HUD_CHIP_BLUE = { 47, 95, 208, 1 }
    C.HUD_CHIP_RED = { 198, 40, 40, 1 }
    C.PAD_ICON = {
        LB = "btn_lb", RB = "btn_rb", L3 = "btn_l3", X = "btn_x", Y = "btn_y", A = "btn_a", B = "btn_b",
        ["D-pad Left"] = "btn_dpad_left", ["D-pad Right"] = "btn_dpad_right",
        ["D-pad Up"] = "btn_dpad_up", ["D-pad Down"] = "btn_dpad_down",
    }

    -- A filled label ("EN SERVICE", "PURSUIT", "DISPATCH"): the state is in the word,
    -- not only in the colour. Returns its width; dry = only measure.
    function V.draw_chip(text: string, x: number, y: number, cap: number, bg: any, dot: boolean, dry: boolean?): number
        local UI = V.UI
        local Draw = UI.draw
        local size = Draw.cap_size(cap, "condensed")
        local padx = cap * 0.75
        local dw = if dot then cap else 0
        local w = padx * 2 + dw + Draw.measure(text, size, "condensed", 1.4)
        if not dry then
            local h = cap * 2
            Draw.round_rect(x, y, w, h, cap * 0.25, bg)
            if dot then
                local d = cap * 0.55
                Draw.shape("circle", x + padx, y + (h - d) / 2, d, d, { 255, 255, 255, 1 })
            end
            UI.text(text, x + padx + dw, y + cap * 0.5, { size = size, face = "condensed", capline = true, tracking = 1.4 })
        end
        return w
    end

    -- A D-pad with the arm to press lit. VISE draws every D-pad direction with one
    -- picture when the game's own button pictures are not loaded, so draw our own.
    local DPAD_DIR = { btn_dpad_up = "up", btn_dpad_down = "down", btn_dpad_left = "left", btn_dpad_right = "right" }
    local function draw_dpad(Draw: any, dir: string, x: number, y: number, s: number)
        local arm = s * 0.36
        local mid = (s - arm) / 2
        local r = arm * 0.22
        local dim, lit = { 255, 255, 255, 0.32 }, { 255, 255, 255, 1 }
        Draw.round_rect(x + mid, y, arm, s, r, dim) -- vertical bar
        Draw.round_rect(x, y + mid, s, arm, r, dim) -- horizontal bar
        local half = mid + arm * 0.15
        if dir == "up" then
            Draw.round_rect(x + mid, y, arm, half, r, lit)
        elseif dir == "down" then
            Draw.round_rect(x + mid, y + s - half, arm, half, r, lit)
        elseif dir == "left" then
            Draw.round_rect(x, y + mid, half, arm, r, lit)
        else
            Draw.round_rect(x + s - half, y + mid, half, arm, r, lit)
        end
    end

    -- A control hint: the game's own controller buttons (or the key on a white
    -- cap), then what it does. hb = button height. Returns its width; dry = only measure.
    function V.draw_prompt(p: any, x: number, y: number, hb: number, dry: boolean?): number
        local UI = V.UI
        local Draw = UI.draw
        local c = C.CONTROLS[p.key]
        if c == nil then
            return 0
        end
        local cap = hb * 0.5
        local ty = y + (hb - cap) / 2
        local cx = x
        local icons: { string }? = nil
        if V.pad then
            local list: { string } = {}
            for part in string.gmatch(c[2], "[^+]+") do
                local name = C.PAD_ICON[(string.gsub(part, "^%s*(.-)%s*$", "%1"))]
                if name == nil or not Draw.has_icon(name) then
                    list = {}
                    break
                end
                table.insert(list, name)
            end
            if #list > 0 then
                icons = list
            end
        end
        if icons ~= nil then
            local psize = Draw.cap_size(cap, "bold")
            for i, name in icons do
                if i > 1 then
                    if not dry then
                        Draw.text("+", cx + cap * 0.3, ty, { size = psize, face = "bold", capline = true })
                    end
                    cx += cap * 0.6 + Draw.measure("+", psize, "bold")
                end
                local dir = DPAD_DIR[name]
                if dir ~= nil then
                    local s = hb * 0.92
                    if not dry then
                        draw_dpad(Draw, dir, cx, y + (hb - s) / 2, s)
                    end
                    cx += s
                else
                    local w, h = Draw.button_size(name, hb)
                    if not dry then
                        Draw.icon(name, cx, y + (hb - h) / 2, w, h)
                    end
                    cx += w
                end
            end
        else
            local key = if V.pad then c[2] else c[1]
            local ks = Draw.cap_size(cap * 0.9, "bold")
            local kw = Draw.measure(key, ks, "bold") + cap * 1.4
            if not dry then
                Draw.round_rect(cx, y, kw, hb, hb * 0.2, C.G_S)
                Draw.text(key, cx + kw / 2, y + (hb - cap * 0.9) / 2, { size = ks, face = "bold", capline = true,
                    align = "center", color = C.G_W })
            end
            cx += kw
        end
        cx += cap * 0.8
        local ls = Draw.cap_size(cap, "bold")
        if not dry then
            Draw.text(p.label, cx, ty, { size = ls, face = "bold", capline = true })
        end
        return cx + Draw.measure(p.label, ls, "bold") - x
    end

    -- A dark band behind HUD text, so it reads over a bright sky. "right": solid
    -- from x, fading out to the right; "mid": fading out to both sides. Top and
    -- bottom fade out in steps (the kit has no 2-D soft edge that keeps its shape:
    -- the round "soft" shape left a dark blot beside the text, 2026-12-11).
    function V.draw_shade(mode: string, x: number, w: number, top: number, bottom: number, a: number)
        local Draw = V.UI.draw
        local function band(y: number, h: number, al: number)
            local c = { 6, 8, 12, al }
            if mode == "right" then
                local solid = w * 0.4
                Draw.rect(x, y, solid, h, c)
                Draw.shape("fade_right", x + solid, y, w - solid, h, c)
            else
                Draw.shape("fade_mid", x, y, w, h, c)
            end
        end
        local steps = 3 -- every band is up to 2 pieces of the ~360 a frame
        local sh = 66 / steps
        band(top, bottom - top, a)
        for i = 1, steps do
            local al = a * (1 - i / (steps + 1))
            band(top - i * sh, sh, al)
            band(bottom + (i - 1) * sh, sh, al)
        end
    end

    -- a message is up (the toast uses up to ~60 of the ~360 sprites a frame the game allows)
    function V.toast_active(): boolean
        if V.show ~= nil then
            return false
        end
        for _, c in toasts do
            if c.expires > M.clock_s() then
                return true
            end
        end
        return false
    end

    -- ---------------------------------------------------------------------------
    -- The patrol computer (design C, user pick 2026-12-12): one card top right with the duty header, the call, the
    -- buttons, and the radar while driving. Same shape as the game's own cards: flat, dark, no blur.
    -- ---------------------------------------------------------------------------
    -- Glass design V3 (2026-12-14, design/glass): the old UI_* names now carry the glass tokens, so the HUD, the messages, the
    -- report and the locker list change look together. RGBA 0-255, alpha 0..1 (panel 78 %).
    C.G_D = { 8, 20, 32, 0.78 }
    C.G_INK = { 8, 20, 32, 1 }
    C.G_L = { 16, 31, 48, 1 }
    C.G_S = { 32, 51, 67, 1 }
    C.G_T = { 54, 75, 96, 1 }
    C.G_M = { 182, 199, 214, 1 }
    C.G_W = { 246, 250, 255, 1 }
    C.G_C = { 88, 228, 212, 1 }
    C.G_P = { 255, 134, 181, 1 }
    C.G_H = { 255, 192, 103, 1 }
    C.UI_PANEL = C.G_D
    C.UI_CARD = C.G_D
    C.UI_STRIP = C.G_S
    C.UI_LINE = C.G_T
    C.UI_BLUE = C.G_C -- accent of a card (idle / info)
    C.UI_RED = { 179, 38, 30, 1 } -- card_box turns it into the amber warning accent; dark red text on a pink row
    C.UI_HOT = C.G_H -- warning text
    C.UI_SOFT = C.G_W
    C.UI_DIM = C.G_M
    C.UI_INK = C.G_INK
    C.HUD_CHIP_BLUE = C.G_T
    C.UNIT_W = 404
    C.UNIT_PIECES = 350 -- the game draws ~360 pieces a frame, the rest is dropped
    C.UNIT_STATUS_S = 6 -- the next step is shown this long after it changed, then the place / the tag
    C.UNIT_XP_S = 6 -- XP, pay and reputation show this long after a change

    -- text size for a capital height; asking the kit costs ~100 steps, the answer only changes with font or screen
    local caps: { [string]: number } = {}
    local caps_for = ""
    function V.cap(n: number, face: string): number
        if V.recording then
            return n -- leonida_ui takes the cap height itself
        end
        local Draw = V.UI.draw
        local now = Draw.font_source() .. tostring(Draw.state.screen_h)
        if now ~= caps_for then
            caps, caps_for = {}, now
        end
        local key = face .. n
        local s = caps[key]
        if s == nil then
            s = Draw.cap_size(n, face)
            caps[key] = s
        end
        return s
    end

    -- one line of text: face "condensed" (labels, headlines), "plain" or "bold"; y = top of the capitals
    function V.put(text: string, x: number, y: number, n: number, face: string, color: any?, align: string?, max_w: number?)
        V.UI.draw.text(text, x, y, { size = V.cap(n, face), face = face, capline = true, align = align, max_width = max_w,
            color = color or { 255, 255, 255, 1 }, tracking = if face == "condensed" then 0.5 else nil })
    end

    function V.money(n: number): string
        local s = string.format("%d", math.abs(math.floor(n + 0.5)))
        local out = ""
        while #s > 3 do
            out = "," .. string.sub(s, -3) .. out
            s = string.sub(s, 1, -4)
        end
        return (if n < 0 then "-$" else "$") .. s .. out
    end

    -- a glass card: one rounded panel, a thin accent line under the head (teal; amber for a warning)
    function V.card_box(x: number, y: number, w: number, h: number, top_h: number, top: any, body: any)
        local Draw = V.UI.draw
        Draw.round_rect(x, y, w, h, 12, body)
        Draw.rect(x + 18, y + top_h - 2, w - 36, 2, if top == C.UI_RED then C.G_H else C.G_C)
    end

    -- the police star in front of a title; returns the room it takes (0 while the game has not loaded the picture)
    function V.put_star(x: number, y: number, size: number): number
        local Draw = V.UI.draw
        return if Draw.icon("star", x, y, size, size, { 255, 255, 255, 1 }) then size + 10 else 0
    end

    local unit = { status = "", status_t = -math.huge, sum = "", sum_t = -math.huge }

    function V.draw_unit()
        local h = V.hud
        V.unit_bottom = nil
        if h == nil or V.show ~= nil then
            return
        end
        local Draw = V.UI.draw
        local now = M.clock_s()
        if not M.show_hud() then
            return
        end
        -- the ID card and a message need sprites (the game draws ~360 a frame): only the call itself while one is up
        local compact = V.card ~= nil or V.toast_active()
        if h.status ~= unit.status then
            unit.status, unit.status_t = h.status, now
        end
        local sum = h.xp .. "/" .. tostring(h.pay) .. "/" .. tostring(h.rep)
        if sum ~= unit.sum then
            unit.sum, unit.sum_t = sum, now
        end
        -- Card and message together come close to the limit: the second line or the button then stays out for these
        -- seconds. The rows keep their place, so nothing jumps. ~28 / ~22 pieces each, 50 for head and headline.
        local left = C.UNIT_PIECES - Draw.count() - 50
        local with_line = left >= 30
        local with_prompt = left >= (if with_line then 52 else 22)
        local W = C.UNIT_W
        local x, y0 = Draw.width() - W - 52, 40
        local ix, rx = x + 18, x + W - 18
        local info: string? = nil
        if not compact then
            local parts = {}
            if h.partner ~= nil then
                table.insert(parts, "PARTNER " .. h.partner)
            end
            if h.prisoners > 0 then
                table.insert(parts, h.prisoners .. " IN CUSTODY")
            end
            if #parts > 0 then
                info = table.concat(parts, "  ·  ")
            end
        end
        -- the command line also stays beside a document card
        local prompt2 = if compact and (h.prompt2 == nil or h.prompt2.key ~= "command") then nil else h.prompt2
        local xp_row = not compact and now - unit.sum_t < C.UNIT_XP_S

        -- height first, the card is drawn behind its text
        local H = 44 + 20 + 25 + 15 + 14 + 18
        if h.prompt ~= nil then
            H += 26 + 14
        end
        if prompt2 ~= nil then
            H += 26 + 14
        end
        if info ~= nil then
            H += 12 + 16
        end
        if xp_row then
            H += 40
        end
        V.unit_bottom = y0 + H
        V.card_box(x, y0, W, H, 44, if h.alert_text ~= nil then C.UI_RED else C.UI_BLUE, C.UI_PANEL)

        -- head: rank and area, or the alert
        local sx = ix - 4
        sx += V.put_star(sx, y0 + 10, 24)
        local area = h.area or "LEONIDA"
        V.put(h.alert_text or string.upper(h.rank), if sx < ix then ix else sx, y0 + 14, 16, "condensed", nil, nil, 220)
        V.put(area, rx, y0 + 14, 16, "condensed", nil, "right", 160)
        local y = y0 + 44

        y += 20
        -- the distance stands beside the headline; a long headline gets the whole line, the distance goes below it
        local room, line_room = W - 36, W - 36
        local head = h.head or "EN PATROUILLE"
        local dw = if h.dist ~= nil then Draw.measure(h.dist, V.cap(20, "condensed"), "condensed", 0.5) + 16 else 0
        local hw = Draw.measure(head, V.cap(25, "condensed"), "condensed", 0.5)
        local n = if hw <= room - dw then 25 elseif hw * 0.84 <= room - dw then 21 else 20
        V.put(head, ix, y + (25 - n), n, "condensed", nil, nil, if n == 20 then room else room - dw + 4)
        if h.dist ~= nil then
            if n == 20 then
                V.put(h.dist, rx, y + 25 + 14, 15, "condensed", nil, "right")
                line_room -= dw
            else
                V.put(h.dist, rx, y + 5, 20, "condensed", nil, "right")
            end
        end
        y += 25 + 15
        local line = if h.sub == nil or now - unit.status_t < C.UNIT_STATUS_S then h.status else h.sub
        if with_line then
            V.put(line, ix, y, 14, "plain", C.UI_SOFT, nil, line_room)
        end
        y += 14 + 18
        if h.prompt ~= nil then
            if with_prompt then
                V.draw_prompt(h.prompt, ix, y, 26)
            end
            y += 26 + 14
        end
        if prompt2 ~= nil then
            V.draw_prompt(prompt2, ix, y, 26)
            y += 26 + 14
        end
        if info ~= nil then
            V.put(info, ix, y, 12, "condensed", C.UI_DIM, nil, W - 36)
            y += 12 + 16
        end

        if xp_row then
            local frac = if h.next_xp ~= nil and h.next_xp > 0 then math.clamp(h.xp / h.next_xp, 0, 1) else 1
            Draw.rect(x, y, W, 3, C.UI_LINE)
            Draw.rect(x, y, W * frac, 3, { 255, 255, 255, 1 })
            V.put(if h.next_xp ~= nil then string.format("%d / %d XP", h.xp, h.next_xp) else string.format("%dXP", h.xp),
                ix, y + 14, 14, "condensed")
            V.put(V.money(h.pay or 0) .. "  · REPRESENTANT " .. tostring(h.rep or 50), rx, y + 14, 14, "condensed", C.UI_SOFT, "right")
        end
    end

    -- Patrol radar, glass design V3 (design/glass/06-Radar/Radar.md, Front): bottom right, 704 x 176 at 2560 x 1440, scaled by the
    -- screen height. Passive. Numbers are built-in text on dark windows (the segment digit images need an atlas). Only the front
    -- sensor exists in the mod, so no rear row. ~24 pieces.
    local RADAR_SHELL = { 32, 40, 49, 0.82 }
    local RADAR_WINDOW = { 10, 14, 20, 1 }
    local RADAR_AMBER = { 255, 160, 52, 1 }
    local RADAR_RED = { 255, 65, 73, 1 }
    local RADAR_GREEN = { 92, 247, 139, 1 }
    function V.draw_radar_glass()
        local R = V.radar
        if R == nil or R.show ~= true or V.show ~= nil or V.card ~= nil then
            return
        end
        local Draw = V.UI.draw
        local sc = V.gs()
        local W, H = 704 * sc, 176 * sc
        local x, y = Draw.width() - 64 * sc - W, Draw.height() - 64 * sc - H
        local put = function(text: string, tx: number, ty: number, n: number, face: string, col: any, align: string?, mw: number?)
            V.put(text, tx, ty, n * sc, face, col, align, mw)
        end
        Draw.round_rect(x, y, W, H, 18 * sc, C.G_T)
        Draw.round_rect(x + 3 * sc, y + 3 * sc, W - 6 * sc, H - 6 * sc, 15 * sc, RADAR_SHELL)
        local tg = R.tgt
        put("FRONT", x + 41 * sc, y + 70 * sc, 14, "bold", C.G_W)
        Draw.shape("circle", x + 42 * sc, y + 100 * sc, 10 * sc, 10 * sc, if tg ~= nil then RADAR_GREEN else C.G_T)
        put(if tg ~= nil then "LIVE" else "SCAN", x + 58 * sc, y + 99 * sc, 11, "plain", C.G_M)
        local function window(wx: number, label: string, value: number?, col: any)
            put(label, x + wx * sc + 72 * sc, y + 28 * sc, 13, "bold", C.G_W, "center")
            Draw.round_rect(x + wx * sc, y + 55 * sc, 145 * sc, 70 * sc, 8 * sc, RADAR_WINDOW)
            put(if value ~= nil then string.format("%d", math.floor(value + 0.5)) else "--", x + (wx + 133) * sc, y + 70 * sc, 38, "bold",
                if value ~= nil then col else C.G_T, "right")
        end
        window(146, "TARGET", if tg ~= nil then tg.kmh else nil, RADAR_AMBER)
        window(321, "PEAK", if R.fast > 0 then R.fast else nil, RADAR_RED)
        window(522, "PATROUILLE", R.own, RADAR_GREEN)
        Draw.rect(x + 489 * sc, y + 30 * sc, 2 * sc, 110 * sc, C.G_T)
        put("RANGE", x + 146 * sc, y + 139 * sc, 11, "plain", C.G_M)
        put(if tg ~= nil then V.fmt_dist(tg.d) else "--", x + 217 * sc, y + 139 * sc, 12, "plain", C.G_W, nil, 90 * sc)
        if tg == nil and R.fast > 0 and R.fast_t > 0 then
            put(string.format("PEAK HOLD   %d s", math.ceil(R.fast_t)), x + 312 * sc, y + 139 * sc, 11, "plain", C.G_M, nil, 170 * sc)
        end
        put("MPH", x + 522 * sc + 72 * sc, y + 139 * sc, 12, "plain", C.G_M, "center")
    end

    -- A message's text in lines. Wrapped once per message, word by word: measuring the growing line again for every
    -- word on every frame cost ~7300 of the 20000 steps a handler may use and stopped the whole mod (2026-12-12).
    function V.wrap_lines(t: any, text: string, size: number, room: number): { string }
        local Draw = V.UI.draw
        local font = Draw.font_source()
        if t.lines_out == nil or t.lines_font ~= font or t.lines_size ~= size or t.lines_room ~= room or t.lines_input ~= text then
            local out: { string } = {}
            local line, width = "", 0
            local space = Draw.measure(" ", size, "plain")
            -- Translate the whole message before cutting it into lines: a line on its own is not in the catalog.
            for word in string.gmatch(if V.locale ~= nil then V.locale.text(text) else text, "%S+") do
                local w = Draw.measure(word, size, "plain")
                if line == "" then
                    line, width = word, w
                elseif width + space + w > room then
                    table.insert(out, line)
                    line, width = word, w
                else
                    line, width = line .. " " .. word, width + space + w
                end
            end
            if line ~= "" then
                table.insert(out, line)
            end
            t.lines_out, t.lines_font, t.lines_size, t.lines_room, t.lines_input = out, font, size, room, text
        end
        return t.lines_out
    end
    local function toast_lines(t: any, size: number, room: number): { string }
        if t.lines_text == nil then
            t.lines_text = table.concat(t.lines, " ")
        end
        return V.wrap_lines(t, t.lines_text, size, room)
    end

    -- Two kinds of messages: short notices sit small above the map, everything with weight (dispatch, pursuit, a
    -- question with a button, longer texts) is a card at the bottom centre.
    local function is_note(t: any): boolean
        if t.note == nil then
            t.note = t.prompt == nil and t.expires - (t.born or 0) <= 5.1 and string.find(t.title, ":") == nil
                and t.title ~= "DISPATCH" and t.title ~= "PURSUIT" and string.find(t.title, "WARRANT") == nil
        end
        return t.note
    end

    local function toast_alpha(t: any): number
        return math.min(math.clamp((M.clock_s() - (t.born or 0)) / 0.18, 0, 1), math.clamp((t.expires - M.clock_s()) / 0.15, 0, 1))
    end

    local function draw_note(t: any)
        local Draw = V.UI.draw
        local W = 404
        local lines = toast_lines(t, V.cap(13, "plain"), W - 36)
        local H = 16 + 13 + (if #lines > 0 then 12 + (#lines - 1) * 24 + 13 else 0) + 17
        local x, y = 33, 812 - H -- ends above the game's turn hint and the map
        Draw.set_alpha(toast_alpha(t))
        Draw.round_rect(x, y, W, H, 8, C.UI_CARD)
        V.put(V.display_toast_title(t.title), x + 18, y + 18, 13, "condensed", nil, nil, W - 36)
        for i, ln in lines do
            V.put(ln, x + 18, y + 18 + 13 + 12 + (i - 1) * 24, 13, "plain", C.UI_SOFT)
        end
        Draw.set_alpha(1)
    end

    local function draw_message(t: any)
        local Draw = V.UI.draw
        local kicker, head = string.match(t.title, "^(%u[%u ]*):%s*(.+)$")
        if kicker == nil or head == nil then
            kicker, head = "LEONIDA FIRST RESPONDER", t.title
            if t.title == "DISPATCH" or t.title == "RADIO" then
                kicker, head = t.title, nil
            end
        end
        local red = kicker == "DISPATCH" or kicker == "PURSUIT"
            or (head ~= nil and (string.find(head, "PURSUIT") ~= nil or string.find(head, "WARRANT") ~= nil))
        local W = 700
        local lines = toast_lines(t, V.cap(14, "plain"), W - 40)
        local H = 34 + 20 + (if head ~= nil then 22 else 0) + (if #lines > 0 then (if head ~= nil then 16 else 0)
            + (#lines - 1) * 27 + 14 else 0) + 20
        local secondary = if t.prompt ~= nil then t.prompt.secondary else nil
        local pw = if t.prompt ~= nil then V.draw_prompt(t.prompt, 0, 0, 28, true) else 0
        if secondary ~= nil then H += 39 end
        local a = toast_alpha(t)
        local x = (Draw.width() - W) / 2
        local y = Draw.height() - 62 - H + (1 - a) * 8
        Draw.set_alpha(a)
        V.card_box(x, y, W, H, 34, if red then C.UI_RED else C.UI_BLUE, C.UI_CARD)
        V.put(V.display_toast_title(kicker), x + 20, y + 10, 14, "condensed")
        if secondary ~= nil then
            local sw = V.draw_prompt(secondary, 0, 0, 26, true)
            local ay = y + H - 37
            V.draw_prompt(t.prompt, x + 20, ay, 26)
            V.draw_prompt(secondary, x + W - 20 - sw, ay, 26)
            pw = 0
        elseif t.prompt ~= nil then
            V.draw_prompt(t.prompt, x + W - 20 - pw, y + 34 + 16, 28)
        end
        local ly = y + 34 + 20
        if head ~= nil then
            V.put(string.upper(head), x + 20, ly, 22, "condensed", nil, nil, W - 40 - (if pw > 0 then pw + 20 else 0))
            ly += 22 + 16
        end
        for i, ln in lines do
            V.put(ln, x + 20, ly + (i - 1) * 27, 14, "plain", C.UI_SOFT)
        end
        Draw.set_alpha(1)
    end

    -- Same card as the regular HUD. An interaction result must never wait
    -- behind radio chatter or an unrelated pending call while the radio is open.
    function V.draw_radio_toast(preferred: any?)
        local now = M.clock_s()
        if preferred ~= nil and preferred.expires ~= nil and preferred.expires > now then
            draw_message(preferred)
            return
        end
        local pending = V.offer_toast
        if pending ~= nil and pending.expires > now then
            draw_message(pending)
            return
        end
        for _, toast in toasts do
            if toast.expires > now then
                draw_message(toast)
                return
            end
        end
    end

    function V.draw_toast()
        if V.show ~= nil then
            return -- the showroom owns the lower screen
        end
        local pending = V.offer_toast
        local note = nil
        local msg = if pending ~= nil and pending.expires > M.clock_s() then pending else nil
        for _, c in toasts do -- newest first
            if c.expires > M.clock_s() then
                if is_note(c) then
                    note = note or c
                else
                    msg = msg or c
                end
            end
        end
        if msg ~= nil then
            draw_message(msg)
        end
        -- both at once only when the long one leaves room, else the newer one waits
        if note ~= nil and V.UI.draw.count() < 130 then
            draw_note(note)
        end
    end

    -- Station and suspect labels in the game's font (the station picture itself
    -- stays on the overlay). The suspect gets a shape (down triangle), not only red.
    function V.draw_marker_label(text: string, x: number, y: number)
        local UI = V.UI
        local Draw = UI.draw
        local size = Draw.cap_size(12, "condensed")
        local w = Draw.measure(text, size, "condensed", 1.2) + 18
        Draw.round_rect(x - w / 2, y, w, 26, 4, { 8, 10, 14, 0.82 })
        UI.text(text, x, y + 7, { size = size, face = "condensed", capline = true, tracking = 1.2, align = "center" })
    end

    -- the suspect marker shrinks with distance so the car under it stays visible
    C.MARKER_NEAR_M = 150 -- full size up to here (metres)
    C.MARKER_FAR_M = 300 -- smallest from here on
    C.MARKER_MIN = 0.5
    function V.marker_scale(d: number): number
        local t = math.clamp((d - C.MARKER_NEAR_M) / (C.MARKER_FAR_M - C.MARKER_NEAR_M), 0, 1)
        return 1 - (1 - C.MARKER_MIN) * t
    end

    -- screen-edge point (fractions) towards a target that is not on screen. yaw = camera heading in radians,
    -- dx, dy = target minus camera. Behind the player = bottom edge.
    function V.edge_point(yaw: number, dx: number, dy: number): (number, number)
        local right = dx * math.cos(yaw) + dy * math.sin(yaw)
        local ahead = dy * math.cos(yaw) - dx * math.sin(yaw)
        local a = math.atan2(right, ahead)
        local ux, uy = math.sin(a), -math.cos(a)
        local k = 1 / math.max(math.abs(ux) / 0.43, math.abs(uy) / 0.22) -- y 0.28-0.72: clear of the card (top) and radar (bottom)
        return 0.5 + ux * k, 0.5 + uy * k
    end

    -- our PNGs go through the game's renderer: the VISE overlay draws nothing with frame generation on
    function V.picture(path: string, x: number, y: number, w: number, h: number, c: any)
        local Draw = V.UI.draw
        local p = Draw.picture(path)
        if p ~= nil then
            Draw.image(p, x, y, w, h, c)
        end
    end

    function V.draw_markers()
        local Draw = V.UI.draw
        local W, H = Draw.width(), Draw.height()
        for _, icon in M.icon_draws() do
            if icon.fx ~= nil and icon.fy ~= nil and icon.klabel ~= nil then
                local n = icon.size * 0.75 -- icon.size is px on a 1440 screen, the kit is 1080 high
                V.picture(icon.image, icon.fx * W - n / 2, icon.fy * H - n, n, n, { 255, 255, 255, 0.95 })
                V.draw_marker_label(icon.klabel, icon.fx * W, icon.fy * H + 4)
            end
        end
        -- evidence markers: numbered yellow tents (affichage/evidence.luau); bodies are "C1", "C2"...
        for _, e in V.evidence_draws or {} do
            local x, y = e.fx * W, e.fy * H
            Draw.shape("tri_down", x - 13, y - 26, 26, 24, { 30, 30, 30, 0.9 })
            Draw.shape("tri_down", x - 10, y - 24, 20, 19, if e.body then { 235, 235, 235, 1 } else { 245, 200, 40, 1 })
            V.draw_marker_label(tostring(e.n), x, y + 2)
        end
        local sd = V.suspect_draw
        if sd ~= nil and sd.fx ~= nil then
            local x, y = sd.fx * W, sd.fy * H
            -- red for the suspect, yellow for a call location to drive to
            local col = if sd.call then { 240, 190, 40, 1 } else { 227, 52, 47, 1 }
            if sd.edge then
                Draw.shape("circle", x - 9, y - 9, 18, 18, { 255, 255, 255, 1 })
                Draw.shape("circle", x - 6, y - 6, 12, 12, col)
                V.draw_marker_label(sd.klabel, x, y - 39)
            else
                local s = V.marker_scale(sd.d or 0)
                local top = y - 4 - 32 * s
                Draw.shape("tri_down", x - 17 * s, top, 34 * s, 32 * s, { 255, 255, 255, 1 })
                Draw.shape("tri_down", x - 12 * s, top + 3 * s, 24 * s, 23 * s, col)
                V.draw_marker_label(sd.klabel, x, math.max(0, top - 30)) -- above, never over the car
            end
        end
    end

    -- runs inside V.UI.tick (registered once); nothing on loading screens / fades
    V.hud_counts = {} :: { [string]: number }
    V.hud_count_frames = 0
    function V.kit_hud(_dt: number)
        if V.UI == nil or V.hud_failed or V.UI.busy() or V.screen_shown == false then
            return -- loading screen or stop page
        end
        local ok, err = pcall(function()
            -- the message comes first: the game draws at most ~360 sprites a frame (ui_kit max_per_frame), the rest of
            -- the frame is dropped, and a cut-off "DISPATC" chip with no text was what the player saw
            local Draw = V.UI.draw
            local counts = V.hud_counts
            -- max_before: a part that would only be drawn half (the game drops what is over ~360 sprites a frame,
            -- 2026-12-12: a grey shade with no text on it) is skipped whole when this many sprites are already used
            local function part(name: string, fn: any?, max_before: number?)
                if fn == nil then
                    return
                end
                local before = Draw.count()
                if max_before ~= nil and before > max_before then
                    return
                end
                fn()
                counts[name] = (counts[name] or 0) + (Draw.count() - before)
            end
            if V.show ~= nil then
                part("showroom", V.draw_showroom_kit)
            else
                part("backup", V.draw_backup_menu)
                part("toast", if V.bk == nil then V.draw_toast else nil) -- the menu takes the lower screen
                part("markers", V.draw_markers)
                part("doc", V.draw_doc)
                part("report", V.draw_report_card, 160)
                part("unit", V.draw_unit, if V.card ~= nil then 300 else 200)
                part("radar", V.draw_radar_glass, 300)
                part("intro", V.draw_intro, 220)
            end
            V.hud_count_frames += 1
            if V.hud_count_frames >= 1200 then -- about every 30 s: where do the ~500 sprites a frame come from?
                local parts = {}
                for name, n in counts do
                    table.insert(parts, string.format("%s=%d", name, math.floor(n / V.hud_count_frames + 0.5)))
                end
                table.sort(parts)
                log("hud sprites per frame (avg): " .. table.concat(parts, " ") .. " (limit 360)")
                V.hud_counts, V.hud_count_frames = {}, 0
            end
        end)
        if not ok then
            V.UI.draw.set_alpha(1)
            V.hud_failed = true
            log("game-look HUD failed, old boxes from now on: " .. tostring(err))
        end
    end
end
