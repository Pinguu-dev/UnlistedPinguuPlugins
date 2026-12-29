local Move = require("bot.move")

local Circle = {}

local MIN_NEAR = 12
local STEP_CELLS = 14
local MIN_STEP = 6
local RADIUS_STEP = 10
local OUTER_PART = 0.9
local REACHED = 4
local SPOT_MS = 1500
local MIN_SPOT_MS = 300
local TARGET_SHIFT = 10
local RETRY_MS = 400
local REISSUE_MS = 350
local GAP_MS = 500
local MOVED_CELLS = 3
local STILL_MS = 1500
local SLOT_MS = 450
local SLOT_MAX_MS = 1500
local CROWD_CELLS = 12
local CROWD_COST = 10
local TURN_COST = 5
local MAX_CHECKS = 3
local CURSE_MS = 4000

local s = { dir = 1, last = -math.huge, sent = -math.huge, retry = -math.huge }
local curses = {}

function Circle.reset()
    s = { dir = s.dir, last = -math.huge, sent = -math.huge, retry = -math.huge }
    curses = {}
end

local function acting(me)
    if not me then return false end
    local ok, a = pcall(me.get_action_state, me)
    return ok and type(a) == "table" and a.busy == true and a.moving ~= true and not tostring(a.action):lower():find("move", 1, true)
end

local function open(from, to, layer)
    local ok, ray = pcall(core.nav.raycast, { x = from.x, y = from.y }, { x = to.x, y = to.y }, { layer = layer })
    return ok and type(ray) == "table" and ray.blocked == false
end

local function crowd(cell, rows)
    local n = 0
    for _, r in ipairs(rows) do
        if r.x and (r.health_percent == nil or r.health_percent > 0) and Move.dist(r, cell) < CROWD_CELLS then n += 1 end
    end
    return n
end

local function pick(ctx, target, near)
    local pos = ctx.pos
    local d = Move.dist(pos, target)
    local angle = d > 0.5 and math.atan2(pos.y - target.y, pos.x - target.x) or 0
    local out = math.clamp(near * OUTER_PART, d - RADIUS_STEP, d + RADIUS_STEP)
    local rows = require("snapshot").threats({ range = 60, limit = 40 }) or {}
    local found = {}
    for turn, dir in ipairs({ s.dir, -s.dir }) do
        for k, r in ipairs({ out, out * 0.75 }) do
            local a = angle + dir * math.min(1.2, STEP_CELLS / math.max(r, 8))
            local x, y = math.floor(target.x + math.cos(a) * r), math.floor(target.y + math.sin(a) * r)
            local c = core.nav.find_walkable_cell(x, y, 3, { reachable = true })
            if c and Move.dist(pos, c) >= MIN_STEP and not Move.fenced(c) and open(pos, c, "walk") then
                found[#found + 1] = { x = c.x, y = c.y, dir = dir, cost = crowd(c, rows) * CROWD_COST + (turn - 1) * TURN_COST + k }
            end
        end
    end
    table.sort(found, function(a, b) return a.cost < b.cost end)
    local sees = open(pos, target, "sight")
    for i = 1, math.min(MAX_CHECKS, #found) do
        local c = found[i]
        if not sees or open(c, target, "sight") then
            local danger = core.nav.get_danger(c)
            if not danger or not danger.in_danger then return c end
        end
    end
    return nil
end

function Circle.step(ctx, target, near)
    local now = ctx.now
    local id = ctx.pilot.target_id()
    if near < MIN_NEAR or not id or not require("snapshot").attackable(core.object_manager.get_entity(id)) then
        s.spot, s.slot = nil, nil
        return false
    end
    if now - s.last > GAP_MS then
        s.spot, s.slot, s.moved, s.moved_at = nil, nil, nil, now
    end
    s.last = now
    if not s.moved or Move.dist(s.moved, ctx.pos) >= MOVED_CELLS then
        s.moved, s.moved_at = { x = ctx.pos.x, y = ctx.pos.y }, now
    end
    local spot = s.spot
    local age = spot and now - spot.at or math.huge
    if not spot or Move.dist(ctx.pos, spot) <= REACHED or age > SPOT_MS or (age > MIN_SPOT_MS and Move.dist(spot.target, target) > TARGET_SHIFT) then
        if now < s.retry then return false end
        spot = pick(ctx, target, near)
        s.spot = spot
        if not spot then
            s.retry, s.slot = now + RETRY_MS, nil
            return false
        end
        spot.at, spot.target = now, { x = target.x, y = target.y }
        s.dir, s.sent = spot.dir, -math.huge
    end
    local slot = s.slot
    if slot and (now >= slot.cap or (slot.walked and now >= slot.walked + SLOT_MS)) then
        s.slot, s.moved_at = nil, now
    elseif not slot and now - s.moved_at > STILL_MS then
        s.slot = { cap = now + SLOT_MAX_MS }
    end
    if ctx.pilot.casting() or acting(ctx.me) then return true end
    if now - s.sent > REISSUE_MS then
        if not Move.issue(spot) then
            s.spot, s.slot, s.retry = nil, nil, now + RETRY_MS
            return false
        end
        s.sent = now
        if not s.told then
            s.told = true
            core.log(string.format("Bot: circling the target, %.0f cells away, range %.0f", Move.dist(ctx.pos, target), near))
        end
    end
    if s.slot and not s.slot.walked then s.slot.walked = now end
    Move.status = "circling the target"
    return true
end

function Circle.active()
    return core.get_update_time() - s.last < GAP_MS and s.spot ~= nil
end

function Circle.walking()
    return s.slot ~= nil and core.get_update_time() < s.slot.cap and Circle.active()
end

function Circle.cursed(target, skill)
    if not target then return false end
    local at = curses[skill .. ":" .. tostring(target:getActorId())]
    if at and core.get_update_time() - at < CURSE_MS then return true end
    local ok, buffs = pcall(target.getBuffs, target)
    for _, b in ipairs(ok and type(buffs) == "table" and buffs or {}) do
        if tostring(b:getKey()):lower():find(skill:lower(), 1, true) then return true end
    end
    return false
end

function Circle.note_curse(target, skill)
    if target then curses[skill .. ":" .. tostring(target:getActorId())] = core.get_update_time() end
end

return Circle
