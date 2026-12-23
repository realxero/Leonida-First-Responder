-- Leonida First Responder: evidence markers (Phase 3).
--
-- What a car search or a frisk turns up, and every body waiting for the coroner (missions/coroner.luau), gets a
-- numbered yellow marker on the screen at the spot, like the tents at a crime scene. Markers stay
-- C.EVIDENCE_LIFE_S or until you are C.EVIDENCE_FAR_M away. Drawn by V.draw_markers (affichage/hud.luau) from
-- V.evidence_draws; positions come from GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD, as the station icons.
-- Untested in game.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, pos, valid = M.log, M.pos, M.valid

    C.EVIDENCE_MAX = 9
    C.EVIDENCE_LIFE_S = 600
    C.EVIDENCE_FAR_M = 200
    C.EVIDENCE_SHOW_M = 60 -- drawn only this close

    V.evidence = {} :: { any }
    V.evidence_draws = {} :: { any }
    local proj_x, proj_y = buffer.create(4), buffer.create(4)
    local next_n = 1

    -- a search or frisk found something: mark where (the car, or the person)
    function V.evidence_found(r: any, where: string)
        local s = M.stop()
        if s == nil or s.record ~= r then return end
        local h = if where == "car" and not s.foot then s.vehicle else s.driver
        local x, y, z = pos(h)
        if x == nil then return end
        if #V.evidence >= C.EVIDENCE_MAX then table.remove(V.evidence, 1) end
        table.insert(V.evidence, { x = x, y = y, z = z, n = next_n, t = M.clock() })
        log(string.format("evidence: marker %d (%s of %s)", next_n, where, r.name))
        next_n = if next_n >= 99 then 1 else next_n + 1
    end

    local function project(x: number, y: number, z: number): (number?, number?)
        local ok, on = pcall(vise.native.call, "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b",
            x, y, z, proj_x, proj_y)
        if not ok or on ~= true then return nil, nil end
        local sx, sy = buffer.readf32(proj_x, 0), buffer.readf32(proj_y, 0)
        if sx < 0 or sx > 1 or sy < 0 or sy > 1 then return nil, nil end
        return sx, sy
    end

    -- every tick on duty
    function V.update_evidence(me: string, _dt: number)
        local mx, my, mz = pos(me)
        if mx == nil then
            V.evidence_draws = {}
            return
        end
        local now = M.clock()
        local draws = {}
        for i = #V.evidence, 1, -1 do
            local e = V.evidence[i]
            local d = math.sqrt((e.x - mx) ^ 2 + (e.y - my) ^ 2)
            if now - e.t > C.EVIDENCE_LIFE_S or d > C.EVIDENCE_FAR_M then
                table.remove(V.evidence, i)
            elseif d <= C.EVIDENCE_SHOW_M then
                local sx, sy = project(e.x, e.y, e.z + 0.3)
                if sx ~= nil then table.insert(draws, { fx = sx, fy = sy, n = e.n, d = d }) end
            end
        end
        -- bodies waiting for the coroner are numbered after the finds
        local n = 0
        for _, b in V.bodies or {} do
            n += 1
            if valid(b.ped) then
                local bx, by, bz = pos(b.ped)
                if bx ~= nil and math.sqrt(((bx :: number) - mx) ^ 2 + ((by :: number) - my) ^ 2) <= C.EVIDENCE_SHOW_M then
                    local sx, sy = project(bx :: number, by :: number, (bz :: number) + 0.6)
                    if sx ~= nil then table.insert(draws, { fx = sx, fy = sy, n = "C" .. n, d = 0, body = true }) end
                end
            end
        end
        V.evidence_draws = draws
    end
end
