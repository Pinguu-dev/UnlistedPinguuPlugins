local Act = require("bot.act")
local Leveling = require("bot.leveling")

local M = {
    id = "flasks",
    name = "Buying flasks",
    icon = "flask-conical",
    scope = "town",
    text = "Buys better life and mana flasks from the merchants in the campaign and puts them on.",
    defaults = { enabled = true },
}

local LEVELS = { 1, 4, 10, 16, 23, 30, 40, 50, 60 }
local KINDS = {
    { id = "Life", slot = "Flask1:0", x = 0 },
    { id = "Mana", slot = "Flask1:1", x = 1 },
}
local SELLERS = { "Four_Act1/Una", "Act2/MarakethMystic", "Part2/MarakethMystic", "Four_Act3/Servi", "VaalTimeScientist" }
local SELLER_BONUS = 100000
local RANGE = 400
local SEARCH_MS = 5000
local STOCK_MS = 3000
local ARRIVE_MS = 3000
local TALK_MS = 6000
local SELLER_MS = 15000
local TRIES = 3
local SPEND = 0.1

local asked = {}

local function fresh()
    return { visited = {}, blocked = {}, tries = 0 }
end

local st = fresh()

local function tier(row, kind)
    if not row then return 0 end
    return tonumber(tostring(row.id):match("FourFlask" .. kind.id .. "(%d+)$")) or 0
end

function M.best_tier(level)
    local best = 0
    for i, from in ipairs(LEVELS) do
        if from <= level then best = i end
    end
    return best
end

local function worn(kind)
    for _, row in ipairs(core.inventory.get_items("flasks") or {}) do
        if row.x == kind.x then return row end
    end
    return nil
end

local function fixed(kind, row, level)
    return row ~= nil and (row.rarity == "unique" or Leveling.fixed(kind.slot, row, level))
end

local function in_bag(kind, above, level)
    local best, most = nil, above
    for _, row in ipairs(core.inventory.get_items("main") or {}) do
        local t = tier(row, kind)
        if t > most and row.rarity ~= "unique" and LEVELS[t] and LEVELS[t] <= level and not st.blocked[row.item_id] then best, most = row, t end
    end
    return best
end

