-- L'intervention en cours est gardee pour un rechargement du script, sans ecrire sur le disque a chaque seconde :
-- une ecriture attend le disque et fige le jeu si celui-ci est occupe.
local T = require("vise_test")

local function fixture(): (any, any)
    local world: any = { stop = nil, prisoners = {}, clock = 1000 }
    local C: any = { CALLOUTS = { { id = "speeding" } }, SELF_STOP = { id = "self" }, SESSION_GAP_MS = 60000 }
    local V: any = { session_stamp = nil }
    require("leonida_responder/technique/resume")({ C = C, V = V, GameUI = {}, log = vise.log, hint = function() end,
        call = function(name: string): (boolean, any)
            if name == "MISC::GET_GAME_TIMER" then
                return true, world.clock
            end
            return false, nil
        end,
        valid = function() return true end, is_dead = function() return false end,
        stop = function() return world.stop end, prisoners = function() return world.prisoners end })
    return V, world
end

-- une valeur posee par le test reste en place tant que le module n'ecrit pas
local function writes(key: string, f: () -> ()): boolean
    vise.storage.set(key, "temoin")
    f()
    return vise.storage.get(key) ~= "temoin"
end

T.test("reprise: une intervention inchangee n'est ecrite qu'une fois", function()
    local V, world = fixture()
    local function tick() V.save_work_tick(1.01) end
    world.stop = { kind = { id = "speeding" }, stage = "stopped", vehicle = T.handle(50), driver = T.handle(51),
        record = { name = "Alice Dupont", checked = false }, max_v = 31.4 }
    T.truthy(writes("work", tick), "premiere sauvegarde")
    T.equal(writes("work", tick), false, "rien n'a change")
    world.stop.record.checked = true
    T.truthy(writes("work", tick), "la fiche du conducteur a change")
    world.stop.max_v = 31.9
    T.equal(writes("work", tick), false, "meme vitesse a l'unite pres")
    world.stop.stage = "pursuit"
    T.truthy(writes("work", tick), "changement d'etape")
    T.equal(vise.storage.get("work").stop.stage, "pursuit")
    T.equal(V.unhex(vise.storage.get("work").stop.veh), T.handle(50))
    world.stop = nil
    T.truthy(writes("work", tick), "fin d'intervention")
    T.equal(vise.storage.get("work"), nil)
    T.equal(writes("work", tick), false, "toujours rien en cours")
end)

T.test("reprise: le trajet vers un appel ne s'ecrit pas a chaque seconde", function()
    local V, world = fixture()
    V.respond = { kind = { id = "speeding" }, place = { x = 1, y = 2, z = 3 }, timer = 0.0 }
    local n = 0
    for _ = 1, 30 do
        V.respond.timer += 1
        if writes("work", function() V.save_work_tick(1.01) end) then
            n += 1
        end
    end
    T.truthy(n <= 4, "ecritures en 30 s : " .. n)
end)

T.test("reprise: l'horodatage de session s'ecrit toutes les 40 s et suit une partie rechargee", function()
    local V, world = fixture()
    V.forget_uniform = function() end
    T.truthy(writes("session_ms", V.stamp_session))
    world.clock += 5000
    T.equal(writes("session_ms", V.stamp_session), false)
    world.clock += 35000
    T.truthy(writes("session_ms", V.stamp_session))
    T.equal(V.save_loaded, false)
    world.clock = 3000
    T.truthy(writes("session_ms", V.stamp_session), "retour en arriere : ecrit tout de suite")
    T.truthy(V.save_loaded)
    -- un rechargement du script juste avant la prochaine ecriture reste reconnu
    V.session_stamp, world.clock = 3000, 3000 + 39999 + 5000 + 8000
    T.truthy(V.same_session())
    V.session_stamp = 90000
    T.equal(V.same_session(), false)
end)
