-- Leonida First Responder: play as a police officer in GTA VI (VISE Luau mod)
-- voice clips per character, 2026-12-17d (pursuit units patrol first) (scene map symbols)
--
-- Go on duty at your police station, take dispatch callouts, pull drivers over,
-- check licenses, search cars, write citations, chase suspects who run, arrest
-- them and drive them back to the station for booking. You earn XP and ranks.
--
-- Needs VISE 0.8.0 or newer on game build 1.0.2.1. Suspects and officers are spawned; a real driver from the traffic
-- is the fallback. Only natives with verified 1.0.2.1 signatures are called.
--
-- This file wires the modules in lib/ together (C constants, V shared state, M what a module is given) and runs the
-- tick. VISE refuses a script over 262144 bytes: a new system belongs in its own module, listed in mods.json.
--
-- Keyboard (hold Alt)          Controller (hold LB)
--   F6     police radio          LB + D-pad Down
--   Alt+P  go on / off duty      radio > Service
--   Alt+B  open backup menu      radio > Renforts
--   Alt+Y  accept a callout      LB + D-pad Right
--   Alt+R  pull over / stop      LB + D-pad Up
--   Alt+X  end current callout   LB + D-pad Left
--   Alt+T  call prisoner transport   RB + D-pad Right
--   A      emergency lights (AZERTY) L3 once in a car (or RB + D-pad Up)
--   Shift+A next light pattern       G = the game's own siren key
--   Alt+H  show / hide the HUD       (F4 menu; RB + D-pad Left opens it)
-- At a stopped car or a suspect, walk up and use the game's interact button on
-- the "PARLER" prompt. Everything is also in F4 -> Extensions & Custom Menus.

-- constants live in one table: Luau allows only 200 locals per function
local C: any = {}
-- mutable state of the newer features, for the same reason
local V: any = {}
-- The profile name VEHICLE::IS_VEHICLE_SEAT_FREE points at a different native (docs/natives-verified: "mislabeled",
-- the real one is 0x355B131B1FAD3E4E, h,i32->b). Called by hash, because by name it gave nonsense and the partner
-- took the player's seat (2026-12-12).
C.SEAT_FREE_NATIVE = "0x355B131B1FAD3E4E"

