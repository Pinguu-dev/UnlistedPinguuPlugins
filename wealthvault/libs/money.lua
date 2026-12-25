local Money = { divine = nil, exalted = nil }

local function grouped(n)
    local s = tostring(math.floor(n + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

Money.grouped = grouped

local function digits(v)
    if v >= 100 then return grouped(v) end
    return string.format(v >= 10 and "%.1f" or "%.2f", v)
end

function Money.text(chaos)
    local a = math.abs(chaos)
    if Money.divine and a >= Money.divine * 0.995 then return digits(a / Money.divine) .. " div" end
    if Money.exalted then return digits(a / Money.exalted) .. " ex" end
    return digits(a) .. " chaos"
end

function Money.signed(chaos)
    return (chaos < 0 and "-" or "+") .. Money.text(chaos)
end

function Money.percent(share)
    local v = share * 100
    return (v < 0 and "-" or "+") .. string.format(math.abs(v) >= 10 and "%.0f" or "%.1f", math.abs(v)) .. " %"
end

return Money
