-- Leonida First Responder: traffic makes room (user wish 2026-12-14, "mach es" for new AI natives).
-- On duty, while the player's car runs its light bar, cars ahead of it in the same direction pull to the right and wait
-- until the patrol car has passed; at a traffic stop, cars that drive toward the stopped cars are halted for a few seconds.
-- The game's nearby-vehicle list only reaches 50-66 m, so the range of 100 m is what the list gives (C.YIELD_RANGE_M caps it).
-- Natives: TASK_VEHICLE_DRIVE_TO_COORD (h,h,v3,f32,i32,u64,i32,f32,f32->, as the pull-over), VEHICLE::BRING_VEHICLE_TO_HALT
-- (h,f32,i32,b,b->, as the scene units), TASK_VEHICLE_DRIVE_WANDER (release). An error switches the group off for the session
-- (V.ai "yield" / "yield_halt"). Never touches our own cars (suspect, backup, scene units, waiting suspect, shop cars) or police.
-- Log prefix: "yield:". Untested in game.
-- With the Rust plugin (plugins/leonida_rs.asi) Luau only finds the cars and says which may get orders; the plugin
-- orders them (LeonidaRust/src/yield.rs, with the distances and times) and reports the held ones into V.yielding.
-- Without the plugin no car makes room.

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, pos, valid = M.log, M.call, M.pos, M.valid
    local dist_between, vehicle_of, driver_of, is_dead, is_cop_quiet = M.dist_between, M.vehicle_of, M.driver_of, M.is_dead, M.is_cop_quiet
    local speed = M.speed

    C.YIELD_ON = vise.storage.get("yield_traffic") ~= false
    C.YIELD_CHECK_S = 0.3

    V.yielding = {} :: { [string]: any } -- vehicle -> { drv, t, mode }
    local check_t = 0.0
    local seen_n = -1

    local function ours(h: string): boolean
        local s = M.stop()
        if s ~= nil and (h == s.vehicle or h == s.driver) then
            return true
        end
        if V.event ~= nil and (V.event :: any).car == h then
            return true -- the traffic offender is about to be stopped
        end
        if V.is_backup_car(h) then
            return true
        end
        if V.sp ~= nil and h == (V.sp :: any).car then
            return true
        end
        if V.ghost ~= nil and V.ghost.veh == h then
            return true
        end
        for _, sv in V.services do
            for _, u in sv.units do
                if u.car == h then
                    return true
                end
            end
            for _, a in sv.actors do
                if a.car == h then
                    return true
                end
            end
        end
        if V.scene ~= nil then
            for _, a in (V.scene :: any).actors do
                if a.car == h then
                    return true
                end
            end
        end
        for _, p in M.prisoners() do
            if vehicle_of(p.ped) == h then
                return true
            end
        end
        return V.shop_is_stashed ~= nil and V.shop_is_stashed(h)
    end

    -- the car the patrol works from: the player's own car with the light bar on, else the car at a traffic stop
    local function source(me: string): (string?, string?)
        local car = vehicle_of(me)
        if car ~= nil and driver_of(car) == me then
            local ok, lit = call("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", car)
            if ok and lit == true then
                return car, "lights"
            end
        end
        local s = M.stop()
        if s ~= nil and not s.foot and s.stage == "stopped" and s.vehicle ~= nil and valid(s.vehicle) and dist_between(me, s.vehicle) < 45 then
            return s.vehicle, "stop"
        end
        return nil, nil
    end

    local rs_ready, rs_ping = false, 0.0
    local rs_drv: { [string]: string } = {} -- vehicle -> the driver it was last sent with
    local rs_had_src = false

    -- "<veh>:<drv>", "<veh>:-" when the driver left the car (held, but no order on release)
    local function entry(veh: string, drv: string): string
        return V.hex(veh) .. ":" .. (if driver_of(veh) == drv then V.hex(drv) else "-")
    end

    -- a held car the plugin may still touch
    local function alive(veh: string, drv: string): boolean
        return valid(veh) and valid(drv) and not is_dead(drv) and not ours(veh)
    end

    local function rs_release_all(why: string)
        local all = table.clone(rs_drv) -- also cars ordered this moment, their report is still on the way
        for veh, y in V.yielding do
            all[veh] = y.drv
        end
        local list: { string } = {}
        for veh, drv in all do
            if alive(veh, drv) then
                table.insert(list, entry(veh, drv))
            end
        end
        table.clear(V.yielding)
        table.clear(rs_drv)
        rs_had_src = false
        vise.events.emit("lp.rs.yield.release", why .. "|" .. table.concat(list, " "))
    end

    local function rs_update(me: string, step: number)
        local src, mode = source(me)
        if src == nil and next(V.yielding) == nil and not rs_had_src then
            return
        end
        rs_had_src = src ~= nil
        table.clear(rs_drv)
        local list: { string } = {}
        for veh, y in V.yielding do
            if alive(veh, y.drv) then
                rs_drv[veh] = y.drv
                table.insert(list, entry(veh, y.drv))
            else
                V.yielding[veh] = nil -- left out of the message: the plugin forgets it too
            end
        end
        if src ~= nil then
            local mine = vehicle_of(me)
            for _, veh in M.nearby_vehicles(me) do
                if veh ~= mine and veh ~= src and V.yielding[veh] == nil then
                    local drv = driver_of(veh)
                    if drv ~= nil and drv ~= me and not is_dead(drv) and not is_cop_quiet(drv) and not ours(veh) then
                        rs_drv[veh] = drv
                        table.insert(list, V.hex(veh) .. ":" .. V.hex(drv))
                    end
                end
            end
        end
        vise.events.emit("lp.rs.yield.step", string.format("%.3f %.3f %s %s %s %s", M.clock(), step, mode or "-",
            V.hex(me), if src ~= nil then V.hex(src) else "-", table.concat(list, " ")))
    end

    function V.yield_release_all(why: string)
        if rs_ready then
            rs_release_all(why)
        end
    end

    -- the pong carries the names of the plugin's ready modules; the callback only remembers it
    vise.events.on("lp.rs.pong", function(ready: any)
        if not rs_ready and string.find(tostring(ready), "%f[%w_]yield%f[^%w_]") then
            rs_ready = true
            vise.events.emit("lp.rs.yield.reset")
            log("yield: rust plugin ready")
        end
    end)

    -- the cars the plugin holds, after each step (the main script reads V.yielding)
    vise.events.on("lp.rs.yield.state", function(held: any)
        local now_held: { [string]: any } = {}
        for hex in string.gmatch(tostring(held), "%x+") do
            local veh = V.unhex(hex)
            if veh ~= nil then
                local drv = rs_drv[veh] or (V.yielding[veh] ~= nil and V.yielding[veh].drv)
                if drv then
                    now_held[veh] = { drv = drv }
                end
            end
        end
        table.clear(V.yielding)
        for veh, y in now_held do
            V.yielding[veh] = y
        end
    end)

    function V.update_yield(me: string, dt: number)
        if not rs_ready then
            rs_ping -= dt
            if rs_ping <= 0 then
                rs_ping = 5.0
                vise.events.emit("lp.rs.ping")
            end
            return
        end
        if not C.YIELD_ON or V.ai_off.yield then
            if next(V.yielding) ~= nil then
                V.yield_release_all("switched off")
            end
            return
        end
        check_t += dt
        if check_t < C.YIELD_CHECK_S then
            return
        end
        local step = check_t
        check_t = 0.0
        rs_update(me, step)
    end
end