V.store = require("leonida_responder/technique/store")
V.locale = require("leonida_responder/langues/locale")
local GameUI = V.locale.game_ui(require("game_ui"))
-- Every map blip of this mod is kept in storage "our_blips" when it is made or
-- removed. Blips left over from an older version (a reload that did not remove
-- them, e.g. the locker's car mark) are removed on the first tick of the same
-- game session (V.sweep_blips); after a new game start the ids mean nothing.
do
    local make, drop = GameUI.blip, GameUI.remove_blip
    V.blip_ids = {} :: { [number]: boolean }
    local function save_ids()
        local t = {}
        for id in V.blip_ids do
            table.insert(t, id)
        end
        V.store.set("our_blips", t)
    end
    -- Own map symbols (leonida_responder/blips/<icon>.png): the picture rides in a blip
    -- style. Made on first use (so on the tick); false = failed, the plain marker stays.
    local styles: { [string]: any } = {}
    local function icon_style(icon: string): number?
        if styles[icon] == nil then
            local ok, style, why = pcall(function(): (number?, string?)
                local name = "lp_" .. icon
                local sprite, err = GameUI.map.sprite(name, { image = "leonida_responder/blips/" .. icon .. ".png", frame = "none" })
                if sprite == nil then
                    return nil, err
                end
                local look = { sprite = sprite, size = if string.find(icon, "_station") then 1.5 else 1.25 }
                local made = GameUI.map.style(name, { parent = C.BLIP_STYLE_WAYPOINT, sprite = sprite, size = look.size })
                if made ~= nil then
                    return made, "parent waypoint"
                end
                local plain, style_err = GameUI.map.style(name, look)
                return plain, if plain ~= nil then "parent default" else style_err
            end)
            styles[icon] = if ok and style ~= nil then style else false
            vise.log("leonida_responder: map symbol " .. icon .. ": "
                .. (if ok then tostring(style) .. " (" .. tostring(why) .. ")" else "error " .. tostring(style)))
        end
        return styles[icon] or nil
    end
    GameUI.blip = function(opts: any): (number?, string?)
        local style = if opts.icon ~= nil then icon_style(opts.icon) else nil
        if style ~= nil then
            opts = table.clone(opts)
            opts.style, opts.color, opts.scale = style, nil, nil -- a colour would tint the picture
        end
        local id, err = make(opts)
        if type(id) == "number" then
            V.blip_ids[id] = true
            save_ids()
        end
        return id, err
    end
    GameUI.remove_blip = function(id: number): boolean
        if V.blip_ids[id] then
            V.blip_ids[id] = nil
            save_ids()
        end
        return drop(id)
    end
    function V.sweep_blips(same_session: boolean)
        local old = V.store.get("our_blips")
        local n = 0
        if same_session and type(old) == "table" then
            for _, id in old do
                if type(id) == "number" and not V.blip_ids[id] then
                    pcall(drop, id)
                    n += 1
                end
            end
        end
        save_ids()
        if n > 0 then
            vise.log("leonida_responder: removed " .. n .. " map marker(s) left by an older version")
        end
    end
end
local MenuBridge = require("menu_bridge")
-- VISE 0.4.0 UI kit: the traffic stop page in the game's pause-menu look.
-- Without it (older VISE) the stop falls back to the plain list menu.
do
    local ok, kit = pcall(require, "ui_kit")
    V.UI = if ok then kit else nil
    if ok then V.locale.install_kit(kit) end
    if not ok then
        vise.log("leonida_responder: ui_kit not available, plain stop menu: " .. tostring(kit))
    end
end

-- ---------------------------------------------------------------------------
-- Tuning
-- ---------------------------------------------------------------------------

C.CALLOUT_MIN_S = 20 -- seconds between dispatch calls while free
C.CALLOUT_MAX_S = 50
C.CALLOUT_ACCEPT_S = 20 -- how long a dispatch call waits for you
C.PULLOVER_RANGE_M = 40 -- how close you must be to pull a callout car over
C.STATION_RADIUS_M = 30 -- duty toggle and booking radius around the station
C.PURSUIT_SPEED = 27.0 -- metres per second a fleeing car tries to hold
C.FLEE_SPEED = 40.0 -- speed the game itself hands to its flee mission
C.STYLE_NORMAL = 786603 -- driving style: obey traffic
C.STYLE_RUSHED = 1074528293 -- the old flee style (kept for a rollback): rushed, but it stops for the car ahead (flag 1)
-- Flee style, more aggressive (user wish 2026-12-11, untested): no stop for vehicles, swerves around cars,
-- empty cars and objects, may take the opposite lane (512), shortest path (2048), shortcuts (262144), changes lanes
-- around blockers (524288). Flag meanings are from community lists, not verified in this build.
C.STYLE_FLEE = 1074530860
-- suspect flight: the style of the game's own flee mission (Library Driving-calls.csv, dirtracermallrobbery)
C.STYLE_SUSPECT = 0x00100014
C.PULL_ASIDE_RIGHT_M = 4.0 -- how far right of its lane a stopped car parks
C.PULL_NEAR_M = 4.0 -- this close to the target counts as arrived
C.PULL_OK_RIGHT_M = 2.0 -- less than this to the right = still in the lane, steer once more
C.PURSUIT_LOST_M = 450 -- the suspect is lost beyond this distance...
C.PURSUIT_LOST_S = 12 -- ...for this many seconds
C.LOAD_IN_CAR_M = 12 -- a cuffed suspect gets in your car within this range

C.COLOR_RED = 0x333FC632
C.COLOR_YELLOW = 0x96085F9C
C.COLOR_WHITE = 0x41DD2EAF
-- VISE 0.3.2's game_ui defaults to BLIP_STYLE_DEBUG_PINK, which makes a blip but
-- draws nothing. The player waypoint style is the one the game draws.
C.BLIP_STYLE_WAYPOINT = 0x85C4987B

C.RANKS = {
    { xp = 0, name = "Cadet" },
    { xp = 250, name = "Officer I" },
    { xp = 500, name = "Officer II" },
    { xp = 750, name = "Officer III" },
    { xp = 1250, name = "Senior Officer" },
    { xp = 2500, name = "Corporal" },
    { xp = 3750, name = "Sergeant" },
    { xp = 5000, name = "Lieutenant" },
    { xp = 8000, name = "Captain" },
}

-- the dispatch calls are data: lib/leonida_responder/missions/calls.luau (fields explained there)
C.CALLOUTS = require("leonida_responder/missions/calls")

C.FIRST_NAMES = {
    "Marco", "Denise", "Tyrell", "Ashley", "Ramon", "Kayla", "Dwayne", "Brianna",
    "Hector", "Crystal", "Luis", "Tammy", "Andre", "Jolene", "Rico", "Shannon",
}
C.LAST_NAMES = {
    "Alvarez", "Boone", "Castillo", "Dupree", "Ellison", "Fuentes", "Garrity",
    "Holloway", "Ibarra", "Jessup", "Kowalski", "LaRue", "Mendez", "Nolan",
    "Ortega", "Pruitt", "Quintero", "Rourke", "Sandoval", "Tillman",
}
-- contraband found in a search, and whether it alone justifies an arrest
C.CONTRABAND = {
    { text = "une bouteille de rhum ouverte", arrest = false },
    { text = "un sachet de pilules sans ordonnance", arrest = true },
    { text = "une arme de poing non enregistree", arrest = true },
    { text = "une boite d'appareils electroniques voles", arrest = true },
    { text = "une pile de fausses pieces d'identite", arrest = true },
}

-- ---------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------

-- Park-Miller generator: every product stays below 2^53, so it is exact in a double
local rng_state = 20240611
local function rand(): number -- 0 <= r < 1
    rng_state = (rng_state * 16807) % 2147483647
    return (rng_state - 1) / 2147483646
end
local function rand_int(lo: number, hi: number): number
    return lo + math.floor(rand() * (hi - lo + 1))
end
local function pick(list: { any }): any
    return list[rand_int(1, #list)]
end

local function log(msg: string)
    vise.log("leonida_responder: " .. msg)
end
local MT = require("leonida_responder/technique/measure")({ C = C, V = V, log = log }) -- measurement only

local function call(name: string, sig: string, ...: any): (boolean, any, any, any)
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then
        return false, nil, nil, nil
    end
    return true, a, b, c
end

V.gone = {} :: { [string]: number } -- handles we deleted -> when
local function valid(h: any): boolean
    if type(h) ~= "string" or not vise.native.handle_valid(h) then
        return false
    end
    -- a deleted handle still finds the freed entity on 1.0.2.1: no native on it, not even DOES_ENTITY_EXIST.
    -- shortcut: forgotten after 30 s in case the game hands the same handle out again
    local t = V.gone[h]
    if t ~= nil and vise.time.clock() - t < 30 then
        return false
    end
    local ok, exists = call("ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    return ok and exists == true
end

local function handle_buf(h: string): buffer
    local b = buffer.create(16)
    buffer.writestring(b, 0, h)
    return b
end

-- Deletes a ped or car of ours: DELETE_VEHICLE / DELETE_PED, then DELETE_ENTITY, then _DELETE_ENTITY_DEFERRED
-- (skips the owner check, the entity may go a moment later). The first two zero the handle buffer when they worked;
-- after that the handle is never touched again. DELETE_ENTITY alone and the deferred one alone both left our shop
-- cars standing (2026-12-12).
function V.delete_entity(h: string): (boolean, any)
    if not valid(h) then
        return true, nil
    end
    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
    local ok_t, kind = call("ENTITY::GET_ENTITY_TYPE", "h->i32", h)
    local function try(name: string): boolean
        local b = handle_buf(h)
        if not pcall(vise.native.call, name, "buf->", b) or buffer.tostring(b) ~= string.rep("\0", 16) then
            return false
        end
        V.gone[h] = vise.time.clock()
        log("delete: " .. name .. ", gone")
        return true
    end
    if ok_t and kind == 2 and try("VEHICLE::DELETE_VEHICLE") then
        return true, nil
    elseif ok_t and kind == 1 and try("PED::DELETE_PED") then
        return true, nil
    elseif ok_t and kind == 3 and try("OBJECT::DELETE_OBJECT") then
        return true, nil
    elseif try("ENTITY::DELETE_ENTITY") then
        return true, nil
    end
    local ok, err = pcall(vise.native.call, "ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h)
    log("delete: deferred, type " .. tostring(kind))
    return ok, err
end

local function player_ped(): string?
    local ok, ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if ok and vise.native.handle_valid(ped) then
        return ped
    end
    return nil
end

local function pos(h: string): (number?, number?, number?)
    local ok, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if ok and type(x) == "number" then
        return x, y, z
    end
    return nil, nil, nil
end

local function dist(ax: number, ay: number, az: number, bx: number, by: number, bz: number): number
    local dx, dy, dz = ax - bx, ay - by, az - bz
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function dist_between(a: string, b: string): number
    local ax, ay, az = pos(a)
    local bx, by, bz = pos(b)
    if ax == nil or bx == nil then
        return math.huge
    end
    return dist(ax :: number, ay :: number, az :: number, bx :: number, by :: number, bz :: number)
end

local function vehicle_of(ped: string): string?
    local ok, veh = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if ok and valid(veh) then
        return veh
    end
    return nil
end

local function is_dead(ped: string): boolean
    local ok, dead = call("PED::IS_PED_DEAD_OR_DYING", "h,b->b", ped, true)
    return ok and dead == true
end

local function speed(h: string): number
    local ok, s = call("ENTITY::GET_ENTITY_SPEED", "h->f32", h)
    if ok and type(s) == "number" then
        return s
    end
    return 0
end

local function driver_of(veh: string): string?
    local ok, d = call("VEHICLE::GET_DRIVER_OF_VEHICLE", "h->h", veh)
    if ok and valid(d) then
        return d
    end
    return nil
end

-- is this ped police? (no logging; C.COP_GROUP is set further down at load)
local function is_cop_quiet(ped: string): boolean
    local ok_c, cop = pcall(vise.native.call, "PED::_IS_PED_A_COP", "h->b", ped)
    local ok_g, group = pcall(vise.native.call, "PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32", ped)
    local g = if ok_g and type(group) == "number" then group % 0x100000000 else -1
    return (ok_c and cop == true) or g == C.COP_GROUP % 0x100000000
end

-- Messages: small notices drawn by our own HUD (the game's hint box covers half
-- the screen). Newest on top, at most 3, each for `seconds`.
-- born: when it appeared (fade in); prompt: { key = C.CONTROLS name, label = "..." } shown under it
type Toast = { title: string, body: string?, lines: { string }, expires: number, born: number?, prompt: any? }
local toasts: { Toast } = {}
local clock_s = 0.0 -- seconds since the script started, advanced on the tick
C.TOAST_WRAP = 58 -- characters per line

local function wrap(text: string, width: number): { string }
    local lines: { string } = {}
    local line = ""
    for word in string.gmatch(text, "%S+") do
        if line == "" then
            line = word
        elseif #line + 1 + #word <= width then
            line ..= " " .. word
        else
            table.insert(lines, line)
            line = word
        end
    end
    if line ~= "" then
        table.insert(lines, line)
    end
    return lines
end

-- Controls as text: the controller chord while the pad is the device in use (V.pad), else the key.
C.CONTROLS = {
    shop_change = { "Enter", "A" },
    shop_pay = { "Space", "X" },
    shop_back = { "Backspace", "B" },
    shop_prev = { "Left", "LB" },
    shop_next = { "Right", "RB" },
    ui_ok = { "Enter", "A" },
    ui_back = { "Backspace", "B" },
    radio = { "F6", "LB + D-pad Down" },
    duty = { "Alt+P", "LB + D-pad Down" },
    accept = { "Alt+Y", "D-pad Right" },
    decline = { "Alt+N", "LB + D-pad Left" },
    stop = { "Alt+R", "D-pad Left" },
    talk = { "Alt+R", "Y" },
    computer = { "Alt+C", "Hold D-pad Down" },
    finish = { "Alt+X", "LB + D-pad Left" },
    transport = { "Alt+T", "RB + D-pad Right" },
    lights = { "Q", "L3" },
    pattern = { "Shift+Q", "RB + D-pad Up" },
    siren = { "G", "L3 twice" },
    command = { "Alt+G", "X" },
    backup = { "Alt+B", "LB + D-pad Down" },
    hud = { "Alt+H", "LB + D-pad Down" },
}

local function ctl(name: string): string
    local c = C.CONTROLS[name]
    return if V.pad then c[2] else c[1]
end

-- the game's own big hint box, kept for going on / off duty
local function banner(title: string, body: string, seconds: number)
    local _, err = GameUI.hint(title, body, seconds)
    if err then
        log(title .. ": " .. body .. " (hint box: " .. tostring(err) .. ")")
    end
end

local toast_titles_fr = {
    DISPATCH = "CENTRAL",
    PURSUIT = "POURSUITE",
    WARRANT = "MANDAT",
    ["VESTIAIRE"] = "VESTIAIRE",
    ["ARMURERIE"] = "ARMURERIE",
    ["GARAGE DE POLICE"] = "GARAGE DE POLICE",
}

-- Keep the original toast title for grouping and menu routing.
function V.display_toast_title(title: string): string
    local prefix, rest = string.match(title, "^(%u[%u ]*):%s*(.+)$")
    if prefix ~= nil and toast_titles_fr[prefix] ~= nil then
        return toast_titles_fr[prefix] .. " : " .. rest
    end
    return toast_titles_fr[title] or title
end

-- A message for the HUD. Without `seconds` it stays as long as it takes to read
-- (4-9 s by its length); `prompt` shows the button that answers it.
local function hint(title: string, body: string, seconds: number?, prompt: any?): Toast
    local _, words = string.gsub(title .. " " .. body, "%S+", "")
    local t: Toast = { title = title, body = body, lines = V.locale.wrap(V.locale.text(body), C.TOAST_WRAP), born = clock_s, prompt = prompt,
        expires = clock_s + (seconds or math.clamp(2.5 + words / 3.5, 4, 9)) }
    table.insert(toasts, 1, t)
    while #toasts > 3 do
        local last = #toasts
        -- A radio offer is actionable until dispatch closes it.
        table.remove(toasts, if toasts[last] == V.offer_toast then last - 1 else last)
    end
    log(title .. ": " .. body)
    if V.radio_message ~= nil then V.radio_message(t) end
    return t
end

-- ---------------------------------------------------------------------------
-- Saved state
-- ---------------------------------------------------------------------------

-- kind is "police" (city police station, blue shield) or "sheriff" (county
-- sheriff's department, gold star badge)
-- builtin is the id of a station that ships with the mod (nil for your own)
type Station = { x: number, y: number, z: number, kind: string, builtin: string?, name: string?, label: number?, agency: string? }

C.MAX_STATIONS = 32
C.SAME_SPOT_M = 40 -- two stations closer than this are the same station

-- Agencies, the stations that come with the mod and the impound lots: lib/leonida_responder/data/agencies.luau
local AGENCY_DATA = require("leonida_responder/data/agencies")
C.AGENCIES = AGENCY_DATA.agencies
C.BUILTIN_STATIONS = AGENCY_DATA.stations

local function as_station(v: any, kind: string?): Station?
    if type(v) == "table" and type(v.x) == "number" and type(v.y) == "number" and type(v.z) == "number" then
        local k = kind or v.kind
        return { x = v.x, y = v.y, z = v.z, kind = if k == "sheriff" then "sheriff" else "police" }
    end
    return nil
end

local function planar_dist(a: Station, b: Station): number
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-- built-in stations you removed in the menu stay removed
local function load_hidden_builtins(): { [string]: boolean }
    local hidden: { [string]: boolean } = {}
    local saved = V.store.get("hidden_builtin_stations")
    if type(saved) == "table" then
        for _, id in saved do
            if type(id) == "string" then
                hidden[id] = true
            end
        end
    end
    return hidden
end

local hidden_builtins = load_hidden_builtins()

local function load_stations(): { Station }
    local list: { Station } = {}
    for _, b in C.BUILTIN_STATIONS do
        if not hidden_builtins[b.builtin :: string] then
            table.insert(list, { x = b.x, y = b.y, z = b.z, kind = b.kind, builtin = b.builtin, name = b.name, label = b.label,
                agency = b.agency })
        end
    end
    local own: { Station } = {}
    local saved = V.store.get("stations")
    if type(saved) == "table" then
        for _, v in saved do
            local s = as_station(v, nil)
            if s ~= nil then
                table.insert(own, s)
            end
        end
    end
    -- version 0.1.0 saved one station under "station": keep it as a police station
    local old = as_station(V.store.get("station"), "police")
    if old ~= nil and #own == 0 then
        table.insert(own, old)
    end
    -- your own stations, minus any that sit on a built-in one
    for _, s in own do
        local dup = false
        for _, b in C.BUILTIN_STATIONS do
            if planar_dist(s, b) < C.SAME_SPOT_M then
                dup = true
            end
        end
        if not dup and #list < C.MAX_STATIONS then
            table.insert(list, s)
        end
    end
    return list
end

local function load_num(key: string): number
    local v = V.store.get(key)
    return if type(v) == "number" then v else 0
end


-- one-time fix (2026-12-11): a stray menu press saved a station at
-- (-2350.5, -5535.4); drop saved stations within 40 m of it once
local function remove_stray_station_once()
    if V.store.get("fix_stray_station_1") == true then
        return
    end
    V.store.set("fix_stray_station_1", true)
    local saved = V.store.get("stations")
    if type(saved) ~= "table" then
        return
    end
    local kept = {}
    local dropped = 0
    for _, st in saved do
        if type(st) == "table" and type(st.x) == "number" and type(st.y) == "number"
            and math.abs(st.x - (-2350.45)) < 40 and math.abs(st.y - (-5535.43)) < 40 then
            dropped += 1
        else
            table.insert(kept, st)
        end
    end
    if dropped > 0 then
        V.store.set("stations", kept)
        log(string.format("removed %d stray station(s) near (-2350, -5535)", dropped))
    end
end
remove_stray_station_once()

local stations: { Station } = load_stations()
local xp = load_num("xp")
local arrests = load_num("arrests")
local citations = load_num("citations")
local pursuits_won = load_num("pursuits_won")
local show_hud = V.store.get("show_hud") ~= false
local callouts_enabled = V.store.get("callouts_enabled") ~= false

local function rank_of(points: number): (string, number?)
    local name, next_xp = C.RANKS[1].name, nil
    for i, r in C.RANKS do
        if points >= r.xp then
            name = r.name
            next_xp = if C.RANKS[i + 1] then C.RANKS[i + 1].xp else nil
        end
    end
    return name, next_xp
end

local function add_xp(amount: number, why: string)
    local before = rank_of(xp)
    xp = math.max(0, xp + amount)
    V.store.set("xp", xp)
    local after = rank_of(xp)
    local sign = if amount >= 0 then "+" else ""
    -- duty pay goes with the XP (lib/leonida_responder/carriere/locker.luau)
    local cash = if V.earn ~= nil then V.earn(amount) else 0
    local money = if cash > 0 then string.format("  ·  +$%d", cash)
        elseif cash < 0 then string.format("  ·  -$%d", -cash) else ""
    -- the reason in the player's language first: the whole line, with its numbers, is not in the catalog
    hint("PATROUILLE", string.format("%s%d XP%s : %s", sign, amount, money, V.locale.text(why)), 6)
    if V.note ~= nil then
        V.note("xp", amount, cash)
    end
    if after ~= before then
        if amount >= 0 then
            hint("AVANCEMENT", "Vous avez ete promu a " .. after .. "!", 8)
        else
            hint("RETROMINATION", "Vous avez ete retrograde a " .. after .. ".", 8)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Live state
-- ---------------------------------------------------------------------------

type Item = { text: string, arrest: boolean, theft: boolean? }
type Record = {
    name: string,
    plate: string, -- shown "ABC D12"; spelled on the radio
    event_kind: string?, -- random traffic event the car was stopped for (redlight, speed, reckless)
    age: number,
    address: string,
    license: string, -- "Valid" | "Suspended" | "Expired" | "None"
    priors: { string },
    warrant: boolean,
    warrant_for: string?,
    stolen: boolean,
    owner: string, -- registered owner of the car
    registration: string, -- "Valid" | "Expired"
    insurance: string, -- "Valid" | "None"
    bac: number, -- blood alcohol, per cent
    dui: boolean, -- bac at or over the limit
    contraband: Item?, -- in the car
    carry: Item?, -- on the driver
    honest: boolean, -- answers questions truthfully
    nervous: boolean,
    evaded: boolean,
    checked: boolean, -- ID / license seen
    searched: boolean, -- car searched
    plate_run: boolean,
    breath_tested: boolean,
    frisked: boolean,
    crime: string?, -- calls on foot: "theft" | "drunk" | "disturbance" | "suspicious"
    crime_arrest: boolean?, -- the crime on foot alone justifies an arrest
}

type Stop = {
    kind: any, -- one of C.CALLOUTS, or the self-initiated stop
    stage: string, -- "locate" | "pursuit" | "halting" | "stopped"
    vehicle: string,
    driver: string,
    record: Record,
    blip: number?,
    prompt: any?,
    timer: number,
    lost_timer: number,
    boxed_timer: number,
    driver_out: boolean,
    ai_ok: boolean, -- a driving task (pull aside / flee) was handed to the driver
    ai_timer: number, -- seconds since that task was (re)issued
    held: boolean, -- BRING_VEHICLE_TO_HALT already applied
    pull: any, -- pull aside: start, heading, target, retried
    mood: string, -- "comply" | "flee_early" | "flee_late" | "stall"
    mood_done: boolean, -- the mood's surprise already happened
    stall_tries: number, -- pull-over attempts a "stall" driver ignored
    max_v: number, -- fastest the suspect car went in this pursuit
    slow_t: number?, -- seconds the fleeing car has been almost standing
    news_timer: number, -- seconds to the next dispatch update in a pursuit
    news_x: number?, -- where the last update saw the car
    news_y: number?,
    stype: string?, -- driver type (lib/leonida_responder/suspects/types.luau)
    foot: boolean?, -- a call on foot: vehicle = driver = the person (lib/leonida_responder/suspects/foot.luau)
    twist_done: boolean?, -- the call's twist (kind.twists) was told
    cited: { [string]: boolean }?, -- offences already cited in this stop (several tickets are possible)
    ticketed: boolean?,
    cuffed: boolean?, -- "Arrest" was chosen: cuffed on the spot, the stop stays open until "Placer en garde a vue"
    twist_timer: number?,
}

type Prisoner = {
    ped: string,
    stage: string, -- "cuffed" | "boarding" | "loading" | "in_car" | "escort" | "transport"
    task_timer: number?,
    blip: number?,
    timer: number,
    seat_try: number,
    name: string,
    case: any?, -- charges for court (lib/leonida_responder/carriere/career.luau)
}

local on_duty = false
-- A hot reload (new script version) must keep duty and the uniform state; a
-- game start must not. VISE 0.4.0 drops storage writes made in on_unload, so
-- the tick stamps the game timer (MISC::GET_GAME_TIMER, verified "->i32", ms
-- since the game started) every few seconds. On the first tick: the timer a
-- little above the stamp = same game (script reload); anything else = new game.
V.resume_duty = false -- decided on the first tick
V.saved_on_duty = V.store.get("on_duty_saved") == true
V.duty_mode = if V.saved_on_duty and V.store.get("duty_mode") == "swat" then "swat" else "patrol"
V.session_stamp = V.store.get("session_ms")
V.stamp_timer = 0.0
C.SESSION_GAP_MS = 60000
C.STAMP_EVERY_S = 5
for _, old in { "resume_duty", "hot_reload", "uniform_head_kept" } do
    V.store.remove(old)
end

V.resuming = false -- set while going back on duty after a reload
local saved_max_wanted = tonumber(V.store.get("duty_max_wanted")) or 5 -- restored at the end of a shift
local stop: Stop? = nil
local prisoners: { Prisoner } = {}

-- Blips fixed to an entity (BLIP_ADD_FOR_ENTITY) draw nothing in 1.0.2.1, while
-- coordinate blips do. So a moving target gets a coordinate blip that
-- update_targets moves with MAP::SET_BLIP_COORDS (verified "i32,v3->b").
V.followed = {} :: { [number]: string } -- blip id -> the entity it stays on
local function follow_blip(h: string, color: number, icon: string?): number?
    local x, y, z = pos(h)
    if x == nil then
        return nil
    end
    local id, err = GameUI.blip({ coords = { x = x, y = y, z = z }, style = C.BLIP_STYLE_WAYPOINT, color = color, icon = icon })
    log("target marker: " .. (if id ~= nil then "blip " .. tostring(id) else "failed: " .. tostring(err)))
    if id ~= nil then
        V.followed[id] = h
    end
    return id
end

local function move_blip(id: number?, h: string)
    if id == nil or not valid(h) then
        return
    end
    local x, y, z = pos(h)
    if x ~= nil then
        call("MAP::SET_BLIP_COORDS", "i32,v3->b", id, x, y, z)
    end
end

local offer: any = nil -- a dispatch call waiting to be accepted
local offer_timer = 0
local next_callout = 30
local station_blips: { [number]: number } = {} -- station index -> map blip id
local station_prompts: { [number]: any } = {} -- station index -> duty prompt
V.talk_open = false
local show_icons = V.store.get("show_station_icons") ~= false

-- HUD text and station icons, written on the tick and read by the render thread
local hud_lines: { string } = {}
-- fx, fy: the same point as screen fractions (the UI kit draws in its own units); klabel: its label in the kit
type IconDraw = { x: number, y: number, size: number, image: string, label: string, fx: number?, fy: number?, klabel: string?, d: number?, edge: boolean?, call: boolean? }
V.icon_draws = {}
-- the red on-screen marker over the suspect car (nil when none)
V.suspect_draw = nil
V.follow_accum = 0.0
V.screen_w, V.screen_h = 1920, 1080
-- The overlay draws in output pixels, but on LarpCity the game reports its own
-- 3840x2160 render target, so icons landed 1.5x too far right and down. The
-- player picks their resolution in the menu; 1 = trust the game.
C.SCREEN_PRESETS = { { w = 0, h = 0 }, { w = 1920, h = 1080 }, { w = 2560, h = 1440 }, { w = 3840, h = 2160 } }
V.saved_preset = V.store.get("icon_screen_preset")
V.screen_preset = if type(V.saved_preset) == "number" and C.SCREEN_PRESETS[V.saved_preset] ~= nil then V.saved_preset else 1
V.want_screen_read = false

local function screen_preset_name(): string
    local p = C.SCREEN_PRESETS[V.screen_preset]
    return if p.w == 0 then "Auto" else string.format("%dx%d", p.w, p.h)
end

-- queued from the menu / keys, run on the tick
local want_duty = false
local want_accept = false
local want_stop = false
local want_end = false
local want_transport = false
V.want_lights = false
V.want_siren = false
V.want_pattern = false
local want_add_station: string? = nil -- "police" | "sheriff"
local want_remove_station = false
V.want_restock = false
V.pending_confirm = nil
V.pending_confirm_until = 0.0

-- true on the second request for the same action within 5 s
local function confirm(action: string): boolean
    if V.pending_confirm == action and clock_s <= V.pending_confirm_until then
        V.pending_confirm = nil
        return true
    end
    V.pending_confirm = action
    V.pending_confirm_until = clock_s + 5
    return false
end
local want_callout_now = false

-- ---------------------------------------------------------------------------
-- Blips and prompts
-- ---------------------------------------------------------------------------

local function remove_blip(id: number?)
    if id ~= nil then
        V.followed[id] = nil
        GameUI.remove_blip(id)
    end
end

local function remove_prompt(p: any)
    if type(p) == "table" then
        pcall(function()
            p:remove()
        end)
    end
end

-- The map can only show the game's own blip icons, and no police icon is known
-- for 1.0.2.1, so stations get a coloured marker on the map (white = police,
-- yellow = sheriff) and our own shield / star badge on screen (see on_hud).
C.STATION_BLIP_SCALE = 1.6 -- bigger than the game's own markers, so ours stand out

-- A blip's name must be one of the game's text labels. Each station borrows the
-- label of the police impound lot nearest to it (impounds sit next to their
-- stations) and VISE::_SET_TEXT_LABEL gives that label the station's name, such
-- as "Key Lento Police Department". Places, label hashes and coordinates come
-- from VISE's world POI catalog (plugins/vise-menu/src/world_poi_catalog.hpp).
-- `full` replaces "<place> Police/Sheriff's Department" where that reads wrong.
C.IMPOUNDS = AGENCY_DATA.impounds
C.IMPOUND_MATCH_M = 600 -- a station takes the name of an impound this close

local function department(kind: string): string
    return if kind == "sheriff" then "Sheriff's Department" else "Police Department"
end

-- the impound that names a station, or nil when none is close enough
local function station_impound(s: Station): any
    if s.label ~= nil then return { label = s.label, full = s.name } end
    local best, best_d = nil, C.IMPOUND_MATCH_M
    for _, imp in C.IMPOUNDS do
        local dx, dy = s.x - imp.x, s.y - imp.y
        local d = math.sqrt(dx * dx + dy * dy)
        if d < best_d then
            best, best_d = imp, d
        end
    end
    return best
end

local function station_name(s: Station): string
    local imp = station_impound(s)
    if imp == nil then
        return department(s.kind)
    end
    return imp.full or (imp.place .. " " .. department(s.kind))
end

local set_labels: { number } = {} -- label hashes this script gave words

local function text_buffer(words: string): buffer
    local b = buffer.create(#words + 1) -- zero-filled, so the last byte is the NUL
    buffer.writestring(b, 0, words)
    return b
end

local function clear_station_labels()
    for _, hash in set_labels do
        pcall(vise.native.call, "VISE::_CLEAR_TEXT_LABEL", "u32->b", hash)
    end
    set_labels = {}
end

-- give every station's borrowed label the station's name (first station wins
-- when two share an impound)
local function set_station_labels()
    clear_station_labels()
    local used: { [number]: boolean } = {}
    for _, s in stations do
        local imp = station_impound(s)
        if imp ~= nil and not used[imp.label] then
            used[imp.label] = true
            local words = station_name(s)
            local ok, shown = pcall(vise.native.call, "VISE::_SET_TEXT_LABEL", "u32,buf->b", imp.label, text_buffer(words))
            if ok then
                table.insert(set_labels, imp.label)
            end
            log(string.format("map name %q: %s", words, if ok then tostring(shown) else "error " .. tostring(shown)))
        end
    end
end

local function clear_station_markers()
    for _, id in station_blips do
        remove_blip(id)
    end
    station_blips = {}
    for _, p in station_prompts do
        remove_prompt(p)
    end
    station_prompts = {}
end

local function refresh_station_blips()
    clear_station_markers()
    for i, s in stations do
        local id, err = GameUI.blip({
            coords = { x = s.x, y = s.y, z = s.z },
            style = C.BLIP_STYLE_WAYPOINT,
            color = if s.kind == "sheriff" then C.COLOR_YELLOW else C.COLOR_WHITE,
            scale = C.STATION_BLIP_SCALE,
            icon = if s.kind == "sheriff" then "sheriff_station" else "police_station",
        })
        if id ~= nil then
            station_blips[i] = id
            local imp = station_impound(s)
            if imp ~= nil then
                call("MAP::_BLIP_SET_TEXT_BY_HASH", "i32,u32->", id, imp.label)
            end
        end
        log(string.format("map marker %s at (%.1f, %.1f): %s", s.kind, s.x, s.y,
            if id ~= nil then "blip " .. tostring(id) else "failed: " .. tostring(err)))
    end
end

-- a save load can wipe script blips: put them back when one has gone
local function check_station_blips()
    for i, s in stations do
        local id = station_blips[i]
        local ok, bx, by = false, nil, nil
        if id ~= nil then
            ok, bx, by = call("MAP::GET_BLIP_COORDS", "i32->v3", id)
        end
        if not ok or type(bx) ~= "number" or math.abs(bx - s.x) > 5 or math.abs((by :: number) - s.y) > 5 then
            refresh_station_blips()
            return
        end
    end
end


local function save_stations()
    local list = {}
    for _, s in stations do
        if s.builtin == nil then -- built-in stations come from the mod, not the save
            table.insert(list, { x = s.x, y = s.y, z = s.z, kind = s.kind })
        end
    end
    V.store.set("stations", list)
    V.store.remove("station")
    local hidden = {}
    for id in hidden_builtins do
        table.insert(hidden, id)
    end
    table.sort(hidden)
    V.store.set("hidden_builtin_stations", hidden)
end

-- The search and the driver records: lib/leonida_responder/suspects/traffic.luau
local traffic_mod: any = require("leonida_responder/suspects/traffic")({
    C = C, V = V, MT = MT, rand = rand, rand_int = rand_int, pick = pick, log = log, call = call, valid = valid, pos = pos,
    vehicle_of = vehicle_of, is_dead = is_dead, speed = speed, driver_of = driver_of, is_cop_quiet = is_cop_quiet, hint = hint })
local mask_flags, tflags_text, nearby_vehicles, start_search = traffic_mod.mask_flags, traffic_mod.tflags_text, traffic_mod.nearby_vehicles, traffic_mod.start_search
local step_search, make_record, arrest_justified, citation_justified = traffic_mod.step_search, traffic_mod.make_record, traffic_mod.arrest_justified, traffic_mod.citation_justified

-- ---------------------------------------------------------------------------
-- Vehicle control
-- ---------------------------------------------------------------------------

local function hold_vehicle(veh: string)
    call("VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", veh, 10.0, 5, false, false)
    call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", veh, true)
end

-- engine off + handbrake. NOT SET_VEHICLE_UNDRIVEABLE: the game's AI makes a
-- driver leave an undriveable car and walk off.
local function lock_vehicle(veh: string)
    call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, false, true, true)
    call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", veh, true)
end

-- EXPERIMENTAL (user-approved 2026-12-11): driving AI for stops and pursuits.
-- Research signatures ("corroborated" in VISE 0.4.0 docs, not game-tested):
--   TASK_VEHICLE_DRIVE_TO_COORD      h,h,v3,f32,i32,u64,i32,f32,f32->
--   TASK_VEHICLE_MISSION_PED_TARGET  h,h,h,i32,f32,u32,f32,f32,b->  (mission 8 = flee)
--   TASK_VEHICLE_DRIVE_WANDER        h,h,f32,u32,b->
--   SET_BLOCKING_OF_NON_TEMPORARY_EVENTS / SET_PED_KEEP_TASK  h,b->
-- Each group switches itself off for the session after its first error.
V.ai_off = {} :: { [string]: boolean }

function V.ai(group: string, name: string, sig: string, ...: any): boolean
    if V.ai_off[group] then
        return false
    end
    local ok, err = pcall(vise.native.call, name, sig, ...)
    if not ok then
        V.ai_off[group] = true
        log("driving ai '" .. group .. "' off for this session: " .. name .. ": " .. tostring(err))
    end
    return ok
end

-- the driver ignores honking, crashes, being shot at: stays in the car
function V.keep_driver(drv: string, on: boolean)
    V.ai("keep", "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", drv, on)
    V.ai("keep", "PED::SET_PED_KEEP_TASK", "h,b->", drv, on)
end

-- right of the heading (fx, fy) is (fy, -fx)
function V.pull_target(x: number, y: number, fx: number, fy: number, ahead: number, right: number): (number, number)
    return x + fx * ahead + fy * right, y + fy * ahead - fx * right
end

-- metres (px, py) lies right of the line through (x, y) along (fx, fy)
function V.lateral(px: number, py: number, x: number, y: number, fx: number, fy: number): number
    return (px - x) * fy - (py - y) * fx
end

do -- sign check: a mistake here rejects the reload instead of steering into oncoming traffic
    local nx, ny = V.pull_target(0, 0, 0, 1, 10, 4)
    local ex, ey = V.pull_target(0, 0, 1, 0, 10, 4)
    assert(nx == 4 and ny == 10 and ex == 10 and ey == -4 and V.lateral(nx, ny, 0, 0, 0, 1) == 4
        and V.lateral(ex, ey, 0, 0, 1, 0) == 4, "pull aside: right side sign")
end

-- drive a little ahead and to the right of the lane, then stop there. A second call for
-- the same stop (s.pull.retried) only adds what is still missing to the right.
-- shortcut: measured against the heading at the start, so a bend skews it; road nodes would fix that.
function V.pull_aside(s: any): boolean
    local veh, drv = s.vehicle, s.driver
    local x, y, z = pos(veh)
    local p = s.pull
    local fx, fy, ahead, right
    if p ~= nil and p.retried then
        fx, fy, ahead = p.fx, p.fy, 10.0
        if x ~= nil then
            right = math.clamp(C.PULL_ASIDE_RIGHT_M - V.lateral(x :: number, y :: number, p.x, p.y, fx, fy), 0, C.PULL_ASIDE_RIGHT_M)
        end
    else
        local ok, hx, hy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", veh)
        if ok and type(hx) == "number" and type(hy) == "number" then
            fx, fy = hx, hy
        end
        ahead, right = math.clamp(speed(veh) * 2, 12, 30), C.PULL_ASIDE_RIGHT_M
    end
    if x == nil or fx == nil or right == nil then
        return false
    end
    local tx, ty = V.pull_target(x :: number, y :: number, fx, fy, ahead, right)
    if p ~= nil and p.retried then
        p.tx, p.ty = tx, ty
    else
        local v, yielding = speed(veh), V.yielding[veh] ~= nil
        -- standing or already sent to the kerb by yield: "not moved right" says nothing, never push it further
        s.pull = { x = x, y = y, fx = fx, fy = fy, tx = tx, ty = ty, skip = v < 2.0 or yielding }
        log(string.format("pull aside: from %.1f m/s, was yielding %s", v, tostring(yielding)))
    end
    V.keep_driver(drv, true)
    local done = V.ai("pull", "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
        drv, veh, tx, ty, z :: number, 8.0, 1, 0, C.STYLE_NORMAL, 2.5, 12.0)
    log(string.format("pull aside: task %s, target %.1f m ahead, %.1f m right", tostring(done), ahead, right))
    return done
end

-- drive away from the player on the game's flee mission; the far drive-to point and the
-- wander are only used when the mission native fails. `try` only counts for the log.
V.flee_tries = 0

function V.flee_far(veh: string, drv: string, me: string): boolean
    local x, y, z = pos(veh)
    local mx, my = pos(me)
    if x == nil or mx == nil then
        return false
    end
    local dx, dy = (x :: number) - (mx :: number), (y :: number) - (my :: number)
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1 then
        dx, dy, len = 1, 0, 1
    end
    local tx, ty = (x :: number) + dx / len * 350, (y :: number) + dy / len * 350
    return V.ai("flee_far", "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
        drv, veh, tx, ty, z :: number, C.FLEE_SPEED, 1, 0, C.STYLE_SUSPECT, 10.0, 12.0)
end

function V.flee(veh: string, drv: string, me: string, try: number?, quiet: boolean?): boolean
    local n = try or 0
    V.keep_driver(drv, true)
    local done = false
    done = V.ai("flee", "TASK::TASK_VEHICLE_MISSION_PED_TARGET", "h,h,h,i32,f32,u32,f32,f32,b->",
        drv, veh, me, 8, C.FLEE_SPEED, C.STYLE_SUSPECT, -1.0, -1.0, true)
    if not done then
        done = V.flee_far(veh, drv, me)
    end
    if not done then
        done = V.ai("wander", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", drv, veh, 30.0, C.STYLE_SUSPECT, false)
    end
    if not quiet then
        log(string.format("flee task (try %d): %s", n, tostring(done)))
    end
    return done
end

V.pending_drive = nil -- { veh, drv, wait }: a reseated driver, driven on shortly
V.drive_watch = nil -- { veh, drv, wait, tries }: a released car that must really get going

local function free_vehicle_and_driver(veh: string, drv: string)
    if valid(veh) then
        call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(veh))
    end
    if valid(drv) then
        call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(drv))
    end
end

-- every tick
function V.update_drive_on(dt: number)
    local pd = V.pending_drive
    if pd ~= nil then
        pd.wait -= dt
        if pd.wait <= 0 then
            V.pending_drive = nil
            if valid(pd.drv) and valid(pd.veh) and not is_dead(pd.drv) then
                log("order out: driver back in the car: " .. tostring(vehicle_of(pd.drv) == pd.veh))
                V.drive_on(pd.veh, pd.drv)
            end
        end
    end
    local w = V.drive_watch
    if w == nil then
        return
    end
    w.wait -= dt
    if w.wait > 0 then
        return
    end
    if not valid(w.veh) or not valid(w.drv) or is_dead(w.drv) then
        V.drive_watch = nil
        return
    end
    local v = speed(w.veh)
    if v >= 2 or w.tries >= 4 then
        log(string.format("drive on: done after %d retries, %.1f m/s", w.tries, v))
        V.drive_watch = nil
        free_vehicle_and_driver(w.veh, w.drv)
        return
    end
    w.tries += 1
    w.wait = 2.5
    log(string.format("drive on: car still at %.1f m/s, retry %d", v, w.tries))
    V.drive_on(w.veh, w.drv, w)
end

-- hand a released driver back to normal traffic. The engine and brake are
-- released first, the driver keeps the task, and V.update_drive_on checks that
-- the car really rolls (cars used to stay parked after the stop).
function V.drive_on(veh: string, drv: string, watch: any?)
    V.keep_driver(drv, false)
    if vehicle_of(drv) == veh then
        call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", veh, false)
        call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, true, true, false)
        V.ai("wander", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", drv, veh, 12.0, C.STYLE_NORMAL, false)
        V.ai("keep", "PED::SET_PED_KEEP_TASK", "h,b->", drv, true)
    end
    if watch == nil then
        V.drive_watch = { veh = veh, drv = drv, wait = 2.5, tries = 0 }
    end
end

local function release_vehicle(veh: string)
    if not valid(veh) then
        return
    end
    call("VEHICLE::SET_VEHICLE_UNDRIVEABLE", "h,b->", veh, false)
    call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", veh, false)
    call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, true, true, false)
end

-- ---------------------------------------------------------------------------
-- Ending a stop
-- ---------------------------------------------------------------------------

local function clear_stop(release: boolean)
    V.card = nil
    local s = stop
    if s == nil then
        return
    end
    if V.remember ~= nil then -- the same person and car keep this record (suspects/bolo.luau)
        V.remember(s.driver, s.record)
        if not s.foot then V.remember(s.vehicle, s.record) end
    end
    if V.clear_air_support ~= nil then V.clear_air_support(player_ped()) end
    if V.finish_incident_backups ~= nil then V.finish_incident_backups(s) end
    V.following = nil
    if V.searching ~= nil then
        V.searching = nil
        local me = player_ped()
        if me ~= nil then call("TASK::CLEAR_PED_TASKS", "h,b->", me, true) end
    end
    remove_blip(s.blip)
    remove_prompt(s.prompt)
    if V.talk_open then
        if V.stop_page ~= nil then
            V.close_stop_page()
        else
            if V.close_radio_dialog ~= nil then V.close_radio_dialog() end
            GameUI.close_menu()
        end
        V.talk_open = false
    end
    if release and s.cuffed then
        V.uncuff_ped(s.driver)
    end
    if V.party_end ~= nil then V.party_end(s) end -- the other person of a fight or domestic call
    if release and s.foot then
        V.release_foot(s)
    elseif release then
        release_vehicle(s.vehicle)
        if s.driver_out and valid(s.driver) and valid(s.vehicle) and not is_dead(s.driver) then
            call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.vehicle, 1)
            call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", s.driver, s.vehicle, -1)
            -- the seat change shows a frame or so later: drive on in a second
            V.pending_drive = { veh = s.vehicle, drv = s.driver, wait = 1.0 }
        elseif valid(s.driver) and valid(s.vehicle) and not is_dead(s.driver) then
            V.drive_on(s.vehicle, s.driver)
        end
    end
    -- the car was ours (mission entity): hand it back unless it is being driven on
    if not s.foot and s.vehicle ~= s.driver and valid(s.vehicle)
        and not (release and valid(s.driver) and not is_dead(s.driver)) then
        call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(s.vehicle))
    end
    stop = nil
    next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
end

-- ---------------------------------------------------------------------------
-- Prisoners
-- ---------------------------------------------------------------------------

-- EXPERIMENTAL: prisoners walk after you and get into your car by themselves.
-- AI task natives are not verified for 1.0.2.1; these two have research
-- signatures ("corroborated"): TASK_GO_TO_ENTITY "h,h,i32,f32,f32->" (ped,
-- target, duration ms or -1, stop distance, speed 1 walk / 2 run) and
-- TASK_ENTER_VEHICLE "h,h,i32,i32,f32,i32->" (ped, car, timeout ms, seat,
-- speed, flags). If either errors, prisoners stand frozen and are seated
-- directly, as before.
V.tasks_broken = false

local function task_call(name: string, sig: string, ...: any): boolean
    if V.tasks_broken then
        return false
    end
    local ok, err = pcall(vise.native.call, name, sig, ...)
    if not ok then
        V.tasks_broken = true
        log("prisoner tasks off for this session: " .. name .. ": " .. tostring(err))
    end
    return ok
end

local function prisoner_follow(p: Prisoner, me: string)
    local d = dist_between(me, p.ped)
    local speed = if d > 8 then 2.0 else 1.0
    task_call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", p.ped, me, -1, 2.0, speed)
end

local function take_into_custody(ped: string, name: string, case: any?)
    local car = vehicle_of(ped)
    if car ~= nil then
        call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", ped)
    end
    if V.tasks_broken then
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
    end
    -- ours now: a plain traffic ped went back to its own AI once seated, got
    -- out again and walked off (seen 2026-12-11). Keep it and make it ignore
    -- what happens around it.
    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    V.keep_driver(ped, true)
    V.cuff_ped(ped)
    local blip = follow_blip(ped, C.COLOR_YELLOW, "prisoner")
    table.insert(prisoners, {
        ped = ped, stage = "cuffed", blip = blip, timer = 0, seat_try = 1, name = name, task_timer = 0, case = case,
    })
end

local function free_prisoner(p: Prisoner)
    remove_blip(p.blip)
    V.uncuff_ped(p.ped)
    if valid(p.ped) then
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p.ped, false)
        V.keep_driver(p.ped, false)
        call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(p.ped))
    end
