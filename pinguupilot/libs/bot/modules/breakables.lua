local Pickup = require("bot.pickup")
local Move = require("bot.move")
local Store = require("bot.store")

local kit = require("kit")

local STALL_CASTS = 3
local STALL_MISSES = 4
local IDLE_CHECKS = 2

local function call(e, name, ...)
    local f = e[name]
    if type(f) ~= "function" then return nil end
    local ok, v = pcall(f, e, ...)
    if ok then return v end
    return nil
end

local function chest_open(e)
    if call(e, "is_opened") == true then return true end
    local c = call(e, "get_chest")
    return type(c) == "table" and c.opened == true
end

local function broken(e)
    if call(e, "is_valid") == false then return true end
    if call(e, "is_targetable") == false then return true end
    if call(e, "get_health") ~= nil and call(e, "is_alive") == false then return true end
    if chest_open(e) then return true end
    local t = call(e, "get_transitionable")
    return type(t) == "table" and t.on_damage == true and t.fully == true
end

local function signature(e)
    local t = call(e, "get_transitionable")
    return tostring(call(e, "get_health")) .. "|" .. tostring(type(t) == "table" and t.state or "-") .. "|" .. tostring(chest_open(e))
end

local function short_name(e, fallback)
    local n = call(e, "get_name")
    if type(n) == "string" and n ~= "" then return n end
    local path = tostring(call(e, "get_path") or "")
    local tail = path:match("([^/]+)$")
    return tail and tail ~= "" and tail or fallback
end

local function find_skill(id)
    if not id or id == "" then return 0, "Default attack" end
    local best, best_rank = nil, -1
    for _, s in ipairs(require("snapshot").skills() or {}) do
        if s.id == id and (s.skill_key or s.instance_id) then
            local rank = (s.weapon_ok ~= false and 2 or 0) + (s.can_use and 1 or 0)
            if rank > best_rank then best, best_rank = s, rank end
        end
    end
    if not best then return nil, "skill " .. id .. " is not on the character" end
    return best.skill_key or best.instance_id, best.name or id
end

local function action_seq(me)
    local a = call(me, "get_action_state")
    if type(a) ~= "table" then return nil, nil end
    return a.sequence, a.busy
end

