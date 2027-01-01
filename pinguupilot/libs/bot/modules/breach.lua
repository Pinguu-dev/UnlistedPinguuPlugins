local Move = require("bot.move")
local Immune = require("bot.immune")
local Store = require("bot.store")

local M = {
    id = "breach",
    name = "Breach",
    icon = "circle-dot",
    scope = "map",
    text = "Opens breaches by walking into the hand, clears the breach mobs inside every expanding circle (center first) and walks the circle edge when none are left, kills the breach rares once it is stable, opens breach chests, talks to Ailith and runs the Breach Stabiliser of a Hive Fortress.",
    defaults = {
        enabled = true, clear_breaches = true, prioritize_clearing = "Loot At Feet", centric = true,
        clear_hives = true, open_chests = true,
    },
    priorities = {
        { key = "breach", label = "Breach: Breach", default = 1.0 },
        { key = "breach_chest", label = "Breach: Chest", default = 1.0 },
        { key = "breach_hive", label = "Breach: Hive", default = 1.0 },
        { key = "breach_mob", label = "Breach: Breach Mobs", default = 1.0 },
    },
}

local EDGE_INSET = 10
local EDGE_REACHED = 50
local EDGE_TIMEOUT_MS = 5000
local EDGE_STEP = math.rad(80)
local EDGE_ATTEMPTS = 6
local AT_FEET = 25
local STAB_RADIUS = 100
local URGENT = 100000
local STABLE_IDLE_MS = 25000
local CLOSING_MS = 15000
local REWARD_MS = 3500
local LAST_RESORT = 1e-6
local WATCH_MS = 500

local function fresh()
    return { reach = {}, seen = {}, watch_at = -math.huge }
end

local st = fresh()

function M.on_area()
    st = fresh()
end

local function entries()
    local ok, list = pcall(core.league.breach.get_entries)
    return ok and type(list) == "table" and list or {}
end

local function key_of(b)
    return tostring(b.x) .. "," .. tostring(b.y)
end

local function blood()
    local ok, v = pcall(core.league.breach.get_hive_blood)
    return ok and type(v) == "number" and v or nil
end

local function watch(ctx, list)
    for _, b in ipairs(list) do
        local s = st.seen[key_of(b)]
        if not s then
            s = {}
            st.seen[key_of(b)] = s
        end
        if b.status == "started" or b.status == "stable" then s.opened = true end
        if b.status == "stable" then s.stable = true end
        if s.opened and (b.status == "collapsing" or b.status == "finished") and s.status ~= b.status then s.over_at = ctx.now end
        s.status = b.status
    end
    local map = ctx.bot.map
    if not map or #list == 0 or ctx.now - st.watch_at < WATCH_MS then return end
    st.watch_at = ctx.now
    local r = map.breach
    local held = blood()
    if not r then
        r = { wombgifts = 0, blood_start = held }
        map.breach = r
    end
    r.blood, r.blood_start = held or r.blood, r.blood_start or held
    r.total, r.closed, r.stable = #list, 0, 0
    for _, b in ipairs(list) do
        local s = st.seen[key_of(b)]
        if b.status == "collapsing" or b.status == "finished" then r.closed += 1 end
        if s.stable then r.stable += 1 end
    end
end

local function closing(ctx, b)
    local s = st.seen[key_of(b)]
    if not s or not s.over_at then return false end
    return ctx.now - s.over_at < (b.status == "collapsing" and CLOSING_MS or b.status == "finished" and REWARD_MS or 0)
end

local function state_of(e)
    local ok, sm = pcall(e.get_state_machine, e)
    return ok and type(sm) == "table" and sm or {}
end

local function reachable(ctx, key, target, radius)
    local r = st.reach[key]
    if r and ctx.now - r.at < 2000 then return r.ok end
    local ok, res = pcall(core.nav.is_reachable, target, radius or 0, { links = true })
    local v = not (ok and res == false)
    st.reach[key] = { at = ctx.now, ok = v }
    return v
end

