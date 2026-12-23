-- Parked support units for roadblocks and tactical scenes. Vehicle creation
-- is staged within the player's streamed entity list, then moved to a checked
-- destination. GET_CLOSEST_VEHICLE is unsafe on this build and is never used.
return function(M: any)
    local C,V=M.C,M.V
    local call,pos,valid=M.call,M.pos,M.valid
    local officer_model="0x48FA43A3052A9F80" -- vise-validate: model-hash; Key Lento police
    local riot="0x0BB9FDEFC4BDE3DB" -- vise-validate: model-hash; NOOSE Riot
    local jobs,late={},{}
    local pending=nil
    local poll=0
    local ped_out=buffer.create(16)

    local function point(h: string): any
        if not valid(h) then return nil end
        local x,y,z=pos(h)
        return if x~=nil and y~=nil and z~=nil then {x=x,y=y,z=z} else nil
    end

    local function distance(a: any,b: any): number
        return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
    end

    local function offset(p: any,fx: number,fy: number,ahead: number,side: number): any
        return {x=p.x+fx*ahead+fy*side,y=p.y+fy*ahead-fx*side,z=p.z}
    end

    local function free(me: string,p: any,radius: number,ignore: string?): boolean
        local player=point(me)
        if player==nil or distance(player,p)<radius+1 then return false end
        local ok,occupied=call("MISC::IS_POSITION_OCCUPIED","v3,f32,b,b,b,b,b,h,b->b",p.x,p.y,p.z,radius,false,true,true,false,false,ignore or me,false)
        return ok and occupied==false
    end

    local function ground(p: any,road: boolean): any
        local z=V.ground_z(p.x,p.y,p.z)
        if z==nil or math.abs(z-p.z)>1.4 or (road and not V.is_on_road(p.x,p.y,z)) then return nil end
        return {x=p.x,y=p.y,z=z}
    end

    local function destination(me: string,job: any): any
        local anchor=job.anchor
        local roads={}
        if anchor.fx~=nil then table.insert(roads,anchor)
        elseif V.park_road_node~=nil then
            -- A nearby road node is safer than parking in a shop or on a roof.
            local offsets={{0,0},{25,0},{-25,0},{0,25},{0,-25},{40,0},{0,40},{-40,0},{0,-40}}
            local pass=job.plan_pass or 0
            job.plan_pass=pass+1
            for i=1,3 do
                local delta=offsets[(pass*3+i-1)%#offsets+1]
                local n=V.park_road_node(anchor.x+delta[1],anchor.y+delta[2],anchor.z)
                if n~=nil then
                    local angle=math.rad(n[4])
                    local r={x=n[1],y=n[2],z=n[3],fx=-math.sin(angle),fy=math.cos(angle)}
                    if distance(r,anchor)<65 and math.abs(r.z-anchor.z)<4 then table.insert(roads,r) end
                end
            end
        end
        for _,road in roads do
            for _,ahead in {7,14,20} do
                for _,side in (if ahead==20 then {3.5,-3.5} else {6,-6,8,-8}) do
                    local p=ground(offset(road,road.fx,road.fy,ahead,side),false)
                    if p~=nil and free(me,p,3.2) then
                        local front=ground(offset(p,road.fx,road.fy,2,0),false)
                        local rear=ground(offset(p,road.fx,road.fy,-2,0),false)
                        if front==nil or rear==nil or math.abs(front.z-rear.z)>0.9 then continue end
                        local off=ground(offset(p,road.fx,road.fy,-4.1,0),false)
                        if job.officer and (off==nil or not free(me,off,0.9)) then continue end
                        p.heading=math.deg(math.atan2(-road.fx,road.fy))
                        p.officer=off
                        return p
                    end
                end
            end
        end
        return nil
    end

    local function stage(me: string,job: any,kind: string): any
        local player=point(me)
        if player==nil then return nil end
        local dst=if kind=="ped" then job.destination.officer else job.destination
        if dst==nil then return nil end
        local direct=distance(player,dst)<50 and free(me,dst,if kind=="ped" then 1 else 3.2)
        if direct and not V.spawn_in_view(dst.x,dst.y,dst.z) then
            return {x=dst.x,y=dst.y,z=dst.z+0.5,heading=job.destination.heading}
        end
        local ok,fx,fy=call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",M.vehicle_of(me) or me)
        if ok and type(fx)=="number" and type(fy)=="number" then
            for _,behind in {16,22,32} do
                for _,side in {0,6,-6} do
                    local p=ground(offset(player,fx,fy,-behind,side),kind=="vehicle")
                    if p~=nil and free(me,p,if kind=="ped" then 1 else 3.2) and not V.spawn_in_view(p.x,p.y,p.z) then
                        p.z+=0.5; p.heading=math.deg(math.atan2(-fx,fy)); return p
                    end
                end
            end
        end
        if V.unit_spot~=nil then
            local x,y,z,h=V.unit_spot(me)
            if x~=nil and y~=nil and z~=nil then
                local p=ground({x=x,y=y,z=z},kind=="vehicle")
                if p~=nil and distance(player,p)<45 and free(me,p,if kind=="ped" then 1 else 3.2) then
                    p.z+=0.5; p.heading=math.deg(h or 0); return p
                end
            end
        end
        if direct then return {x=dst.x,y=dst.y,z=dst.z+0.5,heading=job.destination.heading} end
        return nil
    end

    local function model_is(h: string,model: string): boolean
        if not valid(h) then return false end
        local ok,key=call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
        return ok and type(key)=="string" and key:upper()==model:upper()
    end

    local function find(me: string,request: any): string?
        local list=if request.kind=="vehicle" then M.nearby_vehicles(me) else V.nearby_peds(me)
        if request.kind=="ped" then
            buffer.fill(ped_out,0,0)
            local p=request.at
            local ok,found=call("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,i32->b",p.x,p.y,p.z,7,true,false,ped_out,false,false,true,-1)
            if ok and found==true then table.insert(list,buffer.readstring(ped_out,0,16)) end
        end
        local best,score=nil,math.huge
        for _,h in list do
            if not request.known[h] and h~=me and model_is(h,request.model) then
                local p=point(h)
                if p~=nil then
                    local d=distance(p,request.at)
                    if d<8 and d<score and (request.kind~="vehicle" or M.driver_of(h)==nil) then best,score=h,d end
                end
            end
        end
        return best
    end

    local function remove(me: string?,h: string?,model: string,kind: string)
        if h==nil or not model_is(h,model) then return end
        if kind=="ped" then
            if V.scene_friendly~=nil then V.scene_friendly[h]=nil end
            V.keep_driver(h,false)
        elseif (me~=nil and M.vehicle_of(me)==h) or M.driver_of(h)~=nil then
            call("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,false)
            call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS","h,b->",h,false)
            call("VEHICLE::SET_VEHICLE_DOORS_LOCKED","h,i32->",h,1)
            call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED","buf->",M.handle_buf(h))
            return
        end
        V.delete_entity(h)
    end

    local function sync_busy()
        V.parked_spawn_busy=pending~=nil or #late>0
    end

    function V.cancel_park_support(owner: any,me: string?,unloading: boolean?)
        if owner==nil then return end
        local job=owner.parked_unit
        if job==nil then return end
        owner.parked_unit=nil
        job.cancelled=true
        if pending~=nil and pending.job==job then
            local h=if me~=nil then find(me,pending) else nil
            if h~=nil then remove(me,h,pending.model,pending.kind)
            elseif not unloading then pending.t=0; table.insert(late,pending) end
            pending=nil
        end
        remove(me,job.ped,job.officer_model,"ped")
        remove(me,job.car,job.model,"vehicle")
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",job.model)
        if job.officer then call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",job.officer_model) end
        sync_busy()
    end

    function V.clear_park_supports(me: string?)
        for _,job in jobs do V.cancel_park_support(job.owner,me,true) end
        if me~=nil then for _,request in late do remove(me,find(me,request),request.model,request.kind) end end
        table.clear(jobs);table.clear(late);pending=nil;sync_busy()
    end

    function V.request_park_support(owner: any,anchor: any,model: string,officer: boolean,look: any?)
        if owner.parked_unit~=nil or model==nil or (officer and V.create_ped==nil) then return end
        local job={owner=owner,anchor=anchor,model=model,officer=officer,phase="plan",age=0,tries=0,
            preset=if look~=nil then look.preset else nil,officer_model=if look~=nil then look.ped else officer_model}
        owner.parked_unit=job
        table.insert(jobs,job)
        call("STREAMING::REQUEST_MODEL","u64->",model)
        if officer then call("STREAMING::REQUEST_MODEL","u64->",job.officer_model) end
    end

    local function defer(job: any)
        job.next_try=job.age+1
    end

    local function place(me: string,job: any,request: any,h: string)
        local dst=job.destination
        if request.kind=="vehicle" then
            if not free(me,dst,3.2,h) then dst=destination(me,job);job.destination=dst end
            if dst==nil then remove(me,h,request.model,request.kind);defer(job);return end
            job.car=h
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY","h,b,b->",h,true,true)
            call("ENTITY::SET_ENTITY_VISIBLE","h,b->",h,false)
            call("ENTITY::SET_ENTITY_COLLISION","h,b,b,b->",h,false,false,false)
            call("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,true)
            call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",h,dst.x,dst.y,dst.z+0.5,false,false,false,0.0)
            call("ENTITY::SET_ENTITY_HEADING","h,f32->",h,dst.heading)
            call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY","h,b,i32,b->b",h,false,0,false)
            call("ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,true)
            call("ENTITY::SET_ENTITY_COLLISION","h,b,b,b->",h,true,true,false)
            local shop=C.SHOP_PRESETS and C.SHOP_PRESETS[job.model]
            local preset=job.preset or (shop~=nil and shop.preset or nil)
            if preset~=nil then call("VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH","h,u32->",h,preset) end
            call("VEHICLE::SET_VEHICLE_DOORS_LOCKED","h,i32->",h,2)
            call("ENTITY::SET_ENTITY_VISIBLE","h,b->",h,true)
            call("ENTITY::SET_ENTITY_ALPHA","h,i32,b->",h,255,false)
            job.phase,job.ready_at="lights",job.age+0.75
            M.log("parked support: vehicle on site "..job.model)
        else
            local p=dst.officer
            if p==nil or not free(me,p,0.7,h) then
                local angle=math.rad(dst.heading)
                for _,side in {-3.5,3.5} do
                    local candidate=ground(offset(dst,-math.sin(angle),math.cos(angle),-1,side),false)
                    if candidate~=nil and free(me,candidate,0.7,h) then p=candidate;break end
                end
            end
            if p==nil or not free(me,p,0.7,h) then remove(me,h,request.model,request.kind);defer(job);return end
            job.ped=h
            call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY","h,b,b->",h,true,true)
            call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",h,p.x,p.y,p.z+0.8,false,false,false,0.0)
            call("ENTITY::SET_ENTITY_HEADING","h,f32->",h,dst.heading+180)
            V.show_spawned_ped(h)
            V.scene_friendly=V.scene_friendly or {};V.scene_friendly[h]=true
            V.keep_driver(h,true)
            call("TASK::TASK_STAND_STILL","h,i32->",h,-1)
            job.phase="done"
            M.log("parked support: officer at the roadblock")
        end
    end

    local function can_spawn(kind: string): boolean
        if pending~=nil or #late>0 or V.sp~=nil then return false end
        for _,b in V.backups or {} do
            if b.phase=="load" or b.phase=="find_car" or b.phase=="find_ped" or b.phase=="crew" then return false end
        end
        if kind=="ped" and V.shootout~=nil and V.shootout.pending~=nil then return false end
        return true
    end

    function V.update_park_supports(me: string,dt: number)
        poll-=dt
        for _,job in jobs do job.age+=dt end
        if poll>0 then return end
        poll=0.15
        for i=#late,1,-1 do
            local r=late[i];r.t+=0.15
            local h=find(me,r)
            if h~=nil then remove(me,h,r.model,r.kind);table.remove(late,i)
            elseif r.t>5 then table.remove(late,i) end
        end
        if pending~=nil then
            local r=pending;r.t+=0.15
            local h=find(me,r)
            if h~=nil then pending=nil;place(me,r.job,r,h)
            elseif r.t>3.5 then
                pending=nil;r.t=0;table.insert(late,r);defer(r.job)
                M.log("parked support: spawn delayed, waiting for cleanup")
            end
        end
        for i=#jobs,1,-1 do
            local job=jobs[i]
            if job.cancelled then table.remove(jobs,i);continue end
            if not M.on_duty() or (V.roadblock~=job.owner and V.shootout~=job.owner) then V.cancel_park_support(job.owner,me);table.remove(jobs,i);continue end
            if job.car~=nil and not model_is(job.car,job.model) and (pending==nil or pending.job~=job) then
                local player=point(me)
                if (job.rebuilds or 0)<1 and player~=nil and distance(player,job.anchor)<110 then
                    remove(me,job.ped,job.officer_model,"ped")
                    job.rebuilds=(job.rebuilds or 0)+1
                    job.car,job.ped,job.destination,job.phase,job.tries=nil,nil,nil,"plan",0
                    M.log("parked support: reacquiring unit within streaming range")
                end
            end
            if job.phase=="lights" and job.age>=job.ready_at then
                if model_is(job.car,job.model) then
                    if job.model==riot then
                        local ok,current=call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","h,u32->u32",job.car,0x805D8F10)
                        if ok and type(current)=="number" and current~=0 and current~=0xFFFFFFFF and current~=0x9F8F7F78 then call("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE","h,u32->",job.car,current) end
                        if current~=0x9F8F7F78 then call("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE","h,u32,b->",job.car,0x9F8F7F78,false) end
                    end
                    call("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",job.car,true,true,false)
                    call("VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS","h,b->",job.car,true)
                    call("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS","h,b->",job.car,true)
                end
                job.phase,job.tries=if job.officer then "ped" else "done",0
            end
            if job.phase=="done" or job.phase=="lights" or job.age>45 or job.tries>=2 or (job.next_try or 0)>job.age then continue end
            local kind=if job.phase=="ped" then "ped" else "vehicle"
            if not can_spawn(kind) then continue end
            local me_at=point(me)
            if me_at==nil or distance(me_at,job.anchor)>200 then continue end
            if job.destination==nil then job.destination=destination(me,job) end
            if job.destination==nil then defer(job);continue end
            local model=if kind=="ped" then job.officer_model else job.model
            local _,loaded=call("STREAMING::HAS_MODEL_LOADED","u64->b",model)
            if loaded~=true and kind=="ped" and model~=officer_model and job.age>12 then
                call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",model) -- this uniform does not come
                job.officer_model=officer_model
                call("STREAMING::REQUEST_MODEL","u64->",officer_model)
            end
            if loaded~=true then continue end
            local at=stage(me,job,kind)
            if at==nil then defer(job);continue end
            local known={}
            local entities=if kind=="vehicle" then M.nearby_vehicles(me) else V.nearby_peds(me)
            for _,h in entities do known[h]=true end
            local ok,taken
            if kind=="vehicle" then ok,taken=call("VISE::_CREATE_VEHICLE","u64,v3,f32->i32",model,at.x,at.y,at.z,math.rad(at.heading))
            else ok,taken=pcall(V.create_ped,model,at.x,at.y,at.z,math.rad(at.heading)) end
            if ok and taken==1 then
                job.tries+=1
                pending={job=job,kind=kind,model=model,at=at,known=known,t=0}
                break
            else defer(job) end
        end
        sync_busy()
    end
end
