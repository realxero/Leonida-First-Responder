-- La sauvegarde du mod part une valeur a la fois : chaque ecriture fait attendre l'image.
local T = require("vise_test")
local store = require("leonida_responder/technique/store")

local FRAME = 1 / 40
local KEYS = { "xp", "duty_pay", "reputation", "shift", "misconduct", "duty_mode", "on_duty_saved", "our_blips" }

local function on_disk(): number
    local n = 0
    for _, key in KEYS do
        if vise.storage.get(key) ~= nil then
            n += 1
        end
    end
    return n
end

T.test("sauvegarde: au chargement, tout part directement", function()
    store.set("avant", 1)
    T.equal(vise.storage.get("avant"), 1)
    store.remove("avant")
    T.equal(vise.storage.get("avant"), nil)
end)

T.test("sauvegarde: huit valeurs d'un coup, jamais deux ecritures dans une image", function()
    store.tick(FRAME)
    for i, key in KEYS do
        store.set(key, i)
    end
    T.equal(on_disk(), 0, "rien pendant l'image de l'action")
    T.equal(store.get("reputation"), 3, "la lecture rend deja la nouvelle valeur")
    local before, frames = 0, 0
    while on_disk() < #KEYS and frames < 400 do
        store.tick(FRAME)
        frames += 1
        local now = on_disk()
        T.truthy(now - before <= 1, "ecritures dans l'image " .. frames .. " : " .. (now - before))
        before = now
    end
    T.equal(on_disk(), #KEYS)
end)

T.test("sauvegarde: derniere valeur, copie, suppression", function()
    local list = { 1, 2 }
    store.set("liste", list)
    table.insert(list, 3) -- modifiee apres coup sans etre enregistree
    store.set("xp", 50)
    store.set("xp", 75)
    store.remove("duty_pay")
    T.equal(store.get("duty_pay"), nil)
    T.equal(#store.get("liste"), 2)
    for _ = 1, 400 do
        store.tick(FRAME)
    end
    T.equal(vise.storage.get("xp"), 75)
    T.equal(#vise.storage.get("liste"), 2)
    T.equal(vise.storage.get("duty_pay"), nil)
end)

T.test("sauvegarde: la fermeture du jeu ecrit tout ce qui attend", function()
    store.set("xp", 1234)
    store.set("shift", { arrests = 2 })
    store.remove("misconduct")
    store.flush()
    T.equal(vise.storage.get("xp"), 1234)
    T.equal(vise.storage.get("shift").arrests, 2)
    T.equal(vise.storage.get("misconduct"), nil)
end)
