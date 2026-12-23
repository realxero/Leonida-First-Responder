-- Leonida First Responder: dispatch and officer radio voice clips.
-- Part of leonida_responder.luau (moved out to stay under the script size
-- limit). The main script calls the returned function once, at the place
-- the code used to stand, with the helpers it needs.

type Record = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local vise = M.vise or vise -- tools/test_voice.luau passes a mock
    local log = M.log
    local player_ped = M.player_ped
    local pos = M.pos

    -- ---------------------------------------------------------------------------
    -- Pre-rendered radio clips in leonida_responder/voice/. Each language pack has
    -- its own measured durations. The original clips also serve as a fallback
    -- for installations that are missing a language pack.
    -- ---------------------------------------------------------------------------
    C.VOICE_DIR = "leonida_responder/voice/"
    C.VOICE_GAP_S = 0.06
    -- The officer's own lines ("j_" ids) come from VOICE_DIR/<jason|lucia>/ when that clip is listed here
    -- with its measured length; every other clip stays the one in VOICE_DIR. Never list a guessed length.
    C.VOICE_LEN_CHAR = {
        jason = {
            j_0 = 0.866,
            j_1 = 0.750,
            j_2 = 0.703,
            j_3 = 0.761,
            j_4 = 0.703,
            j_5 = 0.842,
            j_6 = 0.796,
            j_7 = 0.726,
            j_8 = 0.622,
            j_9 = 0.750,
            j_a = 0.924,
            j_b = 0.900,
            j_c = 0.831,
            j_clear = 2.410,
            j_cmd_hands = 2.375,
            j_cmd_out = 2.828,
            j_cmd_still = 1.678,
            j_custody = 3.954,
            j_d = 0.982,
            j_e = 0.738,
            j_end = 0.947,
            j_enroute = 3.942,
            j_f = 1.051,
            j_g = 0.761,
            j_h = 0.970,
            j_id_1 = 3.072,
            j_id_2 = 2.921,
            j_id_3 = 3.733,
            j_id_4 = 2.828,
            j_j = 0.842,
            j_k = 0.819,
            j_l = 0.726,
            j_m = 0.784,
            j_n = 0.993,
            j_off_duty = 3.861,
            j_on_duty = 3.954,
            j_p = 0.866,
            j_place_airport = 1.841,
            j_place_ambrosia = 1.040,
            j_place_balsero = 1.075,
            j_place_big_pine = 1.028,
            j_place_buckskin = 1.493,
            j_place_capri = 0.831,
            j_place_civic = 1.562,
            j_place_dalton = 1.318,
            j_place_downtown = 1.051,
            j_place_draper = 1.342,
            j_place_gloriana = 1.458,
            j_place_grayson = 0.947,
            j_place_hamlet = 0.761,
            j_place_key_lento = 1.040,
            j_place_la_perle = 1.017,
            j_place_leonard = 1.365,
            j_place_millport = 0.924,
            j_place_mountainside = 1.307,
            j_place_none = 1.353,
            j_place_ocean_beach = 1.075,
            j_place_port_gellhorn = 1.435,
            j_place_ranchers = 0.924,
            j_place_salton = 1.167,
            j_place_vice_beach = 1.017,
            j_place_vice_city = 1.167,
            j_place_vice_dale = 1.144,
            j_place_waning_sands = 1.272,
            j_pursuit = 4.709,
            j_r = 0.889,
            j_s = 0.924,
            j_stop = 4.442,
            j_t = 0.784,
            j_tag = 0.831,
            j_u = 1.179,
            j_v = 1.063,
            j_w = 0.924,
            j_x = 0.900,
            j_y = 0.959,
            j_z = 0.517,
        },
        lucia = {
            j_0 = 0.773,
            j_1 = 0.552,
            j_2 = 0.564,
            j_3 = 0.622,
            j_4 = 0.738,
            j_5 = 0.750,
            j_6 = 0.750,
            j_7 = 0.750,
            j_8 = 0.587,
            j_9 = 0.668,
            j_a = 0.750,
            j_b = 0.761,
            j_c = 0.784,
            j_clear = 2.108,
            j_cmd_hands = 1.934,
            j_cmd_out = 2.805,
            j_cmd_still = 1.330,
            j_custody = 3.060,
            j_d = 0.854,
            j_e = 0.692,
            j_end = 0.842,
            j_enroute = 3.141,
            j_f = 0.831,
            j_g = 0.715,
            j_h = 0.831,
            j_id_1 = 2.619,
            j_id_2 = 2.874,
            j_id_3 = 3.014,
            j_id_4 = 2.363,
            j_j = 0.819,
            j_k = 0.645,
            j_l = 0.784,
            j_m = 0.645,
            j_n = 0.900,
            j_off_duty = 3.257,
            j_on_duty = 3.211,
            j_p = 0.668,
            j_place_airport = 1.423,
            j_place_ambrosia = 0.900,
            j_place_balsero = 0.982,
            j_place_big_pine = 0.982,
            j_place_buckskin = 1.214,
            j_place_capri = 0.750,
            j_place_civic = 1.435,
            j_place_dalton = 1.469,
            j_place_downtown = 0.889,
            j_place_draper = 1.469,
            j_place_gloriana = 1.075,
            j_place_grayson = 0.750,
            j_place_hamlet = 0.680,
            j_place_key_lento = 0.900,
            j_place_la_perle = 1.028,
            j_place_leonard = 1.330,
            j_place_millport = 0.889,
            j_place_mountainside = 1.156,
            j_place_none = 1.226,
            j_place_ocean_beach = 1.109,
            j_place_port_gellhorn = 1.133,
            j_place_ranchers = 0.842,
            j_place_salton = 0.866,
            j_place_vice_beach = 1.075,
            j_place_vice_city = 1.028,
            j_place_vice_dale = 0.993,
            j_place_waning_sands = 1.179,
            j_pursuit = 4.047,
            j_r = 0.854,
            j_s = 0.831,
            j_stop = 3.884,
            j_t = 0.750,
            j_tag = 0.529,
            j_u = 1.028,
            j_v = 0.912,
            j_w = 0.750,
            j_x = 0.831,
            j_y = 0.877,
            j_z = 0.750,
        },
    }
    -- character hashes of PLAYER::_GET_PLAYER_CHARACTER_HASH (VISE example protagonist_switcher)
    C.VOICE_CHARS = { [0x072B3FF4] = "jason", [0xD058819F] = "lucia" }
    C.VOICE_PLACE_M = 2500 -- farther than this from every place: "near your position"
    C.VOICE_LEN = {
        od_alarm = 1.90,
        kind_accident_2 = 2.619,
        kind_accident_3 = 2.131,
        kind_dealing_2 = 2.642,
        kind_dealing_3 = 2.665,
        kind_disturbance_2 = 2.677,
        kind_disturbance_3 = 2.596,
        kind_driveoff_2 = 2.712,
        kind_driveoff_3 = 3.037,
        kind_drunk_2 = 2.445,
        kind_drunk_3 = 2.062,
        kind_dui_2 = 3.188,
        kind_dui_3 = 3.420,
        kind_expired_2 = 3.072,
        kind_expired_3 = 2.421,
        kind_fugitive_2 = 4.070,
        kind_fugitive_3 = 2.468,
        kind_hitrun_2 = 2.317,
        kind_hitrun_3 = 2.607,
        kind_pursuit_2 = 2.607,
        kind_pursuit_3 = 3.072,
        kind_racing_2 = 2.352,
        kind_racing_3 = 2.584,
        kind_reckless_2 = 2.456,
        kind_reckless_3 = 3.234,
        kind_roadrage_2 = 2.677,
        kind_roadrage_3 = 2.421,
        kind_robbery_2 = 4.024,
        kind_robbery_3 = 2.398,
        kind_shooter_2 = 2.201,
        kind_shooter_3 = 3.710,
        kind_shoplift_2 = 2.607,
        kind_shoplift_3 = 2.201,
        kind_stolen_2 = 2.015,
        kind_stolen_3 = 3.083,
        kind_suspended_2 = 3.269,
        kind_suspended_3 = 2.688,
        kind_suspicious_2 = 2.805,
        kind_suspicious_3 = 2.479,
        kind_traffic_2 = 2.688,
        kind_traffic_3 = 2.491,
        kind_trespass_2 = 2.073,
        kind_trespass_3 = 2.793,
        kind_weapon_2 = 2.572,
        kind_weapon_3 = 3.757,
        accept_1 = 4.244,
        accept_2 = 2.828,
        ask_1 = 2.329,
        ask_2 = 3.188,
        ch_d1 = 4.221,
        ch_d2 = 4.186,
        ch_d3 = 2.491,
        ch_dcopy_1 = 2.003,
        ch_dcopy_2 = 1.469,
        ch_dcopy_3 = 1.435,
        ch_dcopy_4 = 1.736,
        ch_dcopy_5 = 1.655,
        ch_u1_1 = 3.966,
        ch_u1_10 = 5.335,
        ch_u1_2 = 5.057,
        ch_u1_3 = 4.175,
        ch_u1_4 = 4.581,
        ch_u1_5 = 3.548,
        ch_u1_6 = 3.153,
        ch_u1_7 = 3.896,
        ch_u1_8 = 4.151,
        ch_u1_9 = 3.757,
        ch_u2_1 = 3.931,
        ch_u2_10 = 5.684,
        ch_u2_2 = 5.324,
        ch_u2_3 = 4.128,
        ch_u2_4 = 4.999,
        ch_u2_5 = 3.815,
        ch_u2_6 = 3.176,
        ch_u2_7 = 4.105,
        ch_u2_8 = 4.140,
        ch_u2_9 = 4.093,
        ch_u3_1 = 4.082,
        ch_u3_10 = 5.394,
        ch_u3_2 = 5.208,
        ch_u3_3 = 4.198,
        ch_u3_4 = 4.546,
        ch_u3_5 = 3.675,
        ch_u3_6 = 3.269,
        ch_u3_7 = 3.942,
        ch_u3_8 = 4.314,
        ch_u3_9 = 3.815,
        ch_u4_1 = 3.873,
        ch_u4_10 = 5.626,
        ch_u4_2 = 5.161,
        ch_u4_3 = 4.116,
        ch_u4_4 = 4.918,
        ch_u4_5 = 3.803,
        ch_u4_6 = 3.060,
        ch_u4_7 = 4.000,
        ch_u4_8 = 4.000,
        ch_u4_9 = 3.931,
        ch_u5_1 = 3.826,
        ch_u5_10 = 5.266,
        ch_u5_2 = 5.068,
        ch_u5_3 = 4.070,
        ch_u5_4 = 4.476,
        ch_u5_5 = 3.559,
        ch_u5_6 = 3.141,
        ch_u5_7 = 3.815,
        ch_u5_8 = 4.163,
        ch_u5_9 = 3.722,
        copy_1 = 1.585,
        copy_2 = 1.574,
        custody = 2.607,
        gone_1 = 2.688,
        gone_2 = 2.468,
        id_clear_1 = 2.828,
        id_clear_2 = 2.561,
        id_clear_3 = 2.445,
        id_clear_4 = 2.897,
        id_license_1 = 2.886,
        id_license_2 = 3.315,
        id_license_3 = 2.642,
        id_license_4 = 3.072,
        id_wanted_1 = 3.954,
        id_wanted_2 = 2.294,
        id_wanted_3 = 2.712,
        id_wanted_4 = 2.212,
        intro_1 = 1.783,
        intro_2 = 3.060,
        j_0 = 0.866,
        j_1 = 0.750,
        j_2 = 0.703,
        j_3 = 0.761,
        j_4 = 0.703,
        j_5 = 0.842,
        j_6 = 0.796,
        j_7 = 0.726,
        j_8 = 0.622,
        j_9 = 0.750,
        j_a = 0.924,
        j_b = 0.900,
        j_c = 0.831,
        j_clear = 2.410,
        j_cmd_hands = 2.375,
        j_cmd_out = 2.828,
        j_cmd_still = 1.678,
        j_custody = 3.954,
        j_d = 0.982,
        j_e = 0.738,
        j_end = 0.947,
        j_enroute = 3.942,
        j_f = 1.051,
        j_g = 0.761,
        j_h = 0.970,
        j_id_1 = 3.072,
        j_id_2 = 2.921,
        j_id_3 = 3.733,
        j_id_4 = 2.828,
        j_j = 0.842,
        j_k = 0.819,
        j_l = 0.726,
        j_m = 0.784,
        j_n = 0.993,
        j_off_duty = 3.861,
        j_on_duty = 3.954,
        j_p = 0.866,
        j_place_airport = 1.841,
        j_place_ambrosia = 1.040,
        j_place_balsero = 1.075,
        j_place_big_pine = 1.028,
        j_place_buckskin = 1.493,
        j_place_capri = 0.831,
        j_place_civic = 1.562,
        j_place_dalton = 1.318,
        j_place_downtown = 1.051,
        j_place_draper = 1.342,
        j_place_gloriana = 1.458,
        j_place_grayson = 0.947,
        j_place_hamlet = 0.761,
        j_place_key_lento = 1.040,
        j_place_la_perle = 1.017,
        j_place_leonard = 1.365,
        j_place_millport = 0.924,
        j_place_mountainside = 1.307,
        j_place_none = 1.353,
        j_place_ocean_beach = 1.075,
        j_place_port_gellhorn = 1.435,
        j_place_ranchers = 0.924,
        j_place_salton = 1.167,
        j_place_vice_beach = 1.017,
        j_place_vice_city = 1.167,
        j_place_vice_dale = 1.144,
        j_place_waning_sands = 1.272,
        j_pursuit = 4.709,
        j_r = 0.889,
        j_s = 0.924,
        j_stop = 4.442,
        j_t = 0.784,
        j_tag = 0.831,
        j_u = 1.179,
        j_v = 1.063,
        j_w = 0.924,
        j_x = 0.900,
        j_y = 0.959,
        j_z = 0.517,
        kind_accident = 1.853,
        kind_bag_snatch = 3.002,
        kind_bank_alert = 3.234,
        kind_bar_exchange = 3.443,
        kind_dealing = 2.863,
        kind_disturbance = 3.048,
        kind_driveoff = 3.269,
        kind_drunk = 3.118,
        kind_dui = 3.559,
        kind_expired = 3.431,
        kind_fugitive = 2.805,
        kind_gang_crossfire = 5.266,
        kind_gang_reckoning = 5.208,
        kind_gas_exchange = 3.966,
        kind_getaway = 3.571,
        kind_hitrun = 2.839,
        kind_parking_ambush = 4.801,
        kind_pursuit = 3.048,
        kind_racing = 3.339,
        kind_reckless = 3.548,
        kind_road_hazard = 3.524,
        kind_roadrage = 3.490,
        kind_robbery = 4.024,
        kind_shooter = 3.339,
        kind_shop_hold_up = 3.652,
        kind_shoplift = 3.675,
        kind_stolen = 2.723,
        kind_street_clash = 3.652,
        kind_suspended = 4.105,
        kind_suspicious = 2.421,
        kind_traffic = 2.015,
        kind_trespass = 2.433,
        kind_weapon = 3.443,
        kind_workshop_clash = 4.360,
        off_duty = 2.270,
        on_duty = 2.120,
        place_airport = 2.305,
        place_ambrosia = 1.945,
        place_balsero = 1.806,
        place_big_pine = 1.771,
        place_buckskin = 2.120,
        place_capri = 1.864,
        place_civic = 2.294,
        place_dalton = 2.294,
        place_downtown = 1.841,
        place_draper = 2.247,
        place_gloriana = 2.050,
        place_grayson = 1.655,
        place_hamlet = 1.585,
        place_key_lento = 1.853,
        place_la_perle = 1.806,
        place_leonard = 2.096,
        place_millport = 1.725,
        place_mountainside = 2.038,
        place_none = 2.027,
        place_ocean_beach = 1.922,
        place_port_gellhorn = 2.096,
        place_ranchers = 1.818,
        place_salton = 1.574,
        place_vice_beach = 2.038,
        place_vice_city = 1.818,
        place_vice_dale = 1.864,
        place_waning_sands = 2.131,
        plate_clear = 2.375,
        plate_issue = 3.223,
        plate_stolen = 4.337,
        pursuit = 4.558,
    }
    local pack_ok, packs = pcall(require, "leonida_responder/radio/voice_packs")
    if not pack_ok then packs = {} end
    -- area names with points (districts from vise-menu's world POI catalog plus the
    -- impound places); the nearest point names the area
    C.VOICE_PLACES = {
        { "ambrosia", -2677.4, 3248.9 }, { "ambrosia", -2888.3, 4299.7 },
        { "balsero", -2863.7, 780.9 }, { "big_pine", -4700.0, -2460.5 },
        { "buckskin", -4225.3, 923.3 }, { "capri", -4377.8, -1893.2 },
        { "capri", -6477.0, 489.9 }, { "capri", -7095.4, 248.7 },
        { "civic", -1585.4, -167.4 }, { "civic", -2146.2, -776.7 },
        { "dalton", 1771.8, -887.5 }, { "downtown", 36.3, 134.9 },
        { "draper", -7412.7, 5068.4 }, { "gloriana", 672.5, -1838.8 },
        { "grayson", -5766.7, 6596.1 }, { "grayson", -7309.1, 4865.8 },
        { "hamlet", -2237.9, -3328.7 }, { "hamlet", -2678.0, -3583.6 },
        { "key_lento", -2779.9, -6201.7 }, { "la_perle", -637.0, 1944.5 },
        { "millport", -735.4, 6163.7 }, { "mountainside", -3137.5, 6953.7 },
        { "ocean_beach", 1419.7, 1321.0 }, { "port_gellhorn", -1540.5, 1195.4 },
        { "port_gellhorn", -5613.1, 5045.0 }, { "port_gellhorn", -6246.4, 3168.4 },
        { "ranchers", -1448.5, 6525.1 }, { "salton", -1327.8, -423.7 },
        { "vice_beach", 1352.7, 2245.7 }, { "vice_beach", 1344.9, 2573.6 },
        { "vice_beach", 1464.0, 381.6 }, { "airport", -2208.1, 149.9 },
        { "waning_sands", -293.0, 3651.2 }, { "vice_city", -1253.7, -1382.9 },
        { "vice_dale", -743.0, 719.2 }, { "leonard", 146.1, 4096.9 },
    }
    V.voice_enabled = vise.storage.get("dispatch_voice") ~= false
    V.voice_queue = {} :: { string }
    V.voice_wait = 0.0

    -- clip id for the area around a world point
    function V.voice_place(x: number, y: number): string
        local best, best_d = "none", C.VOICE_PLACE_M
        for _, pl in C.VOICE_PLACES do
            local d = math.sqrt((pl[2] - x) ^ 2 + (pl[3] - y) ^ 2)
            if d < best_d then
                best, best_d = pl[1], d
            end
        end
        return "place_" .. best
    end

    -- one of stem_1 .. stem_n (default 2)
    function V.voice_pick(stem: string, n: number?): string
        return stem .. "_" .. tostring(math.random(1, n or 2))
    end

    -- who the player is; anything else (cop body while on duty, native failing) keeps the last one
    V.voice_char = "jason"
    V.voice_char_wait = 0.0

    local function watch_char(dt: number)
        V.voice_char_wait -= dt
        if V.voice_char_wait > 0 then
            return
        end
        V.voice_char_wait = 1.0
        local ok, hash = pcall(vise.native.call, "PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", 0)
        if not ok then
            V.voice_char_wait = math.huge
            log("dispatch voice: character check off (" .. tostring(hash) .. ")")
            return
        end
        local name = C.VOICE_CHARS[hash]
        if name ~= nil and name ~= V.voice_char then
            V.voice_char = name
            log("dispatch voice: officer is " .. name)
        end
    end

    -- Resolve the language and protagonist together. A missing localized line
    -- can still use an existing recording without disabling the whole radio.
    local function resolve_clip(id: string): (string?, number?)
        local locale = V.locale
        local language = if locale ~= nil then locale.current() else nil
        local pack = if language ~= nil then packs[language] else nil
        if pack ~= nil then
            local character = pack[V.voice_char]
            local len = if character ~= nil then character[id] else nil
            if len ~= nil then
                return C.VOICE_DIR .. language .. "/" .. V.voice_char .. "_" .. id .. ".opus", len
            end
            if pack.dispatch[id] ~= nil then
                return C.VOICE_DIR .. language .. "/" .. id .. ".opus", pack.dispatch[id]
            end
        end
        local set = C.VOICE_LEN_CHAR[V.voice_char]
        local len = if set ~= nil then set[id] else nil
        if len ~= nil then return C.VOICE_DIR .. V.voice_char .. "/" .. id .. ".opus", len end
        if C.VOICE_LEN[id] ~= nil then return C.VOICE_DIR .. id .. ".opus", C.VOICE_LEN[id] end
        return nil, nil
    end

    function V.voice_has(id: string): boolean
        local path = resolve_clip(id)
        return path ~= nil
    end

    -- replace whatever is being said with these clips (append = after it)
    function V.say(ids_in: { string }, append: boolean?)
        if not V.voice_enabled then
            return
        end
        -- only clips that exist (a new call without its "kind_" clip must not
        -- switch the voice off for the session)
        local ids: { string } = {}
        for _, id in ids_in do
            if V.voice_has(id) then
                table.insert(ids, id)
            end
        end
        if append and #V.voice_queue > 0 then
            for _, id in ids do
                table.insert(V.voice_queue, id)
            end
            return
        end
        if append and V.voice_wait > 0 then
            V.voice_queue = table.clone(ids) -- starts once the current clip is done
            return
        end
        V.voice_queue = table.clone(ids)
        V.voice_wait = 0
    end

    C.PLACE_NAMES = {
        ambrosia = "Ambrosia", balsero = "Balsero", big_pine = "Big Pine", buckskin = "Buckskin Swamp",
        capri = "Capri", civic = "Vice Civic Center", dalton = "Dalton Island", downtown = "Downtown",
        draper = "Draper Island", gloriana = "Gloriana Key", grayson = "Grayson", hamlet = "Hamlet",
        key_lento = "Key Lento", la_perle = "La Perle", millport = "Millport", mountainside = "Mountainside",
        ocean_beach = "Ocean Beach", port_gellhorn = "Port Gellhorn", ranchers = "Ranchers", salton = "Salton",
        vice_beach = "Vice Beach", airport = "Vice City Airport", waning_sands = "Waning Sands",
        vice_city = "Vice City", vice_dale = "Vice-Dale", leonard = "Leonard County",
    }

    -- the area's name around the player, for text
    function V.voice_place_name(): string
        return C.PLACE_NAMES[V.area_of(player_ped())] or "Leonida"
    end

    -- the area id around the player ("none" when far from every named place)
    function V.area_of(me: string?): string
        if me == nil then
            return "none"
        end
        local x, y = pos(me)
        if x == nil or y == nil then
            return "none"
        end
        return string.sub(V.voice_place(x :: number, y :: number), 7) -- strip "place_"
    end

    -- Jason calls the stop in (10-50, area, tag), dispatch answers with the plate
    function V.radio_stop(r: Record)
        local ids = { "j_stop", "j_place_" .. V.area_of(player_ped()), "j_tag" }
        for k = 1, #r.plate do
            local ch = string.lower(string.sub(r.plate, k, k))
            if ch ~= " " then
                table.insert(ids, "j_" .. ch)
            end
        end
        table.insert(ids, "j_end")
        table.insert(ids, V.voice_pick("copy"))
        if r.stolen then
            table.insert(ids, "plate_stolen")
        elseif r.registration ~= "Valid" or r.insurance ~= "Valid" then
            table.insert(ids, "plate_issue")
        else
            table.insert(ids, "plate_clear")
        end
        V.say(ids)
    end

    -- "Demander les papiers": the officer calls a wants/warrants check (10-29) in, dispatch answers
    -- by voice (random wording), and the same words appear as text when dispatch speaks.
    V.id_reply = nil :: { wait: number, text: string }?
    function V.radio_id(r: Record)
        if r.wants_run then
            return
        end
        r.wants_run = true
        local reply, text
        if r.warrant then
            reply = V.voice_pick("id_wanted", 4)
            text = "Subject has an active warrant (" .. string.lower(r.warrant_for or "on file") .. "). Use caution."
        elseif r.license ~= "Valid" then
            reply = V.voice_pick("id_license", 4)
            text = "No warrants, but the license is " .. (if r.license == "None" then "not on file" else string.lower(r.license)) .. "."
        else
            reply = V.voice_pick("id_clear", 4)
            text = "Identite confirmee. Aucun mandat."
        end
        local ask = V.voice_pick("j_id", 4)
        local wait = 3.0
        local _, len = resolve_clip(ask)
        if V.voice_enabled and len ~= nil then
            wait = len + C.VOICE_GAP_S + 0.4
            V.say({ ask, reply })
        end
        V.id_reply = { wait = wait, text = text }
        log("radio id: " .. (if r.warrant then "wanted" else "clear/license") .. ", clips " .. ask .. " + " .. reply)
    end

    -- The Rust plugin ("voice" in lp.rs.pong) plays the clips on a worker thread: vise.audio.play stalled the tick
    -- 4-20 ms per clip.
    local rs_voice, rs_ping = false, 0.0
    local events: any = (vise :: any).events
    events.on("lp.rs.pong", function(ready: any)
        if not rs_voice and string.find(tostring(ready), "%f[%w_]voice%f[^%w_]") then
            rs_voice = true
            log("dispatch voice: rust plugin plays the clips")
        end
    end)
    events.on("lp.rs.voice.failed", function(path: any)
        log("dispatch voice: plugin could not play " .. tostring(path))
    end)

    -- every tick
    function V.update_voice(dt: number)
        if not rs_voice then
            rs_ping -= dt
            if rs_ping <= 0 then
                rs_ping = 5.0
                events.emit("lp.rs.ping")
            end
        end
        watch_char(dt)
        local pending = V.id_reply
        if pending ~= nil then
            pending.wait -= dt
            if pending.wait <= 0 then
                V.id_reply = nil
                M.hint("DISPATCH", pending.text, 7)
            end
        end
        if #V.voice_queue == 0 then
            return
        end
        V.voice_wait -= dt
        if V.voice_wait > 0 or not rs_voice then
            return -- queued until the plugin has answered
        end
        local id = table.remove(V.voice_queue, 1)
        local path, len = resolve_clip(id)
        if path ~= nil and len ~= nil then
            events.emit("lp.rs.voice.play", path)
            V.voice_wait = len + C.VOICE_GAP_S
        end
    end
end
