local T = require("vise_test")

-- Test the same radio handler used by the game with deterministic panel and input mocks.
local function fixture()
    local V, C = {}, { TALK_KEY_M = 6, CALLOUTS = {
        { id = "routine", title = "Controle classique", brief = "Routine" },
        { id = "armed", title = "Fusillade", brief = "Haut risque" },
    }, COMMANDS = { { label = "Montrez vos mains" }, { label = "Sortez du vehicule", car = true } } }
    local keys, executed = {}, {}
    local state = {
        duty = true, station = true, swat = false, in_car = false, offer = true,
        offer_title = "Vehicule vole", busy = false, pursuit = false, secure = false,
        prisoners = 1, partner = false, threat = false, callouts = true, hud = true, icons = true,
    }
    local latest = nil
    local overlay_lines, center_results = {}, {}
    local pieces, opened = 0, 0
    V.draw_radio_toast = function(t) table.insert(center_results, t) end
    V.draw_doc = function() end
    V.UI = {
        busy = function() return V.panel ~= nil end,
        unfocus = function(p) if V.panel == p then V.panel = nil end end,
        input = { pressed = function(action) return keys[action] == true end },
        draw = {
            width = function() return 1920 end, height = function() return 1080 end,
            round_rect = function(_, _, w, h) T.truthy(w > 0 and h > 0); pieces += 7 end,
            rect = function(_, _, w, h) T.truthy(w > 0 and h > 0); pieces += 1 end,
            text = function(s) T.equal(type(s), "string") end,
        },
    }
    V.ui_ready, V.hud_failed, V.panel_off = true, false, false
    V.panel_open = function(p) p.t = 0; V.panel = p; opened += 1; return true end
    V.block_controls = function() end
    V.bind_hit = function() return false end
    V.put = function(s) T.equal(type(s), "string"); pieces += #s end
    V.cap = function(size) return size end
    V.binding_text = function(name) return name end
    V.call_allowed_on_duty = function(kind) return not state.swat or kind.id == "armed" end
    require("leonida_responder/radio/radio")({
        C = C, V = V, log = vise.log,
        overlay = { draw_rect = function() end, draw_text = function(_, _, line) table.insert(overlay_lines, line) end },
        GameUI = { is_menu_open = function() return false end, menu = function() error("Unexpected native menu") end },
        available = function() return true end, context = function() return state end,
        latest_message = function() return latest end,
        vehicle_of = function() return if state.in_car then "car" else nil end,
        valid = function(ped) return ped ~= nil end,
        distance = function() return state.distance or 4 end,
        action = function(id, value)
            table.insert(executed, { id, value })
            if id == "toggle" then state.hud = not state.hud end
            return "OK"
        end,
    })
    local function press(key)
        local panel = V.panel
        T.truthy(panel ~= nil)
        keys[key] = true
        local keep = panel.step(panel, 0.2)
        keys[key] = false
        if not keep and V.panel == panel then V.panel = nil end
        V.radio_tick("player", 0.2)
        if V.menu_next ~= nil then
            local task = V.menu_next
            V.menu_next = nil
            task()
        end
    end
    return V, C, state, executed, press, function(t) latest = t end, function() return pieces, opened end, overlay_lines, center_results
end

