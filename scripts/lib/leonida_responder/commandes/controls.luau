-- Persistent keyboard bindings, shared with the Windows launcher through VISE storage.
return function(M: any)
    local C, V = M.C, M.V
    C.KEYBIND_DEFAULTS = {
        radio = "F6", duty = "Alt+P", accept = "Alt+Y", decline = "Alt+N", stop = "Alt+R", finish = "Alt+X",
        backup = "Alt+B", transport = "Alt+T", command = "Alt+G", hud = "Alt+H", lights = "Q", pattern = "Shift+Q",
        computer = "Alt+C",
    }

    C.CHORD_KEYS = { "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T", "U",
        "V", "W", "X", "Y", "Z", "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "F1", "F2", "F3", "F4", "F5", "F6", "F7",
        "F8", "F9", "F10", "F11", "F12" }
    for i = 0, 9 do table.insert(C.CHORD_KEYS, "NUMPAD" .. tostring(i)) end
    local supported = {}
    for _, key in C.CHORD_KEYS do supported[key] = true end
    supported.F4 = nil -- VISE owns F4

    function V.parse_bind(text: any): any
        if type(text) ~= "string" then return nil end
        local b = { key = "", alt = false, ctrl = false, shift = false }
        for part in string.gmatch(text, "[^+]+") do
            local u = string.upper(part)
            if u == "ALT" then b.alt = true
            elseif u == "CTRL" then b.ctrl = true
            elseif u == "SHIFT" then b.shift = true
            elseif b.key == "" and supported[u] then b.key = u
            else return nil end
        end
        return if b.key ~= "" then b else nil
    end

    local function format(b: any): string
        return (if b.ctrl then "Ctrl+" else "") .. (if b.shift then "Shift+" else "") .. (if b.alt then "Alt+" else "") .. b.key
    end

    local texts: any = {}
    V.binds = {}
    local function install(name: string, text: string)
        local b = V.parse_bind(text)
        if b == nil then b = V.parse_bind(C.KEYBIND_DEFAULTS[name]) end
        texts[name], V.binds[name] = format(b), b
        if C.CONTROLS[name] ~= nil then C.CONTROLS[name][1] = texts[name] end
        if name == "stop" and C.CONTROLS.talk ~= nil then C.CONTROLS.talk[1] = texts[name] end
    end
    local saved = vise.storage.get("keybinds")
    for name, def in C.KEYBIND_DEFAULTS do
        if name ~= "decline" then
            install(name, if type(saved) == "table" and type(saved[name]) == "string" then saved[name] else def)
        end
    end
    local decline = if type(saved) == "table" and type(saved.decline) == "string" then saved.decline else C.KEYBIND_DEFAULTS.decline
    if type(saved) ~= "table" or saved.decline == nil then
        for _, candidate in { decline, "Alt+U", "Ctrl+Alt+N", "Ctrl+Shift+Alt+N" } do
            local taken = false
            for _, text in texts do
                if text == candidate then taken = true; break end
            end
            if not taken then decline = candidate; break end
        end
    end
    install("decline", decline)

    function V.binding_text(name: string): string
        return texts[name] or ""
    end

    local function apply(changes: any): (boolean, string)
        local candidate = table.clone(texts)
        for name, text in changes do
            if C.KEYBIND_DEFAULTS[name] == nil then return false, "Commande inconnue." end
            local b = V.parse_bind(text)
            if b == nil then return false, "Touche indisponible (F4 est reserve a VISE)." end
            candidate[name] = format(b)
        end
        for name in changes do
            for other, text in candidate do
                if other ~= name and text == candidate[name] then
                    return false, "Cette combinaison est deja utilisee : " .. text
                end
            end
        end
        -- Preserve any data written by a more recent launcher.
        local old = vise.storage.get("keybinds")
        local data = if type(old) == "table" then table.clone(old) else {}
        for name, text in candidate do data[name] = text end
        vise.storage.set("keybinds", data)
        for name, text in candidate do install(name, text) end
        return true, "Commandes enregistrees."
    end

    function V.set_binding(name: string, text: string): (boolean, string)
        return apply({ [name] = text })
    end

    function V.binding_layout(layout: string): string
        local key = if layout == "azerty" then "A" else "Q"
        local _, message = apply({ lights = key, pattern = "Shift+" .. key })
        return message
    end

    function V.reset_bindings(): string
        local _, message = apply(C.KEYBIND_DEFAULTS)
        return message
    end

    function V.capture_binding(): string?
        local input = vise.input
        for _, key in C.CHORD_KEYS do
            if input.just_pressed(key) then
                return format({ key = key, alt = input.is_down("ALT"), ctrl = input.is_down("CTRL"), shift = input.is_down("SHIFT") })
            end
        end
        return nil
    end

    -- Exact modifiers preserve the familiar shortcuts. The Shift release grace is retained for mapped keys.
    function V.bind_hit(name: string): boolean
        local b = V.binds[name]
        if b == nil or not vise.input.just_pressed(b.key) then return false end
        if b.alt ~= vise.input.is_down("ALT") or b.ctrl ~= vise.input.is_down("CTRL") then return false end
        local shift = vise.input.is_down("SHIFT") or M.now_s() - (V.shift_t or -10) < 0.3
        return b.shift == shift
    end
end
