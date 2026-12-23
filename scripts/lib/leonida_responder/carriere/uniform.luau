-- Leonida First Responder: uniform on duty and the police relationship group.
-- Part of leonida_responder.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.

local store = require("leonida_responder/technique/store")

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log = M.log
    local call = M.call
    local vehicle_of = M.vehicle_of
    local is_dead = M.is_dead
    local hint = M.hint

    -- ---------------------------------------------------------------------------
    -- Uniform (VISE 0.4.0: VISE::_LOAD_OUTFIT_COLLECTION, luau-cookbook
    -- "Dressing a Ped From an Outfit Collection", tested in game by VISE)
    -- ---------------------------------------------------------------------------
    -- On duty: keep a copy of the player's own clothes, copy the outfit of the
    -- nearest officer on foot (same sex as the player) and put it on the player.
    -- Off duty: put the own copy back on. The officer copy is kept for the session.
    -- Collection ids survive a script reload (storage), so a hot reload in uniform
    -- can still give the own clothes back later.
    V.uniform_enabled = store.get("uniform_on_duty") ~= false -- preserve the FR setting, including the launcher
    V.uniform_off = false -- an outfit native failed: off until the game restarts
    V.own_coll = store.get("uniform_own_coll") -- number?: the player's own clothes
    V.cop_coll = store.get("uniform_head_coll") -- number?: an officer's outfit with the player's own head
    V.uniform_worn = store.get("uniform_worn") == true
    -- the player's own saved uniform look (F4 "Save my current look as uniform"):
    -- a copy of what he wears with the vest on, so his own head stays
    V.custom_coll = store.get("uniform_custom_coll") -- number?
    V.save_look_want = false
    V.forget_look_want = false

    -- called on the first tick of a new game (or after a crash): the save loaded
    -- the player's own clothes and old collection ids mean nothing any more
    function V.forget_uniform()
        V.own_coll, V.cop_coll, V.uniform_worn, V.custom_coll = nil, nil, false, nil
        V.officers, V.fetch, V.look_want, V.look_t = {}, nil, false, nil
        store.remove("uniform_custom_coll")
        store.remove("uniform_own_coll")
        store.remove("uniform_head_coll")
        store.set("uniform_worn", false)
    end
    -- the two are exclusive; when both are on (older save) the uniform wins
    if V.uniform_enabled and V.morph_enabled then
        V.morph_enabled = false
        store.set("morph_on_duty", false)
        log("uniform on duty is on: 'become a station officer' switched off")
    end
    V.dress = nil -- the outfit being loaded: { coll, req, waited, what }
    -- the department uniforms of the locker: the officer model per sex (kit_asset in Library\library\Uniform-items.csv)
    C.UNIFORMS = {
        { name = "Key Lento Patrol",
            m = "0x48FA43A3052A9F80", -- vise-validate: model-hash
            f = "0x36CB5213A45139F9" }, -- vise-validate: model-hash
        { name = "KC Patrol",
            m = "0x5F3CE8B799B5FDBD", -- vise-validate: model-hash
            f = "0x3B070EE77EACCE7E" }, -- vise-validate: model-hash
        { name = "Key Lento Marine", vest = true,
            m = "0x22E42094ED6623D4", -- vise-validate: model-hash
            f = "0x771F3F79D38015C0" }, -- vise-validate: model-hash
        { name = "NOOSE SWAT - lourd", tac = true,
            m = "0xE30935864A8FDB5A", -- vise-validate: model-hash
            f = "0xE30935864A8FDB5A" }, -- vise-validate: model-hash
        -- Both SWAT model hashes are in the VISE 0.9.0 police catalogue.
        { name = "NOOSE SWAT - leger", swat_only = true, tac = true,
            m = "0xF3DE794C9BFD8990", -- vise-validate: model-hash
            f = "0xF3DE794C9BFD8990" }, -- vise-validate: model-hash
        { name = "Leonard Sheriff Patrol",
            m = "0xB626FC185E068812", -- vise-validate: model-hash
            f = "0x51E85DCDE2E476A1" }, -- vise-validate: model-hash
        { name = "Leonard Sheriff Patrol 2",
            m = "0x95B5EA049863CC93", -- vise-validate: model-hash
            f = "0xC3710A826B814AD4" }, -- vise-validate: model-hash
        { name = "Leonard Sheriff Marine", vest = true,
            m = "0x3242BDE393884576", -- vise-validate: model-hash
            f = "0xC98208540E810ABA" }, -- vise-validate: model-hash
        { name = "Leonard Sheriff Pilot",
            m = "0x43AAF17438E2447F" }, -- vise-validate: model-hash
        { name = "Hamlet Patrol",
            m = "0x14D45C85EF35F23E", -- vise-validate: model-hash
            f = "0xCD6DE0990EEE91C2" }, -- vise-validate: model-hash
        { name = "Hamlet Patrol 2",
            m = "0xEAF0F93068C22048", -- vise-validate: model-hash
            f = "0x2B13D818F3E5E50D" }, -- vise-validate: model-hash
        { name = "Vice City Patrol",
            m = "0x905A787467808668", -- vise-validate: model-hash
            f = "0xD7514B926F90F07D" }, -- vise-validate: model-hash
        { name = "Vice City Bike",
            m = "0xB16CFC6294DBBBDC", -- vise-validate: model-hash
            f = "0xDFF477347FAC5072" }, -- vise-validate: model-hash
        { name = "Vice City Pilot",
            m = "0x7D2042290C6283EF" }, -- vise-validate: model-hash
        { name = "Vice Beach Patrol",
            m = "0x94158A5F6B0C450A", -- vise-validate: model-hash
            f = "0x1A9F44711FCC6BCE" }, -- vise-validate: model-hash
        { name = "Vice Beach Patrol 2",
            m = "0x0BAF7D0D002F6FFE", -- vise-validate: model-hash
            f = "0x104FC936332E200B" }, -- vise-validate: model-hash
        { name = "Vice Beach Bike",
            m = "0x7B01DF1013D9F4D7", -- vise-validate: model-hash
            f = "0xEF6B3FFB9C2FC569" }, -- vise-validate: model-hash
        { name = "Vice Beach Shore",
            m = "0x5E3EA50245DD7619", -- vise-validate: model-hash
            f = "0xF9F15F93B83EE75D" }, -- vise-validate: model-hash
        { name = "Vice-Dade Patrol",
            m = "0x201899B2A249F0FC", -- vise-validate: model-hash
            f = "0x1DBEF8DDE258D670" }, -- vise-validate: model-hash
        { name = "Vice-Dade Bike",
            m = "0x72C8F87830F72363", -- vise-validate: model-hash
            f = "0x83D0A21E7FFBCD25" }, -- vise-validate: model-hash
        { name = "Vice-Dade Marine", vest = true,
            m = "0x2078E097D8983D22", -- vise-validate: model-hash
            f = "0xBFD119ED676ED92E" }, -- vise-validate: model-hash
        { name = "Vice-Dade Pilot",
            m = "0xE666670D0D0827CF" }, -- vise-validate: model-hash
        { name = "Vice-Dade Airport",
            m = "0x0919D05FDCAF3819", -- vise-validate: model-hash
            f = "0x8D0AB576048238D2" }, -- vise-validate: model-hash
        { name = "Vice-Dade Airport Tac", tac = true,
            m = "0xA18BA334EBDA2C28" }, -- vise-validate: model-hash
        { name = "Port Gellhorn Patrol",
            m = "0xABF1E9208E7F21EA", -- vise-validate: model-hash
            f = "0x21ADA89B44B3B02C" }, -- vise-validate: model-hash
        { name = "Port Gellhorn Patrol 2",
            m = "0x9A48388B0AD1E29F", -- vise-validate: model-hash
            f = "0x420981563ABB7F00" }, -- vise-validate: model-hash
        { name = "Port Gellhorn Marine", vest = true,
            m = "0xDAAC0EF73E8C7CE7", -- vise-validate: model-hash
            f = "0x76A541AB1FD878B1" }, -- vise-validate: model-hash
        { name = "Ambrosia Patrol",
            m = "0xFB38739E1536B27F", -- vise-validate: model-hash
            f = "0xE0D227A44387B3E9" }, -- vise-validate: model-hash
        { name = "Ambrosia Marine", vest = true,
            m = "0xB6CC503E51E60839", -- vise-validate: model-hash
            f = "0x5EAA8DB4E0D4C9EB" }, -- vise-validate: model-hash
        { name = "KC Patrol 2",
            m = "0x291D791AC94A7815", -- vise-validate: model-hash
            f = "0xCD43F95909C75EBE" }, -- vise-validate: model-hash
        { name = "KC Marine", vest = true,
            m = "0x4F0306372E5CB13C", -- vise-validate: model-hash
            f = "0x94D07EF2A436A0D3" }, -- vise-validate: model-hash
        { name = "KC Pilot",
            m = "0xE101F0C412D99452" }, -- vise-validate: model-hash
        { name = "Belville Patrol",
            m = "0xD958FF6A147A4DFC", -- vise-validate: model-hash
            f = "0x6B3726AE056E0A24" }, -- vise-validate: model-hash
        { name = "Belville Patrol 2",
            m = "0x98DE1B2A94C0E721", -- vise-validate: model-hash
            f = "0x3FE601453841B7C1" }, -- vise-validate: model-hash
        { name = "Capri Patrol",
            m = "0x350EEC4E368CD615", -- vise-validate: model-hash
            f = "0x9FE46B49F4D9A5EA" }, -- vise-validate: model-hash
        { name = "Capri Patrol 2",
            m = "0x2E713F3A837DDE71", -- vise-validate: model-hash
            f = "0xED75019EC9F6E151" }, -- vise-validate: model-hash
        { name = "Capri Marine", vest = true,
            m = "0xD65CE02A47B24B92", -- vise-validate: model-hash
            f = "0x9DF406F147147EED" }, -- vise-validate: model-hash
        { name = "Waning Sands Patrol",
            m = "0xBC5F27FD146C4DC7", -- vise-validate: model-hash
            f = "0x1D37423FBF83F041" }, -- vise-validate: model-hash
        { name = "LX Patrol",
            m = "0x19BB042A267E2A4F", -- vise-validate: model-hash
            f = "0x8B7C3775D51AD4D4" }, -- vise-validate: model-hash
        { name = "LX Patrol 2",
            m = "0x59D92C7037B22B6B", -- vise-validate: model-hash
            f = "0x04A809E3AC04CBC5" }, -- vise-validate: model-hash
        { name = "LX Marine", vest = true,
            m = "0x02DB487381E8C063", -- vise-validate: model-hash
            f = "0x40F1169CCD744A82" }, -- vise-validate: model-hash
        { name = "LX Pilot",
            m = "0x887D7A6490884A6D" }, -- vise-validate: model-hash
        { name = "LX Tactical", tac = true,
            m = "0xC92A7B24E3281567" }, -- vise-validate: model-hash
        { name = "MC Patrol",
            m = "0x16073856C0BAC7F1", -- vise-validate: model-hash
            f = "0x027E03FE868F7130" }, -- vise-validate: model-hash
        { name = "MC Patrol 2",
            m = "0xFCD7E3A6DE7A1CA3", -- vise-validate: model-hash
            f = "0xD76B8C486AFE330F" }, -- vise-validate: model-hash
        { name = "MC Marine", vest = true,
            m = "0x40B1153DD19CB3BD", -- vise-validate: model-hash
            f = "0x2B5D69DD7DEC6241" }, -- vise-validate: model-hash
        { name = "MC Pilot",
            m = "0xF77B9AF8AFF2D484" }, -- vise-validate: model-hash
        { name = "WB Patrol",
            m = "0xE91A0B195DB4537F", -- vise-validate: model-hash
            f = "0x72EAD83E260C5ACE" }, -- vise-validate: model-hash
        { name = "WB Patrol 2",
            m = "0x0956BA27F24BBCB1", -- vise-validate: model-hash
            f = "0x2521655E94E6119F" }, -- vise-validate: model-hash
        { name = "Coast Guard",
            m = "0x7C1609848CA49D85", -- vise-validate: model-hash
            f = "0x12CD96FF8452592A" }, -- vise-validate: model-hash
        { name = "Coast Guard Boat", vest = true,
            m = "0xD69B14668E2B5676" }, -- vise-validate: model-hash
        { name = "Coast Guard Tac", tac = true,
            m = "0x7836282484C64B0B" }, -- vise-validate: model-hash
        { name = "Coast Guard Heavy", tac = true,
            m = "0xBE4BEFBBA7BE8A4D" }, -- vise-validate: model-hash
        { name = "Elite Coast Guard", tac = true,
            m = "0xEE7356B24682FB94" }, -- vise-validate: model-hash
        { name = "Elite CG Light", tac = true,
            m = "0xE4FC08F0EA154ED0" }, -- vise-validate: model-hash
        { name = "Elite CG Heavy", tac = true,
            m = "0x9840711075AE2DD8" }, -- vise-validate: model-hash
        { name = "Highway Patrol", -- reported by a player (NPC Inspector), no female model known yet
            m = "0xCA1803977EEBCB17" }, -- vise-validate: model-hash
    }
    V.law_models = {}
    for _, uniform in C.UNIFORMS do
        if uniform.m ~= nil then V.law_models[string.upper(uniform.m)] = true end
        if uniform.f ~= nil then V.law_models[string.upper(uniform.f)] = true end
    end
    local swat_departments = { 4, 5 }
    V.swat_uniform_pick = store.get("swat_uniform_pick")
    if not table.find(swat_departments, V.swat_uniform_pick) then V.swat_uniform_pick = 4 end
    V.uniform_pick = store.get("uniform_pick") or 1
    if C.UNIFORMS[V.uniform_pick] == nil or C.UNIFORMS[V.uniform_pick].swat_only then
        V.uniform_pick = 1
    end
    -- Uniform shop rows. slots = the game's item categories (LeonidaNative kCategories), optional = can be left off
    C.SHOP = {
        { id = "full", text = "Tenue complete", info = "Change toute la tenue." },
        { id = "hat", text = "Coiffe", slots = "9925C067,119F1244", optional = true },
        { id = "mask", text = "Masque", slots = "7505EF42,B8F8D0AE,BF718B3A", optional = true, only = "tac" },
        { id = "eyes", text = "Lunettes", slots = "D49A5421,7A4CDFC3", optional = true },
        { id = "top", text = "Haut", slots = "1B3E549C,B7174333,3F50F104,690FFEE0,70D4BE6A,B82D0DBA,E06D30CE,34596CE1" },
        { id = "vest", text = "Gilet", slots = "485EE834,AC641C9A,F8BB65BE,62835DE4", optional = true, only = "vest" },
        { id = "legs", text = "Pantalon", slots = "1D4C528A,917311A8" },
        { id = "feet", text = "Chaussures", slots = "777EC6EF,D7C6BADD" },
        { id = "hands", text = "Gants", slots = "EABE0032", optional = true, only = "tac" },
        { id = "belt", text = "Ceinture", slots = "A6D134C6,44ED15BF,926E2995,CA21928E,DAE98552,CB9390D3,E193801E", optional = true },
        { id = "badge", text = "Badge et nom", slots = "3F7F3587,31F606EB,F964BFB7,5374A87E", optional = true },
    }
    for _, row in C.SHOP do
        row.info = row.info or "Gauche / droite : choisir un autre service."
    end
    local swat_shop = {
        { id = "full", text = "Tenue complete", info = "Choisissez la tenue NOOSE lourde ou legere." },
        { id = "reapply", text = "Reequiper la tenue", info = "Remet la tenue NOOSE selectionnee, casque et masque inclus." },
    }
    function V.uniform_rows(): { any }
        return if V.duty_mode == "swat" then swat_shop else C.SHOP
    end
    V.pieces = store.get("uniform_pieces") or {} -- row id -> department number, 0 = left off
    V.fetch = nil :: any -- { need, n, sex, colls, model, x, y, waited, ped } officers being copied
    V.officers = {} :: any -- model -> { ped, coll, ours }: copied officers, kept while the shop is open
    V.look_want = false -- a shop selection still to be put on (only the latest state counts)
    V.look_t = nil :: number? -- seconds since the latest selection (for the timing log)
    V.uniform_retry = -1.0 -- seconds until the next look for an officer (-1: not looking)
    C.UNIFORM_RETRY_S = 15
    C.OUTFIT_LOAD_GIVE_UP_S = 6

    function V.store_outfit_state()
        -- (a table literal drops nil values, so each key is handled on its own)
        if V.own_coll ~= nil then
            store.set("uniform_own_coll", V.own_coll)
        else
            store.remove("uniform_own_coll")
        end
        if V.cop_coll ~= nil then
            store.set("uniform_head_coll", V.cop_coll)
        else
            store.remove("uniform_head_coll")
        end
        if V.custom_coll ~= nil then
            store.set("uniform_custom_coll", V.custom_coll)
        else
            store.remove("uniform_custom_coll")
        end
        store.set("uniform_worn", V.uniform_worn)
    end

    function V.outfit_release(coll: number?)
        if coll ~= nil then
            pcall(vise.native.call, "MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", coll)
        end
    end

    -- a new collection holding what `ped` wears, or nil
    function V.outfit_copy(ped: string): number?
        local ok, coll = pcall(vise.native.call, "MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
        if not ok or type(coll) ~= "number" or coll == 0 or coll == -1 then
            V.uniform_off = true
            log("uniform: no outfit collection, uniform off: " .. tostring(coll))
            return nil
        end
        local ok_c, copied = pcall(vise.native.call, "MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, coll)
        if ok_c and copied == true then
            return coll
        end
        log("uniform: outfit copy failed: " .. tostring(copied))
        V.outfit_release(coll)
        if not ok_c then
            V.uniform_off = true
        end
        return nil
    end

    -- The bought Body Armor goes into every uniform (the uniform takes all other clothes off). The same insert
    -- native and variant as the plugin's uniform step uses.
    local function add_vest(coll: number)
        local ok, added = call("0x702229C7017811F7", "i32,u64->b", coll,
            string.format("0x44E21C90%08X", V.vest_item :: number))
        log(string.format("uniform: vest 0x%08X into the outfit: %s", V.vest_item :: number, tostring(ok and added)))
    end

    -- starts loading a collection onto the player; what = "uniform" | "own"
    function V.outfit_put_on(coll: number, what: string): boolean
        if what == "uniform" and V.vest_item ~= nil and V.duty_mode ~= "swat" then
            add_vest(coll)
        end
        local ok, taken = pcall(vise.native.call, "VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", coll)
        if ok and taken == true then
            V.dress = { coll = coll, req = nil, waited = 0, what = what }
            return true
        end
        log("uniform: loading the " .. what .. " outfit refused: " .. (if ok then "not a live collection" else tostring(taken)))
        if not ok then
            V.uniform_off = true -- no loader on this VISE (0.3.2) or it faulted
        end
        return false
    end

    -- Keeping the player's own head: never with MISC::_GET_ELEMENTS_OF_OUTFIT (vise-luau faulted right after it on
    -- 2026-12-11). Our plugin does it (V.make_look below, confirmed in game 2026-12-12).

    local function sex_of(me: string): string
        local ok, male = call("PED::IS_PED_MALE", "h->b", me)
        return if ok and male == false then "f" else "m"
    end

    -- an officer on foot of this model near the player
    local function find_model(me: string, model: string, x: number?, y: number?, known: any?): string?
        for _, p in V.nearby_peds(me) do
            local ok, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", p)
            if (known == nil or not known[p]) and ok and type(m) == "string" and m:upper() == model:upper() and not is_dead(p) and vehicle_of(p) == nil then
                if x == nil then
                    return p
                end
                local ok_c, px, py = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, true)
                if ok_c and type(px) == "number" and (px - x) ^ 2 + (py - (y :: number)) ^ 2 < 36 then
                    return p
                end
            end
        end
        return nil
    end

    -- The officer's clothes on the player's own body. Our plugin (LeonidaNative, op "uniform") works on a copy of the
    -- player: their clothes come off, the officer's go on, then the shop's parts from the other officer copies. The items
    -- only exist while such an officer is loaded, so with none nearby one is spawned, hidden, copied and deleted again
    -- once the player is dressed.
    C.HEAD_WAIT_S = 1.2 -- the plugin looks at its command file every 0.1 s
    C.FETCH_DRESS_S = 1.0 -- a spawned officer needs a moment before he is dressed
    C.FETCH_GIVE_UP_S = 6
    V.head_job = nil :: any -- { t }

    local function model_of(dept: number, sex: string): string?
        local u = C.UNIFORMS[dept]
        return if u ~= nil then u[sex] else nil
    end

    local function base_dept(sex: string): number
        if V.duty_mode == "swat" then return V.swat_uniform_pick end
        return if model_of(V.uniform_pick, sex) ~= nil then V.uniform_pick else 1
    end

    local stale_fetches: { any } = {}
    local function drop_fetch()
        local j = V.fetch
        if j ~= nil and j.ped == nil and j.known ~= nil then
            table.insert(stale_fetches, { model = j.model, x = j.x, y = j.y, known = j.known, left = 8 })
        end
        V.fetch = nil
    end

    -- releases every officer copy and deletes the officers we spawned
    function V.drop_officers()
        for _, c in V.officers do
            if c.ours then
                V.delete_entity(c.ped)
            end
            V.outfit_release(c.coll)
        end
        V.officers = {}
    end

    function V.cancel_swat_uniform(_me: string?, _unload: boolean?)
        drop_fetch()
        V.look_want, V.look_t, V.head_job = false, nil, nil
        V.drop_officers()
    end

    -- the kept officer of this model, if still there (the items only exist while he is loaded)
    local function kept(model: string): any
        local c = V.officers[model]
        if c == nil then
            return nil
        end
        if vise.native.handle_valid(c.ped) then
            local ok_e, there = call("ENTITY::DOES_ENTITY_EXIST", "h->b", c.ped)
            if ok_e and there == true then
                local ok, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", c.ped)
                if ok and type(m) == "string" and m:upper() == model:upper() then
                    return c
                end
            end
        end
        V.outfit_release(c.coll)
        V.officers[model] = nil
        return nil
    end

    -- the officer for the next department in the job: a kept one, one nearby, else a spawned one
    local function fetch_next(me: string, j: any): boolean
        local model: string = model_of(j.need[j.n], j.sex) :: string
        j.model, j.waited, j.x, j.known = model, 0.0, nil, nil
        local c = kept(model)
        if c ~= nil then
            j.ped = c.ped
            j.waited = if c.coll ~= nil then C.FETCH_DRESS_S else 0.0
            return true
        end
        j.ped = find_model(me, model)
        if j.ped ~= nil then
            V.officers[model] = { ped = j.ped, ours = false }
            j.waited = C.FETCH_DRESS_S -- already dressed
            return true
        end
        local ok_c, x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
        local ok_f, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", me)
        if not ok_c or not ok_f or type(x) ~= "number" or type(fx) ~= "number" then
            return false
        end
        j.x, j.y = x - fx * 4, y - fy * 4
        j.known = {}
        for _, p in V.nearby_peds(me) do j.known[p] = true end
        local ok, taken = pcall(V.create_ped, model, j.x, j.y, z, 0.0)
        if not ok or taken ~= 1 then
            log("uniform: officer spawn failed: " .. tostring(taken))
            return false
        end
        return true
    end

    local function make_look(me: string): boolean
        local sex = sex_of(me)
        local need = { base_dept(sex) }
        for _, dept in (if V.duty_mode == "swat" then {} else V.pieces) do
            if dept > 0 and model_of(dept, sex) ~= nil and table.find(need, dept) == nil then
                table.insert(need, dept)
            end
        end
        local j = { need = need, n = 1, sex = sex, colls = {}, swat = V.duty_mode == "swat" }
        if not fetch_next(me, j) then
            return false
        end
        V.fetch = j
        return true
    end

    -- all copies are there: hand them to the plugin
    local function put_together(me: string, j: any)
        if V.look_want then -- the selection moved on: start over with the latest one, the officers are kept
            drop_fetch()
            return
        end
        if V.look_t ~= nil then
            log(string.format("uniform: officers copied %.1f s after the selection", V.look_t))
        end
        -- The FR SWAT shift uses the complete armored NOOSE outfit, as before 1.1.3.
        -- Retain the donor collection until the outfit request has finished.
        if j.swat then
            local coll = j.colls[j.need[1]]
            if V.own_coll ~= nil and coll ~= nil and V.outfit_put_on(coll, "uniform") then
                j.done, j.waited = true, 0.0
            else
                V.uniform_retry = if V.uniform_off then -1 else C.UNIFORM_RETRY_S
                drop_fetch()
            end
            return
        end
        local dst = if V.own_coll ~= nil and V.native_uniform ~= nil then V.outfit_copy(me) else nil
        if dst == nil then
            log("uniform: no plugin or no copy of the player, nothing changed")
            drop_fetch()
            return
        end
        V.outfit_release(V.cop_coll)
        V.cop_coll = dst
        V.cop_swat = j.swat
        V.store_outfit_state()
        local parts: { string } = {}
        for _, row in (if j.swat then {} else C.SHOP) do
            local dept = V.pieces[row.id]
            local coll = if dept == 0 then 0 elseif dept ~= nil and dept ~= j.need[1] then j.colls[dept] else nil
            if coll ~= nil then
                table.insert(parts, coll .. ":" .. row.slots)
            end
        end
        V.native_uniform(V.own_coll :: number, dst :: number, j.colls[j.need[1]], table.concat(parts, ";"))
        V.head_job = { t = 0.0 }
        j.done, j.waited = true, 0.0
    end

    local function update_fetch(me: string, dt: number)
        local j = V.fetch
        if j == nil then
            return
        end
        j.waited += dt
        if j.done then
            -- the items only exist while the officers are loaded: keep them until the player is dressed
            if (V.head_job == nil and V.dress == nil) or j.waited >= 10 then
                drop_fetch()
            end
            return
        end
        local coll: number? = nil
        if j.ped == nil then
            j.ped = find_model(me, j.model, j.x, j.y, j.known)
            if j.ped ~= nil then
                V.officers[j.model] = { ped = j.ped, ours = true }
                log(string.format("uniform: spawned officer found after %.1f s", j.waited))
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", j.ped, true, true)
                call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", j.ped, false)
                -- in case the delete does not take: nothing to bump into, and it stays put
                call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", j.ped, false, false, false)
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", j.ped, true)
                j.waited = 0.0
                return
            elseif j.waited < C.FETCH_GIVE_UP_S then
                return
            end
            log("uniform: spawned officer not found: " .. j.model)
        elseif j.waited < C.FETCH_DRESS_S then
            return
        else
            local c = kept(j.model)
            if c ~= nil then
                c.coll = c.coll or V.outfit_copy(c.ped)
                coll = c.coll
            end
        end
        if coll ~= nil then
            j.colls[j.need[j.n]] = coll
        elseif j.n == 1 then -- no base uniform: try again later
            V.uniform_retry = if V.uniform_off then -1 else C.UNIFORM_RETRY_S
            drop_fetch()
            return
        end
        j.n += 1
        if j.need[j.n] == nil or not fetch_next(me, j) then
            put_together(me, j)
        end
    end

    local function update_head(dt: number)
        local j = V.head_job
        if j == nil then
            return
        end
        j.t += dt
        if not V.uniform_ready(dt) then
            return
        end
        V.head_job = nil
        if V.cop_coll == nil or not M.on_duty() or V.dress ~= nil then
            return
        end
        if V.outfit_put_on(V.cop_coll, "uniform") then
            return
        end
        V.cop_coll = nil
        V.store_outfit_state()
        V.uniform_retry = if V.uniform_off then -1 else C.UNIFORM_RETRY_S
    end

    function V.piece_label(id: string): string
        if id == "full" then
            return C.UNIFORMS[base_dept("m")].name
        end
        if id == "reapply" and V.duty_mode == "swat" then return "Reequiper" end
        local dept = V.pieces[id]
        return if dept == nil then "Standard" elseif dept == 0 then "Aucun" else C.UNIFORMS[dept].name
    end

    -- uniform shop: the next (dir 1) or previous (-1) choice of a row, shown at once, put on by the tick
    function V.change_piece(me: string, row: any, dir: number)
        if V.duty_mode == "swat" then
            if V.uniform_off or V.story_ped ~= nil then
                hint("UNIFORME", "Vous ne pouvez pas changer de tenue pour le moment.", 3)
                return
            end
            if row.id == "full" then
                local at = table.find(swat_departments, V.swat_uniform_pick) or 1
                V.swat_uniform_pick = swat_departments[(at - 1 + dir) % #swat_departments + 1]
                store.set("swat_uniform_pick", V.swat_uniform_pick)
            elseif row.id ~= "reapply" then
                return
            end
            V.look_want, V.look_t = true, 0.0
            return
        end
        if V.uniform_off or V.story_ped ~= nil or V.morph_enabled then
            hint("UNIFORME", "Vous ne pouvez pas changer d'uniforme pour le moment.", 3)
            return
        end
        local pending = V.look_want or V.fetch ~= nil or V.head_job ~= nil or V.dress ~= nil
        local sex = sex_of(me)
        if row.id == "full" and not V.uniform_worn and not pending then
            -- still in own clothes: first put on the saved pick
        elseif row.id == "full" then
            repeat
                V.uniform_pick = (V.uniform_pick - 1 + dir) % #C.UNIFORMS + 1
            until not C.UNIFORMS[V.uniform_pick].swat_only and model_of(V.uniform_pick, sex) ~= nil
            V.pieces = {}
            store.set("uniform_pick", V.uniform_pick)
        else
            -- choices: nil (as the whole uniform), each other department, 0 (left off)
            local list: { any } = { "std" }
            for dept = 1, #C.UNIFORMS do
                if not C.UNIFORMS[dept].swat_only and dept ~= base_dept(sex) and model_of(dept, sex) ~= nil
                    and (row.only == nil or C.UNIFORMS[dept].tac or C.UNIFORMS[dept][row.only]) then
                    table.insert(list, dept)
                end
            end
            if row.optional then
                table.insert(list, 0)
            end
            local at = table.find(list, V.pieces[row.id] or "std") or 1
            local nxt = list[(at - 1 + dir) % #list + 1]
            V.pieces[row.id] = if nxt == "std" then nil else nxt
        end
        store.set("uniform_pieces", V.pieces)
        V.look_want, V.look_t = true, 0.0
    end

    -- true once when a selection is waiting and nothing is at work
    function V.take_queued(): boolean
        if not V.look_want or V.fetch ~= nil or V.head_job ~= nil or V.dress ~= nil then
            return false
        end
        V.look_want = false
        return true
    end

    local function apply_look(me: string)
        local swat = V.duty_mode == "swat"
        if V.uniform_off or V.story_ped ~= nil or (not swat and V.morph_enabled) or not M.on_duty() then
            return
        end
        if not swat then
            V.outfit_release(V.custom_coll) -- the saved own look would win over the pick
            V.custom_coll = nil
        end
        if V.own_coll == nil then
            V.own_coll = V.outfit_copy(me)
        end
        V.store_outfit_state()
        if not make_look(me) then
            hint("UNIFORME", "Aucun uniforme disponible pour le moment.", 4)
        end
    end

    function V.wear_uniform(me: string)
        local swat = V.duty_mode == "swat"
        if (not swat and not V.uniform_enabled) or V.uniform_off or V.uniform_worn or V.story_ped ~= nil or V.dress ~= nil or V.head_job ~= nil or V.fetch ~= nil then
            return
        end
        if V.own_coll == nil then
            V.own_coll = V.outfit_copy(me)
            V.store_outfit_state()
            if V.own_coll == nil then
                V.uniform_retry = if V.uniform_off then -1 else C.UNIFORM_RETRY_S
                return
            end
        end
        -- wearing armour already (a vest put on before duty): the uniform keeps it
        local ok_a, armoured = call("PED::_GET_PED_TOTAL_ARMOUR", "h->f32", me)
        if not swat and ok_a and type(armoured) == "number" and armoured > 0 and C.VEST_ITEM ~= nil then
            V.vest_item = if sex_of(me) == "f" then C.VEST_ITEM.f else C.VEST_ITEM.m
        end
        if not swat and V.custom_coll ~= nil and V.outfit_put_on(V.custom_coll :: number, "uniform") then
            V.dress.custom = true
            V.uniform_retry = -1
            return
        end
        if V.cop_coll ~= nil and (V.cop_swat == true) == swat and V.outfit_put_on(V.cop_coll :: number, "uniform") then
            V.uniform_retry = -1
            return
        end
        V.outfit_release(V.cop_coll)
        V.cop_coll = nil
        V.store_outfit_state()
        if V.uniform_off or V.morph_broken then
            return
        end
        if make_look(me) then
            V.uniform_retry = -1
            return
        end
        if not V.uniform_off then
            V.uniform_retry = C.UNIFORM_RETRY_S
        end
    end

    function V.take_off_uniform()
        V.vest_item, V.vest_want = nil, false
        V.uniform_retry = -1
        V.look_want, V.look_t = false, nil
        drop_fetch()
        V.drop_officers()
        if V.dress ~= nil and V.dress.what == "uniform" then
            V.dress = nil -- still loading: never mind
        end
        if V.head_job ~= nil then -- stopped while the plugin was at work: the look may be half done
            V.head_job = nil
            V.outfit_release(V.cop_coll)
            V.cop_coll = nil
        end
        if not V.uniform_worn then
            V.uniform_worn = false
            V.outfit_release(V.own_coll) -- never needed
            V.own_coll = nil
            V.store_outfit_state()
            return
        end
        if V.own_coll ~= nil and not V.uniform_off and V.outfit_put_on(V.own_coll :: number, "own") then
            return
        end
        V.uniform_worn = false
        V.own_coll = nil
        V.store_outfit_state()
        hint("UNIFORME", "Tenue d'origine indisponible. Utilisez un vestiaire pour vous changer.", 6)
    end

    -- every tick: finishes a load, retries finding an officer while on duty
    function V.update_uniform(me: string, dt: number)
        for i = #stale_fetches, 1, -1 do
            local j = stale_fetches[i]
            j.left -= dt
            local ped = find_model(me, j.model, j.x, j.y, j.known)
            if ped ~= nil then V.delete_entity(ped) end
            if ped ~= nil or j.left <= 0 then table.remove(stale_fetches, i) end
        end
        if V.uniform_retry >= 0 then
            V.uniform_retry -= dt
            if V.uniform_retry < 0 then
                if M.on_duty() then
                    V.wear_uniform(me)
                end
            end
        end
        if V.shop_pick ~= nil then
            local pick = V.shop_pick
            V.shop_pick = nil
            V.change_piece(me, pick.row, pick.dir)
        end
        if V.look_t ~= nil then
            V.look_t += dt
        end
        update_fetch(me, dt)
        update_head(dt)
        -- A tactical uniform must never be rebuilt by copying the protagonist's inventory vest.
        if V.duty_mode == "swat" then
            V.vest_item, V.vest_want = nil, false
        end
        -- bought on duty: the current look again, this time with the vest
        if V.vest_want and V.dress == nil and V.head_job == nil and V.fetch == nil then
            V.vest_want = false
            if V.own_coll == nil then
                V.own_coll = V.outfit_copy(me)
            end
            local coll = V.outfit_copy(me)
            if coll ~= nil then
                if V.outfit_put_on(coll, "uniform") then
                    V.outfit_release(V.cop_coll)
                    V.cop_coll = coll
                else
                    V.outfit_release(coll)
                end
                V.store_outfit_state()
            end
        end
        if V.take_queued() then
            apply_look(me)
        end
        -- officers are only kept for the open shop; otherwise they go once the player is dressed
        if V.fetch == nil and not V.look_want and next(V.officers) ~= nil
            and not (V.panel ~= nil and V.panel.id == "shop") then
            V.drop_officers()
        end
        if V.forget_look_want then
            V.forget_look_want = false
            V.outfit_release(V.custom_coll)
            V.custom_coll = nil
            V.store_outfit_state()
            hint("UNIFORME", "Aspect uniforme enregistre supprime. L'uniforme suivant est a nouveau copie sur celui d'un officier.", 5)
        end
        if V.save_look_want and V.dress == nil then
            V.save_look_want = false
            local coll = V.outfit_copy(me)
            if coll ~= nil then
                V.outfit_release(V.custom_coll)
                V.custom_coll = coll
                V.store_outfit_state()
                log("uniform: own look saved as the uniform (collection " .. tostring(coll) .. ")")
                hint("UNIFORME", "Regardez sauve. En service, vous obtenez desormais exactement ce look (jusqu'au redemarrage du jeu).", 5)
            end
        end
        local d = V.dress
        if d == nil then
            return
        end
        d.waited += dt
        -- polled under pcall: an error in on_tick would turn the whole mod off
        local ok, done = pcall(function(): string
            local req = d.req or vise.native.call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", d.coll)
            if type(req) ~= "string" or req == string.rep("\0", 16) then return "loading" end
            d.req = req
            if not vise.native.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", req) then
                return "loading"
            end
            d.applying = true
            return if vise.native.call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", me, req, false) == true then "applied" else "refused"
        end)
        if ok and done == "loading" and d.waited <= C.OUTFIT_LOAD_GIVE_UP_S then
            return
        end
        V.dress = nil
        if ok and done == "applied" then
            log(string.format("uniform: %s outfit on after %.1f s", d.what, d.waited))
            if V.look_t ~= nil and d.what == "uniform" and not V.look_want then
                log(string.format("uniform: on %.1f s after the selection", V.look_t))
                V.look_t = nil
            end
            if d.what == "uniform" then
                V.uniform_worn = true
                hint("UNIFORME", if V.duty_mode == "swat" then "Tenue NOOSE equipee." else "Uniforme equipe.", 3)
            else
                V.uniform_worn = false
                V.outfit_release(V.own_coll) -- only after the ped is dressed
                V.own_coll = nil
                if d.retry_uniform and M.on_duty() then V.uniform_retry = 2 end
            end
            V.store_outfit_state()
            return
        end
        log("uniform: the " .. d.what .. " outfit did not go on: " .. (if ok then "load timed out" else tostring(done)))
        if not ok then
            V.uniform_off = true
        end
        if d.what == "uniform" then
            if d.custom then V.outfit_release(V.custom_coll); V.custom_coll = nil end
            V.outfit_release(V.cop_coll)
            V.cop_coll = nil
            if d.applying and V.own_coll ~= nil then
                V.uniform_worn = true
                if V.outfit_put_on(V.own_coll, "own") then
                    V.dress.retry_uniform = true
                    hint("UNIFORME", "Uniforme refuse. Restauration de votre tenue d'origine.", 6)
                    V.store_outfit_state()
                    return
                end
            end
            V.uniform_retry = if V.uniform_off then -1 else C.UNIFORM_RETRY_S
        else
            V.uniform_worn = false
            V.own_coll = nil
            hint("UNIFORME", "Tenue d'origine indisponible. Utilisez un vestiaire pour vous changer.", 6)
        end
        V.store_outfit_state()
    end

    -- On duty the player joins the police relationship group (COP): officers
    -- aimed at the player for a drawn gun even with SET_POLICE_IGNORE_PLAYER, which
    -- only covers the wanted system (seen 2026-12-11). Off duty the old group comes
    -- back (PLAYER if unknown, e.g. after a script reload). Natives as VISE's
    -- vise_helpers.luau calls them.
    C.PLAYER_GROUP = 0x6F0783F5
    V.saved_rel_group = nil :: number?
    -- The group alone was not enough (2026-12-11: officers still aimed at the
    -- player for a moment). PLAYER::SET_EVERYONE_IGNORE_PLAYER ("h,b->", verified,
    -- twin of SET_POLICE_IGNORE_PLAYER) keeps every ped from reacting to the
    -- player's gun while on duty. Suspects run on driving tasks, so they still flee.
    -- OFF since 2026-12-11 (C.USE_IGNORE_ALL nil): with it on, every ped still showed
    -- the game's "can't target" reticle after the COP group was gone; V.calm_cops
    -- keeps the officers calm instead. Always switched off here, so a session
    -- that had it on gets it back to normal.
    -- The game can reset both the wanted cap and its police-ignore bit without
    -- changing the player ped. Reapply the verified protections periodically
    -- throughout an active shift, including when a focused menu is open.
    function V.keep_duty_protection(me: string, dt: number, force: boolean?)
        V.protection_t = (V.protection_t or 0) - dt
        if not force and V.protection_ped == me and V.protection_t > 0 then return end
        V.protection_t, V.protection_ped = if V.station_area then 0.12 else 0.30, me
        call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", 0)
        if call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", me, true) then
            V.police_ignore_on, V.police_ignore_ped = true, me
        end
        call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", me)
        -- The restricted-area script can immediately assign a wanted level again.
        -- Use the explicit wanted-level setter used by the VISE trainer in stations.
        if V.station_area then call("PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", me, 0) end
    end

    function V.leave_station_protection(me: string)
        if V.station_cap == nil then return end
        call("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", V.station_cap)
        call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", me, false)
        V.station_cap = nil
        V.police_ignore_on = false
        V.reset_duty_protection()
    end

    function V.keep_station_area(me: string, near: boolean, on: boolean, dt: number)
        V.station_area = near
        if on then
            V.keep_duty_protection(me, dt)
        elseif near then
            if V.station_cap == nil then
                local ok, cap = call("PLAYER::GET_MAX_WANTED_LEVEL", "->i32")
                V.station_cap = if ok and type(cap) == "number" and cap >= 1 then cap else 5
                V.keep_duty_protection(me, 0, true)
            else
                V.keep_duty_protection(me, dt)
            end
        else
            V.leave_station_protection(me)
        end
    end

    function V.reset_duty_protection()
        V.protection_t, V.protection_ped = 0, nil
    end

    function V.join_police(me: string, on: boolean)
        -- Story pause (user-approved unverified MISC::SET_MISSION_FLAG "b->", 2026-12-17): re-set every call on duty;
        -- cleared only if we set it, there is no getter for a story mission's own flag. An error switches it off.
        if not V.story_flag_broken and (on or V.story_flag_on) then
            if call("MISC::SET_MISSION_FLAG", "b->", on) then
                if V.story_flag_on ~= on then
                    log("story pause: " .. tostring(on))
                end
                V.story_flag_on = on
            else
                V.story_flag_broken = true
                log("story pause: SET_MISSION_FLAG failed, switched off")
            end
        end
        -- On duty the police ignore the player (2026-12-12): PLAYER::SET_POLICE_IGNORE_PLAYER "h,b->" (verified, toggles a
        -- bit in the player's wanted data, only police react to it). Unlike SET_EVERYONE_IGNORE_PLAYER it leaves
        -- suspects and civilians alone, so no "can't target" reticle. Switched off again when off duty / on unload.
        if C.USE_POLICE_IGNORE ~= false and (V.police_ignore_on ~= on or V.police_ignore_ped ~= me) then
            if call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", me, on) then
                V.police_ignore_on, V.police_ignore_ped = on, me
                log("police ignore player: " .. tostring(on))
            end
        end
        local ignore = on and C.USE_IGNORE_ALL == true
        if V.ignore_on ~= ignore or V.ignore_ped ~= me then
            if call("PLAYER::SET_EVERYONE_IGNORE_PLAYER", "h,b->", me, ignore) then
                V.ignore_on, V.ignore_ped = ignore, me
                log("everyone ignores player: " .. tostring(ignore))
            end
        end
        local ok, g = call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", me)
        if not ok or type(g) ~= "number" then
            return
        end
        local cop = C.COP_GROUP % 0x100000000
        -- The COP group is off since 2026-12-11: suspects showed the "can't target"
        -- reticle (likely because the player was on the police side), and the group
        -- did not stop officers aiming anyway (V.calm_cops does that now).
        -- A player still in COP (older version) is put back.
        on = on and C.USE_COP_GROUP == true
        if on and g ~= cop then
            V.saved_rel_group = g
            call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", me, cop)
            log(string.format("police group: player 0x%08X -> COP", g))
        elseif not on and g == cop then
            local back = V.saved_rel_group or C.PLAYER_GROUP
            call("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", me, back)
            log(string.format("police group: player back to 0x%08X", back))
            V.saved_rel_group = nil
        end
    end
end
