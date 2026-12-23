-- Soutien aerien et rechargement du script : ni helicoptere, ni pilote, ni repere ne doivent rester dans le monde.
local T = require("vise_test")

local HELI, PILOT = "0x58FC7079F9A30ABA", "0x7D2042290C6283EF"

local function fixture(world: any): any
    local V: any = {
        ground_z = function(_, _, z) return z end, is_on_road = function() return true end, spawn_in_view = function() return false end,
        nearby_peds = function() return world.peds end, show_spawned_ped = function() end, keep_driver = function() end,
        same_session = function() return world.same_game end,
        hex = function(h: string): string return "x" .. h end,
        unhex = function(t: any): string? return if type(t) == "string" then string.sub(t, 2) else nil end,
        ai = function() return true end,
        delete_entity = function(h: string)
            world.at[h], world.model[h] = nil, nil
            table.insert(world.deleted, h)
            for _, list in { world.peds, world.cars } do
                local i = table.find(list, h)
                if i ~= nil then
                    table.remove(list, i)
                end
            end
            return true
        end,
        create_ped = function(_model, x, y, z)
            world.ask_ped = { x, y, z }
            return 1
        end,
    }
    local function call(name: string, _sig: string, ...: any): (boolean, any, any, any)
        local a = { ... }
        if name == "ENTITY::GET_ENTITY_FORWARD_VECTOR" then
            return true, 0, 1, 0
        elseif name == "ENTITY::GET_ENTITY_MODEL" then
            return true, world.model[a[1]]
        elseif name == "STREAMING::HAS_MODEL_LOADED" then
            return true, true
        elseif name == "VISE::_CREATE_VEHICLE" then
            world.ask_car = { a[2], a[3], a[4] }
            return true, 1
        elseif name == "PED::SET_PED_INTO_VEHICLE" then
            world.inside[a[1]] = a[2]
        end
        return true, nil
    end
    require("leonida_responder/renforts/air_support")({ V = V, log = vise.log, call = call, hint = function() end,
        pos = function(h: string)
            local p = world.at[h]
            if p ~= nil then
                return p[1], p[2], p[3]
            end
            return nil
        end,
        valid = function(h: any) return h ~= nil and world.at[h] ~= nil end, is_dead = function() return false end,
        vehicle_of = function(p: string) return world.inside[p] end, nearby_vehicles = function() return world.cars end,
        dist_between = function() return 50 end, stop = function() return world.stop end, on_duty = function() return true end,
        mark = function() world.blips += 1 return 7 end, remove_blip = function() world.blips -= 1 end })
    return V
end

local function new_world(): any
    return { peds = { "cop" }, cars = { "suspect_car" }, deleted = {}, inside = {}, blips = 0, same_game = true,
        at = { me = { 0, 0, 0 }, suspect_car = { 0, 30, 0 }, cop = { 14, -42, 0 } } :: any,
        model = { cop = PILOT, suspect_car = "0x1" } :: any,
        stop = { stage = "pursuit", vehicle = "suspect_car", driver = "suspect" } }
end

local function appear_ped(w: any)
    w.at.pilot, w.model.pilot = w.ask_ped, PILOT
    table.insert(w.peds, "pilot")
end

local function appear_heli(w: any)
    w.at.heli, w.model.heli = w.ask_car, HELI
    table.insert(w.cars, "heli")
end

local function run(V: any, times: number)
    for _ = 1, times do
        V.update_air_support("me", 0.2)
    end
end

T.test("helicoptere: en vol, le nettoyage retire appareil, pilote et repere", function()
    local w = new_world()
    local V = fixture(w)
    V.air_support_want = true
    run(V, 3)
    appear_ped(w)
    run(V, 2)
    appear_heli(w)
    run(V, 6)
    T.equal(V.air_support.phase, "flight")
    T.equal(w.blips, 1)
    T.equal(vise.storage.get("air_pending"), nil, "plus rien en attente une fois en vol")
    V.clear_air_support("me")
    T.equal(w.blips, 0)
    T.truthy(w.at.heli == nil and w.at.pilot == nil)
    T.truthy(w.at.cop ~= nil and w.at.suspect_car ~= nil, "les autres acteurs restent")
end)

T.test("helicoptere: demande encore en attente au rechargement, la nouvelle version la termine", function()
    local w = new_world()
    local V = fixture(w)
    V.air_support_want = true
    run(V, 3)
    appear_ped(w)
    run(V, 1) -- helicoptere demande, pas encore apparu
    T.truthy(w.ask_car ~= nil and w.at.heli == nil)
    V.clear_air_support("me") -- dernier geste de l'ancienne version
    T.equal(w.at.pilot, nil)
    local after = fixture(w) -- la nouvelle version
    appear_heli(w)
    run(after, 4)
    T.equal(w.at.heli, nil, "l'helicoptere arrive en retard est retire")
    T.truthy(w.at.cop ~= nil, "un policier deja la, au meme modele, reste")
    run(after, 45) -- le pilote, deja retire, n'est plus attendu au bout de 8 s
    T.equal(vise.storage.get("air_pending"), nil)
end)

T.test("helicoptere: une nouvelle partie oublie l'ancienne demande", function()
    local w = new_world()
    vise.storage.set("air_pending", { x = 14, y = -42, z = 0.8, peds = {}, cars = {} })
    w.same_game = false
    local V = fixture(w)
    run(V, 5)
    T.equal(#w.deleted, 0)
    T.equal(vise.storage.get("air_pending"), nil)
end)
