local T = require("vise_test")
local install = require("leonida_responder/missions/shootout")

local function fixture()
    local V, tasks, messages, dead = {}, {}, {}, {}
    local hidden, removed = {}, {}
    local positions = { player = { 95, 0, 0 }, suspect = { 0, 0, 0 } }
    local function pos(ped) return table.unpack(positions[ped] or { 0, 0, 0 }) end
    local function distance(a, p)
        local x, y = pos(a)
        return math.sqrt((x - p.x)^2 + (y - p.y)^2)
    end
    V.foot_street_z = function() return 0 end
    V.foot_ground_z = function() return 0 end
    V.spawn_in_view = function() return false end
    V.native_give = function() return true end
    V.native_arm = function() end
    V.show_spawned_ped = function() end
    V.keep_driver = function() end
    V.delete_entity = function() end
    V.ped_on_spawn_level = function()return true end
    V.ai = function(_, name, _, ped, target)
        table.insert(tasks, { name, ped, target }); return true
    end
    local marked, xp = 0, 0
    install({ V = V, log = function() end, hint = function(_, body) table.insert(messages, body) end,
        call = function(name)
            if name == "PED::GET_PED_RELATIONSHIP_GROUP_HASH" then return true, 12 end
            if name == "PED::ADD_RELATIONSHIP_GROUP" then return true, true end
            if name == "STREAMING::REQUEST_MODEL" then return true end
            if name == "ENTITY::IS_ENTITY_VISIBLE" then return true, not hidden.suspect end
            if name == "ENTITY::GET_ENTITY_ALPHA" then return true, if hidden.suspect then 0 else 255 end
            return true, false
        end,
        pos = pos, valid = function(ped) return ped ~= nil end, is_dead = function(ped) return dead[ped] == true end,
        rand = function() return 0 end, pick = function(list) return list[1] end,
        dist_between = function(a,b) local x,y = pos(b); return distance(a,{x=x,y=y}) end,
        place_dist = distance, vehicle_of = function() return nil end,
        mark_search = function() marked += 1; return marked end, remove_blip = function() end,
        mark_enemy = function() return 17 end,
        remove_enemy = function(id) table.insert(removed,id) end,
        add_xp = function(amount) xp += amount end, next_call = function() end })
    return V, tasks, dead, positions, function() return marked, xp end, hidden, removed
end

T.test("shootout: preparation starts at a safe distance before the player arrives", function()
    local V = fixture()
    T.equal(V.begin_shootout("player", { id = "test", shootout = {2,0} }, {x=0,y=0,z=0}), true)
    V.update_shootout("player", 0.1)
    T.equal(V.shootout.phase, "prepare")
    T.equal(V.shootout.pending ~= nil, true)
    local p = V.shootout.pending
    T.equal((p.x - 95)^2 + p.y^2 > 22^2, true)
end)

T.test("shootout: a confirmed hostile is marked and its blip disappears when neutralized",function()
    local V,_,dead,positions,_,_,removed=fixture()
    positions.player={55,0,0}
    V.shootout={phase="prepare",elapsed=0,prep_time=0,prep_done=false,goal=1,left=0,hostiles_spawned=0,allies_spawned=0,team_two=0,allies=0,
        kind={id="test"},place={x=0,y=0,z=0},actors={},spots={},reserve=0,
        pending={phase="arm",ped="suspect",armed=true,weapon="pistol",x=0,y=0,z=0,timer=0}}
    V.update_shootout("player",0.1)
    T.equal(V.shootout.actors[1].blip,17)
    dead.suspect=true
    V.update_shootout("player",0.7)
    T.equal(removed[1],17)
end)

T.test("shootout: an invisible unrecoverable actor is removed instead of blocking the objective", function()
    local V, _, _, positions, result, hidden, removed = fixture()
    hidden.suspect = true
    positions.player = {0,0,0}
    V.shootout = { phase="fight", elapsed=0, check=0, prep_done=true, place={x=0,y=0,z=0},
        actors={{ped="suspect",team=1,released=true,focus_player=true,weapon="pistol",blip=17}},
        kind={id="test"}, reserve=0, spots={}, swat=false, search_point={x=0,y=0,z=0}, first_search_point={x=0,y=0,z=0} }
    for _=1,20 do V.update_shootout("player",0.6) end
    T.equal(V.shootout.phase,"search")
    T.equal(V.shootout.left,0)
    local marked = result()
    T.equal(marked,1) -- evidence objective
    T.equal(removed[1],17) -- unreachable hostile no longer marked
end)

T.test("shootout: armed criminal attacks a classic patrol on approach", function()
    local V, tasks, _, positions = fixture()
    positions.player = {55,0,0}
    V.shootout = { phase="ready", elapsed=0, prep_done=true, place={x=0,y=0,z=0},
        actors={{ped="suspect",team=1,focus_player=true,weapon="pistol"}}, kind={}, team_two=0, reserve=0, spots={} }
    V.update_shootout("player",0.1)
    T.equal(V.shootout.phase,"fight")
    T.equal(tasks[1][1], "TASK::TASK_COMBAT_PED")
    T.equal(tasks[1][3], "player")
end)

T.test("shootout: both patrol types must collect evidence before the call completes", function()
    for _, swat in {false,true} do
        local V, _, dead, positions, result = fixture()
        dead.suspect = true
        positions.player = {0,0,0}
        V.shootout = { phase="fight", elapsed=0, check=0, prep_done=true, place={x=0,y=0,z=0},
            actors={{ped="suspect",team=1,released=true}}, kind={}, reserve=0, spots={}, swat=swat,
            search_point={x=0,y=0,z=0}, first_search_point={x=0,y=0,z=0} }
        V.update_shootout("player",0.1)
        T.equal(V.shootout.phase,"search")
        local count, earned = result()
        T.equal(count,1)
        T.equal(earned,0)
        T.equal(V.check_shootout_scene("player"),true)
        T.equal(V.shootout,nil)
        local _, xp = result()
        T.equal(xp,if swat then 130 else 80)
    end
end)
