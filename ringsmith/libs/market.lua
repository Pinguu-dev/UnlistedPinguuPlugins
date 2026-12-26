local Market = {}

local DIVINE = "Metadata/Items/Currency/CurrencyModValues"
local CHAOS = "Metadata/Items/Currency/CurrencyRerollRare"
local EXALTED = "Metadata/Items/Currency/CurrencyAddModToRare"
local LINES_MS, RETRY_MS, OWNED_MS, OWNED_MAX_MS = 900000, 2000, 400, 30000
Market.FIAT = { DIVINE, CHAOS, EXALTED }
Market.SHORT = { [DIVINE] = "div", [CHAOS] = "chaos", [EXALTED] = "ex" }
Market.items, Market.owned = {}, {}
Market.ready, Market.priced = false, false

local lines_at, try_at = -math.huge, -math.huge
local owned_at, dirty = -math.huge, true

local function catalog()
    local list = core.exchange.currencies({ enabled = true })
    if not list or #list == 0 then return end
    for _, c in ipairs(list) do Market.items[c.id] = { id = c.id, name = c.name, fee = c.fee or 0 } end
    Market.ready = true
end

local function prices(now)
    if now - lines_at < LINES_MS or now - try_at < RETRY_MS then return end
    try_at = now
    local r = core.economy.get_exchange_lines()
    if not r then return end
    lines_at = now
    for _, l in ipairs(r.lines) do
        local it = l.id and Market.items[l.id]
        if it then it.chaos = l.chaos end
    end
    if Market.items[CHAOS] then Market.items[CHAOS].chaos = 1 end
    Market.priced = true
end

local function count(now)
    local age = now - owned_at
    if age < OWNED_MS or not dirty and age < OWNED_MAX_MS then return end
    owned_at, dirty = now, false
    local owned = {}
    local function add(rows)
        for _, r in ipairs(rows or {}) do
            if r.id then owned[r.id] = (owned[r.id] or 0) + (r.stack or 1) end
        end
    end
    add(core.inventory.get_item_rows("main"))
    add(core.stash.get_loaded_items({ light = true }))
    Market.owned = owned
end

function Market.touch()
    dirty = true
end

function Market.tick(now)
    if not Market.ready then
        if now - try_at >= RETRY_MS then
            try_at = now
            catalog()
            if Market.ready then try_at = -math.huge end
        end
        return
    end
    prices(now)
    count(now)
end

function Market.have(id)
    return Market.owned[id] or 0
end

function Market.value(id, n)
    local it = Market.items[id]
    return it and it.chaos and it.chaos * n or nil
end

function Market.is_fiat(id)
    return Market.SHORT[id] ~= nil
end

function Market.number(v)
    if v >= 1e6 then return string.format("%.2fm", v / 1e6) end
    if v >= 100 then
        local s = string.format("%d", math.floor(v + 0.5))
        return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
    end
    local s = string.format(v >= 10 and "%.1f" or v >= 0.1 and "%.2f" or "%.4f", v)
    return (s:gsub("0+$", ""):gsub("%.$", ""))
end

function Market.money(chaos)
    if not chaos then return "no price" end
    local div, ex = Market.value(DIVINE, 1), Market.value(EXALTED, 1)
    if div and chaos >= div then return Market.number(chaos / div) .. " div" end
    if ex and chaos < 1 then return Market.number(chaos / ex) .. " ex" end
    return Market.number(chaos) .. " chaos"
end

return Market
