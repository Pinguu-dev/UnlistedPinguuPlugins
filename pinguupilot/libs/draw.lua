local D = {}

local CACHE_MAX = 600

local cache, cached = {}, 0

function D.faded(c, a)
    return { c[1], c[2], c[3], a }
end

local function remember(key, value)
    if cached >= CACHE_MAX then cache, cached = {}, 0 end
    cache[key] = value
    cached += 1
    return value
end

local function key_of(kind, text, width, opts)
    return kind .. "|" .. math.floor(width) .. "|" .. (opts.size or 0) .. "|" .. (opts.font or "") .. "|" .. text
end

function D.fit(p, text, width, opts)
    local key = key_of("fit", text, width, opts)
    if cache[key] then return cache[key] end
    if p:measure(text, opts) <= width then return remember(key, text) end
    local short = text
    while #short > 1 do
        short = short:gsub("[^\128-\191][\128-\191]*$", "")
        if p:measure(short .. "...", opts) <= width then return remember(key, short .. "...") end
    end
    return remember(key, "")
end

function D.wrap(p, text, width, lines, opts)
    local key = key_of("wrap" .. lines, text, width, opts)
    if cache[key] then return cache[key] end
    local out, line = {}, ""
    for word in text:gmatch("%S+") do
        local longer = line == "" and word or line .. " " .. word
        if line == "" or #out == lines - 1 or p:measure(longer, opts) <= width then
            line = longer
        else
            out[#out + 1] = line
            line = word
        end
    end
    out[#out + 1] = line
    for i, l in ipairs(out) do out[i] = D.fit(p, l, width, opts) end
    return remember(key, out)
end

function D.inside(p, x, y, w, h)
    local mx, my = p:mouse()
    return mx ~= nil and mx >= x and mx < x + w and my >= y and my < y + h
end

function D.switch(p, x, y, on, theme)
    if on then
        p:rect(x, y, 34, 18, { gradient = { theme.accent, theme.accent2 }, rounding = 9 })
    else
        p:rect(x, y, 34, 18, { color = D.faded(theme.muted, 70), rounding = 9 })
    end
    p:circle(x + (on and 25 or 9), y + 9, 6, { color = { 255, 255, 255, on and 255 or 190 } })
end

return D
