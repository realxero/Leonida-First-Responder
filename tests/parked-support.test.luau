local T=require("vise_test")

local function fixture()
    local C,V={SHOP_PRESETS={}},{}
    local positions={player={x=0,y=0,z=0}}
    local models,vehicles,peds,spawned,deleted={},{},{},{},{}
    local car_count,ped_count=0,0
    local function pos(h) local p=positions[h]; if p then return p.x,p.y,p.z end end
    local function add(kind,model,x,y,z)
        local h
        if kind=="vehicle" then car_count+=1;h="car"..car_count;table.insert(vehicles,h)
        else ped_count+=1;h="ped"..ped_count;table.insert(peds,h) end
        positions[h]={x=x,y=y,z=z};models[h]=model
        table.insert(spawned,{kind=kind,x=x,y=y,z=z})
        return h
    end
    V.ground_z=function()return 0 end
    V.is_on_road=function()return true end
    V.spawn_in_view=function()return false end
    V.keep_driver=function()end
    V.show_spawned_ped=function()end
    V.nearby_peds=function()return table.clone(peds)end
    V.create_ped=function(model,x,y,z) add("ped",model,x,y,z);return 1 end
    V.delete_entity=function(h)deleted[h]=true;positions[h]=nil;models[h]=nil;return true end
    V.park_road_node=function(x,y)return{x,y,0,0}end
    local function call(name,_,...)
        local a={...}
        if name=="MISC::IS_POSITION_OCCUPIED" then return true,false end
        if name=="ENTITY::GET_ENTITY_FORWARD_VECTOR" then return true,0,1,0 end
        if name=="ENTITY::GET_ENTITY_MODEL" then return true,models[a[1]] end
        if name=="VISE::_CREATE_VEHICLE" then add("vehicle",a[1],a[2],a[3],a[4]);return true,1 end
        if name=="ENTITY::SET_ENTITY_COORDS_NO_OFFSET" then positions[a[1]]={x=a[2],y=a[3],z=a[4]};return true end
        if name=="PED::GET_CLOSEST_PED" then return true,false end
        return true,true
    end
    require("leonida_responder/renforts/parked_support")({C=C,V=V,call=call,pos=pos,valid=function(h)return positions[h]~=nil end,
        log=function()end,on_duty=function()return true end,vehicle_of=function()return nil end,driver_of=function()return nil end,
        nearby_vehicles=function()return table.clone(vehicles)end})
    return V,positions,models,spawned,deleted
end

T.test("parked support: distant roadblock creates a police car in range and moves it and an officer beside the strip",function()
    local V,positions,_,spawned,deleted=fixture()
    local owner={};V.roadblock=owner
    V.request_park_support(owner,{x=0,y=105,z=0,fx=0,fy=1},"0x1111111111111111",true)
    for _=1,28 do V.update_park_supports("player",0.2) end
    local unit=owner.parked_unit
    T.equal(unit.phase,"done")
    T.truthy(unit.car~=nil and unit.ped~=nil)
    T.truthy(math.abs(spawned[1].y)<50) -- spawn where the vehicle list can see it
    T.truthy(positions[unit.car].y>100)
    T.truthy(math.abs(positions[unit.ped].y-positions[unit.car].y)<5)
    T.truthy(V.scene_friendly[unit.ped])
    V.cancel_park_support(owner,"player")
    T.truthy(deleted[unit.car] and deleted[unit.ped])
end)

T.test("parked support: tactical scene parks its NOOSE vehicle without creating a duplicate officer",function()
    local V,_,models,spawned,deleted=fixture()
    local scene={};V.shootout=scene
    V.request_park_support(scene,{x=0,y=55,z=0},"0x0BB9FDEFC4BDE3DB",false)
    for _=1,20 do V.update_park_supports("player",0.2) end
    local unit=scene.parked_unit
    T.equal(unit.phase,"done")
    T.equal(models[unit.car],"0x0BB9FDEFC4BDE3DB")
    T.equal(#spawned,1)
    V.shootout=nil
    V.update_park_supports("player",0.2)
    T.truthy(deleted[unit.car])
end)
