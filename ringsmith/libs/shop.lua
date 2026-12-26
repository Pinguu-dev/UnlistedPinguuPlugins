local Market = require("market")
local Maths = require("maths")
local Exchange = require("exchange")
local Walk = require("walk")

local Shop = { run = nil, note = nil }

local ANGE = "Metadata/NPC/Hideout/Ange"
local OPEN_MS, OPEN_RETRY_MS, PICK_MS = 60000, 2500, 1500
local FILL_MS, FRESH_MS, LEASE_MS, LEASE_EVERY_MS, COLLECT_MS = 20000, 60000, 5000, 1000, 6000
local FAIR, DRIFT = 1.08, 1.03
local leased_at = -math.huge

local REFUSED = {
    { "not_partners", "Unlisted blocks this pair right now, buy it by hand or try later" }, { "no_order_slots", "all order slots are taken" },
    { "not_enough_gold", "not enough gold for the fee" }, { "unfavourable_ratio", "the price moved" }, { "currency_disabled", "it is not tradable in your league" },
}

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function plain(why)
    why = tostring(why)
    for _, r in ipairs(REFUSED) do
        if why:find(r[1], 1, true) then return r[2] end
    end
    return why
end

local function say(kind, text)
    Shop.note = { kind = kind, text = text, at = core.get_update_time() }
end

local function lease(now, on)
    if on and now - leased_at < LEASE_EVERY_MS then return end
    leased_at = on and now or -math.huge
    call(core.set_setting, "buying", on and now + LEASE_MS or 0)
end