end

local function book_prisoner(p: Prisoner, by_transport: boolean, keep: boolean?)
    remove_blip(p.blip)
    if valid(p.ped) then
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p.ped, false)
        if keep then -- sits in the transport van and rides away with it
            call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(p.ped))
        else
            V.delete_entity(p.ped)
        end
    end
    arrests += 1
    V.store.set("arrests", arrests)
    if by_transport then
        add_xp(40, p.name .. " recupere par le transport des prisonniers")
    else
        add_xp(80, p.name .. " enregistre au commissariat")
    end
    V.booking_report(p.name, p.case, by_transport)
    V.note("booked", p.case)
end

-- ---------------------------------------------------------------------------
-- Talking to the driver
-- ---------------------------------------------------------------------------

-- "Arrest": the person is cuffed where they stand and the stop stays open (user wish 2026-12-13): the car can still be
-- searched, the person frisked and questioned. "Placer en garde a vue" (finish_with_arrest) then judges the arrest.
function V.cuff(s: Stop)
    if s.cuffed then
        return
    end
    V.following = nil
    s.cuffed = true
    local car = nil
    if not s.foot and not s.driver_out then
        if vehicle_of(s.driver) == nil then
            V.order_out(s)
        else
            -- pulled out by the officer (command module); V.update_leaving warps after 6 s if that fails
            car = s.vehicle
            V.keep_driver(s.driver, true)
            call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.vehicle, 1)
            s.driver_out, s.leaving = true, -5.0 -- the enter task runs up to 10 s
        end
    end
    V.cuff_ped(s.driver, car)
    V.say({ "j_custody", "custody" })
    hint("ARRESTATION", s.record.name .. " est menotte. Fouillez la voiture, fouillez-les et interrogez-les, puis placez-les en garde a vue.", 7)
end

local function finish_with_arrest(s: Stop)
    local r = s.record
    local case = nil
    if arrest_justified(r) then
        local bonus = if r.evaded then 40 else 0
        add_xp(100 + bonus, "arrestation legale de " .. r.name)
        V.note("arrest", true)
        case = V.make_case(r)
    else
        add_xp(-50, "arrestation injustifiee, " .. r.name .. " n'avait rien fait pour le justifier")
        V.note("arrest", false)
    end
    take_into_custody(s.driver, r.name, case)
    if not s.foot then
        V.last_arrest_car = s.vehicle -- a tow truck can still be called for it
        V.last_arrest_rec = r -- the tow judges the impound against it (carriere/booking.luau)
    end
    V.say({ "j_custody", "custody" })
    hint("ARRESTATION", r.name .. " est menotte et vous suit. Montez dans votre voiture, puis rejoignez le commissariat ou demandez un transport (" .. ctl("transport") .. ").", 9)
    clear_stop(false)
    -- the car stays where it is; leave it to the game
    if not s.foot then
        call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", handle_buf(s.vehicle))
    end
end

-- cuffed -> straight into the transport, without walking them to your car
function V.arrest_to_transport(s: Stop)
    finish_with_arrest(s)
    local p = prisoners[#prisoners] -- the one just taken into custody
    V.send_transport(p)
end

-- A citation no longer ends the stop (user wish 2026-12-13): several can be written, each offence once. The stop ends
-- with "Laisser repartir" / "Placer en garde a vue".
local function finish_with_citation(s: Stop, o: any)
    local r = s.record
    s.cited = s.cited or {}
    if s.cited[o.text] then
        hint("CONTRAVENTION", "Deja cite pour : " .. string.lower(o.text) .. ".", 4)
        return
    end
    s.cited[o.text] = true
    s.ticketed = true
    if o.applies(r, s.kind) then
        citations += 1
        V.store.set("citations", citations)
        local backed = o.proof == nil or (r :: any)[o.proof] == true
        add_xp(if backed then 50 else 35, string.format("Billet %d $ vers %s : %s", o.fine, r.name, string.lower(o.text)))
        V.note("ticket", true, backed)
    else
        add_xp(-10, string.format("ticket pour %s, %s le contestera", string.lower(o.text), r.name))
        V.note("ticket", false)
    end
    if arrest_justified(r) then
        hint("DISPATCH", "Attention : " .. r.name .. " aurait du etre arrete.", 6)
    end
    hint("CONTRAVENTION", string.format("Billet $%d ecrit : %s. Ecrivez davantage ou laissez-les partir.", o.fine, string.lower(o.text)), 5)
end

-- Jason clears the stop (10-98)
function V.radio_clear()
    V.say({ "j_clear", V.voice_pick("copy") })
end

local function finish_with_release(s: Stop)
    local r = s.record
    if arrest_justified(r) then
        add_xp(-25, "tu laisses " .. r.name .. " aller avec une raison pour les arreter")
        V.note("release", "bad")
    elseif s.ticketed then
        log("stop ended after the tickets (paid out when written)")
    elseif citation_justified(r, s.kind) then
        add_xp(5, "avertissement verbal pour " .. r.name)
        V.note("release", "warn")
    elseif s.kind.id == "self_foot" then
        log("stop anyone: released, nothing found") -- no XP: stopping passers-by is not a way to farm it
        V.note("release", "clean")
    else
        add_xp(15, "arret poli, " .. r.name .. " etait propre")
        V.note("release", "clean")
    end
    V.radio_clear()
    clear_stop(true)
end

-- out of the car and stay out: the driver's old drive task (kept with
-- SET_PED_KEEP_TASK) took them straight back in, so clear it and lock up
-- The driver gets out through the door (TASK_LEAVE_ANY_VEHICLE "h,i32,i32->", research signature, group
-- "leave": an error switches it off and the old warp is used). The doors are locked once the driver is out.
function V.warp_out(s: Stop)
    call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", s.driver)
    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", s.driver, false, false)
    call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.vehicle, 2)
    s.leaving = nil
end

function V.order_out(s: Stop)
    V.keep_driver(s.driver, true)
    s.driver_out = true
    if vehicle_of(s.driver) ~= nil and V.ai("leave", "TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", s.driver, 0, 0) then
        s.leaving = 0.0
        log("order out: the driver leaves through the door")
    else
        V.warp_out(s)
    end
end

-- every tick of a stop: waits for the driver to be out, then locks the doors (warp as the last resort)
function V.update_leaving(s: Stop, dt: number)
    if s.leaving == nil then
        return
    end
    s.leaving += dt
    if not valid(s.driver) or vehicle_of(s.driver) == nil then
        s.leaving = nil
        if valid(s.vehicle) then
            call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", s.vehicle, 2)
        end
        log("order out: the driver is out")
    elseif s.leaving > 5 then
        log("order out: the driver did not get out, warping")
        V.warp_out(s)
    end
end

-- a menu to open on the next tick (one menu closes before the next opens)
V.menu_next = nil

require("leonida_responder/controles/interactions")({ C = C, V = V, call = call, hint = hint, valid = valid, pos = pos, is_dead = is_dead,
    vehicle_of = vehicle_of, player_ped = player_ped, dist_between = dist_between, pick = pick, remove_prompt = remove_prompt, stop = function() return stop end })

-- The actions of a traffic stop: { label, enabled, run, page }. The radio's talk menu (open_talk_menu) and the
-- in-car computer (affichage/computer.luau) both use this list; `page` names the computer's own page for an
-- action that opens a sub menu on the radio (questions, tickets, vehicle search).
local open_talk_menu: () -> ()
function V.stop_actions(s: Stop): { any }
    local r = s.record
    local list: { any } = {
        { label = "Demander le permis et les papiers", run = function()
            r.checked = true
            hint("VERIFICATION DU CONDUCTEUR", V.id_text(r), 12)
            V.show_license(r, s.driver)
            V.radio_id(r)
        end },
        { label = "Verifier la plaque", run = function() V.run_plate(r) end },
        { label = "Poser des questions", page = "questions", run = function()
            V.menu_next = function() V.questions_menu(s) end
        end },
        { label = "Test d'alcoolemie", run = function() V.breath_test(r) end },
        { label = "Test de depistage", run = function() V.drug_test(r) end },
        { label = "Palper le conducteur", enabled = s.driver_out, run = function() V.frisk(r) end },
        { label = "Fouiller le vehicule", enabled = s.driver_out, page = "search", run = function()
            V.menu_next = function() V.vehicle_search_menu(s, open_talk_menu) end
        end },
        { label = "Faire sortir du vehicule", enabled = not s.driver_out, run = function()
            if V.type_stays_in(s) then
                hint("ARRET DE CIRCULATION", r.name .. " refuse de sortir. Endommager la voiture ou les menotter.", 5)
            else
                V.order_out(s)
                hint("ARRET DE CIRCULATION", r.name .. " sort de la voiture.", 5)
            end
        end },
        { label = "Dresser une contravention", page = "tickets", run = function()
            V.menu_next = function() V.citation_menu(s) end
        end },
        { label = if s.cuffed then "Placer en garde a vue" else "Arreter", run = function()
            if s.cuffed then
                finish_with_arrest(s)
            else
                V.cuff(s)
                V.menu_next = open_talk_menu
            end
        end },
        { label = if s.ticketed then "Terminer et laisser repartir" else "Laisser repartir", run = function()
            finish_with_release(s)
        end },
        { label = V.follow_label(s), enabled = s.driver_out and not s.cuffed, run = function() V.follow_toggle(s) end },
    }
    if s.cuffed then
        table.insert(list, { label = "Demander un transport de detenus", run = function() V.arrest_to_transport(s) end })
        table.insert(list, { label = "Retirer les menottes", run = function()
            V.uncuff(s)
            V.menu_next = open_talk_menu
        end })
    end
    for _, a in list do
        if a.enabled == nil then a.enabled = true end
    end
    return list
end

