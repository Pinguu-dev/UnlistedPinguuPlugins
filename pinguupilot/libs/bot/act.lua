local Move = require("bot.move")
local Poe = require("poe")

local Act = {}

local INTERACT_RANGE = 8
local RETRY_MS = 700
local ENTITY_SHIFT = 3
local DIRECT_RANGE = 25
local NO_PROGRESS_MS = 5000
local SETTLE_MS = 1000
Act.PORTAL_RETRY_MS = 400
local CLOSE_AFTER_SENDS = 2
local EXACT_SHIFT = 4
local INTERACT_MS = 250
local CAST_MS = 700

local last = {}
local approach = {}

function Act.every(key, ms, now)
    local t = last[key]
    if t and now - t < ms then return false end
    last[key] = now
    return true
end

local tickets = {}

function Act.keep(r)
    if type(r) == "table" and r.ticket then tickets[#tickets + 1] = r.ticket end
    return r
end

function Act.collect()
    for i = #tickets, 1, -1 do
        local r, why = core.inventory.poll_message(tickets[i])
        if r ~= nil or why ~= "pending" then
            table.remove(tickets, i)
            if r == nil then core.log("Bot: an item action was not done: " .. tostring(why)) end
        end
    end
end

function Act.reset()
    last = {}
    approach = {}
end

local function sane(p)
    return type(p) == "table" and p.x and p.y and math.abs(p.x) < 100000 and math.abs(p.y) < 100000 and (math.abs(p.x) > 2 or math.abs(p.y) > 2)
end

function Act.pool_share(me)
    return require("bot.vitals").share(me)
end

function Act.position(e)
    local ok, p = pcall(e.get_position, e)
    if ok and sane(p) then return p end
    local okW, w = pcall(e.get_world_position, e)
    if okW and type(w) == "table" and w.x and w.y then
        local okG, g = pcall(core.nav.world_to_grid, w.x, w.y)
        if okG and sane(g) then return g end
    end
    return nil
end

Act.holding = nil

local function may_act(ms)
    return require("bot.init").may_act(ms)
end

local lengths = { at = -math.huge, ms = {} }

local function base_ms(key)
    if not key or key == 0 then return nil end
    local now = core.get_update_time()
    if now - lengths.at >= 1000 then lengths = { at = now, ms = {} } end
    local ms = lengths.ms[key]
    if ms then return ms end
    local stats = core.skill_book.get_skill_stats(key)
    local function stat(name) return tonumber(Poe.read_stat(stats, name)) or 0 end
    ms = math.max(stat("attack_duration_ms"), stat("spell_cast_duration_ms"))
    if stat("skill_is_instant") ~= 0 then ms = 0 elseif ms <= 0 then ms = -1 end
    lengths.ms[key] = ms
    return ms
end

function Act.skill_ms(key)
    local ms = base_ms(key)
    if not ms or ms < 0 then return CAST_MS end
    if ms == 0 then return 0 end
    local me = core.object_manager.get_local_player()
    return ms / (1 + (me and Poe.entity_stat(me, "virtual_action_speed_+%") or 0) / 100)
end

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
    local ctx, cwhy = Move.context()
    local why = "no context: " .. tostring(cwhy)
    if ctx then
        local okI, it = pcall(entity.get_interaction, entity)
        local channelled = okI and type(it) == "table" and it.channelled == true
        local hold_s = channelled and math.max(1.5, (tonumber(it.duration_s) or 0) + 0.5) or 0
        if not may_act(channelled and hold_s * 1000 or INTERACT_MS) then return false, "no time before the next hit" end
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

function Act.approach(ctx, entity, key, opts)
    opts = opts or {}
    local p = Act.position(entity)
    if not p then return "fail", "gone" end
    local id = entity:get_id()
    local d = Move.dist(ctx.pos, approach.key == key and approach.id == id and approach.exact or p)
    if approach.key ~= key or approach.id ~= id or ctx.now - approach.seen > 3000 or d < approach.best - 1 then
        local same = approach.key == key and approach.id == id and Move.dist(approach.at_cell, p) <= ENTITY_SHIFT
        approach = {
            key = key, id = id, best = d, at = ctx.now, nav = same and approach.nav or nil, exact = same and approach.exact or nil, at_cell = same and approach.at_cell or { x = p.x, y = p.y },
            sends = same and approach.sends or 0, sent_at = same and approach.sent_at or nil, spot = same and approach.spot or nil,
        }
    end
    approach.seen = ctx.now
    local function walking()
        if d > DIRECT_RANGE or ctx.now - approach.at <= NO_PROGRESS_MS then return "moving" end
        approach.at = ctx.now
        core.log(string.format("Bot: no progress %.0f cells from %s (%s), interacting from here", d, tostring(entity:get_path()), tostring(Move.status)))
        return "arrived"
    end
    if approach.sends >= (opts.close_after or CLOSE_AFTER_SENDS) and entity:get_kind() ~= "portal" then
        if not approach.spot then
            approach.spot = approach.exact or Move.spot(p.x, p.y, 20) or p
            local okI, ip = pcall(entity.get_interaction_point, entity, { radius = 12 })
            ip = okI and type(ip) == "table" and ip or {}
            core.log(string.format("Bot: %s ignores the click from %.0f cells (%s, in range %s, sight %s), walking up to %d,%d", tostring(entity:get_path()), d, tostring(ip.status),
                tostring(ip.in_range), tostring(ip.sight_ok), approach.spot.x, approach.spot.y))
        end
        if Move.dist(ctx.pos, approach.spot) > 2 and ctx.now - approach.at <= NO_PROGRESS_MS then
            local st, why = Move.to(ctx, approach.spot, key .. ":close", { near = 2, urgent = opts.force })
            if st == "fail" and opts.close_after then
                approach.sends, approach.spot = 0, nil
                return "arrived"
            end
            if st == "fail" then return "fail", why end
            if st ~= "arrived" then return "moving" end
        end
        return "arrived"
    end
    local okP, ip = pcall(entity.get_interaction_point, entity, { radius = 12 })
    local usable = okP and type(ip) == "table" and ip.nav and ip.status ~= "unreachable" and ip.status ~= "no_grid"
    if usable and ip.status == "exact" and not approach.exact and Move.dist(ip.nav, p) > (ip.range or 0) + EXACT_SHIFT then
        approach.nav, approach.exact = ip.nav, ip.nav
        d = Move.dist(ctx.pos, ip.nav)
        approach.best, approach.at = d, ctx.now
        core.log(string.format("Bot: %s is clicked from %d,%d, %.0f cells from its body", tostring(entity:get_path()), ip.nav.x, ip.nav.y, Move.dist(ip.nav, p)))
    end
    if usable or approach.nav then
        if not (usable and ip.in_range) then
            approach.nav = approach.nav or ip.nav
            local st, why = Move.to(ctx, approach.nav, key, { near = 1.5, urgent = opts.force })
            if st == "fail" then
                approach.nav = nil
                return "fail", why
            end
            if st ~= "arrived" then return walking() end
        end
    else
        local range = opts.range or INTERACT_RANGE
        if Move.dist(ctx.pos, p) > range then
            local st, why = Move.to(ctx, p, key, { near = range - 2, urgent = opts.force })
            if st == "fail" then return "fail", why end
            return walking()
        end
    end
    return "arrived"
end

local talk_cache = {}
local talks_by_path = {}
local talks_fresh_at = -math.huge

local talks_stored = nil

function Act.talks(npc)
    local okp, path = pcall(npc.get_path, npc)
    path = tostring(okp and path or "")
    local hit = talks_by_path[path]
    if hit ~= nil then return hit or nil end
    if talks_stored == nil then
        local okS, saved = pcall(core.storage.get, "npc_talks")
        talks_stored = okS and type(saved) == "table" and saved or {}
    end
    if type(talks_stored[path]) == "table" then
        talks_by_path[path] = talks_stored[path]
        return talks_stored[path]
    end
    local now = core.get_update_time()
    if now - talks_fresh_at < 300 then return nil, "busy" end
    talks_fresh_at = now
    local npc_id = path:gsub("@.*$", "")
    local ok, talks = pcall(core.npc.get_talks, npc_id ~= "" and npc_id or npc)
    if not ok or type(talks) ~= "table" then
        talks_by_path[path] = false
        return nil
    end
    local slim = {}
    for i, t in ipairs(talks) do
        slim[i] = { category = t.category, enabled = t.enabled, clicks = t.clicks, text = t.text }
    end
    talks_by_path[path] = slim
    talks_stored[path] = slim
    pcall(core.storage.set, "npc_talks", talks_stored)
    return slim
end

function Act.talk_mods(npc, category)
    local okp, path = pcall(npc.get_path, npc)
    local key = tostring(okp and path or "") .. "|" .. category
    local hit = talk_cache[key]
    if hit ~= nil then return hit or nil end
    local talks, busy = Act.talks(npc)
    if not talks then
        if busy then return nil end
        talk_cache[key] = false
        return nil
    end
    local found = false
    for _, t in ipairs(talks) do
        if t.category == category and t.enabled ~= false then
            for _, mask in ipairs(t.clicks or {}) do
                if type(mask) == "number" and mask ~= 0 then
                    found = { ctrl = bit32.band(mask, 1) ~= 0, alt = bit32.band(mask, 2) ~= 0 }
                    break
                end
            end
            if found then break end
        end
    end
    talk_cache[key] = found
    return found or nil
end

function Act.open_service(ctx, npc, category, key, pick)
    local st, why = Act.approach(ctx, npc, key)
    if st ~= "arrived" then return st, why end
    if pick and core.game_ui.is_open("npc_dialog") == true then
        if not Act.every("service_pick:" .. key, 800, ctx.now) then return "waiting" end
        local ok, w = pick()
        if not ok then return "waiting", tostring(w) end
        return "sent"
    end
    if ctx.pilot.casting() or not may_act(INTERACT_MS) then return "waiting" end
    if not Act.every("service:" .. key, 1500, ctx.now) then return "waiting" end
    local mods = Act.talk_mods(npc, category)
    if mods then
        local c, cwhy = Move.context()
        if c then
            local r, w = core.npc.interact(npc, c, { ctrl = mods.ctrl, alt = mods.alt, queued = true })
            if r then
                Move.track(r.ticket, "service " .. category)
                if r.instance_id then core.combat.release_skill(r.instance_id, { queued = true }) end
                return "sent"
            end
            core.log_warning("Bot: modified click for " .. category .. " refused: " .. tostring(w))
        else
            core.log_warning("Bot: no context for " .. category .. ": " .. tostring(cwhy))
        end
    end
    local ok, w = Act.send_interact(npc)
    if not ok then return "waiting", tostring(w) end
    return "sent"
end

function Act.interact(ctx, entity, key, opts)
    opts = opts or {}
    if approach.sent_at and approach.key == key and approach.id == entity:get_id() and ctx.now - approach.sent_at < math.min(SETTLE_MS, opts.retry_ms or SETTLE_MS) then
        approach.seen = ctx.now
        return "waiting"
    end
    local ast, awhy = Act.approach(ctx, entity, key, opts)
    if ast ~= "arrived" then return ast, awhy end
    if ctx.pilot.casting() and not opts.force or not may_act(INTERACT_MS) then return "waiting" end
    if Act.every("interact:" .. key, opts.retry_ms or RETRY_MS, ctx.now) then
        local ok, why = Act.send_interact(entity)
        if not ok then return "waiting", tostring(why) end
        approach.sent_at = ctx.now
        approach.sends += 1
        return "sent"
    end
    return "waiting"
end

local PICK_RANGE = 14
local PICK_FROM_EDGE = 30

function Act.pickup(ctx, entity, key)
    local p = Act.position(entity)
    if not p then return "fail", "gone" end
    local d = Move.dist(ctx.pos, p)
    if d > PICK_RANGE then
        local st, why = Move.to(ctx, p, key, { near = 10 })
        if st == "fail" then return "fail", why end
        if st ~= "arrived" then return "moving" end
        if d > PICK_FROM_EDGE then return "fail", string.format("no_way, the way ends %.0f cells before it", d) end
    end
    if may_act(INTERACT_MS) and Act.every("pickup:" .. key, 450, ctx.now) then
        local ok = Act.send_interact(entity)
        if not ok and Move.mouse_fallback then core.input.pick_up(entity) end
        return "sent"
    end
    return "waiting"
end

function Act.has_room(w, h)
    w, h = tonumber(w) or 1, tonumber(h) or 1
    local cell, why = core.inventory.find_space(w, h, "main")
    if cell or why ~= nil then return true end
    if w > 1 or h > 1 then return false end
    local free = core.inventory.get_free_cells("main")
    return type(free) ~= "number" or free > 0
end

local seen_portals = {}

local PORTAL_PATHS = { "TownPortal", "MultiplexPortal", "/Town_Portals/", "MiscellaneousObjects/Portals/" }

function Act.player_portal(path)
    for _, part in ipairs(PORTAL_PATHS) do
        if path:find(part, 1, true) then return true end
    end
    return false
end

function Act.portals(range)
    local out, seen = {}, {}
    for _, filter in ipairs({ { kind = "portal", max_distance = range }, { has_type = "portal", max_distance = range } }) do
        for _, e in ipairs(core.object_manager.get_entities(filter) or {}) do
            local id = e:get_id()
            if id and not seen[id] and e:get_kind() ~= "monster" then
                seen[id] = true
                out[#out + 1] = e
            end
        end
    end
    return out
end

function Act.own_portal(me, range)
    local name = me:get_name()
    local list = Act.portals(range or 80)
    local best, bd = nil, math.huge
    local pos = me:get_position()
    for _, e in ipairs(list) do
        local owner = e:get_portal_owner()
        local path = tostring(e:get_path() or "")
        local town = Act.player_portal(path)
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
    if not may_act(CAST_MS) or not Act.every("portal_scroll", 3500, now) then return false, "wait" end
    local ctx = core.combat.get_context({ unattended = true })
    if ctx and core.travel and core.travel.open_portal then
        local r, why = core.travel.open_portal(ctx)
        if r and r.sent ~= false then
            core.log("Bot: portal requested")
            return true
        end
        core.log_warning("Bot: open_portal refused: " .. tostring(why or (r and r.reason)))
    end
    local me = core.object_manager.get_local_player()
    local wp = me and me:get_world_position()
    if ctx and wp then
        for _, s in ipairs(require("snapshot").skills() or {}) do
            if s.id == "BasicTownPortal" and s.skill_key then
                local r, why = core.combat.use_skill(s.skill_key, wp, ctx)
                if r then
                    if r.instance_id then core.combat.release_skill(r.instance_id, { queued = true }) end
                    core.log("Bot: portal skill used")
                    return true
                end
                core.log_warning("Bot: portal skill refused: " .. tostring(why))
                break
            end
        end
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

local stash_spots = nil

function Act.open_stash(ctx)
    if core.game_ui.is_open("stash") == true then return true end
    local chest = stash_entity(ctx.me)
    stash_spots = stash_spots or core.storage.get("stash_spots") or { G3_town = { x = 484, y = 825 } }
    local town = ctx.area:is_town() and tostring(ctx.area:get_id()) or nil
    if town and chest and not stash_spots[town] then
        local p = Act.position(chest)
        if p then
            stash_spots[town] = { x = math.floor(p.x), y = math.floor(p.y) }
            pcall(core.storage.set, "stash_spots", stash_spots)
        end
    elseif town and not chest and stash_spots[town] then
        local spot = stash_spots[town]
        if Move.dist(ctx.pos, spot) > 40 and Move.to(ctx, spot, "stash_spot", { near = 15 }) ~= "fail" then return false, "walking to the stash" end
    end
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
