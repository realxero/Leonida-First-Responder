-- Le vrai script, recharge pendant une poursuite avec soutien aerien : l'unite aerienne part avec l'ancienne version.
local T = require("vise_test")

local CAR, DRIVER = 50, 51

local function hex(h: string): string
    return (h:gsub(".", function(c: string): string return string.format("%02x", string.byte(c)) end))
end

T.test("rechargement: une poursuite reprend et son helicoptere est retire", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("ENTITY::GET_ENTITY_FORWARD_VECTOR", "v3", 0, 1, 0)
    T.fake("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "b", true)
    T.fake("PATH::IS_POINT_ON_ROAD", "b", true)
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", CAR) -- le suspect est au volant ; le simulateur repond pareil pour le joueur
    T.fake("VEHICLE::GET_VEHICLE_ENGINE_HEALTH", "f32", 1000)
    T.fake("VEHICLE::IS_VEHICLE_DRIVEABLE", "b", true)
    T.fake("ENTITY::GET_ENTITY_SPEED", "f32", 25)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    T.wait(4000) -- la file d'ecriture du demarrage doit etre vide avant de toucher a la sauvegarde
    local saved = T.storage_read("leonida_responder")
    saved.on_duty_saved, saved.duty_mode, saved.session_ms, saved.callouts_enabled = true, "patrol", 0, false
    saved.work = { stop = { kind = "self", stage = "pursuit", veh = hex(T.handle(CAR)), drv = hex(T.handle(DRIVER)) } }
    T.storage_seed("leonida_responder", saved)
    T.equal(T.reload("leonida_responder.luau"), 1)
    T.wait(12500)
    local function pad(key: string)
        T.pad_press(key)
        T.wait(150)
    end
    T.pad_hold("LB")
    T.wait(60)
    pad("DPAD_DOWN")
    T.pad_release("LB")
    T.wait(300)
    pad("DPAD_DOWN")
    pad("DPAD_DOWN")
    pad("A") -- Renforts
    for _ = 1, 5 do
        pad("DPAD_UP")
    end
    pad("A") -- Soutien aerien, cinquieme ligne en partant du bas
    T.wait(1500)
    T.logged("RADIO: Central : soutien aerien demande.")
    local before = T.log_count("air support: cleared")
    T.equal(T.reload("leonida_responder.luau"), 1)
    T.equal(T.log_count("air support: cleared"), before + 1, "l'ancienne version nettoie l'unite aerienne")
end)
