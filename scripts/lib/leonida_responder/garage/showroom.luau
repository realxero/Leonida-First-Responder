-- Leonida First Responder: patrol car shop at one fixed place (v4, 2026-12-12, untested in game).
-- One place is enough: the prompt and the car share it. While the shop is open the player is hidden and held still, so it
-- does not matter where he stands; taking a car puts him at the wheel. The catalogue browses models and factory
-- variants without streaming them. A opens the selected preview, B returns to the list. Park your patrol car near the
-- shop and it is the car on
-- show: you change the car you drive instead of getting a new one. Recent previews are reused.
-- A spawned car is an ordinary one of its model; V.shop_dress (shop module) gives it the police parts.
-- Each model has a price and a rank (XP), by its place in the list of models the mod has learned (V.police_models).
-- SET_ENTITY_VISIBLE / SET_ENTITY_COLLISION / SET_ENTITY_COORDS_NO_OFFSET / SET_PED_INTO_VEHICLE (verified).
-- Natives: CAMERA::CREATE_CAMERA_WITH_PARAMS / SET_CAM_COORD / SET_CAM_ROT / SET_CAM_ACTIVE / RENDER_SCRIPT_CAMS /
-- DESTROY_CAM (verified; rotations in RADIANS), ENTITY::FREEZE_ENTITY_POSITION, GET_ENTITY_FORWARD_VECTOR,
-- V.delete_entity (main script), VISE::_CREATE_VEHICLE (heading in RADIANS).
-- Part of leonida_responder.luau; the main script calls the returned function once.

local store = require("leonida_responder/technique/store")