local function plan(ctx)
    local level = ctx.me:get_level() or 1
    local wear, want = nil, {}
    for _, kind in ipairs(KINDS) do
        local now = worn(kind)
        if not fixed(kind, now, level) then
            local have = tier(now, kind)
            local row = in_bag(kind, have, level)
            if row then
                wear = wear or { kind = kind, row = row }
                have = tier(row, kind)
            end
            if have < M.best_tier(level) then want[#want + 1] = { kind = kind, have = have } end
        end
    end
    return wear, want, level
end

local function asked_key(ctx, level)
    return tostring(ctx.area:get_id()) .. ":" .. level
end

local function affordable(row, gold)
    if type(row.price) ~= "table" or #row.price == 0 then return false end
    for _, p in ipairs(row.price) do
        if not tostring(p.name or p.id or ""):find("Gold", 1, true) or (tonumber(p.amount) or math.huge) > gold then return false end
    end
    return true
end

local function cost(row)
    return row.price and row.price[1] and tonumber(row.price[1].amount) or 0
end

local function better_buy(a, b, gold)
    local ca, cb = cost(a), cost(b)
    local rich_a, rich_b = ca <= gold * SPEND, cb <= gold * SPEND
    if rich_a and rich_b then return ca > cb end
    return ca < cb
end

local function pick(rows, want, level, gold)
    local poor = false
    for _, w in ipairs(want) do
        local best, most = nil, w.have
        for _, row in ipairs(rows) do
            local t = tier(row, w.kind)
            if t > w.have and LEVELS[t] and LEVELS[t] <= level and row.rarity ~= "unique" then
                if not affordable(row, gold) then
                    poor = true
                elseif t > most or best and t == most and better_buy(row, best, gold) then
                    best, most = row, t
                end
            end
        end
        if best then return best, w.kind, most end
    end
    return nil, nil, nil, poor
end
M.pick = pick

local function buy_line(e)
    local talks, why = Act.talks(e)
    if type(talks) ~= "table" then return why == "busy" and "busy" or false end
    for _, t in ipairs(talks) do
        if t.category == "BuyItems" and t.enabled ~= false then return true end
    end
    return false
end

local function find_seller(ctx)
    local best, bd, busy = nil, math.huge, false
    for _, e in ipairs(core.object_manager.get_entities({ kind = "npc", max_distance = RANGE }) or {}) do
        if not st.visited[e:get_id()] and e:is_targetable() == true then
            local path = tostring(e:get_path())
            local known = false
            for _, s in ipairs(SELLERS) do known = known or path:find(s, 1, true) ~= nil end
            local p = ctx.act.position(e)
            local d = (p and ctx.move.dist(ctx.pos, p) or RANGE) - (known and SELLER_BONUS or 0)
            local line = d < bd and buy_line(e)
            if line == "busy" then
                busy = true
            elseif line then
                best, bd = e, d
            end
        end
    end
    if busy and ctx.now - st.since < SEARCH_MS then return nil, true end
    return best
end

local function talks_to(d, npc)
    if d.talker then
        local ok, id = pcall(d.talker.get_id, d.talker)
        if ok and id then return id == npc:get_id() end
    end
    return d.name == nil or tostring(d.name) == tostring(npc:get_name())
end

local function note_shop(ctx, rows, level)
    if st.opened_told == st.npc then return end
    st.opened_told = st.npc
    local out = {}
    for _, r in ipairs(rows) do
        if tier(r, KINDS[1]) > 0 or tier(r, KINDS[2]) > 0 then out[#out + 1] = tostring(r.name) .. " (" .. cost(r) .. " " .. tostring(r.price and r.price[1] and r.price[1].name) .. ")" end
    end
    core.log("Bot: shop at level " .. level .. ": " .. #rows .. " items, flasks: " .. (#out > 0 and table.concat(out, ", ") or "none"))
    if #out > 0 then return end
    for i, r in ipairs(rows) do out[i] = tostring(r.name) .. "/" .. tostring(r.class) end
    core.log("Bot: shop sells: " .. table.concat(out, ", "))
end

local function finish(ctx, level, again)
    if not again then asked[asked_key(ctx, level)] = true end
    if core.game_ui.is_open("purchase") == true or core.npc.get_dialog() then core.game_ui.close_panels() end
    return "done"
end

local function next_seller(ctx)
    if st.npc then st.visited[st.npc] = true end
    st.npc, st.talking, st.opened = nil, nil, nil
    core.game_ui.close_panels()
    return "running", "looking for a merchant with flasks"
end

local function shopping(ctx, want, level)
    st.opened = st.opened or ctx.now
    local rows = core.merchant.vendor_items()
    if type(rows) ~= "table" or #rows == 0 then rows = core.inventory.get_items("vendor") or {} end
    if #rows == 0 then
        if ctx.now - st.opened < STOCK_MS then return "running", "reading the shop" end
        return next_seller(ctx)
    end
    note_shop(ctx, rows, level)
    local b = st.buying
    if b then
        if ctx.now - b.at < ARRIVE_MS then return "running", "buying " .. b.name end
        st.buying = nil
    end
    local row, kind, t, poor = pick(rows, want, level, tonumber(core.town.get_gold()) or 0)
    if not row then
        for _, r in ipairs(rows) do
            if tier(r, KINDS[1]) > 0 or tier(r, KINDS[2]) > 0 then
                if poor then ctx.event("not enough gold for a better flask") end
                return finish(ctx, level, poor)
            end
        end
        return next_seller(ctx)
    end
    if not ctx.act.has_room(row.w or 1, row.h or 2) then
        ctx.event("no room in the bag for " .. tostring(row.name))
        return finish(ctx, level, true)
    end
    if st.tries >= TRIES then
        ctx.event("could not buy " .. tostring(row.name))
        return finish(ctx, level)
    end
    st.tries += 1
    local r, why = core.vendor.buy(row)
    if not r then
        ctx.log_once("flask buy " .. tostring(why), "Bot: buying " .. tostring(row.name) .. " refused: " .. tostring(why))
    end
    st.buying = { at = r and ctx.now or ctx.now - ARRIVE_MS + 800, name = tostring(row.name), kind = kind, tier = t, cost = cost(row) }
    return "running", "buying " .. tostring(row.name)
end

function M.need(ctx)
    if not ctx.bot.story_on() then return false end
    local wear, want, level = plan(ctx)
    return wear ~= nil or #want > 0 and not asked[asked_key(ctx, level)]
end

function M.run(ctx)
    st.since = st.since or ctx.now
    local wear, want, level = plan(ctx)
    if wear then
        local b = st.buying
        if b and tier(wear.row, b.kind) >= b.tier then
            ctx.event("bought " .. b.name .. " for " .. b.cost .. " gold")
            st.buying, st.tries = nil, 0
        end
        if core.game_ui.is_open("purchase") == true then
            local more, _, _, poor = pick(core.merchant.vendor_items() or {}, want, level, tonumber(core.town.get_gold()) or 0)
            if more then return shopping(ctx, want, level) end
            if not poor then asked[asked_key(ctx, level)] = true end
            ctx.act.close_panels(ctx.now)
            return "running", "leaving the shop"
        end
        local note = Leveling.wear(ctx, wear.kind.slot, wear.row)
        if note then return "running", note end
        st.blocked[wear.row.item_id] = true
        return "running", "putting on flasks"
    end
    if #want == 0 or asked[asked_key(ctx, level)] then return finish(ctx, level) end
    if core.game_ui.is_open("purchase") == true and core.vendor.get_mode() == "buy" then return shopping(ctx, want, level) end
    local npc = st.npc and core.object_manager.get_entity(st.npc)
    if not npc or not npc:is_valid() then
        local busy = nil
        npc, busy = find_seller(ctx)
        if not npc then
            if busy or ctx.now - st.since < SEARCH_MS then return "running", "looking for a merchant with flasks" end
            return finish(ctx, level)
        end
        st.npc, st.talking, st.npc_since = npc:get_id(), nil, ctx.now
    end
    if ctx.now - (st.npc_since or ctx.now) > SELLER_MS then return next_seller(ctx) end
    local name = tostring(npc:get_name() or "the merchant")
    local d = core.npc.get_dialog()
    if d and not talks_to(d, npc) then
        ctx.act.close_panels(ctx.now)
        return "running", "ending the talk with somebody else"
    end
    if d then
        st.talking = st.talking or ctx.now
        if ctx.now - st.talking > TALK_MS then return next_seller(ctx) end
        for _, kind in ipairs({ "BuyItems", "Continue" }) do
            for _, c in ipairs(d.choices or {}) do
                if c.kind == kind and c.enabled ~= false then
                    if ctx.act.every("flask_choose", 800, ctx.now) then core.npc.pick(c.index) end
                    return "running", "opening the shop of " .. name
                end
            end
        end
        return "running", "waiting for " .. name
    end
    local res = ctx.act.interact(ctx, npc, "flask_seller", { retry_ms = 1500 })
    if res == "fail" then return next_seller(ctx) end
    return "running", "going to " .. name .. " for better flasks"
end

function M.on_area()
    st = fresh()
end

return M
