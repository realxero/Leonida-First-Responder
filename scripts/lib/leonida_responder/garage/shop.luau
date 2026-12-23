-- Leonida First Responder: patrol car shop, the equipment side (design A of the mockup; rework 2026-12-12, untested in game).
-- Car shop (showroom module) -> A on a car you own (or right after buying one): take police parts off / put them back, change the paint.
-- Changes show on the car at once; X pays and keeps them, B puts everything back.
-- Parts are mod items (natives confirmed in game 2026-12-12): VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE h,u32-> /
-- _ADD_MOD_ITEM_TO_VEHICLE h,u32,b->. Paint = the item in slot PAINT1: none = black; other colours are the PAINT1 items
-- from the fixed paint and equipment data of 1.1.13.
-- Part of leonida_responder.luau; the main script calls the returned function once.

local store = require("leonida_responder/technique/store")

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid = M.log, M.hint, M.call, M.valid

    C.SHOP_PAINT_SLOT = 0xFDB508CB -- PAINT1
    C.SHOP_PART_PRICE = 50
    C.SHOP_PAINT_PRICE = 400
    -- view: camera place relative to the car (forward, right, up, metres)
    C.SHOP_ROWS = {
        { id = "full", name = "FULL POLICE LOOK", slots = {}, view = { 5.5, 5.0, 2.2 }, info = "Met toutes les pieces de police, dans la peinture d'origine." },
        { id = "bar", name = "ROOF LIGHT BAR", slots = { 0x3B15E7E2 }, view = { 5.5, 4.5, 2.8 }, info = "Les lumieres bleues sur le toit." },
        { id = "inside", name = "INSIDE LIGHTS", slots = { 0x216993EA }, view = { -6.5, 3.5, 1.7 }, info = "Les lumieres bleues derriere les fenetres." },
        { id = "livery", name = "POLICE LIVERY", slots = { 0x805D8F10, 0x8AC08784 }, view = { 1.5, 7.5, 1.5 }, info = "Gauche / droite : choisir la livree." },
        { id = "push", name = "PUSH BAR", slots = { 0x7057084C }, view = { 6.5, 3.0, 1.3 }, info = "La barre d'acier a l'avant." },
        { id = "cage", name = "PRISONER CAGE", slots = { 0xD628C6AD }, view = { -4.5, 5.5, 1.9 }, info = "La grille derriere les sieges." },
        { id = "paint", name = "PAINT", slots = {}, view = { 3.5, 7.0, 1.7 }, info = "Choisissez parmi 16 couleurs." },
    }
    -- what the Montagne patrol car carries: lets a part come back that was taken off before the shop knew it
    C.SHOP_PAINT_ORDER = {}
    for i, name in { "WHITE", "SILVER", "GREY", "BEIGE", "BROWN", "DARK RED", "RED", "ORANGE", "YELLOW", "GREEN", "DARK GREEN",
        "TEAL", "BLUE", "DARK BLUE", "PURPLE", "PINK" } do
        C.SHOP_PAINT_ORDER[name] = i
    end
    C.SHOP_SEED = {
        D879B1C4 = { [0x3B15E7E2] = 0xB7EC0DD7, [0x216993EA] = 0x7CE5ED10, [0x805D8F10] = 0xFEC0D8CA,
            [0x8AC08784] = 0x9D6D6B4C, [0x7057084C] = 0xEB30AAFB, [0xD628C6AD] = 0x009A9996, [0xFDB508CB] = 0x07446F7B },
    }

    -- Parts that differ on street cars of the same model: always use the one seen in game. The Montagne the kit was learned
    -- from carries another interior item (AE17F492) in the cage slot.
    -- Police livery of the other shop cars (Florinida Research Library: the factory police configuration with the same
    -- light bar). Coquette and Tempesta have none. Forced here, so a plain livery item read from the car does not win.
    C.SHOP_FIX = {
        D879B1C4 = { [0xD628C6AD] = 0x009A9996 },
        ["2349C98F"] = { [0x805D8F10] = 0x86CFFC62 }, -- Stanier
        ["9079F6FE"] = { [0x805D8F10] = 0x8D9FE77C }, -- Bison
        D376E60B = { [0x805D8F10] = 0xC42F5333 }, -- Landstalker
        ["5D528CAE"] = { [0x805D8F10] = 0x888559CA }, -- Buffalo
        ["9626C217"] = { [0x805D8F10] = 0x706CDACC }, -- Gauntlet
        ["3405B7E9"] = { [0xDDB76582] = 0x152CC695 }, -- Coquette ("Enforcer Coquette", factory configuration 1)
    }

    -- Every livery part of the model in the Florinida Research Library (names unknown; police ones first). The livery row
    -- steps through them.
    C.SHOP_LIVERY_SLOT = 0x805D8F10
    C.SHOP_LIVERIES = {
        D879B1C4 = "95751F71 66413F71 43D8DA44 71EB6445 6F1A2174 9F9301AD 3D690294 FEC0D8CA AB9C92FD 8E65DEB6 6314F401 B692B4DF 87E79DD1 02E0F0AD 85F2AB67 F8C22680 46EA1EE2 BB80D2F4 BCF7DFE4 E6D704FD E0B8B562 F2986DE8",
        ["3FEF4C16"] = "4E51BE6B 4AE8BDA5 7D06B144 162FF782 7F8BC244 28CEAB33 D5EA6F54 508943C6 5A205855",
        ["2349C98F"] = "86CFFC62 DEC09781 0A172919 92B1CE13 5D43F1B3 5EA3A9CD 4CA7E552 6F2526CE 6DFD4C93",
        ["9079F6FE"] = "8D9FE77C A4245F9D EFC390DD 2CC247ED 4384A639 C20D23F7 548E323B B2DAE042 719E7CF6 2AD7DEA3",
        D376E60B = "C42F5333 16451492 282835E9 2C2E888E",
        ["5D528CAE"] = "888559CA 2345C806 E94E2194 7EBE88D0 99B774CA 05945925 CF9815D3 E8B3EED0",
        ["9626C217"] = "706CDACC 5EBD43E5 35829E27",
    }

    -- The Coquette has no police livery anywhere (Library Livery-options.csv): its own sticker designs, in another slot
    C.SHOP_LIVERIES["3405B7E9"] = "152CC695 691671E7 F5EACF7E EEF40988 9BDAAC8F 5F3DB25C D70B8554 9CDEBAB9 65C1B399"
    C.SHOP_LIVERY_SLOTS = { ["3405B7E9"] = 0xDDB76582 } -- entry 1 is the factory "Enforcer Coquette" one
    local function liv_slot(model: string): number
        return C.SHOP_LIVERY_SLOTS[string.upper(string.sub(model, -8))] or C.SHOP_LIVERY_SLOT
    end
    local function row_of(model: string, row: any): any
        if row.id ~= "livery" then
            return row
        end
        local out = table.clone(row)
        out.slots = { liv_slot(model) }
        return out
    end

    -- saved: items per model ("shop_items"), paid look per model ("shop_looks"), colours found ("shop_paints")
    local function saved_table(key: string): any
        local t = store.get(key)
        return if type(t) == "table" then t else {}
    end
    local data = require("leonida_responder/garage/shopdata")
    V.shop_items, V.shop_looks, V.shop_paints = data.items, saved_table("shop_looks"), data.paints
    -- Older looks stored a model-wide OFF livery and paint even when the player
    -- had never changed those parts. Keep the original data for recovery and
    -- let the selected factory preset supply the correct department decals.
    if store.get("garage_livery_schema") ~= 2 then
        store.set("shop_looks_before_livery_fix", V.shop_looks)
        local corrected = {}
        for key, old in V.shop_looks do
            if type(old) == "table" then
                local off = {}
                for _, id in old.off or {} do if id ~= "livery" then table.insert(off, id) end end
                if #off > 0 then corrected[key] = { off = off } end
            end
        end
        V.shop_looks = corrected
        store.set("shop_looks", corrected)
        store.set("shop_state", {})
        store.set("garage_livery_schema", 2)
        log("shop: migrated old paint and livery overrides to factory presets")
    end
    V.shop_default_kits = require("leonida_responder/garage/kits")
    V.shop_kits = V.shop_default_kits

    local function hex(n: number): string
        return string.format("%08X", n)
    end
    local function short(model: string): string
        return string.upper(string.sub(model, -8))
    end

    local function add(car: string, item: number): boolean
        local ok, err = call("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32,b->", car, item, false)
        if not ok then
            log("shop: add " .. hex(item) .. " failed: " .. tostring(err))
        end
        return ok
    end
    local function remove(car: string, item: number): boolean
        local ok, err = call("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", car, item)
        if not ok then
            log("shop: remove " .. hex(item) .. " failed: " .. tostring(err))
        end
        return ok
    end

    local function item_in(car: string, slot: number): number?
        local ok, item = call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->u32", car, slot)
        return if ok and type(item) == "number" and item ~= 0 and item ~= 0xFFFFFFFF then item else nil
    end
    -- exactly this item in the slot (nil = empty)
    local function fit(car: string, slot: number, item: number?): boolean
        local now = item_in(car, slot)
        if now == item then
            return true
        end
        if now ~= nil then
            if not remove(car, now) then return false end
        end
        if item ~= nil then
            return add(car, item)
        end
        return true
    end
    -- "SLOT:ITEM" of a learned list
    local function parse(text: any): (number?, number?)
        if type(text) ~= "string" then
            return nil, nil
        end
        return tonumber(string.sub(text, 1, 8), 16), tonumber(string.sub(text, 10, 17), 16)
    end

    -- For the log when the lights of a car from the shop are switched on (2026-12-12: siren sounds, bar stays dark):
    -- what the game says about the parts that carry lights.
    function V.shop_light_log(car: string)
        if not V.shop_touched[car] then
            return
        end
        local out: { string } = {}
        for _, p in { { "bar", 0x3B15E7E2 }, { "sirens_interior", 0x89FF4ACF }, { "interior", 0x216993EA } } do
            local item = item_in(car, p[2])
            local inst = "-"
            if item ~= nil then
                local ok, on = call("VEHICLE::_IS_MOD_INSTALLED_ON_VEHICLE", "h,u32->b", car, item)
                inst = if ok then tostring(on) else "?"
            end
            table.insert(out, string.format("%s=%s installed %s", p[1], if item ~= nil then hex(item) else "none", inst))
        end
        log("shop: light parts: " .. table.concat(out, ", "))
    end

    -- what is fitted on this car: slot -> item
    function V.game_s(): number
        local ok, ms = call("MISC::GET_GAME_TIMER", "->i32")
        return if ok and type(ms) == "number" then ms / 1000 else 0
    end
    -- What the car carries in the slots the shop shows. Asked slot by slot: the game's full part list took one tick per
    -- part (~150, 20 s until a car stood in the showroom). The current item is also named for parts that list misses.
    local function read_car(car: string): { [number]: number }
        local has: { [number]: number } = {}
        has[C.SHOP_PAINT_SLOT] = item_in(car, C.SHOP_PAINT_SLOT)
        for _, row in C.SHOP_ROWS do
            for _, slot in row.slots do
                has[slot] = item_in(car, slot)
            end
        end
        return has
    end

    -- The 1.1.13 stock catalogue is deterministic. A live preset supplies the parts
    -- already fitted on an additional department variant; the stock data is the
    -- fallback for slots the game does not report.
    local function items_of(model: string, has: { [number]: number }): { [number]: number }
        local key = short(model)
        local known: { [number]: number } = {}
        for slot, item in C.SHOP_SEED[key] or {} do known[slot] = item end
        for _, text in V.shop_kits[key] or {} do
            local slot, item = parse(text)
            if slot ~= nil and item ~= nil and slot ~= C.SHOP_PAINT_SLOT then known[slot] = item end
        end
        for slot_hex, item_hex in V.shop_items[key] or {} do
            local slot, item = tonumber(slot_hex, 16), tonumber(item_hex, 16)
            if slot ~= nil and item ~= nil then known[slot] = item end
        end
        for slot, item in C.SHOP_FIX[key] or {} do known[slot] = item end
        for slot, item in has do
            if slot ~= liv_slot(model) and slot ~= C.SHOP_PAINT_SLOT and (C.SHOP_FIX[key] or {})[slot] == nil then known[slot] = item end
        end
        known[liv_slot(model)] = known[liv_slot(model)] or has[liv_slot(model)]
        known[C.SHOP_PAINT_SLOT] = known[C.SHOP_PAINT_SLOT] or has[C.SHOP_PAINT_SLOT]
        return known
    end

    local function liveries_of(model: string, factory: number?, current: number?): {number}
        local list = {}
        local function include(item: number?)
            if item ~= nil and not table.find(list, item) then table.insert(list, item) end
        end
        local listed = C.SHOP_LIVERIES[short(model)]
        local offer = if V.shop_offer ~= nil then V.shop_offer(model) else nil
        local extra = if offer ~= nil then offer.liveries else nil
        if listed ~= nil or extra ~= nil then include(factory) end
        for text in string.gmatch(listed or "", "%x+") do include(tonumber(text, 16)) end
        for _, item in extra or {} do include(item) end
        if #list > 0 then include(current) end
        return list
    end

    -- The game fits parts through a queue, and it never lists about 20 of them as installed although they are on the car
    -- (seen in game 2026-12-12: roof bar and push bar on the car, both "missing"). So a missing entry proves nothing: what
    -- we put on a car is remembered here, car -> { row id = on }. Storage "shop_state" (handles as hex) for script reloads.
    V.shop_state = {} :: { [string]: { [string]: boolean } }
    local state_read = false
    local function read_state() -- not at load time: V.unhex comes later in the main script
        if state_read then
            return
        end
        state_read = true
        for text, st in saved_table("shop_state") do
            local car = if type(text) == "string" then V.unhex(text) else nil
            if car ~= nil and type(st) == "table" and valid(car) then
                V.shop_state[car] = st
            end
        end
    end
    local function set_state(car: string, id: string, on: boolean)
        read_state()
        local st = V.shop_state[car] or {}
        V.shop_state[car] = st
        st[id] = on
    end
    local function save_state()
        local out: { [string]: any } = {}
        for car, st in V.shop_state do
            if valid(car) then
                out[V.hex(car)] = st
            else
                V.shop_state[car] = nil
            end
        end
        store.set("shop_state", out)
    end
    function V.reset_shop_state(car: string)
        read_state()
        V.shop_state[car] = nil
    end
    -- is this row's part on the car? Our own record first, else what the game lists
    local function row_on(car: string, row: any, has: { [number]: number }, known: { [number]: number }): boolean
        read_state()
        local st = V.shop_state[car]
        if st ~= nil and st[row.id] ~= nil then
            return st[row.id]
        end
        for _, slot in row.slots do
            if has[slot] ~= nil and has[slot] == known[slot] then
                return true
            end
        end
        return false
    end
    -- Once (2026-12-12): versions before this one saved "bar off" for cars whose bar the game just did not list, and
    -- learned a list of parts to leave out that held the roof bar and the siren.
    if store.get("shop_fix") ~= 2 then
        store.set("shop_fix", 2)
        store.remove("shop_skip")
        for _, look in V.shop_looks do
            if type(look) == "table" then
                look.off = {}
            end
        end
        store.set("shop_looks", V.shop_looks)
    end
    V.shop_touched = {} :: { [string]: boolean } -- cars we spawned or changed: never learned from
    C.SHOP_DRESS_PER_TICK = 3 -- (2026-12-14: 5 and shorter waits tried, lights of the shop SUV dead afterwards, back to 3; was 2, 2026-12-13: loading took too long) every change rebuilds a piece of the car: spread them out (6 made a hitch, 2026-12-12)
    C.SHOP_PAINT_LAYERS = { [0xFDB508CB] = true, [0xC22B0BD3] = true, [0x1FD596CB] = true, [0xDD9E4400] = true, [0xACE68306] = true,
        [0x96853611] = true, [0x7F520968] = true, [0x5A3D8325] = true, [0x05271C29] = true }
    -- Backup, transport and showroom cars: no scan of the car (2026-12-14: reading its ~150 parts took
    -- ~770 ms per 20 parts in game), only the looks: bar, inside lights, livery, push bar, cage and the paint layers, in the
    -- order of the learned kit. Paint layers replace what is there; the others go into slots that are empty on an ordinary car.
    function V.shop_dress_fast(car: string, model: string): any?
        local key = short(model)
        -- service cars are built from the shipped list: a list learned in game can come from an odd car (17 parts
        -- differed for the Lowline, its light bar stayed dark)
        local kit = V.shop_default_kits[key] or V.shop_kits[key]
        if type(kit) ~= "table" then
            return nil
        end
        local fix = C.SHOP_FIX[key] or {}
        local ops: { any } = {}
        -- the whole kit: with only the visible parts (bar, inside lights, livery ...) the blue lights of backup cars
        -- stayed dark although the game said "lights on" (2026-12-17)
        for _, text in kit do
            local slot, item = parse(text)
            if slot ~= nil and item ~= nil and fix[slot] == nil then
                table.insert(ops, { slot = slot, item = item, replace = true })
            end
        end
        for slot, item in fix do
            table.insert(ops, { slot = slot, item = item, replace = true })
        end
        return { car = car, ops = ops, at = 1, fast = true }
    end
    -- The service parts of the kit on top of a police recipe: its livery, paint, chassis and wear stay
    function V.shop_dress_service(car: string, model: string): any?
        local job = V.shop_dress_fast(car, model)
        if job == nil then return nil end
        local ops: { any } = {}
        for _, op in job.ops do
            if op.slot ~= C.SHOP_LIVERY_SLOT and not C.SHOP_PAINT_LAYERS[op.slot] and table.find(C.MODCMP_KEEP or {}, op.slot) == nil then
                table.insert(ops, op)
            end
        end
        job.ops = ops
        return job
    end

    -- The Rust plugin (leonida_rs, "shop" in lp.rs.pong) makes the part calls once it has answered: the rest of a job
    -- goes to it in one message, at the same rate per tick. Planning and checking the car stay here.
    local rs_ready, rs_last = false, 0
    local rs_open: { [number]: boolean } = {} -- job id -> not finished yet

    vise.events.on("lp.rs.pong", function(ready: any)
        if not rs_ready and string.find(tostring(ready), "%f[%w_]shop%f[^%w_]") then
            rs_ready = true
            vise.events.emit("lp.rs.shop.reset")
            log("shop: rust plugin ready")
        end
    end)
    vise.events.on("lp.rs.shop.done", function(id: any)
        rs_open[tonumber(id) or 0] = nil
    end)

    function V.shop_dress_cancel(job: any?)
        if job ~= nil and job.rs ~= nil and rs_open[job.rs] then
            rs_open[job.rs] = nil
            vise.events.emit("lp.rs.shop.cancel", tostring(job.rs))
        end
    end

    local function op_text(op: any): string
        if op.replace then
            return "f:" .. hex(op.slot) .. ":" .. hex(op.item)
        elseif op.slot ~= nil then
            return "a:" .. hex(op.item)
        end
        return (if op[1] then "a:" else "r:") .. hex(op[2])
    end

    -- true once the plugin is through job.ops (from job.at on)
    local function rs_run(job: any, per_tick: number): boolean
        if job.rs == nil then
            local out: { string } = {}
            for i = job.at, #job.ops do
                table.insert(out, op_text(job.ops[i]))
            end
            rs_last += 1
            job.rs, rs_open[rs_last] = rs_last, true
            vise.events.emit("lp.rs.shop.dress", string.format("%d %s %d %s", rs_last, V.hex(job.car), per_tick, table.concat(out, " ")))
            return false
        end
        if rs_open[job.rs] then
            return false
        end
        job.at = #job.ops + 1
        return true
    end

    function V.shop_dress_fast_step(job: any, n: number): boolean
        if job.rs ~= nil or (rs_ready and job.ops[job.at] ~= nil) then
            return rs_run(job, n)
        end
        -- If the plugin has not answered yet, keep the old one-part-per-tick path.
        local op = job.ops[job.at]
        if op == nil then return true end
        job.at += 1
        if op.replace then
            fit(job.car, op.slot, op.item)
        elseif op.slot ~= nil then
            add(job.car, op.item)
        elseif op[1] then
            add(job.car, op[2])
        else
            remove(job.car, op[2])
        end
        return job.ops[job.at] == nil
    end

    -- The showroom car: the same kit, but chassis, wear and dirt stay, and the parts it gets are noted as "on".
    function V.shop_dress_show(car: string, model: string): any?
        local job = V.shop_dress_fast(car, model)
        if job == nil then
            return nil
        end
        local keep: { [number]: boolean } = {}
        for _, slot in C.MODCMP_KEEP or {} do
            keep[slot] = true
        end
        local ops: { any }, on: { [number]: boolean } = {}, {}
        for _, op in job.ops do
            if not keep[op.slot] then
                table.insert(ops, op)
                on[op.slot] = true
            end
        end
        job.ops = ops
        for _, row in C.SHOP_ROWS do
            for _, slot in row.slots do
                if on[slot] then
                    set_state(car, row.id, true)
                end
            end
        end
        save_state()
        log(string.format("shop: dressing %s, %d parts", short(model), #ops))
        return job
    end

    -- ---------------------------------------------------------------------
    -- The shop on one car
    -- ---------------------------------------------------------------------
    C.SHOP_CHECK_S = 0.5
    local function set_slot(shop: any, slot: number, item: number?)
        shop.failed[slot] = if fit(shop.car, slot, item) then nil else true
        shop.want[slot] = item or false
        shop.check, shop.again = C.SHOP_CHECK_S, true
    end

    local function set_part(shop: any, row: any, on: boolean)
        if row.id == "livery" then
            shop.liv = if not on then 0 elseif shop.liv > 0 then shop.liv else 1
        end
        for _, slot in row.slots do
            local item = shop.known[slot]
            if row.id == "livery" and slot == liv_slot(shop.model) then
                -- the one fitted before may not be listed by the game: take it off by name
                if shop.fitted ~= nil and item_in(shop.car, slot) ~= shop.fitted then
                    remove(shop.car, shop.fitted)
                end
                item = shop.liveries[math.max(shop.liv, 1)]
                shop.fitted = if on then item else nil
                set_slot(shop, slot, shop.fitted)
            elseif item ~= nil then
                if not on and item_in(shop.car, slot) ~= item then
                    remove(shop.car, item) -- on the car, but not listed by the game
                end
                set_slot(shop, slot, if on then item else nil)
            end
        end
        shop.on[row.id] = on
        set_state(shop.car, row.id, on) -- written to storage only when paid: a script reload here drops the trial changes
    end

    -- paint: index into shop.paints; item nil = black (nothing in the slot)
    local function set_paint(shop: any, at: number)
        set_slot(shop, C.SHOP_PAINT_SLOT, shop.paints[at].item)
        shop.paint = at
        -- test 2026-12-20: a chosen colour does not show on the preset cars. Which other paint layer is filled?
        local layers: { string } = {}
        for slot in C.SHOP_PAINT_LAYERS do
            local item = item_in(shop.car, slot)
            if item ~= nil then
                table.insert(layers, hex(slot) .. "=" .. hex(item))
            end
        end
        log(string.format("shop: paint %s, livery %d, layers %s", shop.paints[at].name, shop.liv, table.concat(layers, " ")))
    end

    -- a moment after a change: did the car take it? Tried once more, then it is only logged
    local function check_slots(shop: any, dt: number)
        if shop.check == nil then
            return
        end
        shop.check -= dt
        if shop.check > 0 then
            return
        end
        shop.check = nil
        local odd = false
        for slot, item in shop.want do
            local now = item_in(shop.car, slot)
            -- The game omits some installed mods from its slot query. The
            -- 1.1.13 shop accepts an applied catalogue part in this case.
            if now == nil and item and not shop.failed[slot] and not C.SHOP_PAINT_LAYERS[slot] then
                local ok, installed = call("VEHICLE::_IS_MOD_INSTALLED_ON_VEHICLE", "h,u32->b", shop.car, item)
                if not ok or installed ~= true then log("shop: slot does not report installed catalogue item " .. hex(item)) end
                continue
            end
            if (now or false) ~= item then
                odd = true
                log(string.format("shop: slot %s holds %s instead of %s%s", hex(slot), if now ~= nil then hex(now) else "nothing",
                    if item then hex(item) else "nothing", if shop.again then ", once more" else ""))
                if shop.again then
                    shop.failed[slot] = if fit(shop.car, slot, item or nil) then nil else true
                else
                    shop.failed = shop.failed or {}
                    shop.failed[slot] = true
                end
            elseif shop.failed ~= nil then
                shop.failed[slot] = nil
            end
        end
        if odd and shop.again then
            shop.check, shop.again = C.SHOP_CHECK_S, false
        else
            shop.want = {}
        end
    end

    -- everything on, original paint?
    local function is_full(shop: any): boolean
        for _, row in shop.rows do
            if #row.slots > 0 and not shop.on[row.id] then
                return false
            end
        end
        return shop.paints[shop.paint].name == "ORIGINAL" or shop.paints[1].name ~= "ORIGINAL"
    end
    local function make_full(shop: any)
        for _, row in shop.rows do
            if #row.slots > 0 and not shop.on[row.id] then
                set_part(shop, row, true)
            end
        end
        if shop.paints[1].name == "ORIGINAL" and shop.paint ~= 1 then
            set_paint(shop, 1)
        end
    end

    function V.shop_start(s: any, car: string, model: string): boolean
        local has = read_car(car)
        if has == nil then
            hint("GARAGE DE POLICE", "Cette voiture ne peut pas etre modifiee.", 4)
            return false
        end
        local ls = liv_slot(model)
        has[ls] = item_in(car, ls)
        local known = items_of(model, has)
        local shop: any = { car = car, model = model, known = known, at = 1, t = 0.0, msg = nil, msg_t = 0.0, want = {}, check = nil, again = false,
            name = V.shop_offer(model).name, look_key = s.look_key or short(model), rows = {}, on = {}, base = {}, paints = {}, paint = 0, base_paint = 0,
            liveries = {}, liv = 0, base_liv = 0, failed = {} }
        shop.liveries = liveries_of(model, known[ls], has[ls])
        for _, base_row in C.SHOP_ROWS do
            local row = row_of(model, base_row)
            local can, on = #row.slots == 0, row_on(car, row, has, known)
            for _, slot in row.slots do
                can = can or known[slot] ~= nil
            end
            if row.id == "livery" then
                -- not listed by the game: the one you paid for is what the car carries
                local look = V.shop_looks[shop.look_key or short(model)]
                local paid = if look ~= nil and type(look.livery) == "string" then tonumber(look.livery, 16) else nil
                local selected = if s.variant ~= nil then s.variant.livery else nil
                local listed = table.find(shop.liveries, has[ls]) or table.find(shop.liveries, paid)
                    or table.find(shop.liveries, selected) or table.find(shop.liveries, known[ls])
                can = #shop.liveries > 0
                shop.liv = listed or (if can then 1 else 0)
                on = can
                shop.base_liv = shop.liv
                shop.fitted = shop.liveries[shop.liv]
            end
            if can then
                table.insert(shop.rows, row)
                shop.on[row.id], shop.base[row.id] = on, on
            end
        end
        local factory, now = known[C.SHOP_PAINT_SLOT], has[C.SHOP_PAINT_SLOT]
        if now == nil then
            local saved = V.shop_looks[shop.look_key]
            now = if saved ~= nil and saved.paint == "black" then nil elseif saved ~= nil and type(saved.paint) == "string" then tonumber(saved.paint, 16) else factory
        end
        if factory ~= nil then
            table.insert(shop.paints, { name = "ORIGINAL", item = factory })
        end
        table.insert(shop.paints, { name = "BLACK", item = nil })
        -- the colours you found: white to grey first, then around the colour wheel
        local found = table.clone(V.shop_paints)
        table.sort(found, function(a: any, b: any): boolean
            local ra, rb = C.SHOP_PAINT_ORDER[a.name] or 99, C.SHOP_PAINT_ORDER[b.name] or 99
            return if ra ~= rb then ra < rb else a.item < b.item
        end)
        for _, p in found do
            local item = tonumber(p.item, 16)
            if item ~= nil and item ~= factory then
                table.insert(shop.paints, { name = p.name, item = item, r = p.r, g = p.g, b = p.b })
            end
        end
        for i, p in shop.paints do
            if p.item == now then
                shop.paint = i
                break
            end
        end
        if shop.paint == 0 then
            table.insert(shop.paints, { name = "CURRENT", item = now })
            shop.paint = #shop.paints
        end
        shop.base_paint = shop.paint
        s.shop = shop
        V.show_aim(s, car, shop.rows[1].view)
        log(string.format("shop: open, model %s, %d rows, %d paints", model, #shop.rows, #shop.paints))
        return true
    end

    local function changed(shop: any, row: any): boolean
        if row.id == "full" then
            return false -- its parts are counted one by one
        end
        if row.id == "livery" then
            return shop.liv ~= shop.base_liv
        end
        if row.id == "paint" then
            return shop.paint ~= shop.base_paint
        end
        return shop.on[row.id] ~= shop.base[row.id]
    end
    local function price(row: any): number
        return if row.id == "paint" then C.SHOP_PAINT_PRICE else C.SHOP_PART_PRICE
    end
    local function total(shop: any): number
        local n = 0
        for _, row in shop.rows do
            if changed(shop, row) then
                n += price(row)
            end
        end
        return n
    end
    local function value_of(shop: any, row: any): string
        if row.id == "paint" then
            return shop.paints[shop.paint].name
        elseif row.id == "full" then
            return if is_full(shop) then "ON" else "OFF"
        elseif row.id == "livery" then
            return if shop.liv == 0 then "OFF" else string.format("%d OF %d", shop.liv, #shop.liveries)
        end
        return if shop.on[row.id] then "ON" else "OFF"
    end

    -- everything that was not paid for goes back
    function V.shop_revert(s: any)
        local shop = s.shop
        s.shop = nil
        if shop == nil or not valid(shop.car) then
            return
        end
        for _, row in shop.rows do
            if #row.slots > 0 and changed(shop, row) then
                if row.id == "livery" then
                    shop.liv = shop.base_liv
                end
                set_part(shop, row, shop.base[row.id])
            end
        end
        if shop.paint ~= shop.base_paint then
            set_paint(shop, shop.base_paint)
        end
        log("shop: closed, nothing kept")
    end

    local function pay(me: string, s: any, shop: any)
        if shop.check ~= nil then
            shop.msg, shop.msg_t = "Verification de la modification en cours.", 2
            return
        end
        if next(shop.failed or {}) ~= nil then
            shop.msg, shop.msg_t = "Modification non confirmee. Choisissez une autre option ou revenez en arriere.", 4
            return
        end
        local sum = total(shop)
        if sum == 0 then
            s.shop = nil
            V.take_show_car(me, s) -- nothing to pay: the car is yours as it is
            return
        end
        if V.pay < sum then
            shop.msg, shop.msg_t = string.format("Il vous manque $%d.", sum - V.pay), 4.0
            return
        end
        if not V.charge(sum, "Garage de police") then
            return
        end
        local previous = V.shop_looks[shop.look_key or short(shop.model)] or {}
        local off: { string } = {}
        local on: { string } = {}
        local toggles = {}
        for _, id in previous.off or {} do toggles[id] = false end
        for _, id in previous.on or {} do toggles[id] = true end
        for _, row in shop.rows do
            if #row.slots > 0 and row.id ~= "livery" and changed(shop, row) then
                toggles[row.id] = shop.on[row.id]
            end
        end
        for id, enabled in toggles do if enabled then table.insert(on, id) else table.insert(off, id) end end
        local p = shop.paints[shop.paint]
        local paint = if shop.paint ~= shop.base_paint then (if p.item ~= nil then hex(p.item) else "black") else previous.paint
        local livery = shop.liveries[shop.liv]
        V.shop_looks[shop.look_key or short(shop.model)] = { off = off, on = on, paint = paint,
            livery = if shop.liv ~= shop.base_liv and livery ~= nil then hex(livery) else previous.livery }
        save_state()
        store.set("shop_looks", V.shop_looks)
        log(string.format("shop: paid $%d, off: %s, paint %s", sum, table.concat(off, " "), tostring(paint)))
        s.shop = nil
        V.take_show_car(me, s)
    end

    -- Build the paid look once. The showroom runs one mutation per tick.
    function V.shop_look_job(car: string, model: string, variant_key: string?): any
        local look = V.shop_looks[variant_key or short(model)]
        if type(look) ~= "table" then
            return
        end
        local has = read_car(car)
        if has == nil then return nil end
        local ls = liv_slot(model)
        has[ls] = item_in(car, ls)
        V.shop_touched[car] = true
        local known = items_of(model, has)
        local job = { car = car, ops = {} :: { any }, rows = {} :: { [string]: boolean }, at = 1 }
        local function queue_fit(slot: number, item: number?)
            local now = item_in(car, slot)
            if now == item then
                return
            end
            if now ~= nil then
                table.insert(job.ops, { false, now })
            end
            if item ~= nil then
                table.insert(job.ops, { true, item })
            end
        end
        local choices: { [string]: boolean } = {}
        for _, id in look.off or {} do
            if id ~= "livery" then choices[id] = false end
        end
        for _, id in look.on or {} do if id ~= "livery" then choices[id] = true end end
        local pick = if type(look.livery) == "string" then tonumber(look.livery, 16) else nil
        if pick ~= nil and table.find(liveries_of(model, known[ls], has[ls]), pick) then
            if has[ls] == nil and known[ls] ~= nil and known[ls] ~= pick then
                table.insert(job.ops, { false, known[ls] })
            end
            queue_fit(ls, pick)
        end
        for _, base_row in C.SHOP_ROWS do
            local row = row_of(model, base_row)
            local on = choices[row.id]
            if #row.slots > 0 and on ~= nil and row_on(car, row, has, known) ~= on then
                for _, slot in row.slots do
                    if on and known[slot] ~= nil then
                        queue_fit(slot, known[slot])
                    elseif not on then
                        if has[slot] ~= nil then
                            table.insert(job.ops, { false, has[slot] })
                        end
                        if known[slot] ~= nil and known[slot] ~= has[slot] then
                            table.insert(job.ops, { false, known[slot] })
                        end
                    end
                end
                job.rows[row.id] = on
            end
        end
        if look.paint == "black" then
            queue_fit(C.SHOP_PAINT_SLOT, nil)
        elseif type(look.paint) == "string" then
            local item = tonumber(look.paint, 16)
            if item ~= nil then
                queue_fit(C.SHOP_PAINT_SLOT, item)
            end
        end
        return job
    end

    function V.shop_look_step(job: any): boolean
        local op = job.ops[job.at]
        if op ~= nil then
            if op[1] then
                add(job.car, op[2])
            else
                remove(job.car, op[2])
            end
            job.at += 1
            return false
        end
        if next(job.rows) ~= nil then
            for id, on in job.rows do
                set_state(job.car, id, on)
            end
            save_state()
        end
        log("shop: your look is on the car")
        return true
    end

    -- The locker can still apply the look immediately to a car it brings up.
    function V.shop_apply(car: string)
        local ok, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", car)
        local key = if ok and type(model) == "string" and V.issued_look_key ~= nil then V.issued_look_key(model) else nil
        local job = if ok and type(model) == "string" then V.shop_look_job(car, model, key) else nil
        if job ~= nil then
            while not V.shop_look_step(job) do end
        end
    end

    -- one tick of the open shop (called by the showroom)
    function V.shop_step(me: string, dt: number, s: any)
        local shop = s.shop
        shop.t += dt
        if shop.msg ~= nil then
            shop.msg_t -= dt
            if shop.msg_t <= 0 then
                shop.msg = nil
            end
        end
        if not valid(shop.car) or M.driver_of(shop.car) ~= nil then
            V.close_showroom(false)
            hint("GARAGE DE POLICE", "La voiture a ete chassee.", 4)
            return
        end
        check_slots(shop, dt)
        if shop.t < C.SHOW_INPUT_DELAY_S then
            return
        end
        local inp = vise.input
        -- turn the camera around the car: A / D or the right stick
        local rx = inp.pad_axis("RX") or 0
        local turn = (if inp.is_down("D") then 1 else 0) - (if inp.is_down("A") or inp.is_down("Q") then 1 else 0) + (if math.abs(rx) > 0.25 then rx else 0)
        if turn ~= 0 then
            s.orbit = (s.orbit or 0) + turn * 1.8 * dt
            V.show_aim(s, shop.car, shop.rows[shop.at].view)
        end
        local up = inp.pad_just_pressed("DPAD_UP") or inp.just_pressed("UP")
        local down = inp.pad_just_pressed("DPAD_DOWN") or inp.just_pressed("DOWN")
        local left = inp.pad_just_pressed("DPAD_LEFT") or inp.just_pressed("LEFT")
        local right = inp.pad_just_pressed("DPAD_RIGHT") or inp.just_pressed("RIGHT")
        local press = inp.pad_just_pressed("A") or inp.just_pressed("ENTER")
        if up or down then
            local n = #shop.rows
            shop.at = if down then shop.at % n + 1 else (shop.at - 2) % n + 1
            s.orbit = nil -- each row has its own view
            V.show_aim(s, shop.car, shop.rows[shop.at].view)
        elseif press or left or right then
            local row = shop.rows[shop.at]
            shop.msg = nil
            if row.id == "full" then
                if is_full(shop) then
                    shop.msg, shop.msg_t = "Tout est deja installe.", 3.0
                else
                    make_full(shop)
                end
            elseif row.id == "livery" then
                local n = #shop.liveries
                shop.liv = (shop.liv - 1 + (if left then -1 else 1)) % n + 1
                set_part(shop, row, true)
                log(string.format("shop: livery %d of %d = %s", shop.liv, #shop.liveries,
                    if shop.fitted ~= nil then hex(shop.fitted) else "off"))
            elseif row.id == "paint" then
                local n = #shop.paints
                set_paint(shop, if left then (shop.paint - 2) % n + 1 else shop.paint % n + 1)
            else
                set_part(shop, row, not shop.on[row.id])
            end
        elseif inp.pad_just_pressed("X") or inp.just_pressed("SPACE") then
            pay(me, s, shop)
        elseif inp.pad_just_pressed("B") or inp.just_pressed("BACKSPACE") then
            local car = shop.car
            V.shop_revert(s)
            s.orbit = nil
            s.t = 0 -- the same press must not close the showroom too
            if s.variant ~= nil and s.variant.preset ~= nil then
                s.phase, s.wait, s.preset_attempts = "preset", 0, 0
            end
            V.show_aim(s, car)
        end
    end

    -- ---------------------------------------------------------------------
    -- The panel (game font; the game draws at most ~360 sprites a frame)
    -- ---------------------------------------------------------------------
    function V.draw_shop_kit(shop: any)
        local UI = V.UI
        local Draw = UI.draw
        local H = Draw.height()
        local x, w = 70, 540
        local ink, white = { 16, 20, 28, 1 }, { 255, 255, 255, 1 }
        local function text(t: string, tx: number, ty: number, cap: number, color: any, align: string?, plain: boolean?)
            local face = if plain then "plain" else "condensed"
            UI.text(t, tx, ty, { size = Draw.cap_size(cap, face), face = face, capline = true,
                tracking = if plain then 0 else 0.8, color = color, align = align or "left" })
        end
        Draw.rect(0, 0, x + w + 20, H, { 12, 16, 24, 0.9 })
        Draw.shape("fade_right", x + w + 20, 0, 120, H, { 12, 16, 24, 0.9 })
        V.draw_chip("GARAGE DE POLICE", x, 110, 14, C.HUD_CHIP_BLUE, false)
        text(shop.name, x, 168, 34, white)
        local y = 250
        for i, row in shop.rows do
            local here = i == shop.at
            if here then
                Draw.rect(x - 16, y, w + 32, 64, white)
            end
            local col = if here then ink else white
            local value = value_of(shop, row)
            text(row.name, x, y + 22, 20, col)
            text(value, x + w, y + 22, 20, col, "right")
            local p = shop.paints[shop.paint]
            if row.id == "paint" and p.r ~= nil then
                local vw = Draw.measure(value, Draw.cap_size(20, "condensed"), "condensed", 0.8)
                Draw.rect(x + w - vw - 40, y + 20, 26, 24, { p.r, p.g, p.b, 1 })
            end
            if changed(shop, row) then
                text(string.format("$%d", price(row)), x + 330, y + 22, 20, if here then { 36, 80, 184, 1 } else { 169, 193, 255, 1 }, "right")
            end
            y += 68
        end
        text(shop.msg or shop.rows[shop.at].info, x, y + 26, 14, if shop.msg ~= nil then { 255, 190, 120, 1 } else C.HUD_SOFT, "left", true)
        text("Turn the camera: A / D or right stick.", x, y + 52, 14, C.HUD_SOFT, "left", true)
        text(string.format("TOTAL $%d", total(shop)), x, H - 220, 24, white)
        text(string.format("IL VOUS RESTE $%d", V.pay), x + w, H - 217, 18, { 139, 224, 166, 1 }, "right")
        local px = x
        for _, p in { { key = "shop_change", label = "Modifier" }, { key = "shop_pay", label = if total(shop) == 0 then "Recuperer" else "Payer et recuperer" }, { key = "shop_back", label = "Retour" } } do
            px += V.draw_prompt(p, px, H - 160, 30) + 34
        end
    end

    -- plain overlay version, only when the game-font HUD is off
    function V.draw_shop_plain(shop: any)
        vise.ui.draw_rect(40, 120, 460, 90 + #shop.rows * 26, 0.03, 0.04, 0.055, 0.88, 8)
        vise.ui.draw_text(60, 132, "GARAGE DE POLICE   " .. shop.name, 1, 1, 1, 1)
        for i, row in shop.rows do
            vise.ui.draw_text(60, 136 + i * 26, (if i == shop.at then "> " else "   ") .. row.name .. ": " .. value_of(shop, row), 1, 1, 1, 1)
        end
        vise.ui.draw_text(60, 140 + (#shop.rows + 1) * 26, shop.msg or string.format("Total $%d de $%d %s changement %s payer/reprendre %s retour", total(shop), V.pay,
            V.label("shop_change"), V.label("shop_pay"), V.label("shop_back")), 1, 1, 1, 1)
    end
end