-- a ticket on any stop (the computer's ticket page)
function V.write_ticket(s: Stop, o: any)
    finish_with_citation(s, o)
end

open_talk_menu = function()
    local s = stop
    if s == nil or s.stage ~= "stopped" or V.talk_open then
        return
    end
    if s.foot then
        V.open_foot_menu(s)
        return
    end
    -- Driver controls use the handheld radio; vehicle and foot actions retain their original callbacks.
    local actions = V.stop_actions(s)
    local rows = {}
    for _, a in actions do
        table.insert(rows, if a.enabled then a.label else { text = a.label, enabled = false })
    end
    local ok, err = V.radio_dialog("CONTROLE ROUTIER", rows, {
        valid = function() return stop == s and s.stage == "stopped" end,
        reopen = open_talk_menu,
        on_select = function(index: number)
            V.talk_open = false
            local cur = stop
            if cur == nil or cur ~= s then
                return
            end
            local a = actions[index]
            if a ~= nil and a.enabled then a.run() end
        end,
        on_cancel = function()
            V.talk_open = false
        end,
    })
    if ok then
        V.talk_open = true
    else
        log("talk menu: " .. tostring(err))
    end
end
V.open_talk_menu = open_talk_menu


-- Patrol HUD, messages and screen markers (drawn by the UI kit): lib/leonida_responder/affichage/hud.luau
require("leonida_responder/commandes/device")({ C = C, V = V, log = log }) -- which hints: pad or keyboard
require("leonida_responder/affichage/ownui")({ V = V, log = log })
-- ID photos taken during the face close-up (needs the leonida_ui plugin): lib/leonida_responder/affichage/photo.luau
require("leonida_responder/affichage/photo")({ C = C, V = V, log = log })
require("leonida_responder/affichage/hud")({ C = C, V = V, log = log, toasts = toasts, clock_s = function() return clock_s end, show_hud = function() return show_hud end, icon_draws = function() return V.icon_draws end })


-- The traffic stop page: lib/leonida_responder/affichage/stop_page.luau
require("leonida_responder/affichage/stop_page")({
    C = C, V = V, log = log, valid = valid, wrap = wrap, hint = hint, finish_with_arrest = finish_with_arrest,
    finish_with_citation = finish_with_citation, finish_with_release = finish_with_release, open_talk_menu = open_talk_menu,
    stop = function(): any return stop end })

-- The in-car computer for the person you stopped (Alt+C / hold D-pad Down): lib/leonida_responder/affichage/computer.luau
require("leonida_responder/affichage/computer")({ C = C, V = V, log = log, hint = hint,
    stop = function(): any return stop end })

-- ---------------------------------------------------------------------------
-- Starting stops and pursuits
-- ---------------------------------------------------------------------------

C.SELF_STOP = { id = "self", title = "Controle routier", flee = 0.1, warrant = 0.08, contraband = 0.2 }

-- How the suspect reacts (2026-12-11, "the NPCs do nothing"): rolled per stop
-- from the call's flee chance.
--   flee_early: runs as soon as it sees police lights within C.SPOT_M, or at the pull-over
--   flee_late : pulls over, then floors it when the officer walks up to the car
--   stall     : ignores the pull-over until the siren sounds (or the 3rd try)
--   comply    : pulls over and waits
C.SPOT_M = 45
C.FLOOR_IT_M = 7

local function is_high_risk_call(kind: any): boolean
    return kind.high_risk == true or kind.shootout ~= nil
end

C.SWAT_CALLOUTS = {}
for _, kind in C.CALLOUTS do
    if is_high_risk_call(kind) then
        table.insert(C.SWAT_CALLOUTS, kind)
    end
end

function V.call_allowed_on_duty(kind: any): boolean
    return V.duty_mode ~= "swat" or is_high_risk_call(kind)
end

-- a call by weight (C.CALLOUTS[i].weight, default 1); `night` / `day` scale it
-- by the game clock (CLOCK::GET_CLOCK_HOURS, verified "->i32"; night 21-5 h)
function V.kind_weight(k: any, night: boolean): number
    local w = k.weight or 1
    if night then
        w *= k.night or 1
    else
        w *= k.day or 1
    end
    return w
end

function V.pick_kind(me: string?): (any, any)
    local kinds = if V.duty_mode == "swat" then C.SWAT_CALLOUTS else C.CALLOUTS
    local ok_h, hour = call("CLOCK::GET_CLOCK_HOURS", "->i32")
    local night = ok_h and type(hour) == "number" and (hour >= 21 or hour < 5)
    return V.dispatch_rotation.choose(me, kinds, night)
end

-- A call can change on the way (kind.twists: { chance, after, text, record,
-- mood }): dispatch passes on a new report, the record or mood changes. One per
-- call, while the suspect is being located, after `after` seconds (default 20).
function V.update_twist(s: Stop, dt: number)
    if s.twist_done or s.stage ~= "locate" or type(s.kind.twists) ~= "table" then
        return
    end
    s.twist_timer = (s.twist_timer or 0) + dt
    for _, t in s.kind.twists do
        if s.twist_timer >= (t.after or 20) then
            s.twist_done = true
            if rand() < (t.chance or 0.3) then
                if type(t.record) == "table" then
                    for k, v in t.record do
                        (s.record :: any)[k] = v
                    end
                end
                if t.mood ~= nil then
                    s.mood = t.mood
                end
                log("call twist: " .. t.text)
                hint("DISPATCH", t.text, 7)
            end
            return
        end
    end
end

function V.roll_mood(kind: any): string
    if V.force_mood ~= nil then -- a test call chose it
        local m = V.force_mood
        V.force_mood = nil
        if C.TYPES[m] ~= nil then -- a test call chose a driver type
            V.force_type = m
            return C.TYPES[m].moods[1]
        end
        return m
    end
    local mo = kind.moods
    if type(mo) == "table" then
        local r = rand()
        for _, m in { "flee_early", "flee_late", "stall" } do
            r -= mo[m] or 0
            if r < 0 then
                return m
            end
        end
        return "comply"
    end
    local f = kind.flee or 0
    local r = rand()
    if r < f * 0.55 then
        return "flee_early"
    elseif r < f then
        return "flee_late"
    elseif r < f + 0.18 then
        return "stall"
    end
    return "comply"
end

-- Lethal force (2026-12-11): a suspect or prisoner who dies within
-- C.SHOT_WINDOW_S of the player firing (PED::IS_PED_SHOOTING, verified "h->b")
-- and within C.SHOT_RANGE_M counts as shot by the player. Only a fleeing suspect
-- with a warrant is a reviewable shooting; anything else (stopped, pulling over,
-- in custody, no warrant) is misconduct: an XP and reputation penalty.
C.SHOT_WINDOW_S = 4
C.SHOT_RANGE_M = 120
C.SUSPEND_S = 300
V.last_shot = nil :: number?
V.suspended_until = 0
V.misconduct = V.store.get("misconduct")
if type(V.misconduct) ~= "number" then
    V.misconduct = 0
end
function V.shot_by_player(me: string, victim: string): boolean
    return V.last_shot ~= nil and clock_s - (V.last_shot :: number) <= C.SHOT_WINDOW_S
        and dist_between(me, victim) <= C.SHOT_RANGE_M
end
function V.use_of_force(me: string, stage_in: string, r: any)
    if stage_in == "armed_fight" or stage_in == "armed_run" then
        -- an armed suspect who attacked or ran: the shooting is reviewed, but it is no misconduct
        log("use of force: armed suspect, reviewed")
        add_xp(-100, "recours a la force a l'etude")
        V.note("force", "review")
        hint("AFFAIRES INTERNES", "Un suspect arme a ete abattu apres avoir attaque ou pris la fuite. Le tournage est en cours de revision.", 8)
        return
    end
    local stage = if stage_in == "foot_chase" then "pursuit" else stage_in
    if stage == "pursuit" and r ~= nil and r.warrant then
        log("use of force: fleeing suspect with a warrant, reviewed")
        add_xp(-100, "recours a la force a l'etude")
        V.note("force", "review")
        hint("AFFAIRES INTERNES", "Un suspect en fuite muni d'un mandat d'arret a ete abattu. Le tournage est en cours de revision.", 8)
        return
    end
    V.misconduct += 1
    V.store.set("misconduct", V.misconduct)
    log(string.format("use of force: unjustified (stage %s), misconduct %d", stage, V.misconduct))
    local why = if stage == "custody" then "Un detenu est mort sous votre garde."
        elseif stage == "pursuit" then "Vous avez tire sur un suspect en fuite qui ne presentait pas de menace mortelle."
        else "Vous avez tire sur un suspect qui ne presentait pas de menace."
    add_xp(-500, "recours injustifie a la force meurtriere")
    V.note("force", "bad")
    hint("AFFAIRES INTERNES", why .. " Penalite d'XP et de reputation.", 10)
end

-- Reputation, evidence in court, shift report: lib/leonida_responder/carriere/career.luau
require("leonida_responder/carriere/career")({ C = C, V = V, log = log, hint = hint, add_xp = add_xp })
-- Impound judgement and the arrest report at booking: lib/leonida_responder/carriere/booking.luau
require("leonida_responder/carriere/booking")({ C = C, V = V, log = log, hint = hint, add_xp = add_xp })

-- World records and BOLOs for suspects who got away: lib/leonida_responder/suspects/bolo.luau
require("leonida_responder/suspects/bolo")({ C = C, V = V, log = log, hint = hint, valid = valid, is_dead = is_dead,
    dist_between = dist_between, vehicle_of = vehicle_of, add_xp = add_xp,
    clock = function(): number return clock_s end, stop = function(): any return stop end })

-- The public callout API for callout packs (vise.exports / vise.events): lib/leonida_responder/technique/api.luau
require("leonida_responder/technique/api")({ C = C, V = V, log = log, hint = hint,
    busy_kind = function(): any
        if stop ~= nil then return stop.kind end
        for _, b in { V.respond, V.scene, V.shootout, V.search, V.sp } do
            if b ~= nil and b.kind ~= nil then return b.kind end
        end
        return nil
    end,
    status = function(): any
        return { on_duty = on_duty, busy = stop ~= nil or V.respond ~= nil or V.scene ~= nil or V.shootout ~= nil,
            prisoners = #prisoners, xp = xp, rank = (rank_of(xp)) }
    end })

local function begin_stop(kind: any, veh: string, drv: string, stage: string)
    local blip = follow_blip(veh, C.COLOR_RED, "suspect")
    stop = {
        kind = kind, stage = stage, vehicle = veh, driver = drv,
        record = (if V.mdt_take ~= nil and veh ~= drv then V.mdt_take(veh, kind) else nil) -- radio/mdt.luau
            or (if V.known_record ~= nil then V.known_record(veh, drv, kind) else nil) -- suspects/bolo.luau
            or make_record(kind),
        blip = blip, prompt = nil,
        timer = 0, lost_timer = 0, boxed_timer = 0, driver_out = false,
        ai_ok = false, ai_timer = 0, held = false,
        mood = V.roll_mood(kind), mood_done = false, stall_tries = 0,
        max_v = 0, news_timer = 12, news_x = nil, news_y = nil,
    }
    log("suspect mood: " .. (stop :: Stop).mood)
    if V.plate_of ~= nil and veh ~= drv then
        (stop :: Stop).record.plate = V.plate_of(veh) -- the tag the radar showed
    end
    if veh ~= drv then
        -- ours from the start: plain traffic AI retasked the driver (no stop, no flight)
        -- and could despawn the car. Handed back in clear_stop / free_vehicle_and_driver.
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", veh, true, true)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", drv, true, true)
        V.keep_driver(drv, true)
        V.roll_type(stop)
    end
end

local function start_pursuit(s: Stop, me: string)
    s.stage = "pursuit"
    s.record.evaded = true
    s.timer = 0
    s.ai_timer = 0
    s.slow_t = 0
    V.flee_tries = 0
    s.ai_ok = V.flee(s.vehicle, s.driver, me, 0)
    if not s.kind.start_pursuit then -- a stop that turned into a chase: Jason calls it
        V.say({ "j_pursuit", "j_place_" .. V.area_of(me), "j_end", "pursuit" })
    end
    hint("PURSUIT", "Le suspect s'enfuit ! Roulez la voiture jusqu'a ce qu'elle soit desactivee, ou placez-la dedans.", 8)
    V.type_pursuit(s)
end

local function try_pull_over(me: string)
    local s = stop
    log("pull over pressed; stage " .. (if s ~= nil then s.stage else "none"))
    if s == nil then
        return
    end
    if s.foot then
        hint("ARRETER", "Celui-ci se fait a pied : avancez jusqu'a la personne signalee en rouge.", 4)
        return
    end
    if s.stage == "pursuit" then
        hint("PURSUIT", "Le suspect prend la fuite : belier ou caisse dans la voiture pour l'arreter.", 4)
        return
    end
    if s.stage ~= "locate" then
        hint("ARRET DE CIRCULATION", "Cette voiture est deja arretee. Approchez-vous du chauffeur.", 4)
        return
    end
    if dist_between(me, s.vehicle) > C.PULLOVER_RANGE_M then
        hint("ARRET DE CIRCULATION", string.format("Placez-vous d'abord a moins de %d pieds de la voiture suspecte.", math.floor(C.PULLOVER_RANGE_M * 0.328) * 10), 4)
        return
    end
    if s.mood == "flee_early" then
        start_pursuit(s, me)
    elseif s.mood == "stall" and not V.siren_sound and s.stall_tries < 2 then
        s.stall_tries += 1
        hint("ARRET DE CIRCULATION", "Le chauffeur vous ignore. Allumez la sirene (" .. ctl("siren") .. ") et reessayez.", 5)
    else
        s.stage = "halting"
        s.timer = 0
        s.pull = nil
        s.ai_ok = V.pull_aside(s)
        s.held = false
        if not s.ai_ok then
            hold_vehicle(s.vehicle)
            s.held = true
        end
        hint("ARRET DE CIRCULATION", "Le chauffeur s'arrete.", 4)
        V.run_plate(s.record)
        V.radio_stop(s.record)
    end
end

local function self_initiated_stop(me: string)
    if stop ~= nil then
        try_pull_over(me)
        return
    end
    if (V.search ~= nil or V.sp ~= nil) then
        return -- a search is already running
    end
    if not start_search(me, "ahead", C.SELF_STOP) then
        hint("ARRET DE CIRCULATION", "Les controles routiers ne sont pas disponibles pour le moment.", 4)
    end
end

local function accept_offer(me: string)
    local kind = offer
    if kind == nil or stop ~= nil or V.search ~= nil or V.sp ~= nil or V.respond ~= nil or V.scene ~= nil or V.shootout ~= nil then
        return
    end
    offer = nil
    log("call accepted: " .. kind.id)
    if V.offer_toast ~= nil then V.offer_toast.expires = clock_s; V.offer_toast = nil end
    local place = V.offer_place
    V.offer_place = nil
    if place ~= nil then
        V.begin_respond(me, kind, place)
        return
    end
    if kind.scene then
        if not V.begin_scene(me, kind, nil) then
            hint("DISPATCH", "Rien trouve sur place. Appel ferme.", 5)
            next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
        end
        V.say({ "j_enroute" })
        return
    end
    if kind.on_foot then
        if not V.hunt(me, kind, nil) then
            hint("DISPATCH", "Personne ne correspond a la description ici. Appel ferme.", 5)
            next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
        end
        V.say({ "j_enroute" })
        return
    end
    if not V.hunt(me, kind, nil) then
        hint("DISPATCH", "Le central ne parvient pas a localiser les suspects pour le moment.", 5)
        next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
        return
    end
    hint("DISPATCH", "Repondre. La depeche localise le suspect...", 3)
    V.say({ "j_enroute" })
end

-- Calls spread over the map (2026-12-11): dispatch names a real place (shop,
-- gas station, bar, bank from the VISE POI catalog, lib/leonida_responder/missions/places)
-- between C.CALL_MIN_M and C.CALL_MAX_M away. The player drives there (yellow
-- map marker + on-screen marker); within C.CALL_ARRIVE_M the usual search for a
-- driver in the traffic starts. Without a place in range the call is local.
C.CALL_MIN_M = 300
C.CALL_MAX_M = 1500
C.CALL_ARRIVE_M = 50
C.CALL_ARRIVE_FOOT_M = 45 -- calls on foot: the suspect is picked near the place itself
C.CALL_PREPARE_SHOOTOUT_M = 135 -- prepare actors while the player is still driving toward the scene
C.CALL_ARRIVE_SHOOTOUT_M = 36 -- last try when the ground around a scene is not yet available
C.CALL_RESPOND_S = 300
C.BLIP_YELLOW = 0x96085F9C
do
    local ok, places = pcall(require, "leonida_responder/missions/places")
    V.places = if ok and type(places) == "table" then places else {}
    if not ok then
        log("call places not available, calls stay local: " .. tostring(places))
    end
end
V.offer_place = nil
V.respond = nil

function V.fmt_dist(m: number): string
    -- feet and miles, as the game's own route hints
    local ft = m * 3.28084
    if ft < 1000 then
        return string.format("%d FT", math.floor(ft / 10 + 0.5) * 10)
    end
    return string.format(if ft < 5280 then "%.2f MI" else "%.1f MI", ft / 5280)
end

V.dispatch_rotation = require("leonida_responder/missions/dispatch_rotation")({
    places = V.places, position = pos, min_distance = C.CALL_MIN_M, max_distance = C.CALL_MAX_M,
    weight = function(k, night) return V.kind_weight(k, night) * V.rep_weight(k) end,
    load = function() return V.store.get("dispatch_rotation") end,
    save = function(state) V.store.set("dispatch_rotation", state) end,
    entropy = function()
        local ok, seconds = pcall(vise.time.clock)
        local clock_entropy = if ok and type(seconds) == "number" then math.floor(seconds * 1000000) else 0
        return clock_entropy + math.random(1, 2147483646)
    end,
})

function V.pick_call_place(me: string?, kinds: { string }?, allow_nearby: boolean?): any
    return V.dispatch_rotation.place(me, kinds, allow_nearby)
end

function V.place_dist(me: string, pl: any): number
    local px, py = pos(me)
    if px == nil then
        return 0
    end
    local dx, dy = pl.x - (px :: number), pl.y - (py :: number)
    return math.sqrt(dx * dx + dy * dy)
end

-- GPS route on the minimap: a player waypoint at the call (HUD::_SET_NEW_WAYPOINT_AT_COORD,
-- "f32,f32,f32,i32->" unpacked in 1.0.2.1, VISE cookbook / vise_helpers). Cleared on arrival
-- or cancel (MAP::SET_WAYPOINT_OFF, verified) only while it is still ours: a waypoint the
-- player set on their own since then stays.
function V.set_route(x: number, y: number, z: number)
    local ok, err = pcall(vise.native.call, "HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", x, y, z, 0)
    if ok then
        V.route = { x = x, y = y }
    else
        log("route waypoint failed: " .. tostring(err))
    end
end

function V.clear_route()
    local r = V.route
    if r == nil then
        return
    end
    V.route = nil
    local ok_a, active = call("MAP::IS_WAYPOINT_ACTIVE", "->b")
    if not ok_a or active ~= true then
        return
    end
    local ok, wx, wy = call("MAP::_GET_WAYPOINT_COORDS", "->v3")
    if ok and type(wx) == "number" and type(wy) == "number" and (wx - r.x) ^ 2 + (wy - r.y) ^ 2 < 25 ^ 2 then
        call("MAP::SET_WAYPOINT_OFF", "->")
    end
end

function V.begin_respond(me: string, kind: any, place: any)
    local id, err = GameUI.blip({ coords = { x = place.x, y = place.y, z = place.z },
        style = C.BLIP_STYLE_WAYPOINT, color = C.BLIP_YELLOW, icon = "callout" })
    if id == nil then
        log("call marker failed: " .. tostring(err))
    end
    V.respond = { kind = kind, place = place, blip = id, timer = 0 }
    V.set_route(place.x, place.y, place.z)
    log(string.format("respond: %s at %s (%.0f, %.0f), %.0f m", kind.id, place.name, place.x, place.y,
        V.place_dist(me, place)))
    hint("DISPATCH", string.format("Repondez a %s, %s loin. Marque en jaune sur votre carte.", place.name,
        string.lower(V.fmt_dist(V.place_dist(me, place)))), 7)
    V.say({ "j_enroute" })
end

function V.cancel_respond(why: string?)
    local r = V.respond
    if r == nil then
        return
    end
    remove_blip(r.blip)
    V.respond = nil
    V.clear_route()
    if why ~= nil then
        if r.shootout_started and V.shootout ~= nil then
            V.clear_shootout(player_ped(), nil)
        elseif V.sp ~= nil and V.sp.wait then
            V.cancel_spawn_suspect()
        elseif V.drop_pre_suspect ~= nil then
            V.drop_pre_suspect()
        end
        hint("DISPATCH", why, 5)
    end
end

function V.update_respond(me: string, dt: number)
    local r = V.respond
    if r == nil then
        return
    end
    r.timer += dt
    if r.timer > C.CALL_RESPOND_S then
        V.cancel_respond("You took too long. Call reassigned to another unit.")
        next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
        return
    end
    local distance = V.place_dist(me, r.place)
    r.pre_poll = (r.pre_poll or 0) - dt
    if r.kind.shootout then
        if r.shootout_started then
            if V.shootout == nil or V.shootout.phase == "fight" then
                V.cancel_respond(nil)
            end
        elseif distance <= C.CALL_PREPARE_SHOOTOUT_M and r.pre_poll <= 0 then
            r.pre_poll = 0.75
            if V.begin_shootout(me, r.kind, r.place) then
                r.shootout_started = true
            elseif distance <= C.CALL_ARRIVE_SHOOTOUT_M then
                r.ground_attempts = (r.ground_attempts or 0) + 1
                if r.ground_attempts < 16 then return end
                V.cancel_respond(nil)
                hint("DISPATCH", "Le secteur n'est pas accessible. Intervention close.", 6)
                next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
            end
        end
        return
    end
    local prep_distance = if r.kind.on_foot then C.SPAWN_PREP_FOOT_M else C.SPAWN_PREP_M
    if not r.kind.scene and not r.pre and V.sp == nil and V.search == nil and V.spawn_suspect ~= nil
        and distance <= prep_distance and r.pre_poll <= 0 then
        r.pre_poll = 0.75
        r.pre = V.spawn_suspect(me, r.kind, r.place, true)
    end
    if V.snap_pre ~= nil then
        V.snap_pre(me)
    end
    if r.kind.join_pursuit and V.pre ~= nil and V.pre.snapped and V.sp == nil and distance <= 95 then
        if V.use_pre_suspect(me, r.kind) then V.cancel_respond(nil); return end
    end
    local arrive = if r.kind.on_foot then C.CALL_ARRIVE_FOOT_M else C.CALL_ARRIVE_M
    if V.search ~= nil or V.sp ~= nil or distance > arrive then
        return
    end
    V.cancel_respond(nil)
    if r.kind.scene then
        if not V.begin_scene(me, r.kind, r.place) then
            hint("DISPATCH", "Sur scene a " .. r.place.name .. ", mais l'accident a deja ete eclairci. Appel ferme.", 6)
            next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
        end
        return
    end
    if V.use_pre_suspect ~= nil and V.use_pre_suspect(me, r.kind) then
        return -- the suspect was waiting at the place
    end
    if r.kind.on_foot then
        if not V.hunt(me, r.kind, r.place) then
            hint("DISPATCH", "Sur scene a " .. r.place.name .. ", mais personne ne correspond a la description. Appel ferme.", 6)
            next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
            next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
        end
        return
    end
    if not V.hunt(me, r.kind, r.place) then
        hint("DISPATCH", "Le central ne parvient pas a localiser les suspects pour le moment.", 5)
        next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
        return
    end
    hint("DISPATCH", "Sur scene a " .. r.place.name .. ". La depeche localise le suspect...", 4)
end

-- called every tick: finishes a running search and starts the stop
local function update_search(me: string)
    if V.search == nil or not step_search(me) then
        return
    end
    local s = V.search :: any
    log(string.format("search %s flags %s: %d hits, %d people, %d in cars, %d drivers, suspect %s",
        s.mode, tflags_text(s.flags), s.hits, s.people, s.in_cars, s.drivers, if s.best_veh ~= nil then "yes" else "no"))
    -- nobody found with these flags: try the next set (until one has worked once)
    if s.best_veh == nil and not V.traffic_flags_known and s.probe < 31 then
        s.probe += 1
        s.flags = mask_flags(s.probe)
        s.index, s.hits, s.people, s.in_cars, s.drivers, s.seen = 1, 0, 0, 0, 0, {}
        return
    end
    V.search = nil
    if s.best_veh ~= nil and not V.traffic_flags_known then
        V.traffic_flags, V.traffic_flags_known = s.flags, true
        V.store.set("traffic_ped_flags", s.flags)
        log("traffic search: using flags " .. tflags_text(s.flags) .. " from now on")
    end
    local veh, drv = s.best_veh, s.best_drv
    if s.mode == "ahead" then
        if veh == nil or drv == nil then
            hint("ARRET DE CIRCULATION", "Pas de voiture avec chauffeur juste devant vous.", 4)
            return
        end
        begin_stop(C.SELF_STOP, veh, drv, "locate")
        try_pull_over(me)
        return
    end
    local kind = s.kind
    if veh == nil or drv == nil then
        hint("DISPATCH", "La depeche a perdu la trace du suspect. Attendez le prochain appel.", 6)
        next_callout = rand_int(20, 40)
        return
    end
    V.suspect_found(me, kind, veh, drv)
end

-- a suspect car with its driver exists (found in the traffic or made by lib/leonida_responder/suspects/suspect.luau)
function V.suspect_found(me: string, kind: any, veh: string, drv: string)
    begin_stop(kind, veh, drv, "locate")
    V.say({ V.voice_pick("accept") }, true) -- "suspect is marked on your map": only now it is
    local st = stop :: Stop
    if kind.start_pursuit then
        start_pursuit(st, me)
        if kind.join_pursuit then
            V.want_unit = "chase"
            V.air_support_want = true
        end
    else
        hint(string.upper(kind.title), "Voiture suspecte marquee en rouge sur votre carte. Rapprochez-vous et appuyez " .. ctl("stop") .. " pour l'arreter.", 9)
    end
end

-- Where the suspect of a call comes from: dispatch makes its own (lib/leonida_responder/suspects/suspect.luau); the old search of
-- the traffic / the people around is the fallback. true: a suspect or a search is under way.
function V.hunt(me: string, kind: any, place: any?): boolean
    if V.spawn_suspect ~= nil and V.spawn_suspect(me, kind, place) then
        return true
    end
    return V.hunt_old(me, kind, place)
end
function V.hunt_old(me: string, kind: any, place: any?): boolean
    if kind.on_foot then
        return V.find_foot_suspect(me, kind, place)
            or (place ~= nil and not kind.require_place and V.find_foot_suspect(me, kind))
    end
    return start_search(me, "callout", kind)
end

-- Calls on foot: lib/leonida_responder/suspects/foot.luau
require("leonida_responder/suspects/foot")({ C = C, V = V, GameUI = GameUI, log = log, hint = hint, pick = pick, rand = rand,
    call = call, valid = valid, is_dead = is_dead, vehicle_of = vehicle_of, dist_between = dist_between, pos = pos,
    is_cop_quiet = is_cop_quiet, ctl = ctl, begin_stop = begin_stop, clear_stop = clear_stop,
    start_pursuit = start_pursuit, driver_of = driver_of, handle_buf = handle_buf, finish_with_arrest = finish_with_arrest, finish_with_citation = finish_with_citation,
    finish_with_release = finish_with_release, add_xp = add_xp, speed = speed,
    stop = function() return stop end, prisoners = function() return prisoners end })

-- Stop anyone on foot, by the stop key or at gunpoint: lib/leonida_responder/controles/stop_anyone.luau
require("leonida_responder/controles/stop_anyone")({ C = C, V = V, log = log, hint = hint, call = call, valid = valid, rand = rand,
    is_dead = is_dead, vehicle_of = vehicle_of, dist_between = dist_between, pos = pos, is_cop_quiet = is_cop_quiet,
    stop = function(): any return stop end, prisoners = function(): any return prisoners end,
    busy = function(): boolean
        return V.search ~= nil or V.sp ~= nil or V.respond ~= nil or V.scene ~= nil or V.shootout ~= nil
    end })

-- The other person in a fight or a domestic call: lib/leonida_responder/suspects/other_party.luau
require("leonida_responder/suspects/other_party")({ C = C, V = V, log = log, hint = hint, pick = pick, call = call, valid = valid,
    is_dead = is_dead, vehicle_of = vehicle_of, dist_between = dist_between, is_cop_quiet = is_cop_quiet, add_xp = add_xp,
    follow_blip = follow_blip, remove_blip = remove_blip, handle_buf = handle_buf,
    prisoners = function() return prisoners end })

-- Own suspects: lib/leonida_responder/suspects/suspect.luau (car_spot fix 2026-12-17; street level for people, officer cap logged)
require("leonida_responder/suspects/suspect")({ C = C, V = V, log = log, call = call, pos = pos, valid = valid, vehicle_of = vehicle_of,
    driver_of = driver_of, dist_between = dist_between, is_dead = is_dead, rand = rand, pick = pick,
    nearby_vehicles = nearby_vehicles, speed = speed,
    found = function(me: string, kind: any, veh: string, drv: string) V.suspect_found(me, kind, veh, drv) end,
    fallback = function(me: string, kind: any, place: any?): boolean return V.hunt_old(me, kind, place) end,
    fail_call = function()
        hint("DISPATCH", "La depeche a perdu la trace du suspect. Attendez le prochain appel.", 6)
        next_callout = rand_int(20, 40)
    end })

-- Multi-suspect dispatch calls.
require("leonida_responder/renforts/air_support")({ V = V, log = log, call = call, hint = hint, pos = pos, valid = valid,
    is_dead = is_dead, dist_between = dist_between, vehicle_of = vehicle_of, nearby_vehicles = nearby_vehicles,
    on_duty = function() return on_duty end, stop = function() return stop end,
    mark = function(car: string) return follow_blip(car, C.COLOR_WHITE, "backup") end, remove_blip = remove_blip })
require("leonida_responder/renforts/roadblock")({ C=C,V=V,log=log,call=call,hint=hint,pos=pos,valid=valid,speed=speed,handle_buf=handle_buf,
    vehicle_of=vehicle_of,driver_of=driver_of,nearby_vehicles=nearby_vehicles,on_duty=function()return on_duty end,stop=function()return stop end,
    mark=function(p)return GameUI.blip({coords={x=p.x,y=p.y,z=p.z},style=C.BLIP_STYLE_WAYPOINT,color=C.BLIP_YELLOW,icon="backup"})end,remove_blip=remove_blip })
require("leonida_responder/missions/shootout")({ V = V, log = log, call = call, hint = hint, pos = pos, valid = valid,
    is_dead = is_dead, rand = rand, pick = pick, dist_between = dist_between, place_dist = V.place_dist, vehicle_of = vehicle_of,
    mark_enemy=function(ped)return follow_blip(ped,C.COLOR_RED,"suspect_foot")end,remove_enemy=remove_blip,
    mark_search = function(p: any)
        V.cancel_respond(nil)
        V.set_route(p.x, p.y, p.z)
        return GameUI.blip({ coords = { x = p.x, y = p.y, z = p.z }, style = C.BLIP_STYLE_WAYPOINT, color = C.BLIP_YELLOW })
    end,
    remove_blip = function(id: number?)
        remove_blip(id)
        V.clear_route()
    end,
    add_xp = add_xp, next_call = function() next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S) end })

-- Personalities, bigger answer pools, more questions, running people on foot: lib/leonida_responder/controles/talk.luau
require("leonida_responder/controles/talk")({ C = C, V = V, log = log, pick = pick, rand = rand })
-- NPCs speak their answers (clips from tools/build-npc-voices.py): lib/leonida_responder/radio/npc_voice.luau
require("leonida_responder/radio/npc_voice")({ C = C, V = V, log = log, call = call, valid = valid, pos = pos,
    stop = function(): any return stop end })
-- Animal filter (spawn interception, VISE 0.5.0): lib/leonida_responder/technique/spawn.luau
require("leonida_responder/technique/spawn")({ C = C, V = V, log = log })
-- Stress and warning signs before a person on foot runs: lib/leonida_responder/suspects/mind.luau
require("leonida_responder/suspects/mind")({ C = C, V = V, log = log, hint = hint, pick = pick, rand = rand, call = call, valid = valid,
    dist_between = dist_between, vehicle_of = vehicle_of })

-- Emergency lights and siren, light bar kept on while the player is out (engine kept running): lib/leonida_responder/gyrophares/lights.luau (repair: last car first, refuel)
local lights_mod: any = { C = C, V = V, log = log, call = call, valid = valid, dist_between = dist_between, vehicle_of = vehicle_of, is_dead = is_dead, hint = hint, pos = pos, handle_buf = handle_buf }
require("leonida_responder/gyrophares/lights")(lights_mod)
local toggle_emergency = lights_mod.toggle_emergency


-- Taking over an officer at the station: lib/leonida_responder/carriere/officer.luau
local officer_mod: any = require("leonida_responder/carriere/officer")({
    C = C, V = V, log = log, call = call, valid = valid, player_ped = player_ped, pos = pos, dist_between = dist_between,
    vehicle_of = vehicle_of, is_dead = is_dead, is_cop_quiet = is_cop_quiet, hint = hint, on_duty = function(): any return on_duty end })
local officer_spots, scan_officers, find_officer, become_officer = officer_mod.officer_spots, officer_mod.scan_officers, officer_mod.find_officer, officer_mod.become_officer
local become_story_character, update_return = officer_mod.become_story_character, officer_mod.update_return

-- ---------------------------------------------------------------------------
-- Duty
-- ---------------------------------------------------------------------------

-- The duty kit: full health, body armour (lib/leonida_responder/carriere/locker.luau, boosts counted), a full magazine.
-- Luau cannot hand out weapons (vise-menu does); the uniform is below (0.4.0).
local function issue_duty_kit(me: string)
    local ok_max, max_hp = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", me)
    if ok_max and type(max_hp) == "number" and max_hp > 0 then
        call("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", me, max_hp,
            "0x0000000000000000", "0x0000000000000000", false, false)
    end
    V.give_armour(me)
    call("WEAPON::_REFILL_AMMO_IN_CURRENT_PED_WEAPON", "h->b", me)
end

-- Locker room (gear for duty pay, patrol car): lib/leonida_responder/carriere/locker.luau
require("leonida_responder/carriere/locker")({ C = C, V = V, GameUI = GameUI, log = log, hint = hint, call = call, pos = pos,
    valid = valid, driver_of = driver_of, dist_between = dist_between, vehicle_of = vehicle_of,
    nearby_vehicles = nearby_vehicles, go_off_duty = function() want_duty = true end,
    get_xp = function() return xp end })

-- Weapon parts and the Modify panel: lib/leonida_responder/carriere/modify.luau
require("leonida_responder/carriere/modify")({ C = C, V = V, log = log, hint = hint, call = call, valid = valid,
    clock_s = function() return clock_s end, on_duty = function() return on_duty end,
    screen = function() return V.screen_w, V.screen_h end })

-- Uniform on duty and the police settings (ignore flags): lib/leonida_responder/carriere/uniform.luau
require("leonida_responder/carriere/uniform")({ C = C, V = V, log = log, call = call, pos = pos, dist_between = dist_between, vehicle_of = vehicle_of, is_dead = is_dead, is_cop_quiet = is_cop_quiet, hint = hint, find_officer = find_officer, on_duty = function() return on_duty end })


-- the agency of a station: its own, else one made from its name and kind (a station you placed yourself)
function V.agency_of(s: Station?): any
    if s == nil then return nil end
    if s.agency ~= nil then
        for _, a in C.AGENCIES do
            if a.id == s.agency then return a end
        end
    end
    local name = station_name(s)
    return { id = "own", name = name, short = if s.kind == "sheriff" then "SO" else "PD", kind = s.kind, uniforms = {} }
end

local function nearest_station_to(me: string): Station?
    local x, y = pos(me)
    local best, best_d = nil, math.huge
    if x ~= nil then
        for _, s in stations do
            local d = ((x :: number) - s.x) ^ 2 + ((y :: number) - s.y) ^ 2
            if d < best_d then best, best_d = s, d end
        end
    end
    return best
end

-- whose area the officer is in (backup units and radio badges come from it): the nearest station, or the nearest
-- impound lot tagged with an agency (data/agencies.luau), whichever is closer
function V.area_agency(me: string): any
    local x, y = pos(me)
    if x == nil then return nil end
    local s = nearest_station_to(me)
    local best_d = if s ~= nil then ((x :: number) - s.x) ^ 2 + ((y :: number) - s.y) ^ 2 else math.huge
    local lot: any = nil
    for _, imp in C.IMPOUNDS do
        if imp.agency ~= nil then
            local d = ((x :: number) - imp.x) ^ 2 + ((y :: number) - imp.y) ^ 2
            if d < best_d then lot, best_d = imp, d end
        end
    end
    if lot ~= nil then
        for _, a in C.AGENCIES do
            if a.id == lot.agency then return a end
        end
    end
    return V.agency_of(s)
end

-- going on duty: the agency of the station where you are; its uniform is worn unless you picked one in the locker
local function take_agency(me: string)
    local a = V.agency_of(nearest_station_to(me))
    V.agency = a
    if a == nil then return end
    V.store.set("agency", a.id)
    log("agency: " .. a.name)
    hint("SERVICE", "Affecte a : " .. a.name .. ".", 5)
    if V.duty_mode ~= "swat" and V.store.get("uniform_pick") == nil and C.UNIFORMS ~= nil and a.uniforms ~= nil and a.uniforms[1] ~= nil then
        for i, u in C.UNIFORMS do
            if u.name == a.uniforms[1] then
                V.uniform_pick = i -- not saved: the locker choice stays yours
                break
            end
        end
    end
end

local function set_duty(me: string, on: boolean)
    if on then V.leave_station_protection(me) end
    if not on and V.yield_release_all ~= nil then
        V.yield_release_all("off duty")
    end
    if on == on_duty then
        return
    end
    if on then
        local ok_max, max_level = call("PLAYER::GET_MAX_WANTED_LEVEL", "->i32")
        if ok_max and type(max_level) == "number" and max_level > 0 then
            saved_max_wanted = max_level
        end
        V.store.set("duty_max_wanted", saved_max_wanted)
    end
    on_duty = on
    if on then take_agency(me) end
    V.radio_hold_dispatch = false
    V.store.set("on_duty_saved", on)
    V.store.set("duty_mode", if on then V.duty_mode else "patrol")
    V.note("duty", on)
    V.stamp_session()
    if on then
        if V.duty_mode ~= "swat" and become_officer(me) then
            -- the rest of the kit goes onto the new body a few ticks later
            call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", 0)
        end
    else
        V.cancel_respond(nil)
        V.offer_place = nil
        V.drop_fuel_prompt()
        V.drop_command_prompt()
        V.release_backup(nil, false)
        V.clear_scene(false, nil)
        V.clear_shootout(me, nil)
        V.clear_services(true)
        -- their updates only run on duty, so their markers would stay on the map
        V.end_event("off duty")
        if V.car_mark ~= nil then
            GameUI.remove_blip(V.car_mark.blip)
            V.car_mark = nil
        end
        if V.cancel_spawn_suspect ~= nil then
            V.cancel_spawn_suspect()
        end
        V.close_showroom(false)
        V.release_partner(if V.partner ~= nil then (V.partner :: any).name .. " goes back to their beat." else nil)
        V.forget_cop_near()
        become_story_character()
        local now = player_ped()
        if now ~= nil then
            me = now
        end
        pcall(V.confiscate_weapons, me)
    end
    V.join_police(me, on)
    if on then
        local current = player_ped() or me
        V.keep_duty_protection(current, 0, true)
    else
        V.reset_duty_protection()
        call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", me, false)
        call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", saved_max_wanted)
        V.store.remove("duty_max_wanted")
    end
    if on then
        if C.CLEAR_ON_DUTY ~= false and not V.resuming then
            -- the officer body may be a new ped: take the current one
            local cur = player_ped()
            pcall(V.clear_weapons, if cur ~= nil then cur else me, "on duty")
        end
        issue_duty_kit(me)
        if not V.resuming then
            V.request_loadout() -- handed out once the officer switch is through
        end
        V.uniform_tries = 0
        V.wear_uniform(me)
        next_callout = rand_int(10, 25)
        local rank = rank_of(xp)
        if V.resuming then
            hint("PATROUILLE", "Mod mis a jour : vous etes toujours en service.", 4)
            return
        end
        if V.duty_mode == "swat" then
            banner("EN SERVICE SWAT", "Appels a haut risque. Kit NOOSE a l'armurerie, vehicules SWAT au garage.", 4)
        else
            banner("EN SERVICE", rank .. ", vous etes en patrouille. Sante, protection et munitions reapprovisionnees.", 3)
        end
        V.say({ "j_on_duty", "on_duty" })
    else
        V.take_off_uniform()
        V.duty_mode = "patrol"
        clear_stop(true)
        for _, p in prisoners do
            free_prisoner(p)
        end
        prisoners = {}
        offer = nil
        V.search = nil
        V.say({ "j_off_duty", "off_duty" })
        banner("HORS SERVICE", "Fin du service. Beau travail.", 2)
    end
