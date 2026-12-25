local Groups = require("groups")
local Money = require("money")

local V = {
    ready = false, items = {}, groups = {}, total = 0, count = 0, unpriced = 0, week = {}, up = {}, down = {}, sell = {}, league = nil,
    opened_at = nil, busy = nil, maps = { ready = 0, plain = 0, best = 0 }, bag = 0, missing = 0, problem = nil, updated = nil, history = {},
}

local BAG = "bag"
local SLICE = 0.002
local STATES_MS, IDLE_STATES_MS = 2000, 60000
local LOAD_MS = 250
local LOAD_TRIES = 8
local STATUS_MS = 1000
local SNAPSHOT_S = 600
local HISTORY_MAX = 600
local DAY = 86400
local PAIR_DEPTH = 3
local HOT, FALLING = 1.15, 0.88

local pages, dirty, names = {}, { [BAG] = true }, {}
local lines, lines_by_name = {}, {}
local states_at, status_at, load_at = -math.huge, -math.huge, -math.huge
local revision = nil
local changed = false
local tries = {}
local missing = {}
local saved = nil
local known = false

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

function V.setup(history)
    saved = history
end

local function all_dirty()
    for record in pairs(pages) do dirty[record] = true end
    dirty[BAG] = true
end

local function read_lines()
    local r = call(core.economy.get_exchange_lines)
    if type(r) ~= "table" then return end
    lines, lines_by_name = {}, {}
    for _, l in ipairs(r.lines) do
        if l.id then lines[l.id] = l end
        lines_by_name[l.name] = l
    end
end

local function read_status(now)
    if now - status_at < STATUS_MS then return end
    status_at = now
    local s = call(core.economy.get_status)
    if type(s) ~= "table" or (s.prices or 0) == 0 or not s.divine_chaos then
        V.problem = "Waiting for market prices"
        return
    end
    V.problem = nil
    if V.league ~= s.league then
        if V.league then pages, dirty, known = {}, { [BAG] = true }, false end
        states_at = V.league and -math.huge or states_at
        V.league = s.league
        V.history = saved.list(s.league)
    end
    local latest = call(core.economy.get_price_revision)
    if latest ~= revision then
        revision = latest
        Money.divine, Money.exalted = s.divine_chaos, s.exalted_chaos
        read_lines()
        all_dirty()
    end
end

