-- Leonida First Responder: the locker room at the station (2026-12-11). On duty the
-- station prompt reads LOCKER ROOM and opens the game's list menu: buy gear
-- with duty pay (earned with every XP the mod hands out, see add_xp), or go
-- off duty. Weapons come from the weapon store: bought once, kept, and the picked
-- loadout is handed out every shift (2026-12-18). The
-- native plugin (lib/leonida_responder/technique/native.luau) gives them, Luau cannot.
-- Part of leonida_responder.luau; the main script calls the returned function once
-- with the helpers it needs.

local store = require("leonida_responder/technique/store")

return function(M: any)
    local C: any, V: any = M.C, M.V
    local GameUI = M.GameUI
    local log, hint, call, pos, valid = M.log, M.hint, M.call, M.pos, M.valid
    local driver_of, dist_between, vehicle_of = M.driver_of, M.dist_between, M.vehicle_of

    C.PAY_START = 750 -- duty pay on a fresh save
    C.PAY_PER_XP = 1.5 -- dollars for each XP earned
    C.CAR_SPAWN_BACK_M = 7 -- a new patrol car is put this far behind the player
    C.CAR_MARK_S = 120 -- the marker on your patrol car stays this long

    V.pay = store.get("duty_pay")
    if type(V.pay) ~= "number" then
        V.pay = C.PAY_START
    end

    -- earned or lost with XP (called by add_xp); returns the dollars
    function V.earn(xp_amount: number): number
        local cash = if xp_amount > 0 then math.floor(xp_amount * C.PAY_PER_XP + 0.5) else xp_amount
        V.pay = math.max(0, V.pay + cash)
        store.set("duty_pay", V.pay)
        return cash
    end

    local function charge(price: number, what: string): boolean
        if V.pay < price then
            hint("VESTIAIRE", string.format("%s coute $%d, vous avez $%d. Gagnez plus en patrouille.", what, price, V.pay), 5)
            return false
        end
        V.pay -= price
        store.set("duty_pay", V.pay)
        log(string.format("locker: bought %s for $%d, $%d left", what, price, V.pay))
        return true
    end

    -- Armour is vital 1. Its maximum stays 0 until the ped has an armour profile (learned from Kerosene, MIT).
    -- Called by hash: VISE has wrong names for these. User approved 2026-12-17; an error switches armour off.
    C.BOOSTS = { 0x11B52F05, 0x3ADCAB33 } -- Adrenaline, Painkillers
    C.ITEM_GAP_S = 1.0 -- the plugin has one command slot
    -- The Rust plugin (leonida_rs, "locker" in lp.rs.pong) makes the native calls of this module; without it
    -- nothing is charged. Money, menus, the choice of car and the weapon hand-out stay here (leonida_native reads VISE
    -- storage). Answers are queued and handled on the tick (natives only there).
    local rs_ready, rs_last = false, 0
    local rs_jobs: { [number]: any } = {} -- job id -> what to do with the answer
    local rs_answers: { () -> () } = {}
    local rs_pumped: boolean? = nil

    local function rs_send(what: string, text: string)
        vise.events.emit("lp.rs.locker." .. what, text)
    end
    local function rs_job(job: any): number
        rs_last += 1
        rs_jobs[rs_last] = job
        return rs_last
    end
    local function rs_answer(text: any, handle: (any, string) -> ())
        local id, rest = string.match(tostring(text), "^(%d+) (.*)$")
        local job = rs_jobs[tonumber(id) or 0]
        if job ~= nil then
            rs_jobs[tonumber(id) or 0] = nil
            table.insert(rs_answers, function()
                handle(job, rest :: string)
            end)
        end
    end
    vise.events.on("lp.rs.pong", function(ready: any)
        if not rs_ready and string.find(tostring(ready), "%f[%w_]locker%f[^%w_]") then
            rs_ready = true
            vise.events.emit("lp.rs.locker.reset")
            log("locker: rust plugin ready")
        end
    end)
    vise.events.on("lp.rs.locker.armour", function(text: any)
        local max = tonumber(text) or 0
        table.insert(rs_answers, function()
            hint("VESTIAIRE", if max > 0 then string.format("Gilet pare-balles : %.0f.", max) else "Pas encore de gilet pare-balles.", 6)
        end)
    end)
    vise.events.on("lp.rs.locker.pumped", function(text: any)
        rs_pumped = tostring(text) == "1"
        V.fuel_timer = 0 -- use the answer on the next tick
    end)

    local function armour(me: string)
        rs_send("kit", "0 " .. V.hex(me) .. " 1 0 -")
    end
    V.give_armour = armour
    -- The game's own Body Armor (Black) for Jason / Lucia (Kerosene wardrobe catalog). The VISE wardrobe add was
    -- refused, so the plugin gives it like any item (stays in the save, user agreed 2026-12-17).
    C.VEST_ITEM = { m = 0x63EEBFA8, f = 0xAA9DECEF }
    local function queue_item(item: number)
        if V.item_queue == nil then
            V.item_queue, V.item_wait = {}, 0
        end
        table.insert(V.item_queue, item)
    end
    local function give_vest(me: string)
        local ok_sex, male = call("PED::IS_PED_MALE", "h->b", me)
        local item = if ok_sex and male == false then C.VEST_ITEM.f else C.VEST_ITEM.m
        queue_item(item)
        V.vest_item, V.vest_want = item, true -- worn at once (lib/leonida_responder/carriere/uniform.luau)
    end

    -- A NOOSE appearance is copied from a live officer. Applying story inventory clothing or consumables
    -- on top of it can make the game rebuild the appearance with missing body parts. Use the same
    -- vitals and ammo natives as the duty kit, leaving the tactical outfit's inventory untouched.
    local function swat_heal(me: string)
        local ok, max_hp = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", me)
        if ok and type(max_hp) == "number" and max_hp > 0 then
            call("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", me, max_hp,
                "0x0000000000000000", "0x0000000000000000", false, false)
        end
    end

    local function swat_refill_ammo(me: string)
        for id, weapon in C.NATIVE_WEAPONS or {} do
            if V.native_has ~= nil and V.native_has(me, id) then
                local ok, kind = call("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", me, weapon.key)
                if ok and type(kind) == "number" and kind ~= 0 then
                    call("WEAPON::SET_PED_AMMO_BY_TYPE", "h,u32,i32,u32->", me, kind, weapon.ammo, 0)
                end
            end
        end
        call("WEAPON::_REFILL_AMMO_IN_CURRENT_PED_WEAPON", "h->b", me)
    end

    -- "health 150/200, armour 0", so a purchase shows what it did
    local function status(me: string): string
        local _, hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", me)
        local _, max_hp = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", me)
        return string.format("sante %s/%s", tostring(hp), tostring(max_hp))
    end

    -- ---------------------------------------------------------------------
    -- Patrol car: the nearest empty police car around the station gets a
    -- marker and is unlocked; with none in sight a new one is put behind the
    -- player (VISE::_CREATE_VEHICLE "u64,v3,f32->i32", VISE 0.4.0 cookbook;
    -- experimental in this mod).
    -- ---------------------------------------------------------------------
    V.car_order = nil -- { phase, model, waited, x, y, z, h }
    V.car_mark = nil -- { blip, veh, t }

    local function police_model(): string?
        if V.fav_model ~= nil and V.police_models[V.fav_model] ~= nil then
            return V.fav_model
        end
        return C.PATROL_CARS[1] -- not V.police_models: it also learns riot vans
    end

    local function mark_car(me: string, veh: string)
        local x, y, z = pos(veh)
        if x == nil then
            return
        end
        call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", veh, 1)
        if V.car_mark ~= nil then
            GameUI.remove_blip(V.car_mark.blip)
        end
        local id = GameUI.blip({ coords = { x = x, y = y, z = z }, style = C.BLIP_STYLE_WAYPOINT, color = C.COLOR_WHITE, icon = "my_car" })
        V.car_mark = { blip = id, veh = veh, t = 0 }
        hint("VESTIAIRE", string.format("Votre vehicule de patrouille est garee a %s, marquee en blanc.",
            string.lower(V.fmt_dist(dist_between(me, veh)))), 6)
    end

    V.mark_car = mark_car
    V.charge = charge

    -- Garage: the patrol car you bought (or the nearest free one of a model you own,
    -- any parked patrol car has the police look; a spawned one has not) is put 8 m
    -- behind you, unlocked and marked. ENTITY::SET_ENTITY_COORDS_NO_OFFSET
    -- "h,v3,b,b,b,f32->" (verified signature), SET_ENTITY_HEADING "h,f32->" (degrees).
    local function brought(me: string, car: string)
        V.my_car = car
        V.shop_apply(car) -- the look you paid for in the shop
        log("garage: brought the patrol car")
        mark_car(me, car)
    end

    function V.bring_car(me: string)
        if not rs_ready then
            hint("GARAGE", "Plugin leonida_rs.asi indisponible. Relancez le jeu.", 6)
            return
        end
        local owned = false
        for _ in V.owned_models do
            owned = true
            break
        end
        if not owned then
            hint("GARAGE", "Vous ne possedez pas encore de vehicule de patrouille. Achetez-en un au magasin de vehicules de patrouille d'abord.", 6)
            return
        end
        local car: string? = V.my_car
        if car ~= nil and (not valid(car) or driver_of(car) ~= nil) then
            car = nil
        end
        if car == nil and V.shop_ready() then
            V.shop_route()
            hint("GARAGE", "Votre voiture n'est pas la. Recuperez-en une au magasin de vehicules de patrouille, les voitures que vous possedez y sont gratuites.", 7)
            return
        end
        if car == nil then
            local best_d = math.huge
            for _, veh in M.nearby_vehicles(me) do
                local ok, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
                if ok and type(m) == "string" and V.owned_models[m] and V.is_police_car(veh) and driver_of(veh) == nil then
                    local d = dist_between(me, veh)
                    if d < best_d then
                        car, best_d = veh, d
                    end
                end
            end
        end
        if car == nil then
            hint("GARAGE", "Aucune de vos vehicules de patrouille n'est a proximite. Rendez-vous au parking du commissariat.", 6)
            return
        end
        local id = rs_job({ me = me, car = car })
        rs_send("bring", string.format("%d %s %s", id, V.hex(car :: string), V.hex(me)))
    end
    vise.events.on("lp.rs.locker.brought", function(text: any)
        rs_answer(text, function(job, placed)
            if placed == "1" and valid(job.car) then
                brought(job.me, job.car)
            end
        end)
    end)

    local function find_parked_car(me: string): string?
        local best, best_d = nil, math.huge
        for _, veh in M.nearby_vehicles(me) do
            if V.is_police_car(veh) and driver_of(veh) == nil then
                local d = dist_between(me, veh)
                if d < best_d then
                    best, best_d = veh, d
                end
            end
        end
        return best
    end

    -- Repair: the nearest police car within C.REPAIR_M that nobody else drives.
    -- VEHICLE::SET_VEHICLE_FIXED "h->" (verified, vise-menu trainer). The player's last
    -- car comes first; it is always repaired (dents do not show in the health values).
    C.REPAIR_M = 60
    local function find_repair_car(me: string): string?
        local mine = vehicle_of(me)
        if mine ~= nil and V.is_police_car(mine) then
            return mine
        end
        -- the car the player drove last (PLAYER::GET_PLAYERS_LAST_VEHICLE, verified "->h"),
        -- else the lit or marked one; only then the nearest police car
        local ok_l, last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
        for _, veh in { if ok_l then last else nil, V.lights_veh, V.car_mark and V.car_mark.veh, V.engine_kept } do
            if type(veh) == "string" and valid(veh) and dist_between(me, veh) <= C.REPAIR_M then
                local drv = driver_of(veh)
                if drv == nil or drv == me or (V.ghost ~= nil and drv == V.ghost.ped)
                    or (V.partner ~= nil and drv == V.partner.ped) then
                    return veh
                end
            end
        end
        local best, best_d = nil, math.huge
        for _, veh in M.nearby_vehicles(me) do
            local drv = driver_of(veh)
            if V.is_police_car(veh) and (drv == nil or drv == me) then
                local d = dist_between(me, veh)
                if d < best_d and d <= C.REPAIR_M then
                    best, best_d = veh, d
                end
            end
        end
        return best
    end

    local function order_car(me: string): boolean
        local model = police_model()
        local x, y, z = pos(me)
        if model == nil or x == nil then
            hint("VESTIAIRE", "Aucun modele connu. Approchez-vous d'un vehicule de police.", 5)
            return false
        end
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", me)
        if not ok or type(fx) ~= "number" then
            fx, fy = 0, 1
        end
        -- the player faces the station door: behind them is the street side
        local cx = (x :: number) - fx * C.CAR_SPAWN_BACK_M
        local cy = (y :: number) - (fy :: number) * C.CAR_SPAWN_BACK_M
        call("STREAMING::REQUEST_MODEL", "u64->", model)
        V.car_order = { phase = "load", model = model, waited = 0, x = cx, y = cy, z = (z :: number) + 0.5,
            h = math.atan2(-fx, fy :: number) }
        log(string.format("locker: ordering patrol car %s at (%.1f, %.1f)", model, cx, cy))
        return true
    end

    -- every tick on duty
    -- ---------------------------------------------------------------------
    -- Refuel: the game's pump does not take police cars (seen 2026-12-11). At a gas
    -- station (V.places kind "gas" within C.FUEL_PLACE_M), the player on foot and the
    -- car they drove last (PLAYER::GET_PLAYERS_LAST_VEHICLE, verified) within
    -- C.FUEL_CAR_M gets a REFUEL prompt while standing at a pump (the game's own prompt). Filling = VEHICLE::_SET_MIN_PETROL_LEVEL_FRACTION (verified as _SET_MIN_FUEL_LEVEL,
    -- "h,f32->"; raising the minimum raises the level) to 1,
    -- a moment later back to 0 so the tank empties again as usual.
    -- ---------------------------------------------------------------------
    C.FUEL_PRICE = 25
    C.FUEL_PLACE_M = 45
    C.FUEL_CAR_M = 7
    V.fuel_prompt = nil :: any
    V.fuel_car = nil :: string?
    V.fuel_timer = 0.0
    V.want_refuel = nil :: string?

    local function near_gas(me: string): boolean
        -- at the station refuelling is a locker item, not a prompt on the car (user 2026-12-13)
        local x, y = pos(me)
        if x == nil or V.places == nil then
            return false
        end
        for _, pl in V.places do
            if pl[5] == "gas" and ((pl[2] - (x :: number)) ^ 2 + (pl[3] - (y :: number)) ^ 2) <= C.FUEL_PLACE_M ^ 2 then
                return true
            end
        end
        return false
    end

    -- pump bodies from the research library (OBJECT::DOES_OBJECT_OF_TYPE_EXIST_AT_COORDS, verified)

    -- nil = the plugin was asked and has not answered yet
    local function at_pump(me: string): boolean?
        if not rs_ready then
            return false
        end
        local answer = rs_pumped
        rs_pumped = nil
        if answer == nil then
            rs_send("pump", V.hex(me))
        end
        return answer
    end

    local function drop_fuel_prompt()
        if V.fuel_prompt ~= nil then
            pcall(function()
                V.fuel_prompt:remove()
            end)
        end
        V.fuel_prompt, V.fuel_car = nil, nil
    end
    V.drop_fuel_prompt = drop_fuel_prompt

    local function fill_tank(veh: string)
        rs_send("fuel", V.hex(veh))
    end

    local function update_fuel(me: string, dt: number)
        if V.want_refuel ~= nil then
            local veh = V.want_refuel
            V.want_refuel = nil
            if valid(veh) and charge(C.FUEL_PRICE, "Fuel") then
                fill_tank(veh)
                log("fuel: patrol car filled up")
                hint("STATION-ESSENCE", string.format("Voiture de patrouille remplie. Il reste $%d.", V.pay), 4)
            end
        end
        V.fuel_timer -= dt
        if V.fuel_timer > 0 then
            return
        end
        V.fuel_timer = 0.5
        local car: string? = nil
        if vehicle_of(me) ~= nil then
            rs_pumped = nil -- an answer from before getting in
        else
            local ok, last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
            if ok and type(last) == "string" and valid(last) and V.is_police_car(last)
                and dist_between(me, last) <= C.FUEL_CAR_M and near_gas(me) then
                local there = at_pump(me)
                if there == nil then
                    return -- the prompt stays as it is until the answer
                end
                if there then
                    car = last
                end
            else
                rs_pumped = nil -- an answer from somewhere else
            end
        end
        if car == V.fuel_car and (car == nil or (V.fuel_prompt ~= nil and V.fuel_prompt:exists())) then
            return
        end
        drop_fuel_prompt()
        if car == nil then
            return
        end
        local target: string = car
        local text = string.format("RAVITAILLER $%d", C.FUEL_PRICE)
        local function refuel()
            V.want_refuel = target
        end
        local pr, err = GameUI.prompt_on(target, text, { x = 0, y = 0, z = 1 }, refuel)
        if pr == nil then
            log("fuel prompt: " .. tostring(err))
        end
        V.fuel_prompt, V.fuel_car = pr, target
    end

    local update_loadout: (string, number) -> ()

    function V.update_locker(me: string, dt: number)
        while #rs_answers > 0 do
            (table.remove(rs_answers, 1) :: () -> ())()
        end
        if V.duty_mode == "swat" then
            V.item_queue, V.vest_want, V.vest_item = nil, false, nil
        end
        if V.item_queue ~= nil and V.native_item ~= nil then
            V.item_wait -= dt
            if V.item_wait <= 0 then
                local item = table.remove(V.item_queue, 1)
                V.native_item(me, item, if table.find(C.BOOSTS, item) then 1 else nil)
                V.item_wait = C.ITEM_GAP_S
                if #V.item_queue == 0 then
                    V.item_queue = nil
                end
            end
        end
        if V.store_pick ~= nil then
            local i = V.store_pick
            V.store_pick = nil
            V.armory_pick(i)
        end
        update_loadout(me, dt)
        update_fuel(me, dt)
        local mk = V.car_mark
        if mk ~= nil then
            mk.t += dt
            if mk.t > C.CAR_MARK_S or not valid(mk.veh) or vehicle_of(me) == mk.veh then
                GameUI.remove_blip(mk.blip)
                V.car_mark = nil
            end
        end
        local o = V.car_order
        if o == nil then
            return
        end
        o.waited += dt
        if o.phase == "made" then
            if o.waited > 3 then
                call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", o.model)
                V.car_order = nil
            end
            return
        end
        local ok_l, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", o.model)
        if not ok_l or loaded ~= true then
            if o.waited > 5 then
                log("locker: patrol car model did not load")
                hint("VESTIAIRE", "Le parc automobile n'a pas de voiture pour le moment. Votre argent a ete rembourse.", 5)
                V.pay += C.LOCKER_CAR_PRICE
                store.set("duty_pay", V.pay)
                call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", o.model)
                V.car_order = nil
            end
            return
        end
        local ok, taken = pcall(vise.native.call, "VISE::_CREATE_VEHICLE", "u64,v3,f32->i32",
            o.model, o.x, o.y, o.z, o.h)
        if ok and taken == 0 then
            return -- the queue is busy: again next tick
        end
        if ok and taken == 1 then
            o.phase, o.waited = "made", 0
            log("locker: patrol car created")
            hint("VESTIAIRE", "Une vehicule de patrouille a ete amenee derriere vous.", 5)
            return
        end
        log("locker: no patrol car: " .. (if ok then "the game refused the request" else tostring(taken)))
        hint("VESTIAIRE", "Le parc automobile n'a pas de voiture pour le moment. Votre argent a ete rembourse.", 5)
        V.pay += C.LOCKER_CAR_PRICE
        store.set("duty_pay", V.pay)
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", o.model)
        V.car_order = nil
    end

    -- ---------------------------------------------------------------------
    -- The menu
    -- ---------------------------------------------------------------------
    C.LOCKER_CAR_PRICE = 300
    C.LOCKER = {
        { id = "armour", text = "Gilet pare-balles", price = 150, info = "Vous donne une armure corporelle." },
        { id = "heal", text = "Trousse de premiers secours", price = 75, info = "Pleine sante, adrenaline et analgesiques." },
        { id = "ammo", text = "Munitions pour votre arme", price = 50, info = "Recharge l'arme dans votre main." },
        { id = "full", text = "Reapprovisionnement complet", price = 225, info = "Protection, soins et munitions." },
        { id = "uniform", text = "Magasin d'uniformes", closes = true, info = "Assemblez votre uniforme, piece par piece." },
        { id = "weapons", text = "Armurerie", closes = true, info = "Achetez des armes et choisissez votre equipement de service." },
        { id = "repair", text = "Reparer le vehicule", price = 100, info = "Repare et lave votre vehicule de patrouille a l'exterieur." },
        { id = "refuel", text = "Faire le plein", price = C.FUEL_PRICE, info = "Remplit le reservoir de votre vehicule de patrouille a l'exterieur." },
        { id = "garage", text = "Rappeler mon vehicule", closes = true, info = "Place votre vehicule de patrouille derriere vous." },
        { id = "showroom", text = "Garage de police", closes = true, info = "Affiche l'itineraire vers le garage." },
        { id = "controls", text = "Controles", closes = true, info = "Liste des touches." },
        { id = "off", text = "Terminer le service", closes = true, info = "Termine votre service et affiche le rapport de service." },
    }


    function V.locker_rows(): { any }
        if V.duty_mode ~= "swat" then return C.LOCKER end
        local rows = table.clone(C.LOCKER)
        local descriptions = {
            armour = "Recharge la protection de la tenue NOOSE.",
            heal = "Restaure votre sante sur place.",
            ammo = "Recharge les armes de service et leurs reserves.",
            full = "Recharge la protection, la sante et les munitions.",
            uniform = "Choisissez une tenue NOOSE ou reequipez votre tenue.",
        }
        for i, row in rows do
            if descriptions[row.id] ~= nil then
                rows[i] = table.clone(row)
                rows[i].info = descriptions[row.id]
            end
        end
        return rows
    end

    -- ---------------------------------------------------------------------
    -- Weapon store: every weapon is bought once and kept (storage "armory": owned[id], carry[slot] = id). The picked
    -- loadout is handed out every shift; one sidearm, taser, long gun and melee weapon.
    -- ---------------------------------------------------------------------
    C.ARMORY = { -- order = card order of the design (sidearm, taser, long guns, melee); id = picture name
        { id = "pistol", text = "Klose K17", slot = "side", rank = 1, price = 100, info = "Pistolet de service standard." },
        { id = "taser", text = "Coil Shocker", slot = "taser", rank = 1, price = 75, info = "Taser. Arrete les gens sans les tuer." },
        { id = "shotgun", text = "Girardi AZ1200", slot = "long", rank = 3, price = 300, info = "Fusil de patrouille a pompe." },
        { id = "smg", text = "Vom Feuer VF5", slot = "long", rank = 5, price = 500, info = "Mitraillette pour les appels rapproches." },
        { id = "rifle", text = "Duke 556", slot = "long", rank = 8, price = 1250, info = "Fusil pour les pires jours." },
        { id = "baton", text = "Baton", slot = "melee", rank = 1, price = 25, info = "Melee. Remplace le couteau." },
        { id = "knife", text = "Couteau de combat", slot = "melee", rank = 2, price = 50, info = "Melee. Remplace le baton." },
    }

    -- Keep the rifle image and its card position, but expose a genuine, free SWAT kit.
    -- The regular armory and its saved purchases remain independent of the SWAT issue.
    function V.armory_rows(): { any }
        if V.duty_mode ~= "swat" then return C.ARMORY end
        local rows = table.clone(C.ARMORY)
        for i, weapon in rows do
            if weapon.id == "rifle" then
                rows[i] = { id = "rifle", text = "Kit SWAT NOOSE", slot = "long", rank = 1, price = 0,
                    swat_kit = true, info = "Duke 556 tactique (viseur, lampe, canon court, crosse legere) et pistolet. Kit gratuit." }
            elseif weapon.id == "pistol" then
                rows[i] = { id = "pistol", text = weapon.text, slot = weapon.slot, rank = 1, price = 0,
                    info = "Pistolet compris dans le kit SWAT NOOSE." }
            end
        end
        return rows
    end
    C.LOADOUT_SETTLE_S = 2.0 -- quiet time after a pick or a body switch
    C.LOADOUT_CLEAR_S = 1.0 -- between taking the old weapons and giving the new ones

    local saved = store.get("armory")
    V.armory = if type(saved) == "table" then saved else {}
    V.armory.owned = V.armory.owned or {}
    V.armory.carry = V.armory.carry or {}

    V.loadout_gen = 0 -- a newer loadout (or going off duty) stops the older hand-out
    V.loadout_wait = nil :: number? -- seconds of quiet left; nil = nothing to hand out
    V.loadout_cleared = false

    function V.request_loadout()
        if V.native_cancel_swat ~= nil then V.native_cancel_swat() end
        V.loadout_gen += 1
        V.loadout_wait, V.loadout_cleared = C.LOADOUT_SETTLE_S, false
    end

    local function drop_loadout()
        if V.native_cancel_swat ~= nil then V.native_cancel_swat() end
        V.loadout_gen += 1
        V.loadout_wait = nil
    end

    -- the pistol comes after the long gun so it ends up in hand; the taser last and only into a free place, so no
    -- gun is thrown out
    local function hand_out(me: string)
        local guns: { string } = {}
        if V.duty_mode == "swat" then
            guns = { "pistol", "rifle" }
            if V.armory.carry.taser then table.insert(guns, V.armory.carry.taser) end
            if V.armory.carry.melee then table.insert(guns, V.armory.carry.melee) end
        else
            for _, slot in { "melee", "long", "side", "taser" } do
                table.insert(guns, V.armory.carry[slot]) -- an empty slot inserts nothing
            end
        end
        if #guns == 0 then
            return
        end
        local gen = V.loadout_gen
        log("weapon store: loadout " .. table.concat(guns, " "))
        local function step(i: number)
            if gen ~= V.loadout_gen then
                return
            end
            if i > #guns then
                local got: { string } = {}
                for _, id in guns do
                    table.insert(got, id .. "=" .. tostring(V.native_has(me, id)))
                end
                log("weapon store: on the player now: " .. table.concat(got, " "))
                if V.duty_mode == "swat" and V.native_has(me, "rifle") then
                    V.native_arm(me, "rifle")
                    V.native_swat_kit(me)
                elseif V.armory.carry.side ~= nil then
                    V.native_arm(me, V.armory.carry.side)
                end
                return
            end
            local function next_gun()
                step(i + 1)
            end
            if not V.native_give(me, guns[i], { on_done = next_gun, fit = if guns[i] == "taser" then "keep" else nil }) then
                next_gun()
            end
        end
        step(1)
    end

    -- every tick on duty. Waits for the officer switch and for the plugin's other work (one command slot):
    -- weapons given earlier would land on the original, which is then hidden.
    function update_loadout(me: string, dt: number)
        if V.loadout_wait == nil then
            return
        end
        if V.post_morph_timer >= 0 or V.return_ped ~= nil or V.item_queue ~= nil or V.vest_want
            or V.dress ~= nil or V.head_job ~= nil or V.fetch ~= nil or V.closeup_live
            or (V.panel ~= nil and (V.panel.id == "store" or V.panel.id == "modify")) then
            V.loadout_wait = math.max(V.loadout_wait, C.LOADOUT_SETTLE_S)
            return
        end
        -- Wait for any weapon preview already sent to the game. A late preview give
        -- can otherwise replace the rifle even after the kit has been issued.
        for _, job in V.native_jobs or {} do
            if job.ped == me then
                V.loadout_wait = math.max(V.loadout_wait, C.LOADOUT_SETTLE_S)
                return
            end
        end
        V.loadout_wait -= dt
        if V.loadout_wait > 0 then
            return
        end
        if not V.loadout_cleared then
            V.loadout_cleared = true
            V.loadout_wait = C.LOADOUT_CLEAR_S
            if C.CLEAR_ON_DUTY ~= false then
                V.clear_weapons(me, "loadout")
            end
            return
        end
        V.loadout_wait = nil
        if V.native_give ~= nil then
            hand_out(me)
        end
    end

    function V.loadout_lock(l: any, rank: number): string?
        if V.duty_mode == "swat" and (l.id == "rifle" or l.id == "pistol") then return nil end
        if l.swat_only and V.duty_mode ~= "swat" then
            return "Service SWAT"
        end
        return if rank < l.rank then C.RANKS[l.rank].name else nil
    end

    -- Going off duty: the duty weapons are taken away. _REMOVE_ALL_PED_WEAPONS_OF_CATEGORY (verified h,i32,u32->)
    -- with the carry classes 1 to 3 (1.0.2.1 has no REMOVE_ALL_PED_WEAPONS). Switch: C.CONFISCATE ~= false.
    function V.confiscate_weapons(me: string)
        drop_loadout()
        if C.CONFISCATE == false then
            return
        end
        V.clear_weapons(me, "off duty")
    end

    -- Start of a shift: Jason's own weapons are cleared (user wish 2026-12-13), then the duty kit is issued.
    -- Carry classes 1 to 5 (1 to 3 verified; 4 and 5 for throwables / gadgets are a try, an unknown class just
    -- answers false), then _REMOVE_ALL_PED_AMMO (verified h->). Switch: C.CLEAR_ON_DUTY ~= false.
    function V.clear_weapons(me: string, why: string)
        if rs_ready then
            rs_send("clear", V.hex(me) .. " " .. why)
            log(why .. ": weapon clear requested (rust plugin)")
            return
        end
        -- During startup the native worker may not have answered the ping yet.
        local results = {}
        for cat = 1, 5 do
            local ok = call("WEAPON::_REMOVE_ALL_PED_WEAPONS_OF_CATEGORY", "h,i32,u32->", me, cat, 0)
            table.insert(results, tostring(ok))
        end
        local ok_ammo = call("WEAPON::_REMOVE_ALL_PED_AMMO", "h->", me)
        log(why .. ": weapons cleared (classes 1-5: " .. table.concat(results, ", ") .. "; ammo " .. tostring(ok_ammo) .. ")")
    end

    local function rank_index(): number
        local points = M.get_xp()
        local idx = 1
        for i, r in C.RANKS do
            if points >= r.xp then
                idx = i
            end
        end
        return idx
    end

    function V.open_store(me: string)
        if V.talk_open or GameUI.is_menu_open() then
            return
        end
        local have = rank_index()
        if V.open_panel ~= nil and V.open_panel("store", have) then
            return
        end
        local rows: { any } = {}
        for _, w in V.armory_rows() do
            local label = w.text .. "  " .. V.armory_state(w)
            table.insert(rows, if V.loadout_lock(w, have) == nil then label
                else { text = label .. "  [" .. C.RANKS[w.rank].name .. "]", enabled = false })
        end
        local ok, err = GameUI.menu(rows, {
            on_select = function(index: number)
                V.talk_open = false
                V.store_pick = index
            end,
            on_cancel = function()
                V.talk_open = false
            end,
        })
        if ok then
            V.talk_open = true
            hint("ARMURERIE", string.format("Indemnite de droits : $%d. Rang : %s", V.pay, C.RANKS[have].name), 4)
        else
            log("weapon store menu: " .. tostring(err))
        end
    end

    -- the right-hand column of a weapon row
    function V.armory_state(w: any): string
        if V.duty_mode == "swat" and (w.id == "rifle" or w.id == "pistol") then return "DOTATION SWAT" end
        if not V.armory.owned[w.id] then
            return V.money(w.price)
        end
        return if V.armory.carry[w.slot] == w.id then "EQUIPPED" else "OWNED"
    end

    -- buy (once), else put the weapon into the loadout or take it out
    function V.armory_pick(index: number)
        local w = V.armory_rows()[index]
        if w == nil then
            return
        end
        if V.duty_mode == "swat" and (w.id == "rifle" or w.id == "pistol") then
            V.request_loadout()
            hint("ARMURERIE", "Kit SWAT NOOSE selectionne. Distribution et montage des accessoires en cours.", 5)
            return
        end
        local a = V.armory
        if not a.owned[w.id] then
            if rank_index() < w.rank then
                hint("ARMURERIE", "Il te faut le rang " .. C.RANKS[w.rank].name .. " pour cette arme.", 5)
                return
            end
            if not charge(w.price, w.text) then
                return
            end
            a.owned[w.id] = true
            a.carry[w.slot] = w.id
        elseif a.carry[w.slot] == w.id then
            a.carry[w.slot] = nil
        else
            a.carry[w.slot] = w.id
        end
        store.set("armory", a)
        if V.panel ~= nil and V.panel.id == "store" then
            V.closeup_dirty = true -- handing out now would take the shown weapon out of the hand
        else
            V.request_loadout()
        end
        hint("ARMURERIE", w.text .. (if a.carry[w.slot] == w.id then " est dans votre chargement de service." else " reste dans le casier."), 5)
    end

    function V.open_locker(me: string)
        if V.talk_open or GameUI.is_menu_open() then
            return
        end
        if V.open_panel ~= nil and V.open_panel("locker", 0) then
            return
        end
        local rows: { any } = {}
        for _, item in V.locker_rows() do
            local label = if item.price ~= nil then string.format("%s ($%d)", item.text, item.price) else item.text
            table.insert(rows, if item.disabled then { text = label, enabled = false } else label)
        end
        local ok, err = GameUI.menu(rows, {
            on_select = function(index: number)
                V.talk_open = false
                V.locker_pick = index
            end,
            on_cancel = function()
                V.talk_open = false
            end,
        })
        if ok then
            V.talk_open = true
            hint("VESTIAIRE", string.format("Paiement des droits : $%d", V.pay), 4)
        else
            log("locker menu: " .. tostring(err))
        end
    end

    -- runs on the tick after a pick
    function V.locker_buy(me: string, index: number)
        if not rs_ready then
            hint("VESTIAIRE", "Plugin leonida_rs.asi indisponible. Relancez le jeu.", 6)
            return -- before anything is charged
        end
        local item = C.LOCKER[index]
        if item == nil or item.disabled then
            return
        end
        if item.id == "off" then
            M.go_off_duty()
            return
        end
        if item.id == "uniform" then
            if not (V.open_panel ~= nil and V.open_panel("shop", 0)) then
                V.change_piece(me, C.SHOP[1], 1) -- no panels: just the next whole uniform
            end
            return
        end
        if item.id == "weapons" then
            V.open_store(me)
            return
        end
        if item.id == "controls" then
            V.controls_want = true
            return
        end
        if item.id == "showroom" then
            V.shop_route()
            return
        end
        if item.id == "garage" then
            V.bring_car(me)
            return
        end
        if item.id == "car" then
            if V.car_order ~= nil then
                hint("VESTIAIRE", "Votre voiture est en route.", 4)
                return
            end
            local parked = find_parked_car(me)
            if parked ~= nil then
                if charge(item.price, item.text) then
                    mark_car(me, parked)
                end
                return
            end
            if charge(item.price, item.text) and not order_car(me) then
                V.pay += item.price -- nothing could be ordered: money back
                store.set("duty_pay", V.pay)
            end
            return
        end
        if item.id == "refuel" then
            local veh = find_repair_car(me)
            if veh == nil then
                hint("VESTIAIRE", "Pas de vehicule de patrouille pres d'ici. Garez-le d'abord pres du commissariat.", 5)
                return
            end
            if charge(item.price, item.text) then
                fill_tank(veh)
                log("fuel: patrol car filled up at the locker")
                hint("VESTIAIRE", string.format("Voiture de patrouille remplie. Il reste $%d.", V.pay), 5)
            end
            return
        end
        if item.id == "repair" then
            local veh = find_repair_car(me)
            if veh == nil then
                hint("VESTIAIRE", "Pas de vehicule de patrouille pres d'ici. Garez-le d'abord pres du commissariat.", 5)
                return
            end
            if charge(item.price, item.text) then
                rs_send("repair", V.hex(veh))
                hint("VESTIAIRE", string.format("Le parc automobile a repare votre vehicule de patrouille. Il reste $%d.", V.pay), 5)
            end
            return
        end
        if not charge(item.price, item.text) then
            return
        end
        local before = status(me)
        local with_armour = item.id == "armour" or item.id == "full"
        local with_heal = item.id == "heal" or item.id == "full"
        local with_ammo = item.id == "ammo" or item.id == "full"
        if V.duty_mode == "swat" then
            -- The Rust armour-only request is also used when starting a SWAT shift. Never grant the
            -- protagonist's wearable vest or reapply an outfit collection just to restock.
            if with_armour then armour(me) end
            if with_heal then swat_heal(me) end
            if with_ammo then swat_refill_ammo(me) end
            log("locker: SWAT " .. item.id .. ": before " .. before .. " | after " .. status(me))
            hint("VESTIAIRE", string.format("%s : reapprovisionnement SWAT. Il reste $%d.", item.text, V.pay), 6)
            return
        end
        if with_armour then
            give_vest(me)
        end
        if with_heal then
            for _, item in C.BOOSTS do
                queue_item(item)
            end
        end
        local function report(after: string)
            log("locker: " .. item.id .. ": before " .. before .. " | after " .. after)
            hint("VESTIAIRE", string.format("%s : %s. Il reste $%d.", item.text, after, V.pay), 6)
        end
        local carried: { string } = {}
        if with_ammo then
            for _, w in C.NATIVE_WEAPONS or {} do
                table.insert(carried, string.format("%08X:%d", w.key, w.ammo))
            end
        end
        local id = rs_job({ report = report })
        rs_send("kit", string.format("%d %s %d %d %s", id, V.hex(me), if with_armour then 1 else 0,
            if with_heal then 1 else 0, if #carried > 0 then table.concat(carried, ",") else "-"))
    end
    vise.events.on("lp.rs.locker.healed", function(text: any)
        rs_answer(text, function(job, health)
            job.report("sante " .. string.gsub(health, " ", "/", 1))
        end)
    end)
end
