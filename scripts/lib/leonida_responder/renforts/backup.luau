-- Leonida First Responder: backup unit and radio traffic.
-- Part of leonida_responder.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.
--
-- Backup (experimental): a patrol car (VISE::_CREATE_VEHICLE, as the locker) and an
-- officer (VISE::_CREATE_PED, as the hidden driver) appear C.BACKUP_SPAWN_M behind
-- the player, the officer is seated at the wheel, lights on, and drives to the
-- player (TASK_VEHICLE_DRIVE_TO_COORD, the pull-over task) or, in a pursuit, to the
-- suspect car. On scene it parks with the lights on. It clears when the call ends,
-- after C.BACKUP_STAY_S on scene, or when the player is far away.
-- Up to C.BACKUP_MAX units, one per task (V.backups): "assist" (the above), "chase"
-- (TASK_VEHICLE_CHASE on the fleeing driver) and "lane" (parks behind the stopped car).
--
-- With the Rust plugin (plugins/leonida_rs.asi, "backup" in lp.rs.pong) the driving of a manned unit runs there
-- (LeonidaRust/src/backup.rs, its copy of the numbers below): lights and siren, patrol and approach, pursuit, lane,
-- parking. Request, spawn, road points, group time, release and radio stay here. Without it there is no backup.
--
-- Radio: other units talk on the radio now and then (text), and the player can
-- send short codes from the F4 menu (10-4, Code 4, 10-8, status).

local store = require("leonida_responder/technique/store")

