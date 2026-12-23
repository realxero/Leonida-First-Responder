-- Leonida First Responder: NPCs speak their answers.
--
-- The dialogue module (controles/talk.luau) keeps the source pieces of each answer in r.last_pieces (opener,
-- sentence, tail). Each piece is translated as the game shows it, stripped of (stage directions) and *actions*,
-- and looked up by its FNV-1a key in the clips that tools/build-npc-voices.py made from locales/npc-lines.json
-- (tools/npc-lines.py: the same normalising and key). The clips play one after another from the person's position
-- (vise.audio.play_at), in a voice that fits them (PED::IS_PED_MALE). English only for now; a piece with a name or
-- an item in it has no clip and stays text. Settings: Radio > Settings > Voices of citizens.
return function(M: any)
    local C: any, V: any = M.C, M.V
    local log, call, valid, pos = M.log, M.call, M.valid, M.pos

    C.NPC_GAP_S = 0.12
    C.NPC_NEAR_M, C.NPC_FAR_M = 3, 35

    local ok_data, data = pcall(require, "leonida_responder/radio/npc_voice_lines")
    if not ok_data or type(data) ~= "table" or type(data.voices) ~= "table" then
        data = { voices = {}, clips = {} }
    end
    V.npc_voice_enabled = V.store.get("npc_voice") ~= false
    local queue: any = nil
    local by_ped: { [string]: any } = {} -- voice of a person without a record (the other party of a fight)

    -- mirrors tools/npc-lines.py normalise()
    function V.npc_normalise(s: string): string
        s = string.gsub(s, "%b()", " ")
        s = string.gsub(s, "%*[^%*]*%*", " ")
        s = string.gsub(s, "%s+", " ")
        s = string.gsub(s, "^ ", "")
        s = string.gsub(s, " $", "")
        return s
    end

    -- FNV-1a 32, as tools/npc-lines.py fnv1a(); the multiply is split so it stays exact in doubles
    function V.npc_key(s: string): string
        local h = 0x811C9DC5
        for i = 1, #s do
            h = bit32.bxor(h, string.byte(s, i))
            h = (bit32.lshift(h, 24) + (h * 403) % 4294967296) % 4294967296 -- h * 0x01000193
        end
        return string.format("%08x", h)
    end

    -- the English text of a source piece, as the game would show it (tools/npc-lines.py english_of)
    local function spoken(piece: string): string?
        local core = V.npc_normalise(piece)
        if #core < 2 then return nil end
        local t = core
        if V.locale ~= nil then
            t = V.locale.text(core)
            if t == core then
                local t2 = V.locale.text(core .. " ")
                if t2 ~= core .. " " then t = t2 end
            end
        end
        local s = V.npc_normalise(t)
        return if #s >= 2 then s else nil
    end

    local function voice_of(ped: string, r: any): string?
        if #data.voices == 0 then return nil end
        local holder = r or by_ped[ped]
        if holder == nil then
            holder = {}
            by_ped[ped] = holder
        end
        if holder.npc_voice ~= nil then return holder.npc_voice end
        local okm, male = call("PED::IS_PED_MALE", "h->b", ped)
        local sex = if okm and male == false then "f" elseif okm and male == true then "m" else nil
        local fits = {}
        for _, v in data.voices do
            if sex == nil or v.sex == sex then table.insert(fits, v.id) end
        end
        if #fits == 0 then for _, v in data.voices do table.insert(fits, v.id) end end
        local seed = tonumber(string.sub(V.npc_key(tostring((r and r.name) or ped)), 1, 6), 16) or 0
        holder.npc_voice = fits[seed % #fits + 1]
        return holder.npc_voice
    end

    local function stop_current()
        if queue ~= nil and queue.id ~= nil then pcall(vise.audio.stop, queue.id) end
        queue = nil
    end

    -- say these source pieces from this person (replaces what they were saying)
    function V.npc_say_pieces(ped: string?, r: any, pieces: { any }?)
        if not V.npc_voice_enabled or ped == nil or pieces == nil or not valid(ped) then return end
        if V.locale ~= nil and V.locale.current() ~= "en" then return end
        local vid = voice_of(ped, r)
        local clips = if vid ~= nil then data.clips[vid] else nil
        if clips == nil then return end
        local items = {}
        for _, piece in pieces do
            if type(piece) == "string" then
                local s = spoken(piece)
                local key = if s ~= nil then V.npc_key(s) else nil
                local len = if key ~= nil then clips[key] else nil
                if len ~= nil then
                    table.insert(items, { path = "leonida_responder/voice/npc/" .. vid .. "/" .. key .. ".opus", len = len })
                end
            end
        end
        if #items == 0 then return end
        stop_current()
        queue = { ped = ped, items = items, i = 0, t = 0 }
    end

    function V.npc_say_text(ped: string?, r: any, text: string)
        V.npc_say_pieces(ped, r, { text })
    end

    -- whose answer this is: the stopped person, or a driver of the accident scene
    local function ped_of(r: any): string?
        local s = M.stop()
        if s ~= nil and s.record == r then return s.driver end
        if V.scene ~= nil then
            for _, a in V.scene.actors or {} do
                if a.rec == r then return a.ped end
            end
        end
        return nil
    end

    function V.npc_speak(r: any)
        if r == nil then return end
        V.npc_say_pieces(ped_of(r), r, r.last_pieces)
    end

    -- the answers of controles/talk.luau speak as they are given
    for _, name in { "answer", "foot_answer" } do
        local f = V[name]
        if f ~= nil then
            V[name] = function(r: any, ...: any): string
                local text = f(r, ...)
                V.npc_speak(r)
                return text
            end
        end
    end
    local opener = V.opener
    if opener ~= nil then
        V.opener = function(r: any): string
            local text = opener(r)
            r.last_pieces = { text }
            V.npc_speak(r)
            return text
        end
    end

    -- every tick: the next clip once the last one ended, the voice following the person
    function V.update_npc_voice(me: string, dt: number)
        local q = queue
        if q == nil then return end
        if not valid(q.ped) then
            stop_current()
            return
        end
        local x, y, z = pos(q.ped)
        local mx, my, mz = pos(me)
        if mx ~= nil then
            local okh, h = call("ENTITY::GET_ENTITY_HEADING", "h->f32", me)
            pcall(vise.audio.listener, mx, my, mz, if okh and type(h) == "number" then h else 0) -- already radians in GTA VI
        end
        q.t -= dt
        if q.id ~= nil and x ~= nil then pcall(vise.audio.move, q.id, x, y, (z :: number) + 0.6) end
        if q.t > 0 then return end
        q.i += 1
        local item = q.items[q.i]
        if item == nil or x == nil then
            queue = nil
            return
        end
        local okp, id = pcall(vise.audio.play_at, item.path, x, y, (z :: number) + 0.6,
            { near = C.NPC_NEAR_M, far = C.NPC_FAR_M, volume = 1.2 })
        q.id = if okp then id else nil
        q.t = item.len + C.NPC_GAP_S
    end

    function V.toggle_npc_voice(): boolean
        V.npc_voice_enabled = not V.npc_voice_enabled
        V.store.set("npc_voice", V.npc_voice_enabled)
        if not V.npc_voice_enabled then stop_current() end
        return V.npc_voice_enabled
    end

    log(string.format("npc voices: %d voice(s)", #data.voices))
end
