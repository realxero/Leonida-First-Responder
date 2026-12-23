-- Leonida First Responder: driver types on top of the mood (V.roll_mood) and the persona (talk.luau). A type only changes how
-- a driver flees and gives up; drawing a gun or attacking stays in lib/leonida_responder/suspects/armed.luau.
-- Only verified or already user-approved natives (the TASK_VEHICLE_DRIVE_TO_COORD of the flee code). Untested in game.

type Stop = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, valid = M.log, M.hint, M.call, M.valid
    local vehicle_of, dist_between, pos, rand = M.vehicle_of, M.dist_between, M.pos, M.rand

    C.TYPE_CHANCE = 0.6 -- share of drivers with a type, among those whose mood has one
    C.TYPE_DAMAGED = 0.93 -- body health (0..1 in this game) under which the stubborn driver gives in
    C.TYPE_TEASE_S = 8 -- the loudmouth rolls along next to the patrol car this long
    C.TYPE_TEASE_V = 9.0
    C.TYPE_AWAY_M = 12 -- the pro runs once the officer is this far from the car again
    -- runner: pro / runaway bail out on foot, so only for guilty drivers without a gun
    C.TYPES = {
        coward = { persona = "panicked", moods = { "flee_early" } },
        hothead = { persona = "annoyed", moods = { "flee_late", "stall", "comply" } },
        gambler = { persona = "cocky", moods = { "flee_early", "flee_late" } },
        pro = { persona = "polite", moods = { "comply" }, runner = true },
        drunk = { persona = "drunk", moods = { "flee_early", "stall", "comply" } },
        loudmouth = { persona = "cocky", moods = { "flee_early" } }, -- the officer is in the car then
        runaway = { persona = "panicked", moods = { "comply" }, runner = true },
        stubborn = { persona = "annoyed", moods = { "stall", "comply" } },
        maniac = { persona = "chatty", moods = { "flee_early" } },
        clever = { persona = "polite", moods = { "flee_early", "flee_late" } },
    }

    local function pool(mood: string, drunk: boolean, runner_ok: boolean): { string }
        local list = {}
        for id, def in C.TYPES do
            if table.find(def.moods, mood) and (id ~= "drunk" or drunk) and (not def.runner or runner_ok) then
                table.insert(list, id)
            end
        end
        table.sort(list)
        return list
    end
    assert(table.concat(pool("comply", false, false), ",") == "hothead,stubborn"
        and table.find(pool("flee_early", true, false), "drunk") ~= nil, "driver types: pool")

    function V.roll_type(s: Stop)
        local r = s.record
        local forced = V.force_type
        V.force_type = nil
        local drunk = (r.bac or 0) >= C.LEGAL_BAC
        local guilty = r.warrant == true or r.stolen == true or r.contraband ~= nil or r.carry ~= nil
        local list = pool(s.mood, drunk, guilty and not V.is_armed(r))
        s.stype = forced or (if #list > 0 and rand() < C.TYPE_CHANCE then list[math.floor(rand() * #list) % #list + 1] else nil)
        if s.stype == nil then
            return
        end
        if s.stype == "drunk" and not drunk then
            r.bac, r.dui = 0.14, true -- test call
        end
        r.persona = C.TYPES[s.stype].persona
        log("suspect type: " .. s.stype)
    end

    function V.type_pursuit(s: Stop)
        local line = ({ coward = "(crie) Ne tirez pas ! Laissez-moi tranquille !", maniac = "(eclate de rire et accelere)",
            loudmouth = "C'est tout ce que votre voiture peut faire ?" })[s.stype or ""]
        if line ~= nil then
            hint(string.upper(s.record.name), line, 5)
        end
    end

    function V.type_reckless(s: Stop): boolean
        return s.stype == "gambler" -- never brakes for cars
    end

    -- extra speed limit of a fleeing car (applied by V.flee_brake)
    function V.type_cap(s: Stop, me: string, dt: number): number
        if s.spike_hit then return 15 end
        if s.stype == "loudmouth" then
            local left = s.tease_left or C.TYPE_TEASE_S
            if left > 0 and vehicle_of(me) ~= nil and dist_between(me, s.vehicle) < C.SPOT_M then
                s.tease_left = left - dt
                return C.TYPE_TEASE_V
            end
        elseif s.stype == "drunk" then
            s.brake_in = (s.brake_in or 6) - dt
            if s.brake_in <= -1.2 then
                s.brake_in = 6 + rand() * 6
            end
            if s.brake_in <= 0 then
                return 8
            end
        end
        return math.huge
    end

    -- short detours from the flee task: { every, lasts } seconds. Off since 2026-12-17: their target
    -- points were not on the road. Old: drunk 3/1.5, maniac 8/4, clever 14/5, hothead 8/3
    local MOVES: { [string]: { number } } = {}

    function V.type_drive(s: Stop, me: string, dt: number, v: number)
        local m = MOVES[s.stype or ""]
        if m == nil then
            return
        end
        if (s.move_left or 0) > 0 then
            s.move_left -= dt
            -- DRIVE_TO stops at its target: hand back to the flee task before the car gets there
            local cx, cy = pos(s.vehicle)
            if s.move_left <= 0 or (cx ~= nil and ((s.move_x - cx) ^ 2 + (s.move_y - cy) ^ 2) < 15 * 15) then
                s.move_left = 0
                s.ai_ok = V.flee(s.vehicle, s.driver, me, 0, true)
            end
            return
        end
        s.move_wait = (s.move_wait or m[1]) - dt
        if s.move_wait > 0 or v < 8 then
            return
        end
        s.move_wait = m[1]
        local x, y, z = pos(s.vehicle)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", s.vehicle)
        if x == nil or not ok or type(fx) ~= "number" or type(fy) ~= "number" then
            return
        end
        s.move_side = -(s.move_side or 1)
        local tx, ty
        if s.stype == "drunk" then
            tx, ty = V.pull_target(x, y, fx, fy, 30, 7 * s.move_side)
        elseif s.stype == "clever" then
            tx, ty = V.pull_target(x, y, fx, fy, 30, 60 * s.move_side)
        elseif s.stype == "maniac" then
            local a = rand() * 2 * math.pi
            tx, ty = (x :: number) + math.cos(a) * 60, (y :: number) + math.sin(a) * 60
        else -- hothead: at the patrol car, aiming past it
            local px, py = pos(me)
            if vehicle_of(me) == nil or px == nil or dist_between(me, s.vehicle) > 25 then
                return
            end
            local dx, dy = (px :: number) - (x :: number), (py :: number) - (y :: number)
            local len = math.max(1, math.sqrt(dx * dx + dy * dy))
            tx, ty = (px :: number) + dx / len * 10, (py :: number) + dy / len * 10
        end
        if V.ai("types", "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
            s.driver, s.vehicle, tx, ty, z :: number, if s.stype == "drunk" then 20.0 else C.FLEE_SPEED, 1, 0,
            C.STYLE_FLEE, 4.0, 12.0) then
            s.move_left, s.move_x, s.move_y = m[2], tx, ty
        end
    end

    -- the coward gives up at the officer's first shot
    function V.type_scared(s: Stop, d: number): boolean
        return s.stype == "coward" and V.last_shot ~= nil and M.clock() - (V.last_shot :: number) < 1 and d < C.SHOT_RANGE_M
    end

    local function damaged(veh: string): boolean
        local ok, hp = call("VEHICLE::GET_VEHICLE_BODY_HEALTH", "h->f32", veh)
        return ok and type(hp) == "number" and (if hp > 1.5 then hp / 1000 else hp) < C.TYPE_DAMAGED
    end

    -- does a boxed-in car give up?
    function V.type_boxed_ok(s: Stop): boolean
        local ok = s.stype ~= "gambler" and (s.stype ~= "stubborn" or damaged(s.vehicle))
        if not ok and not s.boxed_told then
            s.boxed_told = true
            hint("PURSUIT", s.record.name .. " n'abandonnera pas pendant que la voiture roule. Enfoncez-le jusqu'a ce qu'il soit endommage.", 7)
        end
        return ok
    end

    -- the stubborn driver ignores "get out" while the car has no damage (cuffing still works)
    function V.type_stays_in(s: Stop): boolean
        return s.stype == "stubborn" and not s.driver_out and valid(s.vehicle) and not damaged(s.vehicle)
    end

    -- every tick of a stopped car
    function V.type_stopped(s: Stop, me: string, dt: number, d: number)
        local t = s.stype
        if (t ~= "hothead" and t ~= "runaway" and t ~= "pro") or s.type_done or s.driver_out or s.cuffed
            or s.compliant or V.talk_open or V.is_armed(s.record) or (s.mood == "flee_late" and not s.mood_done) then
            return -- a hothead who is about to floor it does that first and gets out once stopped again
        end
        if t == "pro" then
            -- waits for a good moment: the officer was at the car and turns away or gets back into theirs
            if d <= C.FLOOR_IT_M and vehicle_of(me) == nil then
                s.pro_seen = true
                return
            elseif not s.pro_seen or (d <= C.TYPE_AWAY_M and vehicle_of(me) == nil) then
                return
            end
        elseif d > C.ARMED_ACT_M then
            return
        end
        s.type_t = (s.type_t or 0) + dt
        if s.type_t < (if t == "pro" then 0.5 else 2) then
            return
        end
        s.type_done = true
        if t == "hothead" then
            V.order_out(s)
            hint(string.upper(s.record.name), "(sort) Quel est ton probleme ? N'avez-vous pas de vrais criminels a poursuivre ?", 6)
        else
            V.bail_out(s, me)
        end
    end
end
