-- Roadblock planning inspired by Florinida FR 0.7.0 (GPL-3.0). Uses VISE's
-- asynchronous spawn interface and the existing Leonida pursuit state.
return function(M: any)
    local C, V = M.C, M.V
    require("leonida_responder/renforts/parked_support")(M)
    local call, pos, valid, hint = M.call, M.pos, M.valid, M.hint
    local strip = "0x4CBAC5C3F119EDA8" -- vise-validate: model-hash; spike strip prop
    local barrier = "0xF10876D7D991343B" -- vise-validate: model-hash; road barricade
    local node_out, heading_out = buffer.create(32), buffer.create(16)
    local lo, hi = buffer.create(32), buffer.create(32)
    local late = {}
    local cleanup = {}

    local function announce(body: string, clip: string?)
        hint("RADIO",body,5)
        if clip~=nil and V.say~=nil then V.say({clip},true) end
    end

    local function point(h: string): any
        local x,y,z = pos(h)
        return if x ~= nil and y ~= nil and z ~= nil then {x=x,y=y,z=z} else nil
    end

    local function distance(a: any, b: any): number
        return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
    end

    local function offset(p: any, fx: number, fy: number, ahead: number, side: number): any
        return {x=p.x+fx*ahead+fy*side,y=p.y+fy*ahead-fx*side,z=p.z}
    end

    local function forward(h: string): (number?,number?)
        local ok, x, y = call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", h)
        if not ok or type(x) ~= "number" or type(y) ~= "number" then return nil,nil end
        local len = math.sqrt(x*x+y*y)
        if len < 0.5 or len ~= len then return nil,nil end
        return x/len,y/len
    end

    local function node(p: any, fx: number, fy: number): any
        buffer.fill(node_out,0,0); buffer.fill(heading_out,0,0)
        local ok, found = call("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING", "v3,buf,buf,i32->b",p.x,p.y,p.z,node_out,heading_out,1)
        if not ok or found ~= true then return nil end
        local x,y,z = buffer.readf32(node_out,0),buffer.readf32(node_out,4),buffer.readf32(node_out,8)
        local yaw = buffer.readf32(heading_out,0)
        if x ~= x or y ~= y or z ~= z or yaw ~= yaw or math.abs(yaw)>7 then return nil end
        local nx,ny = -math.sin(yaw),math.cos(yaw)
        if nx*fx+ny*fy<0 then nx,ny=-nx,-ny end
        local at={x=x,y=y,z=z,fx=nx,fy=ny}
        if distance(at,p)>15 or math.abs(z-p.z)>3 then return nil end
        return at
    end

    local function size(model: string): any
        buffer.fill(lo,0,0); buffer.fill(hi,0,0)
        if not call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model,lo,hi) then return nil end
        local x = buffer.readf32(hi,0)-buffer.readf32(lo,0)
        local y = buffer.readf32(hi,4)-buffer.readf32(lo,4)
        local bottom = buffer.readf32(lo,8)
        if y<=0 then y=buffer.readf32(hi,8)-buffer.readf32(lo,8); bottom=buffer.readf32(lo,16) end
        local width=math.max(x,y)
        if x~=x or y~=y or x<=0 or y<=0 or width<0.4 or width>12 or bottom~=bottom then return nil end
        return {span=width,turn=y>x,lift=math.clamp(-bottom,0,0.6)}
    end

    local function ground(p: any): any
        local z=V.ground_z(p.x,p.y,p.z)
        if z==nil or math.abs(z-p.z)>1.5 or not V.is_on_road(p.x,p.y,z) then return nil end
        return {x=p.x,y=p.y,z=z}
    end

    local function clear_at(me: string,p: any,radius: number): boolean
        local a=point(me)
        if a==nil or distance(a,p)<radius+1 then return false end
        local ok, occupied=call("MISC::IS_POSITION_OCCUPIED", "v3,f32,b,b,b,b,b,h,b->b",p.x,p.y,p.z,radius,false,true,true,false,false,me,false)
        return ok and occupied==false
    end

    local function model_of(h: string, model: string): boolean
        if not valid(h) then return false end
        local ok, current=call("ENTITY::GET_ENTITY_MODEL", "h->u64",h)
        return ok and type(current)=="string" and current:upper()==model:upper()
    end

    local function find_prop(p: any, model: string): string?
        local radius=if p.span~=nil then math.clamp(p.span*0.45,0.45,1.2) else 1.8
        for _, mission in {true,false} do
            local ok,h=call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h",p.x,p.y,p.z,radius,model,0,mission)
            if ok and model_of(h,model) then
                local at=point(h)
                if at~=nil and distance(at,p)<radius then return h end
            end
        end
        return nil
    end

    local function find_created(entry: any): string?
        local h=find_prop(entry,entry.model)
        return if h~=nil and h~=entry.before then h else nil
    end

    local function remove_entry(me: string?, entry: any): boolean
        local h=entry.handle
        if h==nil or not model_of(h,entry.model) then return true end
        -- Disarm the props immediately, even if the native deletion needs another tick.
        call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->",h,false,false,false)
        call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->",h,true,true)
        return V.delete_entity(h)==true
    end

    function V.clear_roadblock(me: string?, reason: string?, unloading: boolean?)
        local b=V.roadblock
        V.roadblock=nil
        if unloading then V.clear_park_supports(me) end
        if b~=nil then V.cancel_park_support(b,me,unloading) end
        if unloading then
            for _,entry in cleanup do remove_entry(me,entry) end
            if me~=nil then
                for _,entry in late do entry.handle=find_created(entry); remove_entry(me,entry) end
            end
            table.clear(late); table.clear(cleanup)
        end
        if b==nil then return end
        if b.blip~=nil then M.remove_blip(b.blip) end
        for _,entry in b.entries or {} do
            if entry.handle~=nil then
                if not remove_entry(me,entry) and not unloading then entry.cleanup_t=0; table.insert(cleanup,entry) end
            elseif entry.asked then
                if unloading and me~=nil then entry.handle=find_created(entry); remove_entry(me,entry)
                elseif not unloading then entry.cleanup_t=0; table.insert(late,entry) end
            end
        end
        for _,model in b.models do call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->",model) end
        if reason~=nil then hint("RADIO",reason,5) end
        M.log("roadblock: cleared "..tostring(reason))
    end

    local function pursuit(): any
        local s=M.stop()
        return if s~=nil and s.stage=="pursuit" and not s.foot and valid(s.vehicle) then s else nil
    end

    local function project(car: string): any
        local start=point(car)
        local fx,fy=forward(car)
        if start==nil or fx==nil or fy==nil then return nil end
        local origin=node(start,fx,fy)
        if origin==nil then return nil end
        local lateral=math.clamp((start.x-origin.x)*origin.fy-(start.y-origin.y)*origin.fx,-2,2)
        local steps=math.clamp(math.ceil((105+M.speed(car)*3)/30),4,7)
        local at=origin
        local function fallback(): any
            for _,distance_ahead in {125,100,80} do
                local n=node(offset(origin,origin.fx,origin.fy,distance_ahead,0),origin.fx,origin.fy)
                if n~=nil and n.fx*origin.fx+n.fy*origin.fy>0.8 then
                    local dx,dy=n.x-origin.x,n.y-origin.y
                    if math.abs(dx*origin.fy-dy*origin.fx)<10 then
                        local site=offset(n,n.fx,n.fy,0,lateral);site.fx,site.fy=n.fx,n.fy;return site
                    end
                end
            end
            return nil
        end
        for i=1,steps do
            local next_node=node(offset(at,at.fx,at.fy,30,0),at.fx,at.fy)
            if next_node==nil then if i>=4 then break else return fallback() end end
            local dx,dy=next_node.x-at.x,next_node.y-at.y
            local length=math.sqrt(dx*dx+dy*dy)
            if length<14 or dx*at.fx+dy*at.fy<length*0.75 or next_node.fx*at.fx+next_node.fy*at.fy<0.65 then
                if i>=4 then break else return fallback() end
            end
            at=next_node
        end
        local site=offset(at,at.fx,at.fy,0,lateral)
        site.fx,site.fy=at.fx,at.fy
        return site
    end

    local function manual_site(me: string): any
        local at=point(me)
        local fx,fy=forward(me)
        if at==nil or fx==nil or fy==nil then return nil end
        local target=ground(offset(at,fx,fy,5,0))
        if target==nil then return nil end
        local n=node(target,fx,fy)
        if n==nil then return nil end
        target.fx,target.fy=n.fx,n.fy
        target.bidirectional=true
        return target
    end

    function V.request_roadblock(me: string, mode: string)
        if not M.on_duty() then return "Prenez d'abord votre service." end
        if V.roadblock~=nil or #late>0 then return "Un barrage est deja en cours." end
        local s=pursuit()
        if mode=="auto" and s==nil then return "Aucune poursuite en cours." end
        if mode=="manual" and M.vehicle_of(me)~=nil then return "Descendez du vehicule pour poser la herse." end
        local ok, model_ok=call("STREAMING::_IS_THIS_MODEL_AN_OBJECT", "u64->b",strip)
        if not ok or model_ok~=true then return "La herse est indisponible sur ce build." end
        local site=if mode=="auto" then project(s.vehicle) else manual_site(me)
        if site==nil then return "Aucun emplacement routier adapte." end
        local models={strip}
        if mode=="auto" then
            local barrier_ok, exists=call("STREAMING::_IS_THIS_MODEL_AN_OBJECT", "u64->b",barrier)
            if barrier_ok and exists==true then table.insert(models,barrier) end
        end
        for _,model in models do call("STREAMING::REQUEST_MODEL", "u64->",model) end
        V.roadblock={mode=mode,target=if s~=nil then s.vehicle else nil,site=site,phase="survey",models=models,entries={},elapsed=0,poll=0,tries=0}
        announce(if mode=="auto" then "Central : barrage avec herses demande, mise en place en avant." else "Pose de la herse en cours.",if mode=="auto" then "rb_request" else nil)
        M.log("roadblock: request "..mode)
        return nil
    end

    local function lead(b: any,s: any): number
        local at=point(s.vehicle)
        if at==nil then return -1 end
        return (b.site.x-at.x)*b.site.fx+(b.site.y-at.y)*b.site.fy
    end

    local function retry_roadblock(me: string,b: any,reason: string)
        local s=pursuit()
        local site=if b.mode=="auto" and not b.armed and s~=nil and b.tries<3 then project(s.vehicle) else nil
        if site==nil or distance(site,b.site)<20 then V.clear_roadblock(me,reason);return end
        local models,tries,target=b.models,b.tries+1,b.target
        V.clear_roadblock(me,nil)
        for _,model in models do call("STREAMING::REQUEST_MODEL","u64->",model) end
        V.roadblock={mode="auto",target=target,site=site,phase="survey",models=models,entries={},elapsed=0,poll=0,tries=tries}
        M.log("roadblock: replanned farther ahead, attempt "..tries)
    end

    local function add_entry(b: any,p: any,model: string,required: boolean,yaw: number,solid: boolean,span: number?)
        p.model,p.required,p.heading,p.solid,p.span=model,required,yaw,solid,span
        table.insert(b.entries,p)
    end

    local function survey(me: string,b: any): boolean
        local site=b.site
        local road=ground(site)
        if road==nil then return false end
        site.z=road.z
        local dimensions=size(strip)
        if dimensions==nil then return false end
        local yaw=math.deg(math.atan2(-site.fx,site.fy))
        local center=ground(site)
        if center==nil or not clear_at(me,center,1.1) or find_prop(center,strip)~=nil then return false end
        center.z+=dimensions.lift+0.03
        add_entry(b,center,strip,true,yaw+(if dimensions.turn then 90 else 0),false,dimensions.span)
        center.side=0
        if b.mode=="auto" then
            -- Centre strip is always deployed first. Extra strips cover the
            -- neighbouring lanes when the width and approaching traffic allow.
            if dimensions.span<5.5 then
                for _,side in {-dimensions.span,dimensions.span} do
                    local p=ground(offset(site,site.fx,site.fy,0,side))
                    if p~=nil and math.abs(p.z-site.z)<=0.6 and clear_at(me,p,1.1) and find_prop(p,strip)==nil then
                        p.z+=dimensions.lift+0.03; p.side=side
                        add_entry(b,p,strip,false,yaw+(if dimensions.turn then 90 else 0),false,dimensions.span)
                    end
                end
            end
            local barrier_size=if table.find(b.models,barrier) then size(barrier) else nil
            if barrier_size~=nil then
                for _,side in {-1,1} do
                    local p=ground(offset(site,site.fx,site.fy,4,side*(dimensions.span*1.5+1.4)))
                    if p~=nil and clear_at(me,p,1.5) and find_prop(p,barrier)==nil then
                        p.z+=barrier_size.lift+0.03
                        add_entry(b,p,barrier,false,yaw+(if barrier_size.turn then 90 else 0),true,nil)
                    end
                end
            end
        end
        local unit=if V.pick_patrol_unit~=nil then V.pick_patrol_unit() else nil
        local patrol=if unit~=nil then unit.model else C.PATROL_CARS and C.PATROL_CARS[1]
        if patrol~=nil then V.request_park_support(b,site,patrol,true,unit) end
        b.phase,b.index="deploy",1
        return true
    end

    local function mark_ready(b: any)
        if b.blip==nil then b.blip=M.mark(b.site) end
        b.armed=true
        announce(if b.mode=="auto" then "Barrage en place. Dirigez le suspect vers les herses." else "Herse posee. Approchez le suspect de la zone.",if b.mode=="auto" then "rb_ready" else nil)
    end

    local function next_entry(b: any)
        b.index+=1
        local next=b.entries[b.index]
        if not b.armed and (next==nil or not next.required) then mark_ready(b) end
        if next==nil then b.phase="active" end
    end

    local function place_next(me: string,b: any,dt: number)
        local entry=b.entries[b.index]
        if entry==nil then return end
        entry.t=(entry.t or 0)+dt
        if entry.asked then
            local h=find_created(entry)
            if h~=nil then
                entry.handle=h
                call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->",h,true,true)
                call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->",h,entry.x,entry.y,entry.z,false,false,false,0.0)
                call("ENTITY::SET_ENTITY_HEADING", "h,f32->",h,entry.heading)
                call("ENTITY::SET_ENTITY_VISIBLE", "h,b->",h,true)
                call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->",h,entry.solid,entry.solid,false)
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->",h,true)
                next_entry(b)
            elseif entry.t>2.8 then
                if entry.required then retry_roadblock(me,b,"Echec de la mise en place du barrage.")
                else entry.cleanup_t=0; table.insert(late,entry); entry.asked=false; next_entry(b) end
            end
            return
        end
        local ok,loaded=call("STREAMING::HAS_MODEL_LOADED", "u64->b",entry.model)
        if not ok or loaded~=true or not clear_at(me,entry,1.1) then
            if entry.t>2 then
                if entry.required then retry_roadblock(me,b,"La route n'est plus libre. Barrage annule.") else next_entry(b) end
            end
            return
        end
        entry.before=find_prop(entry,entry.model)
        if entry.before~=nil then
            if entry.required then retry_roadblock(me,b,"La route n'est plus libre. Barrage annule.") else next_entry(b) end
            return
        end
        local accepted,queued=call("VISE::_CREATE_OBJECT", "u64,v3,b->i32",entry.model,entry.x,entry.y,entry.z,false)
        if accepted and queued==1 then entry.asked,entry.t=true,0
        elseif entry.t>2 then
            if entry.required then retry_roadblock(me,b,"Echec de la mise en place du barrage.") else next_entry(b) end
        end
    end

    -- Intersect the actual path between two frames with each confirmed strip.
    -- A point on a parallel road, above it, or beyond the physical strip cannot hit.
    function V.roadblock_crossed(site: any,from: any,to: any,side: number,span: number): boolean
        local a=(from.x-site.x)*site.fx+(from.y-site.y)*site.fy
        local c=(to.x-site.x)*site.fx+(to.y-site.y)*site.fy
        if distance(from,to)>35 or math.abs(c-a)<0.01 then return false end
        if not (a<=0 and c>=0) and not (site.bidirectional and a>=0 and c<=0) then return false end
        local t=math.clamp(-a/(c-a),0,1)
        local x,y,z=from.x+(to.x-from.x)*t,from.y+(to.y-from.y)*t,from.z+(to.z-from.z)*t
        local across=(x-site.x)*site.fy-(y-site.y)*site.fx
        return math.abs(across-side)<=span/2+0.15 and math.abs(z-site.z)<2.2
    end

    local function tire_check(b: any,s: any,dt: number)
        if b.verify~=nil then
            b.verify-=dt
            if b.verify>0 then return end
            local confirmed=0
            for _,wheel in b.hits do
                local ok,burst=call("VEHICLE::IS_VEHICLE_TYRE_BURST", "h,i32,b->b",s.vehicle,wheel,false)
                if ok and burst==true then confirmed+=1
                elseif not b.retried then call("VEHICLE::SET_VEHICLE_TYRE_BURST", "h,i32,b,f32->",s.vehicle,wheel,true,1000.0) end
            end
            if confirmed<#b.hits and not b.retried then b.retried,b.verify=true,0.6; return end
            b.verify=nil
            if confirmed>0 then
                s.spike_hit=true
                announce("Impact confirme. Le suspect a des pneus creves.","rb_hit")
            else hint("RADIO","Le suspect a franchi la herse. Degats non confirmes.",5) end
            return
        end
        if b.resolved then return end
        local at=point(s.vehicle)
        local fx,fy=forward(s.vehicle)
        if at==nil or fx==nil or fy==nil then return end
        local wheels={offset(at,fx,fy,1.3,-0.8),offset(at,fx,fy,1.3,0.8)}
        local hits={}
        if b.last~=nil then
            for i,to in wheels do
                for _,entry in b.entries do
                    if entry.model==strip and model_of(entry.handle,strip) and V.roadblock_crossed(b.site,b.last[i],to,entry.side,entry.span) then
                        table.insert(hits,i-1); break
                    end
                end
            end
        end
        b.last=wheels
        if #hits>0 then
            b.hits,b.resolved,b.verify,b.resolved_t=hits,true,0.6,0
            for _,wheel in hits do call("VEHICLE::SET_VEHICLE_TYRE_BURST", "h,i32,b,f32->",s.vehicle,wheel,true,1000.0) end
        elseif b.mode=="auto" and lead(b,s)<-12 then
            b.resolved,b.resolved_t=true,0
            announce("Le suspect a evite le barrage.","rb_miss")
        end
    end

    local cleanup_poll=0
    function V.update_roadblock(me: string,dt: number)
        V.update_park_supports(me,dt)
        cleanup_poll-=dt
        if cleanup_poll<=0 then
            cleanup_poll=0.4
            for i=#late,1,-1 do
                local entry=late[i]; entry.cleanup_t+=0.4
                local h=find_created(entry)
                if h~=nil then entry.handle=h; if not remove_entry(me,entry) then entry.cleanup_t=0; table.insert(cleanup,entry) end; table.remove(late,i)
                elseif entry.cleanup_t>15 then table.remove(late,i) end
            end
            for i=#cleanup,1,-1 do
                local entry=cleanup[i]; entry.cleanup_t+=0.4
                if remove_entry(me,entry) or entry.cleanup_t>8 then table.remove(cleanup,i) end
            end
        end
        local b=V.roadblock
        if b==nil then return end
        local s=pursuit()
        if not M.on_duty() or (b.target~=nil and (s==nil or s.vehicle~=b.target)) then V.clear_roadblock(me,nil); return end
        if b.target==nil and s~=nil then b.target=s.vehicle end
        b.elapsed+=dt
        if b.elapsed>(if b.mode=="auto" then 65 else 120) then V.clear_roadblock(me,"Barrage leve par le central."); return end
        if b.armed and s~=nil then tire_check(b,s,dt) end
        if b.resolved then
            b.resolved_t+=dt
            if b.phase=="deploy" then
                local entry=b.entries[b.index]
                if entry~=nil and entry.asked and entry.handle==nil then
                    entry.cleanup_t=0; table.insert(late,entry); entry.asked=false
                end
                b.phase="active"
            end
            if b.resolved_t>20 and b.verify==nil then V.clear_roadblock(me,nil); return end
        end
        b.poll-=dt
        if b.poll>0 then return end
        local step=math.max(0.1,0.15-b.poll)
        b.poll=0.15
        if b.mode=="auto" and s~=nil and b.elapsed>6 and not b.resolved then
            local at=point(s.vehicle)
            if at~=nil and distance(at,b.site)>260 then V.clear_roadblock(me,"Le suspect a change de direction. Barrage annule."); return end
        end
        if b.phase=="survey" then
            if b.mode=="auto" and lead(b,s)<35 then
                retry_roadblock(me,b,"Le suspect est trop proche. Barrage annule.")
                return
            end
            if b.elapsed>14 and not b.armed then retry_roadblock(me,b,"Aucun emplacement routier adapte."); return end
            local _,loaded=call("STREAMING::HAS_MODEL_LOADED", "u64->b",strip)
            if loaded==true and not survey(me,b) and not b.collision_requested then
                b.collision_requested=true
                call("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->",b.site.x,b.site.y,b.site.z)
            end
        elseif b.phase=="deploy" then
            if b.mode=="auto" and lead(b,s)<15 then
                if not b.armed then retry_roadblock(me,b,"Le suspect est trop proche. Barrage annule.")
                else
                    local entry=b.entries[b.index]
                    if entry~=nil and entry.asked and entry.handle==nil then entry.cleanup_t=0; table.insert(late,entry); entry.asked=false end
                    b.phase="active"
                end
                return
            end
            if b.resolved then return end
            place_next(me,b,step)
        end
    end

    function V.extra_radio_action(id: string,value: any,me: string): string?
        if id=="roadblock" then return V.request_roadblock(me,value)
        elseif id=="roadblock_clear" then V.clear_roadblock(me,"Barrage leve par le central.")
        elseif id=="air" then
            if pursuit()==nil then return "Aucune poursuite en cours." end
            if V.air_support~=nil or V.air_support_want then return "Une unite aerienne est deja engagee." end
            V.air_support_wait=0; V.air_support_want=true
            hint("RADIO","Central : soutien aerien demande.",5)
        elseif id=="dismiss_units" then
            V.release_backup("code 4",false); V.clear_air_support(me); V.clear_roadblock(me,nil)
            hint("RADIO","Central : unites de renfort liberees.",5)
        elseif id=="availability" then
            V.radio_hold_dispatch=not V.radio_hold_dispatch
            return if V.radio_hold_dispatch then "Unite occupee : appels automatiques en pause." else "Unite disponible : appels automatiques repris."
        elseif id=="read_transmission" then hint("TRANSMISSION",value,8); return value
        end
        return nil
    end
end
