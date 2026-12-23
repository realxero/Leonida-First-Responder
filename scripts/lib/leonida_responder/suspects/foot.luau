-- Leonida First Responder: calls on foot (shoplifting, public intoxication, disturbance,
-- suspicious person). The suspect is a pedestrian from the game's nearby-people
-- list near the call's place; the officer walks up, the person stops (tasks
-- cleared, kept with V.keep_driver) and the talk menu opens like at a car.
-- Part of leonida_responder.luau; the main script calls the returned function once
-- with the helpers it needs. The stop is a normal Stop with foot = true and
-- vehicle = driver = the person.

type Record = any
type Stop = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local GameUI = M.GameUI
    local log, hint, pick, rand = M.log, M.hint, M.pick, M.rand
    local call, valid, is_dead, vehicle_of = M.call, M.valid, M.is_dead, M.vehicle_of
    local dist_between, is_cop_quiet, ctl = M.dist_between, M.is_cop_quiet, M.ctl
    local begin_stop = M.begin_stop
    local finish_with_arrest, finish_with_citation, finish_with_release =
        M.finish_with_arrest, M.finish_with_citation, M.finish_with_release

    C.FOOT_PICK_MIN_M = 8 -- a suspect this far from the officer at least...
    C.FOOT_PICK_MAX_M = 90 -- ...and at most this far
    C.FOOT_CONTACT_M = 4.5 -- walk this close and the person stops for you

    C.FOOT_STAGE_NEXT = {
        locate = "Find the person marked in red and walk up",
        stopped = "Parler a la personne",
        foot_chase = "Rattrapez la personne a pied",
    }

    C.FOOT_QUESTIONS = {
        "Que fais-tu ici ?",
        "As-tu bu ?",
        "Avez-vous pris quelque chose dans un magasin ?",
        "Y a-t-il quelque chose d'illegal sur vous ?",
    }

    -- tickets on foot; `applies` says whether it really happened, `proof` the
    -- check that shows it (a backed ticket earns more), as C.OFFENSES
    C.FOOT_OFFENSES = {
        { text = "Ivresse publique", fine = 250, proof = "breath_tested",
            applies = function(r: Record, _kind: any): boolean return r.bac >= C.LEGAL_BAC end },
        { text = "Sous l'emprise de drogues", fine = 300, proof = "drug_tested",
            applies = function(r: Record, _kind: any): boolean return r.drugs == true end },
        { text = "Conduite desordonnee", fine = 300, proof = nil,
            applies = function(r: Record, _kind: any): boolean return r.crime == "disturbance" end },
        { text = "Petit vol", fine = 400, proof = "frisked",
            applies = function(r: Record, _kind: any): boolean return r.carry ~= nil and r.carry.theft == true end },
        { text = "Accessoires de drogue", fine = 150, proof = "frisked",
            applies = function(r: Record, _kind: any): boolean
                return r.carry ~= nil and not r.carry.arrest and not r.carry.theft
            end },
        { text = "Flaner", fine = 75, proof = nil,
            applies = function(r: Record, _kind: any): boolean return r.crime == "suspicious" end },
        { text = "Traverser hors des passages pietons", fine = 50, proof = nil,
            applies = function(r: Record, _kind: any): boolean return (r :: any).jaywalk == true end },
        { text = "Jeter des dechets sur la voie publique", fine = 100, proof = nil,
            applies = function(r: Record, _kind: any): boolean return (r :: any).litter == true end },
        { text = "Tapage", fine = 150, proof = nil,
            applies = function(r: Record, kind: any): boolean
                return kind.id == "loud_party" or kind.id == "example:loud_party" or kind.id == "fight" or kind.id == "amb_fight"
            end },
        { text = "Degradation de biens", fine = 500, proof = nil,
            applies = function(r: Record, kind: any): boolean return kind.id == "vandalism" end },
        { text = "Intrusion sur une propriete privee", fine = 250, proof = nil,
            applies = function(r: Record, kind: any): boolean return kind.id == "trespass" or kind.id == "burglary" end },
        { text = "Fuite devant un agent", fine = 300, proof = nil,
            applies = function(r: Record, _kind: any): boolean return r.evaded == true end },
    }

    -- crimes on foot that justify an arrest (theft goods count through carry.arrest)
    function V.foot_arrest_ok(r: Record): boolean
        return r.crime_arrest == true or (r.crime == "drunk" and r.bac >= 0.15)
    end

    -- fill the record with what the call says happened
    function V.foot_record(r: Record, kind: any)
        r.crime = kind.crime
        local o: any = r
        o.no_seatbelt, o.phone, o.tint, o.broken_light = false, false, false, false -- nobody is in a car
        o.jaywalk, o.litter = rand() < 0.15, rand() < 0.08 -- seen as you walk up
        r.dui = false -- nobody is driving: alcohol counts as public intoxication only
        r.stolen = false
        local item = kind.carry_item
        if type(item) == "table" and rand() < (item.chance or 1) then
            r.carry = { text = item.text, arrest = item.arrest == true, theft = item.theft == true }
        end
        if (kind.arrest_chance or 0) > 0 and rand() < kind.arrest_chance then
            r.crime_arrest = true
        end
        if r.carry ~= nil or r.crime_arrest then
            r.honest = rand() < 0.3
            r.nervous = rand() < 0.75
        end
    end

    -- a pedestrian near the officer: not a cop, not in a car, not ours already
    -- `place` (a call across the map): the suspect is the person nearest the reported
    -- place (within C.FOOT_PLACE_M), not the one nearest the arriving officer
    C.FOOT_PLACE_M = 60
    -- Animals are peds too (a seagull became a suspect, 2026-12-11): the 94 models of the VISE
    -- ped catalog's "Animals" category (vise-menu ped_catalog_data.hpp; MIT, ACDevkit/Kerosene).
    -- Keys are the hex digits without 0x (the model hash GET_ENTITY_MODEL gives, upper case).
    C.ANIMAL_MODELS = {
        ["E16499EB1B7A6734"] = true, ["E5AC21F019D0FEAB"] = true, ["238089A714D7AC04"] = true,
        ["8EBF18A914C983AF"] = true, ["1D114E22446C969D"] = true, ["368842D42E48262F"] = true,
        ["7FAA4948BF9821A5"] = true, ["134769313A7D4BB8"] = true, ["E90F78054BF7F874"] = true,
        ["7F9C9A53448B095E"] = true, ["763AEC56FEF02612"] = true, ["394D5729078711DB"] = true,
        ["31A72D634EE06CFC"] = true, ["7EFE132328B8A025"] = true, ["7EB1764F767D6DB6"] = true,
        ["7DB8AF74BA896E37"] = true, ["F2ECFE4F3DADC788"] = true, ["14DD6EE78894DBED"] = true,
        ["F91F69A1FA7E3482"] = true, ["7443A70527844EB4"] = true, ["590C4FEC573771A1"] = true,
        ["A6DA38950FE0CD06"] = true, ["3483B991545EB8C3"] = true, ["E07715A62483A78F"] = true,
        ["9C2151090FF80B2A"] = true, ["0B135E2D42816BCB"] = true, ["0D8BB09A64DBF5F9"] = true,
        ["B6E532E2CA5A44DB"] = true, ["6BF3296CA050F086"] = true, ["5BA85D8A8C5DF8FF"] = true,
        ["B6A3DAC55A48CBAF"] = true, ["20A01E0A3DFB74DF"] = true, ["D2EB9FFBE65A59E4"] = true,
        ["F9E6D0D00315F95F"] = true, ["5768F373FBEB1D09"] = true, ["6F4CD19325065B7F"] = true,
        ["43593B465A4CAEE5"] = true, ["C70D3751ADB2F360"] = true, ["55583DCC6F7F4F4D"] = true,
        ["8D8BB9C60CC63D76"] = true, ["04739EA95782A9C9"] = true, ["4B600D7CC43F914B"] = true,
        ["69013EA33CA9D767"] = true, ["04018E13211264C8"] = true, ["3C01CDE11F3550CE"] = true,
        ["849096680F879F41"] = true, ["617DEE7EADF9B4E4"] = true, ["4014084A72F4F532"] = true,
        ["CBA36F16F60127AB"] = true, ["150551C453EA7AF1"] = true, ["16F688DD327AB1AF"] = true,
        ["8B19306E7F81E808"] = true, ["C141C11066A12B8F"] = true, ["16D9C21E0562FBFB"] = true,
        ["A7CF530F0F0C474F"] = true, ["A81503572F836490"] = true, ["00A7CA802D95CF65"] = true,
        ["60484B4C8192A3B9"] = true, ["E3B9AC6FEE19E020"] = true, ["B2C77AE94D15791C"] = true,
        ["8CC3B15E89B87F37"] = true, ["9FAFF57301B2D64B"] = true, ["7B9AE43FD3812ABC"] = true,
        ["0579851101E049D1"] = true, ["F66D786383A564C6"] = true, ["75A05266990C8F4B"] = true,
        ["B232025905F80B59"] = true, ["41DB242711A2662C"] = true, ["B583B1BEC277B731"] = true,
        ["785067786233950A"] = true, ["32AB66A590F10B28"] = true, ["DD7F9E77506B9B78"] = true,
        ["CC163C23E5B4C53A"] = true, ["3B07B997653A57C7"] = true, ["16CE78044EED2B21"] = true,
        ["60B6B703517AE350"] = true, ["4F1EA219DAA1FD01"] = true, ["B6F798137791350D"] = true,
        ["886820B8B82C3E9E"] = true, ["15E27C8DD4E7B55B"] = true, ["261B04D6FAF12141"] = true,
        ["6C1530B04FACC889"] = true, ["09DF2A8FEA549FC7"] = true, ["2B85548FF876EBAC"] = true,
        ["00B008B15630F9F8"] = true, ["89123293AF13E8B0"] = true, ["F5D268E5D381D898"] = true,
        ["A2EEE55DE09E0892"] = true, ["DA416CD962204047"] = true, ["4543FAFF6B46C0C7"] = true,
        ["D9FAD6DC1C50C60C"] = true, ["397755239C9BED8E"] = true, ["2FF03F5EA4157F80"] = true,
        ["5B60C3986164BFBB"] = true,
        -- seen as a "suspect" in game, not in the catalog (found by the foot suspect log line)
        ["90672F82474E460F"] = true, -- dog (2026-12-11)
        ["ED4418E4994E2A59"] = true, -- animal marked as a suspect in the screenshot (2026-12-12, group 0x9BA3F8C6)
    }
    C.FOOT_LEVEL_M = 2.5 -- a person stands about level with the officer (not on a roof)

    C.FOOT_PLACE_LEVEL_M = 1.8 -- relative to the verified street height, including the ped's centre offset
    -- people already dealt with (stopped and let go): uninvolved from then on, never picked again as a suspect
    V.done_people = {} :: { [string]: boolean }

    -- A person, not an animal, standing on their feet at street level, not dealt with before (2026-12-14: a woman in a bush
    -- and a person on a roof were marked as suspects). `ref_z`: the height of a person standing on the street at the place
    -- (probed, V.street_at; the catalog z of a place can be its roof), else the officer's own.
    function V.is_person(me: string, h: string, ref_z: number?): boolean
        local ok_m, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
        if ok_m and type(model) == "string" and C.ANIMAL_MODELS[string.upper(string.sub(model, 3))] then
            return false
        end
        if V.done_people[h] then
            return false
        end
        local ok_f, on_foot = call("PED::IS_PED_ON_FOOT", "h->b", h) -- verified; false for anyone sitting in a car, on a bike, in a boat
        if ok_f and on_foot ~= true then
            return false
        end
        local ok_r, ragdoll = call("PED::IS_PED_RAGDOLL", "h->b", h) -- verified; lying around / falling is not a suspect
        if ok_r and ragdoll == true then
            return false
        end
        local _, _, mz = M.pos(me)
        local _, _, hz = M.pos(h)
        local ref = if ref_z ~= nil then ref_z else mz
        if ref ~= nil and hz ~= nil and math.abs((hz :: number) - (ref :: number)) > C.FOOT_LEVEL_M then
            return false
        end
        return true
    end
    -- a person for the call exists (picked from the people around, or made by lib/leonida_responder/suspects/suspect.luau)
    function V.foot_found(me: string, kind: any, best: string)
        local _, bm = call("ENTITY::GET_ENTITY_MODEL", "h->u64", best)
        local _, bg = call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32", best)
        local _, _, bz = M.pos(best)
        local _, _, mz = M.pos(me)
        log(string.format("foot suspect: model %s, group 0x%08X, z %.2f (officer %.2f)", tostring(bm),
            if type(bg) == "number" then bg % 0x100000000 else 0, bz or 0, mz or 0))
        local forced = V.force_mood ~= nil -- begin_stop uses it up
        begin_stop(kind, best, best, "locate")
        local s = M.stop() :: Stop
        s.foot = true
        V.foot_record(s.record, kind)
        -- a guilty or scared person may run (forced by the test call "Shoplifter runs")
        s.foot_flee = s.mood == "flee_early" -- forced by the test call: runs at 11 m
        if not forced and V.foot_flee_will ~= nil and V.mind_new ~= nil then -- a test mood stays as chosen
            V.mind_new(s, V.foot_flee_will(s.record)) -- otherwise stress decides (lib/leonida_responder/suspects/mind.luau)
        end
        hint(string.upper(kind.title), "Suspect marque en rouge. Approchez-vous d'eux a pied.", 7)
        if kind.other_party and V.party_begin ~= nil then V.party_begin(s, me, kind) end -- suspects/other_party.luau
    end

    function V.find_foot_suspect(me: string, kind: any, place: any?): boolean
        if V.nearby_peds_broken then
            return false
        end
        local taken: { [string]: boolean } = {}
        if V.partner ~= nil then
            taken[(V.partner :: any).ped] = true
        end
        for _, p in M.prisoners() do
            taken[p.ped] = true
        end
        local best, best_score = nil, math.huge
        local street = V.foot_street_z(me, place)
        if street == nil then
            return false
        end
        local max_place_dist = if kind.id == "shoplift" then 30 else C.FOOT_PLACE_M
        local seen = 0
        for _, h in V.nearby_peds(me) do
            if h ~= me and not taken[h] and not V.calmed[h] and not is_dead(h) and vehicle_of(h) == nil
                and not is_cop_quiet(h) and V.is_person(me, h, street) then
                seen += 1
                local d = dist_between(me, h)
                -- someone who stands rooted to the spot (a scenario person, one hiding in the greenery) is the last choice
                local idle = if M.speed(h) < 0.3 then 30 else 0
                if place ~= nil then
                    local hx, hy = M.pos(h)
                    if hx ~= nil and d >= C.FOOT_PICK_MIN_M then
                        local dp = math.sqrt(((hx :: number) - place.x) ^ 2 + ((hy :: number) - place.y) ^ 2)
                        local sc = dp + rand() * 10 + idle
                        if dp <= max_place_dist and sc < best_score then
                            best, best_score = h, sc
                        end
                    end
                elseif d >= C.FOOT_PICK_MIN_M and d <= C.FOOT_PICK_MAX_M then
                    local sc = math.abs(d - 35) + rand() * 25 + idle
                    if sc < best_score then
                        best, best_score = h, sc
                    end
                end
            end
        end
        log(string.format("foot search: %d people on foot, suspect %s%s", seen, if best ~= nil then "yes" else "no",
            if place ~= nil and best ~= nil then string.format(", about %.0f m from the place", best_score) else ""))
        if best == nil then
            return false
        end
        V.foot_found(me, kind, best)
        return true
    end

    local function reset_rate(s: Stop)
        if s.flee_rate then
            s.flee_rate = false
            call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", s.driver, 1.0)
        end
    end

    -- the person stops when the officer is close and on foot
    function V.foot_contact(s: Stop, me: string)
        reset_rate(s)
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", s.driver, false, false)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", s.driver, true, true)
        V.keep_driver(s.driver, true)
        s.stage = "stopped"
        s.timer = 99 -- make the TALK prompt on the next check
        s.mind = nil
        log("foot stop: contact, mood " .. tostring(s.mood))
        hint("ARRETER", s.record.name .. " s'arrete. Parlez-leur (" .. ctl("stop") .. " ou PARLER).", 5)
        if V.opener ~= nil then
            hint(string.upper(s.record.name), V.opener(s.record), 5)
        end
    end

    -- every tick for a stop on foot; the main update_stop does the rest
    -- Foot chase (user-approved experiment 2026-12-11, untested): TASK_FLEE_PED "h,h,i32,u64->"
    -- (research signature). Any error switches V.ai group "footflee" off and the person just stays.
    C.FOOT_FLEE_START_M = 11 -- the person bolts when the officer gets this close
    C.FOOT_CATCH_M = 3.0 -- caught when the officer on foot is this close
    C.FOOT_ESCAPE_M = 150
    C.FOOT_CHASE_S = 80
    C.FOOT_NEAR_KEEP_M = 45 -- while the officer is this close the chase is not closed as "got away" (2026-12-14: it was, after 80 s, with the officer 10 m behind a walking suspect)
    C.FOOT_CHASE_MAX_S = 300
    -- 2026-12-14: the person only WALKED away; 0-3 all walked (2026-12-17 log). p2 of TASK_FLEE_PED (h,h,i32,u64->) has an
    -- unverified meaning: 18 is what a game script passes on foot (dirtracermallrobbery, user-approved 2026-12-17). No run
    -- (speed above C.FOOT_RUN_MPS; a walk is about 1.4 m/s): TASK::SET_PED_DESIRED_MOVE_BLEND_RATIO every tick (user-approved
    -- 2026-12-17), then PED::SET_PED_MOVE_RATE_OVERRIDE (verified, h,f32->) speeds the walk up, logged as an ERROR.
    C.FOOT_FLEE_STYLE = 18
    C.FOOT_BLEND = 3.0 -- move blend ratio: 1 walk, 2 run, 3 sprint
    C.FOOT_RUN_MPS = 3.0
    C.FOOT_STYLE_S = 2.0 -- the flee order gets this long to make the person run
    C.FOOT_REISSUE_S = 8 -- the flee order is repeated this often
    C.FOOT_MOVE_RATE = 1.7

    local function ped_speed(h: string): number
        local ok, v = call("ENTITY::GET_ENTITY_SPEED", "h->f32", h)
        return if ok and type(v) == "number" then v else 0
    end

    local function flee_task(s: Stop, me: string): boolean
        return V.ai("footflee", "TASK::TASK_FLEE_PED", "h,h,i32,u64->", s.driver, me, C.FOOT_FLEE_STYLE, 0)
    end

    -- first order to run. false = the flee task is not available (the person stays)
    function V.foot_flee_start(s: Stop, me: string): boolean
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", s.driver, true, true)
        V.keep_driver(s.driver, true)
        -- "keep" blocks reactions to events; the flee order itself needs none, but a blocked ped may only shuffle off
        V.ai("keep", "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", s.driver, false)
        s.flee_since, s.flee_top, s.flee_again, s.flee_runs, s.flee_rate, s.flee_blend = 0, 0, 0, false, false, false
        local ok = flee_task(s, me)
        log(string.format("foot flee: order given, style %d, %s", C.FOOT_FLEE_STYLE, tostring(ok)))
        return ok
    end

    -- every tick while the person runs: watch the speed, speed a walk up, repeat the order
    function V.foot_flee_tick(s: Stop, me: string, dt: number)
        if s.flee_since == nil then -- a chase restored after a script reload has no flee state yet
            s.flee_since, s.flee_top, s.flee_again, s.flee_runs, s.flee_rate = 0, 0, 0, false, false
        end
        s.flee_since += dt
        s.flee_again += dt
        local v = ped_speed(s.driver)
        if v > s.flee_top then
            s.flee_top = v
        end
        if not s.flee_runs and not s.flee_rate and s.flee_top >= C.FOOT_RUN_MPS then
            s.flee_runs = true
            log(string.format("foot flee: style %d%s makes %s run (%.1f m/s)", C.FOOT_FLEE_STYLE,
                if s.flee_blend then " + move blend" else "", s.record.name, s.flee_top))
        end
        if not s.flee_runs and not s.flee_blend and s.flee_since >= C.FOOT_STYLE_S then
            s.flee_blend, s.flee_since, s.flee_top = true, 0, 0
            log(string.format("foot flee: only %.1f m/s with style %d, adding move blend %.1f", v, C.FOOT_FLEE_STYLE, C.FOOT_BLEND))
        end
        if s.flee_blend and not s.flee_rate then
            V.ai("footblend", "TASK::SET_PED_DESIRED_MOVE_BLEND_RATIO", "h,f32->", s.driver, C.FOOT_BLEND)
        end
        if not s.flee_runs and not s.flee_rate and s.flee_blend and s.flee_since >= C.FOOT_STYLE_S then
            s.flee_rate = true
            local ok = V.ai("footrate", "PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", s.driver, C.FOOT_MOVE_RATE)
            log(string.format("foot flee ERROR: no run with style %d (%.1f m/s), fallback move rate x%.1f (%s)",
                C.FOOT_FLEE_STYLE, v, C.FOOT_MOVE_RATE, tostring(ok)))
        end
        if s.flee_again >= C.FOOT_REISSUE_S then
            s.flee_again = 0
            flee_task(s, me)
        end
    end

    function V.update_foot_stop(s: Stop, me: string, dt: number, d: number)
        if (s :: any).party ~= nil then V.party_tick(s, me, dt) end
        local bolt = false
        if s.stage == "locate" then
            if s.foot_flee and d <= C.FOOT_FLEE_START_M then
                bolt = true
            elseif s.mind ~= nil and V.mind_tick ~= nil then
                bolt = V.mind_tick(s, me, dt, d, false)
            end
        end
        if bolt then
            s.foot_flee = false
            s.mind = nil
            if V.foot_flee_start(s, me) then
                s.stage, s.timer, s.ai_timer = "foot_chase", 0, 0
                s.record.evaded = true
                log("foot chase: " .. s.record.name .. " runs")
                hint("POURSUITE A PIED", s.record.name .. " est en marche ! Poursuivez-les a pied.", 6)
                return
            end
            log("foot chase: flee task unavailable, the person stays")
        end
        if s.stage == "foot_chase" then
            -- the person got into a car and drives it (seen 2026-12-17): from here it is a car pursuit
            local car = vehicle_of(s.driver)
            if car ~= nil and M.driver_of(car) == s.driver then
                V.foot_to_car(s, me, car)
                return
            end
            s.timer += dt
            V.foot_flee_tick(s, me, dt)
            if d <= C.FOOT_CATCH_M and vehicle_of(me) == nil then
                hint("POURSUITE A PIED", "Tu as attrape " .. s.record.name .. ".", 4)
                V.foot_contact(s, me)
            elseif not s.flee_runs and s.flee_rate and s.flee_since >= C.FOOT_STYLE_S and s.flee_top < 0.8 and d <= 20 then
                -- the person does not move at all although the order is given: the chase is over, they give up
                log("foot flee: the person stands still, gives up")
                hint("POURSUITE A PIED", s.record.name .. " abandonne.", 4)
                V.foot_contact(s, me)
            elseif d > C.FOOT_ESCAPE_M or (s.timer > C.FOOT_CHASE_S and d > C.FOOT_NEAR_KEEP_M) or s.timer > C.FOOT_CHASE_MAX_S then
                log(string.format("foot flee: got away, %.0f m, %.0f s, best speed %.1f m/s", d, s.timer, s.flee_top or 0))
                hint("DISPATCH", s.record.name .. " s'est enfui. Appel ferme.", 5)
                M.add_xp(-15, "le suspect s'est enfui")
                if V.bolo_add ~= nil then V.bolo_add(s, "foot") end -- warrant and BOLO (suspects/bolo.luau)
                M.clear_stop(true)
            end
            return
        end
        if s.stage == "locate" then
            if d <= C.FOOT_CONTACT_M and vehicle_of(me) == nil then
                V.foot_contact(s, me)
            elseif s.timer > 240 and d > C.FOOT_NEAR_KEEP_M then
                hint("DISPATCH", "Trop lentement, la personne est partie. Appel ferme.", 5)
                M.clear_stop(true)
            end
        end
        -- "stopped": prompt upkeep is shared with car stops (main update_stop)
    end

    function V.foot_to_car(s: Stop, me: string, car: string)
        reset_rate(s)
        s.foot, s.foot_flee, s.mind = false, false, nil
        s.vehicle = car
        s.max_v, s.boxed_timer, s.lost_timer = 0, 0, 0
        s.record.stolen = true -- not their car
        if V.plate_of ~= nil then
            s.record.plate = V.plate_of(car)
        end
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
        V.keep_driver(s.driver, true)
        log("foot chase: " .. s.record.name .. " took a car, vehicle pursuit")
        M.start_pursuit(s, me)
    end

    -- a stop on foot ends: the person goes back to their own business
    function V.release_foot(s: Stop)
        V.done_people[s.driver] = true
        if valid(s.driver) and not is_dead(s.driver) then
            reset_rate(s)
            V.keep_driver(s.driver, false)
            call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", M.handle_buf(s.driver))
        end
    end

    function V.foot_answer(r: Record, q: number): string
        local tell = if r.nervous then " (avoids eye contact)" else ""
        if q == 1 then
            if r.crime == "disturbance" and r.honest then
                return "C'est ce type qui a commence, je me defends juste."
            elseif r.crime == "suspicious" then
                return pick({ "J'attends juste un ami.", "Je cherche ma voiture.", "Faire une promenade." }) .. tell
            end
            return pick({ "Rien, officier.", "Je marche juste.", "Je m'occupe de mes propres affaires." }) .. tell
        elseif q == 2 then
            if r.bac >= 0.05 then
                local slur = " (probleme d'elocution, odeur d'alcool)"
                return (if r.honest then "Quelques verres au bar, et alors ?" else "Pas une goutte.") .. slur
            end
            return "Non, officier."
        elseif q == 3 then
            if r.carry ~= nil and r.carry.theft then
                return (if r.honest then "... J'allais payer pour ca." else "Non ! Verifiez les cameras.") .. tell
            end
            return "Non, je n'ai rien pris."
        end
        if r.carry ~= nil and r.honest then
            return "... j'ai " .. r.carry.text .. "."
        end
        return "Non, rien." .. tell
    end

    local function dialog(title: string, rows: { any }, opts: any): (boolean, string?)
        if V.radio_dialog ~= nil then return V.radio_dialog(title, rows, opts) end
        return GameUI.menu(rows, opts)
    end

    function V.foot_questions_menu(s: Stop)
        if M.stop() ~= s or V.talk_open then
            return
        end
        local rows: { any } = table.clone(C.FOOT_QUESTIONS)
        table.insert(rows, "Retour")
        local ok, err = dialog("QUESTIONS", rows, {
            valid = function() return M.stop() == s and s.stage == "stopped" end,
            on_select = function(index: number)
                V.talk_open = false
                if M.stop() ~= s then
                    return
                end
                if index <= #C.FOOT_QUESTIONS then
                    hint(string.upper(s.record.name), V.foot_answer(s.record, index), 7)
                    V.menu_next = function()
                        V.foot_questions_menu(s)
                    end
                else
                    V.menu_next = function()
                        V.open_foot_menu(s)
                    end
                end
            end,
            on_cancel = function()
                V.talk_open = false
                V.menu_next = function()
                    V.open_foot_menu(s)
                end
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("foot questions menu: " .. tostring(err))
        end
    end

    function V.foot_citation_menu(s: Stop)
        if M.stop() ~= s or V.talk_open then
            return
        end
        local rows: { any } = {}
        for _, o in C.FOOT_OFFENSES do
            table.insert(rows, string.format("%s ($%d)", o.text, o.fine))
        end
        table.insert(rows, "Retour")
        local ok, err = dialog("CONTRAVENTION", rows, {
            valid = function() return M.stop() == s and s.stage == "stopped" end,
            on_select = function(index: number)
                V.talk_open = false
                if M.stop() ~= s then
                    return
                end
                local o = C.FOOT_OFFENSES[index]
                if o ~= nil then
                    finish_with_citation(s, o)
                end
                V.menu_next = function()
                    V.open_foot_menu(s)
                end
            end,
            on_cancel = function()
                V.talk_open = false
                V.menu_next = function()
                    V.open_foot_menu(s)
                end
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("foot citation menu: " .. tostring(err))
        end
    end

    -- the actions of a stop on foot, as { label, run, page } (page: the in-car computer's own page for a sub menu)
    function V.foot_actions(s: Stop): { any }
        local r = s.record
        local actions: { any } = {
            { "Demander les papiers", function()
                r.checked = true
                hint("VERIFICATION D'IDENTITE", V.id_text(r), 12)
                V.show_license(r, s.driver)
                V.radio_id(r)
            end },
            { "Poser des questions", function()
                V.menu_next = function()
                    V.foot_questions_menu(s)
                end
            end },
            { "Test d'alcoolemie", function()
                V.breath_test(r)
            end },
            { "Test de depistage", function()
                V.drug_test(r)
            end },
            { "Palper la personne", function()
                V.frisk(r)
            end },
            { "Dresser une contravention", function()
                V.menu_next = function()
                    V.foot_citation_menu(s)
                end
            end },
            { if s.cuffed then "Placer en garde a vue" else "Arreter", function()
                if s.cuffed then
                    finish_with_arrest(s)
                else
                    V.cuff(s)
                    V.menu_next = function()
                        V.open_foot_menu(s)
                    end
                end
            end },
            { if s.ticketed then "Terminer et laisser repartir" else "Laisser repartir", function()
                finish_with_release(s)
            end },
        }
        if s.cuffed then
            table.insert(actions, { "Demander un transport de detenus", function()
                V.arrest_to_transport(s)
            end })
            table.insert(actions, { "Retirer les menottes", function()
                V.uncuff(s)
                V.menu_next = function() V.open_foot_menu(s) end
            end })
        elseif V.follow_label ~= nil then
            table.insert(actions, { V.follow_label(s), function()
                V.follow_toggle(s)
                V.menu_next = function() V.open_foot_menu(s) end
            end })
        end
        local list = {}
        for _, a in actions do
            local page = if a[1] == "Poser des questions" then "questions" elseif a[1] == "Dresser une contravention" then "tickets" else nil
            table.insert(list, { label = a[1], run = a[2], page = page, enabled = true })
        end
        return list
    end

    -- the talk menu of a stop on foot
    function V.open_foot_menu(s: Stop)
        if M.stop() ~= s or s.stage ~= "stopped" or V.talk_open then
            return
        end
        -- "stall": the first try is waved off
        if s.mood == "stall" and not s.mood_done then
            s.mood_done = true
            hint(string.upper(s.record.name), "\"Je n'ai pas besoin de te parler.\" Demandez a nouveau, fermement.", 5)
            return
        end
        local actions = {}
        for _, a in V.foot_actions(s) do table.insert(actions, { a.label, a.run }) end
        local rows: { any } = {}
        for _, a in actions do
            table.insert(rows, a[1])
        end
        local ok, err = dialog("CONTROLE CITOYEN", rows, {
            valid = function() return M.stop() == s and s.stage == "stopped" end,
            reopen = function() V.open_foot_menu(s) end,
            on_select = function(index: number)
                V.talk_open = false
                if M.stop() ~= s then
                    return
                end
                local a = actions[index]
                if a ~= nil then
                    a[2]()
                end
            end,
            on_cancel = function()
                V.talk_open = false
            end,
        })
        if ok then
            V.talk_open = true
        else
            log("foot talk menu: " .. tostring(err))
        end
    end
end
