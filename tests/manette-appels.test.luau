-- Commandes Xbox jouees sur le vrai script : chaque pression part du bouton physique simule et
-- se verifie a son effet (natif appele, message du central, menu ouvert), pas sur une variable interne.
-- Ici : une offre du central en attente, et ce que chaque combinaison en fait.
local T = require("vise_test")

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

T.test("manette: appel propose, chaque combinaison garde son role", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 50)
    T.wait(4000) -- la file d'ecriture du demarrage doit etre vide avant de toucher a la sauvegarde
    local saved = T.storage_read("leonida_responder")
    saved.on_duty_saved, saved.duty_mode, saved.session_ms = true, "patrol", 0
    T.storage_seed("leonida_responder", saved)
    T.reload("leonida_responder.luau")
    T.wait(2500)
    T.equal(T.storage_read("leonida_responder").on_duty_saved, true) -- le journal, limite a 16 lignes par tick, perd ce message
    local function offered()
        local n = T.log_count("dispatch rotation:")
        for _ = 1, 120 do
            if T.log_count("dispatch rotation:") > n then
                T.wait(400)
                return
            end
            T.wait(500)
        end
        T.fail("aucun appel propose")
    end
    offered()
    only(function() combo("RB", "DPAD_RIGHT") end, { [NO_PRISONER] = 1 }, 600, "RB + droite n'accepte pas l'appel")
    only(function() combo("RB", "DPAD_LEFT") end, {}, 600, "RB + gauche ne refuse pas l'appel")
    only(function() combo("LB", "DPAD_LEFT") end, { [DECLINED] = 1 }, 600, "LB + gauche refuse")
    only(function() pad("DPAD_RIGHT") end, {}, 600, "plus rien a accepter")
    offered()
    only(function() combo("LB", "DPAD_RIGHT") end, { [ACCEPTED] = 1 }, 600, "LB + droite accepte")
    only(function() combo("LB", "DPAD_RIGHT") end, {}, 600, "accepte une seule fois")
    local ended = T.log_count("Intervention annulee.")
    only(function() combo("LB", "DPAD_LEFT") end, {}, 600, "LB + gauche termine l'intervention")
    T.equal(T.log_count("Intervention annulee."), ended + 1)
end)
