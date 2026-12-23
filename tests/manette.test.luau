-- Commandes Xbox jouees sur le vrai script : chaque pression part du bouton physique simule et
-- se verifie a son effet (natif appele, message du central, menu ouvert), pas sur une variable interne.
-- Les essais se suivent dans la meme partie : en service, patrouille classique.
local T = require("vise_test")

local PLAYER, CAR = 1, 50
local LIGHT_BAR = "VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE"
local LIGHTS_OFF, SIREN_OFF = "PATROUILLE: Lumieres eteintes.", "PATROUILLE: Sirene eteinte."
local SIREN_ON = "PATROUILLE: Lumieres et sirene allumees."
local LIGHTS_ON = "PATROUILLE: Feux allumes (modele 1), sirene eteinte."
local NO_CAR = "PATROUILLE: Montez d'abord dans une voiture de police."
local NO_PRISONER = "DISPATCH: Vous n'avez aucun prisonnier en attente de transport."
local STOP_TRIED = "ARRET DE CIRCULATION: Pas de voiture avec chauffeur juste devant vous."
local DECLINED = "CENTRAL: 10-4, appel reaffecte a une autre unite."
local RADIO, ACCEPTED = "panel: radio open", "call accepted:"
local WATCHED = { LIGHTS_ON, LIGHTS_OFF, SIREN_ON, SIREN_OFF, NO_CAR, NO_PRISONER, STOP_TRIED, DECLINED, RADIO, ACCEPTED,
    "siren: asked lights=", "stop key at" }

local function pad(key: string)
    T.pad_press(key)
    T.wait(150)
end

local function combo(held: string, key: string)
    T.pad_hold(held)
    T.wait(60)
    pad(key)
    T.pad_release(held)
    T.wait(60)
end

local function counts(): { [string]: number }
    local n = {}
    for _, text in WATCHED do
        n[text] = T.log_count(text)
    end
    return n
end

-- Joue `press`, attend, puis exige exactement ces nouveaux messages et aucun autre de la liste.
local function only(press: () -> (), expected: { [string]: number }, wait_ms: number?, what: string?)
    local before = counts()
    press()
    T.wait(wait_ms or 600)
    local after = counts()
    for _, text in WATCHED do
        T.equal(after[text] - before[text], expected[text] or 0, (what or "") .. " -> " .. text)
    end
end

local function in_car(yes: boolean)
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", if yes then CAR else 0)
    T.wait(200)
end

T.test("manette: hors service, les raccourcis de patrouille restent muets", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", PLAYER)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    T.wait(4000) -- la file d'ecriture du demarrage doit etre vide avant de toucher a la sauvegarde
    -- les appels spontanes du central sont coupes ici ; ils ont leur propre fichier de test
    local saved = T.storage_read("leonida_responder")
    saved.callouts_enabled = false
    T.storage_seed("leonida_responder", saved)
    T.equal(T.reload("leonida_responder.luau"), 1)
    T.wait(12000)
    for _, key in { "Y", "X", "DPAD_LEFT", "DPAD_RIGHT", "RB", "LB", "L3" } do
        only(function() pad(key) end, {}, 500, key)
    end
end)

T.test("manette: LB + bas ouvre la radio une seule fois, B la referme", function()
    only(function() combo("LB", "DPAD_DOWN") end, { [RADIO] = 1 })
    pad("A") -- Service
    pad("A") -- Prendre son service
    pad("A") -- Patrouille classique
    T.wait(600)
    T.equal(T.storage_read("leonida_responder").duty_mode, "patrol")
    pad("B")
    pad("B")
    T.wait(300)
    only(function() pad("DPAD_DOWN") end, {}, 400, "croix bas seule")
end)

T.test("manette: RB + haut et RB + bas a pied demandent une voiture", function()
    in_car(false)
    local bar = T.call_count(LIGHT_BAR)
    only(function() combo("RB", "DPAD_UP") end, { [NO_CAR] = 1 })
    only(function() combo("RB", "DPAD_DOWN") end, { [NO_CAR] = 1 })
    T.equal(T.call_count(LIGHT_BAR), bar)
end)