local function read_states(now, visible)
    if now - states_at < (visible and STATES_MS or IDLE_STATES_MS) then return end
    states_at = now
    local states = call(core.stash.get_tab_state)
    if type(states) ~= "table" or #states == 0 then return end
    known = true
    local seen, parents = { [BAG] = true }, {}
    missing = {}
    for _, s in ipairs(states) do parents[s.record] = s.name end
    for _, s in ipairs(states) do
        seen[s.record] = true
        names[s.record] = s.parent and parents[s.parent] or s.name
        if s.loaded then
            if not pages[s.record] then dirty[s.record] = true end
        elseif (tries[s.record] or 0) < LOAD_TRIES then
            missing[#missing + 1] = s.record
        end
    end
    V.missing = #missing
    for record in pairs(pages) do
        if not seen[record] then
            pages[record], dirty[record] = nil, nil
            changed = true
        end
    end
end

local function load_missing(now)
    if #missing == 0 or now - load_at < LOAD_MS then return end
    load_at = now
    local record = table.remove(missing)
    local _, why = call(core.stash.load_tab, { record = record })
    tries[record] = why == "not_loadable" and LOAD_TRIES or (tries[record] or 0) + 1
end

local function read_page(record)
    local rows = nil
    if record == BAG then rows = call(core.inventory.get_items, "main") else rows = call(core.stash.get_items, { record = record }) end
    if type(rows) ~= "table" then return end
    local page = {}
    for _, row in ipairs(rows) do
        local p = call(core.economy.get_price, row)
        local line = row.rarity ~= "unique" and (lines[row.id] or lines_by_name[row.name]) or nil
        local tier = tonumber(tostring(row.id):match("MapKeyTier(%d+)"))
        local unique = row.rarity == "unique" and row.unique_name or nil
        page[#page + 1] = {
            tier = tier, rolled = tier and row.rarity == "rare",
            key = tostring(row.id) .. "|" .. tostring(unique or ""), id = row.id, name = tostring(unique or row.name), stack = row.stack or 1, visual_id = row.visual_id,
            chaos = p and p.total or nil, group = Groups.of(row, p and p.kind, line), line = line, tab = record == BAG and "Inventory" or names[record],
        }
    end
    pages[record] = page
    changed = true
end

local function trend(line, day, depth)
    if not line or line.id == "Metadata/Items/Currency/CurrencyModValues" or depth > PAIR_DEPTH then return 1 end
    local now, then_ = 100 + (line.change or 0), line.spark and line.spark[day]
    if not then_ or now < 1 then return 1 end
    return math.max(0, 100 + then_) / now * trend(lines[line.pair_id], day, depth + 1)
end

local function days()
    local n = 0
    for _, l in pairs(lines) do n = math.max(n, l.spark and #l.spark or 0) end
    return n
end

local function advice(it)
    if not it.trend or it.chaos < Money.divine * 0.1 and it.chaos < V.total * 0.01 then return nil end
    local n = #it.trend
    if n < 4 then return nil end
    local top = 0
    for _, t in ipairs(it.trend) do top = math.max(top, t) end
    if it.growth >= HOT and it.trend[n] >= top * 0.95 then return "Up " .. Money.percent(it.growth - 1):sub(2) .. " and at its weekly high" end
    local falling = it.trend[n] < it.trend[n - 1] and it.trend[n - 1] < it.trend[n - 2]
    if it.growth <= FALLING and falling then return "Down " .. Money.percent(it.growth - 1):sub(2) .. " and still falling" end
    return nil
end

local function add_up()
    changed = false
    local by_key, items, by_group = {}, {}, {}
    local total, count, unpriced = 0, 0, 0
    local maps = { ready = 0, plain = 0, best = 0 }
    for _, page in pairs(pages) do
        for _, e in ipairs(page) do
            count += 1
            if e.rolled then
                maps.ready += 1
                maps.best = math.max(maps.best, e.tier)
            elseif e.tier then
                maps.plain += 1
            end
            if not e.chaos then
                unpriced += 1
            else
                local it = by_key[e.key]
                if not it then
                    it = { key = e.key, id = e.id, name = e.name, visual_id = e.visual_id, group = e.group, line = e.line, stack = 0, chaos = 0, tabs = {}, best = 0 }
                    by_key[e.key] = it
                    items[#items + 1] = it
                end
                it.stack += e.stack
                it.chaos += e.chaos
                it.tabs[e.tab] = (it.tabs[e.tab] or 0) + e.chaos
                if it.tabs[e.tab] > it.best then it.best, it.tab = it.tabs[e.tab], e.tab end
                total += e.chaos
                by_group[e.group] = (by_group[e.group] or 0) + e.chaos
            end
        end
    end
    table.sort(items, function(a, b)
        if a.chaos ~= b.chaos then return a.chaos > b.chaos end
        return a.key < b.key
    end)
    V.total, V.count, V.unpriced, V.items = total, count, unpriced, items
    V.maps, V.bag = maps, #(pages[BAG] or {})

    local week, n = {}, days()
    for d = 1, n do week[d] = 0 end
    local movers = {}
    for _, it in ipairs(items) do
        if it.line and it.line.spark and #it.line.spark == n and n > 1 then
            it.trend = {}
            for d = 1, n do it.trend[d] = trend(it.line, d, 0) end
            it.growth = it.trend[1] > 0 and 1 / it.trend[1] or 1
            it.delta = it.chaos * (1 - it.trend[1])
            it.advice = advice(it)
            movers[#movers + 1] = it
        end
        for d = 1, n do week[d] += it.chaos * (it.trend and it.trend[d] or 1) end
    end
    V.week = week
    table.sort(movers, function(a, b) return a.delta > b.delta end)
    V.up, V.down, V.sell = {}, {}, {}
    for _, it in ipairs(movers) do
        if it.delta > 0 then V.up[#V.up + 1] = it end
    end
    for i = #movers, 1, -1 do
        if movers[i].delta < 0 then V.down[#V.down + 1] = movers[i] end
    end
    for _, it in ipairs(items) do
        if it.advice then V.sell[#V.sell + 1] = it end
    end

    V.groups = {}
    for _, g in ipairs(Groups.LIST) do
        if (by_group[g.key] or 0) > 0 then V.groups[#V.groups + 1] = { key = g.key, label = g.label, color = g.color, chaos = by_group[g.key], share = by_group[g.key] / total } end
    end
    table.sort(V.groups, function(a, b) return a.chaos > b.chaos end)
end

local function remember()
    if not V.league or V.total <= 0 then return end
    local time = core.get_utc_time().epoch
    local list = V.history
    local last, before = list[#list], list[#list - 1]
    local point = { time, V.total / Money.divine }
    if last and before and last[1] - before[1] < SNAPSHOT_S then
        list[#list] = point
    elseif not last or time - last[1] >= 1 then
        list[#list + 1] = point
    end
    if #list > HISTORY_MAX then
        local kept = {}
        for i, p in ipairs(list) do
            if i > HISTORY_MAX / 2 or i % 2 == 1 then kept[#kept + 1] = p end
        end
        table.clear(list)
        for i, p in ipairs(kept) do list[i] = p end
    end
    saved.store(V.league, list)
end

function V.since_yesterday()
    local time = core.get_utc_time().epoch
    local found = nil
    for _, p in ipairs(V.history) do
        if time - p[1] >= DAY then found = p end
    end
    return found and V.total - found[2] * Money.divine or nil
end

function V.stash_changed(record)
    dirty[record] = true
end

function V.bag_changed()
    dirty[BAG] = true
end

function V.refresh()
    states_at, tries = -math.huge, {}
    all_dirty()
    V.opened_at = nil
end

function V.tick(now, visible)
    read_status(now)
    if V.problem then return end
    read_states(now, visible)
    if visible then load_missing(now) end
    local start = os.clock()
    while true do
        local record = next(dirty)
        if record == nil then break end
        dirty[record] = nil
        read_page(record)
        if os.clock() - start > SLICE then break end
    end
    if not known then return end
    if next(dirty) ~= nil or visible and #missing > 0 then
        V.busy = "Counting your treasure"
        return
    end
    V.busy = nil
    if changed then
        add_up()
        V.updated = now
        if #missing == 0 then remember() end
    end
    V.ready = true
    if not V.opened_at and visible then V.opened_at = now end
end

return V
