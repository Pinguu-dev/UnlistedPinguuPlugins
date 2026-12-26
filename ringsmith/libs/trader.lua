local Match = require("match")

local E = { listings = {}, cart = {}, run = nil, note = nil, match = nil, spent = 0, market_open = false }

local READ_MS = 1000
local OPEN_RETRY_MS = 1500
local MARKET_MS = 25000
local TRAVEL_MS = 45000
local FIND_MS = 10000
local SETTLE_MS = 1500
local PRICE_MS = 1000
local VERIFY_MS = 6000
local GAP_MS = 500
local TOKEN_SPARE_S = 5
local HISTORY_MAX = 40
local TRAVEL_WAITS = { rate_limited = true, request_pending = true, teleporting = true, not_open = true, not_visible = true }

local cfg, history, save_history = nil, nil, nil
local read_at, read_key = -math.huge, nil
local query, query_key = nil, nil
local wanted_at = -math.huge

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function rows_of(v)
    return type(v) == "table" and v or {}
end

local function say(kind, text)
    E.note = { kind = kind, text = text, at = core.get_update_time() }
    core.log("Ringsmith: " .. text)
end

function E.setup(config, past, on_history)
    cfg, history, save_history = config, past, on_history
    E.history = past
end

function E.want_listings()
    wanted_at = core.get_update_time()
end

local function listing(row)
    if type(row.item) ~= "table" then return nil end
    local price = Match.price(row.price)
    local stash = row.stash or {}
    local item = Match.item(row.item)
    return {
        id = row.id, seller = tostring(row.seller), item = item, raw = row.item, title = Match.title(item), price = price, tab = stash.name, x = stash.x, y = stash.y,
        buyable = price ~= nil and item.complete and not row.gone and row.secure ~= "sold",
    }
end

