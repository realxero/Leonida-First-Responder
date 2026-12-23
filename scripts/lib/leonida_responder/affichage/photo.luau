-- Leonida First Responder: the ID photo.
--
-- During the face close-up of an ID check (affichage/facecam.luau), the script asks our renderer
-- (plugins/leonida_ui.asi, plugins-source/leonida_ui/src/photo.rs) for a picture of the middle of the screen,
-- where the face is. The plugin hides its own window, takes the picture from Windows' desktop duplication, crops
-- and scales it to C.PHOTO_W x C.PHOTO_H and saves a PNG under scripts\leonida_responder\photos. When it answers,
-- the record keeps the path: the ID card (controles/checks.luau) and the in-car computer (affichage/computer.luau)
-- draw it in the photo box. Without the plugin, or when the capture fails (HDR desktop, game minimised), the box
-- keeps its silhouette. File names carry a session token, so the kit never shows an old picture of another person.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log = M.log

    C.PHOTO_W, C.PHOTO_H = 240, 296
    C.PHOTO_CX, C.PHOTO_CY = 0.5, 0.46 -- the face sits a little above the middle of the close-up
    C.PHOTO_HEIGHT = 0.62 -- share of the screen height kept
    C.PHOTO_AFTER_S = 1.0 -- into the close-up (it eases in over 0.35 s)

    -- a new token every load (saved), so a reload never reuses a file name the kit has already loaded
    local seq = (tonumber(V.store.get("photo_seq")) or 0) % 99999 + 1
    V.store.set("photo_seq", seq)
    local token = string.format("%05d", seq)
    local n = 0
    local pending: { [string]: any } = {} -- path -> record

    function V.photo_of(r: any): string?
        if r == nil then return nil end
        return r.photo
    end

    function V.request_photo(r: any): boolean
        if r == nil or r.photo ~= nil or r.photo_asked then return false end
        if V.own_ui_ready == nil or not V.own_ui_ready() then return false end
        n += 1
        local path = string.format("leonida_responder/photos/id_%s_%03d.png", token, n)
        r.photo_asked = true
        pending[path] = r
        local job = string.format("%.3f|%.3f|%.3f|%d|%d|%s", C.PHOTO_CX, C.PHOTO_CY, C.PHOTO_HEIGHT, C.PHOTO_W, C.PHOTO_H, path)
        vise.events.emit("lp.ui.photo", job)
        log("photo: asked for " .. tostring(r.name))
        return true
    end

    -- "path|ok|message" from the plugin
    function V.photo_answer(payload: any)
        if type(payload) ~= "string" then return end
        local path, ok, message = string.match(payload, "^([^|]+)|([^|]+)|(.*)$")
        if path == nil then return end
        local r = pending[path]
        pending[path] = nil
        if r == nil then return end
        if ok == "true" then
            r.photo = path
            log("photo: " .. tostring(r.name) .. " -> " .. path)
        else
            log("photo: none for " .. tostring(r.name) .. ": " .. tostring(message))
        end
    end

    vise.events.on("lp.ui.photo_done", function(payload)
        V.photo_answer(payload)
    end)
end
