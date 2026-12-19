local Move = require("bot.move")
local Items = require("bot.items")
local Rules = require("bot.rules")

local M = {
    id = "ritual",
    name = "Ritual",
    icon = "flame",
    scope = "map",
    text = "Starts every ritual altar, stays in the circle until it is done and then buys the most valuable favours (market price first, tribute cost as fallback).",
    defaults = { enabled = true, reroll = true, defer = false, use_prices = true, priority_rules = {}, ignore_rules = {} },
    priorities = { { key = "ritual", label = "Ritual", default = 1.0 } },
}

local st = { shopped = false }

function M.on_area()
    st = { shopped = false }
end

local function altars()
    local r = core.league.ritual.get_altars()
    return (r and r.altars) or {}, r
end

function M.propose(ctx, out)
    local list, info = altars()
    local open = 0
    for _, a in ipairs(list) do
        if a.entity and (a.phase == "ready" or a.phase == "active") then
            open += 1
            local p = a.entity:get_position()
            if p then
                out[#out + 1] = {
                    key = "ritual:" .. a.entity:get_id(), kind = "altar", label = "Ritual altar", entity_id = a.entity:get_id(),
                    cell = p, data = { radius = a.radius }, interrupt = a.phase == "active",
                    score = ctx.score(a.phase == "active" and 200 or 110, ctx.priority("ritual"), Move.dist(ctx.pos, p)),
                }
            end
        end
    end
    local state = core.league.ritual.get_state()
    if not st.shopped and open == 0 and state and state.possible and (state.tribute or 0) > 0 and #list > 0 and list[1].entity then
        local p = list[1].entity:get_position()
        if p then
            out[#out + 1] = {
                key = "ritual_rewards", kind = "rewards", label = "Ritual favours", entity_id = list[1].entity:get_id(), cell = p,
                score = ctx.score(120, ctx.priority("ritual"), Move.dist(ctx.pos, p)),
            }
        end
    end
end

local function offer_value(o, mc)
    local item = o.item and Items.normalize(o.item, mc.use_prices) or nil
    if item and Rules.first(mc.ignore_rules, item) then return -1 end
    local bonus = 0
    if item and Rules.first(mc.priority_rules, item) then bonus = 1e6 end
    if mc.use_prices and item and item.value then return bonus + item.value * 1000 end
    return bonus + (o.cost or 0)
end

