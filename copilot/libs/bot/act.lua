local Move = require("bot.move")

local Act = {}

local INTERACT_RANGE = 8
local RETRY_MS = 700

local last = {}

function Act.every(key, ms, now)
    local t = last[key]
    if t and now - t < ms then return false end
    last[key] = now
    return true
end

function Act.reset()
    last = {}
end

function Act.position(e)
    local ok, p = pcall(e.get_position, e)
    if ok then return p end
    return nil
end

Act.holding = nil

function Act.release_due(now)
    local h = Act.holding
    if h and now >= h.until_at then
        Act.holding = nil
        core.combat.release_skill(h.instance_id, { queued = true })
    end
end

function Act.send_interact(entity)
    local now = core.get_update_time()
    if Act.holding and now < Act.holding.until_at then return true end
    local ctx, cwhy = core.combat.get_context({ unattended = true })
    local why = "no context: " .. tostring(cwhy)
    if not ctx and tostring(cwhy):find("ui_open", 1, true) then Act.close_panels(now) end
    if ctx then
        local okI, it = pcall(entity.get_interaction, entity)
        local channelled = okI and type(it) == "table" and it.channelled == true
        local hold_s = channelled and math.max(1.5, (tonumber(it.duration_s) or 0) + 0.5) or 0
        core.log("Bot: sending interact with " .. tostring(entity:get_path()) .. (channelled and (" (hold " .. hold_s .. " s)") or ""))
        local r, w = core.combat.interact(entity, ctx, { queued = true })
        if r then
            Move.track(r.ticket, "interact")
            if r.instance_id then
                if channelled then
                    Act.holding = { instance_id = r.instance_id, until_at = now + hold_s * 1000 }
                else
                    core.combat.release_skill(r.instance_id, { queued = true })
                end
            end
            return true
        end
        why = w
    end
    if not Move.mouse_fallback then return false, "direct interaction refused: " .. tostring(why) end
    return core.input.interact(entity)
end

function Act.interact(ctx, entity, key, opts)
    opts = opts or {}
    local p = Act.position(entity)
    if not p then return "fail", "gone" end
    local okP, ip = pcall(entity.get_interaction_point, entity, { radius = 12 })
    if okP and type(ip) == "table" and ip.nav and ip.status ~= "unreachable" and ip.status ~= "no_grid" then
        if not ip.in_range then
            local st, why = Move.to(ctx, ip.nav, key, { near = 1.5, urgent = opts.force })
            if st == "fail" then return "fail", why end
            if st ~= "arrived" then return "moving" end
        end
    else
        local range = opts.range or INTERACT_RANGE
        if Move.dist(ctx.pos, p) > range then
            local st, why = Move.to(ctx, p, key, { near = range - 2, urgent = opts.force })
            if st == "fail" then return "fail", why end
            return "moving"
        end
    end
    if ctx.pilot.casting() and not opts.force then return "waiting" end
    if Act.every("interact:" .. key, opts.retry_ms or RETRY_MS, ctx.now) then
        local ok, why = Act.send_interact(entity)
        if not ok then return "waiting", tostring(why) end
        return "sent"
    end
    return "waiting"
end

function Act.pickup(ctx, entity, key)
    local p = Act.position(entity)
    if not p then return "fail", "gone" end
    if Move.dist(ctx.pos, p) > 14 then
        local st, why = Move.to(ctx, p, key, { near = 10 })
        if st == "fail" then return "fail", why end
        return "moving"
    end
    if Act.every("pickup:" .. key, 450, ctx.now) then
        local ok = Act.send_interact(entity)
        if not ok and Move.mouse_fallback then core.input.pick_up(entity) end
        return "sent"
    end
    return "waiting"
end

local seen_portals = {}

function Act.own_portal(me, range)
    local name = me:get_name()
    local list = core.object_manager.get_entities({ kind = "portal", max_distance = range or 80 })
    if type(list) ~= "table" then return nil end
    local best, bd = nil, math.huge
    local pos = me:get_position()
    for _, e in ipairs(list) do
        local owner = e:get_portal_owner()
        local path = tostring(e:get_path() or "")
        local town = path:find("TownPortal", 1, true) ~= nil or path:find("MultiplexPortal", 1, true) ~= nil
        local pid = e:get_id()
        if pid and not seen_portals[pid] then
            seen_portals[pid] = true
            core.log("Bot: portal nearby " .. path .. " owner=" .. tostring(owner) .. " me=" .. tostring(name))
        end
        if owner == name or (town and (owner == nil or owner == "")) then
            local p = Act.position(e)
            local d = p and pos and Move.dist(p, pos) or 0
            if d < bd then best, bd = e, d end
        end
    end
    return best
end

function Act.open_portal(now, fallback_key)
    if not Act.every("portal_scroll", 3500, now) then return false, "wait" end
    local ctx = core.combat.get_context({ unattended = true })
    if ctx and core.travel and core.travel.open_portal then
        local r, why = core.travel.open_portal(ctx)
        if r and r.sent ~= false then
            core.log("Bot: portal requested")
            return true
        end
        core.log_warning("Bot: open_portal refused: " .. tostring(why or (r and r.reason)))
    end
    local ok, why = core.input.press_action("use_portal_scroll")
    if not ok and fallback_key and fallback_key ~= 0 then
        ok, why = core.input.press_key(fallback_key)
        if ok then core.log("Bot: pressed portal key " .. string.format("0x%02X", fallback_key)) end
    end
    if not ok then core.log_warning("Bot: portal key refused: " .. tostring(why)) end
    return ok, why
end

local stash_why = nil

local function stash_entity(me)
    local pos = me:get_position()
    local best, bd = nil, math.huge
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Stash", max_distance = 250 }) or {}) do
        local path = tostring(e:get_path() or "")
        if not path:find("Guild", 1, true) and e:is_targetable() ~= false then
            local p = Act.position(e)
            local d = p and pos and Move.dist(p, pos) or math.huge
            if d < bd then best, bd = e, d end
        end
    end
    return best
end

function Act.open_stash(ctx)
    if core.game_ui.is_open("stash") == true then return true end
    local chest = stash_entity(ctx.me)
    if chest then
        local st, why = Act.interact(ctx, chest, "stash", { retry_ms = 1500 })
        return false, "walking to the stash" .. (why and (" (" .. why .. ")") or "")
    end
    if Act.every("stash_open", 1500, ctx.now) then
        local ok, why = core.stash.open("stash")
        stash_why = not ok and tostring(why) or nil
        if not ok then ctx.log_once("stash_open", "Bot: stash.open refused: " .. tostring(why)) end
    end
    if stash_why then
        local e = stash_entity(ctx.me)
        if not e then return false, "no stash found (" .. stash_why .. ")" end
        local st = Act.interact(ctx, e, "stash", { retry_ms = 1500 })
        return false, "walking to the stash (" .. st .. ", " .. stash_why .. ")"
    end
    return false, "walking to the stash"
end

function Act.close_panels(now)
    if Act.every("close_panels", 800, now) then core.game_ui.close_panels() end
end

return Act
