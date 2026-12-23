local T = require("vise_test")
local new_rotation = require("leonida_responder/missions/dispatch_rotation")

local function fixture(places, saved)
    local storage = saved or {}
    local function load()
        return storage.value
    end
    local function save(value)
        -- The real storage serializes values; snapshot them to model a reload.
        local history = {}
        for i, entry in value.history do history[i] = table.clone(entry) end
        storage.value = { seed = value.seed, history = history }
    end
    local function new()
        return new_rotation({
            places = places, position = function() return 0, 0 end,
            min_distance = 300, max_distance = 1500,
            weight = function(k, night) return (k.weight or 1) * (if night then k.night or 1 else k.day or 1) end,
            load = load, save = save, entropy = function() return 42 end,
        })
    end
    return new, storage
end

T.test("dispatch: rotation remembers offered mission ids and changes seed on restart", function()
    local kinds = {}
    for i = 1, 10 do table.insert(kinds, { id = "call_" .. i, weight = 1 }) end
    local new, storage = fixture({})
    local rotation = new()
    local last = {}
    for _ = 1, 40 do
        local kind = rotation.choose("player", kinds, false)
        T.truthy(kind ~= nil)
        T.equal(table.find(last, kind.id), nil)
        rotation.record(kind, nil)
        table.insert(last, 1, kind.id)
        if #last > 4 then table.remove(last) end
    end
    local seed = storage.value.seed
    T.equal(#storage.value.history, 12)
    local restarted = new()
    T.truthy(storage.value.seed ~= seed)
    local kind = restarted.choose("player", kinds, false)
    T.equal(table.find(last, kind.id), nil)
end)

T.test("dispatch: avoid sites recently used and respect mission location restrictions", function()
    local places = {
        { "First shop", 400, 0, 3, "shop" },
        { "Second shop", 0, 600, 4, "shop" },
        { "Third shop", -800, 0, 5, "shop" },
        { "Wrong category", 500, 300, 6, "bank" },
        { "Too far", 2000, 0, 3, "shop" },
    }
    local new, _ = fixture(places)
    local rotation = new()
    local kind = { id = "shoplift", places = { "shop" }, require_place = true }
    local used = {}
    for _ = 1, 3 do
        local chosen, place = rotation.choose("player", { kind }, false)
        T.equal(chosen.id, "shoplift")
        T.truthy(place ~= nil)
        T.truthy(string.find(place.name, " shop") ~= nil)
        T.equal(used[place.name], nil)
        used[place.name] = true
        rotation.record(chosen, place)
        rotation = new() -- rotation survives reconnecting
    end
    local chosen, place = rotation.choose("player", { kind }, false)
    T.equal(chosen.id, "shoplift")
    T.truthy(used[place.name])
end)

T.test("dispatch: required sites never bypass distance constraints and local calls remain available", function()
    local new = fixture({ { "Local store", 90, 0, 2, "shop" }, { "Too close", 15, 0, 2, "bank" } })
    local rotation = new()
    local store = { id = "shoplift", require_place = true, places = { "shop" } }
    local bank = { id = "bank_alert", require_place = true, places = { "bank" }, shootout = { 5, 0 } }
    local local_call = { id = "pursuit", far = false }
    local kind, place = rotation.choose("player", { store }, false)
    T.equal(kind.id, "shoplift")
    T.equal(place.name, "Local store")
    T.equal(rotation.choose("player", { bank }, false), nil)
    local other, no_place = rotation.choose("player", { bank, local_call }, false)
    T.equal(other.id, "pursuit")
    T.equal(no_place, nil)
    T.equal(rotation.place("player", { "shop" }, false), nil)
end)

T.test("dispatch: exciting pursuits have a higher base chance while quieter calls remain possible", function()
    local new = fixture({})
    local rotation = new()
    local counts = { traffic = 0, pursuit = 0 }
    local kinds = { { id = "traffic", weight = 1 }, { id = "pursuit", weight = 1 } }
    for _ = 1, 500 do
        local kind = rotation.choose("player", kinds, false)
        counts[kind.id] += 1
    end
    T.truthy(counts.pursuit > counts.traffic)
    T.truthy(counts.traffic > 100)
end)

T.test("dispatch: actual catalogue increases coordinated and direct pursuits without removing other calls", function()
    local original,updated={},{}
    for _,kind in require("leonida_responder/missions/calls") do
        if table.find({"traffic","dui","stolen","pursuit","pursuit_join","accident"},kind.id) then
            local old=table.clone(kind)
            if old.id=="pursuit" then old.weight=1
            elseif old.id=="pursuit_join" then old.weight=1.65 end
            table.insert(original,old);table.insert(updated,kind)
        end
    end
    local function count(calls)
        local new=fixture({}); local rotation=new()
        local direct=0;local distinct={}
        for _=1,80 do
            local kind=rotation.choose("player",calls,false)
            if kind.start_pursuit then direct+=1 end
            distinct[kind.id]=true
        end
        local n=0;for _ in distinct do n+=1 end
        return direct,n
    end
    local before=count(original)
    local after,distinct=count(updated)
    T.truthy(after>before)
    T.truthy(after<70 and distinct>=5)
end)

T.test("dispatch: nearby compatible alternative wins over a recently used distant site", function()
    local new = fixture({
        { "Far shop", 550, 0, 3, "shop" },
        { "Near shop", 120, 0, 3, "shop" },
    })
    local rotation = new()
    local kind = { id = "shoplift", require_place = true, places = { "shop" } }
    local chosen, place = rotation.choose("player", { kind }, false)
    T.equal(place.name, "Far shop")
    rotation.record(chosen, place)
    local _, next_place = rotation.choose("player", { kind }, false)
    T.equal(next_place.name, "Near shop")
end)

T.test("dispatch: real SWAT catalogue chooses only high-risk calls with valid destinations", function()
    local calls = require("leonida_responder/missions/calls")
    local places = require("leonida_responder/missions/places")
    local state, allowed = nil, {}
    for _, kind in calls do
        if kind.high_risk == true or kind.shootout ~= nil then table.insert(allowed, kind) end
    end
    local rotation = new_rotation({
        places = places, position = function() return -2770.49, -6238.07 end,
        min_distance = 300, max_distance = 1500,
        weight = function(k) return k.weight or 1 end,
        load = function() return state end, save = function(value) state = value end,
        entropy = function() return 117 end,
    })
    local distinct = {}
    for _ = 1, 12 do
        local kind, place = rotation.choose("player", allowed, false)
        T.truthy(kind ~= nil and (kind.high_risk or kind.shootout ~= nil))
        if kind.require_place then T.truthy(place ~= nil) end
        distinct[kind.id] = true
        rotation.record(kind, place)
    end
    local count = 0
    for _ in distinct do count += 1 end
    T.truthy(count >= 5)
end)
