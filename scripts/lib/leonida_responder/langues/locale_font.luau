-- Noto Sans CJK glyphs in a mod-owned texture atlas. The regular VISE font
-- remains in use for ordinary ASCII text. No VISE library changes are needed.
return function(L: any)
    local data = require("leonida_responder/langues/locale_glyphs")
    local F = {}
    local pages, overlay_frame = {}, {}
    local directory = "leonida_responder/locale/"
    local function glyph(code: number): any
        return data.glyphs[code] or data.glyphs[63]
    end
    local function width(chars: { any }, scale: number, tracking: number): number
        local w = 0
        for _, ch in chars do w += glyph(ch[2])[8] * scale + tracking end
        return math.max(0, w - tracking)
    end
    function F.measure(text: string, size: number, tracking: number): number
        return width(L.characters(text), size / data.size, tracking)
    end
    local function picture(draw: any, index: number): any
        if pages[index] == nil then
            pages[index] = draw.picture(directory .. "atlas_" .. index .. ".png", "lp_locale_atlas_" .. index) or false
        end
        return pages[index]
    end
    function F.draw(draw: any, text: string, x: number, y: number, options: any): (number?, number?)
        local size = options.size or 24
        local scale, tracking = size / data.size, options.tracking or 0
        local content = if options.wrap then L.wrap(text, math.max(1, math.floor(options.wrap / (size * 0.55)))) else { text }
        local line_height = size * 1.22 + (options.line_gap or 0)
        local widest = 0
        local prepared = {}
        for _, line in content do
            local chars = L.characters(line)
            if options.max_width ~= nil and width(chars, scale, tracking) > options.max_width then
                chars = table.clone(chars)
                local dots = L.characters("...")
                local room = options.max_width - width(dots, scale, tracking)
                while #chars > 0 and width(chars, scale, tracking) > room do table.remove(chars) end
                for _, ch in dots do table.insert(chars, ch) end
            end
            local w = width(chars, scale, tracking)
            widest = math.max(widest, w)
            table.insert(prepared, { chars = chars, width = w })
        end
        if options.measure then return widest, #prepared * line_height - (options.line_gap or 0) end
        local overlay = draw.backend() == "overlay"
        for i, line in prepared do
            local pen = x - (if options.align == "center" then line.width / 2 elseif options.align == "right" then line.width else 0)
            local baseline = y + (i - 1) * line_height + size * 0.87
            for _, ch in line.chars do
                local g = glyph(ch[2])
                if g[4] > 0 and g[5] > 0 then
                    local gx, gy = pen + g[6] * scale, baseline + g[7] * scale
                    if overlay then
                        local code = if data.glyphs[ch[2]] ~= nil then ch[2] else 63
                        table.insert(overlay_frame, { code, gx, gy, g[4] * scale, g[5] * scale,
                            options.color or { 255, 255, 255, 1 } })
                    else
                        local atlas = picture(draw, g[1])
                        if not atlas then return nil, nil end
                        local uv = { g[2] / data.width, g[3] / data.height, (g[2] + g[4]) / data.width, (g[3] + g[5]) / data.height }
                        draw.image(atlas, gx, gy, g[4] * scale, g[5] * scale, options.color, uv)
                    end
                end
                pen += g[8] * scale + tracking
            end
        end
        return widest, #prepared * line_height - (options.line_gap or 0)
    end

    function F.begin_frame() overlay_frame = {} end
    function F.flush(draw: any)
        if draw.backend() ~= "overlay" then return end
        local sx = draw.state.screen_w / draw.width()
        local sy = draw.state.screen_h / draw.height()
        for _, piece in overlay_frame do
            local color = piece[6]
            vise.ui.draw_image(directory .. "glyphs/" .. tostring(piece[1]) .. ".png",
                piece[2] * sx, piece[3] * sy, piece[4] * sx, piece[5] * sy,
                color[1] / 255, color[2] / 255, color[3] / 255, color[4] or 1)
        end
    end

    -- VISE's overlay API does not expose a glyph-range setting. Using the same
    -- licensed glyph images here guarantees that the CJK responses are readable.
    function F.overlay(text: string, x: number, y: number, r: number, g: number, b: number, a: number)
        local scale = 17 / data.size
        local pen = x
        local baseline = y + 15
        for _, ch in L.characters(text) do
            local code = if data.glyphs[ch[2]] ~= nil then ch[2] else 63
            local shape = glyph(code)
            if shape[4] > 0 and shape[5] > 0 then
                vise.ui.draw_image(directory .. "glyphs/" .. tostring(code) .. ".png",
                    pen + shape[6] * scale, baseline + shape[7] * scale,
                    shape[4] * scale, shape[5] * scale, r, g, b, a)
            end
            pen += shape[8] * scale
        end
    end
    return F
end
