local T=require("vise_test")

local function fixture()
    local C,V={PATROL_CARS={"0x1111111111111111"}},{}
    local locations={player={0,0,0},suspect={0,2,0},civilian={0,2,0}}
    local models,objects,bursts={},{},{}
    local stop=nil
    local function pos(h) local p=locations[h]; if p then return table.unpack(p) end end
    V.ground_z=function(_,_,z)return z end
    V.is_on_road=function()return true end
    V.delete_entity=function(h) locations[h]=nil; models[h]=nil; return true end
    local function native(name,_,...)
        local a={...}
        if name=="ENTITY::GET_ENTITY_FORWARD_VECTOR" then return true,0,1,0 end
        if name=="PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING" then
            buffer.writef32(a[4],0,a[1]); buffer.writef32(a[4],4,a[2]); buffer.writef32(a[4],8,a[3]); return true,true
        end
        if name=="MISC::GET_MODEL_DIMENSIONS" then
            buffer.writef32(a[2],0,-1.6);buffer.writef32(a[2],4,-0.15);buffer.writef32(a[2],8,-0.05)
            buffer.writef32(a[3],0,1.6);buffer.writef32(a[3],4,0.15);buffer.writef32(a[3],8,0.05)
            return true
        end
        if name=="MISC::IS_POSITION_OCCUPIED" then return true,false end
        if name=="ENTITY::GET_ENTITY_MODEL" then return true,models[a[1]] end
        if name=="OBJECT::GET_CLOSEST_OBJECT_OF_TYPE" then
            for h in objects do
                local p=locations[h]
                if p and models[h]==a[5] and (p[1]-a[1])^2+(p[2]-a[2])^2+(p[3]-a[3])^2<=a[4]^2 then return true,h end
            end
            return true,nil
        end
        if name=="VISE::_CREATE_OBJECT" then
            local h="prop"..tostring(#objects+1)
            table.insert(objects,h)
            -- Also index it by handle for the lookup above.
            objects[h]=true; locations[h]={a[2],a[3],a[4]};models[h]=a[1]
            return true,1
        end
        if name=="ENTITY::SET_ENTITY_COORDS_NO_OFFSET" then locations[a[1]]={a[2],a[3],a[4]};return true end
        if name=="VEHICLE::SET_VEHICLE_TYRE_BURST" then table.insert(bursts,a[1]);return true end
        if name=="VEHICLE::IS_VEHICLE_TYRE_BURST" then return true,true end
        return true,true
    end
    require("leonida_responder/renforts/roadblock")({C=C,V=V,call=native,pos=pos,valid=function(h)return locations[h]~=nil end,
        hint=function()end,log=function()end,speed=function()return 22 end,on_duty=function()return true end,
        stop=function()return stop end,vehicle_of=function()return nil end,driver_of=function()return nil end,
        nearby_vehicles=function()return {} end,mark=function()return 1 end,remove_blip=function()end})
    return V,locations,bursts,function(value)stop=value end
end

T.test("roadblock: a swept tyre must cross the actual strip at road height",function()
    local V=fixture()
    local site={x=0,y=0,z=0,fx=0,fy=1}
    T.truthy(V.roadblock_crossed(site,{x=0,y=-5,z=0},{x=0,y=5,z=0},0,3))
    T.equal(V.roadblock_crossed(site,{x=8,y=-5,z=0},{x=8,y=5,z=0},0,3),false)
    T.equal(V.roadblock_crossed(site,{x=0,y=-5,z=8},{x=0,y=5,z=8},0,3),false)
    T.equal(V.roadblock_crossed(site,{x=0,y=5,z=0},{x=0,y=-5,z=0},0,3),false)
    site.bidirectional=true
    T.truthy(V.roadblock_crossed(site,{x=0,y=5,z=0},{x=0,y=-5,z=0},0,3))
end)

T.test("roadblock: manual spike strip only affects a pursued vehicle, and clears afterwards",function()
    local V,locations,bursts,set_stop=fixture()
    T.equal(V.request_roadblock("player","manual"),nil)
    for _=1,10 do V.update_roadblock("player",0.2) end
    T.truthy(V.roadblock.armed)
    locations.civilian={0,7,0}
    V.update_roadblock("player",0.2)
    T.equal(#bursts,0)
    local s={stage="pursuit",vehicle="suspect"}
    set_stop(s)
    V.update_roadblock("player",0.2)
    locations.suspect={0,7,0}
    V.update_roadblock("player",0.2)
    T.truthy(#bursts>0)
    for _,h in bursts do T.equal(h,"suspect") end
    for _=1,4 do V.update_roadblock("player",0.2) end
    T.truthy(s.spike_hit)
    local h=V.roadblock.entries[1].handle
    set_stop(nil)
    V.update_roadblock("player",0.2)
    T.equal(V.roadblock,nil); T.equal(locations[h],nil)
end)

T.test("roadblock: automatic setup starts ahead of the actual pursuit",function()
    local V,_,_,set_stop=fixture()
    T.equal(V.request_roadblock("player","auto"),"Aucune poursuite en cours.")
    set_stop({stage="pursuit",vehicle="suspect"})
    T.equal(V.request_roadblock("player","auto"),nil)
    T.truthy(V.roadblock.site.y>100)
    for _=1,10 do V.update_roadblock("player",0.2) end
    T.truthy(V.roadblock.armed)
    T.truthy(#V.roadblock.entries>=2)
end)

T.test("roadblock: a cancelled asynchronous request is cleaned when its prop arrives",function()
    local V,locations=fixture()
    T.equal(V.request_roadblock("player","manual"),nil)
    V.update_roadblock("player",0.2) -- survey
    V.update_roadblock("player",0.2) -- request, handle not claimed yet
    T.truthy(locations.prop1~=nil)
    V.clear_roadblock("player",nil)
    for _=1,5 do V.update_roadblock("player",0.2) end
    T.equal(locations.prop1,nil)
end)

T.test("roadblock: a narrow road still deploys its centre strip",function()
    local V,_,_,set_stop=fixture()
    V.is_on_road=function(x)return math.abs(x)<1 end
    set_stop({stage="pursuit",vehicle="suspect"})
    T.equal(V.request_roadblock("player","auto"),nil)
    for _=1,10 do V.update_roadblock("player",0.2) end
    T.truthy(V.roadblock.armed)
    T.equal(#V.roadblock.entries,1)
end)
