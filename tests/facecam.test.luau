local T = require("vise_test")

-- The license close-up on its own: where the camera goes, how long it holds, and the setting.
local function world()
    local w = { calls = {}, made = nil, stored = {} }
    local C = {}
    local V: any = { store = { get = function(k) return w.stored[k] end, set = function(k, v) w.stored[k] = v end } }
    local at = { driver = { 0, 0, 1 }, officer = { 2, 0, 1 } }
    local M = {
        C = C, V = V, log = function() end,
        call = function(name) table.insert(w.calls, name); return false end, -- no bones: the ped origin + 0.6 m
        pos = function(h) local p = at[h]; if p == nil then return nil end; return p[1], p[2], p[3] end,
        valid = function(h) return at[h] ~= nil end,
    }
    M.native = function(name, _sig, ...)
        table.insert(w.calls, name)
        if name == "CAMERA::CREATE_CAMERA_WITH_PARAMS" then w.made = { ... }; return true, 7 end
        return true, nil
    end
    M.joaat = function() return 1 end
    require("leonida_responder/affichage/facecam")(M)
    return w, V, function() end
end

T.test("face cam: a camera between the face and the officer, looking back at the face, then eased out", function()
    local w, V, restore = world()
    V.face_cam("driver", "officer")
    local p = w.made
    T.truthy(p ~= nil)
    -- p: hash, x, y, z, pitch, roll, yaw, fov, ...
    T.truthy(p[2] > 0.5 and p[2] < 1.2) -- 0.85 m towards the officer (who stands at +x)
    T.truthy(math.abs(p[3]) < 0.01)
    -- looking back along -x: forward (-sin h, cos h) = (-1, 0) means h = pi/2
    T.truthy(math.abs(p[7] - math.pi / 2) < 0.01)
    T.truthy(table.find(w.calls, "CAMERA::RENDER_SCRIPT_CAMS") ~= nil)
    local before = #w.calls
    for _ = 1, 30 do V.update_face_cam(0.1) end -- 3 s
    local destroyed = false
    for i = before + 1, #w.calls do if w.calls[i] == "CAMERA::DESTROY_CAM" then destroyed = true end end
    T.truthy(destroyed)
    restore()
end)

T.test("face cam: off in the settings means no camera at all", function()
    local w, V, restore = world()
    T.equal(V.toggle_face_cam(), false)
    T.equal(w.stored.face_cam, false)
    V.face_cam("driver", "officer")
    T.equal(w.made, nil)
    restore()
end)
