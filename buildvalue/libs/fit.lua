local MAX = 600
local cache, size = {}, 0

local function cut_to(p, text, width, opts)
    if p:measure(text, opts) <= width then return text end
    local n = utf8.len(text) or 0
    while n > 1 do
        n -= 1
        local cut = text:sub(1, utf8.offset(text, n + 1) - 1) .. "…"
        if p:measure(cut, opts) <= width then return cut end
    end
    return ""
end

return function(p, text, width, opts)
    local key = text .. "|" .. math.floor(width) .. "|" .. (opts.size or 0) .. (opts.font or "")
    local hit = cache[key]
    if hit then return hit end
    if size >= MAX then cache, size = {}, 0 end
    hit = cut_to(p, text, width, opts)
    cache[key] = hit
    size += 1
    return hit
end