local function shop(task, ctx)
    local mc = ctx.mcfg(M.id)
    local fav = core.league.ritual.get_favours()
    if not fav then
        task.state.opens = task.state.opens or 0
        if task.state.opens > 12 then
            st.shopped = true
            return "fail", "favours window did not open"
        end
        local e = core.object_manager.get_entity(task.entity_id)
        if not e then return "fail", "altar gone" end
        local p = e:get_position()
        task.state.target = task.state.target or M.click_target(e, p)
        local tgt = core.object_manager.get_entity(task.state.target) or e
        local res = ctx.act.interact(ctx, tgt, task.key, { retry_ms = 1500 })
        if res == "sent" then
            task.state.opens = task.state.opens + 1
            if task.state.opens % 3 == 0 then
                local ok, why = core.league.ritual.open_rewards()
                if not ok then core.log("Bot: ritual open_rewards: " .. tostring(why)) end
                task.state.target = M.click_target(e, p, tgt:get_id())
            end
        end
        return "running", "opening the favours (" .. tostring(tgt:get_path()) .. ")"
    end
    local offers = {}
    for _, o in ipairs(fav.offers or {}) do
        if o.cost and o.cost ~= 0xffff then offers[#offers + 1] = o end
    end
    table.sort(offers, function(a, b) return offer_value(a, mc) > offer_value(b, mc) end)
    local tribute = fav.tribute or 0
    for _, o in ipairs(offers) do
        if offer_value(o, mc) >= 0 and (o.cost or 0) <= tribute then
            if ctx.act.every("ritual_take", 700, ctx.now) then
                local r, why = core.league.ritual.take(o.id)
                if r then ctx.event("ritual: took " .. tostring(o.item and (o.item.unique_name or o.item.name) or o.id)) end
                if not r and why then return "running", tostring(why) end
            end
            return "running", "buying favours"
        end
    end
    if mc.reroll and fav.can_reroll and not task.state.rerolled then
        task.state.rerolled = true
        core.league.ritual.reroll()
        return "running", "rerolling"
    end
    if mc.defer and not task.state.deferred then
        task.state.deferred = true
        local ids = {}
        for _, o in ipairs(offers) do
            if (o.defer_cost or math.huge) <= tribute and offer_value(o, mc) >= 0 then ids[#ids + 1] = o.id end
        end
        if #ids > 0 then core.league.ritual.defer(ids) end
        return "running", "deferring"
    end
    st.shopped = true
    ctx.act.close_panels(ctx.now)
    return "done", "favours bought"
end

function M.run(task, ctx)
    if task.kind == "rewards" then return shop(task, ctx) end
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "fail", "altar gone" end
    local a = nil
    for _, x in ipairs((altars())) do
        if x.entity and x.entity:get_id() == task.entity_id then a = x end
    end
    if not a or (a.phase ~= "ready" and a.phase ~= "active") then return "done", "ritual done" end
    local p = e:get_position()
    local state = core.league.ritual.get_state()
    if state and state.in_ritual then
        local radius = math.max(25, (a.radius or 30) * 0.9)
        if Move.dist(ctx.pos, p) > 70 then
            Move.to(ctx, p, task.key, { near = radius * 0.6 })
            return "running", "back into the circle"
        end
        local reach = ctx.pilot.reach()
        local best = nil
        for _, r in ipairs(core.combat.get_threats({ range = 80, limit = 30 }) or {}) do
            if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not ctx.bot.is_ignored(r.id) then
                local path = r.entity and tostring(r.entity:get_path() or "") or ""
                local ritual_mob = path:find("LeagueRitual", 1, true) ~= nil
                local inside = Move.dist({ x = r.x, y = r.y }, p) <= radius
                if (ritual_mob or inside) and (not best or r.distance < best.distance) then best = r end
            end
        end
        if best and (not ctx.pilot.target_id() or best.distance > reach * 0.8) then
            local goal = { x = best.x, y = best.y }
            Move.to(ctx, goal, task.key .. ":mob", { near = math.max(4, reach * 0.5) })
            return "running", "ritual: going for " .. tostring(best.entity and best.entity:get_name() or "a monster")
        end
        return "running", best and "fighting the ritual" or "ritual: waiting for the next wave"
    end
    task.state.target = task.state.target or M.click_target(e, p)
    local tgt = core.object_manager.get_entity(task.state.target) or e
    local res, why = ctx.act.interact(ctx, tgt, task.key)
    if res == "sent" then
        task.state.sends = (task.state.sends or 0) + 1
        if task.state.sends % 4 == 0 then task.state.target = M.click_target(e, p, tgt:get_id()) end
    end
    if res == "fail" then return "fail", why end
    return "running", "starting the ritual (" .. tostring(tgt:get_path()) .. ")"
end

function M.click_target(altar, p, skip)
    local lines = {}
    local best, bd = nil, math.huge
    for _, c in ipairs(core.object_manager.get_entities({ max_distance = 200 }) or {}) do
        local cp = c:get_position()
        local id = c:get_id()
        if cp and id and Move.dist(cp, p) <= 15 and c:get_kind() ~= "monster" and c:get_kind() ~= "item" and c:get_kind() ~= "player" then
            local okI, it = pcall(c.get_interaction, c)
            local enabled = okI and type(it) == "table" and it.enabled ~= false
            local path = tostring(c:get_path())
            lines[#lines + 1] = string.format("%s kind=%s d=%.0f interact=%s targetable=%s", path, tostring(c:get_kind()), Move.dist(cp, p),
                tostring(okI and type(it) == "table" and it.enabled), tostring(c:is_targetable()))
            if enabled and id ~= skip and c:is_targetable() ~= false then
                local score = Move.dist(cp, p) - (path:find("Ritual", 1, true) and 10 or 0) - (id == altar:get_id() and 0 or 3)
                if score < bd then best, bd = id, score end
            end
        end
    end
    core.log("Bot: ritual altar candidates: " .. table.concat(lines, " | "))
    return best or altar:get_id()
end

function M.settings(mc, W)
    W.toggle(mc, "use_prices", "Buy by market price", "Otherwise the most expensive tribute cost first")
    W.toggle(mc, "reroll", "Reroll when nothing is worth it")
    W.toggle(mc, "defer", "Defer what you cannot afford")
end

return M
