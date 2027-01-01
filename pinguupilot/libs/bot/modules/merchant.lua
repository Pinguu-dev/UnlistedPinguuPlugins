local Rules = require("bot.rules")
local Items = require("bot.items")
local Store = require("bot.store")
local King = require("bot.king")
local Stash = require("bot.modules.stash")

local M = {
    id = "merchant",
    name = "Merchant's Tab",
    icon = "store",
    scope = "town",
    default_on = false,
    text = "Lists items from your stash in your Merchant's Tab, lowers their prices over time and collects the earnings.",
    defaults = {
        enabled = false,
        list_items = false,
        skip_listing_others = true,
        reprice = false,
        skip_reprice_others = true,
        withdraw_earnings = false,
        rules = {},
        ignore = {},
        repricing = {},
    },
}

local ANGE = "Metadata/NPC/Hideout/Ange"
local HIDEOUT_FLAG = "ThisIsMyHideout"
local ENABLED_CODES = { "divine", "exalted", "chaos", "annul" }
local OPEN_TIMEOUT_MS = 60000
local OPEN_GAP_MS = 5000
local WAIT_SAFETY_MS = 3000
local CACHE_KEY = "bot_merchant_listings"
local INTERVAL_EXTRA = 0.15

M.LISTING_DEFAULTS = {
    price = 1, currency = "divine", fixed = false,
    any_stash = false, stash_tabs = "", any_merchant = false, merchant_tabs = "",
}

M.REPRICE_DEFAULTS = {
    name = "Default", enabled = true, lowering_pct = 10, min_interval = 10,
    all_tabs = false, tabs = "", codes = {}, switch = true, switch_codes = {}, min_values = {},
    floor = false, floor_amount = 1, floor_code = "chaos", delete_at_floor = false,
}

M.ENABLED_CODES = ENABLED_CODES

local function fresh()
    return {
        phase = "listing", open_since = nil, open_last = 0, unavailable = false,
        wait = nil, skip = {}, tries = {}, wd_skip = {}, wd_tries = {}, from_stash = {},
        withdraw_done = false, round_withdrawn = 0, round_failed = false,
        queue = nil, del_queue = nil, current = nil,
        earn_skip = {}, withdrew = false, logged = {},
    }
end

local st = fresh()

local function complete(t, base)
    for k, v in pairs(base) do
        if t[k] == nil then t[k] = Store.copy(v) end
    end
    return t
end

local function configs(mc)
    mc.repricing = mc.repricing or {}
    if #mc.repricing == 0 then mc.repricing[1] = Store.copy(M.REPRICE_DEFAULTS) end
    for _, c in ipairs(mc.repricing) do complete(c, M.REPRICE_DEFAULTS) end
    for _, r in ipairs(mc.rules or {}) do complete(r, M.LISTING_DEFAULTS) end
    return mc.repricing
end
M.configs = configs

local function note_once(ctx, key, text)
    if st.logged[key] then return end
    st.logged[key] = true
    ctx.event(text)
end

local code_info = nil

local function codes()
    if code_info then return code_info end
    local ok, list = pcall(core.merchant.currency_codes)
    if not ok or type(list) ~= "table" or #list == 0 then return {} end
    local out = {}
    for _, c in ipairs(list) do
        if c.code and c.code ~= "mirror" then out[c.code] = c end
    end
    code_info = out
    return out
end

local function code_name(code)
    local c = codes()[code]
    return c and c.name or tostring(code)
end
M.code_name = code_name

local function code_value(code)
    local c = codes()[code]
    if not c then return nil end
    local ok, p = pcall(core.economy.get_price, c.id or c.name)
    if not ok or type(p) ~= "table" then return nil end
    local v = tonumber(p.chaos)
    if not v or v <= 0 then return nil end
    return v
end
M.code_value = code_value

