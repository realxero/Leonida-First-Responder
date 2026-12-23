-- Player-facing localization. Game records, dispatch IDs, logs and controls retain
-- their canonical values; translation happens when text is presented to the player.
local L = {}
L.languages = require("leonida_responder/langues/languages")

local catalog: any = { exact = {}, prefixes = {}, suffixes = {}, fragments = {} }
local cache: { [string]: string } = {}
local count = 0
local upper_rules: any = nil -- the catalog's templates in capitals, made when first needed
local active = "en"
local font, kit_draw = nil, nil
local character_cache, character_count = {}, 0

local function load_language(id: string): boolean
    for _, language in L.languages do
        if id == language.id then
            local ok, data = pcall(language.load)
            if ok and type(data) == "table" then
                catalog, active = data, id
                cache, count, upper_rules = {}, 0, nil
                return true
            end
            vise.log("Leonida First Responder: language pack unavailable: " .. id .. " " .. tostring(data))
            return false
        end
    end
    return false
end

local saved = vise.storage.get("language")
if type(saved) ~= "string" or not load_language(saved) then load_language("en") end

function L.current(): string return active end

function L.select(id: string): boolean
    if not load_language(id) then return false end
    vise.storage.set("language", id)
    return true
end

local upper_accents = {
    ["à"] = "À", ["â"] = "Â", ["ä"] = "Ä", ["é"] = "É", ["è"] = "È", ["ê"] = "Ê",
    ["ë"] = "Ë", ["î"] = "Î", ["ï"] = "Ï", ["ô"] = "Ô", ["ö"] = "Ö", ["ù"] = "Ù",
    ["û"] = "Û", ["ü"] = "Ü", ["ç"] = "Ç", ["œ"] = "Œ", ["á"] = "Á", ["í"] = "Í",
    ["ó"] = "Ó", ["ú"] = "Ú", ["ñ"] = "Ñ",
}
local function upper(text: string): string
    local out = string.upper(text)
    if string.find(out, "[\128-\255]") == nil then return out end -- plain ASCII: nothing more to do
    for lower, capital in upper_accents do out = string.gsub(out, lower, capital) end
    return out
end

local function exact(text: string): string?
    local value = catalog.exact[string.lower(text)]
    -- Already in this language, only in other capitals ("Drug test" vs a "drug test" entry): keep it as it is.
    -- Text can be translated twice (a row, then the panel that draws it).
    if value ~= nil and string.lower(value) == string.lower(text) then return text end
    if value ~= nil and text == string.upper(text) and text ~= string.lower(text) then
        return upper(value)
    end
    return value
end

-- The catalog's templates in capitals, for the buckets one capitalized text can match (its first
-- and last letter, and the few templates with neither). Made per bucket, when first needed.
local function capitalized(key: string, rules: any): any
    upper_rules = upper_rules or {}
    local made = upper_rules[key]
    if made ~= nil then return made end
    made = {}
    if type(rules) == "table" then
        for _, rule in rules do
            -- Patterns only escape punctuation, so capitals keep their meaning.
            table.insert(made, { upper(rule[1]), upper(rule[2]), upper(rule[3]) })
        end
    end
    upper_rules[key] = made
    return made
end