local function scan(ctx, mc)
    local out = {}
    local range = mc.range or 30
    for _, e in ipairs(core.object_manager.get_entities({ kind = "chest", max_distance = range }) or {}) do
        local c = call(e, "get_chest")
        if type(c) == "table" and c.open_on_damage == true and c.opened ~= true and c.locked ~= true and not c.strongbox and not broken(e) then
            local row = Pickup.entity_row(e, "Break " .. tostring(c.name or short_name(e, "object")), 100)
            if row then out[#out + 1] = row end
        end
    end
    if mc.walls then
        for _, e in ipairs(core.object_manager.get_entities({ kind = "other", max_distance = range }) or {}) do
            local t = call(e, "get_transitionable")
            if type(t) == "table" and t.on_damage == true and t.fully ~= true and t.locked ~= true and not broken(e) then
                local row = Pickup.entity_row(e, "Break " .. short_name(e, "wall"), 100)
                if row then out[#out + 1] = row end
            end
        end
    end
    return out
end

local function run(e, task, ctx, st)
    local s = task.state
    local mc = ctx.mcfg("breakables")
    local id = task.entity_id
    local sig = signature(e)
    if s.sig ~= sig then
        s.sig, s.casts, s.misses = sig, 0, 0
    end
    if s.casts >= STALL_CASTS or s.misses >= STALL_MISSES then
        st.used[id] = true
        return "fail", "no progress after " .. s.casts .. " casts, " .. s.misses .. " misses"
    end
    local p = call(e, "get_position")
    if type(p) ~= "table" or not p.x then
        st.used[id] = true
        return "done", "gone"
    end
    local reach = math.max(2, mc.cast_distance or 10)
    if Move.dist(ctx.pos, p) > reach then
        s.pending = nil
        local res, why = Move.to(ctx, p, task.key, { near = math.max(1.5, reach - 1) })
        if res == "fail" then
            st.used[id] = true
            return "fail", why
        end
        if res ~= "arrived" then return "running", "walking to " .. tostring(task.data and task.data.label or "object") end
    end
    if s.pending then
        local pend = s.pending
        if pend.ticket then
            local r, why = core.combat.poll_action(pend.ticket)
            if not r and why == "pending" then return "running", "casting" end
            pend.ticket = nil
            if not r then
                s.misses += 1
                s.pending = nil
                return "running", "cast refused: " .. tostring(why)
            end
        end
        local seq, busy = action_seq(ctx.me)
        if seq == nil or pend.seq == nil or seq ~= pend.seq then
            s.casts += 1
            s.pending = nil
        elseif busy ~= true then
            pend.idle += 1
            if pend.idle < IDLE_CHECKS then return "running", "waiting for the cast" end
            s.misses += 1
            s.pending = nil
        else
            return "running", "waiting for the cast"
        end
    end
    if ctx.pilot.casting() then return "running", "waiting for Co-Pilot" end
    local key, kwhy = find_skill(mc.skill)
    if not key then
        st.used[id] = true
        return "fail", kwhy
    end
    local c, cwhy = Move.context()
    if not c then
        s.misses += 1
        return "running", "no context: " .. tostring(cwhy)
    end
    local target = e
    if not mc.on_target then
        local w = call(e, "get_world_position")
        if type(w) ~= "table" or not w.x then return "running", "no world position" end
        target = { x = w.x, y = w.y, z = w.z }
    end
    local seq = action_seq(ctx.me)
    local ok, r, why = pcall(core.combat.use_skill, key, target, c, { flags = 0x0441 })
    if not ok then r, why = nil, "bad_arg: " .. tostring(r) end
    if not r then
        s.misses += 1
        ctx.log_once("breakables cast", "Bot: breakable cast refused: " .. tostring(why))
        return "running", "cast refused: " .. tostring(why)
    end
    if key ~= 0 then core.combat.release_skill(key, { queued = true }) end
    s.pending = { ticket = r.ticket, seq = seq, idle = 0 }
    return "running", "casting " .. kwhy
end

local skill_cache = { at = -math.huge, ids = {}, labels = {} }

local function skill_options(current)
    local now = core.get_update_time()
    if now - skill_cache.at > 1000 then
        skill_cache.at = now
        local ids, labels, seen = { "" }, { "Default attack" }, {}
        for _, s in ipairs(require("snapshot").skills() or {}) do
            local sid = s.id
            if type(sid) == "string" and sid ~= "" and not seen[sid] and sid:lower() ~= "move" and (s.types == nil or #s.types > 0) then
                seen[sid] = true
                ids[#ids + 1] = sid
                labels[#labels + 1] = tostring(s.name or sid) .. " (" .. sid .. ")"
            end
        end
        skill_cache.ids, skill_cache.labels = ids, labels
    end
    local ids, labels = skill_cache.ids, skill_cache.labels
    for _, sid in ipairs(ids) do
        if sid == (current or "") then return ids, labels end
    end
    local ids2, labels2 = table.clone(ids), table.clone(labels)
    ids2[#ids2 + 1] = current
    labels2[#labels2 + 1] = tostring(current) .. " (not available)"
    return ids2, labels2
end

local function skill_picker(mc)
    kit.field("Breakable Skill", function()
        local ids, labels = skill_options(mc.skill)
        local index = 1
        for i, sid in ipairs(ids) do
            if sid == (mc.skill or "") then index = i end
        end
        local ch, i = kit.dropdown("Breakable Skill##breakables_skill", labels, index)
        if ch and ids[i] then
            mc.skill = ids[i]
            Store.touch()
        end
    end, { detail = "The skill used on barrels, urns and other breakable objects" })
end

return Pickup.module({
    id = "breakables",
    name = "Breakables",
    icon = "hammer",
    text = "Breaks barrels, urns, crates and other breakable objects near the bot with the chosen skill.",
    priority = "breakables", priority_label = "Breakable", priority_default = 0.6,
    default_on = false,
    defaults = { enabled = false, range = 30, skill = "", on_target = true, cast_distance = 10, walls = true },
    remember = false,
    scan = scan,
    finished = function(e) return broken(e) end,
    done_text = "broken",
    run = run,
    settings = function(mc, W)
        W.number(mc, "range", "Range", { min = 5, max = 150, unit = "cells", detail = "How far from the bot breakable objects are looked for" })
        skill_picker(mc)
        W.toggle(mc, "on_target", "Cast on target", "On: aim the skill at the object. Off: aim at its position")
        W.number(mc, "cast_distance", "Cast distance", { min = 2, max = 80, unit = "cells", detail = "The bot walks this close before casting" })
        W.toggle(mc, "walls", "Breakable walls", "Also break walls and other objects that change state when damaged")
    end,
})
