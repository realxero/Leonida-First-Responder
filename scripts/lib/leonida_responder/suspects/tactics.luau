-- Leonida First Responder: pursuit tactics, called every tick of a vehicle pursuit (stage "pursuit").
--
--  * Spike strips: a car on burst tyres (s.spike_hit, set by renforts/roadblock.luau) limps on for a few seconds,
--    is brought to a halt, and then the driver either gives up or, if they have something to hide and no gun,
--    bails out and runs (V.bail_out, the same foot chase as the "pro" and "runaway" types).
--  * PIT maneuver: the player's car hits the suspect car and the suspect car turns sideways and loses speed within
--    a moment of the contact -> credited once per pursuit (XP), and the driver may give up on the spot.
--  * Backup: a pursuit that goes on with no chase unit gets one from dispatch after C.TACTIC_BACKUP_S.
--  * The helicopter keeps track: while the air unit is in flight, losing sight of the suspect does not end the call.
-- A give-up sets s.tactic_stop; the pursuit code in leonida_responder.luau then halts the car as for a boxed-in car.
-- Natives: HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY (h,h,b->b) and CLEAR_ENTITY_LAST_DAMAGE_ENTITY (h->), as the gta6-mod-team
-- notes advise over watching health; the rest is already used by the mod. Untested in game.
type Stop = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, rand = M.log, M.hint, M.call, M.rand
    local vehicle_of, speed, dist_between, add_xp = M.vehicle_of, M.speed, M.dist_between, M.add_xp

    C.TACTIC_SPIKE_WAIT_S = { 3, 7 } -- a spiked car limps on this long before it is stopped
    C.TACTIC_BAIL_SPIKE = 0.6 -- chance a driver with something to hide runs after spikes...
    C.TACTIC_BAIL_PIT = 0.4 -- ...after a PIT...
    C.TACTIC_BAIL_WRECK = 0.3 -- ...and when the car is disabled
    C.TACTIC_PIT_GIVE_UP = 0.5 -- chance a spun-out driver gives up at once (not the gambler or the stubborn)
    C.TACTIC_PIT_TURN = 60 -- degrees the suspect car must turn within C.TACTIC_PIT_WINDOW_S of the contact
    C.TACTIC_PIT_WINDOW_S = 2.5
    C.TACTIC_PIT_XP = 25
    C.TACTIC_BACKUP_S = 35 -- a pursuit this long with no chase unit gets one
    -- the pursuit director (Phase 2): a long chase wears the driver down, and losing sight is announced
    C.TACTIC_TIRED_S = 150 -- from this long on, the driver may give up...
    C.TACTIC_TIRED_EVERY_S = 20 -- ...rolled this often...
    C.TACTIC_TIRED_CHANCE = 0.12 -- ...with this chance, growing by C.TACTIC_TIRED_STEP each roll
    C.TACTIC_TIRED_STEP = 0.06
    C.TACTIC_LOST_WARN_S = 4 -- out of sight this long: "you are losing them"

    local function yaw(h: string): number?
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", h)
        if not ok or type(fx) ~= "number" or type(fy) ~= "number" or (fx == 0 and fy == 0) then return nil end
        return math.deg(math.atan2(fy, fx))
    end

    local function turned(a: number, b: number): number
        local d = math.abs(a - b) % 360
        return if d > 180 then 360 - d else d
    end

    local function has_something_to_hide(s: Stop): boolean
        local r = s.record
        return (r.warrant == true or r.stolen == true or r.contraband ~= nil or r.carry ~= nil) and not V.is_armed(r)
    end

    -- run or give up; the car must be slow for the driver to get out
    local function end_run(s: Stop, me: string, bail_chance: number, why: string)
        if has_something_to_hide(s) and rand() < bail_chance and V.bail_out ~= nil then
            if speed(s.vehicle) > 5 then
                -- out of a moving car only once it has slowed down (or after 5 s)
                call("VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", s.vehicle, 6.0, 3, false, false)
                s.tactic.bail_wait = 0
                log("tactics: driver will bail out once slow (" .. why .. ")")
                return
            end
            log("tactics: driver bails out (" .. why .. ")")
            s.tactic_bailed = true
            V.bail_out(s, me)
        else
            log("tactics: driver gives up (" .. why .. ")")
            s.tactic_stop = true
        end
    end

    local function chase_unit_active(): boolean
        for _, b in V.backups or {} do
            if b.task == "chase" or b.task == "chase2" then return true end
        end
        return false
    end

    -- s.tactic: per-pursuit state, made on the first tick
    function V.update_tactics(s: Stop, me: string, dt: number, v: number)
        local t = s.tactic
        if t == nil then
            t = { age = 0, backup_done = false, pit_done = false, told_air = false }
            s.tactic = t
        end
        t.age += dt
        if s.tactic_stop or s.tactic_bailed then return end

        -- losing sight: say so once, while there is still time (C.PURSUIT_LOST_S ends the chase)
        if (s.lost_timer or 0) >= C.TACTIC_LOST_WARN_S then
            if not t.lost_warned then
                t.lost_warned = true
                local left = math.max(0, math.floor((C.PURSUIT_LOST_S or 12) - s.lost_timer + 0.5))
                hint("PURSUIT", string.format("Vous perdez le suspect de vue ! Rattrapez-le dans les %d secondes.", left), 4)
            end
        elseif (s.lost_timer or 0) == 0 then
            t.lost_warned = false
        end

        -- fatigue: a long chase ends with a driver who has had enough (not the stubborn, who never quit)
        if t.age >= C.TACTIC_TIRED_S and (s :: any).stype ~= "stubborn" then
            t.tired_t = (t.tired_t or 0) + dt
            if t.tired_t >= C.TACTIC_TIRED_EVERY_S then
                t.tired_t = 0
                t.tired_n = (t.tired_n or 0) + 1
                if rand() < C.TACTIC_TIRED_CHANCE + C.TACTIC_TIRED_STEP * (t.tired_n - 1) then
                    hint("PURSUIT", "Le conducteur semble a bout et ralentit.", 4)
                    end_run(s, me, C.TACTIC_BAIL_WRECK, "worn out")
                    return
                end
            end
        end
        if t.bail_wait ~= nil then
            t.bail_wait += dt
            if v < 4 or t.bail_wait > 5 then
                t.bail_wait = nil
                s.tactic_bailed = true
                log("tactics: driver bails out")
                V.bail_out(s, me)
            end
            return
        end

        -- spikes: limp on, then halt, then run or give up
        if s.spike_hit then
            if t.spike_wait == nil then
                local lo, hi = C.TACTIC_SPIKE_WAIT_S[1], C.TACTIC_SPIKE_WAIT_S[2]
                t.spike_wait, t.spike_t = lo + rand() * (hi - lo), 0
            end
            t.spike_t += dt
            if t.spike_t >= t.spike_wait then
                if not t.spike_halted then
                    t.spike_halted = true
                    call("VEHICLE::BRING_VEHICLE_TO_HALT", "h,f32,i32,b,b->", s.vehicle, 6.0, 3, false, false)
                    hint("PURSUIT", "Le vehicule suspect roule sur les jantes et ralentit.", 5)
                elseif v < 4 or t.spike_t > t.spike_wait + 6 then
                    end_run(s, me, C.TACTIC_BAIL_SPIKE, "spike strip")
                    return
                end
            end
        end

        -- PIT: contact by the player's car, then the suspect car turns sideways and slows down
        local car = vehicle_of(me)
        if not t.pit_done and car ~= nil and dist_between(car, s.vehicle) < 9 then
            local ok, hit = call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b->b", s.vehicle, car, true)
            if ok and hit == true then
                call("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", s.vehicle)
                if t.contact == nil then
                    t.contact = { t = 0, yaw = yaw(s.vehicle), v = v }
                end
            end
        end
        local c = t.contact
        if c ~= nil then
            c.t += dt
            local now = yaw(s.vehicle)
            if c.yaw ~= nil and now ~= nil and turned(now, c.yaw) >= C.TACTIC_PIT_TURN and v < c.v * 0.6 and c.v > 8 then
                t.pit_done, t.contact = true, nil
                add_xp(C.TACTIC_PIT_XP, "manoeuvre PIT reussie")
                hint("PURSUIT", "Manoeuvre PIT reussie ! Le suspect part en tete-a-queue.", 5)
                log(string.format("tactics: PIT, %.0f degrees, %.1f -> %.1f m/s", turned(now, c.yaw), c.v, v))
                if s.stype ~= "gambler" and s.stype ~= "stubborn" and rand() < C.TACTIC_PIT_GIVE_UP then
                    end_run(s, me, C.TACTIC_BAIL_PIT, "PIT")
                    return
                end
            elseif c.t > C.TACTIC_PIT_WINDOW_S then
                t.contact = nil -- a bump, not a PIT
            end
        end

        -- backup joins a long pursuit
        if not t.backup_done and t.age >= C.TACTIC_BACKUP_S and not chase_unit_active() then
            t.backup_done = true
            V.want_unit = "chase"
            hint("RADIO", "Central : une unite supplementaire rejoint la poursuite.", 5)
            log("tactics: dispatch sends a chase unit")
        end
    end

    -- the car stops for good (engine dead, undriveable): a driver with something to hide may still run
    function V.tactics_wrecked(s: Stop, me: string): boolean
        if s.tactic_bailed or s.tactic_stop then return false end
        if has_something_to_hide(s) and speed(s.vehicle) < 6 and rand() < C.TACTIC_BAIL_WRECK and V.bail_out ~= nil then
            s.tactic_bailed = true
            log("tactics: driver bails out of the wreck")
            V.bail_out(s, me)
            return true
        end
        return false
    end

    -- while the air unit is in flight, the suspect is not lost
    function V.tactics_air_has_visual(s: Stop): boolean
        local job = V.air_support
        local yes = job ~= nil and job.phase == "flight" and job.target == s.vehicle
        if yes and s.tactic ~= nil and not s.tactic.told_air then
            s.tactic.told_air = true
            hint("RADIO", "Unite aerienne : le suspect est toujours en vue, je vous guide.", 5)
        end
        return yes
    end
end
