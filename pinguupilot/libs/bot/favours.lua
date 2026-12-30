local Items = require("bot.items")
local Store = require("bot.store")
local King = require("bot.king")

local F = {}

local KEY = "ritual_favours"
local REFRESH_MS = 2000
local EMPTY_MS = 10000
local NOT_FOR_SALE = 0xffff

local kit = require("kit")
local data = nil
local refresh_at = -math.huge
local empty_since = nil
local visit = nil
local char = nil

local function load()
    if data then return data end
    local saved = core.storage.get(KEY)
    data = type(saved) == "table" and saved or {}
    return data
end

local function save()
    core.storage.set(KEY, load())
end

local function player_name()
    local me = core.object_manager.get_local_player()
    local name = me and me:get_name()
    if type(name) == "string" and name ~= "" then
        if name ~= char then empty_since = nil end
        char = name
        return name
    end
    return nil
end

local function mine()
    local name = char or player_name() or core.storage.get("bot_char")
    if type(name) ~= "string" then return nil end
    local all = load()
    if not all[name] then all[name] = { deferred = {}, costs = {} } end
    return all[name]
end

local function key_of(item)
    return tostring(item.id or item.name) .. "|" .. tostring(item.unique_name or "")
end

local function dearest_first(a, b)
    if a.ex ~= b.ex then return a.ex > b.ex end
    return a.name < b.name
end

local function same(a, b)
    if #a ~= #b then return false end
    for i, x in ipairs(a) do
        local y = b[i]
        if x.name ~= y.name or x.stack ~= y.stack or x.tribute ~= y.tribute or x.ex ~= y.ex then return false end
    end
    return true
end

function F.refresh(now)
    if now - refresh_at < REFRESH_MS then return end
    refresh_at = now
    if core.get_stage() ~= core.stage.IN_GAME or not player_name() then
        empty_since = nil
        return
    end
    local ok, list = pcall(core.league.ritual.get_deferred)
    if not ok or type(list) ~= "table" then
        empty_since = nil
        return
    end
    local m = mine()
    if #list > 0 then
        empty_since = nil
    else
        empty_since = empty_since or now
        if #m.deferred == 0 or now - empty_since < EMPTY_MS then return end
    end
    local rows = {}
    for i, item in ipairs(list) do
        rows[i] = {
            name = tostring(item.unique_name or item.name), stack = tonumber(item.stack) or 1, visual_id = item.visual_id,
            ex = Items.value_ex(item) or 0, div = Items.value(item) or 0, tribute = m.costs[key_of(item)],
        }
    end
    table.sort(rows, dearest_first)
    if same(rows, m.deferred) then return end
    m.deferred = rows
    save()
end

function F.note_deferred(item, cost)
    local m = mine()
    if not m or not item then return end
    m.costs[key_of(item)] = cost
    refresh_at = -math.huge
    save()
end

local SEEN = "#seen"

function F.seen()
    local all = load()
    all[SEEN] = all[SEEN] or {}
    return all[SEEN]
end

function F.note_prices(offers)
    local m = mine()
    if not m then return end
    local changed = false
    local seen = F.seen()
    for _, o in ipairs(offers) do
        local cost, key = tonumber(o.cost), o.item and key_of(o.item)
        local name = o.item and (o.item.unique_name or o.item.name)
        local full = tonumber(o.original) or cost
        if name and full and full ~= NOT_FOR_SALE and seen[name] ~= full then
            seen[name] = full
            changed = true
        end
        if key and m.costs[key] and cost and cost ~= NOT_FOR_SALE and m.costs[key] ~= cost then
            m.costs[key] = cost
            changed = true
        end
    end
    if changed then save() end
end

function F.note_bought(map, loot, tribute)
    local m = mine()
    if not m then return end
    if visit ~= map or not m.bought then
        visit = map
        m.bought = { map = tostring(map and map.name or "?"), at = os.time(), items = {} }
    end
    m.bought.at = os.time()
    table.insert(m.bought.items, { name = loot.name, stack = loot.stack, visual_id = loot.visual_id, ex = loot.value_ex, div = loot.value, tribute = tribute })
    table.sort(m.bought.items, dearest_first)
    save()
end

local function money(div, ex)
    if div >= 1 then return string.format("%.1f div", div) end
    if ex >= 10 then return string.format("%.0f ex", ex) end
    if ex > 0 then return string.format("%.1f ex", ex) end
    return "no price"
end

local function sum(rows)
    local div, ex, tribute = 0, 0, 0
    for _, r in ipairs(rows) do
        div += r.div
        ex += r.ex
        tribute += r.tribute or 0
    end
    return div, ex, tribute
end

local function count(n)
    return n .. (n == 1 and " item" or " items")
end

function F.deferred()
    local m = mine()
    local rows = m and m.deferred or {}
    if #rows == 0 then return rows, nil end
    local div, ex = sum(rows)
    return rows, count(#rows) .. (ex > 0 and ", worth " .. money(div, ex) or "")
end

function F.bought()
    local m = mine()
    local b = m and m.bought
    if not b then return {}, nil end
    local div, ex, tribute = sum(b.items)
    return b.items, string.format("%s in %s: %s for %d tribute%s", os.date("%d.%m. %H:%M", b.at), b.map, count(#b.items), tribute, ex > 0 and ", worth " .. money(div, ex) or "")
end

function F.detail(r)
    local worth = money(r.div, r.ex)
    return r.tribute and r.tribute > 0 and string.format("%d tribute   %s", r.tribute, worth) or worth
end

local function draw_rows(id, rows, limit)
    for i = 1, math.min(limit, #rows) do
        local r = rows[i]
        kit.item(id .. i, (r.stack > 1 and r.stack .. "x " or "") .. r.name, { image = Items.icon(r), icon = "gem", detail = F.detail(r) })
    end
    if #rows > limit then kit.text("and " .. #rows - limit .. " more", { muted = true }) end
end

local function draw_deferred(limit)
    kit.section("Deferred")
    local rows, line = F.deferred()
    if not line then
        kit.text("Nothing is deferred right now.", { muted = true })
        return
    end
    kit.text(line .. ". They come back in later Rituals.", { muted = true })
    draw_rows("deferred", rows, limit)
end

local function draw_bought(limit)
    kit.section("Bought last time")
    local rows, line = F.bought()
    if not line then
        kit.text("Nothing yet. After the next Ritual you see it here.", { muted = true })
        return
    end
    kit.text(line, { muted = true })
    draw_rows("bought", rows, limit)
end

function F.wanted()
    local strategy = Store.module("device").strategy
    if strategy == "Ritual Farmer" or strategy == King.NAME then return true end
    local m = mine()
    return m ~= nil and (#m.deferred > 0 or m.bought ~= nil)
end

function F.card(limit, wide)
    F.refresh(core.get_update_time())
    if not F.wanted() then return end
    kit.card("Ritual favours", function()
        if not wide then
            draw_deferred(limit)
            draw_bought(limit)
            return
        end
        kit.columns({ 1, 1 }, function(col)
            if col == 1 then draw_deferred(limit) else draw_bought(limit) end
        end)
    end)
end

return F
