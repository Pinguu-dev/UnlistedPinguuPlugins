local Market = require("market")
local Maths = require("maths")
local Dealer = require("dealer")

local Deal = { pay = nil, get = nil, drive = "pay", amount = 1, mode = "now", slot = "get", armed = 0, favourites = {}, again = {}, marks = {}, guard = 15 }

local ARMED_MS, JUDGE_MS, AGAIN = 3500, 400, 12
local judged, judged_at = {}, -math.huge

local function save()
    core.storage.set("deal", { mode = Deal.mode, favourites = Deal.favourites, again = Deal.again })
end

function Deal.load()
    local s = core.storage.get("deal") or {}
    Deal.mode, Deal.favourites, Deal.again = s.mode or "now", s.favourites or {}, s.again or {}
end

local function aim()
    Deal.armed = 0
    if not Dealer.busy() then Dealer.look(Deal.get, Deal.pay) end
end

Deal.aim = aim

function Deal.sell(id)
    Deal.pay, Deal.drive, Deal.amount, Deal.slot = id, "pay", math.max(1, Market.have(id)), "get"
    if Market.is_fiat(id) then
        if Deal.get == id or Deal.get and Market.is_fiat(Deal.get) then Deal.get = nil end
    else
        Deal.get = Market.payout(id, Deal.amount)
    end
    aim()
end

function Deal.pick(id)
    if Deal.slot == "pay" then
        if Deal.get == id then Deal.get = nil end
        Deal.pay, Deal.drive, Deal.amount = id, "pay", math.max(1, Market.have(id))
        if not Deal.get and not Market.is_fiat(id) then Deal.get = Market.payout(id, Deal.amount) end
    else
        if Deal.pay == id then Deal.pay = nil end
        if Deal.get ~= id or Deal.drive ~= "get" then Deal.drive, Deal.amount = "get", 1 end
        Deal.get = id
        Deal.pay = Deal.pay or Market.purse(id, 1)
    end
    Deal.slot = "get"
    aim()
end

function Deal.coin(side, id)
    local other = side == "pay" and "get" or "pay"
    if Deal[side] == id then return end
    if Deal[other] == id then
        Deal.swap()
        return
    end
    Deal[side] = id
    if Deal.drive == side then Deal.amount = side == "pay" and math.max(1, Market.have(id)) or 1 end
    aim()
end

function Deal.swap()
    local q = Deal.quote
    Deal.pay, Deal.get = Deal.get, Deal.pay
    local held = Deal.pay and Market.have(Deal.pay) or 0
    Deal.drive, Deal.amount = "pay", math.max(1, held > 0 and math.min(held, q and q.get or held) or q and q.get or 1)
    aim()
end

function Deal.set(side, n)
    Deal.drive, Deal.amount, Deal.armed = side, math.clamp(math.floor(n), 1, 999999), 0
end

function Deal.shown(side)
    if Deal.drive == side then return Deal.amount end
    return Deal.quote and Deal.quote[side] or nil
end

function Deal.nudge(side, by)
    Deal.set(side, (Deal.shown(side) or 0) + by)
end

function Deal.most()
    local rate = Deal.rate()
    return rate and math.max(1, math.floor(Market.have(Deal.pay) * rate)) or 1
end

function Deal.rate()
    if not Deal.pay or not Deal.get then return nil end
    local book = Dealer.book(Deal.get, Deal.pay)
    local r = book and Maths.rate(book, Deal.mode, Deal.drive, Deal.amount, Deal.usual())
    return r or Deal.usual()
end

function Deal.usual()
    local a, b = Market.value(Deal.pay, 1), Market.value(Deal.get, 1)
    return a and b and a / b or nil
end

function Deal.choose(mode)
    Deal.mode, Deal.armed = mode, 0
    save()
end

function Deal.star(id)
    local at = table.find(Deal.favourites, id)
    if at then table.remove(Deal.favourites, at) else table.insert(Deal.favourites, id) end
    save()
end

local function judge(now)
    Deal.quote, Deal.quotes, Deal.block, Deal.warn = nil, {}, nil, nil
    if not Deal.pay or not Deal.get then
        Deal.block = not Deal.pay and not Deal.get and "Pick an item below to start" or Deal.pay and "Now pick what you want for it" or "Now pick what you pay with"
        return
    end
    local book = Dealer.book(Deal.get, Deal.pay)
    if not book then
        Deal.block = Dealer.stuck and "No market answer, click to try again" or "Reading the market"
        return
    end
    local usual = Deal.usual()
    for _, m in ipairs({ "now", "first", "best" }) do
        local q, why, least = Maths.quote(book, m, Deal.drive, Deal.amount, usual)
        Deal.quotes[m] = q or { why = why, least = least }
    end
    local q = Deal.quotes[Deal.mode]
    if q.why == "none" then
        Deal.block = Deal.mode == "now" and "Nobody offers this right now, try First in line" or "No price known for this pair"
        return
    elseif q.why == "small" then
        Deal.block = "You need at least " .. Market.number(q.least) .. " " .. Market.items[Deal.pay].name .. " for 1"
        return
    end
    Deal.quote = q
    q.fee = Dealer.fee(Deal.get, q.get)
    q.edge = usual and (q.get / q.pay / usual - 1) * 100 or nil
    if Dealer.busy() then
        Deal.block = "Working"
    elseif not Dealer.fresh(Deal.get, Deal.pay, now) then
        Deal.block = Dealer.stuck and "No market answer, click to try again" or "Reading the market"
    elseif Dealer.free < 1 then
        Deal.block = "All order slots are taken, collect or cancel one"
    elseif q.fee > Dealer.gold then
        Deal.block = "Not enough gold, the fee is " .. Market.number(q.fee)
    elseif q.pay > Market.have(Deal.pay) then
        Deal.warn = "Only " .. Market.number(Market.have(Deal.pay)) .. " " .. Market.items[Deal.pay].name .. " found. Click again to try anyway"
    elseif q.edge and q.edge < -10 then
        Deal.warn = string.format("%.0f %% below the usual value. Click again to trade anyway", -q.edge)
    end
