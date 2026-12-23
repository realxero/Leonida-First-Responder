-- Leonida First Responder: a close-up of the person's face when their license is checked.
--
-- GTA VI has no ped headshot natives (GTA V's REGISTER_PEDHEADSHOT is gone), so the license card cannot carry a
-- real photo. Instead, while the card comes up, the view cuts for a moment to a script camera at the person's face,
-- seen from the officer's side (through the driver's window when they sit in a car), then eases back.
-- Camera natives and signatures as VISE's own examples/freecam.luau (CREATE_CAMERA_WITH_PARAMS, SET_CAM_ACTIVE,
-- RENDER_SCRIPT_CAMS, DESTROY_CAM); the head bone as the hand bones of controles/command.luau (joaat of the bone
-- name). Settings: Radio > Settings > License close-up (on by default). Untested in game.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, pos, valid = M.log, M.call, M.pos, M.valid
    -- protected native call (tests pass their own): returns ok, result
    local native = M.native or function(...: any): (boolean, any) return pcall(vise.native.call, ...) end

    C.FACE_CAM_S = 2.4 -- how long the close-up holds
    C.FACE_CAM_EASE_MS = 350
    C.FACE_CAM_FOV = 28.0
    C.FACE_CAM_DIST = 0.85 -- metres from the face
    C.BONE_HEAD = 0x34C53E77 -- SKEL_Head
    local CAM_HASH = if M.joaat ~= nil then M.joaat("DEFAULT_SCRIPTED_CAMERA") else vise.joaat("DEFAULT_SCRIPTED_CAMERA")
    local ROT_ORDER_ZYX = 2

    V.face_cam_enabled = V.store.get("face_cam") ~= false
    local cam: number? = nil
    local photo_for: any = nil -- the record whose ID photo is taken during this close-up
    local left = 0.0

    local function head(ped: string): (number?, number?, number?)
        local ok, b = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", ped, C.BONE_HEAD)
        if ok and type(b) == "number" and b > 0 then
            local good, x, y, z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, b)
            if good and type(x) == "number" and x == x then return x, y, z end
        end
        local x, y, z = pos(ped)
        if x == nil then return nil end
        return x, y, (z :: number) + 0.6 -- no bone: about head height above the ped's origin
    end

    function V.end_face_cam(now: boolean?)
        photo_for = nil
        if cam == nil then return end
        native("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, not now, C.FACE_CAM_EASE_MS, true, false, 0)
        native("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, false)
        native("CAMERA::DESTROY_CAM", "i32,b->", cam, false)
        cam = nil
    end

    -- ped: the person whose license is shown; me: the officer; r: their record (an ID photo is taken: affichage/photo.luau)
    function V.face_cam(ped: string?, me: string?, r: any?)
        if not V.face_cam_enabled or cam ~= nil or ped == nil or me == nil or not valid(ped) then return end
        local hx, hy, hz = head(ped)
        local ox, oy, oz = head(me)
        if hx == nil or ox == nil then return end
        -- from the face towards the officer, flattened a little so the camera is at eye height
        local dx, dy, dz = (ox :: number) - (hx :: number), (oy :: number) - (hy :: number), 0.0
        local len = math.sqrt(dx * dx + dy * dy)
        if len < 0.3 or len > 12 then return end -- too close to frame, or not talking to them
        dx, dy = dx / len, dy / len
        local cx, cy, cz = (hx :: number) + dx * C.FACE_CAM_DIST, (hy :: number) + dy * C.FACE_CAM_DIST, (hz :: number) + 0.05
        -- look back at the face: heading convention of the game, forward = (-sin h, cos h)
        local lx, ly, lz = (hx :: number) - cx, (hy :: number) - cy, (hz :: number) - cz
        local yaw = math.atan2(-lx, ly)
        local pitch = math.atan2(lz, math.sqrt(lx * lx + ly * ly))
        local ok, made = native("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
            CAM_HASH, cx, cy, cz, pitch, 0.0, yaw, C.FACE_CAM_FOV, true, ROT_ORDER_ZYX)
        if not ok or type(made) ~= "number" or made == 0 then
            log("face cam: camera not made (" .. tostring(made) .. ")")
            return
        end
        cam, left = made, C.FACE_CAM_S
        photo_for = r
        native("CAMERA::SET_CAM_ACTIVE", "i32,b->", made, true)
        native("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, C.FACE_CAM_EASE_MS, true, false, 0)
        log(string.format("face cam: on, %.1f m between them", len + dz))
    end

    -- every tick: hold, then ease back; ends at once when the person is gone
    function V.update_face_cam(dt: number)
        if cam == nil then return end
        left -= dt
        if photo_for ~= nil and C.FACE_CAM_S - left >= (C.PHOTO_AFTER_S or 1.0) then
            if V.request_photo ~= nil then V.request_photo(photo_for) end
            photo_for = nil
        end
        if left <= 0 then V.end_face_cam(false) end
    end

    function V.toggle_face_cam(): boolean
        V.face_cam_enabled = not V.face_cam_enabled
        V.store.set("face_cam", V.face_cam_enabled)
        if not V.face_cam_enabled then V.end_face_cam(true) end
        return V.face_cam_enabled
    end
end