function Shop.start(list)
    if Shop.run or #list == 0 then return end
    local items = {}
    for _, n in ipairs(list) do items[#items + 1] = { id = n.id, n = n.n, status = "wait" } end
    Shop.note = nil
    Shop.run = { phase = "open", items = items, i = 1, at = core.get_update_time(), text = "Opening the Currency Exchange", ours = not Exchange.open }
end

local function finish(kind, text)
    local run = Shop.run
    Shop.run = nil
    Walk.stop()
    Exchange.release()
    lease(0, false)
    Market.touch()
    if run and run.ours and Exchange.open then call(core.game_ui.close, "exchange", { queued = true }) end
    if text then say(kind, text) end
end

function Shop.cancel()
    local run = Shop.run
    if not run then return end
    if run.phase == "buy" and run.items[run.i] and run.items[run.i].sent then
        run.halt = true
        run.text = "Finishing this order"
    else
        finish("info", "Cancelled, nothing more was bought.")
    end
end

local function reserved(run, coin, skip)
    local n = 0
    for _, it in ipairs(run.items) do
        if it ~= skip and it.coin == coin and it.status == "quoted" then n += it.q.pay end
    end
    return n
end

local function coins_for(run, it)
    local need, out = Market.value(it.id, it.n), {}
    for _, f in ipairs(Market.FIAT) do
        local unit = Market.value(f, 1)
        local held = Market.have(f) - reserved(run, f, it)
        if f ~= it.id and unit and held > 0 then
            local exact = need and need / unit or 1
            local waste = need and math.ceil(exact - 1e-9) / exact or 1
            out[#out + 1] = { id = f, short = held < math.ceil(exact), waste = waste }
        end
    end
    table.sort(out, function(a, b)
        if a.short ~= b.short then return b.short end
        return a.waste < b.waste
    end)
    return out
end

local function walk_to_ange(run, now)
    if now - run.at > OPEN_MS then return finish("error", "The Currency Exchange did not open.") end
    if call(core.game_ui.is_open, "npc_dialog") == true then
        if not run.picked or now - run.picked > PICK_MS then
            run.picked = now
            call(core.npc.pick, "CurrencyExchange")
        end
        return
    end
    local npc = (call(core.object_manager.get_entities, { path_contains = ANGE, max_distance = 500 }) or {})[1]
    if not npc then
        run.text = "Open the Currency Exchange, I go on from there"
        return
    end
    local way = Walk.to(npc, now)
    if way == "blocked" then return finish("error", "I cannot reach Ange, something is in the way.") end
    run.text = way == "there" and "Talking to Ange" or "Walking to Ange"
    if way ~= "there" or run.asked and now - run.asked < OPEN_RETRY_MS then return end
    call(core.game_ui.close_panels)
    local ctx = call(core.combat.get_context, { unattended = true })
    if not ctx then return end
    run.asked = now
    local opts = { queued = true }
    for _, t in ipairs(call(core.npc.get_talks, npc) or {}) do
        if t.category == "CurrencyExchange" and t.enabled ~= false then
            for _, mask in ipairs(t.clicks or {}) do
                if mask ~= 0 then opts.ctrl, opts.alt = bit32.band(mask, 1) ~= 0, bit32.band(mask, 2) ~= 0 end
            end
        end
    end
    local r = call(core.npc.interact, npc, ctx, opts)
    if r and r.instance_id then call(core.combat.release_skill, r.instance_id, { queued = true }) end
end

local function run_quote(run, now)
    local it = run.items[run.i]
    if not it then
        local found = 0
        run.total, run.fee = 0, 0
        for _, x in ipairs(run.items) do
            if x.status == "quoted" then
                found += 1
                run.total += x.worth
                run.fee += x.fee
            end
        end
        if found == 0 then return finish("error", "Nothing of this is for sale right now, or you have no coins loaded. Open your stash once.") end
        run.phase, run.at, run.found = "ready", now, found
        run.text = "Prices are ready"
        return
    end
    run.text = "Checking prices, " .. run.i .. " of " .. #run.items
    if not it.coins then it.coins, it.c, it.best = coins_for(run, it), 1, nil end
    local coin = it.coins[it.c]
    local usual = Market.value(it.id, it.n)
    if not coin or it.best and usual and it.best.worth <= usual * FAIR then
        if it.best then
            it.coin, it.q, it.worth, it.status = it.best.coin, it.best.q, it.best.worth, "quoted"
            it.fee = Exchange.fee(it.id, it.n)
            it.dear = usual ~= nil and it.worth > usual * 1.25
        else
            it.status = "none"
        end
        run.i += 1
        return
    end
    Exchange.look(it.id, coin.id)
    if Exchange.stuck then
        it.c += 1
        return
    end
    if not Exchange.book then return end
    local q = Maths.quote(Exchange.book, "now", "get", it.n)
    local unit = Market.value(coin.id, 1)
    if q and q.now >= 1 and q.get == it.n and unit and Market.have(coin.id) - reserved(run, coin.id, it) >= q.pay then
        local worth = q.pay * unit
        if not it.best or worth < it.best.worth then it.best = { coin = coin.id, q = q, worth = worth } end
    end
    it.c += 1
end

function Shop.confirm(now)
    local run = Shop.run
    if not run or run.phase ~= "ready" then return end
    if run.fee > Exchange.gold then return say("error", "Not enough gold, the fees are " .. Market.number(run.fee)) end
    if now - run.at > FRESH_MS then return Shop.again(now) end
    run.phase, run.i, run.bought, run.paid = "buy", 1, 0, 0
end

function Shop.again(now)
    local run = Shop.run
    if not run then return end
    for _, it in ipairs(run.items) do it.status, it.coins, it.coin, it.best = "wait", nil, nil, nil end
    Exchange.release()
    run.phase, run.i = "quote", 1
end

local function orders()
    local list = call(core.exchange.orders)
    if type(list) ~= "table" then return nil end
    local out = {}
    for _, o in ipairs(list) do
        if o.status ~= "collected" and o.in_league ~= false then out[#out + 1] = o end
    end
    return out
end

local function run_buy(run, now)
    local it = run.items[run.i]
    if not it or run.halt and not it.sent then
        local left = {}
        for _, x in ipairs(run.items) do
            if x.status ~= "done" then left[#left + 1] = Exchange.name(x.id) .. (x.why and " (" .. x.why .. ")" or "") end
        end
        local text = "Bought " .. run.bought .. (run.bought == 1 and " item for " or " items for ") .. Market.money(run.paid) .. "."
        return finish(#left == 0 and "success" or "warning", #left == 0 and text or text .. " Open: " .. table.concat(left, ", "))
    end
    local function skip(why)
        it.status, it.why = "failed", why
        run.i += 1
    end
    if it.status ~= "quoted" and not it.sent then
        it.why = it.why or "not for sale"
        run.i += 1
        return
    end
    if not it.sent then
        run.text = "Buying " .. Exchange.name(it.id)
        if not it.fresh then
            Exchange.release()
            it.fresh = true
        end
        Exchange.look(it.id, it.coin)
        if Exchange.stuck then return skip("no answer") end
        if not Exchange.book then return end
        local q = Maths.quote(Exchange.book, "now", "get", it.n)
        if not q or q.now < 1 or q.get ~= it.n then return skip("sold out") end
        local worth = q.pay * (Market.value(it.coin, 1) or 0)
        if q.pay > it.q.pay and worth > it.worth * DRIFT then return skip("the price moved") end
        local before = orders()
        if not before then return end
        it.known = {}
        for _, o in ipairs(before) do it.known[o.id] = true end
        local r, why = core.exchange.place(Exchange.name(it.id), Exchange.name(it.coin), q.get, q.pay, { accept_unfavourable = true })
        if not r then
            core.log_warning("Ringsmith order refused: " .. tostring(why))
            return skip(plain(why))
        end
        it.sent, it.paid = now, worth
        return
    end
    local list, mine = orders(), nil
    if not list then return end
    for _, o in ipairs(list) do
        if it.order and o.id == it.order or not it.order and not it.known[o.id] and o.want and o.want.id == it.id then mine = o end
    end
    if mine then it.order = mine.id end
    if mine and mine.status ~= "open" and (mine.can_collect_bought or mine.can_collect_unsold) then
        if it.asked and now - it.asked < 1500 then return end
        if it.asked and now - it.collecting > COLLECT_MS then return skip("bought, collect it from your orders") end
        if not core.inventory.find_space(1, 1, "main") then return skip("bought, but your inventory is full") end
        it.collecting = it.collecting or now
        it.asked = now
        call(core.exchange.collect, mine, mine.can_collect_bought and "bought" or "unsold")
        return
    end
    if it.order and not mine then
        it.status, it.sent = "done", nil
        run.bought += 1
        run.paid += it.paid
        run.i += 1
        Market.touch()
        return
    end
    if now - it.sent > FILL_MS then
        it.sent = nil
        skip(it.order and "the order is waiting, collect it later" or "not confirmed, check your orders")
    end
end

function Shop.tick(now)
    Exchange.tick(now)
    local run = Shop.run
    if not run then return end
    lease(now, true)
    if run.phase == "open" then
        if Exchange.open then
            Walk.stop()
            run.phase, run.i = "quote", 1
        else
            walk_to_ange(run, now)
        end
        return
    end
    if not Exchange.open then return finish("warning", "The Currency Exchange was closed.") end
    if run.phase == "quote" then run_quote(run, now) elseif run.phase == "buy" then run_buy(run, now) end
end

function Shop.leave()
    if Shop.run then finish("warning", "Stopped: you left the area.") end
    lease(0, false)
end

return Shop