end

-- the closest station to the player: its index and distance
local function nearest_station(me: string): (number?, number)
    local x, y, z = pos(me)
    if x == nil then
        return nil, math.huge
    end
    local best, best_d = nil, math.huge
    for i, s in stations do
        local d = dist(x :: number, y :: number, z :: number, s.x, s.y, s.z)
        if d < best_d then
            best, best_d = i, d
        end
    end
    return best, best_d
end

local function near_station(me: string): boolean
    if #stations == 0 then
        return true -- no station chosen yet: duty works anywhere
    end
    local _, d = nearest_station(me)
    return d <= C.STATION_RADIUS_M
end
-- the locker module: refuelling at a station too (false when no station is marked: near_station says true then)
function V.at_station(me: string): boolean
    if #stations == 0 then
        return false
    end
    local _, d = nearest_station(me)
    return d <= C.STATION_RADIUS_M
end

local function toggle_duty(me: string, mode: string?)
    if not on_duty and clock_s < V.suspended_until then
        hint("AFFAIRES INTERNES", string.format("Vous etes suspendu pour un autre %d s.",
            math.ceil(V.suspended_until - clock_s)), 5)
        return
    end
    if not on_duty and not near_station(me) then
        hint("PATROUILLE", "Rendez-vous dans un commissariat ou au bureau du sherif pour prendre votre service. Ils sont indiques sur la carte.", 6)
        return
    end
    if on_duty then
        if mode == nil then
            set_duty(me, false)
        end
    elseif mode ~= nil then
        V.duty_mode = mode
        set_duty(me, true)
    elseif not V.talk_open and (V.radio_may_open_dialog() or (V.panel == nil and not V.ui_busy and not GameUI.is_menu_open())) then
        local ok, err = V.radio_dialog("PRISE DE SERVICE", { "Patrouille classique", "Patrouille SWAT" }, {
            return_to = "duty",
            valid = function() return not on_duty and near_station(me) end,
            on_select = function(index: number)
                V.duty_menu_open, V.talk_open = false, false
                V.duty_mode_pick = if index == 2 then "swat" else "patrol"
            end,
            on_cancel = function()
                V.duty_menu_open, V.talk_open = false, false
            end,
        })
        if ok then
            V.duty_menu_open, V.talk_open = true, true
        else
            log("duty selection menu unavailable: " .. tostring(err))
            V.duty_mode = "patrol"
            set_duty(me, true)
        end
    end
end

local function add_station(me: string, kind: string)
    local x, y, z = pos(me)
    if x == nil then
        return
    end
    local i, d = nearest_station(me)
    if i ~= nil and d < C.SAME_SPOT_M then
        hint("PATROUILLE", "Il y a deja une station marquee ici. Retirez-le d'abord pour le changer.", 5)
        return
    end
    if #stations >= C.MAX_STATIONS then
        hint("PATROUILLE", string.format("Vous pouvez marquer jusqu'a des stations %d.", C.MAX_STATIONS), 5)
        return
    end
    local s = { x = x :: number, y = y :: number, z = z :: number, kind = kind }
    table.insert(stations, s)
    save_stations()
    set_station_labels()
    refresh_station_blips()
    hint("PATROUILLE", station_name(s) .. " ajoute. Commencez les quarts de travail et reservez les prisonniers ici.", 6)
end

local function remove_nearest_station(me: string)
    local i, d = nearest_station(me)
    if i == nil or d > 60 then
        hint("PATROUILLE", "Aucune station a moins de 60 m a supprimer.", 4)
        return
    end
    local s = table.remove(stations, i) :: Station
    if s.builtin ~= nil then
        hidden_builtins[s.builtin :: string] = true
    end
    save_stations()
    set_station_labels()
    refresh_station_blips()
    hint("PATROUILLE", station_name(s) .. " supprime.", 4)
end

-- ---------------------------------------------------------------------------
-- Menu (F4 -> Extensions & Custom Menus)
-- ---------------------------------------------------------------------------

-- The pages: lib/leonida_responder/affichage/menu.luau (built on the first ticks, not at load: every entry costs VM steps)
function V.cheat_xp(n: number)
    local before = rank_of(xp)
    xp = math.max(0, xp + n)
    V.store.set("xp", xp)
    local after = rank_of(xp)
    log("cheat: " .. n .. " XP -> " .. xp)
    hint("PATROUILLE", string.format("%s%d XP (menu). Maintenant %d XP, %s.", if n >= 0 then "+" else "", n, xp, after), 4)
    if after ~= before then
        hint(if n >= 0 then "AVANCEMENT" else "RETROMINATION", "Tu es maintenant " .. after .. ".", 6)
    end
end
function V.cheat_pay(n: number)
    V.pay = math.max(0, V.pay + n)
    V.store.set("duty_pay", V.pay)
    log("cheat: " .. n .. " $ -> " .. V.pay)
    hint("PATROUILLE", string.format("%s$%d paiement des droits (menu). Maintenant $%d.", if n >= 0 then "+" else "-", math.abs(n), V.pay), 4)
end
require("leonida_responder/affichage/menu")({ C = C, V = V, log = log, MenuBridge = MenuBridge, screen_name = screen_preset_name,
    get = function(what: string): boolean
        if what == "duty" then
            return on_duty
        elseif what == "hud" then
            return show_hud
        elseif what == "icons" then
            return show_icons
        end
        return callouts_enabled
    end,
    want = function(what: string, value: any)
        if what == "duty" then
            want_duty = true
        elseif what == "callout" then
            want_callout_now = true
        elseif what == "accept" then
            want_accept = true
        elseif what == "stop" then
            want_stop = true
        elseif what == "end" then
            want_end = true
        elseif what == "transport" then
            want_transport = true
        elseif what == "station" then
            want_add_station = value
        elseif what == "remove_station" then
            want_remove_station = true
        elseif what == "set_callouts" then
            callouts_enabled = value
            V.store.set("callouts_enabled", value)
        elseif what == "set_hud" then
            show_hud = value
            V.store.set("show_hud", value)
        elseif what == "set_icons" then
            show_icons = value
            V.store.set("show_station_icons", value)
        end
    end })

-- Keyboard bindings are shared by the radio and the Windows launcher.
local function now_s(): number
    local ok, ms = call("MISC::GET_GAME_TIMER", "->i32")
    return if ok and type(ms) == "number" then ms / 1000 else 0
end
require("leonida_responder/commandes/controls")({ C = C, V = V, now_s = now_s })
local function key_duty(): boolean return V.bind_hit("duty") end
local function key_accept(): boolean return V.bind_hit("accept") end
local function key_stop(): boolean return V.bind_hit("stop") end
local function key_end(): boolean return V.bind_hit("finish") end
local function key_transport(): boolean return V.bind_hit("transport") end
local function key_hud(): boolean return V.bind_hit("hud") end
-- Alt alone (tap and release without another key) = siren; see the tick below
C.ALT_SIREN = true
V.alt_held, V.alt_used, V.alt_time = false, false, 0.0
local function alt_tapped(): boolean
    local down = vise.input.is_down("ALT")
    if down then
        if not V.alt_held then
            V.alt_held, V.alt_used, V.alt_time = true, false, now_s()
        end
        for _, k in C.CHORD_KEYS do
            if vise.input.just_pressed(k) then
                V.alt_used = true
                break
            end
        end
        return false
    end
    if V.alt_held then
        V.alt_held = false
        return not V.alt_used and now_s() - V.alt_time < 0.6
    end
    return false
end
function V.key_backup(): boolean return V.bind_hit("backup") end
local function key_command(): boolean return V.bind_hit("command") end

local function pad_chord(button: string): boolean
    return vise.input.pad_is_down("LB") and vise.input.pad_just_pressed(button)
end

-- second layer on RB (RB + D-pad Left stays free: it opens VISE's F4 menu)
local function pad_chord_rb(button: string): boolean
    return vise.input.pad_is_down("RB") and not vise.input.pad_is_down("LB") and vise.input.pad_just_pressed(button)
end

-- ---------------------------------------------------------------------------
-- Per-tick updates
-- ---------------------------------------------------------------------------

-- the GO ON DUTY / GO OFF DUTY prompt at every station within 60 m
local function update_station_prompts(me: string)
    local x, y, z = pos(me)
    if x == nil then
        return
    end
    -- on duty the station door is the locker room: gear, and going off duty
    local text = if on_duty then "VESTIAIRE" else "PRENDRE SON SERVICE"
    for i, s in stations do
        local p = station_prompts[i]
        local d = dist(x :: number, y :: number, z :: number, s.x, s.y, s.z)
        if d < 60 and V.panel == nil then -- no prompt over an open panel
            if type(p) ~= "table" or not p:exists() then
                remove_prompt(p)
                station_prompts[i] = GameUI.prompt_at(s.x, s.y, s.z, text, function()
                    if V.radio_active() or V.panel ~= nil then return end
                    if on_duty then
                        V.want_locker = true
                    else
                        want_duty = true
                    end
                end)
            else
                pcall(function()
                    p:set_text(text)
                end)
            end
        elseif p ~= nil then
            remove_prompt(p)
            station_prompts[i] = nil
        end
    end
end

-- Screen markers, police cars, news of a chase: lib/leonida_responder/affichage/markers.luau
local markers_mod: any = require("leonida_responder/affichage/markers")({
    C = C, V = V, log = log, call = call, valid = valid, pos = pos, dist = dist, vehicle_of = vehicle_of, speed = speed,
    driver_of = driver_of, hint = hint, stations = stations, follow_blip = follow_blip, move_blip = move_blip, remove_blip = remove_blip,
    nearby_vehicles = nearby_vehicles, nearest_station = nearest_station, stop = function(): any return stop end,
    on_duty = function(): any return on_duty end, show_icons = function(): any return show_icons end })
local read_screen_size, update_police_cars, update_targets, update_station_icons = markers_mod.read_screen_size, markers_mod.update_police_cars, markers_mod.update_targets, markers_mod.update_station_icons

local function update_stop(me: string, dt: number)
    local s = stop
    if s == nil then
        return
    end
    s.timer += dt

    if not valid(s.driver) or not valid(s.vehicle) then
        log(string.format("stop closed after %.1f s: driver valid %s, vehicle valid %s",
            s.timer, tostring(valid(s.driver)), tostring(valid(s.vehicle))))
        hint("DISPATCH", "Le suspect est parti. Legende fermee.", 5)
        clear_stop(false)
        return
    end
    if is_dead(s.driver) then
        if V.shot_by_player(me, s.driver) then
            -- an armed suspect who is still fighting (s.armed set) counts as armed_fight whatever the stage says
            V.use_of_force(me, if s.armed == nil then s.stage
                elseif s.armed.unarmed then "foot_chase" else "armed_fight", s.record)
        else
            add_xp(-25, "le suspect n'a pas survecu")
        end
        if V.leave_body ~= nil then V.leave_body(s.driver, "stop") end -- for the coroner
        clear_stop(false)
        return
    end

    local d = dist_between(me, s.vehicle)
    V.search_tick(s, me, dt)
    V.follow_tick(s, me, dt)

    V.update_twist(s, dt)
    if s.foot then
        V.update_foot_stop(s, me, dt, d)
        if stop ~= s or s.stage ~= "stopped" then
            return
        end
    end
    if s.leaving ~= nil then
        V.update_leaving(s, dt)
    end
    if V.update_armed ~= nil and V.update_armed(s, me, dt, d) then
        return
    end

    if s.stage == "locate" then
        V.pursuit_news(s, dt) -- dispatch keeps telling where the car goes
        s.ai_timer += dt
        if s.mood == "flee_early" and s.ai_timer > 1 then
            s.ai_timer = 0
            local car = vehicle_of(me)
            if car ~= nil and d < C.SPOT_M then
                local ok_l, lit = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", car)
                if ok_l and lit == true then
                    hint("PURSUIT", "Le suspect a repere vos lumieres et s'enfuit !", 5)
                    start_pursuit(s, me)
                    return
                end
            end
        end
        if s.timer > 240 then
            hint("DISPATCH", "Trop lent, une autre unite a pris l'appel.", 5)
            clear_stop(true)
        end
    elseif s.stage == "pursuit" then
        -- keep the suspect car moving fast while it is healthy
        local ok_h, eng = call("VEHICLE::GET_VEHICLE_ENGINE_HEALTH", "h->f32", s.vehicle)
        local ok_d, drivable = call("VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b,b->b", s.vehicle, false, false)
        local disabled = (ok_h and type(eng) == "number" and eng < 0.3) or (ok_d and drivable == false)
        local still_driving = vehicle_of(s.driver) == s.vehicle
        local v = speed(s.vehicle)
        s.ai_timer += dt
        s.max_v = math.max(s.max_v, v)
        V.pursuit_news(s, dt)
        V.update_tactics(s, me, dt, v)
        if s.stage ~= "pursuit" then
            return -- the driver bailed out: the foot chase takes over (suspects/armed.luau)
        end
        if not disabled and still_driving then
            -- the flee task drives; only a car that is almost standing for 4 s in a row
            -- gets the flee mission again
            local braking = V.flee_brake(s, me, v, dt)
            V.type_drive(s, me, dt, v)
            s.slow_t = if v < 3 then (s.slow_t or 0) + dt else 0
            if (s.slow_t :: number) > 4 and (s.max_v < 8 or d > 20) then
                s.slow_t = 0
                s.ai_timer = 0
                V.flee_tries += 1
                log(string.format("flee: car at %.1f m/s, new try %d", v, V.flee_tries))
                s.ai_ok = V.flee(s.vehicle, s.driver, me, V.flee_tries)
            elseif not braking and not s.ai_ok and s.ai_timer > 0.5 and v > 5 and v < C.PURSUIT_SPEED * 0.7 then
                -- no flee task: a gentle push twice a second, only with all
                -- four wheels on the road (the old +6 m/s every frame flung cars around)
                s.ai_timer = 0
                local ok_w, grounded = call("VEHICLE::IS_VEHICLE_ON_ALL_WHEELS", "h->b", s.vehicle)
                if ok_w and grounded == true then
                    call("VEHICLE::SET_VEHICLE_FORWARD_SPEED", "h,f32,b->", s.vehicle, v + 1.5, false)
                end
            end
        end
        -- boxed in only counts once the car got going (or tried for 10 s): a fresh
        -- flee task needs a moment, and ended the chase after 3 s before
        if d < 15 and v < 3 and (s.max_v >= 8 or s.timer > 10) then
            s.boxed_timer += dt
        else
            s.boxed_timer = 0
        end
        if d > C.PURSUIT_LOST_M and not V.tactics_air_has_visual(s) then
            s.lost_timer += dt
        else
            s.lost_timer = 0
        end
        if disabled and still_driving and V.tactics_wrecked(s, me) then
            return -- out of the wreck and running
        end
        if disabled or s.tactic_stop or (s.boxed_timer > 3 and V.type_boxed_ok(s)) or V.type_scared(s, d) or not still_driving then
            pursuits_won += 1
            V.store.set("pursuits_won", pursuits_won)
            add_xp(50, "poursuite terminee")
            V.note("pursuit")
            s.stage = "halting"
            s.timer = 0
            s.ai_ok = false
            s.held = true
            hold_vehicle(s.vehicle)
            hint("PURSUIT", "Le suspect s'est arrete ! Approchez-vous et parlez au chauffeur, puis arretez-le.", 7)
        elseif s.lost_timer > C.PURSUIT_LOST_S then
            hint("PURSUIT", "Vous avez perdu le suspect. L'appel a echoue.", 6)
            if V.bolo_add ~= nil then V.bolo_add(s, "car") end -- warrant and BOLO (suspects/bolo.luau)
            clear_stop(true)
        end
    elseif s.stage == "halting" then
        local v = speed(s.vehicle)
        local parked = false
        local p = if s.ai_ok then s.pull else nil -- not set after a pursuit
        local px, py = pos(s.vehicle)
        -- metres still to go along the road; a car that keeps to its lane arrives too
        local left = if p ~= nil and px ~= nil then (p.tx - (px :: number)) * p.fx + (p.ty - (py :: number)) * p.fy else 0
        if s.ai_ok and s.timer < 8 then
            -- done once it stands at the target; standing early (red light, queue) waits
            parked = s.timer > 2.5 and v < 1.0 and left <= C.PULL_NEAR_M
        else
            if not s.held and v >= 1.0 then -- a halt on a standing car would block the second try for 5 s
                -- task took too long (or never braked): stop where the car is
                log(string.format("pull aside: car still at %.1f m/s after %.0f s, halting it", v, s.timer))
                hold_vehicle(s.vehicle)
                s.held = true
            end
            parked = v < 1.0 or s.timer > 20
        end
        if parked and p ~= nil and px ~= nil then
            local lat = V.lateral(px :: number, py :: number, p.x, p.y, p.fx, p.fy)
            local along = ((px :: number) - p.x) * p.fx + ((py :: number) - p.y) * p.fy
            local ok_f, hx, hy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", s.vehicle)
            local aligned = if ok_f and type(hx) == "number" then hx * p.fx + hy * p.fy else 0
            log(string.format("pull aside: stopped %.1f m ahead, %.1f m right, %.1f m short, heading %.2f, after %.0f s%s",
                along, lat, left, aligned, s.timer, if p.retried then " (second try)" else ""))
            if lat < C.PULL_OK_RIGHT_M and not p.skip then
                if not p.retried then
                    p.retried = true
                    call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", s.vehicle, false)
                    if V.pull_aside(s) then
                        parked, s.held, s.timer = false, false, 0
                    end
                else
                    hint("ARRET DE CIRCULATION", "Le conducteur s'est arrete dans la voie.", 4)
                end
            end
        end
        if parked then
            lock_vehicle(s.vehicle)
            s.stage = "stopped"
            s.timer = 0
        end
    elseif s.stage == "stopped" and s.mood == "flee_late" and not s.mood_done and not s.driver_out and not s.foot and not s.cuffed
        and not V.talk_open and vehicle_of(me) == nil and d <= C.FLOOR_IT_M then
        s.mood_done = true
        remove_prompt(s.prompt)
        s.prompt = nil
        release_vehicle(s.vehicle)
        hint("PURSUIT", "Le conducteur le met au sol !", 5)
        start_pursuit(s, me)
    elseif s.stage == "stopped" then
        V.type_stopped(s, me, dt, d)
        if s.stage ~= "stopped" then
            return
        end
        -- keep the engine off so the AI driver does not drive away
        if s.timer > 1.5 or s.prompt == nil then
            s.timer = 0
            if not s.foot then
                lock_vehicle(s.vehicle)
            end
            if not s.foot and s.driver_out and s.leaving == nil and valid(s.driver) and vehicle_of(s.driver) == s.vehicle then
                log("order out: driver got back in, out again")
                V.order_out(s)
            end
        end
        -- TALK as the game's own prompt over the driver. No GameUI.group: polling a group costs 5-10 ms every tick.
        local p = s.prompt
        V.talk_wait = math.max(0, (V.talk_wait or 0) - dt)
        if V.talk_open or (V.threat ~= nil and V.threat.said and V.threat.lost < 0.3) or vehicle_of(me) ~= nil or not valid(s.driver) or dist_between(me, s.driver) > C.TALK_M then
            remove_prompt(p)
            s.prompt = false
        elseif V.talk_wait == 0 and (type(p) ~= "table" or not p:exists()) then
            remove_prompt(p)
            s.prompt = GameUI.prompt_on(s.driver, "PARLER", { x = 0, y = 0, z = 1 }, open_talk_menu) or false
            if s.prompt == false then
                V.talk_wait = 1.5
            end
        end
    end
end

local function seat_free(veh: string, seat: number): boolean
    local ok, free = call(C.SEAT_FREE_NATIVE, "h,i32->b", veh, seat)
    return ok and free == true
end

C.SEATS = { 1, 2, 0 }
C.TALK_M = 5

C.BOOK_AT_DOOR_M = 8 -- prisoner this close to the station point = booked
C.ESCORT_MAX_S = 60 -- booked anyway after this long at the station

-- at the station: out of the car (warp; no verified leave-vehicle task), then the escort
function V.unload_prisoner(p: Prisoner)
    if vehicle_of(p.ped) ~= nil then
        call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", p.ped)
    end
    p.stage = "escort"
    p.timer = 0
    p.task_timer = 99
    hint("PRISONNIER", p.name .. " est sorti du vehicule. Escortez le detenu jusqu'au poste pour l'enregistrer.", 6)
end

local function update_prisoners(me: string, dt: number)
    local my_car = vehicle_of(me)
    local keep: { Prisoner } = {}
    for _, p in prisoners do
        local alive = valid(p.ped) and not is_dead(p.ped)
        local done = false
        if not alive and valid(p.ped) and V.shot_by_player(me, p.ped) then
            V.use_of_force(me, "custody", nil)
        end
        if not alive then
            remove_blip(p.blip)
            done = true
        else
            p.timer += dt
            if V.cuffs_busy(p.ped) and p.stage ~= "transport" then
                p.timer = 0 -- no new task over the running arrest
            elseif p.stage == "cuffed" and not V.tasks_broken then
                -- walk after the officer; get in once the officer sits in a car nearby
                local d = dist_between(me, p.ped)
                p.task_timer = (p.task_timer or 0) + dt
                if my_car ~= nil and d < 30 then
                    while p.seat_try <= #C.SEATS and not seat_free(my_car, C.SEATS[p.seat_try]) do
                        p.seat_try += 1
                    end
                    if p.seat_try <= #C.SEATS then
                        task_call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->",
                            p.ped, my_car, 15000, C.SEATS[p.seat_try], 2.0, 1)
                        p.stage = "boarding"
                        p.timer = 0
                        hint("PRISONNIER", p.name .. " monte dans votre voiture.", 3)
                    end
                elseif (p.task_timer :: number) > 2.5 and d < 60 then
                    p.task_timer = 0
                    prisoner_follow(p, me)
                end
            elseif p.stage == "boarding" then
                local ok_in, inside = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", p.ped, false, false, false)
                if ok_in and inside then
                    p.stage = "loading"
                    p.timer = 2 -- the loading stage confirms it at once
                elseif my_car == nil then
                    p.stage = "cuffed" -- the officer got out again: follow
                    p.task_timer = 99
                elseif p.timer > 15 then
                    -- walking in did not work: seat them directly
                    call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p.ped, my_car, C.SEATS[p.seat_try])
                    p.stage = "loading"
                    p.timer = 0
                    log("prisoner seated directly after 15 s")
                end
            elseif p.stage == "cuffed" then
                if my_car ~= nil and dist_between(me, p.ped) < C.LOAD_IN_CAR_M then
                    -- find a free seat and put the prisoner in it
                    while p.seat_try <= #C.SEATS and not seat_free(my_car, C.SEATS[p.seat_try]) do
                        p.seat_try += 1
                    end
                    if p.seat_try <= #C.SEATS then
                        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p.ped, false)
                        call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p.ped, my_car, C.SEATS[p.seat_try])
                        p.stage = "loading"
                        p.timer = 0
                    end
                end
            elseif p.stage == "loading" then
                if p.timer > 1.0 then
                    local ok_in, inside = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", p.ped, false, false, false)
                    if ok_in and inside then
                        p.stage = "in_car"
                        if #stations > 0 then
                            hint("PRISONNIER", p.name .. " est dans votre vehicule. Rejoignez l'un de vos commissariats.", 6)
                        else
                            hint("PRISONNIER", p.name .. " est dans votre voiture. Aucun poste defini : appeler le transport (" .. ctl("transport") .. ").", 6)
                        end
                    else
                        p.seat_try += 1 -- that seat did not work, try the next one
                        if V.tasks_broken then
                            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p.ped, true)
                        end
                        p.stage = "cuffed"
                        if p.seat_try > #C.SEATS then
                            p.seat_try = 1
                            hint("PRISONNIER", "Impossible d'asseoir le prisonnier. Appeler le transport (" .. ctl("transport") .. ").", 5)
                        end
                    end
                end
            elseif p.stage == "in_car" then
                local ok_in, inside = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", p.ped, false, false, false)
                if ok_in and not inside then
                    log(string.format("prisoner %s left the car by itself (officer in a car: %s)", p.name,
                        tostring(my_car ~= nil)))
                    if V.tasks_broken then
                        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p.ped, true)
                    end
                    p.stage = "cuffed"
                    p.seat_try = 1
                    p.task_timer = 99
                elseif #stations > 0 and near_station(me) and (my_car == nil or speed(my_car) < 1.5) then
                    V.unload_prisoner(p)
                end
            elseif p.stage == "escort" then
                -- out of the car at the station: follows you to the door, booked there
                local si = nearest_station(me)
                local st = if si ~= nil then stations[si] else nil
                local qx, qy, qz = pos(p.ped)
                local to_door = if st ~= nil and qx ~= nil
                    then dist(qx :: number, qy :: number, qz :: number, st.x, st.y, st.z) else 0
                if to_door <= C.BOOK_AT_DOOR_M or p.timer > C.ESCORT_MAX_S or (V.tasks_broken and p.timer > 3) then
                    log(string.format("prisoner %s at the door, %.0f m from the station point after %.0f s", p.name, to_door, p.timer))
                    -- mugshot first: the face close-up, then the booking and its report (carriere/booking.luau)
                    p.stage, p.timer = "mugshot", 0
                    call("TASK::CLEAR_PED_TASKS", "h,b->", p.ped, false)
                    V.face_cam(p.ped, me)
                    hint("ECROU", "Photo d'identite judiciaire de " .. p.name .. ".", 3)
                elseif my_car ~= nil and not near_station(me) then
                    p.stage = "cuffed" -- you drove off again: they get back in
                    p.seat_try = 1
                    p.task_timer = 99
                else
                    p.task_timer = (p.task_timer or 0) + dt
                    if (p.task_timer :: number) > 2.5 then
                        p.task_timer = 0
                        prisoner_follow(p, me)
                    end
                end
            elseif p.stage == "mugshot" then
                if p.timer >= (if V.face_cam_enabled then C.MUGSHOT_S else 0) then
                    log(string.format("prisoner %s booked", p.name))
                    book_prisoner(p, false)
                    done = true
                end
            elseif p.stage == "transport" then
                if not V.van_coming(p.ped) then
                    p.stage = "cuffed" -- the van failed or was lost in a reload: call again
                    p.task_timer = 99
                end
            end
        end
        if not done then
            table.insert(keep, p)
        end
    end
    prisoners = keep
