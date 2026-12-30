local Shim = require("bot.evade.shim")

local T = {}

local STEP, FINE = 0.1, 0.005
local LONGEST = 16
local LEAD = 0.25
local TAIL = 0.35
local LATE = 0.12
local BLIND = 0.5
local LOW = 0.25
local NOBODY = "-"

local SUSTAINED = { "breath", "beam", "laser", "vomit", "flame", "cyclone", "tornado", "loop", "disco", "barrage", "vortex", "charge", "dash" }
local AT_END = { charge = true, ramping_01 = true, form = true }
local NOW = { explode = true, blast = true, explosion = true, Detonate = true, close = true, charge_end = true, strike = true }
local KINDS = { circle = 1, ring = 7, box = 49, pill = 343, sector = 2401, polygon = 16807 }

local book, failed = {}, {}
local TRIES = 20

local function sustained(clip)
    for _, w in ipairs(SUSTAINED) do
        if clip:find(w, 1, true) then return true end
    end
    return false
end

local function ask(fn, actor, anim, name, at)
    local list, was, pos = {}, anim.name, anim.position
    anim.name, anim.position = name, at
    Shim.asking = true
    local ok, err = pcall(fn, actor, Shim.query(list))
    Shim.asking = false
    anim.name, anim.position = was, pos
    if not ok then error(err, 0) end
    return list
end

