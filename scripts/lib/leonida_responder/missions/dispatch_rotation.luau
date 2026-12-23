-- Dedicated, persistent randomness for the dispatch catalogue. It never changes
-- the RNG used for suspect behaviour, evidence, spawning or the equipment menus.
return function(M: any)
    local HISTORY_LIMIT = 12
    local MODULUS = 2147483647
    local previous = M.load()
    local history = {}
    local seed = 20240611
    if type(previous) == "table" then
        local state = previous.seed
        if type(state) == "number" and state >= 1 and state < MODULUS then seed = math.floor(state) end
        if type(previous.history) == "table" then
            for i = 1, math.min(#previous.history, HISTORY_LIMIT) do
                local entry = previous.history[i]
                if type(entry) == "table" and type(entry.id) == "string" then
                    table.insert(history, {
                        id = entry.id,
                        family = if type(entry.family) == "string" then entry.family else "",
                        x = if type(entry.x) == "number" then entry.x else nil,
                        y = if type(entry.y) == "number" then entry.y else nil,
                    })
                end
            end
        end
    end

    local entropy = math.abs(math.floor(M.entropy() or 0)) % (MODULUS - 1)
    seed = (seed * 16807 + entropy + 17) % (MODULUS - 1) + 1
    local function random(): number
        seed = (seed * 16807) % MODULUS
        return (seed - 1) / (MODULUS - 1)
    end
    local function save()
        M.save({ seed = seed, history = history })
    end
    -- Advance the stored seed at every new script session, even before an offer.
    save()

    local pursuits = { reckless = true, hitrun = true, pursuit = true, racing = true, getaway = true, stolen = true, fugitive = true, roadrage = true }
    local function family(kind: any): string
        if kind.shootout ~= nil then return "tactical" end
        if kind.start_pursuit then return "pursuit" end
        if kind.high_risk then return "armed" end
        if kind.scene ~= nil then return "scene" end
        if pursuits[kind.id] or kind.start_pursuit then return "pursuit" end
        if kind.on_foot then return "citizen" end
        return "traffic"
    end
    local preference = { tactical = 1.45, armed = 1.45, pursuit = 1.85, scene = 1.2, citizen = 1.0, traffic = 0.7 }

    local function weighted(items: { any }, weight: (any) -> number): any
        if #items == 0 then return nil end
        local weights, total = {}, 0
        for i, item in items do
            local w = math.max(0, weight(item))
            weights[i], total = w, total + w
        end
        if total <= 0 then return items[math.floor(random() * #items) + 1] end
        local draw = random() * total
        for i, item in items do
            draw -= weights[i]
            if draw < 0 and weights[i] > 0 then return item end
        end
        return items[#items]
    end

    -- Scan the existing verified locations once per offer, never on a frame
    -- loop. Keep the original radius and minimum distance for nearby fallbacks.
    local function locations(me: string?): any
        local pool = { far = {}, near = {} }
        if me == nil then return pool end
        local px, py = M.position(me)
        if px == nil or py == nil then return pool end
        local min2, max2 = M.min_distance ^ 2, M.max_distance ^ 2
        for _, pl in M.places do
            local dx, dy = pl[2] - px, pl[3] - py
            local d2 = dx * dx + dy * dy
            if d2 >= min2 and d2 <= max2 then
                table.insert(pool.far, { place = pl, d2 = d2 })
            elseif d2 >= 25 ^ 2 and d2 < min2 then
                table.insert(pool.near, { place = pl, d2 = d2 })
            end
        end
        return pool
    end

    local function matches(candidate: any, kinds: { string }?): boolean
        return kinds == nil or table.find(kinds, candidate.place[5]) ~= nil
    end

    local function has_place(pool: any, kinds: { string }?): boolean
        for _, candidate in pool.far do
            if matches(candidate, kinds) then return true end
        end
        for _, candidate in pool.near do
            if matches(candidate, kinds) then return true end
        end
        return false
    end

    local function location_penalty(candidate: any): (number, boolean)
        local place = candidate.place
        local penalty, fresh = 1, true
        for i, used in history do
            if used.x ~= nil and used.y ~= nil then
                local dx, dy = place[2] - used.x, place[3] - used.y
                local d2 = dx * dx + dy * dy
                if d2 < 75 ^ 2 then
                    fresh = false
                    penalty = math.min(penalty, if i <= 4 then 0.08 else 0.25)
                elseif d2 < 250 ^ 2 and i <= 5 then
                    penalty = math.min(penalty, 0.45)
                end
            end
        end
        return penalty, fresh
    end

    local function choose_place(pool: any, kinds: { string }?, nearby: boolean?): any
        local options, fresh = {}, {}
        local function collect(candidates: { any })
            for _, candidate in candidates do
                if matches(candidate, kinds) then
                    local penalty, is_fresh = location_penalty(candidate)
                    local entry = { place = candidate.place, weight = penalty }
                    table.insert(options, entry)
                    if is_fresh then table.insert(fresh, entry) end
                end
            end
        end
        collect(pool.far)
        if #fresh == 0 and nearby then collect(pool.near) end
        -- A different compatible location wins over one just visited. If a
        -- mission has only one compatible site, it remains playable.
        local selected = weighted(if #fresh > 0 then fresh else options, function(item) return item.weight end)
        if selected == nil then return nil end
        local pl = selected.place
        return { name = pl[1], x = pl[2], y = pl[3], z = pl[4] }
    end

    local function eligible(kind: any, pool: any): boolean
        return not kind.require_place or (kind.far ~= false and has_place(pool, kind.places))
    end

    local function recent_index(id: string): number
        for i, entry in history do if entry.id == id then return i end end
        return HISTORY_LIMIT + 1
    end

    local function mission_weight(kind: any, night: boolean): number
        local group = family(kind)
        local weight = M.weight(kind, night) * preference[group]
        if kind.start_pursuit then weight *= 1.45 end
        local recent = recent_index(kind.id)
        if recent <= 4 then weight *= 0.12
        elseif recent <= 8 then weight *= 0.45
        elseif recent <= HISTORY_LIMIT then weight *= 0.75 end
        -- Several different gang callouts still feel repetitive if played back
        -- to back. Soften the last two mission families as well as exact ids.
        if history[1] ~= nil and history[1].family == group then weight *= 0.42 end
        if history[2] ~= nil and history[2].family == group then weight *= 0.72 end
        return weight
    end

    local R = {}
    function R.choose(me: string?, kinds: { any }, night: boolean): (any, any)
        local pool = locations(me)
        local possible, fresh = {}, {}
        for _, kind in kinds do
            if eligible(kind, pool) then
                table.insert(possible, kind)
                if recent_index(kind.id) > 4 then table.insert(fresh, kind) end
            end
        end
        local kind = weighted(if #fresh > 0 then fresh else possible, function(k) return mission_weight(k, night) end)
        if kind == nil then return nil, nil end
        local place = if kind.far == false then nil else choose_place(pool, kind.places, kind.require_place)
        return kind, place
    end

    function R.place(me: string?, kinds: { string }?, nearby: boolean?): any
        return choose_place(locations(me), kinds, nearby)
    end

    function R.record(kind: any, place: any?)
        if kind == nil or type(kind.id) ~= "string" then return end
        table.insert(history, 1, {
            id = kind.id, family = family(kind),
            x = if place ~= nil then place.x else nil,
            y = if place ~= nil then place.y else nil,
        })
        while #history > HISTORY_LIMIT do table.remove(history) end
        save()
    end
    return R
end