end

-- a van drives up and takes them (lib/leonida_responder/missions/scene.luau); they wait where they stand
function V.send_transport(p: Prisoner)
    if vehicle_of(p.ped) ~= nil then
        call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", p.ped)
    end
    p.stage, p.timer = "transport", 0
    V.request_van(p.ped, function()
        local i = table.find(prisoners, p)
        if i ~= nil then
            table.remove(prisoners, i)
            book_prisoner(p, true, true)
        end
    end)
end

local function call_transport()
    for _, p in prisoners do
        if p.stage == "cuffed" or p.stage == "in_car" or p.stage == "escort" then
            V.send_transport(p)
            return
        end
    end
    hint("DISPATCH", "Vous n'avez aucun prisonnier en attente de transport.", 4)
end

-- Patrol partner: talk to officers, ride together: lib/leonida_responder/renforts/partner.luau
require("leonida_responder/renforts/partner")({ C = C, V = V, GameUI = GameUI, pick = pick, log = log, call = call, valid = valid, handle_buf = handle_buf, pos = pos, dist_between = dist_between, vehicle_of = vehicle_of, is_dead = is_dead, is_cop_quiet = is_cop_quiet, hint = hint, follow_blip = follow_blip, remove_blip = remove_blip, remove_prompt = remove_prompt, task_call = task_call, officer_spots = officer_spots, scan_officers = scan_officers, seat_free = seat_free, stop = function() return stop end })

-- Backup unit and radio traffic: lib/leonida_responder/renforts/backup.luau
-- 2026-12-17: backup tasks, two pursuit units, transport officer, lane at any standing car, backup siren ; 2026-12-19: group, yield and shop dressing run in the Rust plugin; showroom without the part scan; measurement off ; 2026-12-19: backup driving runs in the Rust plugin ; measurement on again, into vise.log, GameUI parts timed; no native prompt groups (frame drops); command line stays beside document cards; lights without a hidden driver (test); command group back bottom right; command group removed again (lag); command group back, never polled; voice through the Rust plugin, group kept after a press (modules reload only when this file changes)
require("leonida_responder/renforts/backup")({ C = C, V = V, log = log, hint = hint, call = call, pos = pos, valid = valid,
    dist_between = dist_between, vehicle_of = vehicle_of, is_dead = is_dead, handle_buf = handle_buf,
    follow_blip = follow_blip, remove_blip = remove_blip, driver_of = driver_of, rand = rand, pick = pick,
    nearby_vehicles = nearby_vehicles, speed = speed, stop = function() return stop end, clock = function() return clock_s end })

-- Accident scene, tow truck, ambulance: lib/leonida_responder/missions/scene.luau
require("leonida_responder/missions/scene")({ C = C, V = V, GameUI = GameUI, log = log, hint = hint, call = call, pos = pos, valid = valid,
    dist_between = dist_between, vehicle_of = vehicle_of, is_dead = is_dead, handle_buf = handle_buf,
    follow_blip = follow_blip, remove_blip = remove_blip, driver_of = driver_of, rand = rand, pick = pick,
    add_xp = add_xp, make_record = make_record, is_cop_quiet = is_cop_quiet, nearby_vehicles = nearby_vehicles, speed = speed,
    stop = function() return stop end })

-- Traffic makes room for the light bar and at a stop: lib/leonida_responder/gyrophares/yield.luau (cars react staggered, stop at the side)
require("leonida_responder/gyrophares/yield")({ C = C, V = V, log = log, call = call, pos = pos, valid = valid, dist_between = dist_between,
    vehicle_of = vehicle_of, driver_of = driver_of, is_dead = is_dead, is_cop_quiet = is_cop_quiet,
    nearby_vehicles = nearby_vehicles, speed = speed, clock = function() return clock_s end,
    stop = function() return stop end, prisoners = function() return prisoners end })

-- Patrol car showroom (camera, browse, buy by rank; car reads spread over ticks by time): lib/leonida_responder/garage/showroom.luau
require("leonida_responder/garage/showroom")({ C = C, V = V, log = log, hint = hint, call = call, pos = pos, valid = valid,
    vehicle_of = vehicle_of, is_dead = is_dead, handle_buf = handle_buf, driver_of = driver_of,
    nearby_vehicles = nearby_vehicles, xp = function() return xp end, GameUI = GameUI,
    on_duty = function() return on_duty end })
-- Police parts and paint of a bought patrol car: lib/leonida_responder/garage/shop.luau
require("leonida_responder/garage/shop")({ C = C, V = V, log = log, hint = hint, call = call, valid = valid, driver_of = driver_of,
    nearby_vehicles = nearby_vehicles })


-- Dispatch and officer radio voice clips: lib/leonida_responder/radio/voice.luau
require("leonida_responder/radio/voice")({ C = C, V = V, log = log, hint = hint, player_ped = player_ped, pos = pos, on_duty = function() return on_duty end })