T.test("radio: selection PNJ execute exactement la ligne choisie et conserve le resultat", function()
    local V, _, _, _, press, message, counts = fixture()
    local calls = {}
    local alive = true
    local function open()
        local ok = V.radio_dialog("CONTROLE ROUTIER", {
            "Identite", "Alcoolemie", { text = "Palpation", enabled = false }, "Depistage",
        }, {
            valid = function() return alive end, reopen = open,
            on_select = function(i)
                table.insert(calls, i)
                message({ title = "RESULTAT", lines = { "Action " .. tostring(i) } })
            end,
        })
        T.truthy(ok)
    end
    open()
    local original = V.panel
    press("accept")
    T.equal(calls[1], 1)
    press("down")
    press("accept")
    T.equal(calls[2], 2)
    T.equal(V.panel.sel, 2)
    T.equal(V.panel.response.text, "Action 2")
    press("down")
    press("accept")
    T.equal(#calls, 2)
    press("down")
    press("accept")
    T.equal(calls[3], 4)
    T.equal(V.panel, original)
    V.panel.paint(V.panel, true)
    local pieces, opened = counts()
    T.truthy(pieces < 300)
    T.equal(opened, 1)
    alive = false
    V.radio_tick("player", 0.2)
    T.equal(V.panel, original)
    T.equal(V.panel.category, "citizen")
    T.equal(V.panel.dialog, nil)
    T.equal(#calls, 3)
end)

T.test("radio: les barrages, le soutien aerien et l'historique utilisent la navigation existante", function()
    local V,_,state,actions,press=fixture()
    state.offer=false
    T.truthy(V.open_radio("support"))
    local function select_id(id,value)
        for i,r in V.panel.rows do
            if r.id==id and (value==nil or r.value==value) then V.panel.sel=i; return r end
        end
    end
    T.equal(select_id("roadblock","auto").enabled,false)
    state.pursuit=true
    V.radio_tick("player",0.6)
    T.truthy(select_id("roadblock","auto").enabled)
    press("accept")
    T.equal(actions[#actions][1],"roadblock"); T.equal(actions[#actions][2],"auto")
    V.radio_message({title="RADIO",body="Barrage demande.",lines={"Barrage demande."}})
    T.truthy(V.open_radio("transmissions"))
    T.equal(V.panel.rows[1].label,"Barrage demande.")
    press("accept")
    T.equal(actions[#actions][1],"read_transmission")
end)

T.test("radio: appel en attente, refus et renforts contextuels", function()
    local V, _, state, actions, press = fixture()
    T.truthy(V.open_radio())
    press("accept")
    T.equal(V.panel.category, "central")
    T.equal(V.panel.rows[1].enabled, true)
    press("down")
    press("accept")
    T.equal(actions[1][1], "decline")
    press("back")
    press("down")
    press("down")
    press("accept")
    T.equal(V.panel.category, "support")
    press("down")
    press("accept")
    T.equal(#actions, 1)
    state.pursuit = true
    V.radio_tick("player", 0.6)
    press("accept")
    T.equal(actions[2][1], "unit")
    T.equal(actions[2][2], "chase")
end)

T.test("radio: les missions SWAT filtrent les interventions de routine", function()
    local V, _, state, actions, press = fixture()
    state.swat, state.offer = true, false
    T.truthy(V.open_radio("missions"))
    T.equal(#V.panel.rows, 1)
    T.equal(V.panel.rows[1].value, "armed")
    press("accept")
    T.equal(actions[1][1], "mission")
    T.equal(actions[1][2], "armed")
end)

T.test("radio: commandes personnalisables et profils AZERTY/QWERTY", function()
    local C, V = { CONTROLS = {} }, {}
    require("leonida_responder/commandes/controls")({ C = C, V = V, now_s = function() return 1 end })
    V.reset_bindings()
    T.equal(V.binding_text("radio"), "F6")
    T.equal(V.binding_text("lights"), "Q") -- QWERTY by default
    T.equal(V.binding_text("decline"), "Alt+N")
    local ok = V.set_binding("radio", "Alt+P")
    T.equal(ok, false)
    local changed = V.set_binding("radio", "F8")
    T.truthy(changed)
    T.equal(V.binding_text("radio"), "F8")
    V.binding_layout("azerty")
    T.equal(V.binding_text("lights"), "A")
    T.equal(V.binding_text("pattern"), "Shift+A")
    T.equal(V.binding_text("radio"), "F8")
    V.binding_layout("qwerty")
    T.equal(V.binding_text("lights"), "Q")
    T.equal(V.parse_bind("F4"), nil)
    local loaded = {}
    require("leonida_responder/commandes/controls")({ C = { CONTROLS = {} }, V = loaded, now_s = function() return 1 end })
    T.equal(loaded.binding_text("radio"), "F8")
end)

T.test("radio: ouverture F6 et manette depuis le mod en jeu simule", function()
    T.fake("CAMERA::IS_SCREEN_FADED_IN", "b", true)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", -2770.49, -6238.07, 3.83)
    T.fake("PAD::IS_CONTROL_PRESSED", "b", false)
    T.wait(12000)
    T.press("F6")
    T.wait(350)
    T.logged("panel: radio open")
    T.pad_press("B")
    T.wait(350)
    T.pad_hold("LB")
    T.wait(100)
    T.pad_press("DPAD_DOWN")
    T.wait(100)
    T.pad_release("LB")
    T.wait(350)
    T.truthy(T.log_count("panel: radio open") >= 2)
    -- Off duty the radio focuses Service; the first action opens the duty chooser.
    T.pad_press("A")
    T.wait(150)
    T.pad_press("A")
    T.wait(150)
    T.pad_press("DPAD_DOWN")
    T.wait(150)
    T.pad_press("A")
    T.wait(400)
    T.logged("on duty: weapons cleared")
    T.wait(2000) -- la sauvegarde part par petites ecritures
    T.equal(T.storage_read("leonida_responder").duty_mode, "swat")
    T.equal(T.log_count("panel: radio open"), 2)
    T.equal(T.log_count("panel radio failed"), 0)
end)

T.test("radio: les vrais controles pietons distinguent identite, alcool et depistage", function()
    local V, C, _, _, press, message, _, overlay_lines, center_results = fixture()
    C.LEGAL_BAC = 0.08
    local record = {
        name = "Alice Dupont", age = 29, address = "Key Lento", license = "Valid",
        registration = "Valid", insurance = "Valid", priors = {}, plate = "LP123",
        owner = "Alice Dupont", bac = 0.12, drugs = false,
    }
    local stop = { stage = "stopped", foot = true, record = record }
    local id_checks = 0
    local function hint(title, body) message({ title = title, lines = { body } }) end
    local env = {
        V = V, C = C, log = vise.log, hint = hint, stop = function() return stop end,
        rand_int = function(lo) return lo end, pick = function(list) return list[1] end,
        GameUI = { menu = function() error("Native list should not be used") end },
    }
    require("leonida_responder/controles/checks")(env)
    require("leonida_responder/suspects/foot")(env)
    local doc_drawn = 0
    V.draw_doc = function(left, top)
        T.equal(left, 30)
        T.equal(top, 120)
        doc_drawn += 1
    end
    V.radio_id = function() id_checks += 1 end
    V.result = hint
    V.open_foot_menu(stop)
    press("accept")
    T.truthy(record.checked)
    T.equal(id_checks, 1)
    press("down")
    press("down")
    press("accept")
    T.truthy(record.breath_tested)
    T.equal(id_checks, 1)
    press("down")
    press("accept")
    T.truthy(record.drug_tested)
    T.equal(id_checks, 1)
    T.equal(V.panel.response.title, "TEST DE DROGUES")
    local original = V.panel
    press("up")
    press("up")
    press("accept")
    T.equal(V.panel, original)
    T.equal(V.panel.title, "QUESTIONS")
    press("accept")
    T.equal(V.panel.title, "QUESTIONS")
    T.equal(V.panel.response.title, "ALICE DUPONT")
    T.equal(V.panel.response.text, "Rien, officier.")
    press("down")
    press("accept")
    T.equal(V.panel.response.title, "ALICE DUPONT")
    T.truthy(string.find(V.panel.response.text, "alcool") ~= nil)
    press("back")
    T.equal(V.panel, original)
    T.truthy(V.panel.title ~= "QUESTIONS")
    T.equal(V.panel.sel, 2)
    V.panel.paint(V.panel, true)
    T.equal(center_results[#center_results].title, "ALICE DUPONT")
    T.truthy(string.find(center_results[#center_results].lines[1], "alcool") ~= nil)
    T.truthy(V.radio_draw_panel(1920, 1080))
    T.equal(table.find(overlay_lines, "ALICE DUPONT"), nil)
    T.truthy(#overlay_lines < 20)
    T.equal(doc_drawn, 1)
end)


T.test("radio: raccourci direct Y reserve aux personnes proches a pied", function()
    local V, _, state, actions = fixture()
    local stopped = { stage = "stopped", driver = "suspect", vehicle = "car" }
    T.equal(V.radio_quick_talk("player", nil, nil, nil), false)
    state.distance = 100
    T.equal(V.radio_quick_talk("player", stopped, nil, nil), false)
    state.distance = 4
    state.in_car = true
    T.equal(V.radio_quick_talk("player", stopped, nil, nil), false)
    state.in_car = false
    T.truthy(V.radio_quick_talk("player", stopped, nil, nil))
    T.equal(actions[1][1], "stop")
    T.truthy(V.radio_quick_talk("player", nil, "scene driver", nil))
    T.truthy(V.radio_quick_talk("player", nil, nil, "officer"))
    T.equal(#actions, 3)
    V.talk_open = true
    T.equal(V.radio_quick_talk("player", stopped, nil, nil), false)
end)
