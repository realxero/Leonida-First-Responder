-- Leonida First Responder: the public callout API (Phase 1).
--
-- Other scripts (callout packs) reach the mod through VISE's cross-script calls, vise.exports, and hear what happens
-- on duty through vise.events. A pack is its own .luau file in the scripts folder; it hands its calls over as plain
-- data, the same fields as the built-in calls of missions/calls.luau. The guide is CALLOUT-API.md.
--
-- Exports (all names start with "leonida_responder."):
--   api_version()                    -> 1
--   register_callouts(pack, calls)   -> added, errors   (registering again replaces the pack's calls)
--   unregister_callouts(pack)        -> removed
--   list_callouts(pack?)             -> { id, ... }
--   register_agencies(pack, list)    -> added, errors   (data/agencies.luau fields)
--   register_stations(pack, list)    -> added, errors   (shown on the map from the next tick)
--   offer_callout(id)                -> ok, why   (dispatch gives you this call now, as the radio's mission list does)
--   status()                         -> { on_duty, mode, busy, call, prisoners, xp, rank, agency }
--   notify(title, body, seconds?)    -> shows a message the way dispatch does
-- Events (vise.events, names start with "leonida_responder:"):
--   ready { version }, callouts_changed { pack, count }, duty { on, agency }, call_offered { id, title, pack },
--   call_started { id, title, pack }, call_ended { id, title, pack, seconds }, arrest { lawful },
--   booked { name, charges = { { text, proven } } }, ticket { upheld }, release { how }, pursuit_ended {}
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint = M.log, M.hint

    C.API_VERSION = 1
    C.API_PACK_MAX = 50 -- calls in one pack
    C.API_TOTAL_MAX = 200 -- calls from all packs together
    C.API_PLACES = { gas = true, shop = true, bank = true, bar = true, auto = true, gym = true }
    C.API_CRIMES = { theft = true, drunk = true, disturbance = true, suspicious = true }
    C.API_MOODS = { flee_early = true, flee_late = true, stall = true }
    -- record fields a call may fix (suspects/traffic.luau make_record)
    C.API_RECORD = {
        license = { "Valid", "Suspended", "Expired", "None" }, registration = { "Valid", "Expired" },
        insurance = { "Valid", "None" }, warrant = "boolean", stolen = "boolean", dui = "boolean", drugs = "boolean",
        crime_arrest = "boolean", bac = "number",
    }

    local EXPORT = "leonida_responder."
    local EVENT = "leonida_responder:"

    V.api_packs = {} :: { [string]: { any } } -- pack name -> its calls
    for _, k in C.CALLOUTS do
        k.pack = k.pack or "builtin" -- the built-in calls sit in the same registry
    end

    local function emit(name: string, payload: any)
        local ok, err = pcall(vise.events.emit, EVENT .. name, payload or {})
        if not ok then log("api: event " .. name .. " not sent: " .. tostring(err)) end
    end
    V.api_emit = emit

    -- a text given as a string, or as { en = "...", fr = "...", es = "...", ["zh-CN"] = "..." }
    local function pick_text(v: any): string?
        if type(v) == "string" then return v end
        if type(v) ~= "table" then return nil end
        local lang = if V.locale ~= nil then V.locale.current() else "en"
        local t = v[lang] or v.en
        if type(t) == "string" then return t end
        for _, any_text in v do
            if type(any_text) == "string" then return any_text end
        end
        return nil
    end

    local function text_field(v: any, max: number): (string?, string?)
        local t = pick_text(v)
        if t == nil or #t == 0 then return nil, "missing or empty" end
        if #t > max then return nil, "longer than " .. max .. " bytes" end
        return t, nil
    end

    local function number_in(v: any, lo: number, hi: number): boolean
        return type(v) == "number" and v == v and v >= lo and v <= hi
    end

    local function copy_record(src: any): (any, string?)
        if type(src) ~= "table" then return nil, "record must be a table" end
        local out = {}
        for k, v in src do
            local rule = C.API_RECORD[k]
            if rule == nil then return nil, "record." .. tostring(k) .. " is not a field calls can set" end
            if type(rule) == "table" then
                if table.find(rule, v) == nil then return nil, "record." .. k .. " must be one of " .. table.concat(rule, ", ") end
            elseif type(v) ~= rule then
                return nil, "record." .. k .. " must be a " .. rule
            end
            out[k] = v
        end
        return out, nil
    end

    -- one pack call -> a call the dispatcher can use, or nil and the reason
    function V.api_check(pack: string, def: any): (any, string?)
        if type(def) ~= "table" then return nil, "a call must be a table" end
        local id = def.id
        if type(id) ~= "string" or not string.match(id, "^[%w_]+$") or #id > 40 then
            return nil, "id must be 1-40 letters, digits or _"
        end
        local where = pack .. ":" .. id
        local k: any = { id = where, pack = pack, local_id = id, source = def }
        local title, e1 = text_field(def.title, 80)
        if title == nil then return nil, where .. ": title " .. e1 end
        local brief, e2 = text_field(def.brief, 240)
        if brief == nil then return nil, where .. ": brief " .. e2 end
        k.title, k.brief = title, brief
        for _, f in { "weight", "day", "night" } do
            if def[f] ~= nil then
                if not number_in(def[f], 0, 10) then return nil, where .. ": " .. f .. " must be 0-10" end
                k[f] = def[f]
            end
        end
        for _, f in { "flee", "warrant", "contraband", "arrest_chance" } do
            if def[f] ~= nil then
                if not number_in(def[f], 0, 1) then return nil, where .. ": " .. f .. " must be 0-1" end
                k[f] = def[f]
            end
        end
        for _, f in { "stolen", "dui", "drunk", "start_pursuit", "require_place", "high_risk", "on_foot", "other_party", "fight" } do
            if def[f] ~= nil then
                if type(def[f]) ~= "boolean" then return nil, where .. ": " .. f .. " must be true or false" end
                k[f] = def[f]
            end
        end
        if def.voice ~= nil then -- a built-in dispatch clip to borrow, e.g. "shoplift" or "disturbance_2"
            if type(def.voice) ~= "string" or not string.match(def.voice, "^[%w_]+$") or #def.voice > 40 then
                return nil, where .. ": voice must be a clip name such as shoplift or disturbance_2"
            end
            k.voice = def.voice
        end
        if def.far ~= nil then
            if type(def.far) ~= "boolean" then return nil, where .. ": far must be true or false" end
            k.far = def.far
        end
        if def.moods ~= nil then
            if type(def.moods) ~= "table" then return nil, where .. ": moods must be a table" end
            local sum, m = 0, {}
            for name, p in def.moods do
                if not C.API_MOODS[name] then return nil, where .. ": unknown mood " .. tostring(name) end
                if not number_in(p, 0, 1) then return nil, where .. ": moods." .. name .. " must be 0-1" end
                sum += p
                m[name] = p
            end
            if sum > 1 then return nil, where .. ": the mood chances add up to more than 1" end
            k.moods = m
        end
        if def.places ~= nil then
            if type(def.places) ~= "table" or #def.places == 0 then return nil, where .. ": places must be a list" end
            k.places = {}
            for _, p in def.places do
                if not C.API_PLACES[p] then return nil, where .. ": unknown place " .. tostring(p) end
                table.insert(k.places, p)
            end
        elseif k.require_place then
            return nil, where .. ": require_place needs places"
        end
        if k.on_foot then
            local crime = def.crime or "suspicious"
            if not C.API_CRIMES[crime] then return nil, where .. ": crime must be theft, drunk, disturbance or suspicious" end
            k.crime = crime
        elseif def.crime ~= nil then
            return nil, where .. ": crime is for calls on foot (on_foot = true)"
        end
        if (k.other_party or k.fight) and not k.on_foot then return nil, where .. ": other_party and fight are for calls on foot" end
        if k.fight then k.other_party = true end
        if def.record ~= nil then
            local rec, err = copy_record(def.record)
            if rec == nil then return nil, where .. ": " .. err end
            k.record = rec
        end
        if def.carry_item ~= nil then
            local ci = def.carry_item
            local text = if type(ci) == "table" then pick_text(ci.text) else nil
            if text == nil or #text > 120 then return nil, where .. ": carry_item needs a text of up to 120 bytes" end
            if ci.chance ~= nil and not number_in(ci.chance, 0, 1) then return nil, where .. ": carry_item.chance must be 0-1" end
            k.carry_item = { text = text, arrest = ci.arrest == true, theft = ci.theft == true, chance = ci.chance or 0.7 }
        end
        if def.twists ~= nil then
            if type(def.twists) ~= "table" or #def.twists > 3 then return nil, where .. ": twists must be a list of up to 3" end
            k.twists = {}
            for i, t in def.twists do
                local text = if type(t) == "table" then pick_text(t.text) else nil
                if text == nil or #text > 240 then return nil, where .. ": twists[" .. i .. "] needs a text of up to 240 bytes" end
                local tw: any = { text = text, chance = t.chance or 0.3, after = t.after or 20 }
                if not number_in(tw.chance, 0, 1) or not number_in(tw.after, 0, 600) then
                    return nil, where .. ": twists[" .. i .. "] chance must be 0-1 and after 0-600 s"
                end
                if t.mood ~= nil then
                    if t.mood ~= "comply" and not C.API_MOODS[t.mood] then return nil, where .. ": twists[" .. i .. "] unknown mood" end
                    tw.mood = t.mood
                end
                if t.record ~= nil then
                    local rec, err = copy_record(t.record)
                    if rec == nil then return nil, where .. ": twists[" .. i .. "] " .. err end
                    tw.record = rec
                end
                table.insert(k.twists, tw)
            end
        end
        if def.party_title ~= nil then
            local t = pick_text(def.party_title)
            if t == nil or #t > 40 then return nil, where .. ": party_title must be up to 40 bytes" end
            k.party_title = t
        end
        if def.party_says ~= nil then
            local ps = def.party_says
            if type(ps) ~= "table" then return nil, where .. ": party_says must be { guilty = {...}, clean = {...} }" end
            k.party_says = { guilty = {}, clean = {} }
            for _, side in { "guilty", "clean" } do
                for _, line in ps[side] or {} do
                    local t = pick_text(line)
                    if t == nil or #t > 200 then return nil, where .. ": party_says." .. side .. " lines must be up to 200 bytes" end
                    table.insert(k.party_says[side], t)
                end
            end
        end
        k.more = {}
        if type(def.more) == "table" then
            for _, line in def.more do
                local t = pick_text(line)
                if t ~= nil and #t <= 240 and #k.more < 4 then table.insert(k.more, t) end
            end
        end
        if #k.more == 0 then k.more = { brief } end
        return k, nil
    end

    local function remove_pack(pack: string): number
        local n = 0
        for _, list in { C.CALLOUTS, C.SWAT_CALLOUTS } do
            for i = #list, 1, -1 do
                if list[i].pack == pack then
                    table.remove(list, i)
                    if list == C.CALLOUTS then n += 1 end
                end
            end
        end
        V.api_packs[pack] = nil
        return n
    end

    local function pack_total(): number
        local n = 0
        for _, list in V.api_packs do n += #list end
        return n
    end

    function V.register_callouts(pack: any, calls: any): (number, { string })
        local errors: { string } = {}
        if type(pack) ~= "string" or not string.match(pack, "^[%w_%-]+$") or #pack > 32 or pack == "builtin" then
            return 0, { "pack must be 1-32 letters, digits, _ or -, and not 'builtin'" }
        end
        if type(calls) ~= "table" then return 0, { "calls must be a list" } end
        remove_pack(pack)
        local room = math.min(C.API_PACK_MAX, C.API_TOTAL_MAX - pack_total())
        local added: { any } = {}
        local seen: { [string]: boolean } = {}
        for i, def in calls do
            local k, err = V.api_check(pack, def)
            if k == nil then
                table.insert(errors, "call " .. i .. ": " .. tostring(err))
            elseif seen[k.id] then
                table.insert(errors, "call " .. i .. ": id " .. k.local_id .. " is used twice")
            elseif #added >= room then
                table.insert(errors, "call " .. i .. ": no room left (" .. C.API_PACK_MAX .. " per pack, " .. C.API_TOTAL_MAX .. " in all)")
            else
                seen[k.id] = true
                table.insert(added, k)
                table.insert(C.CALLOUTS, k)
                if k.high_risk then table.insert(C.SWAT_CALLOUTS, k) end
            end
        end
        if #added > 0 then V.api_packs[pack] = added end
        for _, e in errors do log("api: pack " .. pack .. ": " .. e) end
        log(string.format("api: pack %s registered %d call(s), %d refused", pack, #added, #errors))
        emit("callouts_changed", { pack = pack, count = #added })
        return #added, errors
    end

    function V.unregister_callouts(pack: any): number
        if type(pack) ~= "string" or pack == "builtin" then return 0 end
        local n = remove_pack(pack)
        if n > 0 then
            log(string.format("api: pack %s removed %d call(s)", pack, n))
            emit("callouts_changed", { pack = pack, count = 0 })
        end
        return n
    end

    -- ---------------------------------------------------------------------------------------------
    -- Agencies and stations from packs (data/agencies.luau has the built-in ones)
    -- ---------------------------------------------------------------------------------------------
    C.API_STATIONS_MAX = 10 -- stations in one pack
    C.API_AGENCIES_MAX = 10

    local function good_pack(pack: any): boolean
        return type(pack) == "string" and string.match(pack, "^[%w_%-]+$") ~= nil and #pack <= 32 and pack ~= "builtin"
    end

    local function agency_exists(id: string): boolean
        for _, a in C.AGENCIES do
            if a.id == id then return true end
        end
        return false
    end

    function V.register_agencies(pack: any, list: any): (number, { string })
        if not good_pack(pack) then return 0, { "pack must be 1-32 letters, digits, _ or -, and not 'builtin'" } end
        if type(list) ~= "table" then return 0, { "agencies must be a list" } end
        for i = #C.AGENCIES, 1, -1 do
            if C.AGENCIES[i].pack == pack then table.remove(C.AGENCIES, i) end
        end
        local added, errors = 0, {}
        for i, d in list do
            local id = if type(d) == "table" then d.id else nil
            local name = if type(d) == "table" then pick_text(d.name) else nil
            if type(id) ~= "string" or not string.match(id, "^[%w_]+$") or #id > 24 then
                table.insert(errors, "agency " .. i .. ": id must be 1-24 letters, digits or _")
            elseif name == nil or #name > 60 then
                table.insert(errors, "agency " .. i .. ": name must be up to 60 bytes")
            elseif d.kind ~= nil and d.kind ~= "police" and d.kind ~= "sheriff" then
                table.insert(errors, "agency " .. i .. ": kind must be police or sheriff")
            elseif added >= C.API_AGENCIES_MAX then
                table.insert(errors, "agency " .. i .. ": at most " .. C.API_AGENCIES_MAX .. " per pack")
            else
                local uniforms = {}
                for _, u in (if type(d.uniforms) == "table" then d.uniforms else {}) do
                    if type(u) == "string" then table.insert(uniforms, u) end
                end
                local short = pick_text(d.short)
                table.insert(C.AGENCIES, { id = pack .. ":" .. id, pack = pack, name = name,
                    short = if short ~= nil then string.sub(short, 1, 8) else string.upper(string.sub(id, 1, 6)),
                    kind = d.kind or "police", uniforms = uniforms })
                added += 1
            end
        end
        for _, e in errors do log("api: pack " .. pack .. ": " .. e) end
        log(string.format("api: pack %s registered %d agenc(ies), %d refused", pack, added, #errors))
        return added, errors
    end

    function V.register_stations(pack: any, list: any): (number, { string })
        if not good_pack(pack) then return 0, { "pack must be 1-32 letters, digits, _ or -, and not 'builtin'" } end
        if type(list) ~= "table" then return 0, { "stations must be a list" } end
        for i = #C.BUILTIN_STATIONS, 1, -1 do
            if C.BUILTIN_STATIONS[i].pack == pack then table.remove(C.BUILTIN_STATIONS, i) end
        end
        local added, errors = 0, {}
        for i, d in list do
            local ok = type(d) == "table" and type(d.id) == "string" and string.match(d.id, "^[%w_]+$") ~= nil
                and number_in(d.x, -12000, 12000) and number_in(d.y, -12000, 12000) and number_in(d.z, -200, 1500)
            local name = if ok and d.name ~= nil then pick_text(d.name) else nil
            if not ok then
                table.insert(errors, "station " .. i .. ": needs an id (letters, digits, _) and x, y, z in the map")
            elseif d.kind ~= nil and d.kind ~= "police" and d.kind ~= "sheriff" then
                table.insert(errors, "station " .. i .. ": kind must be police or sheriff")
            elseif d.name ~= nil and (name == nil or #name > 60) then
                table.insert(errors, "station " .. i .. ": name must be up to 60 bytes")
            elseif d.agency ~= nil and not agency_exists(d.agency) and not agency_exists(pack .. ":" .. tostring(d.agency)) then
                table.insert(errors, "station " .. i .. ": no agency " .. tostring(d.agency))
            elseif added >= C.API_STATIONS_MAX then
                table.insert(errors, "station " .. i .. ": at most " .. C.API_STATIONS_MAX .. " per pack")
            else
                local agency = d.agency
                if agency ~= nil and not agency_exists(agency) then agency = pack .. ":" .. agency end
                table.insert(C.BUILTIN_STATIONS, { builtin = pack .. ":" .. d.id, pack = pack, agency = agency,
                    kind = d.kind or "police", name = name, x = d.x, y = d.y, z = d.z })
                added += 1
            end
        end
        V.stations_dirty = true -- the main tick reloads the list, the map names and the blips
        for _, e in errors do log("api: pack " .. pack .. ": " .. e) end
        log(string.format("api: pack %s registered %d station(s), %d refused", pack, added, #errors))
        return added, errors
    end

    -- texts given in several languages follow a language change
    local last_lang = if V.locale ~= nil then V.locale.current() else "en"
    local function relocalize()
        local lang = if V.locale ~= nil then V.locale.current() else "en"
        if lang == last_lang then return end
        last_lang = lang
        for pack, list in V.api_packs do
            for i, k in list do
                local fresh = V.api_check(pack, k.source)
                if fresh ~= nil then
                    for f, v in fresh do k[f] = v end -- same table: the dispatcher's lists keep pointing at it
                end
            end
        end
    end

    -- the call in progress, polled each tick so every kind of call (stop, scene, shootout, drive to a place) counts
    local current: any = nil
    local started = 0.0
    function V.api_tick(dt: number)
        relocalize()
        local k = M.busy_kind()
        -- a stop you started yourself, or one that came from an ambient event, is not a call
        if k ~= nil and (k.id == "self" or k.id == "self_foot" or string.sub(k.id, 1, 4) == "amb_") then k = nil end
        if k ~= current then
            if current ~= nil then
                emit("call_ended", { id = current.id, title = current.title, pack = current.pack, seconds = math.floor(started) })
            end
            current, started = k, 0.0
            if k ~= nil then
                emit("call_started", { id = k.id, title = k.title, pack = k.pack })
            end
        elseif k ~= nil then
            started += dt
        end
    end

    function V.api_offered(kind: any)
        emit("call_offered", { id = kind.id, title = kind.title, pack = kind.pack })
    end

    -- career events (carriere/career.luau V.note) go out as they happen
    local note = V.note
    V.note = function(event: string, a: any, b: any)
        note(event, a, b)
        if event == "duty" then
            emit("duty", { on = a == true, agency = if a == true and V.agency ~= nil then V.agency.id else nil })
        elseif event == "arrest" then
            emit("arrest", { lawful = a == true })
        elseif event == "booked" then
            local charges = {}
            if type(a) == "table" then
                for _, c in a.charges or {} do table.insert(charges, { text = c.text, proven = c.proven == true }) end
            end
            emit("booked", { name = if type(a) == "table" then a.name else nil, charges = charges })
        elseif event == "ticket" then
            emit("ticket", { upheld = a == true })
        elseif event == "release" then
            emit("release", { how = a })
        elseif event == "pursuit" then
            emit("pursuit_ended", {})
        end
    end

    -- ---------------------------------------------------------------------------------------------
    -- Exports
    -- ---------------------------------------------------------------------------------------------
    local function provide(name: string, fn: any)
        local ok, err = pcall(vise.exports.provide, EXPORT .. name, fn)
        if not ok then log("api: export " .. name .. " not offered: " .. tostring(err)) end
    end

    function V.api_status(): any
        local s = M.status()
        local k = M.busy_kind()
        return {
            on_duty = s.on_duty, mode = V.duty_mode, busy = k ~= nil or s.busy, call = if k ~= nil then k.id else nil,
            prisoners = s.prisoners, xp = s.xp, rank = s.rank,
            agency = if s.on_duty and V.agency ~= nil then { id = V.agency.id, name = V.agency.name, short = V.agency.short } else nil,
        }
    end

    function V.api_offer(id: any): (boolean, string?)
        if type(id) ~= "string" then return false, "id must be a string" end
        local kind = nil
        for _, k in C.CALLOUTS do
            if k.id == id then kind = k; break end
        end
        if kind == nil then return false, "no call with id " .. id end
        local s = M.status()
        if not s.on_duty then return false, "the player is not on duty" end
        if s.busy or M.busy_kind() ~= nil then return false, "the player is already on a call" end
        V.test = { kind = id, label = id, dispatch = true }
        log("api: call offered by a script: " .. id)
        return true, nil
    end

    if vise.exports ~= nil then
        provide("api_version", function() return C.API_VERSION end)
        provide("register_callouts", function(pack, calls) return V.register_callouts(pack, calls) end)
        provide("unregister_callouts", function(pack) return V.unregister_callouts(pack) end)
        provide("list_callouts", function(pack)
            local ids = {}
            for _, k in C.CALLOUTS do
                if pack == nil or k.pack == pack then table.insert(ids, k.id) end
            end
            return ids
        end)
        provide("register_agencies", function(pack, list) return V.register_agencies(pack, list) end)
        provide("register_stations", function(pack, list) return V.register_stations(pack, list) end)
        provide("offer_callout", function(id) return V.api_offer(id) end)
        provide("status", function() return V.api_status() end)
        provide("notify", function(title, body, seconds)
            if type(title) ~= "string" or type(body) ~= "string" then return false end
            hint(string.sub(title, 1, 40), string.sub(body, 1, 300), math.clamp(tonumber(seconds) or 6, 2, 15))
            return true
        end)
        emit("ready", { version = C.API_VERSION })
        log("api: callout API version " .. C.API_VERSION .. " offered")
    else
        log("api: this VISE has no vise.exports, callout packs cannot connect")
    end
end
