local T = require("vise_test")

T.test("radio: prise de service classique et refus effectif d'un appel", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    local function pad(key)
        T.pad_press(key)
        T.wait(150)
    end
    T.wait(12000)
    T.press("F6")
    T.wait(300)
    pad("A") -- Service, selected by default while off duty
    pad("A") -- Go on duty
    pad("A") -- Patrol
    T.wait(600)
    T.equal(T.storage_read("leonida_responder").duty_mode, "patrol")
    pad("B") -- Return to the root, without rebuilding the radio
    pad("DPAD_DOWN")
    pad("DPAD_DOWN")
    pad("DPAD_DOWN")
    pad("DPAD_DOWN") -- wrap from Service to Central (past Settings and the MDT)
    pad("A") -- Central
    pad("DPAD_DOWN")
    pad("DPAD_DOWN")
    pad("A") -- Request a call
    T.wait(2000)
    T.logged("DISPATCH:")
    pad("DPAD_UP")
    pad("A") -- Decline, in the same radio
    T.wait(300)
    T.logged("10-4, appel reaffecte a une autre unite.")
    T.equal(T.log_count("panel: radio open"), 1)
    pad("DPAD_DOWN")
    pad("A") -- Request another call
    T.wait(2000)
    T.pad_hold("LB")
    T.wait(100)
    pad("DPAD_LEFT") -- Direct refusal while the radio is still open
    T.pad_release("LB")
    T.wait(300)
    T.equal(T.log_count("10-4, appel reaffecte a une autre unite."), 2)
    pad("A") -- Request a third call
    T.wait(2000)
    pad("DPAD_RIGHT") -- Direct accept while radio is open
    T.wait(350)
    T.equal(T.log_count("call accepted:"), 1)
    T.equal(T.log_count("panel: radio open"), 1)
    T.equal(T.log_count("panel radio failed"), 0)
end)
