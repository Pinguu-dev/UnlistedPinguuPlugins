local Market = require("market")
local Maths = require("maths")

local Dealer = {
    open = false, orders = {}, slots = 10, free = 0, gold = 0, books = {}, aim = nil, stuck = false,
    queue = {}, job = nil, done = 0, total = 0, failed = 0, note = nil, best = nil, history = {},
}

local WAIT_MS, RESEND_MS, REFRESH_MS, READ_MS, FRESH_MS = 10000, 1500, 12000, 250, 20000
local STATE_MS, POLL_MS, TAB_MS = 500, 300, 230
local SETTLE_MS, CALM_MS = 3000, 700
local BLIND_MS, BLANK_MS = 400, 1200
local SEEK_MS = 100
local KEEP = 60
local LEASE_MS = 5000

local aimed_at, sent_at, asked_at, read_at, state_at, poll_at = 0, -math.huge, 0, -math.huge, -math.huge, -math.huge
local book_at = -math.huge
local orders_dirty, seen_status = true, nil
local on_done, on_trade = nil, nil

local REFUSED = {
    { "unfavourable_ratio", "That price is far below the market, the exchange refused it" },
    { "no_order_slots", "All order slots are taken" },
    { "not_enough_gold", "Not enough gold for the fee" },
    { "market_unknown", "The market is still loading, try again" },
    { "unknown_gold_cost", "The gold fee is still loading, try again" },
    { "not_partners", "Unlisted blocks this pair for up to 10 minutes. Press Place Order in the game window, or try later" },
    { "currency_disabled", "This item is not tradable in your league" },
    { "invalid_ratio", "The exchange does not accept this ratio, change the amount a little" },
    { "no_order_row", "Scroll the order into view in the game window first" },
    { "window_", "Open the Currency Exchange first" },
}

local function plain(why)
    why = tostring(why)
    for _, r in ipairs(REFUSED) do
        if why:find(r[1], 1, true) then return r[2] end
    end
    return "The exchange refused: " .. why
end

local function name(id)
    local it = Market.items[id]
    return it and it.name or id
end

local function key(want, have)
    return want .. ">" .. have
end

function Dealer.say(text, kind)
    Dealer.note = { text = text, kind = kind or "info", at = core.get_update_time() }
end

function Dealer.listen(done, trade)
    on_done, on_trade = done, trade
end

function Dealer.look(want, have)
    local a = Dealer.aim
    if a and a.want == want and a.have == have then return end
    Dealer.aim = want and have and want ~= have and { want = want, have = have } or nil
    Dealer.stuck = false
    aimed_at, sent_at, asked_at, read_at, book_at = core.get_update_time(), -math.huge, 0, -math.huge, -math.huge
end

function Dealer.retry()
    local a = Dealer.aim
    Dealer.aim = nil
    if a then Dealer.look(a.want, a.have) end
end

function Dealer.book(want, have)
    return want and have and Dealer.books[key(want, have)] or nil
end

local BUYERS = { "lua.ringsmith.buying", "lua.glovesmith.buying" }

local function lent(now)
    for _, id in ipairs(BUYERS) do
        local till = tonumber(core.get_setting(id)) or 0
        if till > now and till - now <= LEASE_MS then return true end
    end
    return false
end

local function pick(side, id)
    local ok, why
    if side == "want" then
        ok, why = core.exchange.select(name(id), nil, { wait = false })
    else
        ok, why = core.exchange.select(nil, name(id), { wait = false })
    end
    if not ok and not tostring(why):find("queue_full", 1, true) then
        Dealer.stuck = true
        Dealer.say(plain(why), "error")
    end
end

local function select_pair(a, w, h, now)
    local state = tostring(w) .. ">" .. tostring(h)
    if a.state ~= state then a.state, sent_at = state, -math.huge end
    if now - sent_at < ((w or h) and RESEND_MS or BLIND_MS) then return end
    sent_at = now
    local first = Market.is_fiat(a.have) and "want" or "have"
    local other = first == "want" and "have" or "want"
    if not w and not h then
        a.blind = not a.blind
        pick(a.blind and first or other, a.blind and a[first] or a[other])
        return
    end
    local now_first = first == "want" and w or first == "have" and h or nil
    if now_first ~= a[first] then pick(first, a[first]) else pick(other, a[other]) end
end

local function follow(now)
    local a = Dealer.aim
    if not a or Dealer.stuck then return end
    if now - book_at < (a.loaded and READ_MS or SEEK_MS) then return end
    book_at = now
    local b = core.exchange.book()
    local w, h = b and b.want and b.want.id, b and b.have and b.have.id
    local match = w == a.want and h == a.have
    a.met = match and (a.met or now) or nil
    local blank = match and #b.available == 0 and #b.competing == 0 and now - a.met < BLANK_MS
    if match and b.current and not b.loading and not blank then
        a.loaded = true
        if now - read_at >= READ_MS then
            read_at = now
            local snap = Maths.parse(b)
            snap.at = now
            Dealer.books[key(a.want, a.have)] = snap
        end
        if asked_at == 0 then asked_at = now end
        if now - asked_at >= REFRESH_MS then
            asked_at = now
            core.exchange.query("pair", name(a.want), name(a.have))
        end
        return
    end
    if not match then select_pair(a, w, h, now) end
    if not a.loaded and now - aimed_at > WAIT_MS then
        Dealer.stuck = true
        Dealer.say("No answer for " .. name(a.want), "error")
    end
