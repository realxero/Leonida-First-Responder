-- Citizen movement, removal of restraints, physical vehicle search, and towing.
return function(M: any)
local C, V = M.C, M.V
local call, hint, valid, pos, is_dead = M.call, M.hint, M.valid, M.pos, M.is_dead
local vehicle_of, player_ped, dist_between, pick, remove_prompt = M.vehicle_of, M.player_ped, M.dist_between, M.pick, M.remove_prompt
type Stop = any

function V.uncuff(s: Stop)
    if not s.cuffed or not valid(s.driver) then return end
    s.cuffed = false
    V.uncuff_ped(s.driver)
    hint("ARRET DE CIRCULATION", "Menottes retirees. Le controle continue.", 4)
end

function V.follow_label(s: Stop): string
    return if V.following == s then "Attendre ici" else "Suivez-moi"
end

function V.follow_toggle(s: Stop)
    if s.cuffed or vehicle_of(s.driver) ~= nil then
        hint("ARRET DE CIRCULATION", "Retirez les menottes et faites sortir la personne d'abord.", 4)
        return
    end
    if V.following == s then
        V.following = nil
        call("TASK::CLEAR_PED_TASKS", "h,b->", s.driver, true)
        hint("ARRET DE CIRCULATION", "La personne attend ici.", 4)
    else
        V.following, V.follow_t = s, 99
        V.keep_driver(s.driver, true)
        hint("ARRET DE CIRCULATION", "La personne vous suit.", 4)
    end
end

function V.follow_tick(s: Stop, me: string, dt: number)
    if V.following ~= s then return end
    if s.cuffed or s.stage ~= "stopped" or vehicle_of(s.driver) ~= nil then V.following = nil; return end
    V.follow_t += dt
    if V.follow_t >= 1.5 and dist_between(me, s.driver) > 1.6 and vehicle_of(me) == nil then
        V.follow_t = 0
        V.ai("follow_suspect", "TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", s.driver, me, -1, 1.2, 1.0)
    end
end

