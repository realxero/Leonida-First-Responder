local T = require("vise_test")

-- The voice keys match tools/npc-lines.py (FNV-1a of the normalised English text).
T.test("npc voice: the same keys as the clip builder", function()
    local C: any = {}
    local V: any = { store = { get = function() return nil end, set = function() end } }
    require("leonida_responder/radio/npc_voice")({ C = C, V = V, log = function() end, call = function() return false end,
        valid = function() return true end, pos = function() return nil end, stop = function() return nil end })
    T.equal(V.npc_key("Of course, officer."), "1422f051")
    T.equal(V.npc_key("We argued, that's all. Nobody got touched."), "1775e01a")
    T.equal(V.npc_normalise("Seriously?  I didn't do anything wrong. (rolls their eyes)"), "Seriously? I didn't do anything wrong.")
    T.equal(V.npc_key(V.npc_normalise("Seriously?  I didn't do anything wrong. (rolls their eyes)")), "d4982220")
    T.equal(V.npc_normalise("*soupire* Long day..."), "Long day...")
end)

-- The real mod: a stop's action list, the one the radio and the computer share.
T.test("computer: the traffic stop's actions are listed for the computer and the radio alike", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    T.wait(2000)
    T.logged("npc voices:")
end)
