local T = require("vise_test")

-- The callout API on its own: what a pack may send, how its calls join the dispatcher's lists.
local function world()
    local w = { hints = {}, busy = nil, on_duty = true }
    local C = { CALLOUTS = { { id = "traffic", title = "Infraction", brief = "x" } }, SWAT_CALLOUTS = {} }
    local V: any = { note = function() end }
    require("leonida_responder/technique/api")({
        C = C, V = V, log = function() end,
        hint = function(title, body) table.insert(w.hints, title .. ": " .. body) end,
        busy_kind = function() return w.busy end,
        status = function() return { on_duty = w.on_duty, busy = false, prisoners = 0, xp = 10, rank = "Officer" } end,
    })
    return w, C, V
end

local GOOD = {
    id = "porch", title = { en = "Package theft", fr = "Vol de colis" }, brief = "Someone takes packages.",
    on_foot = true, crime = "theft", weight = 1.2, moods = { stall = 0.3 },
    carry_item = { text = "three packages", arrest = true },
    twists = { { text = "Update.", record = { crime_arrest = true } } },
}

T.test("api: a pack's calls are checked, named after the pack and join the dispatcher", function()
    local _w, C, V = world()
    T.equal(C.CALLOUTS[1].pack, "builtin")
    local added, errors = V.register_callouts("demo", {
        GOOD,
        { id = "bad one", title = "x", brief = "y" },
        { id = "car", title = "Car", brief = "A car.", crime = "theft" },
        { id = "risk", title = "Armed", brief = "Armed man.", high_risk = true, record = { warrant = true } },
        { id = "rec", title = "R", brief = "R.", record = { cash = 5 } },
    })
    T.equal(added, 2)
    T.equal(#errors, 3)
    local k = C.CALLOUTS[2]
    T.equal(k.id, "demo:porch")
    T.equal(k.title, "Package theft") -- English when the language is unknown
    T.equal(k.more[1], "Someone takes packages.")
    T.equal(#C.SWAT_CALLOUTS, 1) -- the high-risk one is offered on SWAT duty too
    -- registering again replaces, unregistering removes
    T.equal(V.register_callouts("demo", { GOOD }), 1)
    T.equal(#C.CALLOUTS, 2)
    T.equal(#C.SWAT_CALLOUTS, 0)
    T.equal(V.unregister_callouts("demo"), 1)
    T.equal(#C.CALLOUTS, 1)
    T.equal(V.unregister_callouts("builtin"), 0) -- the built-in calls cannot be removed
    T.equal((V.register_callouts("builtin", { GOOD })), 0)
end)

T.test("api: offering a call, and the start and end of calls", function()
    local w, _C, V = world()
    V.register_callouts("demo", { GOOD })
    T.equal(V.api_offer("demo:porch"), true)
    T.equal(V.test.kind, "demo:porch")
    T.equal(V.api_offer("demo:nothing"), false)
    w.on_duty = false
    T.equal(V.api_offer("demo:porch"), false)
    w.on_duty = true
    w.busy = { id = "self" }
    V.api_tick(1) -- a stop you started yourself is not a call
    T.equal(V.api_status().call, "self")
    w.busy = { id = "demo:porch", title = "Package theft", pack = "demo" }
    V.api_tick(1)
    V.api_tick(2)
    T.equal(V.api_offer("demo:porch"), false) -- already on a call
    w.busy = nil
    V.api_tick(1)
    T.equal(V.api_status().busy, false)
end)

T.test("api: the real mod and the example pack, through vise.exports", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    T.wait(3000)
    T.logged("api: callout API version 1 offered")
    T.logged("callout pack example: 3 call(s) added")
    T.equal(T.log_count("api: pack example: "), 0) -- no call refused
    -- a reload of the mod starts it fresh: the pack registers again (registering twice only replaces)
    local before = T.log_count("callout pack example: 3 call(s) added")
    T.equal(T.reload("leonida_responder.luau"), 1)
    T.wait(3000)
    T.truthy(T.log_count("callout pack example: 3 call(s) added") > before)
end)

T.test("api: a pack's agencies and stations", function()
    local _w, C, V = world()
    C.AGENCIES = { { id = "klpd", name = "Key Lento Police Department" } }
    C.BUILTIN_STATIONS = {}
    local n, errs = V.register_agencies("demo", {
        { id = "hwy", name = { en = "Leonida Highway Patrol" }, short = "LHP", uniforms = { "KC Patrol" } },
        { id = "bad", name = "x", kind = "army" },
    })
    T.equal(n, 1)
    T.equal(#errs, 1)
    T.equal(C.AGENCIES[2].id, "demo:hwy")
    n, errs = V.register_stations("demo", {
        { id = "north", agency = "hwy", name = "Highway Patrol North", x = -2546, y = 7919, z = 10 },
        { id = "klpd2", agency = "klpd", x = 100, y = 100, z = 5 },
        { id = "lost", agency = "none", x = 1, y = 1, z = 1 },
        { id = "space", x = 99999, y = 0, z = 0 },
    })
    T.equal(n, 2)
    T.equal(#errs, 2)
    T.equal(C.BUILTIN_STATIONS[1].builtin, "demo:north")
    T.equal(C.BUILTIN_STATIONS[1].agency, "demo:hwy")
    T.equal(C.BUILTIN_STATIONS[2].agency, "klpd")
    T.truthy(V.stations_dirty)
    T.equal((V.register_stations("demo", {})), 0) -- registering again replaces
    T.equal(#C.BUILTIN_STATIONS, 0)
end)
