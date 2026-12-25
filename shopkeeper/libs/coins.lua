local Coins = {}

local ORDER = { "divine", "chaos", "exalted" }
local SHORT = { divine = "div", chaos = "chaos", exalted = "ex" }
local CLOSE = 0.07
local STALE_MS = 30000

local by_code, values = nil, {}
local values_at = -math.huge

function Coins.code(code)
    if not by_code then
        local ok, list = pcall(core.merchant.currency_codes)
        if not ok or type(list) ~= "table" or #list == 0 then return nil end
        by_code = {}
        for _, c in ipairs(list) do by_code[c.code] = c end
    end
    return by_code[code]
end

function Coins.value(code)
    local now = core.get_update_time()
    if now - values_at > STALE_MS then values, values_at = {}, now end
    if values[code] == nil then
        local c = Coins.code(code)
        local ok, p = pcall(core.economy.get_price, c and c.id or "")
        values[code] = c and ok and type(p) == "table" and p.chaos and p.chaos > 0 and p.chaos or false
    end
    return values[code] or nil
end

function Coins.ready()
    for _, code in ipairs(ORDER) do
        if not Coins.value(code) then return false end
    end
    return true
end

function Coins.worth(amount, code)
    local v = amount and code and Coins.value(code)
    return v and amount * v or nil
end

local function cheapest()
    return ORDER[#ORDER]
end

function Coins.nice(chaos)
    for _, code in ipairs(ORDER) do
        local n = chaos / Coins.value(code)
        local r = math.floor(n + 0.5)
        if code == cheapest() then return math.max(1, r), code end
        if r >= 1 and math.abs(r - n) / n <= CLOSE then return r, code end
    end
end

function Coins.below(chaos, floor)
    for _, code in ipairs(ORDER) do
        local v = Coins.value(code)
        local n = math.floor(chaos / v + 1e-6)
        if n >= 1 and n * v >= floor * 0.999 and (code == cheapest() or n * v >= chaos * (1 - CLOSE)) then return n, code end
    end
    return nil
end

function Coins.cycle(code)
    return ORDER[(table.find(ORDER, code) or #ORDER) % #ORDER + 1]
end

function Coins.text(amount, code)
    if not amount or not code then return "no price" end
    local c = Coins.code(code)
    local n = amount == math.floor(amount) and string.format("%d", amount) or string.format("%.2f", amount)
    return n .. " " .. (SHORT[code] or c and c.name or code)
end

function Coins.sum(chaos)
    local v = Coins.value("divine")
    if v and chaos >= v then return string.format(chaos >= v * 10 and "%.0f div" or "%.1f div", chaos / v) end
    if chaos >= 1 then return string.format("%.0f chaos", chaos) end
    local e = Coins.value("exalted")
    return e and string.format("%.0f ex", chaos / e) or "0"
end

return Coins