local function capital_rules(text: string): { any }
    local first, last = string.sub(text, 1, 1), string.sub(text, -1)
    local lists = {
        capitalized("p" .. first, catalog.prefixes[first]),
        capitalized("p" .. string.lower(first), catalog.prefixes[string.lower(first)]),
        capitalized("s" .. last, catalog.suffixes[last]),
        capitalized("s" .. string.lower(last), catalog.suffixes[string.lower(last)]),
        capitalized("o", catalog.other),
    }
    local all = {}
    for _, list in lists do table.move(list, 1, #list, #all + 1, all) end
    return all
end

local translate: (string, number) -> string

local function match_templates(text: string, rules: any, depth: number): string?
    if rules == nil then return nil end
    for _, rule in rules do
        if string.find(text, rule[2], 1, true) ~= nil then
            local captures = { string.match(text, rule[1]) }
            if #captures > 0 then
                return (string.gsub(rule[3], "{(%d+)}", function(index)
                    local value = captures[tonumber(index)] or ""
                    -- The capture may itself contain a mission title or a status; keep
                    -- actual names, plate numbers and other unknown data verbatim.
                    return if depth < 4 then translate(value, depth + 1) else value
                end))
            end
        end
    end
    return nil
end

translate = function(text: string, depth: number): string
    if text == "" then return text end
    local value = exact(text)
    if value ~= nil then return value end
    value = match_templates(text, catalog.prefixes[string.sub(text, 1, 1)], depth)
        or match_templates(text, catalog.suffixes[string.sub(text, -1)], depth)
        or match_templates(text, catalog.other, depth)
    if value ~= nil then return value end
    -- Titles drawn in capitals ("PLAQUE YWX N28"): the same templates, in capitals.
    if text == upper(text) and text ~= string.lower(text) then
        value = match_templates(text, capital_rules(text), depth)
        if value ~= nil then return value end
    end
    -- An amount after a label ("Passer un feu rouge ($150)"): translate the label, keep the amount.
    local label, amount = string.match(text, "^(.-)( %(%$[%d,]+%))$")
    if label ~= nil and label ~= "" and depth < 4 then
        local done = translate(label, depth + 1)
        if done ~= label then return done .. amount end
    end
    if depth < 4 then
        -- Some dialogue replies add a visible attitude or a second sentence.
        for _, piece in catalog.fragments do
            local source, target = piece[1], piece[2]
            if #text > #source then
                if piece[3] and string.sub(text, 1, #source) == source then
                    return target .. translate(string.sub(text, #source + 1), depth + 1)
                elseif not piece[3] and string.sub(text, -#source) == source then
                    return translate(string.sub(text, 1, #text - #source), depth + 1) .. target
                end
            end
        end
        local parts, last, changed = {}, 1, false
        for ending in string.gmatch(text, "[.!?]%s+()") do
            local part = string.sub(text, last, ending - 1)
            local sentence, space = string.match(part, "^(.-)(%s+)$")
            if sentence ~= nil then
                local result = translate(sentence, depth + 1)
                table.insert(parts, result .. space)
                changed = changed or result ~= sentence
            end
            last = ending
        end
        if last > 1 then
            local rest = string.sub(text, last)
            local result = translate(rest, depth + 1)
            table.insert(parts, result)
            if changed or result ~= rest then return table.concat(parts) end
        end
    end
    return text
end

-- In English, text that stays French goes to vise.log once, so missing catalog lines can be found
-- after a play session ("untranslated: ..."). A few common French words are enough to tell.
local FRENCH_WORDS = { " le ", " la ", " les ", " des ", " du ", " un ", " une ", " vous ", " est ", " pour ",
    " avec ", " sans ", " dans ", " sur ", " aux ", " et ", " pas ", " ne ", " au ", " votre ", " vos ", " de ",
    " d'", " l'", " qu'", " n'", " s'", " c'est ", " il ", " elle " }
local reported: { [string]: boolean } = {}
local reported_count = 0
local function report_untranslated(text: string)
    if active ~= "en" or reported[text] or reported_count >= 300 then return end
    local padded = " " .. string.lower(text) .. " "
    for _, word in FRENCH_WORDS do
        if string.find(padded, word, 1, true) ~= nil then
            reported[text], reported_count = true, reported_count + 1
            vise.log("Leonida First Responder: untranslated: " .. string.sub(text, 1, 200))
            return
        end
    end
end

function L.text(value: any): any
    if type(value) ~= "string" then return value end
    local existing = cache[value]
    if existing ~= nil then return existing end
    local translated = translate(value, 0)
    if translated == value then report_untranslated(value) end
    if count >= 1024 then cache, count = {}, 0 end
    cache[value], count = translated, count + 1
    return translated
end

-- Luau in VISE does not guarantee the utf8 library. Keep character boundaries
-- intact for Chinese and for accented Latin text when wrapping or truncating.
function L.characters(text: string): { any }
    local existing = character_cache[text]
    if existing ~= nil then return existing end
    local out, i = {}, 1
    while i <= #text do
        local b = string.byte(text, i)
        local n = if b < 0x80 then 1 elseif b < 0xE0 then 2 elseif b < 0xF0 then 3 else 4
        local code = if n == 1 then b elseif n == 2 then b - 0xC0 elseif n == 3 then b - 0xE0 else b - 0xF0
        for j = 1, n - 1 do code = code * 64 + (string.byte(text, i + j) or 0x80) - 0x80 end
        table.insert(out, { string.sub(text, i, i + n - 1), code, if code >= 0x2E80 then 2 else 1 })
        i += n
    end
    if character_count >= 512 then character_cache, character_count = {}, 0 end
    character_cache[text], character_count = out, character_count + 1
    return out
end

function L.wrap(text: string, width: number): { string }
    local lines, line, word = {}, "", ""
    local used, word_width = 0, 0
    local function flush()
        if word == "" then return end
        local space = if line == "" then 0 else 1
        if used > 0 and used + word_width + space > width then
            table.insert(lines, line)
            line, used, space = "", 0, 0
        end
        line ..= (if space == 1 then " " else "") .. word
        used += word_width + space
        word, word_width = "", 0
    end
    for _, ch in L.characters(text) do
        if ch[1] == " " or ch[1] == "\n" or ch[1] == "\t" then
            flush()
            if ch[1] == "\n" and line ~= "" then table.insert(lines, line); line, used = "", 0 end
        elseif ch[3] == 2 then
            flush()
            if used + 2 > width and line ~= "" then table.insert(lines, line); line, used = "", 0 end
            line ..= ch[1]
            used += 2
        else
            word ..= ch[1]
            word_width += 1
        end
    end
    flush()
    if line ~= "" then table.insert(lines, line) end
    return lines
end

function L.game_ui(base: any): any
    local proxy = table.clone(base)
    proxy.hint = function(title, body, seconds) return base.hint(L.text(title), L.text(body), seconds) end
    -- A prompt's later text changes (handle:set_text) are translated as well.
    local function translated_handle(handle, err)
        if type(handle) == "table" and type(handle.set_text) == "function" and not handle.translated then
            local set_text = handle.set_text
            handle.set_text = function(self, text) return set_text(self, L.text(text)) end
            handle.translated = true
        end
        return handle, err
    end
    proxy.prompt_at = function(x, y, z, text, cb) return translated_handle(base.prompt_at(x, y, z, L.text(text), cb)) end
    proxy.prompt_on = function(entity, text, offset, cb) return translated_handle(base.prompt_on(entity, L.text(text), offset, cb)) end
    proxy.prompt = function(opts)
        if type(opts) ~= "table" then return base.prompt(opts) end
        local copy = table.clone(opts)
        copy.text = L.text(copy.text)
        return translated_handle(base.prompt(copy))
    end
    proxy.menu = function(rows, opts)
        if type(rows) ~= "table" or type(opts) ~= "table" then return base.menu(rows, opts) end
        local translated = {}
        for i, row in rows do
            if type(row) == "table" then
                local copy = table.clone(row)
                copy.text = L.text(copy.text)
                translated[i] = copy
            else
                translated[i] = L.text(row)
            end
        end
        local copy = table.clone(opts)
        if copy.title ~= nil then copy.title = L.text(copy.title) end
        if copy.on_select ~= nil then
            local callback = copy.on_select
            copy.on_select = function(i, _)
                local row = rows[i]
                callback(i, if type(row) == "table" then row.text else row)
            end
        end
        return base.menu(translated, copy)
    end
    return proxy
end

local function native_font()
    if font == nil then
        local ok, mod = pcall(require, "leonida_responder/langues/locale_font")
        font = if ok then mod(L) else false
    end
    return font
end

local function extended(text: string): boolean
    return string.find(text, "[\128-\255]") ~= nil
end

function L.install_kit(kit: any)
    if kit == nil or kit.draw == nil then return end
    local draw = kit.draw
    kit_draw = draw
    local custom = native_font()
    if custom then
        local begin = draw.begin_frame
        draw.begin_frame = function(dt)
            custom.begin_frame()
            return begin(dt)
        end
    end
    local original_text, original_measure = draw.text, draw.measure
    draw.text = function(text, x, y, opts)
        local translated = L.text(text)
        if extended(translated) then
            local custom = native_font()
            if custom then
                local w, h = custom.draw(draw, translated, x, y, opts or {})
                if w ~= nil then return w, h end
            end
        end
        return original_text(translated, x, y, opts)
    end
    draw.measure = function(text, size, face, tracking)
        local translated = L.text(text)
        if extended(translated) then
            local custom = native_font()
            if custom then return custom.measure(translated, size or 24, tracking or 0) end
        end
        return original_measure(translated, size, face, tracking)
    end
end

function L.flush_overlay()
    if font and kit_draw ~= nil then font.flush(kit_draw) end
end

L.overlay = {}
L.overlay.draw_rect = vise.ui.draw_rect
function L.overlay.draw_text(x, y, text, r, g, b, a)
    local translated = L.text(text)
    -- Latin-1 text is supported by the normal overlay font, which submits one
    -- text run. Reserve glyph images for Chinese; the native atlas still
    -- renders accented Latin correctly inside the game's UI.
    if active == "zh-CN" and extended(translated) then
        local custom = native_font()
        if custom then
            custom.overlay(translated, x, y, r, g, b, a)
            return
        end
    end
    vise.ui.draw_text(x, y, translated, r, g, b, a)
end

return L