-- Convert a traffic stop to an on-foot stop before a tow removes its car.
function V.detach_car(car: string): boolean
    local s = M.stop()
    if s == nil or s.foot or s.vehicle ~= car or not valid(s.driver) or is_dead(s.driver) then return true end
    if s.stage ~= "stopped" then return false end
    if vehicle_of(s.driver) == car then
        call("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, 1)
        call("PED::_WARP_PED_OUT_OF_VEHICLE", "h->", s.driver)
        if vehicle_of(s.driver) == car then return false end
    end
    V.keep_driver(s.driver, true)
    remove_prompt(s.prompt)
    s.prompt = nil
    if V.stop_page ~= nil then V.close_stop_page() end
    if V.close_radio_dialog ~= nil then V.close_radio_dialog() end
    V.talk_open = false
    local data: any = s.record
    data.towed = true
    s.foot, s.vehicle, s.stage, s.timer = true, s.driver, "stopped", 0
    s.driver_out, s.leaving, s.ai_ok, s.pull = true, nil, false, nil
    hint("ARRET DE CIRCULATION", "Vehicule remorque. Continuez le controle de la personne.", 5)
    return true
end

-- Physical searches are completed one compartment at a time; the result is
-- only recorded when the officer stays next to the vehicle during the search.
C.SEARCH_ORDER = { "driver", "passenger", "rear", "trunk" }
C.SEARCH_AREAS = { driver = "Siege conducteur", passenger = "Siege passager", rear = "Places arriere", trunk = "Coffre" }

function V.search_area(s: Stop, me: string): (string?, number)
    local x, y = pos(me)
    local cx, cy = pos(s.vehicle)
    local ok, fx, fy = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", s.vehicle)
    if x == nil or cx == nil or not ok or type(fx) ~= "number" or type(fy) ~= "number" then return nil, 0 end
    local dx, dy = x - cx, (y :: number) - (cy :: number)
    local ahead, right = dx * fx + dy * fy, dx * fy - dy * fx
    if ahead < -1.7 then return "trunk", 5 end
    if ahead < -0.35 then return "rear", if right < 0 then 2 else 3 end
    return if right < 0 then "driver" else "passenger", if right < 0 then 0 else 1
end

function V.begin_vehicle_search(s: Stop, area: string)
    local me = player_ped()
    if me == nil or s.foot or not valid(s.vehicle) or not s.driver_out or vehicle_of(s.driver) ~= nil then
        hint("RECHERCHE", "Faites sortir le conducteur d'abord.", 4)
        return
    end
    if V.searching ~= nil then return end
    local here, door = V.search_area(s, me)
    if vehicle_of(me) ~= nil or dist_between(me, s.vehicle) > 5 or here ~= area then
        hint("RECHERCHE", "Placez-vous pres de la partie a fouiller.", 5)
        return
    end
    local r: any = s.record
    if r.searched or (r.areas ~= nil and r.areas[area]) then
        hint("RECHERCHE", "Cette partie a deja ete fouillee.", 4)
        return
    end
    if r.spot == nil then r.spot = pick(C.SEARCH_ORDER) end
    local x, y = pos(me)
    local cx, cy = pos(s.vehicle)
    if x ~= nil and cx ~= nil then
        call("ENTITY::SET_ENTITY_HEADING", "h,f32->", me, math.deg(math.atan2(-(cx - x), (cy :: number) - (y :: number))))
    end
    call("VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", s.vehicle, door, false, false)
    V.ai("search", "TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", me, 0xA23C560A, 3000, true, 0, 0.0, false)
    V.searching = { s = s, left = 3, area = area, door = door }
    hint("RECHERCHE", "Fouille en cours...", 3)
end

function V.search_tick(s: Stop, me: string, dt: number)
    local job = V.searching
    if job == nil or job.s ~= s then return end
    job.left -= dt
    local cancel = s.foot or s.stage ~= "stopped" or vehicle_of(me) ~= nil or dist_between(me, s.vehicle) > 7
    if job.left > 0 and not cancel then return end
    V.searching = nil
    call("TASK::CLEAR_PED_TASKS", "h,b->", me, true)
    if cancel then return end
    local r: any = s.record
    r.areas = r.areas or {}
    r.areas[job.area] = true
    if r.contraband ~= nil and r.spot == job.area then
        r.searched = true
        V.result("RECHERCHE", "Vous avez trouve " .. r.contraband.text .. " dans la voiture.")
        if V.evidence_found ~= nil then V.evidence_found(r, "car") end -- affichage/evidence.luau
    elseif r.contraband == nil and r.areas.driver and r.areas.passenger and r.areas.rear and r.areas.trunk then
        r.searched = true
        V.result("RECHERCHE", "Rien d'illegal dans la voiture.")
    else
        V.result("RECHERCHE", "Rien dans cette partie. Continuez la fouille.")
    end
end

function V.vehicle_search_menu(s: Stop, reopen: any)
    if M.stop() ~= s or s.foot then return end
    local rows = {}
    local r: any = s.record
    for _, area in C.SEARCH_ORDER do
        table.insert(rows, { text = C.SEARCH_AREAS[area], enabled = not r.searched and not (r.areas and r.areas[area]) })
    end
    local ok = V.radio_dialog("FOUILLER LE VEHICULE", rows, {
        valid = function() return M.stop() == s and not s.foot and s.stage == "stopped" end,
        reopen = function() V.vehicle_search_menu(s, reopen) end,
        on_select = function(index: number)
            V.talk_open = false
            if M.stop() == s then V.begin_vehicle_search(s, C.SEARCH_ORDER[index]) end
            V.menu_next = reopen
        end,
        on_cancel = function() V.talk_open = false end,
    })
    V.talk_open = ok == true
end
end