return function(M: any)
    local C: any, V: any = M.C, M.V
    local vehicle_names = require("leonida_responder/garage/vehicle_names")
    local log, hint, call, pos, valid = M.log, M.hint, M.call, M.pos, M.valid
    local vehicle_of, is_dead, driver_of = M.vehicle_of, M.is_dead, M.driver_of
    local nearby_vehicles = M.nearby_vehicles

    C.SHOW_CAM_HASH = 0x19286A9 -- joaat("DEFAULT_SCRIPTED_CAMERA")
    -- The fixed place: { x, y, z, h }, h in RADIANS, the way the cars look. F4 page Places, "Placer le garage ici"
    -- saves your own, which comes first. C.SHOP_DOOR { x, y, z } only if the prompt has to be somewhere else.
    C.SHOP_DOOR = nil :: any
    C.SHOP_SPOTS = {
        { x = -2744.37, y = -6239.94, z = 4.07, h = -2.306 },
        { x = -6256.46, y = -6814.08, z = 3.05, h = 0.349 },
        { x = -5015.88, y = -3376.81, z = 3.32, h = -2.391 },
        { x = -3960.81, y = -2442.65, z = 25.79, h = -0.401 },
        { x = -2674.47, y = -3549.92, z = 8.74, h = 3.035 },
    }
    C.SHOP_OWN_M = 25 -- your own patrol car within this distance of the place is the car on show
    C.SHOP_PROMPT_M = 40 -- the prompt at the door exists within this distance
    C.SHOP_CLEAR_M = 3.5 -- nothing else may stand this close to the car spot
    C.SHOP_LOAD_S = 10 -- a car that is not there after this long will not come
    -- short model -> offer; a model that is not listed gets the next free step of C.SHOP_OTHER
    C.SHOP_CARS = {
        D879B1C4 = { name = "VAPID MONTAGNE", price = 750, xp = 500 },
        ["3FEF4C16"] = { name = "VAPID LOWLINE", price = 500, xp = 250 },
    }
    -- Ground police variants from VISE's 1.0.2.1 vehicle_catalog.hpp. A model owns all of its variants.
    C.SHOP_CATEGORIES = { "Tous", "Police", "Lowriders", "Sportives", "Muscle cars", "SUV et 4x4", "Tout-terrain", "Motos", "SWAT", "Autres" }
    C.SHOP_PRESETS = {
        ["0xBF0A70C52349C98F"] = { name = "Vapid Stanier G2 Police", category = "Police", price = 275, xp = 0, presets = { 0x8BDE041C, 0x2CA274DE, 0x7F8AE636, 0xD75192A7 } }, -- vise-validate: model-hash
        ["0xE72C86983FEF4C16"] = { name = "Vapid Lowline Police", category = "Lowriders", price = 500, xp = 250, presets = { 0x25A217E7, 0xFEB8CA15, 0xF8C7DE61, 0xA8CE1EF9, 0x8FAD92A8, 0xAA183385 } }, -- vise-validate: model-hash
        ["0x96F79E5E3405B7E9"] = { name = "Invetero Coquette D10 Police", category = "Sportives", price = 5000, xp = 8000, presets = { 0x5E3E0034, 0xA5088879 } }, -- vise-validate: model-hash
        ["0xC5DFEB180225A12A"] = { name = "Pegassi Tempesta Police", category = "Sportives", price = 2000, xp = 2500, presets = { 0xAA5C6802 } }, -- vise-validate: model-hash
        ["0x006FB8715D528CAE"] = { name = "Bravado Buffalo Police", category = "Muscle cars", price = 1250, xp = 1250, presets = { 0x845C4327, 0x84F29776, 0x6FCFC207 } }, -- vise-validate: model-hash
        ["0x4A107770FE63D53A"] = { name = "Bravado Buffalo Classic Police", category = "Muscle cars", price = 650, xp = 450, presets = { 0x1FD2CC6C } }, -- vise-validate: model-hash
        ["0x1E4C5B339626C217"] = { name = "Bravado Gauntlet Hellfire Police", category = "Muscle cars", price = 3000, xp = 5000, presets = { 0x087D0BC4, 0x829DF565 } }, -- vise-validate: model-hash
        ["0xAB8A9425D879B1C4"] = { name = "Vapid Montagne Police", category = "SUV et 4x4", price = 750, xp = 500, presets = { 0x38332F67, 0x9C9F68DE }, complete = true }, -- vise-validate: model-hash
        ["0x1226EFAFEE3CCE80"] = { name = "Declasse Granger Police", category = "SUV et 4x4", price = 775, xp = 600, presets = { 0xF6263CCA } }, -- vise-validate: model-hash
        ["0xEAA63C6E490A96D5"] = { name = "Declasse Granger 3600LX", category = "SUV et 4x4", price = 900, xp = 750, presets = { 0x09BB8533 } }, -- vise-validate: model-hash
        ["0x0969E976D376E60B"] = { name = "Dundreary Landstalker XL Police", category = "SUV et 4x4", price = 1250, xp = 1250, presets = { 0x82D4A58C } }, -- vise-validate: model-hash
        ["0x090032E09079F6FE"] = { name = "Bravado Bison 1800 Police", category = "Tout-terrain", price = 1500, xp = 2500, presets = { 0x272B583F, 0x916E4C03, 0x2F56BEA2 } }, -- vise-validate: model-hash
        ["0xFDA9BEA1D416F987"] = { name = "Mer-Can Blast Police", category = "Tout-terrain", price = 500, xp = 250, presets = { 0x825481B7 } }, -- vise-validate: model-hash
        ["0x4B82320CC5293143"] = { name = "Dinka Verus Police", category = "Tout-terrain", price = 400, xp = 0, presets = { 0xB129588A } }, -- vise-validate: model-hash
        ["0x0BB9FDEFC4BDE3DB"] = { name = "Brute Police Riot - NOOSE", category = "SWAT", price = 0, xp = 0, swat_only = true, -- vise-validate: model-hash
            presets = { 0x0948AC66, 0x178648E1, 0x07EC61DC, 0x3675F43A, 0xC727EE13 }, liveries = { 0x9F8F7F78, 0x5CE54375, 0x65528BFD, 0x67518262 } },
        ["0x813B4B530E463889"] = { name = "Hauners Brigade Police", category = "SWAT", price = 0, xp = 0, swat_only = true, -- vise-validate: model-hash
            presets = { 0x86A3B6ED }, liveries = { 0xA4D12725 } },
        ["0x3E44C05A19E2EBBD"] = { name = "Hauners APC Police", category = "SWAT", price = 0, xp = 0, swat_only = true, presets = { 0xC1445B20 } }, -- vise-validate: model-hash
    }
    for _, offer in C.SHOP_PRESETS do
        offer.preset = offer.presets[1] -- the backup module uses the default police recipe
        offer.variants = {}
        for i, livery in offer.liveries or {} do
            table.insert(offer.variants, { key = string.format("L%08X", livery), name = "Livree " .. i, preset = offer.preset, livery = livery })
        end
        if offer.liveries == nil or #offer.presets > 1 then
            for i, preset in offer.presets do
                table.insert(offer.variants, { key = string.format("P%08X", preset), name = "Police " .. i, preset = preset })
            end
        end
    end

    C.SHOP_OTHER = { { price = 800, xp = 750 }, { price = 1200, xp = 1500 }, { price = 2000, xp = 3000 } }
    C.SHOW_INPUT_DELAY_S = 0.7 -- the A press that picked the menu row must not buy

    V.show = nil :: any -- { me, cam, models, idx, car, phase, wait, spot, t, note, shop, own }
    V.show_back = nil :: any -- { me, t }: the player is shown again in t seconds
    V.want_showroom = false
    V.fav_model = store.get("fav_police_model") -- the model you bought last
    local saved_liveries = store.get("swat_liveries")
    local swat_liveries = if type(saved_liveries) == "table" then saved_liveries else {}
    local saved_variants = store.get("garage_variants")
    local selected_variants = if type(saved_variants) == "table" then saved_variants else {}
    local saved_issued = store.get("garage_issued_variants")
    local issued_variants = if type(saved_issued) == "table" then saved_issued else {}
    local plain_variant = { key = "default", name = "Police" }

    local function rank_name(xp_needed: number): string
        local name = C.RANKS[1].name
        for _, r in C.RANKS do
            if r.xp <= xp_needed then
                name = r.name
            end
        end
        return name
    end

    local function short(model: string): string
        return string.upper(string.sub(model, -8))
    end

    -- name, price and rank of a model
    local function offer_of(model: string): any
        local fixed = C.SHOP_PRESETS[model] or C.SHOP_CARS[short(model)]
        if fixed ~= nil then
            return fixed
        end
        local others: { string } = {}
        for m in V.police_models do
            if C.SHOP_CARS[short(m)] == nil and C.SHOP_PRESETS[m] == nil then
                table.insert(others, short(m))
            end
        end
        table.sort(others)
        local at = table.find(others, short(model)) or 1
        local step = C.SHOP_OTHER[math.min(at, #C.SHOP_OTHER)]
        local known = vehicle_names[string.upper(model):gsub("^0X", "0x")]
        return { name = if known then known[1] else string.format("Patrouille %s", short(model)),
            category = if known then known[2] else "Autres", price = step.price, xp = step.xp }
    end
    V.shop_offer = offer_of

    local function variants_of(offer: any): { any }
        return offer.variants or { plain_variant }
    end

    local function selected_variant(model: string, offer: any): number
        local variants = variants_of(offer)
        for i, variant in variants do
            if selected_variants[model] == variant.key then return i end
        end
        local old = swat_liveries[model]
        return if offer.liveries ~= nil and type(old) == "number" and old >= 1 and old <= #offer.liveries then old else 1
    end

    local function look_key(model: string, offer: any, variant: any): string
        return if variant == variants_of(offer)[1] then short(model) else short(model) .. ":" .. variant.key
    end

    function V.issued_look_key(model: string): string
        local offer = offer_of(model)
        local variants = variants_of(offer)
        for _, variant in variants do
            if variant.key == issued_variants[model] then return look_key(model, offer, variant) end
        end
        return look_key(model, offer, variants[1])
    end

    -- ---------------------------------------------------------------------
    -- The place
    -- ---------------------------------------------------------------------
    V.shop_spot = store.get("shop_spot")
    V.shop_set_want = false -- F4 button, done on the tick
    V.shop_blips = nil :: any
    V.shop_prompt = nil :: any
    V.shop_place_t = 0.0

    local function spots(): { any }
        local own = V.shop_spot
        if type(own) ~= "table" or type(own.x) ~= "number" then return C.SHOP_SPOTS end
        local list = { own }
        for _, p in C.SHOP_SPOTS do
            if (p.x - own.x) ^ 2 + (p.y - own.y) ^ 2 > C.SHOP_PROMPT_M ^ 2 then table.insert(list, p) end
        end
        return list
    end
    local at_x, at_y = C.SHOP_SPOTS[1].x, C.SHOP_SPOTS[1].y
    local function spot_of(): any
        local best, best_d = nil, math.huge
        for _, p in spots() do
            local d = (p.x - at_x) ^ 2 + (p.y - at_y) ^ 2
            if d < best_d then best, best_d = p, d end
        end
        return best
    end
    local function door_of(): any
        return C.SHOP_DOOR or spot_of()
    end
    function V.shop_ready(): boolean
        return spot_of() ~= nil
    end

    local function drop_prompt()
        if V.shop_prompt ~= nil then
            pcall(function()
                V.shop_prompt:remove()
            end)
        end
        V.shop_prompt = nil
    end

    function V.shop_place_unload()
        drop_prompt()
        for _, id in V.shop_blips or {} do M.GameUI.remove_blip(id) end
        V.shop_blips = nil
    end

    -- locker room row: the way to the shop
    function V.shop_route()
        local d = door_of()
        if d == nil then
            hint("GARAGE DE POLICE", "Garage introuvable. Dans F4, ouvrez Leonida First Responder : Lieux, puis \" Placer le garage ici \".", 7)
            return
        end
        V.set_route(d.x, d.y, d.z)
        hint("GARAGE DE POLICE", "Le garage est indique sur la carte.", 5)
    end

    -- every tick, on and off duty
    function V.update_shop_place(me: string, dt: number)
        if V.shop_set_want then
            V.shop_set_want = false
            local x, y, z = pos(me)
            local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", me)
            if x ~= nil and ok and type(fx) == "number" and type(fy) == "number" then
                local p = { x = x, y = y, z = z, h = math.atan2(-fx, fy) }
                V.shop_spot = p
                store.set("shop_spot", p)
                log(string.format("shop place: { x = %.2f, y = %.2f, z = %.2f, h = %.3f }", x, y :: number, z :: number, p.h))
                hint("GARAGE DE POLICE", "Garage installe. Les vehicules apparaitront dans la direction de votre regard.", 5)
                V.shop_place_unload()
            end
        end
        V.shop_place_t -= dt
        if V.shop_place_t > 0 then
            return
        end
        V.shop_place_t = 1.0
        local x, y = pos(me)
        if x ~= nil then at_x, at_y = x, y :: number end
        local d = door_of()
        if d == nil or x == nil then
            return
        end
        if V.shop_blips == nil then
            V.shop_blips = {}
            for _, p in spots() do
                local id = M.GameUI.blip({ coords = { x = p.x, y = p.y, z = p.z }, style = C.BLIP_STYLE_WAYPOINT, color = C.COLOR_WHITE, icon = "showroom" })
                if id ~= nil then table.insert(V.shop_blips, id) end
            end
        end
        if V.shop_prompt_at ~= d then
            drop_prompt()
            V.shop_prompt_at = d
        end
        local near = (d.x - x) ^ 2 + (d.y - (y :: number)) ^ 2 < C.SHOP_PROMPT_M ^ 2
        if not near or not M.on_duty() or V.show ~= nil or vehicle_of(me) ~= nil then
            drop_prompt()
        elseif V.shop_prompt == nil or not V.shop_prompt:exists() then
            local pr, err = M.GameUI.prompt_at(d.x, d.y, d.z, "GARAGE DE POLICE", function()
                if V.panel ~= nil or (V.radio_active ~= nil and V.radio_active()) then return end
                V.want_showroom = true
            end)
            if pr == nil then
                log("shop prompt: " .. tostring(err))
            end
            V.shop_prompt = pr
        end
    end

    -- aims the camera at the car spot (diagonally in front of it)
    -- view = { forward, right, up }: the shop looks at one part and keeps the car right of its panel
    local function aim(s: any, _car: string?, view: any?): boolean
        local px, py, pz = s.spot.x, s.spot.y, s.spot.z - 0.5 -- the spot is saved at the player's hips
        local fx, fy = -math.sin(s.spot.h), math.cos(s.spot.h)
        local rx, ry = fy, -fx
        local vf, vr, vu = 7, 4, 1.6
        if view ~= nil then
            vf, vr, vu = view[1], view[2], view[3]
        elseif offer_of(s.models[s.idx]).swat_only then
            vf, vr, vu = 10, 5, 2.8
        end
        local c, sn = math.cos(s.orbit or 0), math.sin(s.orbit or 0)
        vf, vr = vf * c - vr * sn, vf * sn + vr * c
        local cx, cy, cz = px + fx * vf + rx * vr, py + fy * vf + ry * vr, pz + vu
        local dx, dy, dz = px - cx, py - cy, (pz + 0.9) - cz
        if view ~= nil then
            local len = math.max(0.1, math.sqrt(dx * dx + dy * dy))
            dx, dy = dx - dy / len * 1.7, dy + dx / len * 1.7 -- aim left of the car
        end
        local yaw = math.atan2(-dx, dy)
        local pitch = math.atan2(dz, math.sqrt(dx * dx + dy * dy))
        if s.cam == nil then
            local ok_c, cam = call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
                C.SHOW_CAM_HASH, cx, cy, cz, pitch, 0.0, yaw, 45.0, true, 2)
            if not ok_c or type(cam) ~= "number" or cam <= 0 then
                log("showroom: camera refused: " .. tostring(cam))
                return false
            end
            s.cam = cam
            call("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
            call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 800, true, false, 0)
        else
            call("CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, cx, cy, cz, false)
            call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, pitch, 0.0, yaw, 2, false)
        end
        return true
    end
    V.show_aim = aim

    -- ---------------------------------------------------------------------
    -- The car on show
    -- ---------------------------------------------------------------------
    -- hidden = not drawn, nothing bumps into it, held in place (the player while the shop is open, your own car while
    -- another model is on show)
    local function hide(ent: string, on: boolean)
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ent, not on)
        call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ent, not on, not on, false)
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ent, on)
    end
    -- Keep a bounded cache of finished previews. Each preview is moved to the stash once when it leaves the camera.
    -- Storage "shop_pool" (handles as hex) finds the previews again after a script reload.
    V.shop_pool = nil :: any
    local preview_serial = 0
    local preview_limit = 5
    C.SHOP_STASH_M = 80
    local function save_pool()
        local out: { [string]: any } = {}
        for key, p in V.shop_pool do
            out[key] = { car = V.hex(p.car), variant = p.variant }
        end
        store.set("shop_pool", out)
    end
    local function load_pool()
        V.shop_pool = {}
        local saved = store.get("shop_pool")
        if type(saved) ~= "table" then
            return
        end
        for key, entry in saved do
            local text = if type(entry) == "table" then entry.car else entry
            local car = if type(text) == "string" then V.unhex(text) else nil
            if car ~= nil and valid(car) and driver_of(car) == nil then
                local ok, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", car)
                if ok and type(m) == "string" and short(m) == key then
                    V.shop_pool[key] = { car = car, look = nil, serial = 0, fresh = false, variant = if type(entry) == "table" then entry.variant else nil }
                    V.unlocked[car], V.shop_touched[car] = true, true
                end
            end
        end
    end
    local function is_pooled(car: string): boolean
        for _, p in V.shop_pool or {} do
            if p.car == car then
                return true
            end
        end
        return false
    end
    V.shop_gone = {} :: { [string]: number } -- deleted cars -> seconds until we look whether they are really gone
    V.shop_stuck = {} :: { [string]: number } -- briefly exclude a hidden preview until its deferred deletion completes
    function V.shop_is_stashed(car: string): boolean
        return is_pooled(car) or V.shop_gone[car] ~= nil or V.shop_stuck[car] ~= nil
    end

    local closing_spawn: any = nil
    local function near_spot(s: any, veh: string, r: number): boolean
        if not valid(veh) then return false end
        local x, y, z = pos(veh)
        -- Cached previews sit below the garage, and must not obstruct its surface.
        return x ~= nil and z ~= nil and math.abs(z - s.spot.z) <= 5
            and (x - s.spot.x) ^ 2 + ((y :: number) - s.spot.y) ^ 2 < r * r
    end
    local function model_of(car: string): string?
        local ok, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", car)
        return if ok and type(m) == "string" then m else nil
    end

    local function put(car: string, x: number, y: number, z: number, h: number)
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", car, x, y, z, false, false, false, 0.0)
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", car, math.deg(h)) -- degrees, as the garage does
    end
    -- Retire a preview before asking the engine to delete it. The game may still report the old handle
    -- in its nearby list for several ticks, even when DELETE_VEHICLE has already succeeded.
    local function delete_preview(car: string)
        if not valid(car) then return end
        V.shop_gone[car] = 3.0
        hide(car, true)
        local spot = spot_of()
        if spot ~= nil then
            put(car, spot.x, spot.y, spot.z - C.SHOP_STASH_M, spot.h)
        end
        local ok, err = V.delete_entity(car)
        if not ok then
            log("showroom: delete failed: " .. tostring(err))
        end
    end
    local function find_preview(s: any, model: string): string?
        for _, veh in nearby_vehicles(s.me) do
            if not s.known[veh] and not V.shop_is_stashed(veh) and near_spot(s, veh, 6) and model_of(veh) == model and driver_of(veh) == nil then
                return veh
            end
        end
        return nil
    end
    local function drop_car(s: any)
        if s.dress ~= nil then V.shop_dress_cancel(s.dress) end
        local car = s.car
        s.car = nil
        if car ~= nil and valid(car) and not (s.own ~= nil and s.own.car == car) then
            if s.look_job ~= nil then
                -- A partially applied look should never be offered as a finished preview.
                local key = short(s.models[s.idx])
                local kept = V.shop_pool[key]
                if kept ~= nil and kept.car == car then
                    V.shop_pool[key] = nil
                    save_pool()
                end
            end
            if is_pooled(car) then
                hide(car, true)
                put(car, s.spot.x, s.spot.y, s.spot.z - C.SHOP_STASH_M, s.spot.h)
            else
                delete_preview(car)
            end
        end
        if s.asked ~= nil then
            if s.phase == "find" then
                closing_spawn = { me = s.me, known = s.known, spot = s.spot, model = s.asked, poll = 0,
                    remaining = math.max(1, C.SHOP_LOAD_S - s.wait) }
            else
                call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", s.asked)
            end
            s.asked = nil
        end
        s.look_job, s.dress = nil, nil
    end

    local function cache_preview(s: any, model: string)
        if s.own ~= nil and s.own.car == s.car then return end
        preview_serial += 1
        local key = short(model)
        V.shop_pool[key] = { car = s.car, look = V.shop_looks[s.look_key], serial = preview_serial, variant = s.variant.key, fresh = true }
        local count, oldest, age = 0, nil, math.huge
        for other, preview in V.shop_pool do
            count += 1
            if other ~= key and preview.serial < age then
                oldest, age = other, preview.serial
            end
        end
        if count > preview_limit and oldest ~= nil then
            local car = V.shop_pool[oldest].car
            V.shop_pool[oldest] = nil
            if valid(car) and driver_of(car) == nil then
                delete_preview(car)
            end
        end
        save_pool()
    end
    local function own_home(s: any)
        local own = s.own
        s.own = nil
        if own ~= nil and valid(own.car) then
            put(own.car, own.x, own.y, own.z, own.h)
            hide(own.car, false)
            call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", own.car, false, 0, false)
        end
    end

    -- your patrol car, when it stands near the shop. Second value: why the shop cannot open
    local function find_own(spot: any): (any, string?)
        local car = V.my_car
        if car == nil or not valid(car) then
            local ok, last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h") -- V.my_car is forgotten on a script reload
            car = if ok and valid(last) then last else nil
        end
        if car == nil then
            return nil, nil
        end
        local model = model_of(car)
        local x, y, z = pos(car)
        if is_pooled(car) or model == nil or x == nil then
            return nil, nil
        end
        local preset = C.SHOP_PRESETS[model]
        local issued = car == V.my_car and preset ~= nil and preset.swat_only
        if not issued and (not V.owned_models[model]
            or (not V.police_models[model] and (preset == nil or car ~= V.my_car))) then
            return nil, nil
        end
        local d2 = (x - spot.x) ^ 2 + ((y :: number) - spot.y) ^ 2
        if d2 > C.SHOP_OWN_M ^ 2 then
            return nil, nil
        end
        local g = V.ghost
        if g ~= nil and g.veh == car then
            V.drop_ghost("car shop") -- the hidden driver that keeps the lights on
        elseif driver_of(car) ~= nil then
            return nil, "Quelqu'un est assis dans votre vehicule de patrouille."
        end
        local ok_seats, seats = call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", car)
        local max_seat = if ok_seats and type(seats) == "number" and seats >= 0 then math.min(8, seats) - 1 else 2
        for seat = 0, max_seat do
            local ok, free = call(C.SEAT_FREE_NATIVE, "h,i32->b", car, seat)
            if ok and free ~= true then
                return nil, "Quelqu'un est assis dans votre vehicule de patrouille. Laissez-les sortir d'abord."
            end
        end
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", car)
        local h = if ok and type(fx) == "number" and type(fy) == "number" then math.atan2(-fx, fy) else spot.h
        return { car = car, model = model, x = x, y = y, z = z, h = h }, nil
    end

    -- starts loading the model at s.idx; the car appears a moment later (see load_step)
    local function bring_model(s: any)
        drop_car(s)
        local model = s.models[s.idx]
        local offer = s.offers[model]
        s.variant = variants_of(offer)[s.variants[model]]
        s.look_key = look_key(model, offer, s.variant)
        s.preset_attempts, s.completed = 0, nil
        s.blocked_since = nil
        s.livery_attempts, s.livery_removed = 0, false
        s.phase, s.wait, s.note, s.total_s, s.poll = "load", 0.0, nil, 0, 0.4
        local own = s.own
        if own ~= nil and valid(own.car) then
            hide(own.car, true)
            put(own.car, s.spot.x, s.spot.y, s.spot.z - C.SHOP_STASH_M, s.spot.h)
            local issued = issued_variants[model] or variants_of(offer)[1].key
            if own.model == model and issued == s.variant.key then
                s.phase = "own"
                return
            end
        end
        local kept = V.shop_pool[short(model)]
        if kept ~= nil then
            if kept.variant == s.variant.key and valid(kept.car) and driver_of(kept.car) == nil then
                s.phase = "pool"
                return
            end
            V.shop_pool[short(model)] = nil
            if valid(kept.car) and driver_of(kept.car) == nil then delete_preview(kept.car) end
            save_pool()
        end
    end

    local function fail(s: any, note: string, why: string)
        log("showroom: no car: " .. why)
        drop_car(s)
        s.phase, s.note = "failed", note
    end

    local function load_step(me: string, dt: number, s: any)
        s.wait += dt
        s.total_s = (s.total_s or 0) + dt
        local model = s.models[s.idx]
        if s.phase == "own" then
            local own = s.own
            if own == nil or not valid(own.car) then
                fail(s, "Votre vehicule a disparu. Essayez le suivant.", "own car vanished")
            elseif s.wait >= 0.4 and s.car == nil then -- the car before needs a moment to be gone
                s.car = own.car
                V.shop_touched[own.car] = true
                put(own.car, s.spot.x, s.spot.y, s.spot.z + 0.3, s.spot.h)
                hide(own.car, false)
            elseif s.wait >= 1.2 then
                call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", own.car, false, 0, false)
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", own.car, true)
                s.phase, s.wait = if s.variant.preset ~= nil then "preset" elseif s.variant.livery ~= nil then "swat_livery" else "ready", 0
                log("showroom: your own car is on show, model " .. model)
            end
            return
        end
        if s.phase == "pool" then
            local kept = V.shop_pool[short(model)]
            if kept == nil or not valid(kept.car) then
                fail(s, "Le vehicule a disparu. Essayez le suivant.", "kept car vanished")
            elseif s.car == nil then
                s.car = kept.car
                put(kept.car, s.spot.x, s.spot.y, s.spot.z + 0.3, s.spot.h)
                hide(kept.car, false)
                call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", kept.car, 2)
            elseif s.wait >= 0.5 then
                call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", kept.car, false, 0, false)
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", kept.car, true)
                preview_serial += 1
                kept.serial = preview_serial
                s.phase = if not kept.fresh and s.variant.preset ~= nil then "preset"
                    elseif s.variant.livery ~= nil then "swat_livery"
                    elseif kept.look ~= V.shop_looks[s.look_key] then "look_start" else "ready"
                s.wait = 0
            end
            return
        end
        if s.phase == "load" then
            if closing_spawn ~= nil then
                s.wait = 0
                return
            end
            if s.asked == nil then
                s.asked = model
                call("STREAMING::REQUEST_MODEL", "u64->", model)
                return
            end
            if s.wait > C.SHOP_LOAD_S then
                fail(s, "Le vehicule n'a pas charge. Essayez le suivant.", "model " .. model .. " did not load")
                return
            end
            if s.wait < s.poll then
                return
            end
            s.poll = s.wait + 0.10
            local ok_l, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", model)
            if not ok_l or loaded ~= true then
                return
            end
            s.known = {}
            for _, veh in nearby_vehicles(me) do
                s.known[veh] = true
                if not V.shop_is_stashed(veh) and not (s.own ~= nil and s.own.car == veh)
                    and near_spot(s, veh, C.SHOP_CLEAR_M) then
                    -- Give an actual car a brief chance to leave; a retired or invalid preview never blocks.
                    s.blocked_since = s.blocked_since or s.wait
                    if s.wait - s.blocked_since >= 0.8 then
                        fail(s, "Un vehicule gene la sortie. Deplacez-le, puis revenez.", "spot blocked by " .. tostring(model_of(veh)))
                    end
                    return
                end
            end
            s.blocked_since = nil
            local ok, taken = call("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32",
                model, s.spot.x, s.spot.y, s.spot.z + 0.3, s.spot.h)
            if ok and taken == 0 then
                return -- the queue is busy: again next tick
            end
            if not ok or taken ~= 1 then
                fail(s, "Le vehicule n'a pas charge. Essayez le suivant.", "create said " .. tostring(taken))
                return
            end
            s.phase, s.wait, s.poll = "find", 0.0, 0.0
        elseif s.phase == "find" then
            if s.wait > C.SHOP_LOAD_S then
                fail(s, "Le vehicule n'a pas charge. Essayez le suivant.", "created, but not found near the spot")
                return
            end
            if s.wait < s.poll then
                return
            end
            s.poll = s.wait + 0.10
            local veh = find_preview(s, model)
            if veh ~= nil then
                s.car, s.phase, s.wait = veh, if s.variant.preset ~= nil then "preset" else "settle", 0.0
                V.unlocked[veh] = true -- the door lock is ours, not update_police_cars'
                V.shop_touched[veh] = true -- never learn police parts from it
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", veh, true, true)
                call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", veh, 2)
                call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", model)
                s.asked = nil
            end
        elseif not valid(s.car) then
            fail(s, "Le vehicule a disparu. Essayez le suivant.", "car vanished in phase " .. s.phase)
        elseif s.phase == "read" then
            s.phase = "ready"
            V.shop_start(s, s.car, model)
        elseif s.phase == "preset" then
            if s.wait < 0.25 then
                return -- the engine initializes the default vehicle parts just after creation
            end
            s.preset_attempts += 1
            if not call("VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", s.car, s.variant.preset) then
                fail(s, "La version police n'a pas charge. Essayez un autre modele.", "police preset rejected: " .. model)
                return
            end
            if V.reset_shop_state ~= nil then V.reset_shop_state(s.car) end
            s.phase, s.wait = "settle", 0
        elseif s.phase == "settle" then
            if s.wait < 0.7 then
                return -- its parts need a moment and it drops onto its wheels
            end
            call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", s.car, false, 0, false)
            call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", s.car, true)
            local preset = C.SHOP_PRESETS[model]
            if s.variant.livery ~= nil then
                s.phase, s.wait = "swat_livery", 0
            elseif preset ~= nil and preset.swat_only then
                s.phase = "look_start"
            elseif preset ~= nil and preset.complete and s.variant.preset == preset.preset and not s.completed then
                -- the police recipe, then every service part of a real patrol car: the roof bar only lights with all of them
                s.completed = true
                s.dress = V.shop_dress_service(s.car, model)
                s.phase, s.wait = if s.dress ~= nil then "dress" else "settle", 0
            elseif preset ~= nil then
                local verified = false
                -- A police variant may use roof, grille or other emergency hardware, or a factory livery.
                for _, slot in { 0x805D8F10, 0x3B15E7E2, 0x290F4879, 0x3DF45510, 0x6BB95519, 0xC8027E7E } do
                    local ok, item = call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->u32", s.car, slot)
                    if ok and type(item) == "number" and item ~= 0 and item ~= 0xFFFFFFFF then
                        verified = true
                        break
                    end
                end
                if not verified then
                    if s.preset_attempts < 2 then
                        s.phase, s.wait = "preset", 0
                        return
                    end
                    s.note = "Configuration police non confirmee. Essayez une autre livree."
                    log("showroom: police preset could not be verified: " .. model)
                end
                s.phase = "look_start"
            else
                s.dress = V.shop_dress_show(s.car, model)
                s.phase, s.wait = "dress", 0
                if s.dress == nil then
                    s.note, s.phase = "Equipement police inconnu. Passez pres d'un vehicule de ce modele.", "look_start"
                end
            end
        elseif s.phase == "swat_livery" then
            if s.wait < 0.3 then
                return
            end
            local wanted = s.variant.livery
            local ok, current = call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->u32", s.car, 0x805D8F10)
            if ok and current == wanted then
                s.note = nil
                log(string.format("showroom: SWAT livery %08X confirmed on %s", wanted, model))
            elseif s.livery_attempts < 2 then
                if s.livery_attempts == 1 and not s.livery_removed and type(current) == "number"
                    and current ~= 0 and current ~= 0xFFFFFFFF then
                    call("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", s.car, current)
                    s.livery_removed, s.wait = true, 0
                    return
                end
                call("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32,b->", s.car, wanted, false)
                s.livery_attempts += 1
                s.wait = 0
                return
            else
                s.note = "Livree non confirmee. Vous pouvez reessayer."
                log(string.format("showroom: SWAT livery %08X did not fit on %s", wanted, model))
            end
            s.phase = "look_start"
        elseif s.phase == "dress" then
            if V.shop_dress_fast_step(s.dress, C.SHOP_DRESS_PER_TICK) then
                s.dress = nil
                s.phase, s.wait = if s.completed then "settle" else "look_start", 0
            elseif s.wait > 30 then
                fail(s, "Equipement trop long a charger. Reessayez.", "part job timed out")
            end
        elseif s.phase == "look_start" then
            s.look_job = V.shop_look_job(s.car, model, s.look_key)
            s.phase = "look"
        elseif s.phase == "look" and (s.look_job == nil or V.shop_look_step(s.look_job)) then
            s.look_job = nil
            cache_preview(s, model)
            s.phase = "ready"
            log(string.format("showroom: car ready, model %s, %.1f s after the pick", model, s.total_s or 0))
        end
    end

    -- keep: the car on show is taken. now: show the player at once (unload), else after the car has had time to go
    function V.close_showroom(keep: boolean?, now: boolean?)
        local s = V.show
        if s == nil then
            return
        end
        V.show = nil
        if s.shop ~= nil then
            V.shop_revert(s) -- the car stays in the world: nobody paid for these changes
        end
        s.shop = nil
        if keep then
            s.car = nil
        else
            drop_car(s)
            own_home(s)
        end
        log(string.format("showroom: slowest tick while browsing %.0f ms, building %.0f ms (%d ticks), usual %.0f ms",
            s.lag_ready * 1000, s.lag_build * 1000, s.build_n, if s.usual_n > 0 then s.usual / s.usual_n * 1000 else 0))
        local slow: { string } = {}
        for phase, note in s.slow do
            table.insert(slow, string.format("%s %d x, up to %.0f ms", phase, note.n, note.max * 1000))
        end
        if #slow > 0 then
            log("showroom: slow ticks by step: " .. table.concat(slow, "; "))
        end
        if s.cam ~= nil then
            call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 600, true, false, 0)
            call("CAMERA::SET_CAM_ACTIVE", "i32,b->", s.cam, false)
            call("CAMERA::DESTROY_CAM", "i32,b->", s.cam, false)
        end
        V.show_back = { me = s.me, t = if keep or now then 0 else 0.5 }
        if keep or now then
            V.shop_settle(0)
        end
        log("showroom: closed" .. (if keep then ", the player took the car" else ""))
    end

    -- every tick, on and off duty: the hidden player comes back
    function V.shop_settle(dt: number)
        local pending = closing_spawn
        if pending ~= nil then
            pending.remaining -= dt
            pending.poll -= dt
            if pending.poll <= 0 then
                pending.poll = 0.15
                local car = if valid(pending.me) then find_preview(pending, pending.model) else nil
                if car ~= nil then
                    delete_preview(car)
                end
                if car ~= nil or pending.remaining <= 0 then
                    call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", pending.model)
                    closing_spawn = nil
                end
            end
        end
        for car, t in V.shop_stuck do
            V.shop_stuck[car] = if t > dt then t - dt else nil
        end
        for car, t in V.shop_gone do
            if not valid(car) then
                V.shop_gone[car] = nil
            elseif t > dt then
                V.shop_gone[car] = t - dt
            else
                V.shop_gone[car] = nil
                V.shop_stuck[car] = 30.0
                log("showroom: a car could not be deleted, moved away and left to the game")
                hide(car, true)
                local spot = spot_of()
                if spot ~= nil then
                    put(car, spot.x + 250, spot.y + 250, spot.z - 40, 0) -- the game clears cars out of sight
                end
                call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", M.handle_buf(car))
            end
        end
        local go = V.start_car
        if go ~= nil then
            go.t -= dt
            if go.t <= 0 then
                V.start_car = nil
                if valid(go.car) then
                    V.engine_start(go.car)
                end
            end
        end
        local b = V.show_back
        if b == nil then
            return
        end
        b.t -= dt
        if b.t <= 0 then
            V.show_back = nil
            if valid(b.me) then
                hide(b.me, false)
            end
        end
    end

    -- the car on show becomes the player's car: open, marked, the player at the wheel
    function V.take_show_car(me: string, s: any)
        local car = s.car
        if car == nil or not valid(car) then
            return
        end
        if s.offers[s.models[s.idx]].swat_only and V.duty_mode ~= "swat" then
            s.note = "Vehicule reserve au service SWAT."
            return
        end
        local own, old = s.own, V.my_car
        if own ~= nil and own.car ~= car then
            s.car = own.car -- your last car is hidden on the same spot: the new one takes its place
            s.own = nil
            drop_car(s)
        elseif own == nil and old ~= nil and old ~= car and valid(old) and driver_of(old) == nil then
            call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", old, 2)
            call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", M.handle_buf(old)) -- the game may clear the last one
        end
        s.car = car
        for key, p in V.shop_pool do
            if p.car == car then
                V.shop_pool[key] = nil -- it is the player's now
                save_pool()
            end
        end
        V.my_car = car
        V.fav_model = s.models[s.idx]
        issued_variants[V.fav_model] = s.variant.key
        store.set("garage_issued_variants", issued_variants)
        store.set("fav_police_model", V.fav_model)
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, false)
        call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, 1)
        V.close_showroom(true)
        if V.mark_car ~= nil then
            V.mark_car(me, car)
        end
        call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", me, car, -1)
        V.start_car = { car = car, t = 1.0 } -- the seat change shows a moment later
        hint("GARAGE DE POLICE", string.format("Vehicule pret. Il vous reste $%d.", V.pay), 6)
    end

    local function open(me: string)
        if V.show ~= nil then
            return
        end
        if vehicle_of(me) ~= nil then
            hint("GARAGE DE POLICE", "Sortez d'abord du vehicule.", 4)
            return
        end
        local x, y = pos(me)
        if x ~= nil then at_x, at_y = x, y :: number end
        local spot = spot_of()
        if spot == nil or x == nil then
            V.shop_route()
            return
        end
        local d2 = (x - spot.x) ^ 2 + ((y :: number) - spot.y) ^ 2
        if d2 > 60 ^ 2 then
            V.shop_route() -- too far away: the car would not be found
            return
        end
        if V.shop_pool == nil then
            load_pool()
        end
        local models: { string } = {}
        for m in V.police_models do
            local known = vehicle_names[string.upper(m):gsub("^0X", "0x")]
            if C.SHOP_PRESETS[m] == nil and (not known or known[2] ~= "Hors garage") then
                table.insert(models, m)
            end
        end
        for model, preset in C.SHOP_PRESETS do
            table.insert(models, model)
        end
        local offers = {}
        for _, model in models do offers[model] = offer_of(model) end
        table.sort(models, function(a: string, b: string): boolean
            return if offers[a].name ~= offers[b].name then offers[a].name < offers[b].name else a < b
        end)
        if #models == 0 then
            hint("GARAGE DE POLICE", "Aucun modele connu. Approchez-vous d'un vehicule de police.", 6)
            return
        end
        local groups, variants = {}, {}
        for _, category in C.SHOP_CATEGORIES do
            local rows = {}
            for i, model in models do
                if category == "Tous" or (offers[model].category or "Autres") == category then table.insert(rows, i) end
            end
            if #rows > 0 then table.insert(groups, { name = category, rows = rows }) end
        end
        for _, model in models do variants[model] = selected_variant(model, offers[model]) end
        local s: any = { me = me, cam = nil, models = models, offers = offers, groups = groups, variants = variants,
            group = 1, cursor = 1, idx = 1, phase = "catalogue", car = nil, t = 0, spot = spot, own = nil,
            slow = {}, lag_ready = 0.0, lag_build = 0.0, build_n = 0, usual = 0.0, usual_n = 0 }
        for i, m in models do
            if m == V.fav_model then
                s.idx, s.cursor = i, i
            end
        end
        V.show_back = nil
        V.show = s
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", me, true)
        drop_prompt()
        log(string.format("showroom: catalogue open, %d model(s)", #models))
    end

    local function buy(me: string, s: any)
        local model = s.models[s.idx]
        local offer = offer_of(model)
        if offer.swat_only then
            if V.duty_mode == "swat" then
                s.phase = "read"
            else
                s.note = "Vehicule reserve au service SWAT."
            end
            return
        end
        if V.owned_models[model] then
            s.phase = "read"
            return
        end
        local name = offer.name
        if M.xp() < offer.xp then
            s.note = string.format("Grade requis : %s.", rank_name(offer.xp))
            return
        end
        if V.pay < offer.price then
            s.note = string.format("Il vous manque $%d.", offer.price - V.pay)
            return
        end
        if not V.charge(offer.price, name) then
            return
        end
        V.own_model(model)
        V.unlocked[s.car] = true -- own_model forgot all cars; this one stays locked until it is taken
        log("showroom: bought " .. name .. " model " .. model)
        s.phase = "read" -- it is yours: straight on to its equipment
    end

    local function preview(s: any)
        if s.own == nil then
            local own, why = find_own(s.spot)
            if why ~= nil then
                s.note = why
                return
            end
            s.own = own
        end
        if not aim(s) then
            s.note = "La camera n'a pas pu etre creee."
            return
        end
        hide(s.me, true)
        s.t = 0
        bring_model(s)
        local model = s.models[s.idx]
        selected_variants[model] = s.variant.key
        store.set("garage_variants", selected_variants)
    end

    local function back_to_catalogue(s: any)
        drop_car(s)
        own_home(s)
        s.phase, s.t, s.note = "catalogue", 0, nil
    end

    local function catalogue_step(s: any)
        local inp = vise.input
        local group = s.groups[s.group]
        if inp.pad_just_pressed("B") or inp.just_pressed("BACKSPACE") then
            V.close_showroom(false)
        elseif inp.pad_just_pressed("RB") or inp.just_pressed("RIGHT") or inp.pad_just_pressed("DPAD_RIGHT") then
            s.group = s.group % #s.groups + 1
            s.cursor, s.idx, s.note = 1, s.groups[s.group].rows[1], nil
        elseif inp.pad_just_pressed("LB") or inp.just_pressed("LEFT") or inp.pad_just_pressed("DPAD_LEFT") then
            s.group = (s.group - 2) % #s.groups + 1
            s.cursor, s.idx, s.note = 1, s.groups[s.group].rows[1], nil
        elseif inp.pad_just_pressed("DPAD_DOWN") or inp.just_pressed("DOWN") then
            s.cursor = s.cursor % #group.rows + 1
            s.idx, s.note = group.rows[s.cursor], nil
        elseif inp.pad_just_pressed("DPAD_UP") or inp.just_pressed("UP") then
            s.cursor = (s.cursor - 2) % #group.rows + 1
            s.idx, s.note = group.rows[s.cursor], nil
        elseif inp.pad_just_pressed("X") or inp.just_pressed("SPACE") then
            local model = s.models[s.idx]
            local n = #variants_of(s.offers[model])
            s.variants[model] = s.variants[model] % n + 1
            s.note = nil
        elseif inp.pad_just_pressed("A") or inp.just_pressed("ENTER") then
            preview(s)
        end
    end

    local function step(me: string, dt: number, s: any)
        s.t += dt
        local raw = V.shop_raw or dt
        if s.phase == "catalogue" or s.phase == "ready" then
            s.usual += raw
            s.usual_n += 1
            s.lag_ready = math.max(s.lag_ready, raw)
        else
            s.lag_build = math.max(s.lag_build, raw)
            s.build_n += 1
            if raw >= 0.08 then -- which step hitches (VISE reports at most 250 ms per tick)
                local note = s.slow[s.phase] or { n = 0, max = 0.0 }
                note.n += 1
                note.max = math.max(note.max, raw)
                s.slow[s.phase] = note
            end
        end
        if s.shop ~= nil then
            V.shop_step(me, dt, s)
            return
        end
        if s.phase == "catalogue" then
            if s.t >= C.SHOW_INPUT_DELAY_S then catalogue_step(s) end
            return
        end
        local inp = vise.input
        if s.t >= C.SHOW_INPUT_DELAY_S and (inp.pad_just_pressed("B") or inp.just_pressed("BACKSPACE")) then
            back_to_catalogue(s)
            return
        end
        local loading = s.phase ~= "ready" and s.phase ~= "failed"
        if loading then
            load_step(me, dt, s)
        elseif s.phase == "ready" and (not valid(s.car) or driver_of(s.car) ~= nil) then
            fail(s, "Le vehicule a disparu. Essayez le suivant.", "car vanished or driven off")
            return
        end
        if s.t < C.SHOW_INPUT_DELAY_S then
            return
        end
        if loading then
            return
        end
        if s.phase == "ready" then
            local rx = inp.pad_axis("RX") or 0
            local turn = (if math.abs(rx) > 0.2 then rx else 0) + (if inp.is_down("D") then 1 elseif inp.is_down("A") or inp.is_down("Q") then -1 else 0)
            if math.abs(turn) > 0.15 then
                s.orbit = (s.orbit or 0) + turn * dt * 1.8
                aim(s)
            end
            -- Change a livery only after the vehicle has been explicitly selected.
            if inp.pad_just_pressed("DPAD_LEFT") or inp.just_pressed("LEFT") or inp.pad_just_pressed("DPAD_RIGHT") or inp.just_pressed("RIGHT") then
                local model = s.models[s.idx]
                local dir = if inp.pad_just_pressed("DPAD_LEFT") or inp.just_pressed("LEFT") then -1 else 1
                local n = #variants_of(s.offers[model])
                if n > 1 then
                    s.variants[model] = (s.variants[model] - 1 + dir) % n + 1
                    preview(s)
                    return
                end
            end
        end
        if s.phase == "failed" then
            if inp.pad_just_pressed("A") or inp.just_pressed("ENTER") then preview(s) end
            return
        elseif inp.pad_just_pressed("A") or inp.just_pressed("ENTER") then
            buy(me, s)
        elseif (inp.pad_just_pressed("X") or inp.just_pressed("SPACE")) and (V.owned_models[s.models[s.idx]]
            or (offer_of(s.models[s.idx]).swat_only and V.duty_mode == "swat")) then
            V.take_show_car(me, s)
        end
    end

    -- every tick on duty
    function V.update_showroom(me: string, dt: number)
        if V.want_showroom then
            V.want_showroom = false
            local ok, err = pcall(open, me)
            if not ok then
                log("showroom: open failed: " .. tostring(err))
                V.close_showroom(false)
            end
        end
        local s = V.show
        if s == nil then
            return
        end
        if is_dead(me) or vehicle_of(me) ~= nil then
            V.close_showroom(false)
            return
        end
        local ok, err = pcall(step, me, dt, s)
        if not ok then
            log("showroom: error, closing: " .. tostring(err))
            V.close_showroom(false)
            hint("GARAGE DE POLICE", "Le garage a ferme a la suite d'une erreur.", 4)
        end
    end

    local function availability(model: string, offer: any): (string, boolean)
        if offer.swat_only then
            return if V.duty_mode == "swat" then "Service SWAT" else "SWAT requis", V.duty_mode ~= "swat"
        end
        if V.owned_models[model] then return "Acquis", false end
        if M.xp() < offer.xp then return rank_name(offer.xp), true end
        return "$" .. tostring(offer.price), false
    end

    local function catalogue_window(s: any): (any, number, number)
        local rows = s.groups[s.group].rows
        -- The game's overlay has a limited sprite budget. Six flat rows leave room for every button.
        local first = math.max(1, math.min(s.cursor - 2, #rows - 5))
        return rows, first, math.min(first + 5, #rows)
    end

    local function preview_keys(s: any, offer: any, locked: boolean, owned: boolean): string
        local accept = if V.pad then "A" else "Entree"
        local back = if V.pad then "B" else "Retour"
        local extra = if V.pad then "X" else "Espace"
        local catalogue = "      " .. back .. "  catalogue"
        if s.phase == "ready" then catalogue ..= "   G/D : livree   Stick D : camera" end
        if s.phase == "failed" then return accept .. "  reessayer" .. catalogue end
        if s.phase == "read" then return "Preparation de l'equipement..." .. catalogue end
        if s.phase ~= "ready" then return "Le vehicule arrive..." .. catalogue end
        if offer.swat_only then return (if locked then "Reserve au SWAT" else accept .. "  equiper      " .. extra .. "  recuperer") .. catalogue end
        if owned then return accept .. "  equiper      " .. extra .. "  recuperer" .. catalogue end
        return (if locked then "Grade requis" else accept .. "  acheter") .. catalogue
    end

    local function draw_catalogue(s: any)
        local Draw = V.UI.draw
        local x, y = 44, 58
        local w = math.min(880, Draw.width() - 88)
        local h = math.min(790, Draw.height() - 116)
        Draw.round_rect(x, y, w, h, 8, C.UI_PANEL)
        Draw.rect(x, y, w, 7, C.UI_BLUE)
        local left, right = x + 34, x + w - 34
        V.put("GARAGE DE POLICE", left, y + 34, 30, "condensed")
        V.put(V.money(V.pay), right, y + 38, 22, "condensed", C.UI_SOFT, "right")
        Draw.rect(left, y + 92, w - 68, 52, { 45, 50, 70, 1 })
        local category = s.groups[s.group]
        local direction = if V.pad then "LB / RB" else "Gauche / Droite"
        V.put(direction, left + 14, y + 110, 14, "condensed", C.UI_SOFT)
        V.put(string.upper(category.name) .. "  /  " .. #category.rows, right - 14, y + 107, 21, "condensed", nil, "right")
        local rows, first, last = catalogue_window(s)
        for i = first, last do
            local model = s.models[rows[i]]
            local offer = s.offers[model]
            local state, locked = availability(model, offer)
            local selected = i == s.cursor
            local ry = y + 166 + (i - first) * 60
            Draw.rect(left, ry, w - 68, 54, if selected then { 239, 242, 250, 1 } else C.UI_STRIP)
            local ink = if selected then C.UI_INK elseif locked then C.UI_DIM else { 255, 255, 255, 1 }
            V.put(offer.name, left + 16, ry + 16, 20, "condensed", ink, nil, w - 270)
            V.put(state, right - 18, ry + 18, 17, "condensed", ink, "right")
        end
        local model = s.models[s.idx]
        local offer = s.offers[model]
        local at, variants = s.variants[model], variants_of(offer)
        local fy = y + 530
        Draw.rect(left, fy, w - 68, 2, C.UI_LINE)
        V.put(offer.name, left, fy + 22, 24, "condensed")
        V.put(string.format("%s  (%d / %d)", variants[at].name, at, #variants), left, fy + 56, 17, "plain", C.UI_SOFT)
        if s.note ~= nil then V.put(s.note, left, fy + 90, 15, "plain", C.UI_HOT, nil, w - 68) end
        V.draw_prompt({ key = "ui_ok", label = "Afficher le vehicule" }, left, y + h - 64, 30)
        V.draw_prompt({ key = "shop_pay", label = "Livree" }, left + 270, y + h - 64, 30)
        V.draw_prompt({ key = "ui_back", label = "Quitter" }, right - 120, y + h - 64, 30)
        V.put(if V.pad then "Croix haut / bas pour naviguer" else "Fleches haut / bas pour naviguer", left, y + h - 28, 12, "plain", C.UI_DIM)
    end

    -- The panel in the game's own look (UI kit, called from V.kit_hud).
    function V.draw_showroom_kit()
        local s = V.show
        if s == nil then
            return
        end
        if s.shop ~= nil then
            V.draw_shop_kit(s.shop)
            return
        end
        if s.phase == "catalogue" then
            draw_catalogue(s)
            return
        end
        local model = s.models[s.idx]
        local offer = s.offers[model]
        local label, locked = availability(model, offer)
        local UI = V.UI
        local Draw = UI.draw
        local cx = Draw.width() / 2
        local top = Draw.height() - 330
        V.draw_shade("mid", cx - 520, 1040, top - 40, top + 250, 0.7)
        local kicker = string.upper(offer.category or "Police") .. "  /  APERCU"
        local kw = V.draw_chip(kicker, 0, 0, 13, C.HUD_CHIP_BLUE, false, true)
        V.draw_chip(kicker, cx - kw / 2, top, 13, C.HUD_CHIP_BLUE, false)
        UI.text(offer.name, cx, top + 54, { size = Draw.cap_size(34, "condensed"),
            face = "condensed", capline = true, tracking = 1.0, align = "center" })
        local csize = Draw.cap_size(18, "condensed")
        local terms = string.upper(s.variant.name) .. "     /     " .. string.upper(label)
        UI.text(terms, cx, top + 112, { size = csize, face = "condensed", capline = true,
            tracking = 1.4, align = "center", color = if locked then C.HUD_RED else C.HUD_SOFT })
        local owned = V.owned_models[model] == true
        local state = if offer.swat_only then (if locked then "RESERVE AU SWAT" else "MIS A DISPOSITION") elseif s.own ~= nil and s.own.car == s.car then "VOTRE VEHICULE"
            elseif owned then "ACHETE" elseif locked then "VERROUILLE" else string.format("IL VOUS RESTE $%d", V.pay)
        UI.text(state, cx, top + 146, { size = csize, face = "condensed", capline = true, tracking = 1.4,
            align = "center", color = if locked and not owned then C.HUD_RED else { 120, 220, 150, 1 } })
        local psize = Draw.cap_size(15, "plain")
        local keys = preview_keys(s, offer, locked, owned)
        if s.note ~= nil then
            UI.text(s.note, cx, top + 232, { size = psize, capline = true, align = "center", color = { 255, 190, 120, 1 } })
        end
        UI.text(keys, cx, top + 200, { size = psize, capline = true,
            align = "center", color = C.HUD_SOFT })
    end

    -- plain overlay panel, only when the kit HUD is off
    function V.draw_showroom()
        local s = V.show
        if s == nil or (V.kit_hud_on and not V.hud_failed and V.UI ~= nil) then
            return
        end
        if s.shop ~= nil then
            V.draw_shop_plain(s.shop)
            return
        end
        local model = s.models[s.idx]
        local offer = s.offers[model]
        local vw, vh = vise.ui.viewport_size()
        if vw <= 0 then
            vw, vh = 1920, 1080
        end
        if s.phase == "catalogue" then
            local rows, first, last = catalogue_window(s)
            local x0, y0, w = 36, 36, math.min(650, vw - 72)
            vise.ui.draw_rect(x0, y0, w, 340, 0.03, 0.04, 0.055, 0.94, 8)
            vise.ui.draw_text(x0 + 16, y0 + 12, "GARAGE DE POLICE  /  " .. s.groups[s.group].name, 1, 1, 1, 1)
            for i = first, last do
                local m = s.models[rows[i]]
                local o = s.offers[m]
                local state = availability(m, o)
                local row_y = y0 + 44 + (i - first) * 30
                if i == s.cursor then vise.ui.draw_rect(x0 + 9, row_y - 4, w - 18, 27, 0.18, 0.35, 0.60, 1, 4) end
                vise.ui.draw_text(x0 + 16, row_y, o.name .. "  /  " .. state, 0.95, 0.96, 0.98, 1)
            end
            local variants, i = variants_of(offer), s.variants[model]
            vise.ui.draw_text(x0 + 16, y0 + 232, string.format("%s (%d / %d)", variants[i].name, i, #variants), 0.85, 0.91, 1, 1)
            vise.ui.draw_text(x0 + 16, y0 + 262, "LB/RB ou fleches : categories   /   Haut/bas : liste", 0.8, 0.85, 0.9, 1)
            vise.ui.draw_text(x0 + 16, y0 + 292, "A/Entree : afficher   X/Espace : livree   B/Retour : quitter", 1, 1, 1, 1)
            if s.note ~= nil then vise.ui.draw_text(x0 + 16, y0 + 316, s.note, 1, 0.8, 0.5, 1) end
            return
        end
        local x0, y0 = math.floor((vw - 600) / 2), vh - 170
        local label, locked = availability(model, offer)
        vise.ui.draw_rect(x0, y0, 600, 110, 0.03, 0.04, 0.055, 0.82, 10)
        vise.ui.draw_text(x0 + 20, y0 + 14, offer.name .. "  /  " .. s.variant.name .. "  /  " .. label, 0.95, 0.957, 0.969, 1)
        if s.note ~= nil then vise.ui.draw_text(x0 + 20, y0 + 42, s.note, 1, 0.8, 0.5, 1) end
        vise.ui.draw_text(x0 + 20, y0 + 70, preview_keys(s, offer, locked, V.owned_models[model] == true), 0.79, 0.81, 0.83, 1)
    end
end
