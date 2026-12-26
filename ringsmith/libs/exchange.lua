local Market = require("market")
local Maths = require("maths")

local Exchange = { open = false, gold = 0, free = 0, aim = nil, stuck = nil, book = nil }

local WAIT_MS, RESEND_MS, BLIND_MS, BLANK_MS, STATE_MS = 10000, 1500, 400, 1200, 400
local aimed_at, sent_at, state_at = 0, -math.huge, -math.huge

local function name(id)
    local it = Market.items[id]
    return it and it.name or id
end

Exchange.name = name

function Exchange.look(want, have)
    local a = Exchange.aim
    if a and a.want == want and a.have == have then return end
    Exchange.aim = { want = want, have = have }
    Exchange.stuck, Exchange.book = nil, nil
    aimed_at, sent_at = core.get_update_time(), -math.huge
end

function Exchange.release()
    Exchange.aim, Exchange.stuck, Exchange.book = nil, nil, nil
end

local function pick(side, id)
    local ok, why
    if side == "want" then
        ok, why = core.exchange.select(name(id), nil, { wait = false })
    else
        ok, why = core.exchange.select(nil, name(id), { wait = false })
    end
    if not ok and not tostring(why):find("queue_full", 1, true) then Exchange.stuck = tostring(why) end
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
    local held = first == "want" and w or first == "have" and h or nil
    if held ~= a[first] then pick(first, a[first]) else pick(other, a[other]) end
end

local function follow(now)
    local a = Exchange.aim
    if not a or Exchange.stuck then return end
    local b = core.exchange.book()
    local w, h = b and b.want and b.want.id, b and b.have and b.have.id
    local match = w == a.want and h == a.have
    a.met = match and (a.met or now) or nil
    local blank = match and #b.available == 0 and #b.competing == 0 and now - a.met < BLANK_MS
    if match and b.current and not b.loading and not blank then
        Exchange.book = Maths.parse(b)
        return
    end
    if not match then select_pair(a, w, h, now) end
    if not Exchange.book and now - aimed_at > WAIT_MS then Exchange.stuck = "no answer" end
end

function Exchange.fee(id, n)
    local g = core.exchange.gold_factor(name(id), n)
    if g and g.cost then return g.cost end
    local it = Market.items[id]
    return it and it.fee * n or 0
end

function Exchange.tick(now)
    Exchange.open = core.exchange.is_open() == true
    if not Exchange.open then return end
    if now - state_at >= STATE_MS then
        state_at = now
        local s = core.exchange.state()
        if s then Exchange.gold, Exchange.free = s.gold or 0, s.free or 0 end
    end
    follow(now)
end

return Exchange