return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, hint, call, pos, valid = M.log, M.hint, M.call, M.pos, M.valid
    local dist_between, vehicle_of, is_dead = M.dist_between, M.vehicle_of, M.is_dead
    local handle_buf, follow_blip, remove_blip = M.handle_buf, M.follow_blip, M.remove_blip
    local driver_of, rand, pick = M.driver_of, M.rand, M.pick
    require("leonida_responder/renforts/backup_crew")(M) -- patrol fleet, crew of a NOOSE vehicle

    C.BACKUP_SPAWN_M = 70
    C.BACKUP_FAR_MIN_M, C.BACKUP_FAR_WANT_M, C.BACKUP_FAR_MAX_M = 100, 140, 190 -- the unit starts this far away and drives up
    C.BACKUP_COOLDOWN_S = 90
    C.UNIT_GAP_M = 40 -- two units are never set down closer together than this
    C.RING_FAR_M = 170 -- never set down farther from you than this (cars 200 m away stood still or fell through)
    -- where a pursuit unit is set down around the suspect: { degrees from their direction, metres }, ahead first
    C.RING = { { 0, 110 }, { 0, 145 }, { 45, 120 }, { -45, 120 }, { 90, 90 }, { -90, 90 } }
    C.BACKUP_STAY_S = 180
    C.BACKUP_FAR_M = 400
    C.BACKUP_GROUP_S = 120 -- the officer helps you this long (in your ped group), then goes back to the car
    C.BACKUP_JOIN = true
    C.BACKUP_UNITS = { "2-Adam-12", "3-Lincoln-7", "1-Mary-4", "4-Edward-9", "2-Tom-3" }

    C.BACKUP_VULNERABLE_S = 8 -- an officer cannot be hurt until this long after the unit was set down
    C.EMERGENCY_SLOTS = { 0x3B15E7E2, 0x290F4879, 0x3DF45510, 0x6BB95519, 0xC8027E7E } -- roof bar, grille and other police lights

    C.BACKUP_MAX = 5
    C.BACKUP_TASKS = { "assist", "assist2", "assist3", "swat", "chase", "chase2", "lane" }

    V.backups = {} :: { [string]: any } -- task -> { task, phase, car, ped, model, x, y, z, h, t, unit, blip, task_t }
    V.backup_ready = {} :: { [string]: number }
    V.want_backup = false
    V.want_unit = nil :: string?
    local retiring, queued = {}, {}

    local function assistance(task: string): boolean
        return task == "assist" or task == "assist2" or task == "assist3" or task == "swat"
    end

    local function available_task(task: string): string
        if task ~= "assist" then return task end
        for _, name in { "assist", "assist2", "assist3" } do
            if V.backups[name] == nil and (V.backup_ready[name] or 0) <= M.clock() then return name end
        end
        return task
    end

    local function spawning(): boolean
        if V.parked_spawn_busy then return true end
        for _, b in V.backups do
            if b.phase == "load" or b.phase == "find_car" or b.phase == "find_ped" or b.phase == "crew" then return true end
        end
        for _, b in retiring do
            if b.return_t < 8 and ((b.phase == "find_car" and b.car == nil) or (b.phase == "find_ped" and b.ped == nil)) then return true end
        end
        return false
    end

    function V.stage_unit_vehicle(car: string, staged: boolean)
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", car, not staged)
        call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", car, not staged, not staged, false)
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", car, staged)
    end

    -- the plugin drives a manned unit (b.rs): one step for every one we send, it reports phase changes
    local rs_ready, rs_ping = false, 0.0
    local RS_STEP_S, NONE = 0.1, string.rep("0", 32)
    local RS_GROUPS = { "pull", "chase", "ram", "skill" } -- bit order as in backup.rs
    vise.events.on("lp.rs.pong", function(ready: any)
        if not rs_ready and string.find(tostring(ready), "%f[%w_]backup%f[^%w_]") then
            rs_ready = true
            vise.events.emit("lp.rs.backup.reset") -- after a script reload the plugin still has the old units
            log("backup: rust plugin ready")
        end
    end)
    -- "<car hex> <phase>": applied in our tick
    vise.events.on("lp.rs.backup.report", function(text: any)
        local car, what = string.match(tostring(text), "(%x+) (%a+)")
        for _, b in V.backups do
            if b.rs and b.car ~= nil and V.hex(b.car) == car then
                b.rs_out = what
            end
        end
    end)
    vise.events.on("lp.rs.backup.off", function(group: any)
        local name = string.match(tostring(group), "%a+")
        if name ~= nil and table.find(RS_GROUPS, name) then
            V.ai_off[name] = true
            log("driving ai '" .. name .. "' off for this session (rust plugin)")
        end
    end)

    function V.is_backup_car(h: string): boolean
        for _, b in V.backups do
            if b.car == h then
                return true
            end
        end
        for _, b in retiring do if b.car == h then return true end end
        return false
    end

    -- a suspect car that stands, whether or not the mod already calls it "stopped" (an ignored pull over leaves it "locate")
    function V.can_secure(s: any): boolean
        return s ~= nil and not s.foot and s.stage ~= "pursuit" and s.vehicle ~= nil and M.valid(s.vehicle) and M.speed(s.vehicle) < 1
    end

    -- why a unit for this task cannot be requested now (nil = it can)
    function V.unit_refusal(task: string): string?
        task = available_task(task)
        if V.backups[task] ~= nil then
            return "That unit is already on the way."
        end
        if spawning() then return "Dispatch: stand by, a unit is just being sent." end
        local n = 0
        for _, b in V.backups do
            n += 1
            -- one spawn at a time: two units of one model could pick up each other's car
            if b.phase == "load" or b.phase == "find_car" or b.phase == "find_ped" or b.phase == "crew" then
                return "Dispatch: stand by, a unit is just being sent."
            end
        end
        if n >= C.BACKUP_MAX then
            return "Le central : cinq unites sont deja avec vous."
        end
        local wait = (V.backup_ready[task] or 0) - M.clock()
        if wait > 0 then
            return string.format("Le central : toutes les unites sont occupees. Reessayez dans %d s.", math.ceil(wait))
        end
        local s = M.stop()
        local car_stop = s ~= nil and not s.foot
        if (task == "chase" or task == "chase2") and not (car_stop and s.stage == "pursuit") then
            return "Aucune poursuite en cours."
        end
        if task == "lane" and not V.can_secure(s) then
            return "Aucun vehicule arrete a securiser."
        end
        return nil
    end

    -- Road points: where the player drove and where traffic was seen. The unit appears at one of them, ~140 m away
    -- (a point on a real road; a free spot 150 m away could be a roof or a field).
    local clk: (() -> number)? = nil
    local vt: any = (vise :: any).time
    if vt ~= nil and vt.clock ~= nil then
        clk = vt.clock
    end
    local function now_ms(): number
        return if clk ~= nil then (clk :: any)() * 1000 else 0
    end
    -- road points survive a script reload (kept in storage, written now and then while driving)
    V.road_pts = {} :: { { number } }
    do
        local saved = store.get("road_pts")
        if type(saved) == "table" then
            for _, pt in saved do
                if type(pt) == "table" and type(pt[1]) == "number" and type(pt[2]) == "number" and type(pt[3]) == "number" then
                    table.insert(V.road_pts, { pt[1], pt[2], pt[3] })
                end
            end
        end
    end
    V.road_save_t, V.road_saved_n = 0.0, #V.road_pts
    V.road_pt_t = 0.0
    local function add_road_pt(x: number, y: number, z: number)
        local n = #V.road_pts
        local last = V.road_pts[n]
        if last ~= nil and (last[1] - x) ^ 2 + (last[2] - y) ^ 2 < 64 then
            return
        end
        table.insert(V.road_pts, { x, y, z })
        if n >= 200 then
            table.remove(V.road_pts, 1)
        end
    end
    local function note_road(me: string, dt: number)
        V.road_save_t += dt
        if V.road_save_t >= 20 then
            V.road_save_t = 0
            if #V.road_pts ~= V.road_saved_n then
                V.road_saved_n = #V.road_pts
                local out = {}
                for _, pt in V.road_pts do
                    table.insert(out, { math.floor(pt[1] * 10) / 10, math.floor(pt[2] * 10) / 10, math.floor(pt[3] * 10) / 10 })
                end
                store.set("road_pts", out)
            end
        end
        local mine = vehicle_of(me)
        if mine ~= nil then
            local x, y, z = pos(mine)
            if x ~= nil then
                add_road_pt(x :: number, y :: number, z :: number)
            end
        end
        V.road_pt_t += dt
        if V.road_pt_t >= 3 then
            V.road_pt_t = 0
            local n = 0
            for _, v in M.nearby_vehicles(me) do
                if v ~= mine and n < 3 and M.speed(v) > 3 and driver_of(v) ~= nil and not V.is_cycle(v) then
                    local x, y, z = pos(v)
                    if x ~= nil then
                        add_road_pt(x :: number, y :: number, z :: number)
                        n += 1
                    end
                end
            end
        end
    end
    local function far_spot(me: string, want: number?, lo: number?, hi: number?, fits: (({ number }) -> boolean)?): { number }?
        local x, y = pos(me)
        if x == nil then
            return nil
        end
        -- first the wanted band, then wider (a short drive still gives a point 70+ m away)
        for _, band in { { lo or C.BACKUP_FAR_MIN_M, hi or C.BACKUP_FAR_MAX_M }, { 70, 320 } } do
            local best, best_score = nil, math.huge
            for _, pt in V.road_pts do
                local d = math.sqrt((pt[1] - (x :: number)) ^ 2 + (pt[2] - (y :: number)) ^ 2)
                if d >= band[1] and d <= band[2] and (fits == nil or fits(pt)) then
                    local sc = math.abs(d - (want or C.BACKUP_FAR_WANT_M))
                    if sc < best_score then
                        best, best_score = pt, sc
                    end
                end
            end
            if best ~= nil then
                return best
            end
        end
        return nil
    end

    -- nearest point of the trail 15-45 m away: for on foot or without traffic (the car must be close to be found)
    function V.trail_spot(x: number, y: number): { number }?
        local best, best_d = nil, math.huge
        for _, pt in V.road_pts do
            local d = math.sqrt((pt[1] - x) ^ 2 + (pt[2] - y) ^ 2)
            if d >= 15 and d <= 45 and d < best_d then
                best, best_d = pt, d
            end
        end
        return best
    end

    V.far_road_spot = far_spot

    -- no other unit there (its car or the point it was just sent to) and no other car standing in the spot
    -- (MISC::IS_POSITION_OCCUPIED, cells read from the game code: v3, radius, p4, cars, peds, p7, p8, ignore, p10)
    local function spot_free(x: number, y: number, z: number, own: string?, gap: number?): (boolean, string?)
        for _, o in V.backups do
            if own == nil or o.car ~= own then
                local ox, oy: any = nil, nil
                if o.car ~= nil then
                    ox, oy = pos(o.car)
                end
                for _, p in { { ox, oy }, o.spot or {} } do
                    if p[1] ~= nil and (x - p[1]) ^ 2 + (y - p[2]) ^ 2 < (gap or C.UNIT_GAP_M) ^ 2 then
                        return false, "unit"
                    end
                end
            end
        end
        if own ~= nil then
            local ok, taken = pcall(vise.native.call, "MISC::IS_POSITION_OCCUPIED", "v3,f32,b,b,b,b,b,h,b->b",
                x, y, z, 6.0, false, true, false, false, false, own, false)
            if ok and taken == true then
                return false, "occupied"
            end
        end
        return true
    end

    -- pursuit units start on the road BEHIND the player (spawned right beside or inside the car before, 2026-12-17);
    -- never where another unit stands
    local function chase_spot(me: string, lo: number, want: number, hi: number, own: string?, gap: number?): { number }?
        local x, y = pos(me)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", vehicle_of(me) or me)
        if x == nil or not ok or type(fx) ~= "number" or type(fy) ~= "number" then
            return nil
        end
        local best, best_score = nil, math.huge
        for _, pt in V.road_pts do
            local dx, dy = pt[1] - (x :: number), pt[2] - (y :: number)
            local d = math.sqrt(dx * dx + dy * dy)
            local free = d >= lo and d <= hi and dx * (fx :: number) + dy * (fy :: number) < -0.7 * d
            if free then
                for _, o in V.backups do
                    if o.car ~= nil then
                        local ox, oy = pos(o.car)
                        if ox ~= nil and (pt[1] - (ox :: number)) ^ 2 + (pt[2] - (oy :: number)) ^ 2 < 144 then
                            free = false
                        end
                    end
                end
            end
            if free and own ~= nil then
                free = spot_free(pt[1], pt[2], pt[3], own, gap)
            end
            if free and math.abs(d - want) < best_score then
                best, best_score = pt, math.abs(d - want)
            end
        end
        return best
    end

    -- the road node nearest to a point: { x, y, z, heading in degrees }. The native writes a packed vec3 and the heading
    -- in radians (VISE natives.hpp); VISE aligns buf arguments to 16 bytes itself.
    local node_pos, node_head = buffer.create(32), buffer.create(16)
    local node_logged = false
    V.node_broken = false
    local function road_node(x: number, y: number, z: number): { number }?
        if V.node_broken then
            return nil
        end
        buffer.fill(node_pos, 0, 0)
        buffer.fill(node_head, 0, 0)
        local ok, found = pcall(vise.native.call, "PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING", "v3,buf,buf,i32->b",
            x, y, z, node_pos, node_head, 1)
        if not ok then
            V.node_broken = true
            log("backup: road nodes off for this session: " .. tostring(found))
            return nil
        end
        if found ~= true then
            return nil
        end
        local nx, ny, nz = buffer.readf32(node_pos, 0), buffer.readf32(node_pos, 4), buffer.readf32(node_pos, 8)
        local h = math.deg(buffer.readf32(node_head, 0))
        if not (math.abs(nx - x) < 60 and math.abs(ny - y) < 60 and math.abs(nz - z) < 60 and h == h) then
            return nil
        end
        if not node_logged then
            node_logged = true
            log(string.format("backup: road node (%.0f, %.0f, %.1f) heading %.0f", nx, ny, nz, h))
        end
        return { nx, ny, nz, h }
    end
    V.park_road_node = road_node

    -- For a pursuit that is already underway, prefer a streamed road near
    -- the suspect so the patrols can engage before the player reaches them.
    local function pursuit_unit_spot(me: string, suspect: string): { number }?
        local sx, sy, sz = pos(suspect)
        local mx, my = pos(me)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", suspect)
        if sx == nil or sy == nil or sz == nil or mx == nil or my == nil or not ok or type(fx) ~= "number" or type(fy) ~= "number" then return nil end
        for _, distance in { 26, 38, 48 } do
            local pt = road_node(sx - fx * distance, sy - fy * distance, sz)
            if pt ~= nil then
                local d = math.sqrt((pt[1] - mx)^2 + (pt[2] - my)^2)
                local dx, dy = sx - pt[1], sy - pt[2]
                local ground = V.ground_z(pt[1], pt[2], pt[3])
                if d >= 24 and d <= 70 and dx*fx + dy*fy >= 12 and dx*dx + dy*dy <= 65^2 and ground ~= nil and math.abs(ground - pt[3]) <= 2
                    and V.is_on_road(pt[1], pt[2], ground) and not V.spawn_in_view(pt[1], pt[2], ground)
                    and spot_free(pt[1], pt[2], ground, me, 12) then
                    return { pt[1], pt[2], ground, math.atan2(-dx, dy) }
                end
            end
        end
        return nil
    end

    -- a road point around the suspect, ahead of them first; the unit faces their way. Second result: it is ahead of them
    local function ring_spot(me: string, suspect: string, own: string): ({ number }?, boolean)
        local sx, sy, sz = pos(suspect)
        local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", suspect)
        local px, py = pos(me)
        if sx == nil or px == nil or not ok or type(fx) ~= "number" or type(fy) ~= "number" then
            return nil, false
        end
        for _, r in C.RING do
            local a = math.rad(r[1])
            local x = (sx :: number) + ((fx :: number) * math.cos(a) - (fy :: number) * math.sin(a)) * r[2]
            local y = (sy :: number) + ((fx :: number) * math.sin(a) + (fy :: number) * math.cos(a)) * r[2]
            local pt = road_node(x, y, sz :: number)
            local free = pt ~= nil and math.abs(pt[3] - (sz :: number)) < 8 -- not the bridge above or the tunnel below
                and (pt[1] - (px :: number)) ^ 2 + (pt[2] - (py :: number)) ^ 2 >= 3600 -- not popping up next to you
                and (pt[1] - (px :: number)) ^ 2 + (pt[2] - (py :: number)) ^ 2 <= C.RING_FAR_M ^ 2 -- farther: it stood still
                and (pt[1] - (sx :: number)) ^ 2 + (pt[2] - (sy :: number)) ^ 2 >= 3600
            local why: string? = nil
            if free then
                free, why = spot_free(pt[1], pt[2], pt[3], own)
                if not free then
                    log(string.format("backup: ring point %d/%d skipped: %s", r[1], r[2], tostring(why)))
                end
            end
            if free then
                local h = math.rad(pt[4])
                if -math.sin(h) * (fx :: number) + math.cos(h) * (fy :: number) < 0 then
                    pt[4] += 180
                end
                return pt, math.abs(r[1]) <= 45
            end
        end
        return nil, false
    end

    -- moves a freshly spawned car to a road point far away (hidden for the jump), facing the player
    function V.jump_to_far(car: string, far: { number }, me: string): number
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", car, false)
        local px, py = pos(me)
        local dx, dy = (px or far[1]) - far[1], (py or far[2]) - far[2]
        local len = math.max(1, math.sqrt(dx * dx + dy * dy))
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", car, far[1], far[2], far[3] + 0.6, false, false, false, 0.0)
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", car, far[4] or math.deg(math.atan2(-dx / len, dy / len)))
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", car, true)
        return len
    end

    local function delete(h: string?)
        if h ~= nil and valid(h) then
            V.keep_driver(h, false)
            V.delete_entity(h)
        end
    end

    local function delete_unit(b: any)
        for _, m in V.backup_members(b) do
            delete(m.ped)
        end
        delete(b.car)
    end

    local function stop_combat(b: any)
        for _, m in V.backup_members(b) do
            local ped = m.ped
            for _, jobs in { V.native_jobs or {}, V.native_fights or {} } do
                for i = #jobs, 1, -1 do
                    if jobs[i].ped == ped then table.remove(jobs, i) end
                end
            end
            if V.scene_friendly ~= nil then V.scene_friendly[ped] = nil end
            if not is_dead(ped) then
                if vehicle_of(ped) ~= nil then
                    call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true) -- the immediate one throws him out of the car
                else
                    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
                end
                V.keep_driver(ped, false)
                call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
            end
            -- the group test hands him back to the game: ours again until he has driven off, or his car stays behind
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        end
    end

    local function leave_vehicle(b: any)
        V.stage_unit_vehicle(b.car, false)
        call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", b.car, 1)
        call("VEHICLE::SET_VEHICLE_HANDBRAKE", "h,b->", b.car, false)
        call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS", "h,b->", b.car, true)
        call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS", "h,b->", b.car, false)
    end

    local function return_to_traffic(b: any)
        for _, m in V.backup_members(b) do
            V.keep_driver(m.ped, false)
            call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", m.ped, false)
            call("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", handle_buf(m.ped))
        end
        if b.car ~= nil and valid(b.car) then
            leave_vehicle(b)
            call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", handle_buf(b.car))
        end
    end

    local function late_entity(list: {string}, b: any, model: string): string?
        for _, h in list do
            if not b.known[h] and valid(h) and not V.is_backup_car(h) then
                local ok, actual = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
                local x, y = pos(h)
                if ok and type(actual) == "string" and actual:upper() == model:upper() and x ~= nil and y ~= nil
                    and (x-b.x)^2 + (y-b.y)^2 < 12^2 then return h end
            end
        end
        return nil
    end

    -- the car or the officer the game was still making when the unit was released
    local function find_late(me: string, b: any)
        if b.phase == "find_car" and b.car == nil then
            b.car = late_entity(M.nearby_vehicles(me), b, b.model)
        elseif b.phase == "find_ped" and b.ped == nil then
            b.ped = late_entity(V.nearby_peds(me), b, b.ped_model or C.GHOST_MODEL)
        end
    end

    -- Only a police car of the traffic with its officer at the wheel, or a car you sit in, goes back to the game.
    -- Everything else is removed: an empty car handed back stayed on the road for the rest of the session.
    local function dismiss(me: string?, b: any)
        local yours = me ~= nil and b.car ~= nil and vehicle_of(me) == b.car
        local driving = b.recruited and b.car ~= nil and valid(b.car) and b.ped ~= nil and valid(b.ped)
            and not is_dead(b.ped) and vehicle_of(b.ped) == b.car
        if yours or driving then return_to_traffic(b) else delete_unit(b) end
    end

    -- the unit leaves: everyone gets back in, it drives off on its own (DRIVE_WANDER) and is removed out of sight
    function V.release_backup(why: string?, gone: boolean?, b: any?)
        if b == nil then
            table.clear(queued)
            V.want_second, V.want_unit = false, nil
            for _, task in C.BACKUP_TASKS do
                if V.backups[task] ~= nil then
                    V.release_backup(why, gone, V.backups[task])
                end
            end
            if gone then
                for _, old in retiring do
                    if V.tick_me ~= nil then find_late(V.tick_me, old) end
                    dismiss(V.tick_me, old)
                end
                table.clear(retiring)
                if V.tick_me ~= nil then V.update_backup_strays(V.tick_me, 0) end
            end
            return
        end
        V.backups[b.task] = nil
        if V.shop_dress_cancel ~= nil then V.shop_dress_cancel(b.dress) end
        if b.rs then
            vise.events.emit("lp.rs.backup.drop", b.task) -- no step on its handles any more
        end
        if b.phase == "load" or b.phase == "find_car" or b.phase == "find_ped" or b.phase == "seat" then
            V.backup_ready[b.task] = 0 -- nothing came: no cooldown
        end
        V.backup_crew_cancel(b)
        if b.join == "in" and V.group_ped == b.ped then
            V.group_release("backup released")
        end
        stop_combat(b)
        remove_blip(b.blip)
        if b.model ~= nil then
            call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", b.model)
        end
        if b.ped_model ~= nil then call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", b.ped_model) end
        if gone and not b.recruited and b.phase ~= "find_car" and b.phase ~= "find_ped" then
            delete_unit(b)
        else
            b.return_t, b.return_poll, b.return_driving = 0, 0, false
            table.insert(retiring, b)
        end
        log("backup: released (" .. tostring(why) .. ")")
        if why ~= nil and not gone then
            hint("RADIO", b.unit .. ": Code 4, effacement de la scene.", 5)
        end
    end

    function V.finish_incident_backups(incident: any)
        if incident == nil then return end
        for _, task in C.BACKUP_TASKS do
            local b = V.backups[task]
            if b ~= nil and b.incident == incident then V.release_backup(nil, false, b) end
        end
        for i = #queued, 1, -1 do if queued[i].incident == incident then table.remove(queued, i) end end
        if V.backups.chase == nil then V.want_second = false end
    end

    local function incident(): any
        return V.shootout or V.scene or M.stop() or V.respond
    end

    function V.update_backup_retiring(me: string, dt: number)
        V.update_backup_strays(me, dt)
        for i = #retiring, 1, -1 do
            local b = retiring[i]
            b.return_t += dt
            b.return_poll -= dt
            if b.return_poll > 0 then continue end
            b.return_poll = 0.5
            if b.return_t < 8 then find_late(me, b) end
            if b.removing ~= nil and b.car ~= nil and vehicle_of(me) == b.car then
                b.removing = nil -- you just got in
            end
            if b.removing ~= nil then
                -- gone for good only once the game no longer knows any of it
                b.removing += 1
                delete_unit(b)
                if (b.car == nil or not valid(b.car)) and #V.backup_members(b) == 0 then
                    table.remove(retiring, i)
                elseif b.removing >= 6 then
                    return_to_traffic(b)
                    table.remove(retiring, i)
                end
                continue
            end
            local car_ok = b.car ~= nil and valid(b.car)
            local yours = car_ok and vehicle_of(me) == b.car
            local alive = V.backup_members(b, true)
            local driver = if alive[1] ~= nil then alive[1].ped else nil
            local near, seen = false, false
            local function look(h: string)
                near = near or dist_between(me, h) <= 65
                if not seen and V.spawn_in_view ~= nil and dist_between(me, h) <= 120 then
                    local x, y, z = pos(h)
                    seen = x ~= nil and V.spawn_in_view(x, y, z)
                end
            end
            if car_ok then look(b.car) end
            for _, m in V.backup_members(b) do look(m.ped) end
            if car_ok and driver ~= nil and not yours and not b.return_driving then
                local seated, others = vehicle_of(driver) == b.car, true
                for n = 2, #alive do
                    others = others and vehicle_of(alive[n].ped) == b.car
                end
                if seated and driver ~= b.ped and driver_of(b.car) ~= driver then
                    call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", driver, b.car, -1) -- a crew member drives home
                elseif seated and (others or b.return_t >= 14) then
                    leave_vehicle(b)
                    for _, m in alive do
                        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", m.ped, true)
                    end
                    V.ai("release", "TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,u32,b->", driver, b.car, 12.0, C.STYLE_NORMAL, false)
                    b.return_driving = true
                elseif b.return_t < 12 then
                    if not b.return_entered then
                        b.return_entered = true
                        leave_vehicle(b)
                        for n, m in alive do
                            if vehicle_of(m.ped) ~= b.car then
                                call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", m.ped, b.car, 10000,
                                    if n == 1 then -1 else m.seat, 2.0, 1)
                            end
                        end
                    end
                elseif dist_between(me, b.car) > 25 then
                    for n, m in alive do
                        if vehicle_of(m.ped) ~= b.car and dist_between(me, m.ped) > 25 then
                            call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", m.ped, b.car, if n == 1 then -1 else m.seat)
                        end
                    end
                end
            end
            if yours and b.return_t >= 8 then
                return_to_traffic(b) -- you took the car: it is yours
                table.remove(retiring, i)
            elseif b.recruited and b.return_driving then
                return_to_traffic(b)
                table.remove(retiring, i)
            elseif b.return_t >= 8 then
                -- Nobody left to drive it home: gone as soon as you look away. Otherwise once it is far.
                local stuck = not car_ok or driver == nil or (b.return_t >= 20 and not b.return_driving)
                if not near or (stuck and not seen) or (b.return_t >= 40 and not seen)
                    or b.return_t >= (if b.return_driving then 90 else 60) then
                    b.removing = 0
                    b.return_poll = 0
                end
            end
        end
    end

    -- the nearest police car already driving around: a cop at the wheel and not one of the mod's own (mission) cars
    local function cop_nearby(me: string): (string?, string?)
        local mine = vehicle_of(me)
        local car, cop_ped, best = nil, nil, math.huge
        for _, v in M.nearby_vehicles(me) do
            if v ~= mine and not V.is_backup_car(v) and not V.is_cycle(v) then
                local drv = driver_of(v)
                local d = dist_between(me, v)
                if drv ~= nil and d < best and not is_dead(drv) then
                    local ok_c, cop = call("PED::_IS_PED_A_COP", "h->b", drv)
                    if ok_c and cop == true then
                        local ok_m, ours = call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", v)
                        if not (ok_m and ours == true) then
                            car, cop_ped, best = v, drv, d
                        end
                    end
                end
            end
        end
        return car, cop_ped
    end

    -- the agency of the area the officer is in (main script V.area_agency): its officer group and its badge
    function V.area_backup_group(me: string): string?
        local a = if V.area_agency ~= nil then V.area_agency(me) else nil
        return if a ~= nil then a.backup else nil
    end

    function V.unit_name(me: string): string
        local a = if V.area_agency ~= nil then V.area_agency(me) else nil
        local call_sign = pick(C.BACKUP_UNITS)
        if a ~= nil and a.short ~= nil and a.id ~= "own" then return a.short .. " " .. call_sign end
        return call_sign
    end

    function V.request_backup(me: string, task: string)
        if not rs_ready then
            hint("RADIO", "Plugin leonida_rs.asi indisponible. Relancez le jeu.", 4)
            return
        end
        if assistance(task) and spawning() then
            local n = #queued
            for _ in V.backups do n += 1 end
            if n < C.BACKUP_MAX and #queued < 3 then
                table.insert(queued, { task = task, incident = incident() })
                hint("RADIO", "Central : demande de renfort en attente.", 4)
                return
            end
        end
        task = available_task(task)
        local no = V.unit_refusal(task)
        if no ~= nil then
            log("backup: " .. task .. " refused: " .. no)
            hint("RADIO", no, 4)
            return
        end
        local now = M.clock()
        local s = M.stop()
        -- such a car takes the call as it is: nothing is spawned or dressed (no stutter) and nothing is moved
        local car, cop = nil, nil
        if task ~= "swat" then car, cop = cop_nearby(me) end
        if car ~= nil and cop ~= nil then
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", cop, true, true)
            V.keep_driver(cop, true)
            local nb: any = { task = task, stop_car = if s ~= nil then s.vehicle else nil, phase = "lights", cruised = true,
                recruited = true, car = car, ped = cop, t = 0, task_t = 99, unit = V.unit_name(me), incident = incident(),
                blip = follow_blip(car, C.COLOR_WHITE, "backup") }
            V.backups[task] = nb
            V.backup_ready[task] = now + C.BACKUP_COOLDOWN_S
            log(string.format("backup: %s unit is a police car from the area, %.0f m away", task, dist_between(me, car)))
            hint("RADIO", nb.unit .. ": 10-4, je suis a cote de toi.", 5)
            V.say({ "j_enroute" })
            return
        end
        local offer: any = if task == "swat" then { model = "0x0BB9FDEFC4BDE3DB", ped = "0xE30935864A8FDB5A" } -- vise-validate: model-hash
            else V.pick_patrol_unit(V.area_backup_group(me)) -- not V.police_models: it also learns riot vans and other cop vehicles
        local model: string = offer.model
        local x, y, z = pos(me)
        if x == nil then
            hint("RADIO", "Expedition : aucune unite disponible pour le moment.", 5)
            return
        end
        -- 2026-12-14: 70 m behind the player was out of reach of the game's nearby list ("backup: car not found"); the car
        -- now appears on a road close to the player (V.unit_spot, lib/leonida_responder/suspects/suspect.luau), 70 m behind only as a fallback
        local t_a = now_ms()
        local bx, by, bz, bh, how = V.unit_spot(me)
        local t_b = now_ms()
        if bx == nil then
            local best = V.trail_spot(x :: number, y :: number)
            if best ~= nil then
                bx, by, bz, how = best[1], best[2], best[3] + 0.3, "at a road point of your trail"
                bh = math.atan2(-((x :: number) - best[1]), (y :: number) - best[2])
            end
        end
        if bx == nil then
            if #V.road_pts < 3 then
                log("backup: " .. task .. " refused: no road points yet")
                hint("RADIO", "Expedition : aucune unite disponible. Conduisez un peu d'abord pour que je connaisse les routes.", 6)
                return
            end
            local src = vehicle_of(me) or me
            local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", src)
            if not ok or type(fx) ~= "number" or type(fy) ~= "number" then
                fx, fy = 0, 1
            end
            bx = (x :: number) - (fx :: number) * C.BACKUP_SPAWN_M
            by = (y :: number) - (fy :: number) * C.BACKUP_SPAWN_M
            bz = (z :: number) + 0.5
            bh = math.atan2(-(fx :: number), fy :: number)
            how = "fallback, " .. tostring(how)
        end
        if task == "chase" or task == "chase2" then
            local ahead = if s ~= nil and s.kind.join_pursuit then pursuit_unit_spot(me, s.vehicle) else nil
            local sp = if ahead == nil then chase_spot(me, 25, 32, 45, me, 12) else nil
            if ahead ~= nil then
                bx, by, bz, bh, how = ahead[1], ahead[2], ahead[3] + 0.3, ahead[4], "near the ongoing pursuit"
            elseif sp ~= nil then
                bx, by, bz, how = sp[1], sp[2], sp[3] + 0.3, "on your trail behind you"
                bh = math.atan2(-((x :: number) - sp[1]), (y :: number) - sp[2])
            elseif string.sub(tostring(how), 1, 8) == "fallback" then
                log("backup: " .. task .. " refused: no road close behind you")
                hint("RADIO", "Repartition : aucune unite derriere vous pour l'instant, continuez a conduire et rappelez.", 5)
                return
            end
        end
        -- a lane unit starts behind the stopped car and close: it arrives in its direction, no turning round
        local far: { number }? = nil
        if task ~= "chase" and task ~= "chase2" then
            far = V.trail_back(V.road_pts, x :: number, y :: number) -- on the player's own lane, coming from behind
        end
        if far == nil and task == "lane" and s ~= nil then
            local cx, cy = pos(s.vehicle)
            local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", s.vehicle)
            if cx ~= nil and ok and type(fx) == "number" and type(fy) == "number" then
                far = far_spot(me, 90, 60, 160, function(pt)
                    local dx, dy = pt[1] - (cx :: number), pt[2] - (cy :: number)
                    return dx * (fx :: number) + dy * (fy :: number) < -40 and math.abs(dx * (fy :: number) - dy * (fx :: number)) < 25
                end)
            end
        end
        if far == nil and task ~= "chase" and task ~= "chase2" then -- a chase unit starts close, or it is left behind
            far = far_spot(me)
        end
        local t_c = now_ms()
        call("STREAMING::REQUEST_MODEL", "u64->", model)
        local t_d = now_ms()
        local known: { [string]: boolean } = {}
        for _, v in M.nearby_vehicles(me) do
            known[v] = true
        end
        for _, p in V.nearby_peds(me) do
            known[p] = true
        end
        local t_e = now_ms()
        if t_e - t_a > 30 then
            log(string.format("backup: request took %.0f ms (spot %.0f, model request %.0f, lists %.0f)", t_e - t_a, t_b - t_a, t_d - t_c, t_e - t_d))
        end
        local nb: any = { task = task, stop_car = if s ~= nil then s.vehicle else nil, phase = "load", model = model, x = bx :: number, y = by :: number, z = bz :: number,
            h = bh :: number, t = 0, unit = V.unit_name(me), task_t = 99, known = known,
            far = far, incident = incident(), ped_model = offer.ped, preset = offer.preset }
        if task == "swat" then nb.unit = "NOOSE" end
        call("STREAMING::REQUEST_MODEL", "u64->", nb.ped_model)
        V.backups[task] = nb
        if nb.far ~= nil then
            how = how .. ", then moved to a road point ~" .. string.format("%.0f", math.sqrt((nb.far[1] - (x :: number)) ^ 2 + (nb.far[2] - (y :: number)) ^ 2)) .. " m away"
        else
            how = how .. ", no road point 70-320 m away yet"
        end
        V.backup_ready[task] = now + C.BACKUP_COOLDOWN_S
        log(string.format("backup: " .. task .. " unit requested, model %s at (%.0f, %.0f), %s", model, bx :: number, by :: number, tostring(how)))
        hint("RADIO", "Vous : demande de renforts sur ma position.", 4)
        V.say({ "j_enroute" })
    end

    local function find_near(list: { string }, model: string, x: number, y: number, r: number, want_empty: boolean, skip: { [string]: boolean }?): string?
        for _, h in list do
            local ok_m, m = call("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
            if ok_m and type(m) == "string" and m:upper() == model:upper() and not (skip ~= nil and skip[h]) and not V.is_backup_car(h) then
                local hx, hy = pos(h)
                if hx ~= nil and ((hx :: number) - x) ^ 2 + ((hy :: number) - y) ^ 2 < r * r then
                    if not want_empty or driver_of(h) == nil then
                        return h
                    end
                end
            end
        end
        return nil
    end

    -- every tick on duty
    local update_backup_inner
    function V.update_backup(me: string, dt: number)
        local t0 = now_ms()
        local ph = "" -- the phases before the tick
        for task, b in V.backups do
            ph ..= task .. ":" .. tostring(b.phase) .. " "
        end
        update_backup_inner(me, dt)
        local ms = now_ms() - t0
        if ms > 30 then
            log(string.format("backup: tick took %.0f ms (phase %s)", ms, tostring(ph)))
        end
    end
    local step
    function update_backup_inner(me: string, dt: number)
        if not rs_ready then
            rs_ping -= dt
            if rs_ping <= 0 then
                rs_ping = 5.0
                vise.events.emit("lp.rs.ping")
            end
        end
        if V.want_backup then
            V.want_backup = false
            V.open_backup_menu(me) -- police backup, ambulance or tow truck (lib/leonida_responder/missions/scene.luau)
        end
        if V.want_unit ~= nil then
            local task = V.want_unit
            V.want_unit = nil
            if task == "chase" then -- a pursuit gets two units, the second once the first one is there
                if V.backups.chase ~= nil then
                    task = "chase2"
                else
                    V.want_second = true
                end
            end
            V.request_backup(me, task)
        end
        if #queued > 0 and not spawning() then
            local request = table.remove(queued, 1)
            if request.incident == nil or request.incident == incident() then V.request_backup(me, request.task) end
        end
        if V.want_second then
            local c = V.backups.chase
            if c == nil then
                V.want_second = false
            elseif not spawning() then
                V.want_second = false
                V.request_backup(me, "chase2")
            end
        end
        note_road(me, dt)
        local st = M.stop()
        if st ~= nil and st.cuffed then -- arrest made: the pursuit units drive off
            V.want_second = false
            for _, task in { "chase", "chase2" } do
                if V.backups[task] ~= nil then
                    V.release_backup("arrest made", false, V.backups[task])
                end
            end
        end
        for _, task in C.BACKUP_TASKS do
            if V.backups[task] ~= nil then
                local b = V.backups[task]
                local active = incident()
                if active ~= nil and (b.incident == nil or (b.incident.kind ~= nil and b.incident.kind == active.kind and b.incident.place ~= nil and b.incident.timer ~= nil)) then b.incident = active end
                if b.incident ~= nil and b.incident ~= active then V.release_backup(nil, false, b)
                else step(me, dt, b) end
            end
        end
    end

    -- a unit set far away fell through ground that was not loaded: put it behind you instead
    local function ground_lost(me: string, b: any, cz: number?): boolean
        if b.ring_z ~= nil and cz ~= nil and (cz :: number) < b.ring_z - 8 then
            local back = chase_spot(me, 25, 32, 45, b.car) or chase_spot(me, 60, 100, 170, b.car)
            if back ~= nil then
                V.jump_to_far(b.car, back, me)
                b.ring, b.ring_z, b.t = false, nil, 0
                log("backup: the ground was not loaded at the far point, unit put behind you")
                return true
            end
        end
        return false
    end

    local function unit_dist(me: string, b: any): number
        local d = dist_between(me, b.car)
        local chasing = M.stop() ~= nil and M.stop().stage == "pursuit" and (b.task == "chase" or b.task == "chase2")
        if chasing and M.stop().vehicle ~= nil then
            d = math.min(d, dist_between(M.stop().vehicle, b.car)) -- near the suspect is near enough
        end
        return d
    end

    local function fell_through(b: any)
        if b.phase == "drive" and b.jumped and b.t < 6 and not b.checked then
            -- the ground 100+ m away may not be loaded: a car that fell through comes back next to the player
            local _, _, cz = pos(b.car)
            if cz ~= nil and (cz :: number) < b.far[3] - 8 then
                b.checked = true
                call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", b.car, b.x, b.y, b.z + 0.3, false, false, false, 0.0)
                log("backup: the ground was not loaded at the far point, car put back near you")
            end
        end
    end

    -- true: the unit was moved, nothing more to do this tick
    local function unstick(me: string, dt: number, b: any, d: number): boolean
        -- in game 2026-12-17: cars put 140-200 m away stood still and never arrived
        if b.phase == "drive" and d > 40 and b.task ~= "chase" and b.task ~= "chase2" and not b.recruited then
            local cx, cy, cz = pos(b.car)
            local v = M.speed(b.car)
            if cx ~= nil then
                call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", cx, cy, cz)
            end
            b.log_t = (b.log_t or 0) + dt
            if b.log_t >= 10 then
                b.log_t = 0
                log(string.format("backup: %s unit %.0f m away, speed %.1f m/s", b.task, d, v))
            end
            b.stand = if v < 1 then (b.stand or 0) + dt else 0
            if b.stand > 12 then
                b.stand, b.task_t = 0, 99
                local nearer = V.far_road_spot(me, d * 0.6, 40, d - 30)
                if nearer ~= nil and (b.hops or 0) < 2 then
                    b.hops = (b.hops or 0) + 1
                    V.jump_to_far(b.car, nearer, me)
                    log(string.format("backup: standing %.0f m away, moved to a nearer road point", d))
                else
                    call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", b.car, b.x, b.y, b.z + 0.3, false, false, false, 0.0)
                    log(string.format("backup: standing %.0f m away, put at the first spot", d))
                end
                return true
            end
        end
        return false
    end

    -- on scene the officer may help in your group; true while that keeps the unit busy
    local function officer_time(me: string, dt: number, b: any): boolean
        -- the officer gets out and helps for a while (in the player's ped group), then goes back to the car
        if b.join == nil then
            b.join = "try"
        end
        if b.join == "try" and b.t > 1 then
            b.join = "no"
            if V.shootout ~= nil and assistance(b.task) then
                b.join = "scene"
                V.keep_driver(b.ped, false)
                V.scene_friendly = V.scene_friendly or {}
                V.scene_friendly[b.ped] = true
                if vehicle_of(b.ped) == b.car then call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", b.ped) end
                return true
            end
            if C.BACKUP_JOIN and assistance(b.task) and V.group_test == nil and V.partner == nil and not V.ai_off.group and not is_dead(b.ped) then
                V.keep_driver(b.ped, false)
                local okj, started = pcall(V.group_start, me, b.ped, function(why: string)
                    b.group_over = why
                end)
                if okj and started == true then
                    b.join, b.join_t = "in", 0
                    hint("RADIO", b.unit .. ": je reste avec vous un moment.", 5)
                    log("backup: officer joins your group for " .. C.BACKUP_GROUP_S .. " s")
                else
                    log("backup: officer could not join the group: " .. tostring(started))
                end
            end
        elseif b.join == "scene" then
            return V.shootout ~= nil
        elseif b.join == "in" then
            b.join_t += dt
            if b.join_t > 4 and not b.out and vehicle_of(b.ped) == b.car and dist_between(me, b.car) < 40 and vehicle_of(me) == nil then
                b.out = true -- the group AI did not take him out of the car
                call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", b.ped)
                log("backup: officer put out of the car")
            end
            if b.group_over ~= nil or b.join_t > C.BACKUP_GROUP_S then
                if b.group_over == nil then
                    V.group_release("backup leaves")
                end
                b.join, b.leave_t = "leave", 0
                hint("RADIO", b.unit .. ": Code 4, retour.", 4)
                if dist_between(b.ped, b.car) <= 60 then
                    call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", b.ped, b.car, 10000, -1, 2.0, 1)
                end
            end
            return true
        elseif b.join == "leave" then
            b.leave_t += dt
            local inside = vehicle_of(b.ped) == b.car
            if inside or b.leave_t > 14 or dist_between(b.ped, b.car) > 60 then
                if not inside and dist_between(b.ped, b.car) <= 60 then
                    call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", b.ped, b.car, -1)
                    inside = true
                end
                if inside then
                    V.keep_driver(b.ped, true)
                    V.release_backup("done", false, b)
                else
                    V.release_backup("done, left behind", true, b)
                end
            end
            return true
        end
        return false
    end

    -- the plugin drives: here only what needs road points, the group module or ends the unit
    local function rs_step(me: string, dt: number, b: any)
        local out = b.rs_out
        b.rs_out = nil
        if out == "lights" and b.phase == "cruise" then
            b.phase, b.spot, b.rs_wait = "lights", nil, 0
        elseif out == "drive" and b.phase == "lights" then
            b.phase = "drive"
            if b.blip == nil then
                b.blip = follow_blip(b.car, C.COLOR_WHITE, "backup")
            end
        elseif out == "drive" and b.phase == "scene" then
            b.phase, b.t = "drive", 0
            hint("RADIO", b.unit .. ": je rejoins la poursuite.", 4)
        elseif out == "scene" and b.phase == "drive" then
            b.phase, b.t = "scene", 0
            hint("RADIO", b.unit .. (if b.task == "lane" then ": je securise la voie." else ": sur place."), 4)
        end
        if b.phase == "lights" then
            b.rs_wait = (b.rs_wait or 0) + dt
            if b.rs_wait > 3 then
                log("backup: the rust plugin does not answer, unit released")
                V.release_backup(nil, true, b) -- sends the drop
                hint("RADIO", "Central : aucune unite disponible pour le moment.", 4)
                return
            end
        end
        local s = M.stop()
        local busy = false
        if b.phase == "cruise" then
            local _, _, cz = pos(b.car)
            if ground_lost(me, b, cz) then
                b.rs_retask = true
            end
        elseif b.phase == "drive" or b.phase == "scene" then
            local d = unit_dist(me, b)
            if d > C.BACKUP_FAR_M and b.join ~= "in" then
                V.release_backup("far away", true, b)
                return
            end
            fell_through(b)
            if unstick(me, dt, b, d) then
                b.rs_retask = true
                return
            end
            if b.task == "lane" then
                if s == nil or s.stage == "pursuit" or s.vehicle ~= b.stop_car then
                    V.release_backup("done", false, b)
                    return
                end
            elseif b.phase == "scene" then
                busy = officer_time(me, dt, b)
                if V.backups[b.task] ~= b then
                    return
                end
                local pursuit = s ~= nil and s.stage == "pursuit" and not s.foot
                if not busy and not pursuit and (b.t > C.BACKUP_STAY_S or (s == nil and b.t > 20 and vehicle_of(me) ~= nil)) then
                    V.release_backup("done", false, b)
                    return
                end
            end
        end
        b.rs_dt = (b.rs_dt or 0) + dt
        if b.rs_dt < RS_STEP_S and b.phase ~= "lights" then
            return
        end
        local function hex(h: string?): string
            return if h ~= nil and valid(h) then V.hex(h) else NONE
        end
        local mine = vehicle_of(me)
        local last: string? = nil
        if b.task == "lane" and mine == nil then
            local ok, veh = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
            last = if ok then veh else nil
        end
        local flags = (if s ~= nil and s.stage == "pursuit" then 1 else 0) + (if s ~= nil and s.foot then 2 else 0)
            + (if b.ring then 4 else 0) + (if b.ahead then 8 else 0) + (if b.recruited then 16 else 0)
            + (if b.phase == "scene" and not busy then 32 else 0) + (if b.rs_retask then 64 else 0)
        local off = 0
        for i, group in RS_GROUPS do
            if V.ai_off[group] then
                off += 2 ^ (i - 1)
            end
        end
        vise.events.emit("lp.rs.backup.step", string.format("%s %s %s %s %s %s %s %s %s %d %.3f %.3f %d", b.task, b.phase,
            V.hex(b.car), V.hex(b.ped), V.hex(me), hex(mine), hex(last), hex(s ~= nil and s.vehicle or nil),
            hex(s ~= nil and s.driver or nil), math.floor(flags), b.t, b.rs_dt, math.floor(off)))
        b.rs_dt, b.rs_retask = 0, nil
    end

    function step(me: string, dt: number, b: any)
        b.t += dt
        if b.phase == "load" then
            local ok_l, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", b.model)
            local ok_p, ready = call("STREAMING::HAS_MODEL_LOADED", "u64->b", b.ped_model)
            if loaded == true and not (ok_p and ready == true) and b.t > 4 and b.task ~= "swat" and b.ped_model ~= C.GHOST_MODEL then
                -- this uniform does not come: the officer every session has loaded
                call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", b.ped_model)
                b.ped_model = C.GHOST_MODEL
                call("STREAMING::REQUEST_MODEL", "u64->", b.ped_model)
            end
            loaded = loaded == true and ok_p and ready == true
            if ok_l and loaded == true then
                if not b.asked and (b.task == "chase" or b.task == "chase2") then
                    local sp = chase_spot(me, 25, 32, 45, me, 12) -- not into standing traffic
                    local px, py = pos(me)
                    if sp ~= nil and px ~= nil then
                        b.x, b.y, b.z = sp[1], sp[2], sp[3] + 0.3
                        b.h = math.atan2(-((px :: number) - sp[1]), (py :: number) - sp[2])
                    end
                end
                b.asked = true
                local ok, taken = pcall(vise.native.call, "VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", b.model, b.x, b.y, b.z, b.h)
                if ok and taken == 0 and b.t < 6 then -- the game's create queue is busy
                    return
                end
                if ok and taken == 1 then
                    b.phase, b.t = "find_car", 0
                    return
                end
                log("backup: car refused: " .. tostring(taken))
            elseif b.t < 6 then
                return
            else
                log("backup: model not loaded after 6 s")
            end
            V.release_backup(nil, true, b)
            hint("RADIO", "Expedition : aucune unite disponible pour le moment.", 4)
            return
        end
        if b.phase == "find_car" then
            local t_a = now_ms()
            local car = find_near(M.nearby_vehicles(me), b.model, b.x, b.y, 30, true, b.known)
            local t_b = now_ms()
            if car ~= nil then
                b.car = car
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
                V.stage_unit_vehicle(car, true)
                local cx, cy, cz = pos(car)
                if cx ~= nil then
                    b.x, b.y, b.z = cx :: number, cy :: number, cz :: number
                end
                local t_c = now_ms()
                local ok, taken = pcall(V.create_ped, b.ped_model or C.GHOST_MODEL, b.x + 2.5, b.y, b.z, 0.0)
                local t_d = now_ms()
                -- only now: the officer must appear near you, the nearby lists reach 50-66 m
                if b.far ~= nil then
                    local len = V.jump_to_far(car, b.far, me)
                    V.stage_unit_vehicle(car, true)
                    b.jumped = true
                    log(string.format("backup: car moved to a road point %.0f m away", len))
                end
                local t_e = now_ms()
                if t_e - t_a > 30 then
                    log(string.format("backup: find_car took %.0f ms (find %.0f, claim %.0f, officer %.0f, move %.0f)", t_e - t_a, t_b - t_a, t_c - t_b, t_d - t_c, t_e - t_d))
                end
                if ok and taken == 1 then
                    b.phase, b.t = "find_ped", 0
                else
                    log("backup: officer refused: " .. tostring(taken))
                    V.release_backup(nil, true, b)
                    hint("RADIO", "Expedition : aucune unite disponible pour le moment.", 4)
                end
            elseif b.t > 6 then
                log(string.format("backup: car not found within 30 m of (%.0f, %.0f) after %.0f s", b.x, b.y, b.t))
                V.release_backup(nil, true, b)
                hint("RADIO", "Expedition : aucune unite disponible pour le moment.", 4)
            end
            return
        end
        if b.phase == "find_ped" then
            local ped = find_near(V.nearby_peds(me), b.ped_model or C.GHOST_MODEL, b.x, b.y, 40, false, b.known)
            if ped ~= nil and vehicle_of(ped) == nil then
                b.ped = ped
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
                call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true) -- only while the unit is being set down, see below
                call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, false)
                V.keep_driver(ped, true)
                call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, b.car, -1)
                b.phase, b.t = "seat", 0
            elseif b.t > 6 then
                log("backup: officer not found")
                V.release_backup(nil, true, b)
                hint("RADIO", "Expedition : aucune unite disponible pour le moment.", 4)
            end
            return
        end
        if b.ped == nil or b.car == nil or not valid(b.ped) or not valid(b.car) or is_dead(b.ped) then
            -- an officer who was shot stays where he fell, the unit is cleared away once you have left
            if not V.backup_crew_promote(b) then
                V.release_backup(nil, not b.visible and not b.recruited, b)
                return
            end
        end
        if b.phase == "crew" then
            if V.backup_crew_spawn(me, dt, b) then
                b.phase, b.t, b.crew_ready = "seat", 0, true
            end
            return
        end
        if b.phase == "seat" then
            if driver_of(b.car) == b.ped then
                if b.task == "swat" and not b.crew_ready then
                    b.phase, b.t = "crew", 0
                    return
                end
                call("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", b.car, true, true, false)
                b.phase, b.t, b.task_t = "lights", 0, 99
                V.shop_touched[b.car] = true
                local shop = C.SHOP_PRESETS and C.SHOP_PRESETS[b.model]
                local preset = b.preset or (shop ~= nil and shop.preset or nil)
                if preset == nil or not call("VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", b.car, preset) then
                    local okd, job = pcall(V.shop_dress_fast, b.car, b.model)
                    if okd and job ~= nil then b.dress, b.phase, b.t = job, "dress", 0 end
                elseif b.task ~= "swat" then
                    b.check_lights = true
                end
                hint("RADIO", b.unit .. ": 10-4, en route vers votre position.", 5)
            elseif b.t > 5 then
                V.release_backup(nil, true, b)
            end
            return
        end
        if b.phase == "dress" then
            local okd, done = pcall(V.shop_dress_fast_step, b.dress, 1)
            if not okd or done == true or b.t > 30 then
                if not okd then
                    log("backup: dressing failed: " .. tostring(done))
                end
                V.shop_dress_cancel(b.dress) -- nothing to do when it is finished
                b.phase, b.t, b.dress = "lights", 0, nil
            end
            return
        end
        if b.phase == "lights" and b.check_lights then
            if b.t < 0.7 then return end -- let the vehicle preset settle
            b.check_lights = nil
            local shop = C.SHOP_PRESETS and C.SHOP_PRESETS[b.model]
            local fitted = false
            for _, slot in C.EMERGENCY_SLOTS do
                local ok, item = call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->u32", b.car, slot)
                fitted = fitted or (ok and type(item) == "number" and item ~= 0 and item ~= 0xFFFFFFFF)
            end
            if not fitted or (shop ~= nil and shop.complete) then
                local okd, job = pcall(V.shop_dress_service, b.car, b.model)
                if okd and job ~= nil then
                    b.dress, b.phase, b.t = job, "dress", 0
                    return
                end
            end
        end
        if b.phase == "lights" and (b.task == "chase" or b.task == "chase2") and not b.cruised then
            -- user 2026-12-17: it starts far behind and drives like a normal patrol before it joins
            b.cruised = true
            local s = M.stop()
            local sp: { number }? = nil
            if s ~= nil and s.stage == "pursuit" and not s.foot and s.vehicle ~= nil and valid(s.vehicle) then
                sp, b.ahead = ring_spot(me, s.vehicle, b.car)
            end
            b.ring = sp ~= nil
            b.ring_z = if sp ~= nil then sp[3] else nil
            sp = sp or chase_spot(me, 100, 140, 190, b.car) or chase_spot(me, 60, 100, 320, b.car)
            b.spot = if sp ~= nil then { sp[1], sp[2] } else nil
            if sp ~= nil then
                V.jump_to_far(b.car, sp, me)
                V.stage_unit_vehicle(b.car, false)
                b.phase, b.t, b.task_t = "cruise", 0, 99
                log(string.format("backup: %s unit patrols %.0f m %s", b.task, dist_between(me, b.car),
                    if not b.ring then "behind" elseif b.ahead then "away, ahead of the suspect" else "away, beside the suspect"))
            else
                V.stage_unit_vehicle(b.car, false)
                log("backup: no road point far behind, unit joins from here")
            end
            call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", b.ped, true)
            b.visible = true
            return
        end
        if b.phase == "lights" and not b.visible and not b.recruited then
            if b.task == "swat" and b.t < 0.7 then return end -- let the vehicle preset settle
            if b.task == "swat" then
                local ok, current = call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE", "h,u32->u32", b.car, 0x805D8F10)
                if ok and type(current) == "number" and current ~= 0 and current ~= 0xFFFFFFFF and current ~= 0x9F8F7F78 then
                    call("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", b.car, current)
                end
                if current ~= 0x9F8F7F78 then call("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32,b->", b.car, 0x9F8F7F78, false) end
            end
            V.stage_unit_vehicle(b.car, false)
            for _, m in V.backup_members(b) do
                call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", m.ped, true)
                if V.show_spawned_ped ~= nil then V.show_spawned_ped(m.ped) end
            end
            b.visible = true
        end
        if b.visible and not b.vulnerable then
            -- protected while the car is put down and the ground loads, then an officer like any other
            b.visible_t = (b.visible_t or 0) + dt
            if b.visible_t >= C.BACKUP_VULNERABLE_S or b.phase == "scene" then
                b.vulnerable = true
                for _, m in V.backup_members(b) do
                    call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", m.ped, false)
                end
            end
        end
        b.rs = true
        rs_step(me, dt, b)
        if b.task == "swat" and V.backups[b.task] == b then
            V.backup_crew_arm(dt, b)
            V.backup_crew_scene(dt, b)
        end
    end

    -- ---------------------------------------------------------------------
    -- Radio traffic
    -- ---------------------------------------------------------------------
    C.CHATTER = {
        "%s : 10-8, remise en service.",
        "%s : montrez-moi 10-97 a la station-service sur l'autoroute.",
        "%s : execution d'une assiette, en attente.",
        "%s : controle routier, berline blanche, deux occupants.",
        "%s : Code 4, un en garde a vue.",
        "%s : 10-7 pour la pause repas.",
        "%s : ignorance, mauvais vehicule.",
        "Le central : toute unite proche de la marina, signalement d'une fete bruyante.",
        "Le central : soyez a l'affut d'un pick-up rouge, vu pour la derniere fois en direction sud.",
        "%s : 10-15, en route vers le commissariat.",
        "Expedition : %s, copiez votre dernier ?",
        "%s : 10-4, effacement de la scene.",
        "Le central : attention a toutes les unites, le pont est ferme pour reparations.",
        "%s : demande de depanneuse, collision entre deux voitures, aucun blesse.",
    }
    -- the voice clip of each line above: { "u", line number of the unit clips }, { "d", clip id } or { "dcopy" }
    C.CHATTER_CLIP = {
        { "u", 1 }, { "u", 2 }, { "u", 3 }, { "u", 4 }, { "u", 5 }, { "u", 6 }, { "u", 7 },
        { "d", "ch_d1" }, { "d", "ch_d2" }, { "u", 8 }, { "dcopy" }, { "u", 9 }, { "d", "ch_d3" }, { "u", 10 },
    }
    C.CHATTER_MIN_S, C.CHATTER_MAX_S = 70, 160
    V.chatter_t = 90.0
    V.radio_chatter = store.get("radio_chatter") ~= false

    function V.update_chatter(dt: number)
        if not V.radio_chatter then
            return
        end
        V.chatter_t -= dt
        if V.chatter_t > 0 then
            return
        end
        V.chatter_t = C.CHATTER_MIN_S + rand() * (C.CHATTER_MAX_S - C.CHATTER_MIN_S)
        local s = M.stop()
        if s ~= nil and (s.stage == "pursuit" or s.stage == "stopped") then
            return -- the channel stays clear for the player
        end
        local i = math.floor(rand() * #C.CHATTER) + 1
        local ui = math.floor(rand() * #C.BACKUP_UNITS) + 1
        hint("RADIO", (string.gsub(C.CHATTER[i], "%%s", C.BACKUP_UNITS[ui])), 5)
        -- spoken too (clips made by tools/make_dispatch_voice.py: other units and dispatch)
        local c = C.CHATTER_CLIP[i]
        if c ~= nil and V.say ~= nil then
            local id = if c[1] == "u" then string.format("ch_u%d_%d", ui, c[2])
                elseif c[1] == "dcopy" then string.format("ch_dcopy_%d", ui) else c[2]
            V.say({ id }, true)
        end
    end

    -- the player's codes from the F4 menu
    C.CODES = {
        copy = { text = "Vous : 10-4, copie.", voice = { "j_clear" } },
        code4 = { text = "Vous : Code 4, la scene est securisee. Aucune autre unite n'est necessaire.", voice = { "j_clear" } },
        inservice = { text = "Vous : 10-8, remise en service.", voice = { "j_on_duty" } },
        status = { text = "Vous : le central, montrez-moi le statut ?", voice = nil },
    }
    function V.radio_code(id: string)
        local c = C.CODES[id]
        if c == nil then
            return
        end
        hint("RADIO", c.text, 4)
        if id=="inservice" then V.radio_hold_dispatch=false end
        if c.voice ~= nil then
            V.say(c.voice)
        end
        if id == "code4" then
            V.release_backup("code 4", false)
            if V.clear_roadblock~=nil then V.clear_roadblock(V.tick_me,nil) end
            if V.clear_air_support~=nil then V.clear_air_support(V.tick_me) end
        elseif id == "status" then
            local s = M.stop()
            local what = if s ~= nil then "on a call, " .. string.lower(s.kind.title or "call")
                elseif V.respond ~= nil then "en route to " .. V.respond.place.name
                else "available"
            hint("RADIO", "Expedition : copie, vous montrez " .. what .. ".", 5)
        end
    end
end
