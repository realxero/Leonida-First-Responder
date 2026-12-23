-- Leonida First Responder: which button hints to show, controller or keyboard and mouse: the device used last.
-- Part of leonida_responder.luau; the main script calls the returned function once.
-- V.pad (true = controller labels) is set every tick; drawing code only reads it.

return function(M: any)
    local C: any, V: any, log = M.C, M.V, M.log

    -- Win32 codes: mouse buttons, editing and arrow keys, digits, letters, numpad, F keys, punctuation
    local KEYS: { number } = { 1, 2, 4, 5, 6, 8, 9, 13, 16, 17, 18, 20, 27 }
    for _, r in { { 32, 40 }, { 45, 46 }, { 48, 57 }, { 65, 90 }, { 96, 111 }, { 112, 123 }, { 186, 192 }, { 219, 222 } } do
        for vk = r[1], r[2] do
            table.insert(KEYS, vk)
        end
    end
    local BUTTONS = { "A", "B", "X", "Y", "LB", "RB", "LT", "RT", "L3", "R3", "START", "BACK",
        "DPAD_UP", "DPAD_DOWN", "DPAD_LEFT", "DPAD_RIGHT" }
    -- a keyboard-to-pad mapper can echo a key as a pad press that outlasts it (as the UI kit's KEY_GRACE)
    C.PAD_AFTER_KEY_S = 0.3

    -- pad: the choice so far (nil = nothing used yet)
    function V.pick_device(pad: boolean?, connected: boolean, key: boolean, button: boolean, since_key: number): boolean
        if not connected or key then
            return false
        end
        if button and since_key >= C.PAD_AFTER_KEY_S then
            return true
        end
        return pad ~= false
    end

    local since_key = math.huge
    local function read(dt: number)
        local inp = vise.input
        local connected = inp.pad_connected() == true
        local key, button = false, false
        if connected then
            for _, vk in KEYS do
                if inp.is_down(vk) then
                    key = true
                    break
                end
            end
            if not key then
                for _, b in BUTTONS do
                    if inp.pad_is_down(b) then
                        button = true
                        break
                    end
                end
                -- left stick only: a mapper may turn mouse movement into the right stick
                button = button or math.abs(inp.pad_axis("LX")) > 0.5 or math.abs(inp.pad_axis("LY")) > 0.5
            end
        end
        since_key = if key then 0 else since_key + dt
        local pad = V.pick_device(V.pad_last, connected, key, button, since_key)
        -- unplugging must not count as "the keyboard was used last"
        V.pad_last = if connected then pad else nil
        if pad ~= V.pad then
            V.pad = pad
            log("input: hints for " .. (if pad then "controller" else "keyboard"))
        end
    end

    local failed = false
    function V.update_device(dt: number)
        local ok, err = pcall(read, dt)
        if not ok and not failed then
            failed, V.pad = true, false
            log("input: device check failed, keyboard hints: " .. tostring(err))
        end
    end

    -- the label of a control (C.CONTROLS) for the device in use
    function V.label(name: string): string
        local c = C.CONTROLS[name]
        return if V.pad then c[2] else c[1]
    end
end
