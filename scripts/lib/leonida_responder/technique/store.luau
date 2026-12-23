-- Leonida First Responder : la sauvegarde sans a-coups.
-- vise.storage.set reecrit tout le fichier et fait attendre l'image : 8 ms sur un disque libre, 200 ms et plus quand le
-- jeu sauvegarde en meme temps. Une prise de service ou une faute en faisait une dizaine dans la meme image.
-- Ici les valeurs attendent en memoire, puis partent une par une. La lecture rend toujours la derniere valeur.
-- A garder sur vise.storage : les commandes que les plugins lisent dans le fichier (native.luau, air_support.luau).
-- Un seul exemplaire pour tout le mod : require rend la meme table partout.
local store: any = {}

local HOLD_S = 0.4     -- laisse les changements d'une meme action se regrouper
local GAP_S = 0.15     -- entre deux ecritures
local SLOW_MS = 30     -- au-dela, le disque est occupe...
local SLOW_GAP_S = 1.5 -- ...on le laisse finir

local waiting: any = {}         -- cle -> { value = ... } (value nil = a supprimer)
local order: { string } = {}    -- cles en attente, la plus ancienne d'abord
local live = false              -- avant la premiere image, tout part directement (VISE valide le chargement en bloc)
local wait_s = 0.0

local vt: any = (vise :: any).time
local clock: any = if vt ~= nil then vt.clock else nil

local function copy(v: any): any
    if type(v) ~= "table" then
        return v
    end
    local out: any = {}
    for k, x in v do
        out[k] = copy(x)
    end
    return out
end

local function same(a: any, b: any): boolean
    if type(a) ~= "table" or type(b) ~= "table" then
        return a == b
    end
    for k, x in a do
        if not same(x, b[k]) then
            return false
        end
    end
    for k in b do
        if a[k] == nil then
            return false
        end
    end
    return true
end

local function put(key: string, value: any)
    if waiting[key] == nil then
        if #order == 0 then
            wait_s = math.max(wait_s, HOLD_S)
        end
        table.insert(order, key)
    end
    waiting[key] = { value = copy(value) }
end

function store.get(key: string): any
    local w = waiting[key]
    if w ~= nil then
        return copy(w.value)
    end
    return vise.storage.get(key)
end

function store.set(key: string, value: any): any
    if not live then
        return vise.storage.set(key, value)
    end
    put(key, value)
    return true
end

function store.remove(key: string): any
    if not live then
        return vise.storage.remove(key)
    end
    put(key, nil)
    return true
end

-- la plus ancienne valeur en attente ; vrai si le disque a servi
local function write_one(): boolean
    local key = table.remove(order, 1) :: string
    local value = waiting[key].value
    waiting[key] = nil
    if same(value, vise.storage.get(key)) then
        return false
    end
    local ok, done
    if value == nil then
        ok, done = pcall(vise.storage.remove, key)
    else
        ok, done = pcall(vise.storage.set, key, value)
    end
    if not ok or done == false then
        vise.log("leonida_responder: store: '" .. key .. "' not saved: " .. tostring(done))
    end
    return true
end

-- a chaque image : une ecriture au plus
function store.tick(dt: number)
    live = true
    wait_s = math.max(0, wait_s - dt)
    while wait_s <= 0 and #order > 0 do
        local key = order[1]
        local t0 = if clock ~= nil then clock() else 0
        if write_one() then
            wait_s = GAP_S
            local ms = if clock ~= nil then (clock() - t0) * 1000 else 0
            if ms >= SLOW_MS then
                wait_s = SLOW_GAP_S
                vise.log(string.format("leonida_responder: store: disk busy, '%s' took %.0f ms", key, ms))
            end
        end
    end
end

-- fermeture du jeu : tout part maintenant
function store.flush()
    while #order > 0 do
        write_one()
    end
end

return store
