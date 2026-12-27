local Market = {}

local DIVINE = "Metadata/Items/Currency/CurrencyModValues"
local CHAOS = "Metadata/Items/Currency/CurrencyRerollRare"
local EXALTED = "Metadata/Items/Currency/CurrencyAddModToRare"
local LINES_MS, RETRY_MS, OWNED_MS, OWNED_MAX_MS = 900000, 2000, 300, 30000
local LOSS, SPREAD, ROUND = 0.97, 0.96, 0.9
local LIVELY = 150
local GROUPS = {
    { "Currency", "Currency" }, { "Conquerors", "Conquerors" }, { "Essences", "Essences" }, { "Runes", "Runes" }, { "Delirium", "Delirium" },
    { "Abyss", "Abyss" }, { "Ritual", "Ritual" }, { "Breach", "Breach" }, { "Expedition", "Expedition" }, { "Incursion", "Incursion" },
    { "SoulCore", "Soul Cores" }, { "Idol", "Idols" }, { "Fragments", "Fragments" }, { "UncutGems", "Uncut Gems" }, { "Gems", "Lineage Gems" },
}

Market.FIAT = { DIVINE, CHAOS, EXALTED }
Market.SHORT = { [DIVINE] = "div", [CHAOS] = "chaos", [EXALTED] = "ex" }
Market.items, Market.list, Market.groups = {}, {}, {}
Market.owned, Market.mine, Market.wealth = {}, {}, 0
Market.popular, Market.rising = {}, {}
Market.ready, Market.priced, Market.rev = false, false, 0

local lines_at, try_at = -math.huge, -math.huge
local owned_at, dirty = -math.huge, true

local function by_value(a, b)
    if a.worth ~= b.worth then return a.worth > b.worth end
    return a.name < b.name
end

local function catalog()
    local list = core.exchange.currencies({ enabled = true })
    if not list or #list == 0 then return end
    local members = {}
    for _, c in ipairs(list) do
        if not Market.items[c.id] then
            local it = { id = c.id, name = c.name, group = c.category or "Other", fee = c.fee or 0, low = c.name:lower():gsub("['’]", ""), spark = {}, volume = 0, change = 0 }
            Market.items[c.id] = it
            Market.list[#Market.list + 1] = it
            members[it.group] = members[it.group] or {}
            table.insert(members[it.group], it)
        end
    end
    local seen = {}
    for _, g in ipairs(GROUPS) do
        seen[g[1]] = true
        if members[g[1]] then Market.groups[#Market.groups + 1] = { label = g[2], list = members[g[1]] } end
    end
    for key, group in pairs(members) do
        if not seen[key] then Market.groups[#Market.groups + 1] = { label = key, list = group } end
    end
    Market.ready = true
    Market.rev += 1
end

local function prices(now)
    if now - lines_at < LINES_MS or now - try_at < RETRY_MS then return end
    try_at = now
    local r = core.economy.get_exchange_lines()
    if not r then return end
    lines_at = now
    for _, l in ipairs(r.lines) do
        local it = l.id and Market.items[l.id]
        if it then
            it.chaos, it.spark, it.volume, it.change, it.pair = l.chaos, l.spark or {}, l.volume or 0, l.change or 0, l.pair_id
        end
    end
    for _, it in ipairs(Market.list) do
        if not it.chaos then
            local p = core.economy.get_price(it.id)
            it.chaos = p and p.chaos > 0 and p.chaos or nil
        end
    end
    local chaos = Market.items[CHAOS]
    if chaos then chaos.chaos = 1 end
    for _, g in ipairs(Market.groups) do
        for _, it in ipairs(g.list) do
            if not g.face or it.volume > g.face.volume then g.face = it end
        end
    end
    Market.popular, Market.rising = {}, {}
    for _, it in ipairs(Market.list) do
        if it.volume > 0 then Market.popular[#Market.popular + 1] = it end
        if it.volume > LIVELY and it.change > 0 then Market.rising[#Market.rising + 1] = it end
    end
    table.sort(Market.popular, function(a, b) return a.volume > b.volume end)
    table.sort(Market.rising, function(a, b) return a.change > b.change end)
    Market.priced, dirty = true, true
    Market.rev += 1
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
    local mine, wealth = {}, 0
    for id, n in pairs(owned) do
        local it = Market.items[id]
        if it then
            it.worth = (it.chaos or 0) * n
            wealth += it.worth
            mine[#mine + 1] = it
        end
    end
    table.sort(mine, by_value)
    Market.owned, Market.mine, Market.wealth = owned, mine, wealth
    Market.rev += 1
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

local function index(id, back, depth)
    if id == DIVINE then return 1 end
    local it = Market.items[id]
    local s = it and it.spark
    if not s or #s <= back or not it.pair or depth > 2 then return nil end
    local base = index(it.pair, back, depth + 1)
    return base and base * math.max(1 + s[#s - back] / 100, 0.001) / math.max(1 + s[#s] / 100, 0.001)
end

function Market.history(pay, get)
    local a, b = Market.value(pay, 1), Market.value(get, 1)
    if not a or not b or b <= 0 then return nil end
    local out = {}
    for back = 6, 0, -1 do
        local x, y = index(pay, back, 0), index(get, back, 0)
        if x and y then out[#out + 1] = a / b * x / y end
    end
    return #out > 1 and out or nil
end

function Market.payout(id, n)
    local total = Market.value(id, n)
    local it = Market.items[id]
    local order = { it and it.pair, DIVINE, CHAOS, EXALTED }
    if not (it and it.pair) then order = Market.FIAT end
    local best, most = nil, -1
    for _, f in ipairs(order) do
        local unit = Market.value(f, 1)
        if f ~= id and Market.is_fiat(f) then
            if not total or not unit then
                best = best or f
            else
                local v = total / unit * SPREAD
                if v >= 1 and math.floor(v) / v >= LOSS then return f end
                if math.floor(v) * unit > most then best, most = f, math.floor(v) * unit end
            end
        end
    end
    return best
end

function Market.purse(id, n)
    local need = Market.value(id, n)
    local best, most, close, fit = nil, -1, nil, 0
    for _, f in ipairs(Market.FIAT) do
        local unit = Market.value(f, 1)
        if f ~= id and unit then
            local held = Market.have(f)
            local v = need and need / unit
            if v and held >= math.ceil(v) then
                local part = v / math.ceil(v)
                if part >= ROUND then return f end
                if part > fit then close, fit = f, part end
            end
            if held * unit > most then best, most = f, held * unit end
        end
    end
    return close or best
end

return Market