end

function Deal.update(now)
    local book = Dealer.book(Deal.get, Deal.pay)
    local held = Deal.pay and Market.have(Deal.pay) or 0
    local s = judged
    if now - judged_at < JUDGE_MS and s.pay == Deal.pay and s.get == Deal.get and s.drive == Deal.drive and s.amount == Deal.amount and s.mode == Deal.mode
        and s.book == book and s.held == held and s.busy == Dealer.busy() and s.free == Dealer.free and s.stuck == Dealer.stuck then return end
    judged_at = now
    judged = { pay = Deal.pay, get = Deal.get, drive = Deal.drive, amount = Deal.amount, mode = Deal.mode, book = book, held = held, busy = Dealer.busy(), free = Dealer.free, stuck = Dealer.stuck }
    judge(now)
end

function Deal.go(now)
    Deal.update(now)
    if Dealer.stuck and not Dealer.busy() then
        Dealer.retry()
        return
    end
    local q = Deal.quote
    if not q or Deal.block then return end
    if Deal.warn and now - Deal.armed > ARMED_MS then
        Deal.armed = now
        return
    end
    Deal.armed = 0
    local pair = { pay = Deal.pay, get = Deal.get }
    for i = #Deal.again, 1, -1 do
        if Deal.again[i].pay == pair.pay and Deal.again[i].get == pair.get then table.remove(Deal.again, i) end
    end
    table.insert(Deal.again, 1, pair)
    Deal.again[AGAIN + 1] = nil
    save()
    Dealer.push({ { kind = "trade", want = Deal.get, have = Deal.pay, get_n = q.get, pay_n = q.pay } })
end

function Deal.repeat_pair(pair)
    Deal.pay, Deal.get, Deal.drive, Deal.amount, Deal.slot = pair.pay, pair.get, "pay", math.max(1, Market.have(pair.pay)), "get"
    if Market.is_fiat(pair.pay) and not Market.is_fiat(pair.get) then Deal.drive, Deal.amount = "get", 1 end
    aim()
end

function Deal.compare()
    if Dealer.busy() or not Deal.pay or not Deal.get then return end
    local selling = Market.is_fiat(Deal.get)
    if not selling and not Market.is_fiat(Deal.pay) then return end
    local fixed = selling and Deal.pay or Deal.get
    local amount = Deal.drive == (selling and "pay" or "get") and Deal.amount or Deal.quote and Deal.quote[selling and "pay" or "get"] or 1
    local jobs, results = {}, {}
    for _, f in ipairs(Market.FIAT) do
        if f ~= fixed then
            jobs[#jobs + 1] = { kind = "probe", want = selling and f or fixed, have = selling and fixed or f, drive = selling and "pay" or "get", amount = amount, results = results }
        end
    end
    jobs[#jobs].last = true
    Dealer.push(jobs)
end

function Deal.adopt()
    local b = Dealer.best
    if not b then return end
    Dealer.best = nil
    if b.coin and b.drive == "pay" and Deal.pay == b.item then Deal.get = b.coin
    elseif b.coin and b.drive == "get" and Deal.get == b.item then Deal.pay = b.coin end
    aim()
end

function Deal.marked()
    local n, worth = 0, 0
    for id in pairs(Deal.marks) do
        if Market.have(id) < 1 then
            Deal.marks[id] = nil
        else
            n += 1
            worth += Market.value(id, Market.have(id)) or 0
        end
    end
    return n, worth
end

function Deal.sell_marked()
    local jobs = {}
    for _, it in ipairs(Market.mine) do
        local coin = Deal.marks[it.id] and Market.payout(it.id, Market.have(it.id))
        if coin and #jobs < Dealer.free then
            jobs[#jobs + 1] = { kind = "trade", have = it.id, want = coin, amount = Market.have(it.id), mode = Deal.mode, guard = Deal.guard }
            Deal.marks[it.id] = nil
        end
    end
    if #jobs > 0 then Dealer.push(jobs) end
end

function Deal.collect_all()
    local jobs = {}
    for _, o in ipairs(Dealer.orders) do
        if o.can_collect_bought or o.can_collect_unsold then jobs[#jobs + 1] = { kind = "collect", id = o.id } end
    end
    if #jobs > 0 then Dealer.push(jobs) end
end

function Deal.relist(o)
    Dealer.push({
        { kind = "cancel", id = o.id, chain = o.id }, { kind = "collect", id = o.id, chain = o.id },
        { kind = "trade", have = o.have.id, want = o.want.id, amount = o.unsold > 0 and o.unsold or o.have_total, mode = "first", guard = Deal.guard, chain = o.id },
    })
end

return Deal