local function digest(list)
    local high, kinds = 0, 0
    for _, s in ipairs(list) do
        if s.high then high += 1 end
        kinds += KINDS[s.kind]
    end
    return { n = #list, high = high, kinds = kinds }
end

local function same(a, b)
    return a.n == b.n and a.high == b.high and a.kinds == b.kinds
end

local function sweep(fn, actor, anim, name, length)
    local function look(at) return digest(ask(fn, actor, anim, name, at)) end
    local runs, from, last, at = {}, 0, look(0), 0
    while at < length do
        local to = math.min(length, at + STEP)
        local now = look(to)
        if not same(now, last) then
            local a, b = at, to
            while b - a > FINE do
                local m = (a + b) / 2
                if same(look(m), last) then a = m else b = m end
            end
            runs[#runs + 1] = { from = from, to = b, d = last }
            from, last = b, now
        end
        at = to
    end
    runs[#runs + 1] = { from = from, to = length, d = last, open = true }
    return runs
end

local function study(fn, actor, anim)
    local length = math.min(LONGEST, anim.length and anim.length > 0 and anim.length or LONGEST)
    local plain = sweep(fn, actor, anim, NOBODY, length)
    local bare = #plain > 1
    local base = bare and { n = 0, high = 0, kinds = 0 } or plain[1].d
    local list, strong = {}, false
    for _, r in ipairs(sweep(fn, actor, anim, anim.name, length)) do
        local n, high = r.d.n - base.n, r.d.high - base.high
        if n > 0 or high > 0 or n == 0 and high == 0 and r.d.kinds ~= base.kinds then
            list[#list + 1] = { from = r.from, to = r.to, high = high > 0, open = r.open }
            strong = strong or high > 0
        end
    end
    return { list = list, bare = bare, strong = strong, sustained = bare or sustained(anim.name) }
end

function T.schedule(ao, fn, actor, anim)
    local clips = book[ao]
    if not clips then
        clips = {}
        book[ao] = clips
    end
    local s = clips[anim.name]
    if s == nil then
        Shim.dry = true
        local ok, r = pcall(study, fn, actor, anim)
        Shim.dry = false
        if not ok then error(r, 0) end
        s = r
        local key = ao .. anim.name
        if Shim.broken then failed[key] = (failed[key] or 0) + 1 end
        if not Shim.broken or failed[key] >= TRIES then clips[anim.name] = s end
    end
    return s
end

local function mark(s)
    local a, b = s.from or s.points and s.points[1] or s, s.to or s
    return string.format("%s%s%s:%.1f:%.1f:%.1f:%.1f:%.1f", s.kind, s.high and "h" or "l", tostring(s.owner), a.x, a.y, b.x or 0, b.y or 0, s.radius or s.outer or s.width or 0)
end

local function put(out, s, t0, t1, impact, sure, clip)
    s.t0, s.t1, s.impact, s.sure, s.clip = t0, t1, impact, sure, clip
    s.weight = s.high and (sure and 1 or BLIND) or LOW
    out[#out + 1] = s
end

local function contacts_of(w, s, anim, rate, contacts)
    local list = {}
    for _, f in ipairs(contacts or {}) do list[#list + 1] = (f * anim.length - anim.position) / rate end
    if #list == 0 then return nil end
    if s.sustained then
        local b = (w.to - anim.position) / rate
        return { { math.max(0, list[1]), b, list[1] > 0 and list[1] or nil } }
    end
    local out = {}
    for _, t in ipairs(list) do
        if t > -0.05 then out[#out + 1] = { math.max(0, t - 0.05), t + 0.15, math.max(0, t) } end
    end
    return out
end

local function times(w, s, anim, rate, contacts)
    local pos = anim.position
    local a, b = (w.from - pos) / rate, (w.to - pos) / rate
    if w.open and w.from <= FINE and not s.bare then
        local known = anim.length and anim.length > 0 and w.high and contacts_of(w, s, anim, rate, contacts)
        if known then return known, true end
        if AT_END[anim.name] then return { { math.max(0, b - 0.1), b + 0.1, math.max(0, b) } }, true end
        if NOW[anim.name] then return { { 0, math.min(b, TAIL - pos / rate) } }, true end
        return { { 0, b } }, false
    end
    if w.open then
        if s.sustained then return { { math.max(0, a), b, a > 0 and a or nil } }, true end
        return { { math.max(0, a), a + TAIL, a > -LATE and math.max(0, a) or nil } }, a > -LATE
    end
    if w.to - w.from <= LEAD or not w.high then return { { math.max(0, b - 0.05), b + 0.05, math.max(0, b) } }, true end
    return { { math.max(0, a), b, a > 0 and a or nil, true } }, true
end

function T.collect(out, ao, fn, actor, horizon, contacts)
    local anim = actor:getCurrentAnimation()
    if not anim or not anim.active or anim.name == "" then
        local list = {}
        fn(actor, Shim.query(list))
        for _, s in ipairs(list) do put(out, s, 0, math.huge, nil, true, nil) end
        return
    end
    local s = T.schedule(ao, fn, actor, anim)
    local free = {}
    if not s.bare then
        local live = {}
        fn(actor, Shim.query(live))
        if #live > 0 and #s.list > 0 then
            for _, one in ipairs(ask(fn, actor, anim, NOBODY, anim.position)) do free[mark(one)] = true end
        end
        for _, one in ipairs(live) do
            if #s.list == 0 or free[mark(one)] then put(out, one, 0, math.huge, nil, true, nil) end
        end
    end
    local rate = math.max(anim.rate or 1, 0.05)
    for _, w in ipairs(s.list) do
        if w.to >= anim.position and (w.high or not s.strong) and (w.from - anim.position) / rate <= horizon then
            local spans, sure = times(w, s, anim, rate, contacts)
            for _, span in ipairs(spans) do
                if span[2] > 0 and span[1] <= horizon then
                    local short = w.to - w.from < 2 * FINE
                    local moment = short and (w.from + w.to) / 2 or math.clamp(anim.position + (span[3] or 0) * rate, w.from + FINE, w.to - FINE)
                    for _, one in ipairs(ask(fn, actor, anim, anim.name, moment)) do
                        if not free[mark(one)] then
                            put(out, one, span[1], span[2], span[3], sure, anim.name)
                            one.long = s.sustained and not AT_END[anim.name] or span[4] == true
                        end
                    end
                end
            end
        end
    end
end

return T
