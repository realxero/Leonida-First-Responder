local T = require("vise_test")

T.test("service: reapply police immunity even when the player ped has not changed", function()
    local C, V, calls = {}, {}, {}
    local function call(name, sig, ...)
        table.insert(calls, { name, sig, ... })
        return true, true
    end
    require("leonida_responder/carriere/uniform")({
        C = C, V = V, log = function() end, call = call,
        hint = function() end, vehicle_of = function() end, is_dead = function() return false end,
        on_duty = function() return true end,
    })
    V.keep_duty_protection("player", 0, true)
    T.equal(#calls, 3)
    T.equal(calls[1][1], "PLAYER::SET_MAX_WANTED_LEVEL")
    T.equal(calls[1][3], 0)
    T.equal(calls[2][1], "PLAYER::SET_POLICE_IGNORE_PLAYER")
    T.equal(calls[2][4], true)
    T.equal(calls[3][1], "PLAYER::CLEAR_PLAYER_WANTED_LEVEL")
    V.keep_duty_protection("player", 0.1)
    T.equal(#calls, 3)
    -- Same ped after the game resets its wanted settings: the cached flag
    -- must not prevent the three protections from being reasserted.
    V.keep_duty_protection("player", 0.25)
    T.equal(#calls, 6)
    T.equal(calls[5][1], "PLAYER::SET_POLICE_IGNORE_PLAYER")
    V.keep_duty_protection("new-player", 0.01)
    T.equal(#calls, 9)
    T.equal(calls[8][3], "new-player")
    V.reset_duty_protection()
    T.equal(V.protection_ped, nil)
end)

T.test("HUD: citizen result is centered even while another dispatch message is waiting", function()
    local V, C, drawn = {}, {}, {}
    local waiting = { title = "DISPATCH: APPEL", lines = {"Autre appel"}, born = 0, expires = 200 }
    local result = { title = "TEST DE DROGUES", lines = {"Negatif."}, born = 95, expires = 110 }
    V.UI = { draw = {
        width = function() return 1920 end, height = function() return 1080 end,
        font_source = function() return "test" end, state = { screen_h = 1080 },
        cap_size = function(n) return n end, measure = function(text) return #text * 10 end,
        text = function(value, x, y) table.insert(drawn, { value, x, y }) end,
        round_rect = function() end, rect = function() end, set_alpha = function() end,
    } }
    V.display_toast_title = function(value) return value end
    V.offer_toast = waiting
    require("leonida_responder/affichage/hud")({ C = C, V = V, log = function() end, toasts = { waiting, result }, clock_s = function() return 100 end })
    V.draw_radio_toast(result)
    local found = false
    for _, row in drawn do
        T.truthy(row[1] ~= "Autre appel")
        if row[1] == "Negatif." then
            found = true
            T.truthy(row[2] > 500 and row[2] < 1000)
            T.truthy(row[3] > 750)
        end
    end
    T.truthy(found)
end)

T.test("service: station restriction is cleared off duty and restored on departure", function()
    local C,V,calls = {},{},{}
    require("leonida_responder/carriere/uniform")({C=C,V=V,log=function()end,
        call=function(name,sig,...)
            table.insert(calls,{name,sig,...})
            return true, if name == "PLAYER::GET_MAX_WANTED_LEVEL" then 5 else true
        end, hint=function()end, vehicle_of=function()end, is_dead=function()return false end, on_duty=function()return false end})
    V.keep_station_area("player",true,false,0)
    T.equal(V.station_cap,5)
    T.equal(calls[#calls][1],"PLAYER::SET_PLAYER_WANTED_LEVEL")
    V.keep_station_area("player",false,false,0.2)
    T.equal(V.station_cap,nil)
    T.equal(calls[#calls-1][1],"PLAYER::SET_MAX_WANTED_LEVEL")
    T.equal(calls[#calls-1][3],5)
    T.equal(calls[#calls][4],false)
end)