local function read_listings(now)
    if now - wanted_at > READ_MS or now - read_at < READ_MS then return end
    read_at = now
    local st = call(core.market.get_state)
    if type(st) ~= "table" then return end
    if E.market_open and st.query_id and st.query_id ~= query_key and not st.searching then
        local q = call(core.market.get_query)
        if type(q) == "table" then query, query_key = q, st.query_id end
    end
    local key = tostring(st.query_id) .. "|" .. tostring(st.loaded)
    if key == read_key and not E.market_open then return end
    read_key = key
    local out = {}
    for _, row in ipairs(rows_of(call(core.market.results))) do
        local l = listing(row)
        if l then
            l.query = st.query_id == query_key and query or nil
            out[#out + 1] = l
        end
    end
    E.listings = out
end

local function cart_index(id)
    for i, e in ipairs(E.cart) do
        if e.id == id then return i end
    end
    return nil
end

function E.in_cart(id)
    local i = cart_index(id)
    return i and E.cart[i] or nil
end

function E.toggle(l)
    if E.run then return end
    local i = cart_index(l.id)
    if i then
        table.remove(E.cart, i)
    elseif l.buyable then
        l.status = "pending"
        E.cart[#E.cart + 1] = l
    end
end

function E.remove(i)
    if not E.run then table.remove(E.cart, i) end
end

function E.clear()
    if not E.run then E.cart = {} end
end

function E.pending()
    local n = 0
    for _, e in ipairs(E.cart) do
        if e.status == "pending" then n += 1 end
    end
    return n
end

function E.value(price)
    local p = call(core.economy.get_price, price.id)
    local each = type(p) == "table" and tonumber(p.divine) or nil
    return each and each * price.amount or nil
end

local function phase(name, text)
    local run = E.run
    run.phase, run.at, run.text = name, core.get_update_time(), text
    run.asked, run.bad_at = nil, nil
end

local function stop(kind, text)
    local run = E.run
    if run.entry and run.entry.status == "active" then run.entry.status = "pending" end
    E.run, E.match = nil, nil
    say(kind, text)
end

local function record(entry, status, why)
    entry.status, entry.why = status, why
    table.insert(history, 1, { title = entry.title, price = entry.price.text, seller = entry.seller, status = status, why = why, time = os.time() })
    history[HISTORY_MAX + 1] = nil
    save_history()
end

local function skip(why)
    local run = E.run
    record(run.entry, "skipped", why)
    run.skipped += 1
    run.entry, E.match = nil, nil
    phase("next", "Next item")
end

function E.stop()
    if not E.run then return end
    if E.run.phase == "verify" then
        E.run.stopping = true
        E.run.text = "Finishing this purchase"
    else
        stop("info", "Stopped.")
    end
end

function E.skip()
    if E.run and E.run.entry and E.run.phase ~= "verify" then skip("Skipped by you") end
end

function E.confirm()
    if E.run and E.run.phase == "confirm" then phase("buy", "Buying") end
end

function E.start()
    if E.run then return end
    if E.pending() == 0 then return say("info", "Pick something from the search results first.") end
    if cfg.auto and (cfg.max_each <= 0 or cfg.budget <= 0) then
        return say("warning", "Automatic buying needs a highest price and a budget. Set both on the Mappi page.")
    end
    E.note = nil
    E.run = { bought = 0, skipped = 0, auto = cfg.auto }
    phase("next", "Starting")
end

local function summary(run)
    return run.bought .. " bought, " .. run.skipped .. " skipped."
end

local function run_next(run, now)
    if now - run.at < GAP_MS then return end
    for _, e in ipairs(E.cart) do
        if e.status == "pending" then
            local area = core.object_manager.get_current_area()
            if not area or not (area:is_town() or area:is_hideout()) then return stop("warning", "Travelling to sellers works from a town or a hideout only.") end
            local cell, why = call(core.inventory.find_space, e.item.w, e.item.h, "main")
            if not cell then
                if why then return end
                return stop("warning", "Your inventory has no room for " .. e.title .. ". " .. summary(run))
            end
            e.status, run.entry, run.refreshed, run.arrived = "active", e, false, false
            if run.auto then
                local value = E.value(e.price)
                if not value then return skip("No market value known for " .. e.price.name) end
                if value > cfg.max_each + 0.0001 then return skip("Above your highest price") end
                if E.spent + value > cfg.budget + 0.0001 then return skip("Budget used up") end
            end
            return phase("market", "Opening the market")
        end
    end
    stop(run.skipped == 0 and "success" or "info", "Done: " .. summary(run))
end

local function refresh(run)
    if run.refreshed then return skip("The listing cannot be refreshed") end
    local ok, why
    if run.entry.query then
        ok, why = call(core.market.search, run.entry.query)
    else
        ok, why = call(core.market.press_search)
    end
    if ok then
        run.refreshed = true
        phase("market", "Refreshing the search")
        run.asked = run.at
    elseif why ~= "rate_limited" and why ~= "request_pending" and why ~= "searching" and why ~= "not_ready" then
        skip("The search failed: " .. tostring(why))
    else
        run.text = "Waiting for the search limit"
        run.at = core.get_update_time()
        run.asked = run.at
    end
end

local function run_market(run, now)
    if now - run.at > MARKET_MS then return skip("The market did not answer") end
    if run.asked and now - run.asked < OPEN_RETRY_MS then return end
    if not E.market_open then
        run.asked = now
        local ok, why = call(core.market.open)
        if not ok and why == "market_disabled" then stop("error", "The market is not available here.") end
        return
    end
    local st = call(core.market.get_state)
    if type(st) ~= "table" or not st.ready or st.searching or st.loading then return end
    if st.tab ~= "search" then
        run.asked = now
        call(core.market.select_tab, "search")
        return
    end
    local entry, row = run.entry, nil
    for _, r in ipairs(rows_of(call(core.market.results))) do
        if r.id == entry.id then row = r end
    end
    if not row then
        if not run.refreshed then return refresh(run) end
        local ok, why = call(core.market.load_more)
        run.asked = now
        run.text = "Looking for the listing"
        if ok then
            run.at = now
        elseif why == "no_more" or why == "no_results" then
            skip("No longer listed")
        end
        return
    end
    if row.gone or row.secure == "sold" then return skip("Already sold") end
    local price = Match.price(row.price)
    if not price or price.text ~= entry.price.text then return skip("The seller changed the price") end
    if type(row.item) == "table" and not Match.same_item(entry.item, Match.item(row.item)) then return skip("The seller changed the item") end
    local expired = row.hideout_expired or (tonumber(row.hideout_expires) or math.huge) < os.time() + TOKEN_SPARE_S
    if expired or row.secure == "teleported" or row.secure == "failed" then return refresh(run) end
    local limit = rows_of(call(core.market.limits)).secure_item
    if limit and not limit.ready then
        run.at = now
        run.text = "Waiting for the travel limit" .. ((limit.cooldown_ms or 0) > 0 and " (" .. math.ceil(limit.cooldown_ms / 1000) .. " s)" or "")
        return
    end
    local ok, why = call(core.market.secure, row.index)
    if ok then
        run.index = row.index
        phase("travel", "Travelling to " .. entry.seller)
    elseif why == "token_expired" or why == "teleported" then
        refresh(run)
    elseif why == "gone" or why == "sold" then
        skip("Already sold")
    elseif TRAVEL_WAITS[why] then
        run.asked = now
    else
        skip("The trip was refused: " .. tostring(why))
    end
end

local function reserved(entry)
    local s = call(core.merchant.secured)
    if type(s) ~= "table" or type(s.price) ~= "table" or #s.price == 0 then return nil end
    for _, l in ipairs(s.price) do
        if not l.id then return nil end
    end
    return Match.same_price(entry.price, s.price)
end

local function shop()
    local v = call(core.merchant.vendor)
    if type(v) ~= "table" or not v.async then return nil end
    return v
end

local function look(entry)
    local v = shop()
    if not v then return nil, "closed", "The shop is closed" end
    local rows = call(core.merchant.vendor_items)
    if type(rows) ~= "table" then return nil, "loading", "Reading the shop" end
    return Match.find(entry, rows, v.tabs or {})
end

local function run_travel(run, now)
    if not run.arrived then
        local s = call(core.market.row_state, run.index)
        if type(s) == "table" then
            if s.state == "sold" then return skip("Already sold") end
            if s.state == "failed" then return skip("The trip failed") end
            if s.state == "already_secured" then return skip("Another buyer has reserved it") end
        end
    end
    if shop() and (run.arrived or reserved(run.entry)) then return phase("find", "Looking for the item") end
    if now - run.at > TRAVEL_MS then return skip("The seller's shop did not open") end
    if run.arrived then run.text = "Waiting for the shop" end
end

local function load_tab(run, now)
    if run.asked and now - run.asked < OPEN_RETRY_MS then return end
    local v = shop()
    for _, t in ipairs(v and v.tabs or {}) do
        if not t.shown and (t.items or 0) == 0 and tostring(t.caption):lower() == tostring(run.entry.tab):lower() then
            run.asked = now
            call(core.trade.select_vendor_tab, t.index)
            return
        end
    end
end

local function run_find(run, now)
    local hit, state, detail = look(run.entry)
    if hit then
        run.bad_at = nil
        if not hit.exact and now - run.at < SETTLE_MS then return end
        if reserved(run.entry) == false then
            run.text = "Checking the reservation"
            if now - run.at > FIND_MS then skip("The reserved price is different") end
            return
        end
        E.match = hit
        if run.auto then return phase("buy", "Buying") end
        return phase("confirm", "Found it")
    end
    if state == "price" or state == "twins" then
        run.bad_at = run.bad_at or now
        if now - run.bad_at > PRICE_MS and now - run.at > SETTLE_MS then skip(detail) end
        return
    end
    run.bad_at = nil
    load_tab(run, now)
    if now - run.at > (state == "closed" and TRAVEL_MS or FIND_MS) then skip(detail) end
end

local function run_confirm(run)
    local hit = look(run.entry)
    E.match = hit
    if not hit then phase("find", "Looking for the item") end
end

local function owned(entry)
    local rows = call(core.inventory.get_items, "main")
    if type(rows) ~= "table" then return nil end
    local n = 0
    for _, row in ipairs(rows) do
        if row.id == entry.item.id then n += row.stack or 1 end
    end
    return n
end

local function run_buy(run)
    local entry = run.entry
    local before = owned(entry)
    if not before then return end
    local hit = look(entry)
    if not hit then return phase("find", "Looking for the item") end
    if reserved(entry) == false then return skip("The reserved price is different") end
    E.match = hit
    local r, why = call(core.merchant.buy, hit.row.tab, hit.row.item_id)
    if not r then
        if why == "not_enough_gold" then return stop("warning", "Not enough gold for the trade fee. " .. summary(run)) end
        return skip("The purchase was refused: " .. tostring(why))
    end
    run.before = before
    phase("verify", "Waiting for the item")
end

local function run_verify(run, now)
    local entry = run.entry
    local have = owned(entry)
    if have and have >= run.before + entry.item.stack then
        E.spent += E.value(entry.price) or 0
        run.bought += 1
        record(entry, "bought")
        run.entry, E.match = nil, nil
        if run.stopping then return stop("success", "Stopped after buying " .. entry.title .. ".") end
        return phase("next", "Bought " .. entry.title)
    end
    if now - run.at < VERIFY_MS then return end
    local hit, state = look(entry)
    if hit then
        record(entry, "skipped", "The game did not sell it. Enough currency?")
        return stop("warning", entry.title .. " was not sold to you. Do you have enough " .. entry.price.name .. "?")
    end
    record(entry, "unclear", state == "missing" and "Gone from the shop, not in your inventory" or "No answer from the shop")
    stop("warning", "Check your inventory: it is unclear whether " .. entry.title .. " was bought.")
end

local STEPS = { next = run_next, market = run_market, travel = run_travel, find = run_find, confirm = run_confirm, buy = run_buy, verify = run_verify }

function E.tick(now)
    E.market_open = call(core.market.is_open) == true
    if E.run then
        STEPS[E.run.phase](E.run, now)
    else
        read_listings(now)
    end
end

function E.area_changed()
    local run = E.run
    if not run then return end
    if run.phase == "travel" then
        run.arrived = true
        run.at = core.get_update_time()
    elseif run.phase == "find" or run.phase == "confirm" then
        run.arrived = true
        phase("find", "Looking for the item")
    end
end

function E.reset_spent()
    E.spent = 0
end

function E.found_cell()
    local hit = E.match
    if not hit then return nil end
    for _, t in ipairs(rows_of(rows_of(call(core.merchant.vendor)).tabs)) do
        if t.index == hit.row.tab and t.shown then return hit.row end
    end
    return nil
end

return E
