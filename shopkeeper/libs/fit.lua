return function(p, text, width, opts)
    if p:measure(text, opts) <= width then return text end
    local n = utf8.len(text) or 0
    while n > 1 do
        n -= 1
        local cut = text:sub(1, utf8.offset(text, n + 1) - 1) .. "…"
        if p:measure(cut, opts) <= width then return cut end
    end
    return ""
end
