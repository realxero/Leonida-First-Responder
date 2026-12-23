-- Becoming a police officer who stands at the station (experimental, off by default) and the way back to the
-- story character; also the search for officers on foot that the prisoner transport uses.
-- Part of leonida_responder.luau; the main script calls the returned function once with the helpers it needs.

local store = require("leonida_responder/technique/store")

return function(M: any): any
    local C: any, V: any = M.C, M.V
    local log, call, valid, player_ped, pos, dist_between, vehicle_of = M.log, M.call, M.valid, M.player_ped, M.pos, M.dist_between, M.vehicle_of
    local is_dead, is_cop_quiet, hint = M.is_dead, M.is_cop_quiet, M.hint

    -- ---------------------------------------------------------------------------
    -- EXPERIMENTAL: become an officer standing at the station
    -- ---------------------------------------------------------------------------

    -- On going on duty the player takes over the nearest police officer on foot
    -- (PLAYER::_CHANGE_PLAYER_TO_PED, the call VISE's protagonist_switcher example
    -- makes: "i32,h,b,b,b->b", 0, ped, false, false, false). Jason is made a
    -- mission entity so the game keeps him, and on going off duty (or when the
    -- script unloads) the player switches back to him.
    -- Not verified for 1.0.2.1: PED::GET_CLOSEST_PED's arguments (research note
    -- "v3,f32,b,b,u64,b,b,b,b->b"; the u64 is taken as the out-pointer for the
    -- ped) and PED::_IS_PED_A_COP ("h->b"). Off by default; F4 menu toggle.
    V.morph_enabled = store.get("morph_on_duty") == true
    V.morph_broken = false -- set once a call errors; the feature then stays off
    V.story_ped = nil -- the character the player was before the morph
    V.post_morph_timer = -1.0 -- seconds until the new body gets the duty kit
    V.closest_buf = buffer.create(16)

    -- GET_CLOSEST_PED's last argument is most likely the ped type filter (as in
    -- earlier games: -1 any, 6 cop), not a bool; passing false (0) asked for player
    -- types only. We try the cop type, then any type, and log what each returns.
    C.PED_TYPE_VARIANTS = { 6, -1 }
    C.COP_GROUP = vise.joaat("COP")

    -- GET_CLOSEST_PED's five bool flags are not documented. The first set found
    -- walking officers but not officers busy in a scenario (phone, notepad), so a
    -- failed search tries every combination once and remembers the one that finds
    -- an officer (storage "closest_ped_flags").
    type PedFlags = { boolean }
    C.DEFAULT_PED_FLAGS = { true, false, false, false, true } -- "10001": found 7 people in game; "11010" found only the player
    V.saved_flags = store.get("closest_ped_flags")
    V.ped_flags = C.DEFAULT_PED_FLAGS
    if type(V.saved_flags) == "table" and #V.saved_flags == 5 then
        V.ped_flags = V.saved_flags :: any
    end

    local function flags_text(f: PedFlags): string
        local t = {}
        for _, v in f do
            table.insert(t, if v then "1" else "0")
        end
        return table.concat(t)
    end

    local function closest_ped_at(x: number, y: number, z: number, radius: number, ped_type: number, flags: PedFlags?): string?
        local f = flags or V.ped_flags
        buffer.fill(V.closest_buf, 0, 0)
        local ok, found = pcall(vise.native.call, "PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,i32->b",
            x, y, z, radius, f[1], f[2], V.closest_buf, f[3], f[4], f[5], ped_type)
        if not ok then
            V.morph_broken = true
            log("morph: GET_CLOSEST_PED failed, morph off for this session: " .. tostring(found))
            return nil
        end
        if found ~= true then
            return nil
        end
        local h = buffer.readstring(V.closest_buf, 0, 16)
        return if valid(h) then h else nil
    end

    -- is this ped police? asks the game two ways and logs both
    local function is_cop(ped: string): boolean
        local ok_c, cop = pcall(vise.native.call, "PED::_IS_PED_A_COP", "h->b", ped)
        local ok_g, group = pcall(vise.native.call, "PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32", ped)
        local ok_m, model = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
        local group_u32 = if ok_g and type(group) == "number" then group % 0x100000000 else -1
        log(string.format("morph: ped model %s, is_cop %s, group 0x%08X (COP is 0x%08X)",
            if ok_m then tostring(model) else "?", if ok_c then tostring(cop) else "error",
            group_u32, C.COP_GROUP % 0x100000000))
        return (ok_c and cop == true) or group_u32 == C.COP_GROUP % 0x100000000
    end

    -- the nearest officer on foot within about 50 m
    local function officer_spots(rings: { number }): { { number } }
        -- GET_CLOSEST_PED gives one ped per query, and near the player that ped is
        -- the player. So every query circle sits on a ring around the player and is
        -- smaller than the ring: the player is never inside it.
        local spots = {}
        for _, ring in rings do
            local rr = math.max(1.5, ring * 0.45)
            local n = math.max(6, math.ceil(2 * math.pi * ring / (1.6 * rr)))
            for i = 0, n - 1 do
                local a = (i + 0.5 * (ring % 2)) / n * math.pi * 2
                table.insert(spots, { math.cos(a) * ring, math.sin(a) * ring, rr })
            end
        end
        return spots
    end

    -- one pass over the spots; returns the nearest officer, people seen, hits
    local function scan_officers(me: string, px: number, py: number, pz: number, spots: { { number } },
        ped_type: number, flags: PedFlags, seen: { [string]: boolean }, quiet: boolean): (string?, number, number)
        local best, best_d = nil, math.huge
        local people, hits = 0, 0
        for _, spot in spots do
            local ped = closest_ped_at(px + spot[1], py + spot[2], pz, spot[3], ped_type, flags)
            if V.morph_broken then
                return nil, people, hits
            end
            if ped ~= nil then
                hits += 1
            end
            if ped ~= nil and ped ~= me and dist_between(me, ped) > 1.0 then
                if not seen[ped] then
                    seen[ped] = true
                    people += 1
                    if not is_dead(ped) and vehicle_of(ped) == nil and (if quiet then is_cop_quiet(ped) else is_cop(ped)) then
                        local d = dist_between(me, ped)
                        if d < best_d then
                            best, best_d = ped, d
                        end
                    end
                end
            end
        end
        return best, people, hits
    end

    -- the nearest officer on foot within about 50 m
    local function find_officer(me: string): string?
        local px, py, pz = pos(me)
        if px == nil then
            return nil
        end
        local x, y, z = px :: number, py :: number, pz :: number
        local spots = officer_spots({ 3.5, 7, 11, 16, 22, 30, 40, 50 })
        local seen: { [string]: boolean } = {}
        for _, ped_type in C.PED_TYPE_VARIANTS do
            local best, people, hits = scan_officers(me, x, y, z, spots, ped_type, V.ped_flags, seen, false)
            log(string.format("morph: flags %s type %d -> %d hits, %d people", flags_text(V.ped_flags), ped_type, hits, people))
            if best ~= nil then
                return best
            end
            if V.morph_broken then
                return nil
            end
        end
        -- nothing: try every flag combination close by and keep the one that works
        local near = officer_spots({ 3.5, 7, 11 })
        for mask = 0, 31 do
            local f: PedFlags = {}
            for bit = 0, 4 do
                table.insert(f, (mask // (2 ^ bit)) % 2 == 1)
            end
            local best, people, hits = scan_officers(me, x, y, z, near, -1, f, {}, true)
            if V.morph_broken then
                return nil
            end
            if hits > 0 then
                log(string.format("morph: flags %s -> %d hits, %d people, officer %s", flags_text(f), hits, people,
                    if best ~= nil then "yes" else "no"))
            end
            if best ~= nil then
                V.ped_flags = f
                store.set("closest_ped_flags", f)
                log("morph: using flags " .. flags_text(f) .. " from now on")
                return best
            end
        end
        log("morph: no flag combination found an officer")
        return nil
    end

    local function switch_player_to(ped: string): boolean
        local ok, swapped = pcall(vise.native.call, "PLAYER::_CHANGE_PLAYER_TO_PED", "i32,h,b,b,b->b", 0, ped, false, false, false)
        log("morph: switch " .. (if ok then tostring(swapped) else "error " .. tostring(swapped)))
        if not ok then
            V.morph_broken = true
        end
        return ok and swapped == true
    end

    -- returns true when the player is now the officer
    local function become_officer(me: string): boolean
        if not V.morph_enabled or V.morph_broken or V.story_ped ~= nil or V.resuming then
            return false
        end
        local cop = find_officer(me)
        if cop == nil then
            hint("PATROUILLE", "Aucun officier a pied a moins de 50 m pour prendre le relais. Tu restes toi-meme.", 5)
            return false
        end
        -- keep both bodies: the game must not clean up Jason while we are the officer
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", me, true, true)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", cop, true, true)
        if not switch_player_to(cop) then
            hint("PATROUILLE", "Le jeu a refuse le changement de personnage.", 5)
            return false
        end
        V.story_ped = me
        V.post_morph_timer = 0.5 -- do not touch the new body on the switch tick
        hint("PATROUILLE", "Vous etes maintenant l'officier. Ne sauvegardez pas la partie avant d'avoir quitte votre service.", 8)
        return true
    end

    -- While the player is the officer the game parks the left-behind story
    -- character in a safehouse (the motel). So before switching back we bring him
    -- to the officer's spot, wait a few ticks (as vise-menu does: 3), then switch.
    V.return_ped = nil
    V.return_ticks = 0

    local function bring_story_character(back: string, me: string)
        local x, y, z = pos(me)
        if x == nil then
            return
        end
        local ok_h, hdg = call("ENTITY::GET_ENTITY_HEADING", "h->f32", me)
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", back, false)
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", back, true)
        call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", back, true, true, false)
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", back, false, false)
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", back, x, y, (z :: number) + 0.05, false, false, false, 0.0)
        if ok_h and type(hdg) == "number" then
            call("ENTITY::SET_ENTITY_HEADING", "h,f32->", back, hdg)
        end
        log(string.format("morph: brought the story character to (%.1f, %.1f)", x :: number, y :: number))
    end

    -- back to the story character. `now` = this tick (script unload), else in 3 ticks
    local function become_story_character(now: boolean?)
        local back = V.story_ped
        if back == nil then
            return
        end
        V.story_ped = nil
        V.post_morph_timer = -1
        if not valid(back) then
            log("morph: the story character is gone; staying as the officer")
            hint("PATROUILLE", "Impossible de trouver votre personnage vers lequel revenir. Rechargez votre derniere sauvegarde.", 10)
            return
        end
        local me = player_ped()
        if me ~= nil then
            bring_story_character(back, me)
        end
        if now then
            if not switch_player_to(back) then
                hint("PATROUILLE", "Le retour en arriere a echoue. Rechargez votre derniere sauvegarde avant de sauvegarder.", 10)
            end
            return
        end
        V.return_ped = back
        V.return_ticks = 3
    end

    -- runs every tick: finishes a delayed switch back
    local function update_return()
        if V.return_ped == nil then
            return
        end
        V.return_ticks -= 1
        if V.return_ticks > 0 then
            return
        end
        local back = V.return_ped :: string
        V.return_ped = nil
        if not valid(back) or not switch_player_to(back) then
            hint("PATROUILLE", "Le retour en arriere a echoue. Rechargez votre derniere sauvegarde avant de sauvegarder.", 10)
            return
        end
        -- the story character was flagged on the way in; off duty he is a normal target again
        if not M.on_duty() then
            call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", back, false)
        end
    end

    return {
        officer_spots = officer_spots, scan_officers = scan_officers, find_officer = find_officer, become_officer = become_officer,
        become_story_character = become_story_character, update_return = update_return,
    }
end