T.test("manette: RB + haut allume puis eteint les gyrophares", function()
    in_car(true)
    only(function() combo("RB", "DPAD_UP") end, { [LIGHTS_ON] = 1 }, 1200)
    T.fake("VEHICLE::IS_VEHICLE_SIREN_ON", "b", true)
    local last = T.calls(LIGHT_BAR, "h,i32,i32,i32")
    T.equal(last[#last][2], 1)
    only(function() combo("RB", "DPAD_UP") end, { [LIGHTS_OFF] = 1 }, 1200)
    T.fake("VEHICLE::IS_VEHICLE_SIREN_ON", "b", false)
    last = T.calls(LIGHT_BAR, "h,i32,i32,i32")
    T.equal(last[#last][2], 0)
end)

T.test("manette: RB + bas met la sirene puis la coupe en gardant les feux", function()
    only(function() combo("RB", "DPAD_DOWN") end, { [SIREN_ON] = 1 }, 2500)
    T.fake("VEHICLE::IS_VEHICLE_SIREN_ON", "b", true)
    local bar = T.calls(LIGHT_BAR, "h,i32,i32,i32")
    T.equal(bar[#bar][2], 1)
    local n = #bar
    only(function() combo("RB", "DPAD_DOWN") end, { [SIREN_OFF] = 1 }, 2500)
    T.equal(T.call_count(LIGHT_BAR), n, "couper la sirene ne touche pas la rampe")
    local muted = T.calls("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b")
    T.equal(muted[#muted][2], true)
    only(function() combo("RB", "DPAD_UP") end, { [LIGHTS_OFF] = 1 }, 1200)
    T.fake("VEHICLE::IS_VEHICLE_SIREN_ON", "b", false)
end)

T.test("manette: L3 une fois pour les feux, deux fois pour feux et sirene", function()
    -- le jeu bascule lui-meme la rampe a chaque L3 : une pression la laisse allumee, deux l'eteignent
    T.fake("VEHICLE::IS_VEHICLE_SIREN_ON", "b", true)
    local one = T.log_count("siren: asked lights=true sound=false")
    only(function() pad("L3") end, { ["siren: asked lights="] = 1 }, 1500, "L3")
    T.equal(T.log_count("siren: asked lights=true sound=false"), one + 1)
    local two = T.log_count("siren: asked lights=false sound=false")
    T.fake("VEHICLE::IS_VEHICLE_SIREN_ON", "b", false)
    in_car(false)
    only(function() pad("L3") end, {}, 1000, "L3 a pied")
    in_car(true)
    T.equal(T.log_count("siren: asked lights=false sound=false"), two)
    local both = T.log_count("siren: asked lights=true sound=true")
    only(function()
        pad("L3")
        pad("L3")
    end, { ["siren: asked lights="] = 1, [SIREN_ON] = 1 }, 1500, "L3 deux fois")
    T.equal(T.log_count("siren: asked lights=true sound=true"), both + 1)
end)

T.test("manette: RB + droite appelle le transport, RB + gauche reste libre pour VISE", function()
    only(function() combo("RB", "DPAD_RIGHT") end, { [NO_PRISONER] = 1 })
    only(function() combo("RB", "DPAD_LEFT") end, {})
end)

T.test("manette: LB + haut et croix gauche font ranger, sans se melanger aux feux", function()
    only(function() combo("LB", "DPAD_UP") end, { [STOP_TRIED] = 1 }, 1500)
    only(function() pad("DPAD_LEFT") end, { [STOP_TRIED] = 1 }, 1500)
    -- LB et RB tenus ensemble : LB l'emporte, une seule action part
    T.pad_hold("RB")
    only(function() combo("LB", "DPAD_UP") end, { [STOP_TRIED] = 1 }, 1500, "LB + RB + haut")
    only(function() combo("LB", "DPAD_RIGHT") end, {}, 600, "LB + RB + droite")
    T.pad_release("RB")
    T.wait(100)
end)

T.test("manette: un bouton maintenu ne se repete pas", function()
    T.pad_hold("RB")
    T.wait(60)
    only(function()
        T.pad_hold("DPAD_RIGHT")
        T.wait(1500)
        T.pad_release("DPAD_RIGHT")
    end, { [NO_PRISONER] = 1 })
    T.pad_release("RB")
    T.wait(100)
end)

T.test("manette: radio ouverte, aucun raccourci de jeu ne part", function()
    only(function() combo("LB", "DPAD_DOWN") end, { [RADIO] = 1 })
    for _, key in { "DPAD_UP", "DPAD_DOWN", "DPAD_RIGHT" } do
        only(function() combo("RB", key) end, {}, 700, "RB + " .. key)
    end
    only(function() pad("L3") end, {}, 900, "L3")
    only(function() pad("Y") end, {}, 400, "Y")
    only(function() pad("X") end, {}, 400, "X")
    only(function() pad("DPAD_LEFT") end, {}, 900, "gauche")
    only(function() combo("LB", "DPAD_UP") end, {}, 900, "LB + haut")
    only(function() combo("LB", "DPAD_LEFT") end, {}, 900, "LB + gauche sans appel")
    for _ = 1, 3 do
        pad("B")
    end
    T.wait(300)
    -- le menu ferme, les memes boutons reprennent leur role de jeu
    only(function() combo("RB", "DPAD_RIGHT") end, { [NO_PRISONER] = 1 })
end)
