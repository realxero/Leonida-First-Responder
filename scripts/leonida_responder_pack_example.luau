-- Leonida First Responder: example callout pack.
--
-- A callout pack is its own script. It talks to the mod only through the public API (vise.exports and
-- vise.events), so it works without touching the mod's files. Copy this file, rename it and the PACK name,
-- and write your own calls. The fields are listed in CALLOUT-API.md.
--
-- Texts can be plain strings, or a table with one text per language (en, fr, es, zh-CN); the player's
-- language is used, English when it is missing.

local PACK = "example"

local CALLS = {
    {
        id = "porch_pirate",
        title = { en = "Package theft", fr = "Vol de colis", es = "Robo de paquetes" },
        brief = { en = "A resident's doorbell camera caught someone taking packages off porches.",
            fr = "La camera de sonnette d'un habitant a filme quelqu'un voler des colis devant les portes.",
            es = "La camara del timbre de un vecino grabo a alguien llevandose paquetes de los porches." },
        weight = 1.2, day = 1.4, night = 0.5, voice = "shoplift",
        on_foot = true, crime = "theft",
        moods = { stall = 0.3, flee_early = 0.2 }, warrant = 0.15, contraband = 0.1,
        carry_item = { text = { en = "three packages addressed to other people", fr = "trois colis adresses a d'autres personnes",
            es = "tres paquetes dirigidos a otras personas" }, arrest = true, theft = true, chance = 0.8 },
        twists = { { chance = 0.4, after = 25, record = { crime_arrest = true },
            text = { en = "Update: a second camera shows the same person. The owner wants to press charges.",
                fr = "Mise a jour : une deuxieme camera montre la meme personne. Le proprietaire porte plainte.",
                es = "Actualizacion: una segunda camara muestra a la misma persona. El dueno quiere denunciar." } } },
    },
    {
        id = "bail_jumper",
        title = { en = "Bail jumper", fr = "Fuite sous caution", es = "Fugitivo bajo fianza" },
        brief = { en = "A plate reader hit on a car registered to a man who skipped his court date.",
            fr = "Un lecteur de plaques a repere la voiture d'un homme qui ne s'est pas presente au tribunal.",
            es = "Un lector de placas detecto el auto de un hombre que no se presento al juicio." },
        weight = 1.0, night = 1.3, voice = "fugitive",
        record = { warrant = true },
        moods = { flee_early = 0.25, flee_late = 0.2, stall = 0.2 }, contraband = 0.2,
        twists = { { chance = 0.3, after = 15, mood = "flee_early",
            text = { en = "Update: the bondsman says he swore he would never go back to jail.",
                fr = "Mise a jour : le garant dit qu'il a jure de ne jamais retourner en prison.",
                es = "Actualizacion: el fiador dice que juro no volver nunca a la carcel." } } },
    },
    {
        id = "loud_party",
        title = { en = "Loud party", fr = "Fete bruyante", es = "Fiesta ruidosa" },
        brief = { en = "Neighbors report a party that has gone on for hours, and a guest picking fights.",
            fr = "Des voisins signalent une fete qui dure depuis des heures et un invite qui cherche la bagarre.",
            es = "Los vecinos reportan una fiesta que lleva horas y un invitado buscando pelea." },
        weight = 1.1, night = 2.5, day = 0.3, voice = "drunk",
        on_foot = true, crime = "drunk", drunk = true, other_party = true, arrest_chance = 0.35,
        places = { "bar" }, moods = { stall = 0.5 }, warrant = 0.05, contraband = 0.15,
        party_title = { en = "NEIGHBOR", fr = "VOISIN", es = "VECINO" },
        party_says = {
            guilty = { { en = "He shoved me down my own steps when I asked them to turn it down.",
                fr = "Il m'a pousse dans mes propres escaliers quand j'ai demande de baisser le son.",
                es = "Me empujo por mis propias escaleras cuando pedi que bajaran el volumen." } },
            clean = { { en = "It's just the noise. Nobody touched anybody, I just want to sleep.",
                fr = "C'est juste le bruit. Personne n'a touche personne, je veux seulement dormir.",
                es = "Es solo el ruido. Nadie toco a nadie, solo quiero dormir." } },
        },
    },
}

-- Register once the mod is up, and again whenever it reloads (its "ready" event): a reload starts it fresh.
local registered = false

local function register()
    if registered or vise.exports == nil or not vise.exports.has("leonida_responder.register_callouts") then
        return
    end
    local ok, added, errors = pcall(vise.exports.call, "leonida_responder.register_callouts", PACK, CALLS)
    if not ok then
        vise.log("callout pack " .. PACK .. ": " .. tostring(added))
        return
    end
    registered = true
    vise.log(string.format("callout pack %s: %d call(s) added", PACK, added or 0))
    for _, e in errors or {} do
        vise.log("callout pack " .. PACK .. ": " .. e)
    end
end

vise.events.on("leonida_responder:ready", function()
    registered = false
end)

-- An example of listening: say when one of this pack's calls ends.
vise.events.on("leonida_responder:call_ended", function(e)
    if type(e) == "table" and e.pack == PACK then
        vise.log(string.format("callout pack %s: %s ended after %d s", PACK, tostring(e.id), e.seconds or 0))
    end
end)

vise.on_tick(function()
    register()
end)
