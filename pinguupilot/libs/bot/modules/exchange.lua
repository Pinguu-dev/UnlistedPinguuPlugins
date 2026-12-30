local Store = require("bot.store")
local Items = require("bot.items")
local Stash = require("bot.modules.stash")

local M = {
    id = "exchange",
    name = "Currency Exchange",
    icon = "arrow-left-right",
    scope = "town",
    default_on = false,
    text = "Will sell items for you on the currency exchange.",
    defaults = {
        enabled = false,
        map_crafting_restock = false, auto_uncut_sell = true,
        require_both_sides = false,
        min_stock_value = 100,
        max_undercut = 5,
        target_undercut = 2,
        max_slippage = 5,
        sell_threshold = 1,
        sell_threshold_fiat = "Divine Orb",
        cancel_after = 60,
        cancel_listings = true,
        collect = true,
        run_interval = 10,
        selected_tab = 3,
        items = {},
        auto_prices = true,
        price_interval = 15,
        price_on_start = true,
    },
}

local EXALT = "Metadata/Items/Currency/CurrencyAddModToRare"
local DIVINE = "Metadata/Items/Currency/CurrencyModValues"
local CHAOS = "Metadata/Items/Currency/CurrencyRerollRare"
local FIAT_NAMES = { "Divine Orb", "Chaos Orb", "Exalted Orb" }
local FIAT_IDS = { ["Exalted Orb"] = EXALT, ["Chaos Orb"] = CHAOS, ["Divine Orb"] = DIVINE }
local FIAT_AFFIX = { ["Exalted Orb"] = "ex", ["Chaos Orb"] = "c", ["Divine Orb"] = "div" }
local FIAT_SHORT = { ["Exalted Orb"] = "Exalted", ["Chaos Orb"] = "Chaos", ["Divine Orb"] = "Divine" }
local NPCS = {
    "Metadata/NPC/Hideout/Ange",
    "Metadata/NPC/Four_Interlude/Part2/Risu",
    "Metadata/NPC/Four_Interlude/Part1/Finn",
    "Metadata/NPC/Four_Interlude/Part3/MonsterHunter",
    "Metadata/NPC/Four_Act4/AngeKingsmarch",
}

M.ITEM_DEFAULTS = { mode = "Sell", enabled = false, strategy = "Ask", keep = 0, fiat = "Exalted Orb" }
M.MODES = { "Sell", "Restock" }
M.STRATEGIES = { "Bid", "Ask", "Undercut" }
M.FIAT_NAMES = FIAT_NAMES

local STRATEGY_TIPS = {
    Bid = "Sells at the price people are currently offering to buy for. This is usually instant.",
    Ask = "Sells at the price other people are currently offering to sell for. This might take longer to sell, but can give higher returns.",
    Undercut = "Undercut the current sellers. You should be first in line when someone buys at the asking price (assuming nobody else undercuts you). This is in between Bid and Ask in terms of speed and returns.",
}

local PLAN_MAX_AGE = 1800
local MIN_RUN_INTERVAL = 10
local EXT_PCT = 10
local STOCK_ORDER_MULTIPLE = 5
local RATIO_LIMIT = 65000
local BAND_EPS = 1e-9
local EXPLORE_PER_VISIT = 16
local EXPLORE_PER_HOUR = 48
local PAIR_LOAD_COST = 2
local VALIDATION_EXTRA = 2
local FAILS_PER_VISIT = 4
local FAILS_PER_HOUR = 8
local MAX_FREE_SLOTS = 64
local DEFER_VISITS = 3
local DEFER_MAX_AGE = 86400
local DEFER_CAP = 64
local FULL_AUTO_KEEP = 2
local REPLY_TIMEOUT_MS = 10000
local QUOTE_FAIL_LIMIT = 3
local SCAN_STALL_MS = 30000
local STASH_LIMIT_MS = 45000
local STASH_OPEN_FALLBACK_MS = 4000
local EXCHANGE_RELOG_WINDOW_MS = 10 * 60 * 1000
local EXCHANGE_RELOG_MAX = 2
local EXCHANGE_DEFER_MS = 15 * 60 * 1000
local COLLECT_STALLS = 3
local INTERVAL_EXTRA = 0.15
local DATA_KEY = "bot_exchange"
local BOOK_DEPTH = 24
local SEARCH_MIN_COUNT = 10
local LIST_MAX_HEIGHT = 420
local SORT_CHOICES = { "Name A to Z", "Name Z to A", "Value Low to High", "Value High to Low" }

local function fresh()
    return {
        mode = nil, done = false, pending = nil, queues = nil, live = {}, tried = {}, fiat_probed = {}, fiat_checks = {},
        reselect = {}, intents = {}, fiat_watch = {}, visit = nil, stalls = 0, collect_blocked = false,
        need_stash = false, tabs_loaded = false, cur = nil, counts = nil, logged = {},
    }
end

local st = fresh()
local last_run = 0
local last_scan = 0
local scan_session = nil
local last_maint = 0
local scan, scan_result
local recovery = { times = {}, defer_until = 0 }

local function quote_failed(reason)
    st.quote_fails=(st.quote_fails or 0)+1
    st.quote_why=reason
    if st.quote_fails>=QUOTE_FAIL_LIMIT then st.recover_why=reason end
end

local function quote_ok()
    st.quote_fails=0
    st.quote_why=nil
end

local data = nil

local function store()
    if data == nil then
        local v = core.storage.get(DATA_KEY)
        data = type(v) == "table" and v or {}
        data.listings = data.listings or {}
        data.books = data.books or {}
        data.explore = data.explore or {}
        data.fails = data.fails or {}
        data.deferred = type(data.deferred) == "table" and data.deferred or {}
        data.visit = math.max(0, math.floor(tonumber(data.visit) or 0))
    end
    return data
end

local function save()
    core.storage.set(DATA_KEY, store())
end

local function log_once(key, text)
    if st.logged[key] then return end
    st.logged[key] = true
    core.log("Bot: exchange: " .. text)
end

local function item_cfg(mc, cid)
    mc.items = mc.items or {}
    local s = mc.items[cid]
    if s == nil then
        s = Store.copy(M.ITEM_DEFAULTS)
        mc.items[cid] = s
    end
    for k, v in pairs(M.ITEM_DEFAULTS) do
        if s[k] == nil then s[k] = v end
    end
    if not FIAT_IDS[s.fiat] then s.fiat = M.ITEM_DEFAULTS.fiat end
    return s
end

local function fiat_of(s)
    return FIAT_IDS[s.fiat] or EXALT
end

