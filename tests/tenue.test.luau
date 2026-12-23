-- Changement de tenue : la demande part au plugin rapide, sa reponse suffit, et l'ancien plugin prend le relais sinon.
local T = require("vise_test")

local FINISHED = "leonida.uniform.finished"

local function fixture(): any
    local V: any, C: any = {}, { HEAD_WAIT_S = 1.2 }
    require("leonida_responder/technique/native")({ C = C, V = V, log = vise.log, hint = function() end,
        call = function() return false end, valid = function() return true end, pos = function() return 0, 0, 0 end,
        dist_between = function() return 0 end, is_cop_quiet = function() return false end,
        hex = function(h: string): string return h end, on_duty = function() return true end })
    return V
end

T.test("tenue: la reponse du plugin rapide libere l'habillage aussitot", function()
    local V = fixture()
    T.truthy(V.uniform_ready(0.1), "rien en attente")
    local before = vise.storage.get("native_cmd")
    V.native_uniform(11, 12, 13, "14:9925C067")
    local cmd = vise.storage.get("uniform_cmd")
    T.equal(cmd.seq, V.native_seq)
    T.equal({ cmd.own, cmd.dst, cmd.src, cmd.pieces }, { 11, 12, 13, "14:9925C067" })
    T.equal(vise.storage.get("native_cmd"), before, "l'ancien plugin n'est pas sollicite")
    T.equal(V.uniform_ready(0.1), false)
    vise.events.emit(FINISHED, { seq = cmd.seq - 1, ok = true })
    T.equal(V.uniform_ready(0.1), false, "reponse d'une ancienne demande")
    vise.events.emit(FINISHED, { seq = cmd.seq, ok = true })
    T.truthy(V.uniform_ready(0.1))
end)

T.test("tenue: sans reponse, l'ancien plugin recoit la meme demande une seule fois", function()
    local V = fixture()
    V.native_uniform(21, 22, 23)
    local first = V.native_seq
    for _ = 1, 9 do
        T.equal(V.uniform_ready(0.1), false)
    end
    T.equal(V.native_seq, first)
    T.equal(V.uniform_ready(0.2), false)
    local cmd = vise.storage.get("native_cmd")
    T.equal({ cmd.op, cmd.own, cmd.dst, cmd.src, cmd.seq }, { "uniform", 21, 22, 23, first + 1 })
    vise.events.emit(FINISHED, { seq = first, ok = true })
    T.equal(V.uniform_ready(1.0), false, "une reponse tardive ne coupe pas l'attente de l'ancien plugin")
    T.equal(V.native_seq, first + 1)
    T.truthy(V.uniform_ready(0.3))
end)

T.test("tenue: un refus du plugin rapide passe tout de suite a l'ancien", function()
    local V = fixture()
    V.native_uniform(31, 32, 33)
    vise.events.emit(FINISHED, { seq = V.native_seq, ok = false })
    T.equal(V.uniform_ready(0.05), false)
    T.equal(vise.storage.get("native_cmd").own, 31)
end)