local function sorted_codes()
    local out = {}
    for _, code in ipairs(ENABLED_CODES) do
        local v = code_value(code)
        if v and v > 0 then out[#out + 1] = { code = code, value = v } end
    end
    table.sort(out, function(a, b) return a.value > b.value end)
    return out
end

local function set_of(text)
    local out = {}
    for _, n in ipairs(Stash.list_of(text)) do out[tostring(n):lower()] = true end
    return out
end

local function stackable(row)
    return (tonumber(row.max_stack) or 1) > 1
end

local function select_config(item, eligible)
    local best, best_value = nil, -math.huge
    for _, rule in ipairs(item.matching) do
        if eligible(rule) then
            local v = code_value(rule.currency)
            if v and v > 0 then
                local value = (tonumber(rule.price) or 0) * v
                if best_value < value then best, best_value = rule, value end
            end
        end
    end
    return best
end

local function matching_rules(mc, row)
    local item = Items.normalize(row, true)
    if Rules.first(mc.ignore, item) then return nil end
    local out = {}
    for _, rule in ipairs(mc.rules or {}) do
        if Rules.matches(rule, item) then out[#out + 1] = complete(rule, M.LISTING_DEFAULTS) end
    end
    if #out == 0 then return nil end
    return { item = item, matching = out }
end

local function listing_config(mc, row, stash_tab_name)
    if stackable(row) or King.keeps(row) then return nil end
    local m = matching_rules(mc, row)
    if not m then return nil end
    return select_config(m, function(rule)
        if stash_tab_name == nil then return true end
        return rule.any_stash == true or set_of(rule.stash_tabs)[tostring(stash_tab_name):lower()] == true
    end)
end
M.listing_config = listing_config

local function fixed_config(mc, tab_name, row)
    local m = matching_rules(mc, row)
    if not m then return nil end
    local cfg = select_config(m, function(rule)
        return rule.any_merchant == true or set_of(rule.merchant_tabs)[tostring(tab_name):lower()] == true
    end)
    if cfg and cfg.fixed == true then return cfg end
    return nil
end

local function reprice_config(mc, tab_name)
    for _, c in ipairs(configs(mc)) do
        if c.enabled then
            if c.all_tabs then return c end
            if set_of(c.tabs)[tostring(tab_name):lower()] then return c end
        end
    end
    return nil
end

local function min_price_value(c)
    if not c.floor then return nil end
    local v = code_value(c.floor_code)
    if not v or v == 0 then return nil end
    return c.floor_amount * v
end

local function next_price_simple(c, amount, code)
    local min_amount = 1
    local min_value = min_price_value(c)
    if min_value ~= nil then
        local v = code_value(code)
        if not v or v == 0 then return nil end
        min_amount = math.max(1, math.ceil(min_value / v))
    end
    local target = amount * (1 - c.lowering_pct / 100)
    local high = math.ceil(target)
    if high < amount and min_amount <= high then return high, code end
    local low = math.floor(target)
    if low < amount and min_amount <= low then return low, code end
    return nil
end

local function next_price_switching(c, amount, code)
    local v = code_value(code)
    if not v or v == 0 then return nil end
    local value = amount * v
    local min_value = min_price_value(c) or 0
    local target = value * (1 - c.lowering_pct / 100)
    for _, e in ipairs(sorted_codes()) do
        if c.codes[e.code] then
            local min_amount = c.min_values[e.code] or 1
            local high = math.ceil(target / e.value)
            if high >= 1 and min_amount <= high and value > high * e.value and min_value <= high * e.value then
                return high, e.code
            end
            local low = math.floor(target / e.value)
            if low >= 1 and min_amount <= low and value > low * e.value and min_value <= low * e.value then
                return low, e.code
            end
        end
    end
    return nil
end

local function next_price(c, amount, code)
    if not c.codes[code] then return nil end
    if c.switch and c.switch_codes[code] then return next_price_switching(c, amount, code) end
    return next_price_simple(c, amount, code)
end
M.next_price = next_price

local function should_delete(c, amount, code)
    if not c.delete_at_floor then return false end
    local min_value = min_price_value(c)
    if min_value == nil or amount == nil or code == nil then return false end
    local v = code_value(code)
    if not v or v == 0 then return false end
    if min_value >= amount * v then return true end
    if not c.codes[code] or c.lowering_pct <= 0 then return false end
    return next_price(c, amount, code) == nil
end

local function shop_tabs()
    local ok, tabs = pcall(core.merchant.tabs)
    if not ok or type(tabs) ~= "table" then return nil end
    local out = {}
    for _, t in ipairs(tabs) do
        if t.kind == "shop" then out[#out + 1] = t end
    end
    table.sort(out, function(a, b) return (a.order or a.index) < (b.order or b.index) end)
    return out
end

local function others_present(ctx)
    local party = {}
    local okP, members = pcall(core.party.get_members)
    if okP and type(members) == "table" then
        for _, m in ipairs(members) do
            if m.name then party[m.name] = true end
        end
    end
    local me = ctx.me:get_id()
    for _, e in ipairs(core.object_manager.get_entities({ kind = "player" }) or {}) do
        if e:get_id() ~= me then
            local okN, name = pcall(e.get_name, e)
            if not (okN and name and party[name]) then return true end
        end
    end
    return false
end

local function my_hideout(ctx)
    if not ctx.area:is_hideout() then return false end
    local ok, set = pcall(core.quests.is_flag_set, HIDEOUT_FLAG)
    if ok and set == false then return false end
    return true
end

local function interval_scale(key)
    local h = tonumber(string.sub(core.util.fnv1a(key), 1, 6), 16) or 0
    return 1 + (h % 1000) / 1000 * INTERVAL_EXTRA
end

local cache = nil

local function listing_cache()
    if cache == nil then
        local v = core.storage.get(CACHE_KEY)
        cache = type(v) == "table" and v or {}
    end
    return cache
end

local function tab_key(t)
    return tostring(t.index) .. ":" .. tostring(t.name)
end

local function item_key(it)
    return tostring(it.x) .. ":" .. tostring(it.y) .. ":" .. tostring(it.id) .. ":" .. tostring(it.note)
end

local function sync_cache(tabs)
    local c = listing_cache()
    local changed = false
    local now = os.time()
    for _, t in ipairs(tabs) do
        local ok, rows = pcall(core.merchant.item_rows, t.index)
        if ok and type(rows) == "table" then
            local key = tab_key(t)
            local tc = c[key]
            if tc == nil then
                tc = {}
                c[key] = tc
                changed = true
            end
            local seen = {}
            for _, it in ipairs(rows) do
                local k = item_key(it)
                seen[k] = true
                if tc[k] == nil then
                    tc[k] = now
                    changed = true
                end
            end
            for k in pairs(tc) do
                if not seen[k] then
                    tc[k] = nil
                    changed = true
                end
            end
        end
    end
    if changed then core.storage.set(CACHE_KEY, c) end
end

local function remember(t, it)
    local c = listing_cache()
    local key = tab_key(t)
    c[key] = c[key] or {}
    local k = item_key(it)
    if c[key][k] == nil then
        c[key][k] = os.time()
        core.storage.set(CACHE_KEY, c)
    end
end

local function listing_time(t, it)
    local tc = listing_cache()[tab_key(t)]
    return tc and tc[item_key(it)] or nil
end

local function shop_open()
    local ok, open = pcall(core.merchant.is_shop_open)
    return ok and open == true
end

local function ensure_shop(ctx)
    if shop_open() then
        st.open_since = nil
        return true
    end
    if st.unavailable then return false, "the Merchant's Tab did not open" end
    if st.open_since == nil or ctx.now - st.open_last > OPEN_GAP_MS then st.open_since = ctx.now end
    st.open_last = ctx.now
    if ctx.now - st.open_since >= OPEN_TIMEOUT_MS then
        st.unavailable = true
        ctx.event("Merchant's Tab did not open in " .. (OPEN_TIMEOUT_MS / 1000) .. " s, skipping it this town run")
        return false, "the Merchant's Tab did not open"
    end
    local ange = core.npc.find(ANGE, { max_distance = 400 })
    if not ange then return false, "Ange not found" end
    local res, why = ctx.act.open_service(ctx, ange, "ManageAsyncTrade", "merchant_shop", function()
        local r, w = core.merchant.request_shop()
        return r ~= nil, w
    end)
    if res == "fail" then return false, "Ange unreachable: " .. tostring(why) end
    return nil, res == "moving" and "walking to Ange" or "opening the Merchant's Tab"
end

local function load_tabs(ctx)
    local tabs = shop_tabs()
    if not tabs then return true, "reading the Merchant's Tab" end
    local loading = {}
    for _, t in ipairs(tabs) do
        local ok, rows, why = pcall(core.merchant.item_rows, t.index)
        if ok and rows == nil and why == "tab_not_loaded" then
            loading[#loading + 1] = tostring(t.name)
            pcall(core.merchant.load_tab, t.index)
        end
    end
    if #loading > 0 then return true, "loading merchant tabs: " .. table.concat(loading, ", ") end
    sync_cache(tabs)
    return false, nil
end

local function open_and_loaded(ctx)
    local open, why = ensure_shop(ctx)
    if open == false then return "skip", why end
    if not open then return "running", why end
    local busy, note = load_tabs(ctx)
    if busy then return "running", note end
    return nil
end

local function signature(row)
    return tostring(row.id) .. "|" .. tostring(row.unique_name or row.name) .. "|" .. tostring(row.ilvl) .. "|" .. tostring(row.rarity)
end

local function main_listable(mc)
    for _, row in ipairs(Items.main()) do
        local k = tostring(row.item_id)
        local sig = signature(row)
        if not st.skip[k] and (st.from_stash[sig] or 0) > 0 and row.locked_in_place ~= true then
            local cfg = listing_config(mc, row, nil)
            if cfg then return row, cfg end
        end
    end
    return nil
end

local function in_main(item_id)
    for _, row in ipairs(Items.main()) do
        if row.item_id == item_id then return true end
    end
    return false
end

local function settle_list(ctx)
    local w = st.wait
    if not (w and w.kind == "list") then return nil end
    local still = in_main(w.item_id)
    if still and ctx.now - w.at < WAIT_SAFETY_MS then return "running", "waiting for " .. tostring(w.name) .. " to be listed" end
    st.wait = nil
    if not still then st.from_stash[w.sig] = math.max(0, (st.from_stash[w.sig] or 1) - 1) end
    return nil
end

local function list_step(ctx, mc, row, cfg)
    local tabs = shop_tabs() or {}
    local wanted = set_of(cfg.merchant_tabs)
    local k = tostring(row.item_id)
    for _, t in ipairs(tabs) do
        if t.locked ~= true and (cfg.any_merchant == true or wanted[tostring(t.name):lower()]) then
            local okF, cell = pcall(core.inventory.find_space, row.w or 1, row.h or 1, { shop_tab = t.index })
            if okF and cell then
                st.tries[k] = (st.tries[k] or 0) + 1
                if st.tries[k] > 3 then break end
                local r, why = core.merchant.list(row.item_id, t.index, cfg.price, cfg.currency)
                if r then
                    core.log("Bot: listing " .. tostring(row.name) .. " for " .. tostring(cfg.price) .. " " .. tostring(cfg.currency) .. " in merchant tab " .. tostring(t.name))
                    st.wait = { kind = "list", item_id = row.item_id, name = row.name, sig = signature(row), at = ctx.now }
                    return "running", "listing " .. tostring(row.name)
                end
                ctx.log_once("merchant list " .. tostring(why), "Bot: listing refused: " .. tostring(why))
                break
            end
        end
    end
    st.skip[k] = true
    st.round_failed = true
    return "running", "can't list " .. tostring(row.name) .. ", keeping it in the inventory"
end

local function source_tabs(mc, all)
    local any = false
    local names = {}
    for _, r in ipairs(mc.rules or {}) do
        if r.enabled ~= false then
            if r.any_stash == true then any = true end
            for n in pairs(set_of(r.stash_tabs)) do names[n] = true end
        end
    end
    local out = {}
    for _, t in ipairs(all) do
        if not t.is_folder and t.record ~= nil and t.supported ~= false and t.name and t.name ~= "" and not t.remove_only then
            if any or names[tostring(t.name):lower()] then out[#out + 1] = t end
        end
    end
    return out
end

local function withdraw_step(ctx, mc)
    local open, note = ctx.act.open_stash(ctx)
    if not open then return "running", note end
    local all = Stash.stash_tabs()
    if not all then return "running", "reading the stash tabs" end
    local w = st.wait
    if w and w.kind == "withdraw" then
        local still = false
        for _, it in ipairs(core.stash.get_item_rows({ record = w.record }) or {}) do
            if tostring(it.item_id) == w.key then still = true break end
        end
        if still and ctx.now - w.at < WAIT_SAFETY_MS then return "running", "taking items to list" end
        st.wait = nil
        if not still then
            st.from_stash[w.sig] = (st.from_stash[w.sig] or 0) + 1
            st.round_withdrawn = st.round_withdrawn + 1
        end
    end
    for _, t in ipairs(source_tabs(mc, all)) do
        local ready, why = Stash.tab_ready(ctx, t, false)
        if ready == false then return "running", why end
        if ready then
            local ok, items = pcall(core.stash.get_items, { record = t.record })
            for _, row in ipairs((ok and type(items) == "table" and items) or {}) do
                local k = tostring(t.record) .. ":" .. tostring(row.item_id)
                if not st.wd_skip[k] and listing_config(mc, row, t.name) then
                    local okF, cell = pcall(core.inventory.find_space, row.w or 1, row.h or 1, "main")
                    if not okF or not cell then return nil end
                    local shown, why2 = Stash.tab_ready(ctx, t, true)
                    if shown == false then return "running", why2 end
                    if shown == nil then break end
                    st.wd_tries[k] = (st.wd_tries[k] or 0) + 1
                    if st.wd_tries[k] > 3 then
                        st.wd_skip[k] = true
                    else
                        local r, why3 = core.stash.withdraw(row, { tab = { record = t.record } })
                        if r then
                            st.wait = { kind = "withdraw", key = tostring(row.item_id), record = t.record, sig = signature(row), at = ctx.now }
                            return "running", "taking " .. tostring(row.name) .. " from " .. tostring(t.name) .. " to list"
                        end
                        st.wd_skip[k] = true
                        ctx.log_once("merchant withdraw " .. tostring(why3), "Bot: withdraw to list refused: " .. tostring(why3))
                    end
                end
            end
        end
    end
    return nil
end

local function listing_phase(ctx, mc)
    if mc.skip_listing_others and others_present(ctx) then
        note_once(ctx, "list_others", "Merchant: not listing items, other players are in the hideout")
        return nil
    end
    if st.withdrawing then
        local r, n = withdraw_step(ctx, mc)
        if r then return r, n end
        st.withdrawing = false
        if st.round_withdrawn == 0 then st.withdraw_done = true end
        if core.game_ui.is_open("stash") == true then core.game_ui.close_panels() end
    end
    local wr, wn = settle_list(ctx)
    if wr then return wr, wn end
    if st.unavailable then return nil end
    local row, cfg = main_listable(mc)
    if row then
        local r, n = open_and_loaded(ctx)
        if r == "skip" then return nil end
        if r then return r, n end
        return list_step(ctx, mc, row, cfg)
    end
    if st.withdraw_done or st.round_failed then return nil end
    st.withdrawing = true
    st.round_withdrawn = 0
    return "running", "looking for items to list in the stash"
end

local function evaluate(mc, c, t, it, queue, del_queue)
    if it.locked == true or it.secured == true then return end
    local amount = it.price and tonumber(it.price.amount) or nil
    local code = it.price and it.price.currency or nil
    local fixed = fixed_config(mc, t.name, it)
    if fixed then
        if amount == fixed.price and code == fixed.currency then return end
        queue[#queue + 1] = { tab = t, item = it, from = amount, from_code = code, to = fixed.price, to_code = fixed.currency }
        return
    end
    local listed = listing_time(t, it)
    if listed == nil then
        remember(t, it)
        return
    end
    local interval = math.floor(c.min_interval * 60 * interval_scale(item_key(it) .. ":" .. tostring(listed)))
    if os.time() - listed < interval then return end
    if should_delete(c, amount, code) then
        del_queue[#del_queue + 1] = { tab = t, item = it }
        return
    end
    if amount == nil or code == nil then return end
    local na, nc = next_price(c, amount, code)
    if na == nil or nc == nil then return end
    queue[#queue + 1] = { tab = t, item = it, from = amount, from_code = code, to = na, to_code = nc }
end

local function build_queue(mc)
    local queue, del_queue = {}, {}
    for _, t in ipairs(shop_tabs() or {}) do
        local c = reprice_config(mc, t.name)
        if c then
            local ok, rows = pcall(core.merchant.items, t.index)
            if ok and type(rows) == "table" then
                for _, it in ipairs(rows) do evaluate(mc, c, t, it, queue, del_queue) end
            end
        end
    end
    return queue, del_queue
end

local function main_ids()
    local out = {}
    for _, row in ipairs(Items.main()) do out[row.item_id] = true end
    return out
end

local function delete_step(ctx, d)
    if d.stage == "take" then
        local okC, cur = pcall(core.cursor.get)
        if okC and type(cur) == "table" and cur.empty == false then return "done", "the cursor holds an item" end
        d.before = main_ids()
        local r, why = core.merchant.take(d.tab.index, d.item.item_id)
        if not r then return "done", "could not take " .. tostring(d.item.name) .. ": " .. tostring(why) end
        d.stage, d.at = "taken", ctx.now
        return "running", "taking " .. tostring(d.item.name) .. " out to destroy it"
    end
    if d.stage == "taken" then
        for _, row in ipairs(Items.main()) do
            if not d.before[row.item_id] and row.id == d.item.id then
                d.row = row
                break
            end
        end
        if not d.row then
            if ctx.now - d.at < WAIT_SAFETY_MS then return "running", "waiting for " .. tostring(d.item.name) end
            return "done", "item did not arrive"
        end
        local r, why = core.inventory.lift("main", d.row)
        if not r then return "done", "could not lift " .. tostring(d.item.name) .. ": " .. tostring(why) end
        d.stage, d.at = "lifted", ctx.now
        return "running", "lifting " .. tostring(d.item.name)
    end
    if d.stage == "lifted" then
        local okC, cur = pcall(core.cursor.get)
        local item = okC and type(cur) == "table" and cur.item or nil
        if not item then
            if ctx.now - d.at < WAIT_SAFETY_MS then return "running", "waiting for the cursor" end
            return "done", "item did not reach the cursor"
        end
        if item.id ~= d.item.id then return "done", "the cursor holds a different item, not destroying it" end
        local ok, why = core.chat.command("DestroyCursorItem", "", { confirm = true, direct = true })
        core.log("Bot: destroying " .. tostring(d.item.name) .. " (" .. tostring(d.item.note) .. ") from merchant tab " .. tostring(d.tab.name))
        d.stage, d.at = "destroyed", ctx.now
        if not ok then return "done", "destroy refused: " .. tostring(why) end
        return "running", "destroying " .. tostring(d.item.name)
    end
    local okC, cur = pcall(core.cursor.get)
    if okC and type(cur) == "table" and cur.empty == false and ctx.now - d.at < WAIT_SAFETY_MS then return "running", "destroying " .. tostring(d.item.name) end
    return "done"
end

local function reprice_phase(ctx, mc)
    if mc.skip_reprice_others and others_present(ctx) then
        note_once(ctx, "reprice_others", "Merchant: not repricing, other players are in the hideout")
        return nil
    end
    if st.unavailable then return nil end
    local r, n = open_and_loaded(ctx)
    if r == "skip" then return nil end
    if r then return r, n end
    if not st.queue then st.queue, st.del_queue = build_queue(mc) end
    local cur = st.current
    if cur and cur.kind == "delete" then
        local dr, dn = delete_step(ctx, cur)
        if dr == "running" then return dr, dn end
        if dn then core.log("Bot: merchant delete: " .. tostring(dn)) end
        st.current = nil
        return "running", "deleting items at the price floor"
    end
    if cur and cur.kind == "price" then
        local res, why = core.inventory.poll_message(cur.ticket)
        if not res and why == "pending" then return "running", "repricing " .. tostring(cur.name) end
        if not res then core.log_warning("Bot: reprice of " .. tostring(cur.name) .. " failed: " .. tostring(why)) end
        st.current = nil
    end
    if #st.del_queue > 0 then
        local e = table.remove(st.del_queue, 1)
        st.current = { kind = "delete", stage = "take", tab = e.tab, item = e.item }
        return "running", "deleting items at the price floor"
    end
    while #st.queue > 0 do
        local e = table.remove(st.queue, 1)
        local name = e.item.unique_name or e.item.name
        local r2, why = core.merchant.set_price(e.tab.index, e.item.item_id, e.to, e.to_code, { queued = true })
        if r2 then
            core.log(string.format("Bot: repricing %s (%d, %d) in %s from %s %s to %s %s", tostring(name), e.item.x or -1, e.item.y or -1,
                tostring(e.tab.name), tostring(e.from), tostring(e.from_code), tostring(e.to), tostring(e.to_code)))
            if r2.ticket then
                st.current = { kind = "price", ticket = r2.ticket, name = name }
            end
            return "running", "repricing " .. tostring(name)
        end
        core.log_warning("Bot: reprice of " .. tostring(name) .. " refused: " .. tostring(why))
    end
    return nil
end

local function earnings_left()
    local ok, rows = pcall(core.merchant.earnings)
    if not ok or type(rows) ~= "table" then return {} end
    local out = {}
    for _, e in ipairs(rows) do
        if (tonumber(e.amount) or 0) > 0 then out[#out + 1] = e end
    end
    return out
end

local function earnings_phase(ctx, mc)
    local w = st.wait
    if w and w.kind == "earn" then
        local left = 0
        for _, e in ipairs(earnings_left()) do
            if e.key == w.key then left = tonumber(e.amount) or 0 end
        end
        if left >= w.amount and ctx.now - w.at < WAIT_SAFETY_MS then return "running", "collecting " .. tostring(w.name) end
        st.wait = nil
        if left < w.amount then st.withdrew = true else st.earn_skip[w.key] = true end
    end
    local okH, has = pcall(core.merchant.has_earnings)
    if okH and has == true then
        local r, n = open_and_loaded(ctx)
        if r == "skip" then return nil end
        if r then return r, n end
        for _, e in ipairs(earnings_left()) do
            if not st.earn_skip[e.key] then
                local okF, cell = pcall(core.inventory.find_space, 1, 1, "main")
                if not (okF and cell) then break end
                local r2, why = core.merchant.take_earnings(e.key)
                local name = e.name or e.currency or tostring(e.key)
                if r2 then
                    st.wait = { kind = "earn", key = e.key, amount = tonumber(e.amount) or 0, name = name, at = ctx.now }
                    return "running", "collecting " .. tostring(e.amount) .. " " .. tostring(name)
                end
                st.earn_skip[e.key] = true
                ctx.log_once("merchant earnings " .. tostring(why), "Bot: collecting earnings refused: " .. tostring(why))
            end
        end
    end
    if st.withdrew and ctx.enabled(Stash) then
        local okS, sr, sn = pcall(Stash.run, ctx)
        if okS and sr == "running" then return sr, sn end
        st.withdrew = false
    end
    return nil
end

local function can_trade(mc)
    local tabs = shop_tabs()
    if not tabs or #tabs == 0 then return false, "no merchant tabs" end
    local need = {}
    for _, code in ipairs(ENABLED_CODES) do need[code] = true end
    for _, r in ipairs(mc.rules or {}) do
        if r.currency then need[r.currency] = true end
    end
    for code in pairs(need) do
        local v = code_value(code)
        if not v or v == 0 then return false, "no price for " .. code_name(code) end
    end
    return true
end

function M.need(ctx)
    if not my_hideout(ctx) then return false end
    local mc = ctx.mcfg(M.id)
    if not (mc.list_items or mc.reprice or mc.withdraw_earnings) then return false end
    if st.phase == "done" then return false end
    return true
end

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    configs(mc)
    if st.trade == nil then
        local ok, why = can_trade(mc)
        st.trade = ok
        if not ok then core.log("Bot: Merchant's Tab trading skipped: " .. tostring(why)) end
    end
    if not st.trade then
        if not mc.withdraw_earnings then
            st.phase = "done"
            return "done"
        end
        local okH, has = pcall(core.merchant.has_earnings)
        if not (okH and has == true) and not st.withdrew and not st.wait then
            st.phase = "done"
            return "done"
        end
        st.phase = "earnings"
    end
    if st.phase == "listing" then
        if mc.list_items then
            local r, n = listing_phase(ctx, mc)
            if r then return r, n end
        end
        st.wait = nil
        st.phase = "reprice"
    end
    if st.phase == "reprice" then
        if mc.reprice then
            local r, n = reprice_phase(ctx, mc)
            if r then return r, n end
        end
        st.phase = "earnings"
    end
    if st.phase == "earnings" then
        if mc.withdraw_earnings then
            local r, n = earnings_phase(ctx, mc)
            if r then return r, n end
        end
        st.phase = "done"
    end
    ctx.act.close_panels(ctx.now)
    return "done"
end

local CODE_LABELS = { divine = "Divine Orb", exalted = "Exalted Orb", chaos = "Chaos Orb", annul = "Orb of Annulment" }

local function code_switches(set)
    local list = {}
    for i, code in ipairs(ENABLED_CODES) do list[i] = { t = set, key = code, label = CODE_LABELS[code] } end
    require("bot.parts").switches(list, { min = 160 })
end

function M.settings(mc, W)
    configs(mc)
    W.toggle(mc, "list_items", "Put items up for sale", "Takes them out of your stash")
    W.toggle(mc, "withdraw_earnings", "Collect what I earned")
    W.toggle(mc, "reprice", "Lower prices over time", "When something does not sell")
    require("bot.parts").more("merchant", "Fine tuning", function()
        W.toggle(mc, "skip_listing_others", "Put up items only when alone", "Waits while other players are here")
        W.toggle(mc, "skip_reprice_others", "Lower prices only when alone", "Waits while other players are here")
    end)
end

local function price_plan(c, i, W)
    local kit = require("kit")
    W.number(c, "lowering_pct", "Lower the price by", { min = 0, max = 90, unit = "%" })
    W.number(c, "min_interval", "Wait at least", { min = 1, max = 10080, unit = "min" })
    W.toggle(c, "all_tabs", "In every Merchant's Tab")
    kit.reveal("plan_tabs" .. i, c.all_tabs ~= true, function() W.text(c, "tabs", "Only in these", "Names with commas between them") end)
    W.toggle(c, "floor", "Stop at a lowest price")
    kit.reveal("plan_floor" .. i, c.floor == true, function()
        W.number(c, "floor_amount", "Lowest price", { min = 1, max = 9999 })
        W.segmented(c, "floor_code", "Currency", ENABLED_CODES)
        W.toggle(c, "delete_at_floor", "Destroy it at that price", "Gone for good, cannot be undone")
    end)
    kit.section("Only prices in")
    code_switches(c.codes)
    local any = false
    for _, code in ipairs(ENABLED_CODES) do any = any or c.codes[code] == true end
    if c.all_tabs ~= true and (c.tabs or "") == "" then
        kit.callout("warning", "Choose a Merchant's Tab above, or no price is lowered.")
    elseif not any then
        kit.callout("warning", "Switch on a currency, or no price is lowered.")
    end
    require("bot.parts").more("price_plan" .. i, "Fine tuning", function()
        W.toggle(c, "enabled", "Use these prices")
        W.text(c, "name", "Name")
        W.toggle(c, "switch", "Use a cheaper currency", "When the number gets too small")
        kit.reveal("plan_switch" .. i, c.switch == true, function()
            kit.section("Prices that may change currency")
            code_switches(c.switch_codes)
            for _, code in ipairs(ENABLED_CODES) do
                kit.reveal("plan_min" .. i .. code, c.switch_codes[code] == true, function()
                    W.number(c.min_values, code, "Smallest price in " .. CODE_LABELS[code], { min = 1, max = 9999 })
                end)
            end
        end)
    end)
end

function M.price_settings(mc, W)
    local list = configs(mc)
    for i, c in ipairs(list) do
        core.imgui.push_id("reprice_" .. i)
        if #list > 1 then require("kit").section(tostring(c.name) .. (c.enabled and "" or " (off)")) end
        price_plan(c, i, W)
        core.imgui.pop_id()
    end
end

function M.on_area()
    st = fresh()
end

return M