local function update_dispatch(dt: number)
    local covered = V.show ~= nil or V.want_showroom or V.ui_busy or V.panel ~= nil or V.screen_shown == false
        or (V.talk_open and (GameUI.is_menu_open() or V.cop_menu_open))
    if offer ~= nil then
        local toast = V.offer_toast
        if covered then
            if toast ~= nil then
                toast.expires = clock_s + offer_timer
            end
            return
        end
        offer_timer -= dt
        if offer_timer <= 0 then
            offer = nil
            V.offer_place = nil
            next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
            hint("DISPATCH", "Appel reaffecte a une autre unite.", 4)
            V.say({ V.voice_pick("gone") })
        end
        return
    end
    local requested = V.radio_force_dispatch == true
    V.radio_force_dispatch = false
    if (covered and not requested) or stop ~= nil or V.search ~= nil or V.sp ~= nil or V.respond ~= nil or V.scene ~= nil or V.shootout ~= nil or ((not callouts_enabled or V.radio_hold_dispatch) and not requested) then
        return
    end
    next_callout -= dt
    if next_callout <= 0 then
        local me = player_ped()
        local kind, place = V.pick_kind(me)
        if kind == nil or (kind.require_place and place == nil) then
            next_callout = 8
            if requested then hint("CENTRAL", "Aucun lieu adapte a proximite. Demandez un autre appel.", 5) end
            return
        end
        offer = kind
        offer_timer = C.CALLOUT_ACCEPT_S
        V.offer_place = place
        V.dispatch_rotation.record(kind, place)
        log("dispatch rotation: " .. kind.id .. " at " .. (if place ~= nil then place.name else "local"))
        V.api_offered(kind)
        local kind_clip = V.voice_pick("kind_" .. offer.id, 1 + #(offer.more or {}))
        local variant = tonumber(string.match(kind_clip, "%d+$")) or 1
        local brief = if variant == 1 then offer.brief else offer.more[variant - 1]
        if not V.voice_has(kind_clip) then
            kind_clip = "kind_" .. offer.id
        end
        if offer.voice ~= nil and not V.voice_has(kind_clip) then
            -- a call with no clip of its own borrows one that fits (missions/calls.luau `voice`); its text stays its own
            kind_clip, brief = "kind_" .. offer.voice, offer.brief
        end
        local where = V.area_of(me)
        if place ~= nil and me ~= nil then
            local b = (brief:gsub(" near you%.", "."))
            b = (b:gsub(" in your area%.", "."))
            brief = string.format("%s Pres de %s, a %s.", b, place.name,
                string.lower(V.fmt_dist(V.place_dist(me, place))))
            where = V.voice_place(place.x, place.y)
        end
        -- stays until the call is taken or runs out (update_hud closes it)
        V.offer_toast = hint("DISPATCH: " .. string.upper(offer.title), brief, C.CALLOUT_ACCEPT_S,
            { key = "accept", label = "Accepter", secondary = { key = "decline", label = "Refuser" } })
        V.say({ if offer.officerdown then "od_alarm" else V.voice_pick("intro"), kind_clip, "place_" .. where, V.voice_pick("ask") })
    end
end

C.STAGE_TEXT = {
    locate = "Rejoignez le repere rouge et faites ranger le vehicule",
    pursuit = "POURSUITE : immobilisez le suspect",
    halting = "The driver is pulling over",
    stopped = "Walk up and TALK to the driver",
}

C.TALK_KEY_M = 8 -- standing next to the vehicle or its driver
C.STAGE_NEXT = {
    locate = "Rejoignez le repere rouge et faites ranger le vehicule",
    pursuit = "Ram or box in the suspect",
    halting = "The driver is pulling over",
    stopped = "Walk up and talk to the driver",
}

-- Armed drivers who get out after the stop (fists or a run on foot): lib/leonida_responder/suspects/armed.luau
require("leonida_responder/suspects/armed")({ C = C, V = V, log = log, hint = hint, call = call, valid = valid, is_dead = is_dead,
    dist_between = dist_between, vehicle_of = vehicle_of, rand = rand, pick = pick, add_xp = add_xp, clear_stop = clear_stop })

-- Driver types (how they flee and give up): lib/leonida_responder/suspects/types.luau
require("leonida_responder/suspects/types")({ C = C, V = V, log = log, hint = hint, call = call, valid = valid, vehicle_of = vehicle_of,
    dist_between = dist_between, pos = pos, rand = rand, clock = function() return clock_s end })

-- Pursuit tactics (spike reactions, PIT, backup joining, air unit tracking): lib/leonida_responder/suspects/tactics.luau
require("leonida_responder/suspects/tactics")({ C = C, V = V, log = log, hint = hint, call = call, rand = rand,
    vehicle_of = vehicle_of, speed = speed, dist_between = dist_between, add_xp = add_xp })

-- A gun pointed at a person: fear, hands up, arrest (+ probe), and the command button (X): lib/leonida_responder/controles/command.luau
V.open_talk = open_talk_menu
require("leonida_responder/controles/command")({ C = C, V = V, GameUI = GameUI, log = log, hint = hint, call = call, valid = valid, is_dead = is_dead,
    dist_between = dist_between, vehicle_of = vehicle_of, rand = rand, pos = pos, stop = function() return stop end })

-- Bridge to our own native plugin (give weapons): lib/leonida_responder/technique/native.luau
-- 2026-12-19: teleport can run in the Rust plugin
require("leonida_responder/technique/teleport")({ C = C, V = V, log = log, hint = hint, call = call, valid = valid, pos = pos, vehicle_of = vehicle_of,
    get_stations = function(): { Station } return stations end, station_name = station_name })
require("leonida_responder/garage/modscan")({ C = C, V = V, log = log, hint = hint, pos = pos, handle_buf = handle_buf, call = call, valid = valid, dist_between = dist_between,
    vehicle_of = vehicle_of, nearby_vehicles = nearby_vehicles })
require("leonida_responder/technique/native")({ C = C, V = V, log = log, hint = hint, call = call, valid = valid, pos = pos, dist_between = dist_between,
    is_cop_quiet = is_cop_quiet, hex = function(h: string): string return V.hex(h) end,
    on_duty = function() return on_duty end })
require("leonida_responder/renforts/group")({ C = C, V = V, log = log, hint = hint, call = call, valid = valid, dist_between = dist_between,
    vehicle_of = vehicle_of, driver_of = driver_of, is_dead = is_dead, is_cop_quiet = is_cop_quiet, handle_buf = handle_buf,
    stop = function() return stop end })

-- Backup menu, design Backup-HUD, small, framed, fast van, chase units with the chase task, driver skill, siren, shipped police kit, ram only when close, mind the traffic (hold D-pad Up): lib/leonida_responder/renforts/backupmenu.luau
require("leonida_responder/renforts/backupmenu")({ C = C, V = V, log = log, stop = function() return stop end,
    screen = function() return V.screen_w, V.screen_h end })
-- Full panels: locker room, weapon store, shift report (UI kit): lib/leonida_responder/affichage/screens.luau
require("leonida_responder/affichage/screens")({ C = C, V = V, log = log, toasts = toasts, clock_s = function() return clock_s end,
    on_duty = function() return on_duty end, vehicle_of = vehicle_of, get_xp = function() return xp end,
    screen = function() return V.screen_w, V.screen_h end })

-- Unified police radio: all actions use the existing gameplay state and requests.
require("leonida_responder/radio/radio")({ C = C, V = V, log = log, GameUI = GameUI,
    vehicle_of = vehicle_of, valid = valid, distance = dist_between,
    latest_message = function(): any return toasts[1] end,
    offer_message = function(): any return V.offer_toast end,
    available = function(me: string): boolean
        return V.screen_shown ~= false and not is_dead(me)
    end,
    context = function(): any
        local me = V.tick_me
        local s = stop
        local in_car = me ~= nil and vehicle_of(me) ~= nil
        local interaction = if s ~= nil and s.stage == "stopped" then (if s.foot then "Parler a la personne" else "Parler au conducteur")
            elseif V.scene_near ~= nil then "Parler au conducteur"
            elseif V.shootout ~= nil and V.shootout.phase == "search" then "Securiser la scene / saisir les armes"
            elseif not in_car and V.cop_near ~= nil then "Parler a l'agent"
            else "Faire ranger le vehicule"
        return {
            duty = on_duty, swat = V.duty_mode == "swat", suspended = clock_s < V.suspended_until,
            station = me ~= nil and near_station(me), in_car = in_car,
            offer = offer ~= nil, offer_title = if offer ~= nil then offer.title else nil,
            busy = s ~= nil or V.search ~= nil or V.sp ~= nil or V.respond ~= nil or V.scene ~= nil or V.shootout ~= nil,
            pursuit = s ~= nil and not s.foot and s.stage == "pursuit", secure = V.can_secure(s),
            partner = V.partner ~= nil, prisoners = #prisoners,
            threat = V.threat ~= nil and V.threat.said,
            threat_car = V.threat ~= nil and V.threat.s ~= nil and not V.threat.s.foot and not V.threat.s.driver_out,
            interaction = interaction, callouts = callouts_enabled, hud = show_hud, icons = show_icons,
            performance = V.store.get("measure_performance") == true,
        }
    end,
    action = function(id: string, value: any, me: string): string?
        if id=="roadblock" or id=="roadblock_clear" or id=="air" or id=="dismiss_units" or id=="availability" or id=="read_transmission" then return V.extra_radio_action(id,value,me)
        elseif id == "mdt_plate" or id == "mdt_entry" or id == "mdt_bolo" then return V.mdt_action(id, value)
        elseif id == "badge" then return V.flash_badge(me) -- controles/stop_anyone.luau
        elseif id == "duty" then want_duty = true
        elseif id == "accept" then want_accept = true
        elseif id == "decline" then V.want_decline = true
        elseif id == "callout" then want_callout_now = true
        elseif id == "mission" then V.test = { kind = value, label = value, dispatch = true }
        elseif id == "end" then want_end = true
        elseif id == "stop" then want_stop = true
        elseif id == "command" then V.pick_n, V.want_command = value, true
        elseif id == "transport" then want_transport = true
        elseif id == "unit" then V.want_unit = value
        elseif id == "service" then V.want_service = value
        elseif id == "code" then V.radio_want = value
        elseif id == "partner" and V.partner ~= nil then V.open_cop_menu(V.partner.ped)
        elseif id == "dismiss" then V.want_dismiss = true
        elseif id == "locker" then V.want_locker = true
        elseif id == "armory" then V.open_store(me)
        elseif id == "garage" then V.want_showroom = true
        elseif id == "suspension" then V.want_clear_suspension = true
        elseif id == "lights" then V.want_lights = true
        elseif id == "siren" then V.want_siren = true
        elseif id == "pattern" then V.want_pattern = true
        elseif id == "help" then V.controls_want = true
        elseif id == "language" then
            V.want_language = value
            return "Langue appliquee."
        elseif id == "preset" then return V.binding_layout(value)
        elseif id == "reset" then return V.reset_bindings()
        elseif id == "toggle" then
            if value == "callouts" then
                callouts_enabled = not callouts_enabled
                V.store.set("callouts_enabled", callouts_enabled)
            elseif value == "voice" then
                V.voice_enabled = not V.voice_enabled
                V.store.set("dispatch_voice", V.voice_enabled)
                if not V.voice_enabled then V.voice_queue = {} end
            elseif value == "chatter" then
                V.radio_chatter = not V.radio_chatter
                V.store.set("radio_chatter", V.radio_chatter)
            elseif value == "hud" then
                show_hud = not show_hud
                V.store.set("show_hud", show_hud)
            elseif value == "yield" then
                C.YIELD_ON = not C.YIELD_ON
                V.store.set("yield_traffic", C.YIELD_ON)
            elseif value == "uniform" then
                V.uniform_enabled = not V.uniform_enabled
                V.store.set("uniform_on_duty", V.uniform_enabled)
                if V.uniform_enabled and V.morph_enabled then
                    V.morph_enabled = false
                    V.store.set("morph_on_duty", false)
                end
            elseif value == "suspects" then
                C.SUSPECT_OWN = not C.SUSPECT_OWN
                V.store.set("own_suspects", C.SUSPECT_OWN)
            elseif value == "icons" then
                show_icons = not show_icons
                V.store.set("show_station_icons", show_icons)
            elseif value == "animals" then
                V.animal_filter = not V.animal_filter
                V.store.set("animal_filter", V.animal_filter)
            elseif value == "face_cam" then
                V.toggle_face_cam()
            elseif value == "npc_voice" then
                V.toggle_npc_voice()
            elseif value == "performance" then
                V.store.set("measure_performance", V.store.get("measure_performance") ~= true)
                return "Journal de performances : applique au prochain lancement."
            end
            return "Parametre enregistre."
        end
        return nil
    end })

-- License close-up (the face of the person checked): lib/leonida_responder/affichage/facecam.luau
require("leonida_responder/affichage/facecam")({ C = C, V = V, log = log, call = call, pos = pos, valid = valid })

-- First tasks for new players: lib/leonida_responder/affichage/intro.luau
require("leonida_responder/affichage/intro")({ C = C, V = V, log = log, hint = hint, on_duty = function() return on_duty end,
    stop = function() return stop end, vehicle_of = vehicle_of, get_xp = function() return xp end,
    show_hud = function() return show_hud end,
    station = function(me: string): (any, number)
        local i, d = nearest_station(me)
        return if i ~= nil then stations[i] else nil, d
    end })

-- On-board computer (MDT): lib/leonida_responder/radio/mdt.luau
require("leonida_responder/radio/mdt")({ C = C, V = V, log = log, hint = hint, valid = valid, rand = rand, make_record = make_record })

-- Patrol radar and random traffic events: lib/leonida_responder/missions/radar.luau
require("leonida_responder/missions/radar")({ C = C, V = V, log = log, hint = hint, call = call, valid = valid, is_dead = is_dead,
    pos = pos, speed = speed, rand_int = rand_int, pick = pick, driver_of = driver_of, vehicle_of = vehicle_of,
    dist_between = dist_between, follow_blip = follow_blip, move_blip = move_blip, remove_blip = remove_blip,
    nearby_vehicles = nearby_vehicles, is_cop_quiet = is_cop_quiet, add_xp = add_xp, free = free_vehicle_and_driver,
    on_duty = function() return on_duty end, stop = function() return stop end,
    search = function() return V.search end, offer = function() return offer end })

-- Evidence markers at finds and bodies: lib/leonida_responder/affichage/evidence.luau
require("leonida_responder/affichage/evidence")({ C = C, V = V, log = log, pos = pos, valid = valid,
    clock = function(): number return clock_s end, stop = function(): any return stop end })

-- Ambient world events on foot (fights, bag snatches, drunks): lib/leonida_responder/missions/ambient.luau
require("leonida_responder/missions/ambient")({ C = C, V = V, log = log, hint = hint, call = call, valid = valid,
    is_dead = is_dead, vehicle_of = vehicle_of, dist_between = dist_between, rand = rand, pick = pick,
    follow_blip = follow_blip, move_blip = move_blip, remove_blip = remove_blip, handle_buf = handle_buf,
    is_cop_quiet = is_cop_quiet, add_xp = add_xp,
    stop = function(): any return stop end, prisoners = function(): any return prisoners end,
    busy = function(): boolean
        return V.search ~= nil or V.sp ~= nil or offer ~= nil or V.respond ~= nil or V.scene ~= nil or V.shootout ~= nil
    end })

local function update_hud(me: string)
    -- the dispatch message goes as soon as the call is taken or gone
    local ot = V.offer_toast
    if ot ~= nil and offer == nil then
        ot.expires = math.min(ot.expires, clock_s + 0.2)
        V.offer_toast = nil
    end
    -- the patrol box only shows during a shift
    if not on_duty then
        hud_lines = {}
        V.hud = nil
        return
    end
    local lines = {}
    local rank, next_xp = rank_of(xp)
    local h: { [string]: any } = {
        rank = rank, xp = xp, next_xp = next_xp, arrests = arrests, citations = citations, pay = V.pay, rep = V.rep,
        pursuits = pursuits_won, prisoners = #prisoners, status = "", alert = false,
    }
    V.hud = h
    table.insert(lines, "LEONIDA FIRST RESPONDER - EN SERVICE")
    if next_xp ~= nil then
        table.insert(lines, string.format("%s %d / %d XP", rank, xp, next_xp))
    else
        table.insert(lines, string.format("%s %d XP", rank, xp))
    end
    table.insert(lines, string.format("Arrestations %d Citations %d Poursuites %d", arrests, citations, pursuits_won))
    if on_duty then
        local s = stop
        if s ~= nil then
            table.insert(lines, string.format("%s (%.0fm)", s.kind.title, dist_between(me, s.vehicle)))
            table.insert(lines, C.STAGE_TEXT[s.stage] or s.stage)
            h.head = string.upper(s.kind.title)
            h.dist = V.fmt_dist(dist_between(me, s.vehicle))
            if s.foot then
                h.sub = s.record.name
                h.status = C.FOOT_STAGE_NEXT[s.stage] or s.stage
            else
                h.sub = "Plaque " .. s.record.plate
                h.status = C.STAGE_NEXT[s.stage] or s.stage
            end
            h.alert = s.stage == "pursuit" or s.stage == "foot_chase"
            h.alert_text = if h.alert then "PURSUIT" else nil
            if s.stage == "stopped" then
                -- the game's TALK prompt is out of reach on tall cars (trucks): the stop key talks too
                h.prompt = { key = if V.pad and vehicle_of(me) == nil then "talk" else "stop", label = if s.foot then "Parler a la personne" else "Parler au conducteur" }
                h.prompt2 = V.command_prompt() or { key = "finish", label = "Terminer le controle" }
            else
                h.prompt = { key = "finish", label = "Terminer le controle" }
            end
        elseif V.shootout ~= nil then
            local fight = V.shootout
            h.head = string.upper(fight.kind.title)
            h.sub = fight.place.name
            h.status = if fight.phase == "prepare" then "Restez dans le secteur"
                elseif fight.phase == "ready" then "Approchez-vous de la scene"
                elseif fight.left == 0 and not fight.prep_done then "Autres suspects signales"
                else string.format("Suspects actifs : %d", fight.left)
            h.alert, h.alert_text = true, if fight.phase == "fight" then "COUPS DE FEU" else "SUSPECTS ARMES"
            h.prompt = { key = "finish", label = "Quitter l'intervention" }
            if fight.phase == "search" then
                h.status = "Rejoignez le repere a pied"
                h.dist = V.fmt_dist(V.place_dist(me, fight.search_point))
                h.alert_text = if fight.search_stage == 2 then "VERIFICATION DU PERIMETRE" else "SAISIE DES ARMES"
                h.prompt2 = h.prompt
                h.prompt = { key = "stop", label = if fight.search_stage == 2 then "Securiser le secteur" else "Saisir les armes" }
            end
            table.insert(lines, string.format("%s : %s", fight.kind.title, h.status))
        elseif V.scene ~= nil then
            table.insert(lines, "Accident de la route : parlez aux conducteurs")
            V.scene_hud(h, me)
            local cp = V.command_prompt()
            if cp ~= nil then
                h.prompt2 = cp
            end
        elseif V.respond ~= nil then
            local r = V.respond
            local d = V.place_dist(me, r.place)
            table.insert(lines, string.format("%s : conduire vers %s (%s)", r.kind.title, r.place.name, V.fmt_dist(d)))
            h.head = string.upper(r.kind.title)
            h.sub, h.dist = r.place.name, V.fmt_dist(d)
            h.status = "Rejoignez le repere jaune"
            h.prompt = { key = "finish", label = "Annuler l'intervention" }
        elseif offer ~= nil then
            table.insert(lines, string.format("CENTRAL : %s  - %s pour repondre (%d s)", offer.title, ctl("accept"), math.ceil(offer_timer)))
            h.head = string.upper(offer.title)
            h.status = "Le central attend votre reponse"
            local op = V.offer_place
            if op ~= nil then
                h.sub, h.dist = op.name, V.fmt_dist(V.place_dist(me, op))
            end
            h.alert = true
            h.alert_text = string.format("APPEL EN ATTENTE  %d S", math.ceil(offer_timer))
            h.prompt = { key = "accept", label = "Accepter" }
        else
            table.insert(lines, "Patrouille. " .. ctl("stop") .. " arrete la voiture devant vous.")
            h.head = if V.duty_mode == "swat" then "PATROUILLE SWAT" else "EN PATROUILLE"
            if V.cop_near ~= nil then
                h.status = "Un agent se trouve a proximite"
                h.prompt = { key = if V.pad then "talk" else "stop", label = "Parler a l'agent" }
            else
                h.status = "Faites ranger le vehicule devant vous"
                h.prompt = { key = "radio", label = "Ouvrir la radio" }
            end
        end
        if #prisoners > 0 then
            table.insert(lines, string.format("Detenus en detention : %d", #prisoners))
        end
    end
    if #stations == 0 then
        table.insert(lines, "Aucune station definie : F4 > Extensions > Leonida First Responder : Lieux")
    end
    h.area = string.upper(V.voice_place_name())
    local pt = V.partner
    if pt ~= nil then
        h.partner = string.upper(pt.name) .. (if pt.waiting then "  ·  WAITING" else "")
    end
    hud_lines = lines
end

function V.run_test(me: string)
    local t = V.test
    V.test = nil
    if stop ~= nil or V.search ~= nil or V.sp ~= nil or V.respond ~= nil or V.scene ~= nil or V.shootout ~= nil then
        hint("ESSAYER", "Terminez d'abord l'appel en cours (" .. ctl("finish") .. ").", 4)
        return
    end
    local kind = V.kind_by_id(t.kind)
    if not V.call_allowed_on_duty(kind) then
        hint("ESSAYER", "En service SWAT, choisissez une intervention a haut risque.", 4)
        return
    end
    offer = nil
    V.offer_place = nil
    log("test call: " .. t.label)
    V.force_armed = t.armed == true
    if t.dispatch or t.mood == "far" or kind.require_place then
        local place = V.pick_call_place(me, kind.places, kind.require_place)
        if place ~= nil then
            V.dispatch_rotation.record(kind, place)
            V.begin_respond(me, kind, place)
            return
        end
        if t.mood == "far" or kind.require_place then
            hint("ESSAYER", "Aucun lieu adapte a cette intervention a proximite.", 4)
            return
        end
        if not kind.scene then
            if V.hunt(me, kind, nil) then
                hint("ESSAYER", t.label .. " : recherche du suspect en cours.", 4)
            else
                hint("ESSAYER", "Aucun suspect disponible dans le secteur.", 4)
            end
            return
        end
    end
    if kind.scene then
        if not V.begin_scene(me, kind, nil) then
            hint("ESSAYER", "Moins de deux voitures avec chauffeurs a 8-95 m de vous.", 4)
        end
        return
    end
    V.force_mood = t.mood
    if t.ahead then -- the test person is made right in front of the officer
        if vehicle_of(me) ~= nil then
            V.force_mood = nil
            hint("ESSAYER", "Sortez d'abord du vehicule.", 4)
            return
        end
        if V.spawn_suspect == nil or not V.spawn_suspect(me, kind, nil, false, true) then
            V.force_mood = nil
            hint("ESSAYER", "Pas de terrain libre devant nous, ou nos propres suspects sont partis.", 4)
        end
        return
    end
    if kind.on_foot then
        if not V.find_foot_suspect(me, kind) then
            V.force_mood = nil
            hint("ESSAYER", "Personne a pied a 8-90 m de chez vous.", 4)
        end
        return
    end
    if not start_search(me, "callout", kind) then
        V.force_mood = nil
        hint("ESSAYER", "Le central ne peut pas effectuer de recherche pour le moment.", 4)
        return
    end
    hint("ESSAYER", t.label .. ": le central recherche un chauffeur.", 4)
end

-- Work survives a script reload (stop, prisoners, partner, call): lib/leonida_responder/technique/resume.luau
require("leonida_responder/technique/resume")({ C = C, V = V, GameUI = GameUI, log = log, hint = hint, call = call, valid = valid, is_dead = is_dead,
    begin_stop = begin_stop, clear_stop = clear_stop, move_blip = move_blip, follow_blip = follow_blip,
    hold_vehicle = hold_vehicle, lock_vehicle = lock_vehicle,
    stop = function(): any return stop end, prisoners = function(): any return prisoners end })

-- ---------------------------------------------------------------------------
-- Main tick
-- ---------------------------------------------------------------------------

local started = false
local hud_accum = 0.0
local blip_check_accum = 0.0
local slow_accum = 0.0

C.UI_WAIT_S = 10 -- the game must be on screen this long before the UI kit loads its pictures
V.ui_ready = false
V.ui_go = nil :: number? -- set by the main tick, taken by the UI kit tick
V.ui_missed = 0
MT.install() -- measurement only: wraps the functions above, once
V.tick_body = function(dt: number)
    if V.stations_dirty then -- a callout pack added stations (technique/api.luau)
        V.stations_dirty = false
        stations = load_stations()
        set_station_labels()
        refresh_station_blips()
    end
    V.update_face_cam(dt)
    V.api_tick(dt)
    MT.lap() -- measurement only: MT.lap(name) books the time since the last lap under that name
    local step = if dt > 0 and dt < 0.5 then dt else (1 / 60)
    clock_s += step
    -- the HUD draws nothing on loading screens / fades (the overlay's fonts are
    -- not ready there and showed as blocks)
    V.hud_frames = 0
    V.screen_check = (V.screen_check or 0) - step
    if V.screen_check <= 0 then
        V.screen_check = 0.25
        local ok_fade, faded_in = call("CAMERA::IS_SCREEN_FADED_IN", "->b")
        V.screen_shown = not ok_fade or faded_in == true
    end
    -- seconds the game has been on screen without a break (see V.ui_ready)
    V.shown_s = if V.screen_shown then (V.shown_s or 0) + step else 0
    -- frame times differ every run, so they make a good random seed
    rng_state = (rng_state + math.floor(step * 1e6)) % 2147483646 + 1

    -- the shop's handler stopped while the shop was open: do not leave the player frozen and invisible
    V.shop_beat = (V.shop_beat or 0) + 1
    if V.shop_beat > 90 and V.show ~= nil then
        log("showroom: its handler stopped, closing")
        V.close_showroom(false, true)
    end

    if V.want_language ~= nil then
        local id = V.want_language
        V.want_language = nil
        if V.locale.select(id) then
            V.locale_changed = true
            for _, prompt in station_prompts do remove_prompt(prompt) end
            station_prompts = {}
            if stop ~= nil and stop.prompt then remove_prompt(stop.prompt); stop.prompt = nil end
            for _, toast in toasts do
                if toast.body ~= nil then
                    toast.lines = V.locale.wrap(V.locale.text(toast.body), C.TOAST_WRAP)
                    local cached: any = toast
                    cached.lines_text, cached.wrap_key = nil, nil
                end
            end
            hint("RADIO", "Langue appliquee.", 5)
        end
    end
    if V.menu_build() then
        return -- a menu page was built: that is enough work for one tick
    end
    V.menu_tick(step)
    pcall(V.tp_sync, step)
    if V.radio_want ~= nil then
        local id = V.radio_want
        V.radio_want = nil
        pcall(V.radio_code, id)
    end
    if V.cheat_want ~= nil then
        local e = V.cheat_want
        V.cheat_want = nil
        local ok, err = pcall(function()
            if e[3] == "xp" then
                V.cheat_xp(if e[4] ~= nil then e[4] else -xp)
            else
                V.cheat_pay(if e[4] ~= nil then e[4] else -V.pay)
            end
        end)
        if not ok then
            log("cheat failed: " .. tostring(err))
        end
    end
    MT.lap("menu")
    -- A focused menu owns its input. In particular a radio direction/validation must never also invoke a gameplay shortcut.
    local menu_busy = V.radio_active() or V.panel ~= nil or V.show ~= nil or V.bk ~= nil
        or V.ui_busy or GameUI.is_menu_open()
    local radio_key = V.bind_hit("radio")
    local radio_pad = pad_chord("DPAD_DOWN")
    if on_duty and offer ~= nil and (not menu_busy or V.radio_shortcuts()) then
        local plain_right = not vise.input.pad_is_down("LB") and not vise.input.pad_is_down("RB")
            and vise.input.pad_just_pressed("DPAD_RIGHT")
        if V.bind_hit("decline") or pad_chord("DPAD_LEFT") then
            V.want_decline = true
        elseif key_accept() or pad_chord("DPAD_RIGHT") or plain_right then
            want_accept = true
        end
    end
    if not menu_busy and (radio_key or radio_pad) then
        V.radio_request = true
        V.radio_request_pad = radio_pad
    elseif not menu_busy then
        if key_duty() then want_duty = true end
        local plain_left = on_duty and not vise.input.pad_is_down("LB")
            and not vise.input.pad_is_down("RB") and vise.input.pad_just_pressed("DPAD_LEFT")
        if V.up_held(on_duty) then V.want_backup = true end
        if key_stop() or pad_chord("DPAD_UP") or plain_left then want_stop = true end
        if on_duty and not vise.input.pad_is_down("LB") and not vise.input.pad_is_down("RB")
            and vise.input.pad_just_pressed("Y") then
            V.want_talk_y = true
        end
        if key_end() or (offer == nil and pad_chord("DPAD_LEFT")) then want_end = true end
        if key_transport() or pad_chord_rb("DPAD_RIGHT") then want_transport = true end
        if V.bind_hit("computer") or V.computer_held(on_duty) then V.want_computer = true end
        if V.key_backup() and on_duty then V.want_backup = true end
        if on_duty and (key_command() or (V.threat ~= nil and not vise.input.pad_is_down("LB")
                and not vise.input.pad_is_down("RB") and vise.input.pad_just_pressed("X"))) then
            V.want_command = true
        end
        local siren_tap = alt_tapped()
        if vise.input.is_down("SHIFT") then V.shift_t, V.shift_check = now_s(), true end
        local in_car = V.tick_me ~= nil and vehicle_of(V.tick_me) ~= nil
        if in_car then
            if V.bind_hit("pattern") then V.want_pattern = true
            elseif V.bind_hit("lights") then V.want_lights = true end
        end
        if pad_chord_rb("DPAD_UP") then V.want_lights = true end
        if (C.ALT_SIREN and siren_tap and in_car) or pad_chord_rb("DPAD_DOWN") then V.want_siren = true end
        if vise.input.pad_just_pressed("L3") then
            V.l3_taps += 1
            V.l3_timer = C.DOUBLE_TAP_S
        end
        if key_hud() then
            show_hud = not show_hud
            V.store.set("show_hud", show_hud)
        end
    else
        V.alt_held, V.alt_used = vise.input.is_down("ALT"), true
        V.up_held(false)
        V.computer_held(false)
        V.backup_menu_keys(on_duty)
    end

    if not vise.native.available() then
        return
    end

    if not V.first_native_logged then
        V.first_native_logged = true
        log("first tick: natives available, GameUI.update")
    end
    MT.lap("keys")
    GameUI.update()
    MT.lap("gameui")

    local me = player_ped()
    V.tick_me = me -- the key block above reads it one tick late (fine for a key press)
    if me == nil then
        return
    end
    V.station_check_t = (V.station_check_t or 0) - step
    if V.station_check_t <= 0 then
        local _, d = nearest_station(me)
        V.station_near, V.station_check_t = d <= 110 and #stations > 0, 0.25
    end
    V.keep_station_area(me, V.station_near == true, on_duty, step)
    V.update_teleport(me, step) -- works on and off duty (the menu click is handled here)
    V.update_group(me, step) -- the partner (or the F4 test officer) in the player's ped group

    if not V.player_logged then
        V.player_logged = true
        log("first tick: player found, ui kit waits for the loading screen to end")
    end
    -- The kit's first ticks make two big textures. During the loading screen the game sometimes refuses one and
    -- crashes (0x80000003, E_INVALIDARG in create_texture, 2026-12-11 and 2026-12-12), so they wait until it is over.
    if not V.ui_ready and V.shown_s >= C.UI_WAIT_S then
        V.ui_ready = true
        log(string.format("ui kit starts now (%.0f s after the first tick)", clock_s))
    end
    -- V.UI.tick itself runs in its own handler (see "UI kit tick" below): drawing has its own step budget
    if V.UI ~= nil and V.ui_ready then
        if V.ui_go ~= nil then -- not taken since the last tick
            V.ui_missed += 1
            if V.ui_missed > 30 then
                log("ui kit tick stopped, plain menus from now on")
                V.UI = nil
                V.stop_page = nil
                V.talk_open = false
            end
        else
            V.ui_missed = 0
        end
        V.ui_go = step
    end
    V.ui_busy = V.UI ~= nil and V.UI.busy()
    if V.UI ~= nil and not V.kit_hud_on then
        V.kit_hud_on = pcall(V.UI.hud, V.kit_hud)
    end
    MT.lap("kit_state")
    V.update_screens(me, step)
    V.radio_tick(me, step)
    if V.radio_request then
        V.radio_request = false
        local from_pad = V.radio_request_pad
        V.radio_request_pad = false
        if not V.open_radio() then
            if from_pad then V.want_pad_duty = true
            else hint("RADIO", "Radio indisponible pour le moment. Fermez les autres menus.", 3) end
        end
    end
    V.update_closeup(me, step) -- before the off-duty return: it has to put the camera back
    V.update_intro(me, step)
    if V.card_error ~= nil then
        log("document card failed: " .. V.card_error)
        V.card_error = nil
    end
    if V.card ~= nil and V.card.keep ~= nil then -- a report card on its own timer (carriere/booking.luau)
        V.card.keep -= dt
        if V.card.keep <= 0 then V.card = nil end
    elseif V.card ~= nil and (stop == nil or stop.record ~= V.card.rec) then
        local scene_card = false
        if V.scene ~= nil then
            for _, actor in V.scene.actors do
                if actor.rec == V.card.rec then scene_card = true; break end
            end
        end
        if not scene_card then V.card = nil end
    end
    if V.stop_page ~= nil and not V.ui_busy then
        V.stop_page = nil -- closed by the kit (B on the main page)
        V.talk_open = false
    end

    if V.menu_next ~= nil and V.panel == nil and not GameUI.is_menu_open() then
        local open_next = V.menu_next
        V.menu_next = nil
        open_next()
    end

    if not started then
        started = true
        log("first tick: sweep blips")
        V.sweep_blips(V.same_session())
        log("first tick: screen size")
        read_screen_size()
        log("first tick: station labels")
        set_station_labels()
        log("first tick: station blips")
        refresh_station_blips()
        log(string.format("loaded; %d station(s)", #stations))
        if V.same_session() then
            V.resume_duty = V.saved_on_duty
        else
            V.forget_uniform()
            V.duty_mode = "patrol"
            V.store.set("on_duty_saved", false)
            V.store.set("duty_mode", "patrol")
        end
        if not V.resume_duty then
            V.join_police(me, false) -- a reload that ended off duty left the police settings on
        end
        V.stamp_session()
        if V.resume_duty then
            V.resume_duty = false
            V.resuming = true
            set_duty(me, true)
            V.resuming = false
            log("back on duty after the script reload")
            V.load_work(me)
        else
            V.store.remove("work") -- a new game: the people of the last one are gone
        end
    end

    if V.want_screen_read then
        V.want_screen_read = false
        V.screen_from = ""
        read_screen_size()
    end
    V.screen_check_t += step
    if V.screen_check_t >= 3.0 then -- the window may be resized, and the overlay may not be up at the first tick
        V.screen_check_t = 0.0
        read_screen_size()
    end
    MT.lap("screens_blips")
    update_return()
    V.update_shop_place(me, step)
    V.update_places(me)
    V.stamp_timer += step
    if V.stamp_timer >= C.STAMP_EVERY_S then
        V.stamp_timer = 0
        V.stamp_session()
        if V.save_loaded then
            V.save_loaded = false
            V.cancel_swat_uniform(me, true)
            V.dress = nil
            V.forget_uniform()
            if on_duty then
                V.wear_uniform(me)
            end
        end
    end
    MT.lap("places_shop")
    V.update_uniform(me, step)
    if V.post_morph_timer >= 0 then
        V.post_morph_timer -= step
        if V.post_morph_timer < 0 and on_duty then
            V.keep_duty_protection(me, 0, true)
            issue_duty_kit(me)
        end
    end
    V.lights_timer -= step
    if V.lights_timer <= 0 then
        V.lights_timer = 0.5
        if on_duty then
            V.keep_lights(me)
        else
            V.lights_veh = nil
            V.drop_ghost("off duty")
        end
    end
    -- lights only: keep the siren muted (re-applied each second)
    if V.mute_veh ~= nil then
        V.mute_timer -= step
        if V.mute_timer <= 0 then
            V.mute_timer = 1.0
            if valid(V.mute_veh) then
                call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", V.mute_veh, true)
            else
                V.mute_veh = nil
            end
        end
    end
    if V.siren_check_timer >= 0 then
        V.siren_check_timer -= step
        if V.siren_check_timer < 0 and V.siren_check_veh ~= nil and valid(V.siren_check_veh) then
            local ok_l, now_l = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", V.siren_check_veh)
            local ok_a, now_a = call("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON", "h->b", V.siren_check_veh)
            log(string.format("siren: later the car says lights=%s sound=%s (wanted lights=%s)",
                if ok_l then tostring(now_l) else "?", if ok_a then tostring(now_a) else "?", tostring(V.siren_want_lights)))
            -- the game's own button flips the bar too, sometimes late: switch again (at most twice)
            if ok_l and now_l ~= V.siren_want_lights and (V.siren_retry or 0) < 2 and vehicle_of(me) == V.siren_check_veh then
                V.siren_retry = (V.siren_retry or 0) + 1
                call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", V.siren_check_veh, V.siren_want_lights and not V.siren_want_sound)
                call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS", "h,b->", V.siren_check_veh, V.siren_want_lights)
                V.siren_check_timer = 0.8
                log("siren: not as wanted, switched again")
            end
        end
    end
    MT.lap("uniform_lights")
    V.update_emergency(me, step)
    if V.shift_check and now_s() - V.shift_t > 0.4 then
        V.shift_check = false
        local st, car = V.bar, vehicle_of(me)
        if st ~= nil and st.veh == car and st.pattern > 0 and V.pattern_later == nil then
            local _, lit = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", car)
            if lit ~= true then
                call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", car, not st.sound)
                call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS", "h,b->", car, true)
            end
            pcall(vise.native.call, "VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE", "h,i32,i32,i32->", car, 0, 0, 0)
            V.pattern_later = { car = car, pattern = st.pattern, t = 0.25 }
        end
    end
    if V.pattern_later ~= nil then
        local pl = V.pattern_later
        pl.t -= step
        if pl.t <= 0 then
            V.pattern_later = nil
            if valid(pl.car) then
                pcall(vise.native.call, "VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE", "h,i32,i32,i32->", pl.car, pl.pattern, 0, 0)
            end
        end
    end
    if V.bar_read ~= nil then
        V.bar_read -= step
        if V.bar_read <= 0 then
            V.bar_read = nil
            local rc = vehicle_of(me)
            if rc ~= nil then
                local _, rl = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", rc)
                local _, ra = call("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON", "h->b", rc)
                log("bar: car says lights=" .. tostring(rl) .. " sound=" .. tostring(ra))
            end
        end
    end
    -- Q = lights (on/off), Shift+Q = next light pattern, Alt tap = siren sound.
    -- Light bar: _SET_EMERGENCY_VEHICLE_SIREN_STATE(veh, 0..5, 0, 0) (0 = off, 1..5 = patterns; confirmed in game
    -- 2026-12-14; SET_VEHICLE_SIREN only flipped a flag with no visible light). Sound: SET_VEHICLE_HAS_MUTED_SIRENS.
    if V.want_siren then
        V.want_siren = false
        local car = vehicle_of(me)
        if car == nil then
            hint("PATROUILLE", "Montez d'abord dans une voiture de police.", 3)
        elseif V.siren_job == nil then
            local st = V.bar
            if st == nil or st.veh ~= car then
                st = { veh = car, pattern = 0, sound = false }
                V.bar = st
            end
            if st.sound then
                -- Alt only drives the siren: mute it, the light bar stays
                call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", car, true)
                st.sound, V.siren_sound = false, false
                V.mute_veh, V.mute_timer = car, 1.0
                hint("PATROUILLE", "Sirene eteinte.", 2)
            else
                V.siren_job = { car = car, t = 0.0, i = 1, steps = {
                    { 0.0, "state0" }, { 0.3, "flag_off_if_on" }, { 0.6, "flag_on" }, { 0.9, "pattern" }, { 1.5, "read" },
                    { 1.55, "done_on" } } }
                V.engine_start(car)
            end
        end
    end
    if V.siren_job ~= nil then
        local jb = V.siren_job
        jb.t += step
        local sj = jb.steps[jb.i]
        if sj ~= nil and jb.t >= sj[1] then
            jb.i += 1
            local act, car = sj[2], jb.car
            local st = V.bar
            if not valid(car) then
                V.siren_job = nil
            elseif act == "state0" then
                pcall(vise.native.call, "VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE", "h,i32,i32,i32->", car, 0, 0, 0)
            elseif act == "flag_off_if_on" then
                local _, on = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", car)
                log("siren job: flag reads " .. tostring(on) .. " before the clean-up")
                -- not only when the flag reads true: it reads false after state0 while the siren still sounds
                call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS", "h,b->", car, false)
            elseif act == "flag_on" then
                call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", car, false)
                call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS", "h,b->", car, true) -- siren on (1B9107B9A2DDFF65, VISE name is wrong); SET_VEHICLE_SIREN gave no sound
            elseif act == "pattern" then
                local pat = V.pattern_pref or 1
                pcall(vise.native.call, "VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE", "h,i32,i32,i32->", car, pat, 0, 0)
                st.pattern, st.sound = pat, true
                V.lights_veh, V.mute_veh, V.siren_sound = car, nil, true
                V.lights_left, V.lights_tries = false, 0
                hint("PATROUILLE", "Lumieres et sirene allumees.", 2)
            elseif act == "read" then
                local _, rl = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", car)
                local _, ra = call("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON", "h->b", car)
                log("siren job: car says lights=" .. tostring(rl) .. " sound=" .. tostring(ra))
            elseif act == "done_off" then
                st.pattern, st.sound = 0, false
                V.lights_veh, V.siren_sound = nil, false
                hint("PATROUILLE", "Lumieres et sirene eteintes.", 2)
                V.siren_job = nil
            elseif act == "done_on" then
                V.siren_job = nil
            end
        end
    end
    if V.want_lights or V.want_pattern then
        local want_pattern = V.want_pattern
        V.want_lights, V.want_pattern = false, false
        local car = vehicle_of(me)
        if car == nil then
            hint("PATROUILLE", "Montez d'abord dans une voiture de police.", 3)
        else
            local st = V.bar
            if st == nil or st.veh ~= car then
                local ok_l, l = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", car)
                st = { veh = car, pattern = if ok_l and l == true then (V.pattern_pref or 1) else 0, sound = false }
                V.bar = st
            end
            local pattern, sound = st.pattern, st.sound
            do
                if want_pattern then
                    pattern = if pattern == 0 then (V.pattern_pref or 1) else (pattern % 5) + 1
                else
                    if pattern == 0 then
                        pattern = V.pattern_pref or 1
                    else
                        pattern, sound = 0, false
                    end
                end
                if pattern > 0 then
                    V.pattern_pref = pattern
                    V.engine_start(car)
                end
                local sub, p3 = 0, 0
                local want_pattern_now = pattern
                if want_pattern and st.pattern > 0 and pattern > 0 then
                    -- changing the pattern of a running bar made it go dark: switch it off first, set the new one a moment later
                    V.pattern_later = { car = car, pattern = pattern, t = 0.25 }
                    want_pattern_now = 0
                end
                local ok_e, err_e = pcall(vise.native.call, "VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE", "h,i32,i32,i32->", car,
                    want_pattern_now, sub, p3)
                if not ok_e then
                    log("bar: siren state native failed: " .. tostring(err_e))
                    hint("PATROUILLE", "La barre lumineuse est en panne (voir journal).", 3)
                else
                    st.pattern, st.sound = pattern, sound
                    if pattern == 0 then
                        call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS", "h,b->", car, false)
                    end
                    if pattern > 0 then
                        -- lights only = muted, so a car muted earlier can still sound later
                        call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", car, not sound)
                    end
                    V.siren_sound = sound
                    V.mute_veh = nil
                    V.lights_veh = if pattern > 0 then car else nil
                    V.lights_left, V.lights_tries = false, 0
                    V.em_target = nil
                    V.siren_check_timer = -1
                    if pattern > 0 then
                        V.learn_car(car)
                    end
                    V.bar_read = 0.8
                    log(string.format("bar: pattern=%d sound=%s", pattern, tostring(sound)))
                    hint("PATROUILLE", if pattern == 0 then "Lumieres eteintes." elseif sound then string.format("Feux (modele %d) et sirene allumes.", pattern)
                        else string.format("Feux allumes (modele %d), sirene eteinte.", pattern), 2)
                end
            end
        end
    end
    if V.l3_taps > 0 then
        V.l3_timer -= step
        -- wait out the window even after two presses: the game flips the
        -- lights on each press, and those flips must be done before we read
        if V.l3_timer <= 0 then
            local taps = V.l3_taps
            V.l3_taps = 0
            local car = vehicle_of(me)
            if car ~= nil and V.is_police_car(car) then
                toggle_emergency(me, false, false, taps)
            end
        end
    end
    -- adding / removing a station needs the same menu row twice within 5 s, so
    -- a stray press while navigating the menu with a pad changes nothing
    local kind = want_add_station
    if kind ~= nil then
        want_add_station = nil
        if confirm("add_" .. kind) then
            add_station(me, kind)
        else
            hint("PATROUILLE", "Selectionnez \"Ajouter " .. (if kind == "sheriff" then "departement du sherif" else "poste de police") .. " ici\" a nouveau dans les 5 s pour confirmer.", 5)
        end
    end
    if want_remove_station then
        want_remove_station = false
        if confirm("remove") then
            remove_nearest_station(me)
        else
            hint("PATROUILLE", "Selectionnez a nouveau \" Supprimer la station la plus proche \" dans les 5 s pour confirmer.", 5)
        end
    end
    if V.want_restock or V.want_locker then
        V.want_restock, V.want_locker = false, false
        if not on_duty then
            hint("PATROUILLE", "Prenez d'abord votre service (" .. ctl("duty") .. ").", 4)
        elseif not near_station(me) then
            hint("PATROUILLE", "Les vestiaires sont a vos postes.", 4)
        else
            V.open_locker(me)
        end
    end
    if V.locker_pick ~= nil then
        local pick_i = V.locker_pick
        V.locker_pick = nil
        if on_duty then
            V.locker_buy(me, pick_i)
        end
    end
    if V.want_clear_suspension then
        V.want_clear_suspension = false
        V.clear_suspension(clock_s)
    end
    if V.want_pad_duty then
        V.want_pad_duty = false
        if V.panel == nil and V.show == nil and not GameUI.is_menu_open() then
            if on_duty and (not V.at_station(me) or vehicle_of(me) ~= nil) then
                V.want_backup = true
            else
                want_duty = true
            end
        end
    end
    if V.duty_menu_open and not V.radio_active() and not GameUI.is_menu_open() then
        V.duty_menu_open, V.talk_open = false, false
    end
    if V.duty_mode_pick ~= nil then
        local mode = V.duty_mode_pick
        V.duty_mode_pick, want_duty = nil, false
        if not is_dead(me) then
            toggle_duty(me, mode)
        end
    elseif want_duty then
        want_duty = false
        toggle_duty(me)
    end

    MT.lap("siren_stations")
    V.update_backup_retiring(me, step)
    if on_duty then
        if V.want_talk_y then
            V.want_talk_y = false
            if V.radio_quick_talk(me, stop, V.scene_near, V.cop_near) then
                call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, 0xCEFD9220, false)
            end
        end
        if V.test ~= nil then
            V.run_test(me)
        end
        if want_callout_now then
            want_callout_now = false
            if stop == nil and offer == nil then
                next_callout = 0
                V.radio_force_dispatch = V.radio_active()
            end
        end
        if V.want_decline then
            V.want_decline, want_accept = false, false
            if offer ~= nil then
                offer, V.offer_place = nil, nil
                offer_timer = 0
                next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
                if V.offer_toast ~= nil then V.offer_toast.expires = clock_s; V.offer_toast = nil end
                hint("CENTRAL", "10-4, appel reaffecte a une autre unite.", 4)
                V.say({ V.voice_pick("gone") })
            end
        elseif want_accept then
            want_accept = false
            accept_offer(me)
        end
        if want_stop then
            want_stop = false
            local s = stop
            if s ~= nil and s.stage == "stopped" then
                -- the game's TALK prompt hangs over the driver and is out of reach in tall
                -- cars (trucks, 2026-12-11), so the stop key opens the talk menu as well
                -- a menu the game closed by itself leaves talk_open behind: heal it
                if V.talk_open and not V.radio_active() and not GameUI.is_menu_open() and not V.cop_menu_open then
                    log("talk menu: flag was stuck, menu not open; reset")
                    V.talk_open = false
                end
                -- trucks: the driver sits high in the cab, so the car counts as well
                local d_drv = if valid(s.driver) then dist_between(me, s.driver) else 999
                local d_car = if valid(s.vehicle) then dist_between(me, s.vehicle) else 999
                log(string.format("stop key at stopped car: driver %.1f m, car %.1f m, talk_open %s",
                    d_drv, d_car, tostring(V.talk_open)))
                if V.talk_open then
                    -- already talking
                elseif math.min(d_drv, d_car) <= C.TALK_KEY_M then
                    open_talk_menu()
                else
                    hint("ARRET DE CIRCULATION", "Approchez-vous d'abord du chauffeur.", 3)
                end
            elseif V.check_shootout_scene(me) then
                -- the interaction belongs to the active SWAT scene
            elseif V.scene ~= nil and V.scene_near ~= nil and V.open_scene_talk() then
                -- on foot next to a driver of the accident scene: its talk menu opened
            elseif vehicle_of(me) == nil and V.cop_near ~= nil and valid(V.cop_near) then
                V.open_cop_menu(V.cop_near :: string) -- on foot next to an officer: talk
            elseif vehicle_of(me) == nil and stop == nil and V.stop_anyone(me) then
                -- on foot facing someone: they are stopped (controles/stop_anyone.luau)
            elseif V.shootout == nil then
                self_initiated_stop(me)
            end
        end
        if want_end and V.respond ~= nil then
            want_end = false
            V.cancel_respond("Intervention annulee.")
            next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
        end
        if want_end then
            want_end = false
            if stop ~= nil then
                clear_stop(true)
                hint("DISPATCH", "L'appel est termine.", 4)
            elseif V.scene ~= nil then
                V.clear_scene(false, "Vous avez quitte l'appel.")
                next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
            elseif V.shootout ~= nil then
                V.clear_shootout(me, "Vous avez quitte l'intervention.")
            elseif V.search ~= nil or V.sp ~= nil then
                V.search = nil
                V.cancel_spawn_suspect()
                next_callout = rand_int(C.CALLOUT_MIN_S, C.CALLOUT_MAX_S)
                hint("CENTRAL", "Recherche annulee.", 4)
            end
        end
        if V.want_computer then
            V.want_computer = false
            V.open_computer(me) -- affichage/computer.luau
        end
        if want_transport then
            want_transport = false
            call_transport()
        end

        -- the game puts the wanted level back sometimes; keep it clear on duty
        slow_accum += step
        if slow_accum > 2 then
            slow_accum = 0
            V.join_police(me, true) -- restore relationship and story flags after a morph or reload
        end

        -- lethal force check: remember when the player last fired
        local ok_sh, shooting = call("PED::IS_PED_SHOOTING", "h->b", me)
        if ok_sh and shooting == true then
            V.last_shot = clock_s
        end
        if V.want_suspend then
            V.want_suspend = false
            V.suspended_until = clock_s + C.SUSPEND_S
            set_duty(me, false)
            end
        MT.lap("input_actions")
        V.update_respond(me, step)
        V.update_locker(me, step)
        V.update_backup(me, step)
        V.update_scene(me, step)
        V.update_yield(me, step)
        if on_duty then
            V.update_gunpoint(me, step) -- stop anyone at gunpoint (controles/stop_anyone.luau)
            V.update_bolos(me, step)
        end
        V.update_command(me, step)
        V.update_native(me, step)
        V.update_radar(me, step)
        V.update_events(me, step)
        V.update_npc_voice(me, step)
        if on_duty then
            V.update_ambient(me, step)
            V.update_evidence(me, step)
        else
            V.evidence_draws = {}
            if V.ambient ~= nil then V.end_ambient("off duty") end
        end
        V.shop_me, V.shop_dt = me, step -- done by the shop's own handler below
        MT.lap("modules")
        if V.shootout == nil then V.update_chatter(step) end
        V.shift_tick(step)
        V.save_work_tick(step)
        MT.lap("chatter_save")
        MT.timed("search", update_search, me) -- measurement only: MT.timed returns the same result as the call
        if V.update_spawn_suspect ~= nil then
            V.update_spawn_suspect(me, step)
        end
        MT.timed("dispatch", update_dispatch, step)
        MT.timed("stop", update_stop, me, step)
        MT.timed("prisoners", update_prisoners, me, step)
        V.update_partner(me, step) -- also keeps nearby officers calm (V.calm_cops)
    else
        -- Off duty too (2026-12-12): the officers around the station reacted to the player getting into a police car
        -- (it looks like a carjack to the game) and attacked. Calm them the same way as on duty.
        V.calm_timer = (V.calm_timer or 0) - step
        if V.calm_timer <= 0 then
            V.calm_timer = 1.5
            V.calm_cops(me)
        end
        V.want_computer = false
        if want_accept or want_stop or want_end or want_transport or want_callout_now or V.test ~= nil then
            V.test = nil
            hint("PATROUILLE", "Vous n'etes pas en service. Prenez d'abord votre service (" .. ctl("duty") .. ").", 4)
        end
        want_accept, want_stop, want_end, want_transport, want_callout_now = false, false, false, false, false
        V.want_decline, V.radio_force_dispatch, V.want_talk_y = false, false, false
    end

    V.update_shootout(me, step)
    V.update_air_support(me, step)
    V.update_roadblock(me, step)
    MT.lap("stop_group")
    V.update_voice(step)
    V.update_drive_on(step)

    MT.lap("voice")
    hud_accum += step
    if hud_accum > 0.25 then
        hud_accum = 0
        update_station_prompts(me)
        update_hud(me)
    end
    MT.lap("station_hud")
    blip_check_accum += step
    if blip_check_accum > 10 then
        blip_check_accum = 0
        check_station_blips()
    end
    MT.lap("blip_check")
    -- every tick, so the icons stay pinned to the stations while the camera turns
    update_station_icons(me, step)
    MT.lap("station_icons")
    V.update_animal_filter(on_duty)
    MT.lap("animal_filter")
    update_targets(me, step)
    MT.lap("targets")
    MT.timed("police_cars", update_police_cars, me, step)
    MT.lap("police_cars")
end

-- UI kit tick: its own handler, registered before the main one. VISE gives every handler 20000 steps per tick; sharing
-- them with the mod's work stopped everything when a long message was drawn (2026-12-12).
vise.on_tick(function(_dt: number)
    local step = V.ui_go
    if step == nil then
        return
    end
    V.ui_go = nil
    if V.UI == nil then
        return
    end
    local ok_ui, err_ui = pcall(MT.timed, "uikit_draw", V.UI.tick, step)
    V.ui_flush(step)
    if not ok_ui then
        log("ui kit tick failed, plain menus from now on: " .. tostring(err_ui))
        V.UI = nil
        V.stop_page = nil
        V.talk_open = false
    end
end)

-- Own cost per tick (vise.time.clock, VISE 0.5.0; the sandbox has no `os`, so the first version of this block never measured
-- anything): one log line every 30 s, "perf: ... ms" (roadmap 0.C: the log shows 36-44 Hz instead of 144 Hz, is it us?)
do
    local clk: (() -> number)? = nil
    local vt: any = (vise :: any).time
    if vt ~= nil and vt.clock ~= nil then
        clk = vt.clock
    end
    local sum, worst, count, since = 0.0, 0.0, 0, 0.0
    vise.on_tick(function(dt: number)
        local t0 = if clk ~= nil then (clk :: any)() else 0
        V.tick_body(dt)
        MT.tick_end(dt) -- measurement only
        if clk ~= nil then
            local ms = ((clk :: any)() - t0) * 1000
            MT.slow_tick(ms)
            sum += ms
            if ms > worst then
                worst = ms
            end
        end
        count += 1
        since += dt
        if since >= 30 then
            if clk ~= nil then
                log(string.format("perf: own tick %.2f ms average, %.1f ms worst, %d ticks in %.0f s (%.0f Hz)",
                    sum / math.max(count, 1), worst, count, since, count / since))
            else
                log(string.format("perf: no vise.time.clock in this VISE; %d ticks in %.0f s (%.0f Hz)", count, since, count / since))
            end
            sum, worst, count, since = 0.0, 0.0, 0, 0.0
        end
    end)
end
vise.on_tick(V.store.tick) -- the save file: one write at a time
-- Patrol car shop: its own handler and step budget (a patrol car has ~150 parts to read and compare).
vise.on_tick(function(dt: number)
    V.shop_beat = 0
    V.shop_raw = dt -- the real frame time, for the hitch log
    V.update_device(dt) -- every tick, on and off duty: short presses count
    local me = V.shop_me
    V.shop_me = nil
    if me ~= nil then
        V.update_showroom(me, V.shop_dt)
    end
    V.shop_settle(dt)
end)
-- ---------------------------------------------------------------------------
-- HUD (render thread: reads text only, never calls natives)
-- ---------------------------------------------------------------------------

vise.ui.on_hud(function()
    -- nothing on a loading screen: the tick stops there, or the screen is faded
    V.hud_frames = (V.hud_frames or 0) + 1
    if V.screen_shown == false or V.hud_frames > 90 then -- 0.5.0 ticks come in bursts (33-45 Hz, stalls): 20 frames hid the HUD between ticks
        return
    end
    V.locale.flush_overlay()
    if V.show ~= nil then
        V.draw_showroom() -- only the fallback renderer draws here; the kit owns its own frame
        return
    end
    if V.radio_draw_panel(V.screen_w, V.screen_h) then return end
    if V.ui_busy then
        return -- the stop page covers the screen; its card shows the results
    end
    -- labels and the suspect marker come from the UI kit (V.draw_markers) when it runs
    local kit = V.kit_hud_on and not V.hud_failed and V.UI ~= nil
    for _, icon in V.icon_draws do
        local half = icon.size / 2
        if not kit then
            vise.ui.draw_image(icon.image, icon.x - half, icon.y - icon.size, icon.size, icon.size, 1, 1, 1, 0.95)
            local text_w = #icon.label * 7
            vise.ui.draw_rect(icon.x - text_w / 2 - 5, icon.y + 2, text_w + 10, 18, 0.03, 0.06, 0.16, 0.7, 4.0)
            V.locale.overlay.draw_text(icon.x - text_w / 2, icon.y + 3, icon.label, 1, 1, 1, 1)
        end
    end

    local sd = V.suspect_draw
    if sd ~= nil and not kit then
        -- red diamond (two rotated-looking bars) with a label under it
        vise.ui.draw_rect(sd.x - 9, sd.y - 22, 18, 18, 0.9, 0.12, 0.12, 0.95, 4.0)
        vise.ui.draw_rect(sd.x - 4, sd.y - 17, 8, 8, 1, 1, 1, 0.95, 2.0)
        local w = #sd.label * 7
        vise.ui.draw_rect(sd.x - w / 2 - 5, sd.y + 2, w + 10, 18, 0.35, 0.03, 0.03, 0.8, 4.0)
        V.locale.overlay.draw_text(sd.x - w / 2, sd.y + 3, sd.label, 1, 1, 1, 1)
    end

    if kit then
        return -- the kit draws the patrol HUD, the messages and the card
    end
    -- messages, stacked under the patrol box (or where it would be)
    local ty = 260 + (if show_hud and #hud_lines > 0 then 24 + #hud_lines * 20 else 0)
    for _, t in toasts do
        if t.expires > clock_s and (V.show == nil or t ~= V.offer_toast) then
            local th = 34 + #t.lines * 18 + (if t.prompt ~= nil then (if t.prompt.secondary ~= nil then 36 else 18) else 0)
            vise.ui.draw_rect(24, ty, 420, th, 0.03, 0.06, 0.16, 0.85, 6.0)
            vise.ui.draw_rect(24, ty, 4, th, 0.95, 0.75, 0.25, 1.0, 2.0)
            V.locale.overlay.draw_text(38, ty + 7, V.display_toast_title(t.title), 0.98, 0.8, 0.35, 1.0)
            for i, line in t.lines do
                V.locale.overlay.draw_text(38, ty + 9 + i * 18, line, 0.92, 0.94, 1.0, 1.0)
            end
            local p = t.prompt
            local c = if p ~= nil then C.CONTROLS[p.key] else nil
            if p ~= nil and c ~= nil then
                V.locale.overlay.draw_text(38, ty + 9 + (#t.lines + 1) * 18, (if V.pad then c[2] else c[1]) .. ": " .. p.label,
                    0.98, 0.8, 0.35, 1.0)
                local secondary = p.secondary
                if secondary ~= nil then
                    V.locale.overlay.draw_text(38, ty + 9 + (#t.lines + 2) * 18, ctl(secondary.key) .. ": " .. secondary.label,
                        0.98, 0.8, 0.35, 1.0)
                end
            end
            ty += th + 8
        end
    end

    if not show_hud or #hud_lines == 0 then
        return
    end
    local x, y = 24, 260
    local w = 380
    local h = 14 + #hud_lines * 20
    vise.ui.draw_rect(x, y, w, h, 0.03, 0.06, 0.16, 0.82, 6.0)
    vise.ui.draw_rect(x, y, 4, h, if on_duty then 0.2 else 0.5, if on_duty then 0.45 else 0.5, if on_duty then 1.0 else 0.5, 1.0, 2.0)
    for i, line in hud_lines do
        local r, g, b = 0.9, 0.93, 1.0
        if i == 1 then
            r, g, b = 0.45, 0.68, 1.0
        elseif string.sub(line, 1, 8) == "PURSUIT:" or string.sub(line, 1, 9) == "DISPATCH:" then
            r, g, b = 1.0, 0.45, 0.4
        end
        V.locale.overlay.draw_text(x + 14, y + 7 + (i - 1) * 20, line, r, g, b, 1.0)
    end
end)

-- ---------------------------------------------------------------------------
-- Cleanup
-- ---------------------------------------------------------------------------

local function cleanup(reason: string?)
    V.drop_command_prompt()
    V.drop_officers()
    if reason == "reload" then
        -- the new version takes the work over (V.load_work): keep the suspect, the
        -- prisoners and the partner as they are; only this version's marks go
        local s = stop
        if s ~= nil then
            remove_blip(s.blip)
            remove_prompt(s.prompt)
            if V.talk_open then
                GameUI.close_menu()
                V.talk_open = false
            end
            stop = nil
        end
        for _, p in prisoners do
            remove_blip(p.blip)
        end
        prisoners = {}
        if V.partner ~= nil then
            remove_blip((V.partner :: any).blip)
            V.partner = nil
        end
    else
        clear_stop(true)
        for _, p in prisoners do
            free_prisoner(p)
        end
        prisoners = {}
        V.release_partner(nil)
    end
    V.group_unload(reason)
    V.drop_ghost("unload")
    V.close_showroom(false, true)
    V.shop_settle(99)
    V.shop_place_unload()
    if V.car_mark ~= nil then
        GameUI.remove_blip(V.car_mark.blip)
        V.car_mark = nil
    end
    V.release_backup(nil, true)
    V.clear_air_support(player_ped()) -- on a reload too: clear_stop does not run then
    V.clear_roadblock(player_ped(),nil,true)
    V.clear_scene(true, nil)
    V.clear_services(true) -- units on the road and the bodies kept for the coroner
    V.end_face_cam(true)
    V.clear_shootout(player_ped(), nil, true)
    if V.yield_release_all ~= nil then
        V.yield_release_all("unload")
    end
    V.drop_fuel_prompt()
    V.cancel_respond(nil)
    if V.drop_pre_suspect ~= nil then
        V.drop_pre_suspect()
    end
    V.forget_cop_near()
    clear_station_markers()
    clear_station_labels()
    V.icon_draws = {}
    if V.return_ped ~= nil then
        V.story_ped, V.return_ped = V.return_ped, nil
    end
    become_story_character(true)
    local me = player_ped()
    -- on a script reload the new version goes straight back on duty: keep the
    -- police group and the ignore flag, or officers aim at the armed player in
    -- the gap between the two versions (seen 2026-12-11)
    if me ~= nil and on_duty and reason ~= "reload" then
        V.join_police(me, false)
        call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", me, false)
        call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", saved_max_wanted)
    end
    if me ~= nil and not on_duty then V.leave_station_protection(me) end
    on_duty = false
end

vise.on_unload(function(reason: string)
    if reason ~= "reload" then
        pcall(V.store.flush) -- on a reload the save already belongs to the new version
    end
    if reason == "shutdown" then
        return -- natives are not available while the game closes
    end
    -- (storage writes here are lost in VISE 0.4.0; the tick keeps the state)
    cleanup(reason)
end)

vise.events.on("vise.mods.restore_all", function()
    want_end = true
end)
-- uniform: retry without cap
-- locker: patrol car row removed
-- probe
-- probe2
-- garage
-- lights: staged siren button
-- lights: slower flips
-- lights: L3 back to game semantics
-- calls added
-- reload: shorter driver-check text, fewer shade bands (kit piece budget)
-- reload: accident scene module
-- reload: radar and events
-- reload: radar look
-- reload: mph
-- reload: accident spacing
-- reload: radar v3
-- reload: partner rebuilt on the ped group
-- reload: menu module, car shop rework
-- build: 2026-12-12 introduction

-- reload: suspects may start in parked cars
-- reload: story pause
-- reload: uniform queue
-- reload: hands anim
-- reload: arrest clip length
-- reload: cuff placing waits for hands behind back ; 2026-12-19: the Lua copies of the rust modules are gone ; 1.1.6: measurement off
-- reload: early turn
-- reload: weapon test removes the stock muzzle
-- reload: weapon test uses component names
-- reload: weapon parts diagnosis
-- reload: weapon test uses slot-mod ids
-- reload: store hides the officer
-- reload: store fades the officer
-- reload: modify learns the weapon model
-- reload: store floats the weapon
-- reload: parts for the long guns
-- reload: store weapon centred
-- reload: weapon pose and parts on the floated weapon
-- reload: smaller modify HUD, sky behind the weapon
-- reload: reused weapon objects are made visible again
-- reload: sky background taken out again
