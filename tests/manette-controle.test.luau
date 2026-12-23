-- Manette pendant un controle routier : la partie reprend avec une voiture deja arretee,
-- comme apres un rechargement du script, puis Y et les combinaisons agissent sur ce controle.
local T = require("vise_test")

local CAR, DRIVER = 50, 51
local TALK, ENDED = "stop key at stopped car", "DISPATCH: L'appel est termine."

local function hex(h: string): string
    return (h:gsub(".", function(c: string): string return string.format("%02x", string.byte(c)) end))
end

local function pad(key: string)
    T.pad_press(key)
    T.wait(500)
end

local function combo(held: string, key: string)
    T.pad_hold(held)
    T.wait(60)
    pad(key)
    T.pad_release(held)
    T.wait(60)
end

local function resume_stop()
    local saved = T.storage_read("leonida_responder")
    saved.on_duty_saved, saved.duty_mode, saved.session_ms, saved.callouts_enabled = true, "patrol", 0, false
    saved.work = { stop = { kind = "self", stage = "stopped", veh = hex(T.handle(CAR)), drv = hex(T.handle(DRIVER)),
        record = { name = "Alice Dupont", age = 29, address = "Key Lento", license = "Valid", registration = "Valid",
            insurance = "Valid", priors = {}, plate = "LP123", owner = "Alice Dupont", bac = 0, drugs = false } } }
    T.storage_seed("leonida_responder", saved)
    T.equal(T.reload("leonida_responder.luau"), 1)
    T.wait(2500)
    T.equal(T.storage_read("leonida_responder").on_duty_saved, true) -- le journal, limite a 16 lignes par tick, perd ce message
end

T.test("manette: Y parle au conducteur arrete, une seule fois par pression", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    T.wait(4000) -- la file d'ecriture du demarrage doit etre vide avant de toucher a la sauvegarde
    resume_stop()
    combo("LB", "Y")
    combo("RB", "Y")
    T.equal(T.log_count(TALK), 0, "LB + Y et RB + Y ne sont pas pour le mod")
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 60)
    T.wait(200)
    pad("Y")
    T.equal(T.log_count(TALK), 0, "au volant, Y reste au jeu")
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 0)
    T.wait(200)
    pad("Y")
    T.equal(T.log_count(TALK), 1)
end)

T.test("manette: LB + gauche termine le controle, RB + gauche non", function()
    resume_stop()
    combo("RB", "DPAD_LEFT")
    T.equal(T.log_count(ENDED), 0)
    combo("LB", "DPAD_LEFT")
    T.equal(T.log_count(ENDED), 1)
    combo("LB", "DPAD_LEFT")
    T.equal(T.log_count(ENDED), 1, "plus rien a terminer")
end)

T.test("manette: croix bas maintenue ouvre l'ordinateur de bord, une pression courte non", function()
    resume_stop()
    local computer = "panel: computer open"
    local before = T.log_count(computer)
    pad("DPAD_DOWN")
    T.equal(T.log_count(computer), before, "pression courte")
    T.pad_hold("DPAD_DOWN")
    local t0 = vise.time.clock()
    repeat
        T.wait(0)
        for _ = 1, 4000 do end
    until vise.time.clock() - t0 > 0.45
    T.pad_release("DPAD_DOWN")
    T.wait(300)
    T.equal(T.log_count(computer), before + 1, "croix bas maintenue")
    pad("B") -- fermer
    T.wait(300)
end)

T.test("manette: croix haut maintenue ouvre les renforts, une pression courte non", function()
    local radio = "panel: radio open"
    local before = T.log_count(radio)
    pad("DPAD_UP")
    T.equal(T.log_count(radio), before, "pression courte")
    -- la duree de maintien se mesure en temps reel, pas en temps de jeu simule
    local function hold_real(seconds: number)
        T.pad_hold("DPAD_UP")
        local t0 = vise.time.clock()
        repeat
            T.wait(0)
            for _ = 1, 4000 do end
        until vise.time.clock() - t0 > seconds
        T.pad_release("DPAD_UP")
        T.wait(300)
    end
    T.pad_hold("RB")
    T.wait(60)
    hold_real(0.45)
    T.pad_release("RB")
    T.wait(60)
    T.equal(T.log_count(radio), before, "RB + haut maintenu : les feux, pas les renforts")
    hold_real(0.45)
    T.equal(T.log_count(radio), before + 1, "croix haut maintenue")
end)