local function currencies()
    if st.cur then return st.cur end
    local ok, list = pcall(core.exchange.currencies, { enabled = true })
    if not ok or type(list) ~= "table" then
        ok, list = pcall(core.exchange.currencies)
    end
    local by_id, names, keys = {}, {}, {}
    local tree = { order = {}, by = {} }
    for _, c in ipairs((ok and type(list) == "table" and list) or {}) do
        if c.id and c.enabled ~= false and not by_id[c.id] then
            by_id[c.id] = c
            names[#names + 1] = c.name
            local mname = (c.category and c.category ~= "") and c.category or "Other"
            local sname = (c.subcategory and c.subcategory ~= "") and c.subcategory or mname
            local main = tree.by[mname]
            if not main then
                main = { name = mname, order = {}, by = {}, keys = {} }
                tree.by[mname] = main
                tree.order[#tree.order + 1] = main
            end
            local sub = main.by[sname]
            if not sub then
                sub = { name = sname, keys = {} }
                main.by[sname] = sub
                main.order[#main.order + 1] = sub
            end
            sub.keys[#sub.keys + 1] = c.id
        end
    end
    if next(by_id) == nil then return { by_id = {}, names = {}, keys = {}, tree = { order = {}, by = {} } } end
    for _, main in ipairs(tree.order) do
        for _, sub in ipairs(main.order) do
            for _, k in ipairs(sub.keys) do
                main.keys[#main.keys + 1] = k
                keys[#keys + 1] = k
            end
        end
    end
    table.sort(names)
    st.cur = { by_id = by_id, names = names, keys = keys, tree = tree }
    return st.cur
end

local MAP_RESTOCK = {
    ["Orb of Alchemy"] = {10,"Exalted Orb"},
    ["Regal Orb"] = {10,"Exalted Orb"},
    ["Orb of Transmutation"] = {10,"Exalted Orb"},
    ["Orb of Augmentation"] = {10,"Exalted Orb"},
    ["Vaal Orb"] = {10,"Exalted Orb"},
    ["Exalted Orb"] = {20,"Chaos Orb"},
}
local function ensure_map_restock(mc)
    if not mc.map_crafting_restock then return false end
    mc.items = mc.items or {}
    local found,changed = false,false
    for cid,c in pairs(currencies().by_id) do
        local r=MAP_RESTOCK[c.name]
        if r then
            found=true
            if mc.items[cid]==nil then
                mc.items[cid]={enabled=true, mode="Restock", strategy="Ask", keep=r[1], fiat=r[2], map_crafting=true}
                changed=true
            end
        end
    end
    if changed then Store.touch(); core.log("Bot: exchange: waystone restock rules added") end
    return found
end

local function is_uncut(c)
    return c and c.category=="UncutGems" and
        (c.subcategory=="UncutSkillGems" or c.subcategory=="UncutSupportGems" or c.subcategory=="UncutReservationGems")
        and tostring(c.name or ""):match("^Uncut .+ Gem %(Level %d+%)$")~=nil
end

local function ensure_uncut_sales(mc)
    mc.items=mc.items or {}
    local enabled=mc.auto_uncut_sell~=false
    if mc.uncut_auto_seeded==enabled then return end
    local found,changed=0,0
    for cid,c in pairs(currencies().by_id) do
        if is_uncut(c) then
            found+=1
            local rule=mc.items[cid]
            if enabled then
                if not rule or not rule.enabled or rule.mode~="Sell" then
                    mc.items[cid]={enabled=true,mode="Sell",strategy="Ask",keep=0,fiat="Exalted Orb",auto_uncut=true}
                    changed+=1
                elseif rule.auto_uncut then
                    rule.enabled=true
                end
            elseif rule and rule.auto_uncut then
                rule.enabled=false; changed+=1
            end
        end
    end
    if found>0 then
        mc.uncut_auto_seeded=enabled
        Store.touch()
        core.log("Bot: exchange: uncut gem auto-sell "..(enabled and "enabled" or "disabled").." ("..changed.." rules changed, "..found.." catalogue items)")
    end
end

function M.catalog()
    return currencies()
end

local function cname(cid)
    local c = currencies().by_id[cid]
    return c and c.name or tostring(cid)
end

local function fee(cid)
    local c = currencies().by_id[cid]
    return c and tonumber(c.fee) or nil
end

local function gold()
    local ok, s = pcall(core.exchange.state)
    if ok and type(s) == "table" then return tonumber(s.gold) or 0, s end
    return 0, nil
end

local function interval_scale(key)
    local h = tonumber(string.sub(core.util.fnv1a(key), 1, 6), 16) or 0
    return 1 + (h % 1000) / 1000 * INTERVAL_EXTRA
end

local function counts()
    local now = core.get_update_time()
    if st.counts and st.counts.at == now then return st.counts end
    local main, stash = {}, {}
    for _, row in ipairs(Items.main()) do
        if row.id then main[row.id] = (main[row.id] or 0) + (row.stack or 1) end
    end
    local ok, rows = pcall(core.stash.get_loaded_items, { light = true })
    if ok and type(rows) == "table" then
        for _, row in ipairs(rows) do
            if row.id then stash[row.id] = (stash[row.id] or 0) + (row.stack or 1) end
        end
    end
    st.counts = { at = now, main = main, stash = stash }
    return st.counts
end

local function owned(cid)
    local c = counts()
    return (c.main[cid] or 0) + (c.stash[cid] or 0)
end

local function stash_owned(cid)
    return counts().stash[cid] or 0
end

local function sell_count(mc, cid)
    local s = item_cfg(mc, cid)
    if s.mode == "Restock" then return 0 end
    return math.max(owned(cid) - (s.keep or 0) * (s.mode == "FullAuto" and FULL_AUTO_KEEP or 1), 0)
end

local function buy_count(mc, cid)
    local s = item_cfg(mc, cid)
    if s.mode == "Sell" then return 0 end
    return math.max((s.keep or 0) - owned(cid), 0)
end

local function gcd(a, b)
    a, b = math.abs(a), math.abs(b)
    while b > 0 do a, b = b, a % b end
    return a
end

local function validate(a, b)
    if a ~= a or b ~= b then return false end
    if a <= 0 or b <= 0 then return false end
    if a / b > RATIO_LIMIT or b / a > RATIO_LIMIT then return false end
    return true
end

local function best_fraction(value, max_num, max_den)
    local p0, q0, p1, q1 = 0, 1, 1, 0
    local n, d = value, 1
    for _ = 1, 64 do
        local a = math.floor(n / d)
        local q2 = q0 + a * q1
        local p2 = p0 + a * p1
        if not (p2 <= max_num and q2 <= max_den) then break end
        p0, q0, p1, q1 = p1, q1, p2, q2
        n, d = d, n - a * d
    end
    local k = math.floor((max_den - q0) / q1)
    local kn = math.floor((max_num - p0) / p1)
    k = math.min(k, kn)
    return p1, q1, p0 + k * p1, q0 + k * q1
end

local function admissible(f, q, lo, hi)
    if not (f > 0) or not (f < math.huge) or not (q > 0) or not (q < math.huge) then return nil end
    local v = f / q
    if not (lo <= v) or not (v <= hi) then return nil end
    return v
end

local function banded_fraction(preferred, lo, hi, max_fiat, max_item)
    if not (preferred > 0) or not (preferred < math.huge) or not (lo > 0) or not (lo <= hi) or not (hi < math.huge) then return nil end
    local fl, cl = lo * (1 - BAND_EPS), hi * (1 + BAND_EPS)
    local f1, q1, f2, q2 = best_fraction(preferred, max_fiat, max_item)
    local v1 = admissible(f1, q1, fl, cl)
    local v2 = admissible(f2, q2, fl, cl)
    local fiat, item
    if v1 ~= nil and v2 ~= nil then
        local closer = math.abs(v1 - preferred) <= math.abs(v2 - preferred)
        if q1 < q2 or (q1 == q2 and closer) then fiat, item = f1, q1 else fiat, item = f2, q2 end
    elseif v1 ~= nil then
        fiat, item = f1, q1
    elseif v2 ~= nil then
        fiat, item = f2, q2
    else
        return nil
    end
    local g = gcd(fiat, item)
    return fiat / g, item / g
end

local function size_in_band(preferred, lo, hi, qty, o)
    local fiat, item = banded_fraction(preferred, lo, hi, RATIO_LIMIT, math.min(RATIO_LIMIT, qty))
    if fiat == nil or item == nil then return nil, nil, "no fillable ratio in band" end
    local lots = math.min(math.floor(qty / item), math.floor(o.fiat_limit / fiat))
    if lots <= 0 then return nil, nil, "not enough to fill" end
    return lots * fiat, lots * item, nil
end

local function check_order(price, quantity, o, side)
    if o.fiat_value > 0 then
        local v = price / quantity * o.fiat_value
        if side == "Sell" and v < o.min_value then return false, "price too low", 0, 0 end
        if side == "Buy" and v > o.max_value then return false, "price too high", 0, 0 end
    end
    if not validate(price, quantity) then return false, "invalid ratio", 0, 0 end
    return true, "ok", price, quantity
end

local function tier_lot(t)
    local a, b, s = tonumber(t.A), tonumber(t.B), tonumber(t.Stock)
    if not a or not b or not s or a <= 0 or b <= 0 or s <= 0 then return nil end
    if a % 1 ~= 0 or b % 1 ~= 0 then return nil end
    local g = gcd(a, b)
    local want = b / g
    return { Have = a / g, Want = want, Lots = math.floor(s / want) }
end

local function first_lot(depth)
    for _, t in ipairs(depth or {}) do
        local lot = tier_lot(t)
        if lot and lot.Lots > 0 then return lot end
    end
    return nil
end

local function clearing_lot(depth, units, by_have)
    if depth == nil or units <= 0 then return nil end
    local covered = 0
    for _, t in ipairs(depth) do
        local lot = tier_lot(t)
        if lot and lot.Lots > 0 then
            covered = covered + lot.Lots * (by_have and lot.Have or lot.Want)
            if units <= covered then return lot end
        end
    end
    return nil
end

local function extended_stock(depth, pct)
    local first = depth and depth[1]
    if not first or not first.A or not first.B or first.B <= 0 then return 0 end
    local threshold = first.A / first.B * (1 + (pct or EXT_PCT) / 100)
    local total = 0
    for _, t in ipairs(depth) do
        if t.B and t.B > 0 and threshold >= t.A / t.B then total = total + (t.Stock or 0) end
    end
    return total
end

local function fit_to_band(price, quantity, qty, o, side, depth, overshoot)
    local selling = side == "Sell"
    local anchor = price / quantity
    local best = depth and first_lot(depth) or nil
    if best then anchor = selling and best.Want / best.Have or best.Have / best.Want end
    if not (anchor > 0) or not (anchor < math.huge) then return false, "no usable price", 0, 0 end
    local slip = o.max_slippage / 100
    local lo, hi
    if selling then lo, hi = anchor * (1 - slip), anchor else lo, hi = anchor, anchor * (1 + slip) end
    local preferred = anchor
    if best then
        local clearing = clearing_lot(depth, qty, selling)
        if clearing then
            local v = selling and clearing.Want / clearing.Have or clearing.Have / clearing.Want
            preferred = math.min(math.max(v, lo), hi)
        end
    end
    local fiat, item, reason = size_in_band(preferred, lo, hi, qty, o)
    if fiat == nil and reason == "no fillable ratio in band" and overshoot and selling then
        fiat, item, reason = size_in_band(anchor, anchor, anchor * (1 + slip), qty, o)
    end
    if fiat == nil or item == nil then return false, reason or "no fillable ratio in band", 0, 0 end
    return check_order(fiat, item, o, side)
end

local STRATEGY = {}

STRATEGY.Bid = function(sides, qty, o, side, depth)
    local bid = sides.Bid
    if not bid then return false, "no bid price", 0, 0 end
    return fit_to_band(bid.Price, bid.Quantity, qty, o, side, depth)
end

STRATEGY.Ask = function(sides, qty, o, side, depth)
    local ask = sides.Ask
    if not ask then return false, "no ask price", 0, 0 end
    return fit_to_band(ask.Price, ask.Quantity, qty, o, side, depth, true)
end

STRATEGY.Undercut = function(sides, qty, o, side)
    local ask, bid = sides.Ask, sides.Bid
    if not ask then return false, "no ask price", 0, 0 end
    if not bid then return false, "no bid price", 0, 0 end
    if o.target_undercut > o.max_undercut then return false, "max undercut exceeded", 0, 0 end
    local ask_value = ask.Price / ask.Quantity
    if not (ask_value > 0) or not (ask_value < math.huge) then return false, "no usable price", 0, 0 end
    local target = ask_value * (1 - o.target_undercut / 100)
    local floor = ask_value * (1 - o.max_undercut / 100)
    local price, quantity, reason = size_in_band(target, floor, target, qty, o)
    if price == nil or quantity == nil then return false, reason or "no fillable ratio in band", 0, 0 end
    local value = price / quantity
    local bid_value = bid.Price / bid.Quantity
    if ask_value <= value then return false, "undercut failed", 0, 0 end
    if 1 - value / ask_value > o.max_undercut / 100 then return false, "max undercut exceeded", 0, 0 end
    if value <= bid_value * 1.05 then return false, "undercutting bid", 0, 0 end
    return check_order(price, quantity, o, side)
end

local function accept_sides(strategy, sides, qty, o)
    local is_ask = strategy ~= "Bid"
    local side, other = sides.Ask, sides.Bid
    if not is_ask then side, other = sides.Bid, sides.Ask end
    if side == nil then return true, "ok" end
    if not side.Estimated then
        local stock = side.ExtendedStock or 0
        local unit = side.Price / side.Quantity * o.fiat_value
        local stock_value = is_ask and stock * unit or stock * o.fiat_value
        local required = o.min_stock_value
        if unit > 0 then required = math.min(required, STOCK_ORDER_MULTIPLE * qty * unit) end
        if stock_value < required then return false, "min value price acceptance" end
    end
    if o.require_both and other == nil then return false, "both sides price acceptance" end
    return true, "ok"
end

local function quote(side, strategy, qty, cp, opts)
    local fn = STRATEGY[strategy]
    if not fn then return { ok = false, reason = "unknown strategy" } end
    local o = {
        max_slippage = math.min(math.max(opts.max_slippage or 5, 0), 50),
        target_undercut = opts.target_undercut or 2,
        max_undercut = opts.max_undercut or 5,
        min_value = 0,
        max_value = math.huge,
        min_stock_value = opts.min_stock_value or 0,
        require_both = opts.require_both == true,
        fiat_value = opts.fiat_value or 0,
        fiat_limit = opts.fiat_limit or math.huge,
    }
    local accepted, refusal = accept_sides(strategy, cp.sides, qty, o)
    if not accepted then return { ok = false, reason = refusal } end
    local depth = nil
    if cp.snap and ((side == "Sell" and strategy == "Bid") or (side == "Buy" and strategy == "Ask")) then
        depth = side == "Sell" and cp.snap.bids or cp.snap.asks
    end
    local ok, reason, price, quantity = fn(cp.sides, qty, o, side, depth)
    if not ok then return { ok = false, reason = reason } end
    return { ok = true, reason = reason, price = price, quantity = quantity }
end

local function local_sides(snap)
    local out = {}
    if not snap then return out end
    local age = math.max(0, os.time() - (snap.at or 0))
    local b, a = snap.bids and snap.bids[1], snap.asks and snap.asks[1]
    if b then out.Bid = { Quantity = b.A, Price = b.B, ExtendedStock = extended_stock(snap.bids), Age = age, Source = "local" } end
    if a then out.Ask = { Quantity = a.B, Price = a.A, ExtendedStock = extended_stock(snap.asks), Age = age, Source = "local" } end
    return out
end

local function pair_key(item, fiat)
    return tostring(item) .. ">" .. tostring(fiat)
end

local function chaos_of(cid)
    local ok, p = pcall(core.economy.get_price, cid)
    if not ok or type(p) ~= "table" then
        local name = cname(cid)
        if name ~= tostring(cid) then ok, p = pcall(core.economy.get_price, name) end
    end
    if not ok or type(p) ~= "table" then return nil end
    local v = tonumber(p.chaos)
    if not v or v <= 0 then return nil end
    return v, tonumber(p.fetched)
end

local function estimate(item, fiat)
    local ic, fetched = chaos_of(item)
    local fc = chaos_of(fiat)
    if not ic or not fc then return nil end
    local rate = ic / fc
    local age = fetched and math.max(0, os.time() - fetched) or math.huge
    return {
        Bid = { Price = rate, Quantity = 1, Estimated = true, ExtendedStock = 0, Age = age, Source = "remote" },
        Ask = { Price = rate, Quantity = 1, Estimated = true, ExtendedStock = 0, Age = age, Source = "remote" },
    }
end

local function cached_snap(item, fiat)
    local b = store().books[pair_key(item, fiat)]
    if type(b) ~= "table" or not b.at then return nil end
    return b
end

local function price_of(item, fiat, observed)
    local loc = local_sides(cached_snap(item, fiat))
    local est = nil
    local out = { sides = {}, age = math.huge }
    for _, name in ipairs({ "Bid", "Ask" }) do
        local s = loc[name]
        if s == nil and not observed then
            if est == nil then est = estimate(item, fiat) or false end
            s = est and est[name] or nil
        end
        out.sides[name] = s
        if s then out.age = math.min(out.age, s.Age) end
    end
    return out
end

local function live_price(snap)
    return { sides = local_sides(snap), snap = snap, age = 0 }
end

local function side_state(mc, cp, strategy)
    local primary, secondary
    if strategy == "Bid" then primary, secondary = cp.sides.Bid, cp.sides.Ask else primary, secondary = cp.sides.Ask, cp.sides.Bid end
    if primary == nil then return math.huge, false end
    local age, all_local = primary.Age, primary.Source == "local"
    if mc.require_both_sides then
        if secondary == nil then return math.huge, false end
        age = math.max(age, secondary.Age)
        all_local = all_local and secondary.Source == "local"
    end
    return age, all_local
end

local function unit_of(cp)
    local side = cp.sides.Ask or cp.sides.Bid
    if not side then return nil end
    return side.Price / side.Quantity
end

local function fiat_value(fid)
    if fid == EXALT then return 1 end
    if st.fiat_checks[fid] then return st.fiat_checks[fid] end
    local cp = price_of(fid, EXALT)
    local side
    if cp.sides.Ask and cp.sides.Ask.Age < PLAN_MAX_AGE then
        side = cp.sides.Ask
    elseif cp.sides.Bid and cp.sides.Bid.Age < PLAN_MAX_AGE then
        side = cp.sides.Bid
    end
    if not side then return nil end
    local v = side.Price / side.Quantity
    return v > 0 and v or nil
end

local function record_fiat_check(fid)
    local loc = local_sides(cached_snap(fid, EXALT))
    local side = loc.Ask or loc.Bid
    if not side then return end
    local v = side.Price / side.Quantity
    if v > 0 then st.fiat_checks[fid] = v end
end

local function fiat_price(fid)
    if fid == EXALT then return 1 end
    local v = unit_of(price_of(fid, EXALT))
    if v and v > 0 then return v end
    for _, via in ipairs({ DIVINE, CHAOS }) do
        if via ~= fid then
            local vv = unit_of(price_of(via, EXALT))
            local hop = unit_of(price_of(fid, via))
            if vv and vv > 0 and hop and hop > 0 then return hop * vv end
        end
    end
    return 0
end

local function base_price(cid)
    if cid == EXALT then return 1 end
    local ex = unit_of(price_of(cid, EXALT))
    if ex then return ex end
    local div = unit_of(price_of(cid, DIVINE))
    if div and div > 0 and fiat_price(DIVINE) > 0 then return div * fiat_price(DIVINE) end
    local chaos = unit_of(price_of(cid, CHAOS))
    if chaos and chaos > 0 then return chaos * fiat_price(CHAOS) end
    return 0
end

local function order_price(mc, s, count, cp, fiat, buying)
    local r = quote(buying and "Buy" or "Sell", s.strategy, count, cp, {
        max_slippage = mc.max_slippage, target_undercut = mc.target_undercut, max_undercut = mc.max_undercut,
        min_stock_value = mc.min_stock_value, require_both = mc.require_both_sides,
        fiat_value = fiat_price(fiat), fiat_limit = buying and stash_owned(fiat) or math.huge,
    })
    if not r.ok then return false, r.reason, 0, 0 end
    return true, "ok", r.price, r.quantity
end

local function listing_key(have, want)
    return tostring(have) .. ":" .. tostring(want)
end

local function in_league_orders()
    local ok, orders = pcall(core.exchange.orders)
    if not ok or type(orders) ~= "table" then return nil end
    local out = {}
    for _, o in ipairs(orders) do
        if o.in_league ~= false then out[#out + 1] = o end
    end
    return out
end

local function reconcile(orders)
    local d = store()
    local current = {}
    local changed = false
    for _, o in ipairs(orders) do
        if o.have and o.want and o.have.id and o.want.id then
            local k = listing_key(o.have.id, o.want.id)
            current[k] = true
            if d.listings[k] == nil then
                d.listings[k] = os.time()
                changed = true
            end
        end
    end
    for k in pairs(d.listings) do
        if not current[k] then
            d.listings[k] = nil
            changed = true
        end
    end
    if changed then save() end
end

local function window(list)
    local now = os.time()
    local kept, total = {}, 0
    for _, e in ipairs(list or {}) do
        if type(e) == "table" and now - (tonumber(e.at) or 0) < 3600 then
            kept[#kept + 1] = e
            total = total + (tonumber(e.cost) or 1)
        end
    end
    return kept, total
end

local function refuse(key, why)
    if st.visit then st.visit.refusals[key] = why end
    return false, why
end

local function explore_refusal(cost)
    local v = st.visit
    if v and v.explored + cost > EXPLORE_PER_VISIT then return "VisitExploration" end
    local d = store()
    local kept, used = window(d.explore)
    d.explore = kept
    if used + cost > EXPLORE_PER_HOUR then return "HourExploration" end
    return nil
end

local function clear_defer(key)
    local d = store()
    if d.deferred[key] ~= nil then
        d.deferred[key] = nil
        save()
    end
end

local function defer(key, reason)
    local d = store()
    reason = reason or (st.visit and st.visit.refusals[key]) or "Other"
    local e = d.deferred[key]
    if e == nil then
        d.deferred[key] = { visit = d.visit, at = os.time(), reason = reason }
    else
        e.reason = reason
    end
    save()
end

local function cleanup_defers()
    local d = store()
    local now = os.time()
    local rows = {}
    for key, e in pairs(d.deferred) do
        if type(key) ~= "string" or type(e) ~= "table" or not tonumber(e.visit) or not tonumber(e.at) or now - e.at > DEFER_MAX_AGE then
            d.deferred[key] = nil
        else
            rows[#rows + 1] = { key = key, visit = e.visit }
        end
    end
    if #rows > DEFER_CAP then
        table.sort(rows, function(p, q) return p.visit < q.visit end)
        for i = DEFER_CAP + 1, #rows do d.deferred[rows[i].key] = nil end
    end
end

local function reserve_explore(key, cost)
    local v = st.visit
    if v == nil then return refuse(key, "Unavailable") end
    cost = math.floor(cost)
    if v.explored_keys[key] then return refuse(key, "Repeat") end
    local why = explore_refusal(cost)
    if why then return refuse(key, why) end
    local d = store()
    d.explore[#d.explore + 1] = { at = os.time(), cost = cost }
    v.explored = v.explored + cost
    v.explored_keys[key] = true
    d.deferred[key] = nil
    save()
    return true
end

local function validation_refusal(key)
    local v = st.visit
    if v == nil then return "Unavailable" end
    if v.validating[key] ~= nil then return "Repeat" end
    if v.intents >= v.limit then return "VisitIntents" end
    local outstanding = 0
    for _, e in pairs(v.validating) do
        if e ~= true then outstanding = outstanding + 1 end
    end
    if v.failures + outstanding >= FAILS_PER_VISIT then return "VisitFailures" end
    local d = store()
    local kept, fails = window(d.fails)
    d.fails = kept
    if fails >= FAILS_PER_HOUR then return "HourFailures" end
    return nil
end

local function reserve_validation(key)
    local why = validation_refusal(key)
    if why then return refuse(key, why) end
    local d = store()
    local e = { at = os.time(), cost = 1 }
    d.fails[#d.fails + 1] = e
    save()
    st.visit.intents = st.visit.intents + 1
    st.visit.validating[key] = e
    return true
end

local function finish_validation(key, placed)
    local v = st.visit
    local e = v and v.validating[key]
    if type(e) ~= "table" then return end
    v.validating[key] = true
    if not placed then
        v.failures = v.failures + 1
        return
    end
    local d = store()
    for i = #d.fails, 1, -1 do
        if d.fails[i] == e then
            table.remove(d.fails, i)
            break
        end
    end
    d.deferred[key] = nil
    save()
end

local function begin_intent(key)
    if st.intents[key] then return true end
    local ok, why = reserve_validation(key)
    if not ok then return false, why end
    st.intents[key] = true
    return true
end

local function finish_intent(key, placed)
    if not st.intents[key] then return end
    st.intents[key] = nil
    finish_validation(key, placed)
end

local function intent_open(key)
    return st.intents[key] == true
end

local function begin_validation(key)
    local ok, why = begin_intent(key)
    if ok then return true end
    log_once("validation " .. key, "no validation allowance for " .. key .. " (" .. tostring(why) .. ")")
    defer(key, why)
    return false
end

local function begin_visit(free)
    if st.visit then return end
    local d = store()
    d.visit = d.visit + 1
    st.visit = {
        failures = 0, explored = 0, intents = 0, explored_keys = {}, validating = {}, refusals = {},
        limit = math.max(0, math.min(MAX_FREE_SLOTS, math.floor(tonumber(free) or 0))) + VALIDATION_EXTRA,
    }
    st.intents = {}
    last_maint = os.time()
    cleanup_defers()
    save()
end

local function end_visit()
    if not st.visit then return end
    for key in pairs(st.intents) do finish_intent(key, false) end
    for key, e in pairs(st.visit.validating) do
        if e ~= true then finish_validation(key, false) end
    end
    st.visit = nil
    save()
end

local function maintenance_lapsed(interval)
    local now = os.time()
    return last_maint == 0 or now < last_maint or interval <= now - last_maint
end

local function classify(mc, cid, buying)
    local s = item_cfg(mc, cid)
    local fiat = fiat_of(s)
    local r = { status = "Idle", value = 0 }
    if cid == fiat then return r end
    if not buying and fee(cid) == nil then return r end
    if store().listings[buying and listing_key(fiat, cid) or listing_key(cid, fiat)] then return r end
    local count = buying and buy_count(mc, cid) or sell_count(mc, cid)
    if count == 0 then return r end
    local g = gold()
    local unit = fee(buying and cid or fiat) or math.huge
    r.unit_gold_ok = unit <= g
    local cp = price_of(cid, fiat)
    local age, all_local = side_state(mc, cp, s.strategy)
    r.status = "Unknown"
    local fv = fiat_value(fiat)
    if fv == nil then return r end
    local threshold = 0
    if not buying and not s.auto_uncut then
        local tv = fiat_value(FIAT_IDS[mc.sell_threshold_fiat] or DIVINE)
        if tv == nil then return r end
        threshold = (mc.sell_threshold or 0) * tv
    end
    if age >= PLAN_MAX_AGE then return r end
    local ok, _, price, quantity = order_price(mc, s, count, cp, fiat, buying)
    if not ok then
        r.status = all_local and "Negative" or "Unknown"
        return r
    end
    r.value = price * fv
    if not buying and threshold > r.value then
        r.status = "Negative"
        return r
    end
    if (buying and quantity or price) * unit > g then
        r.status = "Negative"
        return r
    end
    r.status = "Credible"
    return r
end

local function useful(mc, cid, buying, explore_ok)
    local c = classify(mc, cid, buying)
    if c.status == "Unknown" then return explore_ok and c.unit_gold_ok == true end
    return c.status == "Credible"
end

local function enabled_items(mc)
    local out = {}
    for cid, s in pairs(mc.items or {}) do
        if type(s) == "table" and s.enabled then out[#out + 1] = cid end
    end
    table.sort(out)
    return out
end

local function has_collectable()
    local ok, v = pcall(core.exchange.has_collectable)
    return ok and v == true
end

local function useful_work(mc)
    local d = store()
    local now = os.time()
    local orders = in_league_orders()
    if mc.collect or mc.cancel_listings then
        if maintenance_lapsed((mc.cancel_after or 60) * 60) then return true end
        for _, o in ipairs(orders or {}) do
            if mc.collect and (o.can_collect_bought or o.can_collect_unsold) then return true end
            if mc.cancel_listings and o.can_cancel and o.have and o.want then
                local created = d.listings[listing_key(o.have.id, o.want.id)]
                if created and now - created > (mc.cancel_after or 60) * 60 then return true end
            end
        end
    end
    local _, s = gold()
    if s and s.loaded and (s.free or 1) <= 0 then return false end
    local explore_ok = explore_refusal(PAIR_LOAD_COST) == nil
    for _, cid in ipairs(enabled_items(mc)) do
        if useful(mc, cid, true, explore_ok) or useful(mc, cid, false, explore_ok) then return true end
    end
    return false
end

local function find_npc()
    for _, path in ipairs(NPCS) do
        local ok, e = pcall(core.npc.find, path, { max_distance = 400 })
        if ok and e then return e end
    end
    return nil
end

local function window_open()
    local ok, open = pcall(core.exchange.is_open)
    return ok and open == true
end

local function ensure_open(ctx)
    if window_open() then return true end
    local npc = find_npc()
    if not npc then return false, "no Currency Exchange NPC here" end
    local res, why = ctx.act.open_service(ctx, npc, "CurrencyExchange", "exchange", function()
        return core.exchange.open()
    end)
    if res == "fail" then return false, "exchange NPC unreachable: " .. tostring(why) end
    return nil, res == "moving" and ("walking to " .. tostring(npc:get_name() or "the exchange")) or "opening the Currency Exchange"
end

local function parse_book(b, item, fiat)
    if not (b and b.want and b.have) then return nil end
    local want, have = b.want.id, b.have.id
    if not ((want == fiat and have == item) or (want == item and have == fiat)) then return nil end
    local function depth(list)
        local out = {}
        for _, e in ipairs(list or {}) do
            local give, take, stock = tonumber(e.give), tonumber(e.take), tonumber(e.stock)
            if give and take and give > 0 and take > 0 then out[#out + 1] = { A = take, B = give, Stock = stock or 0 } end
        end
        table.sort(out, function(x, y) return x.B / x.A > y.B / y.A end)
        while #out > BOOK_DEPTH do table.remove(out) end
        return out
    end
    local bids, asks
    if want == fiat then
        bids, asks = depth(b.available), depth(b.competing)
    else
        asks, bids = depth(b.available), depth(b.competing)
    end
    return { bids = bids, asks = asks, at = os.time() }
end

local function book_matches(b, want, have)
    return b and b.want and b.have and b.want.id == want and b.have.id == have
end

local NEUTRAL = { "Orb of Transmutation", "Orb of Augmentation", "Regal Orb", "Orb of Alchemy" }

local function pair_present(b, want, have)
    if not b then return false end
    local function hit(side) return side ~= nil and (side.id == want or side.id == have) end
    return hit(b.want) or hit(b.have)
end

local function pick_neutral(want, have)
    local names = {}
    for _, n in ipairs(NEUTRAL) do
        if n ~= cname(want) and n ~= cname(have) and #names < 2 then names[#names + 1] = n end
    end
    return core.exchange.select(names[1], names[2], { wait = false })
end

local function pick_pair(want, have)
    return core.exchange.select(cname(want), cname(have), { wait = false })
end

local function load_cost(want, have)
    local okB, b = pcall(core.exchange.book)
    if not (okB and type(b) == "table") then return 2 end
    if book_matches(b, want, have) then return 1 end
    if pair_present(b, want, have) then return 4 end
    local bw, bh = b.want and b.want.id, b.have and b.have.id
    return (bw ~= want and 1 or 0) + (bh ~= have and 1 or 0)
end

local function load_book(item, fiat, want, have, reason, key)
    if reason == "explore" then
        local cost = math.max(load_cost(want, have), 1)
        local ok, why = reserve_explore(key, cost)
        if not ok then
            log_once("explore " .. key, "no exploration allowance for " .. cname(item) .. " : " .. cname(fiat) .. " (cost " .. cost .. ", " .. tostring(why) .. ")")
            defer(key, why)
            return false
        end
    end
    local okB, b = pcall(core.exchange.book)
    local refresh = okB and book_matches(b, want, have)
    local stage = nil
    if refresh then
        local r, why = core.exchange.query("pair", cname(want), cname(have))
        if not r then
            log_once("query " .. pair_key(item, fiat), "price query refused: " .. tostring(why))
            quote_failed("price query refused: "..tostring(why))
            return false
        end
    else
        local neutral = okB and pair_present(b, want, have)
        local r, why
        if neutral then r, why = pick_neutral(want, have) else r, why = pick_pair(want, have) end
        if not r then
            log_once("select " .. pair_key(item, fiat), "picking " .. cname(want) .. " / " .. cname(have) .. " refused: " .. tostring(why))
            quote_failed("currency pair selection refused: "..tostring(why))
            return false
        end
        stage = neutral and "neutral" or nil
    end
    core.log("Bot: exchange: querying price for " .. cname(item) .. " : " .. cname(fiat))
    st.tried[pair_key(item, fiat)] = true
    st.pending = { kind = "book", item = item, fiat = fiat, want = want, have = have, refresh = refresh, saw_loading = false, at = core.get_update_time(), stage = stage, reason = reason }
    return true
end

local function settle_book(p, now)
    if p.stage == "neutral" then
        local okN, nb = pcall(core.exchange.book)
        if okN and pair_present(nb, p.want, p.have) then
            if now - p.at < REPLY_TIMEOUT_MS then return "running", "clearing the exchange picks" end
            core.log_warning("Bot: exchange: could not clear the picks for " .. cname(p.item))
            quote_failed("currency pair selection timed out")
            return nil
        end
        local r, why = pick_pair(p.want, p.have)
        if not r then
            core.log_warning("Bot: exchange: picking " .. cname(p.want) .. " / " .. cname(p.have) .. " refused: " .. tostring(why))
            quote_failed("currency pair selection refused: "..tostring(why))
            return nil
        end
        p.stage, p.at = nil, now
        return "running", "waiting for the price of " .. cname(p.item)
    end
    local okB, b = pcall(core.exchange.book)
    if okB and b and b.loading then p.saw_loading = true end
    local ready = okB and book_matches(b, p.want, p.have) and b.current and not b.loading and (not p.refresh or p.saw_loading)
    if not ready then
        if now - p.at < REPLY_TIMEOUT_MS then return "running", "waiting for the price of " .. cname(p.item) end
        if not (okB and book_matches(b, p.want, p.have) and b.current and not b.loading) then
            if not p.retried then
                p.retried=true; p.at=now; p.saw_loading=false
                local r,why
                if okB and book_matches(b,p.want,p.have) then
                    r,why=core.exchange.query("pair",cname(p.want),cname(p.have))
                else r,why=pick_pair(p.want,p.have) end
                if r then
                    core.log("Bot: exchange: retrying unanswered price for "..cname(p.item))
                    return "running","retrying market price for "..cname(p.item)
                end
                core.log_warning("Bot: exchange: price retry refused: "..tostring(why))
            end
            core.log_warning("Bot: exchange: no price answer for " .. cname(p.item) .. " : " .. cname(p.fiat))
            quote_failed("no market price response for "..cname(p.item))
            st.recover_why="price request still unanswered after retry: "..cname(p.item)
            return nil
        end
    end
    local snap = parse_book(b, p.item, p.fiat)
    if snap then
        quote_ok()
        local key = pair_key(p.item, p.fiat)
        st.live[key] = snap
        store().books[key] = snap
        save()
        if p.reason == "fiat" then record_fiat_check(p.item) end
    end
    return nil
end

local function order_ids()
    local out = {}
    for _, o in ipairs(in_league_orders() or {}) do out[o.id] = true end
    return out
end

local function settle_pending(ctx)
    local p = st.pending
    if not p then return nil end
    local now = ctx.now
    if p.kind == "book" then
        local r, n = settle_book(p, now)
        if r then return r, n end
        st.pending = nil
        return nil
    end
    local orders = in_league_orders()
    if not orders then
        if now-p.at<SCAN_STALL_MS then return "running","waiting for order confirmation" end
        core.log_warning("Bot: exchange: order state unreadable; ending visit without replaying "..tostring(p.kind))
        st.pending=nil;st.stash_abort=true;return nil
    end
    if p.kind == "place" then
        for _, o in ipairs(orders) do
            if not p.known[o.id] and o.have and o.want and o.have.id == p.have and o.want.id == p.want then
                store().listings[listing_key(p.have, p.want)] = os.time()
                save()
                core.log("Bot: exchange: order " .. tostring(o.id) .. " placed")
                finish_intent(p.key, true)
                st.pending = nil
                return nil
            end
        end
        if now - p.at < REPLY_TIMEOUT_MS then return "running", "waiting for the order placement" end
        core.log_warning("Bot: exchange: order for " .. cname(p.have) .. " -> " .. cname(p.want) .. " not confirmed")
        finish_intent(p.key, false)
        st.pending = nil
        return nil
    end
    if p.kind == "cancel" then
        local open = false
        for _, o in ipairs(orders) do
            if o.id == p.id and o.status == "open" then open = true end
        end
        if open and now - p.at < REPLY_TIMEOUT_MS then return "running", "cancelling an order" end
        st.pending = nil
        return nil
    end
    if p.kind == "collect" then
        local left = nil
        for _, o in ipairs(orders) do
            if o.id == p.id then left = p.pile == "bought" and (o.can_collect_bought and o.bought or 0) or (o.can_collect_unsold and o.unsold or 0) end
        end
        local progressed = left == nil or (tonumber(left) or 0) < p.amount
        if not progressed and now - p.at < REPLY_TIMEOUT_MS then return "running", "collecting " .. tostring(p.name) end
        if progressed then
            st.stalls = 0
            st.collected_since_stash=true
            st.counts=nil
        else
            st.stalls = st.stalls + 1
        end
        st.pending = nil
        return nil
    end
    st.pending = nil
    return nil
end

local function try_cancel(mc, orders)
    if not mc.cancel_listings then return nil end
    local now = os.time()
    for _, o in ipairs(orders) do
        if o.can_cancel and o.have and o.want then
            local created = store().listings[listing_key(o.have.id, o.want.id)]
            if created and now - created > (mc.cancel_after or 60) * 60 then
                local r, why = core.exchange.cancel(o)
                if r then
                    core.log("Bot: exchange: cancelling order " .. tostring(o.have.name) .. " : " .. tostring(o.want.name))
                    st.pending = { kind = "cancel", id = o.id, at = core.get_update_time() }
                    return "running", "cancelling an old order"
                end
                log_once("cancel " .. tostring(o.id), "cancel refused: " .. tostring(why))
            end
        end
    end
    return nil
end

local function main_free()
    local ok, n=pcall(core.inventory.get_free_cells,"main")
    if ok and type(n)=="number" then return n end
    return nil
end

local function main_has_room()
    local ok, cell = pcall(core.inventory.find_space, 1, 1, "main")
    return ok and cell ~= nil
end

local function collect_stalled()
    if st.stalls < COLLECT_STALLS then return false end
    if not st.collect_blocked then
        st.collect_blocked = true
        core.log("Bot: exchange: collecting made no progress over " .. st.stalls .. " attempts; skipping collection this cycle")
    end
    return true
end

local function try_collect(mc, orders)
    if not mc.collect then return nil end
    if collect_stalled() then return nil end
    if not main_has_room() then return nil end
    for _, o in ipairs(orders) do
        for _, pile in ipairs({ "bought", "unsold" }) do
            local can = pile == "bought" and o.can_collect_bought or (pile == "unsold" and o.can_collect_unsold)
            if can then
                local amount = tonumber(pile == "bought" and o.bought or o.unsold) or 0
                local name = pile == "bought" and (o.want and o.want.name) or (o.have and o.have.name)
                local r, why = core.exchange.collect(o, pile)
                if r then
                    core.log("Bot: exchange: collecting " .. tostring(name) .. " from the exchange (" .. pile .. ", order " .. tostring(o.id) .. ")")
                    st.pending = { kind = "collect", id = o.id, pile = pile, amount = amount, name = name, at = core.get_update_time() }
                    return "running", "collecting " .. tostring(name)
                end
                log_once("collect " .. tostring(o.id) .. pile, "collect refused: " .. tostring(why))
                if st.collected_since_stash and tostring(why):lower():find("full",1,true) then
                    st.need_stash=true; return "running","freeing inventory space for collections"
                end
            end
        end
    end
    return nil
end

-- The exchange-integrated stash can fail to appear. Try that shortcut only
-- briefly, then close the exchange and walk to the actual stash.
local function exchange_stash_open(ctx, since)
    if core.game_ui.is_open("stash")==true then return true end
    if window_open() and ctx.now-since<STASH_OPEN_FALLBACK_MS then
        if ctx.act.every("exchange_open_stash",1000,ctx.now) then pcall(core.exchange.open_stash) end
        return false,"opening stash beside exchange"
    end
    if window_open() then
        if ctx.act.every("exchange_close_for_stash",800,ctx.now) then pcall(core.game_ui.close,"exchange") end
        return false,"closing exchange to reach physical stash"
    end
    return ctx.act.open_stash(ctx)
end

local function stash_step(ctx)
    if not st.need_stash then return nil end
    if not ctx.enabled(Stash) then
        st.need_stash=false; st.collected_since_stash=false; st.stash_at=nil
        return nil
    end
    st.stash_at=st.stash_at or ctx.now
    if ctx.now-st.stash_at>STASH_LIMIT_MS then
        ctx.event("Currency Exchange: stash timed out; leaving collected items safely in inventory")
        st.need_stash=false; st.collected_since_stash=false; st.stash_at=nil; st.stash_abort=true
        return nil
    end
    local open,why=exchange_stash_open(ctx,st.stash_at)
    if not open then return "running",why end
    local ok,r,n=pcall(Stash.run,ctx)
    if ok and r=="running" then return r,n end
    if not ok or r=="fail" then
        ctx.event("Currency Exchange: stash failed; retaining inventory: "..tostring(n or r))
        st.stash_abort=true
    end
    st.need_stash=false; st.collected_since_stash=false; st.stash_at=nil
    st.counts=nil
    return nil
end

local function load_currency_tabs(ctx)
    if st.tabs_loaded then return nil end
    local sm=ctx.mcfg(Stash.id)
    local names=Stash.list_of(sm.currency_tabs)
    if #names==0 then names=Stash.list_of(sm.dump_tabs) end
    if #names==0 then st.tabs_loaded=true;st.loading_tabs=nil;return nil end
    st.loading_tabs=st.loading_tabs or ctx.now
    if ctx.now-st.loading_tabs>STASH_LIMIT_MS then
        st.tab_failure="currency stash tabs did not load within 45s"
        return nil
    end
    local open,why=exchange_stash_open(ctx,st.loading_tabs)
    if not open then return "running",why end
    local all=Stash.stash_tabs()
    if not all then return "running","reading the stash tabs" end
    for _,n in ipairs(names) do
        for _,t in ipairs(Stash.find_tabs(all,n)) do
            local ready,note=Stash.tab_ready(ctx,t,false)
            if ready==false then return "running",note end
            if ready==nil then st.tab_failure=note or "unreadable currency stash tab";return nil end
        end
    end
    st.tabs_loaded=true;st.loading_tabs=nil;st.counts=nil
    return nil
end

local function worthier(p, q)
    if p.value ~= q.value then return p.value > q.value end
    if (p.uncertain == true) ~= (q.uncertain == true) then return q.uncertain == true end
    return p.cid < q.cid
end

local function rank(cands)
    local d = store()
    local by_value, waiting, since = {}, {}, {}
    for i, c in ipairs(cands) do
        by_value[i] = c
        local e = d.deferred[c.key]
        local first = e and tonumber(e.visit) or nil
        if first ~= nil and d.visit - first >= DEFER_VISITS and not c.negative then
            since[c] = first
            waiting[#waiting + 1] = c
        end
    end
    table.sort(by_value, worthier)
    table.sort(waiting, function(p, q)
        if since[p] ~= since[q] then return since[p] < since[q] end
        return worthier(p, q)
    end)
    local out, taken = {}, {}
    local v, w, value_turn = 1, 1, true
    while #out < #by_value do
        while by_value[v] ~= nil and taken[by_value[v]] do v = v + 1 end
        while waiting[w] ~= nil and taken[waiting[w]] do w = w + 1 end
        local pick = ((value_turn or waiting[w] == nil) and by_value[v]) or waiting[w]
        if pick == nil then break end
        taken[pick] = true
        out[#out + 1] = pick.cid
        value_turn = not value_turn
    end
    return out
end

local function candidate(mc, cid, count, buying)
    local class = classify(mc, cid, buying)
    local s = item_cfg(mc, cid)
    local fiat = fiat_of(s)
    local cp = price_of(cid, fiat)
    local age, all_local = side_state(mc, cp, s.strategy)
    local fp = fiat_price(fiat)
    if fiat_value(fiat) == nil then all_local = false end
    local value = 0
    if fp > 0 and age < math.huge then
        local ok, _, price = order_price(mc, s, count, cp, fiat, buying)
        if ok then value = price * fp end
    end
    return { key = pair_key(cid, fiat), cid = cid, value = value, uncertain = not all_local, negative = class.status == "Negative" }
end

local function build_queue(mc, buying)
    local list = {}
    for _, cid in ipairs(enabled_items(mc)) do
        if not st.map_only or (buying and MAP_RESTOCK[cname(cid)] and item_cfg(mc,cid).mode=="Restock") then
            local count = buying and buy_count(mc, cid) or sell_count(mc, cid)
            if count > 0 then list[#list + 1] = candidate(mc, cid, count, buying) end
        end
    end
    return rank(list)
end

local function contains(list, v)
    for _, x in ipairs(list) do
        if x == v then return true end
    end
    return false
end

local function watch_fiat(mc, fid)
    st.fiat_watch[fid] = owned(fid)
    local q = st.queues and st.queues.restock
    if not q or contains(q, fid) then return end
    local s = mc.items and mc.items[fid]
    if type(s) == "table" and s.enabled and buy_count(mc, fid) > 0 then table.insert(q, 1, fid) end
end

local function fiat_grew()
    for fid, c in pairs(st.fiat_watch) do
        if c < owned(fid) then return true end
    end
    return false
end

local function explore_fiat(fid)
    if st.fiat_probed[fid] then return nil end
    st.fiat_probed[fid] = true
    if load_book(fid, EXALT, EXALT, fid, "fiat", pair_key(fid, EXALT)) then return "wait" end
    return nil
end

local function fresh_for(mc, snap, strategy)
    if not snap then return false end
    local sides = local_sides(snap)
    local primary, secondary
    if strategy == "Bid" then primary, secondary = sides.Bid, sides.Ask else primary, secondary = sides.Ask, sides.Bid end
    if not primary then return false end
    if mc.require_both_sides and not secondary then return false end
    return true
end

local function place(key, want, have, want_amount, have_amount)
    local known = order_ids()
    local r, why = core.exchange.place(cname(want), cname(have), want_amount, have_amount)
    if not r then
        core.log_warning("Bot: exchange: order " .. want_amount .. " " .. cname(want) .. " for " .. have_amount .. " " .. cname(have) .. " refused: " .. tostring(why))
        finish_intent(key, false)
        return nil
    end
    core.log("Bot: exchange: placing order to get " .. want_amount .. " " .. cname(want) .. " for " .. have_amount .. " " .. cname(have) .. " (gold " .. tostring(r.gold_cost) .. ")")
    st.pending = { kind = "place", key = key, known = known, want = want, have = have, at = core.get_update_time() }
    return "placed"
end

local function try_trade(mc, cid, buying)
    local s = item_cfg(mc, cid)
    local fiat = fiat_of(s)
    if cid == fiat then return nil end
    local have, want = cid, fiat
    if buying then have, want = fiat, cid end
    if not buying and fee(cid) == nil then return nil end
    if store().listings[listing_key(have, want)] then return nil end
    local key = pair_key(cid, fiat)
    local verb = buying and "restock " or "sell "
    local g = gold()
    local unit = fee(buying and cid or fiat) or math.huge
    if unit > g or (buying and owned(fiat) == 0) then
        finish_intent(key, false)
        return nil
    end
    local fv = fiat_value(fiat)
    if fv == nil then return explore_fiat(fiat) end
    local count = buying and buy_count(mc, cid) or sell_count(mc, cid)
    if count == 0 or (not buying and owned(cid) == 0) then
        finish_intent(key, false)
        return nil
    end
    local threshold = 0
    if not buying and not s.auto_uncut then
        local tfid = FIAT_IDS[mc.sell_threshold_fiat] or DIVINE
        local tv = fiat_value(tfid)
        if tv == nil then return explore_fiat(tfid) end
        threshold = (mc.sell_threshold or 0) * tv
    end
    local cp = price_of(cid, fiat)
    local age, all_local = side_state(mc, cp, s.strategy)
    local credible = age < PLAN_MAX_AGE
    local cq_price, cq_qty = 0, 0
    if credible then
        local ok, reason, p, q = order_price(mc, s, count, cp, fiat, buying)
        cq_price, cq_qty = p, q
        if ok and not buying and threshold > p * fv then
            log_once("threshold " .. key, "cached order for " .. cname(cid) .. " is below the sell threshold")
            finish_intent(key, false)
            return nil
        end
        if not ok then
            if all_local or intent_open(key) then
                log_once("noprice " .. key .. tostring(buying), "could not settle on a " .. verb .. "price from cached data for " .. cname(cid) .. ": " .. tostring(reason))
                if buying then watch_fiat(mc, fiat) end
                finish_intent(key, false)
                return nil
            end
            credible = false
        end
    end
    local live = st.live[key]
    if not fresh_for(mc, live, s.strategy) then
        if st.tried[key] then
            log_once("stale " .. key, "price is not updating for " .. cname(cid) .. " : " .. cname(fiat))
            finish_intent(key, false)
            return nil
        end
        if not credible then
            if load_book(cid, fiat, want, have, "explore", key) then return "wait" end
            return nil
        end
        if buying then
            if cq_qty * unit > g then
                log_once("gold " .. key, "not enough gold to restock " .. cq_qty .. " " .. cname(cid) .. ", need " .. (cq_qty * unit))
                finish_intent(key, false)
                return nil
            end
            if cq_price > owned(fiat) then
                watch_fiat(mc, fiat)
                finish_intent(key, false)
                return nil
            end
        else
            if cq_price * unit > g then
                log_once("gold " .. key, "not enough gold to list " .. cq_qty .. " " .. cname(cid) .. ", need " .. (cq_price * unit))
                finish_intent(key, false)
                return nil
            end
            if owned(cid) < cq_qty + (s.keep or 0) then
                finish_intent(key, false)
                return nil
            end
        end
        if not begin_validation(key) then return nil end
        if load_book(cid, fiat, want, have, "validation", key) then return "wait" end
        finish_intent(key, false)
        return nil
    end
    local ok, reason, price, qty = order_price(mc, s, count, live_price(live), fiat, buying)
    if not ok then
        core.log("Bot: exchange: could not decide on price to " .. verb .. cname(cid) .. ". Reason: " .. tostring(reason))
        if buying then watch_fiat(mc, fiat) end
        finish_intent(key, false)
        return nil
    end
    if not buying and threshold > price * fv then
        core.log("Bot: exchange: not selling " .. qty .. " " .. cname(cid) .. " for " .. price .. " " .. cname(fiat) .. ": below the sell threshold")
        finish_intent(key, false)
        return nil
    end
    local gold_cost = (buying and qty or price) * unit
    if gold_cost > g then
        core.log("Bot: exchange: not enough gold to " .. verb .. cname(cid) .. ". Need " .. gold_cost .. " gold")
        finish_intent(key, false)
        return nil
    end
    if not begin_validation(key) then return nil end
    local okB, b = pcall(core.exchange.book)
    if not (okB and book_matches(b, want, have) and b.current and not b.loading) then
        st.reselect[key] = (st.reselect[key] or 0) + 1
        if st.reselect[key] <= 2 and load_book(cid, fiat, want, have, "listing", key) then return "wait" end
        finish_intent(key, false)
        return nil
    end
    if buying then return place(key, cid, fiat, qty, price) end
    return place(key, fiat, cid, price, qty)
end

local function remove_item(queue, cid)
    for i, x in ipairs(queue) do
        if x == cid then
            table.remove(queue, i)
            return
        end
    end
end

local function run_queues(mc)
    for _, entry in ipairs({ { st.queues.restock, true }, { st.queues.sell, false } }) do
        local queue, buying = entry[1], entry[2]
        while #queue > 0 do
            if st.recover_why then return false end
            local cid = queue[1]
            local r = try_trade(mc, cid, buying)
            if r == "wait" then return true end
            remove_item(queue, cid)
            if r == "placed" then return true end
        end
    end
    return false
end

local function defer_queues(mc)
    for _, entry in ipairs({ { st.queues.restock, true }, { st.queues.sell, false } }) do
        for _, cid in ipairs(entry[1]) do
            local s = mc.items and mc.items[cid]
            if type(s) == "table" and cid ~= fiat_of(s) and useful(mc, cid, entry[2], true) then
                defer(pair_key(cid, fiat_of(s)), "Slots")
            end
        end
        table.clear(entry[1])
    end
end

local function slots_full()
    local _, s = gold()
    return s ~= nil and s.loaded and (s.free or 1) <= 0
end

local function finish(ctx)
    if st.collected_since_stash and ctx.enabled(Stash) and not st.stash_abort then
        st.need_stash=true;st.finish_after_stash=true
        return "running","stashing collected currency in one batch"
    end
    end_visit()
    if window_open() then pcall(core.game_ui.close, "exchange") end
    if st.mode == "full" then last_run = os.time() end
    st.done = true
    return "done"
end

local function recover_exchange(ctx, why)
    -- Only recover read failures, never replay a pending order placement.
    if st.pending and st.pending.kind~="book" then return "running","settling exchange action before recovery" end
    end_visit()
    M.scan_stop()
    scan_result=nil
    if window_open() then pcall(core.game_ui.close,"exchange") end
    local recent={}
    for _,at in ipairs(recovery.times) do if ctx.now-at<EXCHANGE_RELOG_WINDOW_MS then recent[#recent+1]=at end end
    recovery.times=recent
    if #recent<EXCHANGE_RELOG_MAX and ctx.bot.request_exchange_relog and ctx.bot.request_exchange_relog(ctx,why) then
        recent[#recent+1]=ctx.now
        -- Do not mark this scan complete: re-read prices after re-entering.
        last_scan=0; scan_session=nil; last_run=0
        st=fresh()
        return "running","price feed stalled; re-entering same character"
    end
    recovery.defer_until=ctx.now+EXCHANGE_DEFER_MS
    ctx.event("Currency Exchange: price feed unavailable after retries; deferring exchange for 15 minutes, continuing maps")
    st=fresh(); st.done=true
    return "done"
end

local function prices_due(ctx, mc)
    if not mc.auto_prices then return false end
    local started = ctx.bot.session and ctx.bot.session.started
    if mc.price_on_start ~= false and started ~= nil and scan_session ~= started then return true end
    return os.time() - last_scan >= math.max(1, tonumber(mc.price_interval) or 15) * 60
end

function M.request_map_restock(ctx)
    if ctx.now<recovery.defer_until then return false end
    local mc=ctx.mcfg(M.id)
    if not mc.enabled or not mc.map_crafting_restock or not find_npc() then return false end
    if not ensure_map_restock(mc) then return false end
    st=fresh()
    st.mode="full"
    st.map_only=true
    st.map_request_at=ctx.now
    st.prices=false
    return true
end

function M.need(ctx)
    if ctx.now<recovery.defer_until then return false end
    if st.done then return false end
    if st.mode then return true end
    if not (ctx.area:is_hideout() or ctx.area:is_town()) then return false end
    if not find_npc() then return false end
    local mc = ctx.mcfg(M.id)
    ensure_map_restock(mc)
    ensure_uncut_sales(mc)
    local only_map=mc.map_crafting_restock
    for _,s in pairs(mc.items or {}) do
        if type(s)=="table" and s.enabled and not s.map_crafting then only_map=false; break end
    end
    st.prices = not only_map and prices_due(ctx, mc)
    if st.prices then
        st.mode = "prices"
        return true
    end
    if (mc.run_interval or 0) < MIN_RUN_INTERVAL then mc.run_interval = MIN_RUN_INTERVAL end
    local interval = mc.run_interval * 60 * interval_scale(tostring(last_run))
    if os.time() - last_run >= interval then
        if useful_work(mc) then
            st.mode = "full"
            return true
        end
        last_run = os.time()
    end
    if mc.collect and has_collectable() then
        st.mode = "collect"
        return true
    end
    st.done = true
    return false
end

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    local pr, pn = settle_pending(ctx)
    if pr then return pr, pn end
    if st.recover_why then return recover_exchange(ctx,st.recover_why) end
    if st.map_request_at and ctx.now-st.map_request_at>90000 then
        st.map_request_at=nil
        ctx.event("Currency Exchange: waystone restock timed out, retrying crafting")
        return finish(ctx)
    end
    local sr, sn = stash_step(ctx)
    if sr then return sr,sn end
    if st.stash_abort or st.finish_after_stash then return finish(ctx) end
    if st.loading_tabs then
        local r,n=load_currency_tabs(ctx)
        if r then return r,n end
        if st.tab_failure then ctx.event("Currency Exchange: "..st.tab_failure.."; deferring trade visit");return finish(ctx) end
    end
    local open, why = ensure_open(ctx)
    if open == false then
        ctx.event("Currency Exchange: " .. tostring(why))
        return finish(ctx)
    end
    if not open then return "running", why end
    if st.prices then
        if M.scan_state() == nil and not st.scan_started then
            st.scan_started = true
            local n = M.scan_start(math.max(1, tonumber(mc.price_interval) or 15) * 60)
            if n == 0 and not scan_result then M.scan_stop() end
        end
        if M.scan_state() ~= nil then
            M.scan_tick()
            local i, n = M.scan_state()
            if i then return "running", string.format("loading market prices %d / %d", math.min(i, n), n) end
        end
        if scan_result and scan_result.failed then return recover_exchange(ctx,scan_result.why) end
        scan_result=nil
        st.prices = false
        last_scan = os.time()
        scan_session = ctx.bot.session and ctx.bot.session.started
        if st.mode == "prices" then
            st.mode = nil
            st.done = false
            if not M.need(ctx) then return finish(ctx) end
        end
    end
    local _, state = gold()
    if not (state and state.loaded) then
        st.order_wait=st.order_wait or ctx.now
        if ctx.now-st.order_wait>SCAN_STALL_MS then return recover_exchange(ctx,"exchange order list did not load") end
        if ctx.act.every("exchange_sync", 2000, ctx.now) then pcall(core.exchange.sync) end
        return "running", "waiting for the order list"
    end
    local orders = in_league_orders()
    if not orders then
        st.order_wait=st.order_wait or ctx.now
        if ctx.now-st.order_wait>SCAN_STALL_MS then return recover_exchange(ctx,"exchange orders unreadable") end
        return "running", "reading the orders"
    end
    st.order_wait=nil
    reconcile(orders)
    if st.queues and fiat_grew() then
        st.queues.restock = build_queue(mc, true)
        st.fiat_watch = {}
        return "running", "rebuilding the restock queue"
    end
    local r, n = try_cancel(mc, orders)
    if r then return r, n end
    local free=main_free()
    if st.collected_since_stash and ctx.enabled(Stash) and ((free and free<3) or not main_has_room()) then
        st.need_stash=true; return "running","inventory nearly full; batch stashing collected currency"
    end
    r, n = try_collect(mc, orders)
    if r then return r, n end
    if st.need_stash then return "running", "stashing what was collected" end
    if st.mode == "collect" then return finish(ctx) end
    if not st.visit then
        r, n = load_currency_tabs(ctx)
        if r then return r, n end
        if st.tab_failure then ctx.event("Currency Exchange: "..st.tab_failure.."; deferring trade visit");return finish(ctx) end
        if not window_open() then return "running","reopening exchange after loading stash tabs" end
        st.queues = { restock = build_queue(mc, true), sell = build_queue(mc, false) }
        st.fiat_watch = {}
        begin_visit(state.free or 0)
    end
    if slots_full() then
        defer_queues(mc)
        log_once("slots", "all order slots are in use")
        return finish(ctx)
    end
    local working=run_queues(mc)
    if st.recover_why and not st.pending then return recover_exchange(ctx,st.recover_why) end
    if working then return "running", "trading currency" end
    return finish(ctx)
end

local ui = { sort = nil, q = {}, rows = {}, order = {}, search = { q = "", cat = 1, enabled = 1, mode = 1, min = "", max = "", fiat = 1, threshold = false } }

local function fmt_amount(v)
    local s
    if v >= 100 then
        s = string.format("%.0f", v)
    elseif v >= 10 then
        s = string.format("%.1f", v)
    elseif v >= 1 then
        s = string.format("%.2f", v)
    else
        s = string.format("%.3f", v)
    end
    if string.find(s, "%.") then
        s = string.gsub(s, "0+$", "")
        s = string.gsub(s, "%.$", "")
    end
    return s
end

local function fmt_price(ex)
    local div = fiat_price(DIVINE)
    if div > 0 and ex >= div then return fmt_amount(ex / div) .. " div" end
    return fmt_amount(ex) .. " ex"
end

local function row_data(cid)
    local now = core.get_update_time()
    local r = ui.rows[cid]
    if r and now - r.at < 2000 then return r end
    local quotes = {}
    for _, fname in ipairs(FIAT_NAMES) do
        local fid = FIAT_IDS[fname]
        if fid ~= cid then
            local cp = price_of(cid, fid, true)
            local side = cp.sides.Ask or cp.sides.Bid
            if side then quotes[#quotes + 1] = { fiat = fname, text = fmt_amount(side.Price / side.Quantity) .. " " .. FIAT_AFFIX[fname] } end
        end
    end
    local base = base_price(cid)
    local stashed = owned(cid)
    r = { at = now, quotes = quotes, base = base, stashed = stashed }
    ui.rows[cid] = r
    return r
end

local function unit_price(cid, fname)
    local fp = fiat_price(FIAT_IDS[fname] or EXALT)
    if fp == 0 then return nil end
    return base_price(cid) / fp
end

local function meets_threshold(mc, cid)
    if (mc.items or {})[cid] and mc.items[cid].auto_uncut then return true end
    local tfp = fiat_price(FIAT_IDS[mc.sell_threshold_fiat] or DIVINE)
    if tfp == 0 then return true end
    return base_price(cid) * stash_owned(cid) >= (mc.sell_threshold or 0) * tfp
end

local function ordered(id, keys)
    local choice = ui.sort
    if not choice then return keys end
    local now = core.get_update_time()
    local c = ui.order[id]
    if c and c.choice == choice and c.n == #keys and c.first == keys[1] and now - c.at < 1000 then return c.out end
    local by_value = string.find(choice, "^Value") ~= nil
    local desc = choice == "Name Z to A" or choice == "Value High to Low"
    local out, name, val = {}, {}, {}
    for i, k in ipairs(keys) do
        out[i] = k
        name[k] = string.lower(cname(k))
        if by_value then
            local b = row_data(k).base
            val[k] = (b and b > 0 and b < math.huge) and b or false
        end
    end
    table.sort(out, function(a, b)
        if by_value then
            local ga, gb = val[a] == false and 2 or 1, val[b] == false and 2 or 1
            if ga ~= gb then return ga < gb end
            if val[a] and val[b] and val[a] ~= val[b] then
                if desc then return val[a] > val[b] end
                return val[a] < val[b]
            end
        elseif name[a] ~= name[b] then
            if desc then return name[a] > name[b] end
            return name[a] < name[b]
        end
        if name[a] ~= name[b] then return name[a] < name[b] end
        return a < b
    end)
    ui.order[id] = { choice = choice, n = #keys, first = keys[1], at = now, out = out }
    return out
end

local function index_of(list, v)
    for i, x in ipairs(list) do
        if x == v then return i end
    end
    return 1
end

local function bulk_editor(mc, title, id, keys)
    local im = core.imgui
    local function apply(field, value)
        for _, k in ipairs(keys) do item_cfg(mc, k)[field] = value end
        ui.rows = {}
        Store.touch()
    end
    im.push_id("bulk_" .. id)
    im.align_text_to_frame_padding()
    im.text("Set all " .. title .. ":")
    im.same_line()
    im.text_disabled("Enable")
    im.same_line()
    if im.small_button("All##en") then apply("enabled", true) end
    im.same_line()
    if im.small_button("None##en") then apply("enabled", false) end
    im.same_line()
    im.text_disabled("| Strategy")
    for _, sname in ipairs(M.STRATEGIES) do
        im.same_line()
        if im.small_button(sname .. "##st") then apply("strategy", sname) end
        if im.is_item_hovered() then im.set_tooltip(STRATEGY_TIPS[sname]) end
    end
    im.text_disabled("Fiat")
    for _, fname in ipairs(FIAT_NAMES) do
        im.same_line()
        if im.small_button(FIAT_SHORT[fname] .. "##fi") then apply("fiat", fname) end
        if im.is_item_hovered() then im.set_tooltip("Set the trading currency to " .. fname .. " for all " .. title .. ".") end
    end
    im.same_line()
    im.text_disabled("| Mode")
    for _, mname in ipairs(M.MODES) do
        im.same_line()
        if im.small_button(mname .. "##mo") then apply("mode", mname) end
    end
    im.pop_id()
end

local function sort_selector(id)
    local kit = core.ui.kit
    kit.field("Sort", function()
        local idx = 0
        for i, c in ipairs(SORT_CHOICES) do
            if c == ui.sort then idx = i end
        end
        local ch, i = kit.dropdown("ex_sort_" .. id, SORT_CHOICES, idx, { placeholder = "Choose order" })
        if ch and SORT_CHOICES[i] then
            ui.sort = SORT_CHOICES[i]
            ui.order = {}
        end
    end)
end

local function item_table(mc, id, keys)
    local im = core.imgui
    if #keys == 0 then
        im.text_disabled("No items.")
        return
    end
    local rows = keys
    if #keys > SEARCH_MIN_COUNT then
        local ch, v = core.ui.kit.input("ex_q_" .. id, ui.q[id] or "", { hint = "Item name" })
        if ch then ui.q[id] = v end
        local query = string.lower(ui.q[id] or "")
        if query ~= "" then
            rows = {}
            for _, k in ipairs(keys) do
                if string.find(string.lower(cname(k)), query, 1, true) then rows[#rows + 1] = k end
            end
        end
    end
    rows = ordered(id, rows)
    local theme = core.ui.theme()
    local rh = im.get_frame_height_with_spacing()
    local h = math.min(LIST_MAX_HEIGHT, (#rows + 1) * rh + 8)
    if not im.begin_table("ex_tbl_" .. id, 9, { row_bg = true, borders_inner_h = true, scroll_y = true, h = h, sizing = "fixed_fit" }) then return end
    im.table_setup_column("Enabled", { width = 56, width_fixed = true })
    im.table_setup_column("Item Name", { width_stretch = true })
    im.table_setup_column("Value", { width = 170, width_fixed = true })
    im.table_setup_column("Strategy", { width = 90, width_fixed = true })
    im.table_setup_column("Fiat", { width = 110, width_fixed = true })
    im.table_setup_column("Mode", { width = 90, width_fixed = true })
    im.table_setup_column("Keep", { width = 100, width_fixed = true })
    im.table_setup_column("Stashed", { width = 60, width_fixed = true })
    im.table_setup_column("Total", { width = 80, width_fixed = true })
    im.table_headers_row()
    for _, cid in ipairs(rows) do
        local s = item_cfg(mc, cid)
        local r = row_data(cid)
        im.push_id("ex_" .. cid)
        im.table_next_row()
        im.table_next_column()
        local ch, v = im.checkbox("##en", s.enabled == true)
        if ch then
            s.enabled = v
            Store.touch()
        end
        im.table_next_column()
        im.align_text_to_frame_padding()
        im.text(cname(cid))
        im.table_next_column()
        im.align_text_to_frame_padding()
        if #r.quotes > 0 then
            for i, q in ipairs(r.quotes) do
                if i > 1 then im.same_line() end
                if q.fiat == s.fiat then im.text_colored(theme.accent, q.text) else im.text_disabled(q.text) end
            end
            if im.is_item_hovered() then im.set_tooltip("Observed exchange quotes; the configured fiat is highlighted.") end
        elseif r.base > 0 then
            im.text_disabled("~" .. fmt_price(r.base))
            if im.is_item_hovered() then im.set_tooltip("No observed quote on the exchange; estimated price.") end
        else
            im.text_disabled("-")
        end
        im.table_next_column()
        im.set_next_item_width(-1)
        local cs, si = im.combo("##st", index_of(M.STRATEGIES, s.strategy), M.STRATEGIES)
        if cs and M.STRATEGIES[si] then
            s.strategy = M.STRATEGIES[si]
            Store.touch()
        end
        if im.is_item_hovered() then im.set_tooltip("The selling strategy decides what price the item will be sold for.\n" .. (STRATEGY_TIPS[s.strategy] or "")) end
        im.table_next_column()
        im.set_next_item_width(-1)
        local cf, fi = im.combo("##fi", index_of(FIAT_NAMES, s.fiat), FIAT_NAMES)
        if cf and FIAT_NAMES[fi] then
            s.fiat = FIAT_NAMES[fi]
            ui.rows[cid] = nil
            Store.touch()
        end
        im.table_next_column()
        im.set_next_item_width(-1)
        local modes = M.MODES
        if not contains(modes, s.mode) then modes = { "Sell", "Restock", s.mode } end
        local cm, mi = im.combo("##mo", index_of(modes, s.mode), modes)
        if cm and modes[mi] then
            s.mode = modes[mi]
            Store.touch()
        end
        im.table_next_column()
        im.set_next_item_width(-1)
        local ck, kv = im.input_int("##keep", math.floor(tonumber(s.keep) or 0), 1)
        if ck then
            s.keep = math.max(0, math.floor(tonumber(kv) or 0))
            Store.touch()
        end
        im.table_next_column()
        im.align_text_to_frame_padding()
        im.text(r.stashed > 0 and tostring(r.stashed) or "-")
        im.table_next_column()
        im.align_text_to_frame_padding()
        if r.base > 0 and r.stashed > 0 then im.text(fmt_price(r.base * r.stashed)) else im.text("-") end
        im.pop_id()
    end
    im.end_table()
end

local function general(mc, W)
    local kit = core.ui.kit
    kit.section("General Settings")
    W.toggle(mc, "map_crafting_restock", "Waystone currency restock", "Creates missing restock rules and retries crafting on currency shortage; no automatic sell rules")
    W.number(mc, "run_interval", "Minimum Run Interval", { min = MIN_RUN_INTERVAL, max = 1440, unit = "min", detail = "Minimum wait between runs (min 10); up to 15% extra is added" })
    W.toggle(mc, "collect", "Collect Items", "Whether to collect items from completed exchanges")
    W.toggle(mc, "cancel_listings", "Cancel Listings After", "Whether to cancel listings after a certain time")
    if mc.cancel_listings then
        W.number(mc, "cancel_after", "Cancel after", { min = 0, max = 100000, unit = "min", detail = "How long to wait before cancelling listings" })
    end
    kit.field("Unknown prices", function()
        local i, n, got = M.scan_state()
        if i then
            kit.text(string.format("Loading %d / %d (%d priced)", math.min(i, n), n, got), { muted = true })
        elseif kit.button("Load from the exchange", { kind = "secondary" }) then
            if core.exchange.is_open() == true then M.scan_start() else core.log("Bot: exchange: open the Currency Exchange first") end
        end
    end, { detail = "Reads the market of every currency poe.ninja has no price for (about 0.5 s each); the Currency Exchange must be open" })
    W.toggle(mc, "auto_prices", "Load unknown prices automatically", "Reads the market of currencies poe.ninja has no price for during exchange visits")
    if mc.auto_prices then
        W.toggle(mc, "price_on_start", "Load when the bot starts")
        W.number(mc, "price_interval", "Load every", { min = 1, max = 1440, unit = "min", detail = "Visits the exchange for this even when there is nothing to trade" })
    end
    kit.section("Pricing")
    W.toggle(mc, "auto_uncut_sell", "Auto-sell uncut gems", "Creates market-priced Exalted Orb sell rules for uncut skill, spirit and support gems. Only generated gem rules bypass the global sell threshold; normal price and gold safeguards still apply.")
    W.number(mc, "sell_threshold", "Sell Threshold", { min = 0, max = 100000, detail = "Do not sell an item when the order is worth less than this" })
    W.choice(mc, "sell_threshold_fiat", "Sell Threshold Currency", FIAT_NAMES, "The currency used to calculate the sell threshold")
    W.number(mc, "max_slippage", "Max Slippage", { min = 0, max = 50, unit = "%", detail = "How far past the best price an order may reach to cross more of the book; 0 = best price only" })
    W.number(mc, "target_undercut", "Target Undercut", { min = 0, max = 100, unit = "%", detail = "Target undercut for the Undercut strategy (ignores Max Slippage)" })
    W.number(mc, "max_undercut", "Max Undercut", { min = 0, max = 100, unit = "%", detail = "Maximum undercut; a target deeper than this refuses the order" })
    W.number(mc, "min_stock_value", "Min Value Price Acceptance", { min = 0, max = 1000000, unit = "ex", detail = "Minimum value of standing orders near the best price for a price to be accepted" })
    W.toggle(mc, "require_both_sides", "Require Both Sides Acceptance", "Require both the bid and ask prices to be present")
end

local function search_tab(mc)
    local kit = core.ui.kit
    local cat = currencies()
    local s = ui.search
    local cat_names, cat_sel = { "None" }, { {} }
    for _, main in ipairs(cat.tree.order) do
        cat_names[#cat_names + 1] = "[Main] " .. main.name
        cat_sel[#cat_sel + 1] = { main = main }
        if #main.order > 1 then
            for _, sub in ipairs(main.order) do
                cat_names[#cat_names + 1] = "[Sub] " .. sub.name
                cat_sel[#cat_sel + 1] = { main = main, sub = sub }
            end
        end
    end
    if s.cat > #cat_names then s.cat = 1 end
    local ch, v = kit.input("ex_search_name", s.q, { hint = "Item name" })
    if ch then s.q = v end
    kit.field("Category", function()
        local c, i = kit.dropdown("ex_search_cat", cat_names, s.cat)
        if c then s.cat = i end
    end)
    kit.field("Enabled / Mode", function()
        local c1, i1 = kit.dropdown("ex_search_en", { "All", "Enabled", "Disabled" }, s.enabled, { width = 120 })
        if c1 then s.enabled = i1 end
        kit.same_line()
        local c2, i2 = kit.dropdown("ex_search_mode", { "All", "Sell", "Restock" }, s.mode, { width = 120 })
        if c2 then s.mode = i2 end
    end)
    kit.field("Price Range", function()
        local c1, v1 = kit.input("ex_search_min", s.min, { hint = "Min", width = 70 })
        if c1 then s.min = v1 end
        kit.same_line()
        local c2, v2 = kit.input("ex_search_max", s.max, { hint = "Max", width = 70 })
        if c2 then s.max = v2 end
        kit.same_line()
        local c3, i3 = kit.dropdown("ex_search_fiat", FIAT_NAMES, s.fiat, { width = 110 })
        if c3 then s.fiat = i3 end
    end, { detail = "Unit price in the selected fiat; items without a known price are still shown" })
    kit.field("Threshold", function()
        local c, val = kit.switch("ex_search_thr", s.threshold, { tooltip = "Only items whose stashed value reaches the sell threshold" })
        if c then s.threshold = val end
    end)
    local query = string.lower(s.q or "")
    local minp, maxp = tonumber(s.min), tonumber(s.max)
    local filtering = query ~= "" or s.cat > 1 or s.enabled > 1 or s.mode > 1 or minp ~= nil or maxp ~= nil or s.threshold
    local matches = {}
    if filtering then
        local pick = cat_sel[s.cat] or {}
        local cands = pick.sub and pick.sub.keys or (pick.main and pick.main.keys) or cat.keys
        local want_en = s.enabled == 2 and true or (s.enabled == 3 and false or nil)
        local want_mode = s.mode == 2 and "Sell" or (s.mode == 3 and "Restock" or nil)
        for _, k in ipairs(cands) do
            local it = mc.items and mc.items[k]
            local en = type(it) == "table" and it.enabled == true
            local mode = type(it) == "table" and it.mode or M.ITEM_DEFAULTS.mode
            local keep = (want_en == nil or en == want_en) and (want_mode == nil or mode == want_mode)
                and (query == "" or string.find(string.lower(cname(k)), query, 1, true) ~= nil)
            if keep and (minp ~= nil or maxp ~= nil) then
                local price = unit_price(k, FIAT_NAMES[s.fiat])
                keep = price == nil or ((minp == nil or price >= minp) and (maxp == nil or price <= maxp))
            end
            if keep and s.threshold then keep = meets_threshold(mc, k) end
            if keep then matches[#matches + 1] = k end
        end
    end
    kit.separator()
    kit.section("Search Results")
    bulk_editor(mc, "search results", "search_results", matches)
    sort_selector("search")
    item_table(mc, "search_items", matches)
end

local function items_tab(mc)
    local im = core.imgui
    local cat = currencies()
    bulk_editor(mc, "items", "all_items", cat.keys)
    sort_selector("settings")
    for _, main in ipairs(cat.tree.order) do
        local visible = im.collapsing_header("[Main] " .. main.name .. "##ex_main_" .. main.name)
        if visible then
            if #main.order ~= 1 then bulk_editor(mc, "items in " .. main.name, "main_" .. main.name, main.keys) end
            for _, sub in ipairs(main.order) do
                local sid = main.name .. "_" .. sub.name
                if #main.order == 1 then
                    bulk_editor(mc, "items in " .. sub.name, "sub_" .. sid, sub.keys)
                    item_table(mc, "tree_" .. sid, sub.keys)
                elseif im.tree_node("[Sub] " .. sub.name .. "##ex_sub_" .. sid) then
                    bulk_editor(mc, "items in " .. sub.name, "sub_" .. sid, sub.keys)
                    item_table(mc, "tree_" .. sid, sub.keys)
                    im.tree_pop()
                end
            end
        end
    end
end

function M.settings(mc, W)
    local kit = core.ui.kit
    local tab = mc.selected_tab or 3
    local ch, t = kit.tabs("exchange_tabs", { "General", "Items", "Search" }, tab)
    if ch then
        mc.selected_tab = t
        Store.touch()
    end
    tab = ch and t or tab
    if tab == 1 then
        general(mc, W)
        return
    end
    if #currencies().keys == 0 then
        kit.text("Open the Currency Exchange once in game, then the currencies show up here.", { muted = true })
        return
    end
    if tab == 2 then items_tab(mc) else search_tab(mc) end
end

function M.on_area()
    end_visit()
    st = fresh()
    scan=nil;scan_result=nil
end

function M.scan_start(max_age)
    if #currencies().keys==0 then
        scan=nil;scan_result={failed=true,why="currency catalogue did not load"};return 0
    end
    local ids = {}
    for id, c in pairs(currencies().by_id) do
        if id ~= EXALT and c.name and chaos_of(id) == nil then
            local snap = cached_snap(id, EXALT)
            if snap == nil or (max_age and os.time() - (snap.at or 0) >= max_age) then ids[#ids + 1] = id end
        end
    end
    table.sort(ids, function(x, y) return cname(x) < cname(y) end)
    local now=core.get_update_time()
    scan_result=nil
    scan = { ids = ids, i = 0, started = now, progress=now, got = 0, failures=0 }
    core.log("Bot: exchange: loading market prices for " .. #ids .. " currencies without a price")
    return #ids
end

function M.scan_stop()
    scan = nil;scan_result=nil
end

function M.scan_state()
    if not scan then return nil end
    return scan.i, #scan.ids, scan.got
end

function M.scan_tick()
    if not scan then return end
    local now = core.get_update_time()
    local function failed(why)
        save()
        scan_result={failed=true,why=why}
        core.log_warning("Bot: exchange: market scan stalled: "..why)
        scan=nil
    end
    if core.exchange.is_open() ~= true then
        failed("price loading stopped, exchange window closed")
        return
    end
    if now-scan.progress>SCAN_STALL_MS then failed("market prices made no progress for 30s");return end
    local okB, b = pcall(core.exchange.book)
    if not scan.ready then
        if okB and b and b.have and b.have.id == EXALT then
            scan.ready = true;scan.progress=now
        else
            if not scan.at or now - scan.at > REPLY_TIMEOUT_MS then
                if okB and b and b.want and b.want.id == EXALT then pick_neutral(EXALT, EXALT) else core.exchange.select(nil, cname(EXALT), { wait = false }) end
                scan.at = now
            end
            return
        end
    end
    if scan.cur then
        if okB and book_matches(b,scan.cur,EXALT) and b.current and not b.loading then
            local snap = parse_book(b, scan.cur, EXALT)
            if snap then
                store().books[pair_key(scan.cur, EXALT)] = snap
                scan.got = scan.got + 1
                scan.progress=now;scan.failures=0
            else scan.failures+=1 end
            scan.cur = nil
        elseif now - scan.at > REPLY_TIMEOUT_MS then
            core.log("Bot: exchange: no market answer for " .. cname(scan.cur))
            scan.failures+=1;scan.cur=nil
        else
            return
        end
    end
    if scan.failures>=QUOTE_FAIL_LIMIT then failed("three consecutive currency price requests failed");return end
    if now<(scan.next_try or 0) then return end
    scan.i = scan.i + 1
    local id = scan.ids[scan.i]
    if not id then
        save()
        if scan.got==0 and #scan.ids>0 then failed("no market prices loaded");return end
        core.log(string.format("Bot: exchange: loaded %d market prices in %.1f s", scan.got, (now - scan.started) / 1000))
        scan_result={failed=false}; scan=nil
        return
    end
    local r, why = core.exchange.select(cname(id), nil, { wait = false })
    if not r then
        core.log("Bot: exchange: pick refused for " .. cname(id) .. ": " .. tostring(why))
        scan.failures+=1;scan.i-=1;scan.next_try=now+1000
        return
    end
    scan.cur, scan.at = id, now
end

return M
