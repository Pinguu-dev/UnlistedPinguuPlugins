local Coins = {}

local STALE_MS = 30000
local by_code, values = nil, {}
local values_at = -math.huge

local function id_of(code)
    if not by_code then
        local ok, list = pcall(core.merchant.currency_codes)
        if not ok or type(list) ~= "table" or #list == 0 then return nil end
        by_code = {}
        for _, c in ipairs(list) do by_code[c.code] = c.id end
    end
    return by_code[code]
end

function Coins.value(code)
    local now = core.get_update_time()
    if now - values_at > STALE_MS then values, values_at = {}, now end
    if values[code] == nil then
        local id = id_of(code)
        local ok, p = pcall(core.economy.get_price, id or "")
        values[code] = id and ok and type(p) == "table" and p.chaos and p.chaos > 0 and p.chaos or false
    end
    return values[code] or nil
end

function Coins.ready()
    return Coins.value("divine") ~= nil and Coins.value("exalted") ~= nil
end

function Coins.worth(amount, code)
    local v = amount and code and Coins.value(code)
    return v and amount * v or nil
end

local function short(n)
    if n >= 10000 then return string.format("%.1fk", n / 1000) end
    if n >= 100 then return string.format("%.0f", n) end
    return (string.format(n >= 10 and "%.1f" or "%.2f", n):gsub("0+$", ""):gsub("%.$", ""))
end

function Coins.split(chaos)
    local divine, exalted = Coins.value("divine"), Coins.value("exalted")
    if divine and chaos >= divine then return short(chaos / divine), "div" end
    if exalted then return chaos / exalted < 1 and "< 1" or short(chaos / exalted), "ex" end
    return short(chaos), "chaos"
end

function Coins.text(chaos)
    local n, unit = Coins.split(chaos)
    return n .. " " .. unit
end

function Coins.exalted(chaos)
    local exalted = Coins.value("exalted")
    return exalted and short(chaos / exalted) .. " ex" or nil
end

return Coins
