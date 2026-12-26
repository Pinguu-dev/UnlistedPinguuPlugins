local Move = require("bot.move")

local M = {
    id = "exiles",
    name = "Rogue Exiles",
    icon = "user",
    scope = "map",
    text = "Hunts rogue exiles and escorts tormented spirits to the next rare or unique monster.",
    defaults = { enabled = true, spirits = true },
    priorities = {
        { key = "exiles", label = "Rogue Exile", default = 1.0 },
        { key = "spirits", label = "Tormented Spirit escort", default = 1.0 },
    },
}

local EXILE_PREFIX = "Metadata/Monsters/RogueExiles"
local SPIRIT_AO = "Metadata/Monsters/TormentedSpirits/GuidingLight_"
local FOLLOW_RANGE = 50
local RARE_RANGE = 200
local TRIGGER_RANGE = 20
local TRIGGER_GIVE_UP_MS = 8000
local STALL_MS = 10000
local STALL_DISTANCE = 5
local POSSESSION_RANGE_GIVE_UP_MS = 10000
local HAUNT_SKILL_ID = "haunt"
local PATROL_AHEAD = 30
local RARE = { rare = true, unique = true }

local st = { ignored = {}, escort = nil, reach = {} }
local bot_ref = nil

local function hook(bot)
    bot_ref = bot
    if bot.__spirit_hooked then return end
    bot.__spirit_hooked = true
    bot.escort_ignored = bot.escort_ignored or {}
    local filter, is_ignored = bot.filter, bot.is_ignored
    bot.filter = function(row)
        if row and row.id and bot.escort_ignored[row.id] then return false end
        return filter(row)
    end
    bot.is_ignored = function(id)
        if id and bot.escort_ignored[id] then return true end
        return is_ignored(id)
    end
end

local function clear_rare_ignores(bot)
    local t = bot and bot.escort_ignored
    if not t then return end
    for id in pairs(t) do t[id] = nil end
end

local function states(e)
    local ok, s = pcall(e.get_state_machine, e)
    if ok and type(s) == "table" then return s end
    return {}
end

local function is_activated(spirit)
    local s = states(spirit)
    return s.active == 1 and s.wisp_time == 1
end

local function current_haunt_target(spirit)
    local ok, _, d = pcall(spirit.get_current_action, spirit)
    if not ok or type(d) ~= "table" then return nil end
    local skill = d.skill
    if not skill or (skill.active_skill_id ~= HAUNT_SKILL_ID and skill.granted_effect ~= HAUNT_SKILL_ID) then return nil end
    local t = d.target_entity
    if not t and d.target_entity_id then t = core.object_manager.get_entity(d.target_entity_id) end
    if not t then return nil end
    local okR, r = pcall(t.get_rarity, t)
    local okA, alive = pcall(t.is_alive, t)
    if okR and RARE[r] and okA and alive then return t:get_id() end
    return nil
end

local function sync_rare_ignores(bot, me, spirit_pos)
    local t = bot.escort_ignored
    if not t then return false end
    local close = {}
    local near = false
    local range = Move.dist(me, spirit_pos) + RARE_RANGE
    for _, r in ipairs(require("snapshot").threats({ range = range, min_rarity = "rare", limit = 60 }) or {}) do
        if r.id and (r.health_percent == nil or r.health_percent > 0) and RARE[r.rarity or ""] and Move.dist(r, spirit_pos) <= RARE_RANGE then
            close[r.id] = true
            near = true
        end
    end
    for id in pairs(close) do t[id] = true end
    for id in pairs(t) do
        if not close[id] then t[id] = nil end
    end
    return near
end

