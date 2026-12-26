local Maths = {}

local SLIP = 0.05
local STEP = 0.01
local OPTIMISM = 1.04
local MOST, REDUCED = 999999, 65000
local EPS = 1e-9

local function gcd(a, b)
    while b > 0 do a, b = b, a % b end
    return a
end

function Maths.parse(book)
    local function side(list, rate, better)
        local out = {}
        for _, e in ipairs(list or {}) do
            local g, t = e.give, e.take
            if g and t and g > 0 and t > 0 then out[#out + 1] = { rate = rate(g, t), stock = e.stock or 0 } end
        end
        table.sort(out, better)
        return out
    end
    return {
        offers = side(book.available, function(g, t) return g / t end, function(a, b) return a.rate > b.rate end),
        rivals = side(book.competing, function(g, t) return t / g end, function(a, b) return a.rate < b.rate end),
    }
end

local function instant(offers, drive, amount)
    local best = offers[1]
    if not best then return nil end
    local covered, pick = 0, best
    for _, o in ipairs(offers) do
        if o.rate < best.rate * (1 - SLIP) then break end
        covered += o.stock
        pick = o
        if covered >= (drive == "get" and amount or math.floor(amount * o.rate + EPS)) then break end
    end
    return pick.rate, covered
end

function Maths.rate(book, mode, drive, amount, usual)
    if mode == "now" then return instant(book.offers, drive, amount) end
    local offer, rival = book.offers[1], book.rivals[1]
    local rate
    if rival then
        rate = mode == "first" and rival.rate * (1 - STEP) or rival.rate
    else
        rate = math.max(offer and offer.rate * OPTIMISM or 0, usual or 0)
    end
    if offer and rate < offer.rate then rate = offer.rate end
    return rate > 0 and rate or nil, 0
end

function Maths.size(rate, drive, amount)
    amount = math.min(amount, MOST)
    local get, pay
    if drive == "get" then
        get, pay = amount, math.max(1, math.ceil(amount / rate - EPS))
        if pay > MOST then
            get = math.floor(MOST * rate + EPS)
            pay = math.ceil(get / rate - EPS)
        end
    else
        get = math.min(MOST, math.floor(amount * rate + EPS))
        pay = math.min(amount, math.max(1, math.ceil(get / rate - EPS)))
    end
    if get < 1 then return nil, math.ceil(1 / rate - EPS) end
    local d = gcd(get, pay)
    if math.max(get, pay) / d > REDUCED then
        local lot = math.ceil(math.max(get, pay) / REDUCED)
        if drive == "get" then
            get = math.floor(get / lot)
            pay = math.max(1, math.ceil(get / rate - EPS))
            if pay > MOST // lot then
                pay = MOST // lot
                get = math.floor(pay * rate + EPS)
            end
        else
            local whole = pay
            repeat
                pay = math.max(1, whole // lot)
                get = math.floor(pay * rate + EPS)
                lot += 1
            until get <= REDUCED or pay == 1
            lot = math.min(lot - 1, whole)
        end
        get = math.min(get, MOST // lot, REDUCED)
        pay = math.min(pay, math.max(1, math.ceil(get / rate - EPS)))
        if get < 1 then return nil, math.ceil(1 / rate - EPS) end
        get, pay = get * lot, pay * lot
    end
    return { get = get, pay = pay }
end

function Maths.quote(book, mode, drive, amount, usual)
    local rate, covered = Maths.rate(book, mode, drive, amount, usual)
    if not rate then return nil, "none" end
    local q, least = Maths.size(rate, drive, amount)
    if not q then return nil, "small", least end
    q.rate, q.now = rate, 0
    if mode == "now" then
        q.now = math.min(1, covered / q.get)
    else
        for _, o in ipairs(book.offers) do
            if o.rate >= q.get / q.pay - EPS then q.now += o.stock end
        end
        q.now = math.min(1, q.now / q.get)
    end
    return q
end

return Maths