local function unstable_circles()
    local out = {}
    for _, b in ipairs(entries()) do
        if b.status == "started" then out[#out + 1] = { x = b.x, y = b.y, radius = b.radius or 0 } end
    end
    return out
end

local function in_circle(p, circles)
    for _, c in ipairs(circles) do
        if Move.dist(p, c) <= c.radius then return true end
    end
    return false
end

local function breach_mobs(ctx)
    local out = {}
    for _, e in ipairs(core.object_manager.get_entities({ kind = "monster", path_contains = "Metadata/Monsters/Breach", max_distance = 300 }) or {}) do
        local id = e:get_id()
        if id and e:is_alive() and e:is_hostile() ~= false and e:is_targetable() == true and not ctx.bot.is_ignored(id) and Immune.hittable(ctx, id, e, "breach") then
            local p = e:get_position()
            if p then out[#out + 1] = { id = id, x = p.x, y = p.y, entity = e } end
        end
    end
    return out
end

local function last_rare(ctx)
    local best, bd = nil, math.huge
    for _, m in ipairs(breach_mobs(ctx)) do
        local d = Move.dist(ctx.pos, m)
        if d < bd then
            local rarity = m.entity:get_rarity()
            if (state_of(m.entity).minimap_icon == 1 or rarity == "rare" or rarity == "unique") and reachable(ctx, "mob:" .. m.id, m.entity, 0) then best, bd = m, d end
        end
    end
    return best
end

local function breach_chests(ctx)
    local out = {}
    for _, e in ipairs(core.object_manager.get_entities({ kind = "chest", path_contains = "Metadata/Chests/Breach", max_distance = 300 }) or {}) do
        local id = e:get_id()
        local okC, c = pcall(e.get_chest, e)
        local opened = e:is_opened() == true or (okC and type(c) == "table" and c.opened == true)
        local p = e:get_position()
        if id and p and not opened and e:is_targetable() == true then out[#out + 1] = { id = id, x = p.x, y = p.y, entity = e } end
    end
    return out
end

function M.propose(ctx, out)
    local mc = ctx.mcfg(M.id)
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Monsters/Breach/NPC/ChayulaFarmer", max_distance = 300 }) or {}) do
        local okN, npc = pcall(e.get_npc, e)
        local p = e:get_position()
        if p and okN and type(npc) == "table" and npc.has_quest == true then
            out[#out + 1] = {
                key = "breach_ailith:" .. tostring(e:get_id()), kind = "ailith", label = "Talk to Ailith", entity_id = e:get_id(),
                cell = p, score = ctx.score(110, ctx.priority("breach_hive"), Move.dist(ctx.pos, p)),
            }
        end
    end
    if mc.clear_breaches ~= false then
        local urgent_mode = mc.prioritize_clearing ~= "Disabled"
        local farming = Store.module("device").strategy == "Breach Farmer" or nil
        local list = entries()
        watch(ctx, list)
        for _, b in ipairs(list) do
            local cell = { x = b.x, y = b.y }
            local key = "breach:" .. tostring(b.x) .. "," .. tostring(b.y) .. ":" .. tostring(b.status)
            if b.status == "not_started" then
                out[#out + 1] = {
                    key = key, kind = "breach", label = "Start breach", cell = cell, data = { x = b.x, y = b.y }, collect = farming, retry_path = true,
                    score = ctx.score(110, ctx.priority("breach"), Move.dist(ctx.pos, cell)),
                }
            elseif b.status == "started" then
                out[#out + 1] = {
                    key = key, kind = "breach", label = "Resume expanding breach", cell = { x = ctx.pos.x, y = ctx.pos.y },
                    data = { x = b.x, y = b.y }, interrupt = true, repeatable = true,
                    score = urgent_mode and URGENT or ctx.score(160, ctx.priority("breach_mob"), 0),
                }
            elseif b.status == "stable" then
                out[#out + 1] = {
                    key = key, kind = "breach", label = "Resume stabilised breach", cell = cell, data = { x = b.x, y = b.y }, collect = true, retry_path = true,
                    score = ctx.score(160, ctx.priority("breach_mob"), Move.dist(ctx.pos, cell)),
                }
            elseif closing(ctx, b) then
                out[#out + 1] = {
                    key = key, kind = "breach", label = "Wait for the breach reward", cell = { x = ctx.pos.x, y = ctx.pos.y }, data = { x = b.x, y = b.y },
                    collect = true, repeatable = true, idle = true, score = LAST_RESORT,
                }
            end
        end
    end
    if mc.clear_hives ~= false then
        local requested = false
        if mc.open_chests ~= false then
            for _, c in ipairs(breach_chests(ctx)) do
                if reachable(ctx, "chest:" .. c.id, c.entity, 0) then
                    requested = true
                    out[#out + 1] = {
                        key = "breach_chest:" .. c.id, kind = "chest", label = "Open breach chest", entity_id = c.id,
                        cell = { x = c.x, y = c.y }, score = ctx.score(110, ctx.priority("breach_chest"), Move.dist(ctx.pos, c)),
                    }
                end
            end
        end
        if not requested then
            local okS, s = pcall(core.league.breach.get_stabiliser)
            if okS and type(s) == "table" and (s.status == "not_started" or s.status == "started") and s.x and s.y then
                local cell = { x = s.x, y = s.y }
                out[#out + 1] = {
                    key = "breach_stabiliser", kind = "stabiliser", label = "Complete the Breach Stabiliser", cell = cell,
                    repeatable = true, interrupt = s.status == "started",
                    score = ctx.score(110, ctx.priority("breach_hive"), Move.dist(ctx.pos, cell)),
                }
            end
        end
    end
end

local function edge_target(task, ctx, circles)
    local s = task.state
    local circle, cd = nil, math.huge
    for _, c in ipairs(circles) do
        local d = Move.dist(ctx.pos, c)
        if d < cd then circle, cd = c, d end
    end
    if not circle then return nil end
    local ckey = string.format("%d,%d", math.floor(circle.x), math.floor(circle.y))
    if s.edge_circle ~= ckey then
        s.edge = nil
        s.edge_circle = ckey
    end
    if s.edge and (Move.dist(ctx.pos, s.edge) <= math.min(EDGE_REACHED, math.max(8, circle.radius * 0.5))
        or ctx.now - s.edge_at > EDGE_TIMEOUT_MS or not reachable(ctx, "edge:" .. s.edge.x .. "," .. s.edge.y, s.edge, 0)) then
        s.edge = nil
    end
    if not s.edge then
        local d = math.max(circle.radius - EDGE_INSET, 0)
        for _ = 1, EDGE_ATTEMPTS do
            s.angle = (s.angle or 0) + EDGE_STEP
            local c = core.nav.find_walkable_cell(math.floor(circle.x + math.cos(s.angle) * d), math.floor(circle.y + math.sin(s.angle) * d), 25, { reachable = true, links = true })
            if c then
                s.edge, s.edge_at = { x = c.x, y = c.y }, ctx.now
                s.edge_n = (s.edge_n or 0) + 1
                break
            end
        end
    end
    return s.edge
end

local PACK_CELLS, PACK_WORTH, START_COST, CENTRE_PULL = 15, 0.5, 15, 0.3

function M.best_mob(pos, mobs, circles, centric)
    local inside = {}
    for _, m in ipairs(mobs) do
        if in_circle(m, circles) then inside[#inside + 1] = m end
    end
    local best, bs = nil, math.huge
    for _, m in ipairs(inside) do
        local pack, out = 0, 0
        for _, o in ipairs(inside) do
            if math.abs(o.x - m.x) <= PACK_CELLS and math.abs(o.y - m.y) <= PACK_CELLS then pack += 1 end
        end
        for _, c in ipairs(centric and circles or {}) do
            local d = Move.dist(m, c)
            if c.radius > 0 and d <= c.radius then out = math.max(out, d / c.radius) end
        end
        local s = (Move.dist(pos, m) + START_COST) / pack ^ PACK_WORTH * (1 + CENTRE_PULL * out)
        if s < bs then best, bs = m, s end
    end
    return best
end

local function clear_unstable(task, ctx, circles)
    local mc = ctx.mcfg(M.id)
    local mode = mc.prioritize_clearing or "Loot At Feet"
    local reach = math.max(4, ctx.pilot.reach() * 0.6)
    for _, c in ipairs(breach_chests(ctx)) do
        if in_circle(c, circles) and Move.dist(ctx.pos, c) <= AT_FEET then
            local res, why = ctx.act.interact(ctx, c.entity, task.key .. ":chest:" .. c.id)
            if res == "fail" then ctx.bot.ignore(c.id) end
            return "running", "opening a breach chest (" .. tostring(why or res) .. ")"
        end
    end
    if mode == "Loot At Feet" then
        local okL, Loot = pcall(require, "bot.modules.loot")
        if okL and type(Loot) == "table" and Loot.visible then
            for _, f in ipairs(Loot.visible() or {}) do
                if Move.dist(ctx.pos, f) <= AT_FEET and in_circle(f, circles) and not ctx.tasks.blacklist["loot:" .. f.id] then
                    local e = core.object_manager.get_entity(f.id)
                    if e then
                        ctx.act.pickup(ctx, e, task.key .. ":loot:" .. f.id)
                        return "running", "looting at feet"
                    end
                end
            end
        end
    end
    local best = M.best_mob(ctx.pos, breach_mobs(ctx), circles, mc.centric ~= false)
    if best then
        task.state.edge = nil
        local res, why = Move.to(ctx, best, task.key .. ":mob:" .. best.id, { near = reach, circle = true })
        if res == "fail" then
            ctx.bot.ignore(best.id)
            return "running", "breach mob unreachable (" .. tostring(why) .. ")"
        end
        return "running", "clearing the unstable breach"
    end
    if mode == "Disabled" then
        for _, c in ipairs(breach_chests(ctx)) do
            if in_circle(c, circles) and not ctx.bot.is_ignored(c.id) then
                local res = ctx.act.interact(ctx, c.entity, task.key .. ":chest:" .. c.id)
                if res == "fail" then ctx.bot.ignore(c.id) end
                return "running", "opening a breach chest"
            end
        end
    end
    local edge = edge_target(task, ctx, circles)
    if edge then
        local res = Move.to(ctx, edge, task.key .. ":edge:" .. tostring(task.state.edge_n or 0), { near = 6 })
        if res == "fail" or res == "arrived" then task.state.edge = nil end
        return "running", "moving to the breach edge"
    end
    return "running", "no objectives inside the breach circle"
end

local function run_breach(task, ctx)
    local mc = ctx.mcfg(M.id)
    if mc.clear_breaches == false then return "done", "breach clearing is off" end
    local circles = unstable_circles()
    if #circles > 0 then return clear_unstable(task, ctx, circles) end
    local cur = nil
    for _, b in ipairs(entries()) do
        if b.x == task.data.x and b.y == task.data.y then cur = b end
    end
    if not cur then return "done", "target breach not found" end
    local center = { x = cur.x, y = cur.y }
    if cur.status == "collapsing" or cur.status == "finished" then
        if not closing(ctx, cur) then return "done", "breach is over" end
        return "running", "nothing else to do, the reward appears here"
    end
    if cur.status == "not_started" then
        local d = Move.dist(ctx.pos, center)
        if d > 100 then
            local res, why = Move.to(ctx, center, task.key .. ":approach", { near = 60 })
            if res == "fail" then return "fail", why end
            return "running", "walking to the breach"
        end
        local dx, dy = center.x - ctx.pos.x, center.y - ctx.pos.y
        local len = math.sqrt(dx * dx + dy * dy)
        local through = center
        if len > 0.5 then through = { x = center.x + dx / len * 10, y = center.y + dy / len * 10 } end
        local res, why = Move.to(ctx, through, task.key, { near = 2 })
        if res == "fail" then
            res, why = Move.to(ctx, center, task.key .. ":center", { near = 2 })
            if res == "fail" then return "fail", why end
        end
        return "running", "activating the breach"
    end
    if cur.status == "stable" then
        local m = last_rare(ctx)
        if m then
            task.state.idle_at = nil
            local res, why = Move.to(ctx, m, task.key .. ":rare:" .. m.id, { near = math.max(4, ctx.pilot.reach() * 0.6), circle = true })
            if res == "fail" then
                ctx.bot.ignore(m.id)
                return "running", "breach rare unreachable (" .. tostring(why) .. ")"
            end
            return "running", "killing breach rare"
        end
        local res, why = Move.to(ctx, center, task.key .. ":center", { near = 8 })
        if res == "fail" then return "fail", why end
        if res ~= "arrived" then return "running", "breach stabilised, returning to center" end
        task.state.idle_at = task.state.idle_at or ctx.now
        if ctx.now - task.state.idle_at > STABLE_IDLE_MS then
            core.log("Bot: breach at " .. key_of(cur) .. " stays open without monsters, going on")
            return "done", "no more breach rares"
        end
        return "running", "waiting for the next breach rares"
    end
    return "running", "breach status " .. tostring(cur.status)
end

local SKILL_CONDITIONS = {
    ["Metadata/Monsters/Breach/ChayulaSkills/ChayulaAilithHealDaemon"] = function(s)
        return (s.hp or 0) < (s.hp_max or 0) * 0.5
    end,
}

local function pos_of(e)
    local ok, p = pcall(e.get_position, e)
    return ok and p or nil
end

local function stabiliser_entity()
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Metadata/MiscellaneousObjects/Brequel/BrequelStabiliser", max_distance = 400 }) or {}) do
        return e
    end
    return nil
end

local function run_stabiliser(task, ctx)
    local okS, s = pcall(core.league.breach.get_stabiliser)
    if not okS or type(s) ~= "table" or (s.status ~= "not_started" and s.status ~= "started") then return "done", "stabiliser finished" end
    local loc = { x = s.x, y = s.y }
    local stab = stabiliser_entity()
    if not stab then
        local res, why = Move.to(ctx, loc, task.key .. ":loc", { near = 8 })
        if res == "fail" then return "fail", why end
        return "running", "stabiliser not found, moving to its location"
    end
    if stab:is_targetable() == true then
        local res, why = ctx.act.interact(ctx, stab, task.key .. ":use", { retry_ms = 1500 })
        if res == "fail" then return "fail", why end
        return "running", "using the Breach Stabiliser"
    end
    local okK, skills = pcall(core.league.breach.get_skills)
    for _, sk in ipairs(okK and type(skills) == "table" and skills or {}) do
        local ready = type(sk.states) == "table" and sk.states.ready == 1
        local cond = sk.meta and SKILL_CONDITIONS[sk.meta]
        if ready and sk.entity and (not cond or cond(s)) then
            local p = pos_of(sk.entity)
            if p and Move.dist(ctx.pos, p) > 60 then
                Move.to(ctx, p, task.key .. ":skill", { near = 50 })
                return "running", "moving to Brequel skill"
            end
            if ctx.act.every("breach_skill", 500, ctx.now) then pcall(ctx.act.send_interact, sk.entity) end
            return "running", "using Brequel skill " .. tostring(sk.text or sk.meta or "")
        end
    end
    local best, bd = nil, math.huge
    for _, r in ipairs(require("snapshot").threats({ range = 200, limit = 40 }) or {}) do
        local d = Move.dist({ x = r.x, y = r.y }, loc)
        if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not ctx.bot.is_ignored(r.id) and d <= STAB_RADIUS and d < bd then
            best, bd = r, d
        end
    end
    if best then
        Move.to(ctx, { x = best.x, y = best.y }, task.key .. ":mob", { near = math.max(4, ctx.pilot.reach() * 0.6), circle = true })
        return "running", "fighting mobs around the stabiliser"
    end
    Move.to(ctx, loc, task.key .. ":stay", { near = 10 })
    return "running", "staying around the stabiliser"
end

function M.run(task, ctx)
    if task.kind == "breach" then return run_breach(task, ctx) end
    if task.kind == "stabiliser" then return run_stabiliser(task, ctx) end
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "done", "gone" end
    if task.kind == "chest" then
        local okC, c = pcall(e.get_chest, e)
        if e:is_opened() == true or (okC and type(c) == "table" and c.opened == true) or e:is_targetable() ~= true then return "done", "chest opened" end
    elseif task.kind == "ailith" then
        local okN, npc = pcall(e.get_npc, e)
        if not (okN and type(npc) == "table" and npc.has_quest == true) then return "done", "talked to Ailith" end
    end
    local res, why = ctx.act.interact(ctx, e, task.key, { retry_ms = 1200 })
    if res == "fail" then return "fail", why end
    return "running", task.label
end

function M.settings(mc, W)
    require("bot.parts").switches({
        { t = mc, key = "clear_breaches", label = "Clear breaches", icon = "swords" },
        { t = mc, key = "centric", label = "Middle first", icon = "crosshair", detail = "Kills near the middle before the edge" },
        { t = mc, key = "open_chests", label = "Open the chests", icon = "package" },
        { t = mc, key = "clear_hives", label = "Hive Fortresses", icon = "shield", detail = "With their chests and the Breach Stabiliser" },
    })
    require("bot.choices").named(mc, "prioritize_clearing", "Loot while it is open", { "Disabled", "Loot At Feet", "Loot After" },
        { "As always", "Only what is close", "When it is over" })
end

return M