local function spirits()
    local out, seen = {}, {}
    for _, e in ipairs(core.object_manager.get_entities({ kind = "monster", ao_contains = SPIRIT_AO }) or {}) do
        local id = e:get_id()
        if id and not seen[id] then
            seen[id] = true
            out[#out + 1] = e
        end
    end
    for _, row in ipairs(core.league.map_content.get() or {}) do
        local e = row.entity
        if row.kind == "tormented_spirit" and e then
            local id = e:get_id()
            if id and not seen[id] then
                seen[id] = true
                out[#out + 1] = e
            end
        end
    end
    return out
end

local function in_wildwood()
    local ok, s = pcall(core.league.azmeri.get_state)
    return ok and type(s) == "table" and s.in_wildwood == true
end

local function give_up(ctx, id)
    st.ignored[id] = true
    ctx.bot.ignore(id)
    clear_rare_ignores(ctx.bot)
    if st.escort == id then st.escort = nil end
end

function M.on_area()
    st = { ignored = {}, escort = nil, reach = {} }
    clear_rare_ignores(bot_ref)
end

local function attackable(e)
    local okA, alive = pcall(e.is_alive, e)
    if not okA or not alive then return false end
    if e:is_hostile() ~= true or e:is_targetable() ~= true then return false end
    local okD, immune = pcall(e.cannot_be_damaged, e)
    return not (okD and immune == true)
end

local exile_seen = {}

local function propose_exiles(ctx, out)
    for _, e in ipairs(core.object_manager.get_entities({ kind = "monster", path_prefix = EXILE_PREFIX }) or {}) do
        local id, p = e:get_id(), e:get_position()
        local now_ok = id and attackable(e)
        if now_ok then exile_seen[id] = ctx.now end
        local okA, alive = pcall(e.is_alive, e)
        local recent = id and exile_seen[id] and ctx.now - exile_seen[id] < 5000 and okA and alive == true
        if id and p and not ctx.bot.is_ignored(id) and (now_ok or recent) then
            out[#out + 1] = {
                key = "exile:" .. id, kind = "fight", label = "Rogue exile " .. tostring(e:get_name() or ""),
                entity_id = id, cell = p, score = ctx.score(105, ctx.priority("exiles"), Move.dist(ctx.pos, p)),
            }
        end
    end
end

local function propose_spirit(ctx, out)
    local cur = ctx.tasks.current
    local running = cur and cur.module == M and cur.kind == "spirit"
    if not running then clear_rare_ignores(ctx.bot) end
    local best_active, bad = nil, math.huge
    local best_idle, bid = nil, math.huge
    for _, e in ipairs(spirits()) do
        local id, p = e:get_id(), e:get_position()
        if id and p and not st.ignored[id] then
            local d = Move.dist(ctx.pos, p)
            if id == st.escort then
                best_active, bad = e, -1
            elseif is_activated(e) then
                if d < bad then best_active, bad = e, d end
            elseif d < bid then
                local c = st.reach[id]
                if not c or ctx.now - c.at > 2000 then
                    local okR, r = pcall(core.nav.is_reachable, { x = p.x, y = p.y }, 0)
                    c = { at = ctx.now, ok = okR and r == true }
                    st.reach[id] = c
                end
                if c.ok then best_idle, bid = e, d end
            end
        end
    end
    local e = best_active or best_idle
    if not e then
        st.escort = nil
        return
    end
    local id, p = e:get_id(), e:get_position()
    out[#out + 1] = {
        key = "spirit:" .. id, kind = "spirit", label = "Escort tormented spirit", entity_id = id, cell = p,
        score = ctx.score(110, ctx.priority("spirits"), Move.dist(ctx.pos, p)),
    }
end

function M.propose(ctx, out)
    hook(ctx.bot)
    propose_exiles(ctx, out)
    local mc = ctx.mcfg(M.id)
    if mc.spirits and not in_wildwood() then
        propose_spirit(ctx, out)
    else
        clear_rare_ignores(ctx.bot)
    end
end

local function run_exile(task, ctx)
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "done", "gone" end
    local okA, alive = pcall(e.is_alive, e)
    if not (okA and alive == true) then return "done", "killed" end
    if not attackable(e) and not (exile_seen[task.entity_id] and ctx.now - exile_seen[task.entity_id] < 5000) then return "done", "not attackable" end
    local p = e:get_position()
    if not p then return "fail", "lost" end
    local reach = ctx.pilot.reach() * 0.7
    if Move.dist(ctx.pos, p) > reach then
        local res, why = Move.to(ctx, p, task.key, { near = reach })
        if res == "fail" then return "fail", why end
        return "running", "closing in"
    end
    Move.circle(ctx, p, reach)
    return "running", "fighting"
end

local function move(ctx, task, cell, what)
    local res, why = Move.to(ctx, cell, task.key .. ":" .. what, { near = 4 })
    if res == "fail" then
        give_up(ctx, task.entity_id)
        return "fail", why
    end
    return "running", what
end

local function run_spirit(task, ctx)
    local s = task.state
    local mc = ctx.mcfg(M.id)
    if not mc.spirits or in_wildwood() then
        clear_rare_ignores(ctx.bot)
        return "done", "escort off"
    end
    local spirit = core.object_manager.get_entity(task.entity_id)
    local center = spirit and spirit:get_position()
    if not spirit or not center then
        clear_rare_ignores(ctx.bot)
        if st.escort == task.entity_id then st.escort = nil end
        return "done", "spirit gone"
    end
    st.escort = task.entity_id
    local dist = Move.dist(ctx.pos, center)
    local activated = is_activated(spirit)
    if activated then
        s.close_since = nil
    elseif dist <= TRIGGER_RANGE then
        s.close_since = s.close_since or ctx.now
        if ctx.now - s.close_since >= TRIGGER_GIVE_UP_MS then
            give_up(ctx, task.entity_id)
            return "done", "spirit did not react"
        end
    else
        s.close_since = nil
    end
    if not activated then
        s.haunt, s.out_since = nil, nil
        clear_rare_ignores(ctx.bot)
    else
        local haunting = current_haunt_target(spirit)
        if haunting == nil then
            s.haunt, s.out_since = nil, nil
            sync_rare_ignores(ctx.bot, ctx.pos, center)
        elseif s.haunt ~= haunting then
            sync_rare_ignores(ctx.bot, ctx.pos, center)
            s.haunt = haunting
        end
    end
    if s.haunt then
        s.stall = nil
        if dist > FOLLOW_RANGE then
            s.out_since = s.out_since or ctx.now
            if ctx.now - s.out_since >= POSSESSION_RANGE_GIVE_UP_MS then
                give_up(ctx, task.entity_id)
                return "done", "lost the possession"
            end
            return move(ctx, task, center, "following the spirit")
        end
        s.out_since = nil
        return "running", "waiting for the end of the possession"
    end
    if not activated then
        s.stall = nil
        return move(ctx, task, center, "triggering the spirit")
    end
    if not s.stall or Move.dist(s.stall, center) > STALL_DISTANCE then
        s.stall = { x = center.x, y = center.y, at = ctx.now }
    elseif ctx.now - s.stall.at >= STALL_MS then
        give_up(ctx, task.entity_id)
        return "done", "spirit stalled"
    end
    if dist > FOLLOW_RANGE then return move(ctx, task, center, "following the spirit") end
    local okF, f = pcall(spirit.get_facing, spirit)
    if not okF or type(f) ~= "table" or not f.x then return "running", "next to the spirit" end
    local ax, ay = center.x + f.x * PATROL_AHEAD, center.y + f.y * PATROL_AHEAD
    local okW, c = pcall(core.nav.find_walkable_cell, ax, ay, 10, { reachable = true })
    local ahead = (okW and type(c) == "table" and c.x) and { x = c.x, y = c.y } or { x = ax, y = ay }
    local res, why = Move.to(ctx, ahead, task.key .. ":ahead", { near = 6 })
    if res == "fail" then return "running", "ahead blocked: " .. tostring(why) end
    return "running", "ahead of the spirit"
end

function M.run(task, ctx)
    if task.kind == "spirit" then return run_spirit(task, ctx) end
    return run_exile(task, ctx)
end

function M.settings(mc, W)
    W.toggle(mc, "spirits", "Escort tormented spirits", "Triggers a spirit and escorts it to the next rare or unique monster; rares near it are spared until it possesses one")
end

return M