end

local function read_orders()
    local list = core.exchange.orders()
    if not list then return end
    orders_dirty = false
    local out, status = {}, {}
    for _, o in ipairs(list) do
        if o.in_league ~= false and o.status ~= "collected" then
            out[#out + 1] = o
            status[o.id] = o.status
            if seen_status and seen_status[o.id] == "open" and o.status == "completed" and on_done then on_done(o) end
        end
    end
    seen_status, Dealer.orders = status, out
end

function Dealer.changed()
    orders_dirty = true
    if not Dealer.open then read_orders() end
end

local function find(id)
    for _, o in ipairs(Dealer.orders) do
        if o.id == id then return o end
    end
    return nil
end

local STEPS = {}

function STEPS.trade(j, now)
    if not j.sent then
        if j.get_n then
            j.q = { get = j.get_n, pay = j.pay_n }
        else
            Dealer.look(j.want, j.have)
            if Dealer.stuck then return "fail", "No market for " .. name(j.have) end
            local book = Dealer.book(j.want, j.have)
            if not book or book.at < j.at then return nil end
            local held = math.min(j.amount, Market.have(j.have))
            if held < j.amount and now - j.at < SETTLE_MS then return nil end
            if held < 1 then
                if now - j.at < WAIT_MS then return nil end
                return "fail", name(j.have) .. " is gone"
            end
            local unit, coin = Market.value(j.have, 1), Market.value(j.want, 1)
            local q, why = Maths.quote(book, j.mode, "pay", held, unit and coin and unit / coin)
            if not q then return "fail", why == "small" and "Too few " .. name(j.have) .. " to sell" or "Nobody buys " .. name(j.have) .. " right now" end
            if unit and coin and q.get * coin < q.pay * unit * (1 - j.guard / 100) then return "fail", name(j.have) .. " skipped, the price is too low" end
            j.q = q
        end
        local r, why = core.exchange.place(name(j.want), name(j.have), j.q.get, j.q.pay)
        if not r then
            core.log_warning("order refused: " .. tostring(why))
            Dealer.handover = j.get_n ~= nil and tostring(why):find("not_partners", 1, true) ~= nil
            return "fail", plain(why)
        end
        j.sent, j.known = now, {}
        for _, o in ipairs(Dealer.orders) do j.known[o.id] = true end
        orders_dirty = true
        return nil
    end
    for _, o in ipairs(Dealer.orders) do
        if not j.known[o.id] and o.have and o.want and o.have.id == j.have and o.want.id == j.want then
            table.insert(Dealer.history, 1, { at = os.time(), pay = j.have, pay_n = j.q.pay, get = j.want, get_n = j.q.get })
            Dealer.history[KEEP + 1] = nil
            if on_trade then on_trade() end
            return "ok", "Order placed: " .. Market.number(j.q.pay) .. " " .. name(j.have) .. " for " .. Market.number(j.q.get) .. " " .. name(j.want)
        end
    end
    orders_dirty = true
    if now - j.sent > WAIT_MS then return "fail", "The order for " .. name(j.want) .. " was not confirmed, check your orders" end
    return nil
end

function STEPS.cancel(j, now)
    local o = find(j.id)
    if not o then return "fail", "That order is gone" end
    if o.status ~= "open" then return "ok", "Order cancelled" end
    if not j.sent then
        local r, why = core.exchange.cancel(o)
        if not r then return "fail", plain(why) end
        j.sent = now
    end
    orders_dirty = true
    if now - j.sent > WAIT_MS then return "fail", "The order was not cancelled" end
    return nil
end

function STEPS.collect(j, now)
    local o = find(j.id)
    local pile = o and (o.can_collect_bought and "bought" or o.can_collect_unsold and "unsold")
    if not pile then return "ok", "Collected" end
    local left = o[pile]
    if j.pile == pile and left == j.left then
        orders_dirty = true
        if now - j.sent > WAIT_MS then return "fail", "Collecting did not work, is your inventory full?" end
        return nil
    end
    if not core.inventory.find_space(1, 1, "main") then return "fail", "Your inventory is full" end
    local r, why = core.exchange.collect(o, pile)
    if not r then return "fail", plain(why) end
    j.pile, j.left, j.sent = pile, left, now
    orders_dirty = true
    Market.touch()
    return nil
end

function STEPS.probe(j, now)
    Dealer.look(j.want, j.have)
    local book = Dealer.book(j.want, j.have)
    if Dealer.stuck or book and book.at >= j.at then
        if book and book.at >= j.at then
            local q = Maths.quote(book, "now", j.drive, j.amount)
            local coin = j.drive == "pay" and j.want or j.have
            local worth = q and Market.value(coin, j.drive == "pay" and q.get or q.pay)
            if worth and (not j.results.worth or j.drive == "pay" and worth > j.results.worth or j.drive == "get" and worth < j.results.worth) then
                j.results.worth, j.results.coin = worth, coin
            end
        end
        if j.last then
            Dealer.best = { drive = j.drive, coin = j.results.coin, item = j.drive == "pay" and j.have or j.want }
            if not j.results.coin then return "fail", "Nobody trades this right now" end
            return "ok", "Best deal: " .. name(j.results.coin)
        end
        return "ok"
    end
    return nil
end

function STEPS.stash(j, now)
    if core.game_ui.is_open("stash") ~= true then
        if not j.sent then
            local ok, why = core.exchange.open_stash()
            if not ok then return "fail", tostring(why):find("no_stash", 1, true) and "No stash close enough" or "The stash did not open" end
            j.sent = now
        end
        if now - j.sent > WAIT_MS then return "fail", "The stash did not open" end
        return nil
    end
    if not j.tabs then
        j.tabs, j.at_tab, j.next = {}, 0, now
        for _, t in ipairs(core.stash.get_tabs() or {}) do
            if not t.is_folder and t.record then j.tabs[#j.tabs + 1] = t.record end
        end
    end
    if now < j.next then return nil end
    while j.at_tab < #j.tabs do
        j.at_tab += 1
        if core.stash.load_tab({ record = j.tabs[j.at_tab] }) then
            j.next = now + TAB_MS
            return nil
        end
    end
    if not j.settle then
        j.settle, j.next = true, now + 1200
        return nil
    end
    Market.touch()
    return "ok", "All stash tabs are loaded"
end

function Dealer.push(jobs)
    if not Dealer.job and #Dealer.queue == 0 then Dealer.done, Dealer.total, Dealer.failed, Dealer.began = 0, 0, 0, core.get_update_time() end
    for _, j in ipairs(jobs) do Dealer.queue[#Dealer.queue + 1] = j end
    Dealer.total += #jobs
end

function Dealer.stop()
    if Dealer.job and Dealer.job.sent then Dealer.queue = {} else Dealer.queue, Dealer.job = {}, nil end
    Dealer.say("Stopped")
end

function Dealer.stoppable()
    return Dealer.busy() and Dealer.total > 1 and core.get_update_time() - Dealer.began > CALM_MS
end

function Dealer.busy()
    return Dealer.job ~= nil or #Dealer.queue > 0
end

local function work(now)
    if not Dealer.job then
        local j = table.remove(Dealer.queue, 1)
        if not j then return end
        j.at = now
        Dealer.job = j
    end
    local j = Dealer.job
    local result, text = STEPS[j.kind](j, now)
    if not result then return end
    Dealer.job = nil
    Dealer.done += 1
    if text then Dealer.say(text, result == "ok" and "success" or "error") end
    if result == "fail" then
        Dealer.failed += 1
        if j.chain then
            for i = #Dealer.queue, 1, -1 do
                if Dealer.queue[i].chain == j.chain then
                    table.remove(Dealer.queue, i)
                    Dealer.done += 1
                end
            end
        end
    end
    if #Dealer.queue == 0 and Dealer.total > 1 and j.kind ~= "probe" then
        local good = Dealer.total - Dealer.failed
        Dealer.say(good .. " of " .. Dealer.total .. " done" .. (Dealer.failed > 0 and text and ", last problem: " .. text or ""), Dealer.failed == 0 and "success" or "error")
    end
end

function Dealer.fee(id, n)
    local g = core.exchange.gold_factor(name(id), n)
    if g and g.cost then return g.cost end
    local it = Market.items[id]
    return it and it.fee * n or 0
end

function Dealer.fresh(want, have, now)
    local b = Dealer.book(want, have)
    return b ~= nil and now - b.at < FRESH_MS and Dealer.aim ~= nil and Dealer.aim.loaded == true
end

function Dealer.tick(now)
    local open = core.exchange.is_open() == true and not lent(now)
    if open ~= Dealer.open then
        Dealer.open = open
        orders_dirty = true
        if open then Dealer.retry() else Dealer.queue, Dealer.job = {}, nil end
    end
    if not open then return end
    if now - state_at >= STATE_MS then
        state_at = now
        local s = core.exchange.state()
        if s then Dealer.slots, Dealer.free, Dealer.gold, Dealer.loaded = s.slots or 10, s.free or 0, s.gold or 0, s.loaded end
    end
    if orders_dirty and now - poll_at >= POLL_MS then
        poll_at = now
        read_orders()
    end
    follow(now)
    work(now)
end

function Dealer.leave()
    Dealer.open, Dealer.queue, Dealer.job, Dealer.aim, Dealer.stuck = false, {}, nil, nil, false
    orders_dirty = true
end

return Dealer
