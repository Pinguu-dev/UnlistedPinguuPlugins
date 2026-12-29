local Rules = require("bot.rules")
local Items = require("bot.items")
local Move = require("bot.move")

local R = Rules.rule

local M = {
    id = "loot",
    name = "Loot",
    icon = "gem",
    scope = "map",
    text = "Picks up items that match your loot rules (and the loot filter when enabled), walks over gold piles, goes to town when loot does not fit and waits for delayed boss loot.",
    defaults = {
        enabled = true,
        apply_filter = false,
        gold_pickup = true,
        gold = 300,
        radius = 0,
        min_value = 0,
        overlay = true,
        uniques_all = true,
        auto_pick = true,
        auto_key = 0x76,
        auto_range = 18,
        auto_attack = false,
        rules = {
            R({ "StackableCurrency", "UncutReservationGemStackable", "UncutSkillGemStackable", "UncutSupportGemStackable" }),
            R({ "QuestItem", "Jewel", "MapFragment", "Omen", "PinnacleKeyStackable", "UniqueFragment", "TowerAugmentation",
                "ItemisedSanctum", "VaultKey", "Map", "Breachstone", "BrequelFruit", "Relic", "SanctumSpecialRelic",
                "ExpeditionLogbook", "Expedition2Logbooks" }),
            R({ "Active Skill Gem", "Support Skill Gem", "Meta Skill Gem" }),
            R({}, {}, { { field = "rarity", op = ">=", value = "unique" } }, { all = true }),
        },
        ignore = {},
    },
    priorities = { { key = "looting", label = "Looting", default = 5.0 } },
}

M.keep_on_resume = true

local SCAN_MS = 300
local REWARD_RANGE = 40
local BOSS_SCAN_MS = 1000
local MAX_TRIES = 8
local PICKUP_RANGE = 14
local GRAB_RANGE = 40
local GRAB_MIN_POOL = 0.4
local MEMORY_KEY = "loot_memory"
local MEMORY_MAX_S = 600
local SPOT_ID = 900000001
local GOLD_NEAR = 10
local GOLD_OVERSHOOT = 20
local BOSS_LOOT_DISTANCE = 60
local CLEAR_AROUND_RANGE = 60
local BOSS_REACHED_AT = 35
local BOSS_QUERY_RANGE = 80
local BOSS_EXTRA_WAIT_MS = 2000
local BOSS_LAST_LOOT_MS = 1000
local DROP_DELAY_STAT = "monster_delay_item_drops_millis"

local function fresh()
    return {
        list = {}, at = -math.huge, verdict = {}, full = false, memory = {}, used = {},
        gold = {}, gold_used = {}, bosses = {}, checked = {}, dead = {}, boss_at = -math.huge,
    }
end

local st = fresh()

function M.on_area()
    st = fresh()
end

local function dist(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

local function is_gold(row)
    if not row then return false end
    local id = tostring(row.id or "")
    return row.name == "Gold" or id:find("GoldCoin", 1, true) ~= nil or id == "Gold"
end

local function pos_of(e)
    local ok, p = pcall(e.get_position, e)
    if ok and type(p) == "table" and p.x and p.y and math.abs(p.x) < 100000 and math.abs(p.y) < 100000 then return p end
    return nil
end

function M.reward_zone(p)
    local old = {}
    for _, e in ipairs(core.object_manager.get_entities({ kind = "item" }) or {}) do
        local id = e:get_id()
        if id then old[id] = true end
    end
    st.zone = { x = p.x, y = p.y, old = old }
end

local function in_reward_zone(e, id)
    local z = st.zone
    if not z or not id or z.old[id] then return false end
    local p = pos_of(e)
    return p ~= nil and dist(p, z) <= REWARD_RANGE
end

function M.wanted(e, mc, reward)
    local id = e:get_id()
    local v = id and st.verdict[id]
    if v ~= nil and (v.want or not reward) then return v.want, v end
    local row = e:get_item()
    if not row then return false end
    local item = Items.normalize(row, (mc.min_value or 0) > 0)
    local want, why, gold = false, nil, false
    if is_gold(row) then
        gold = true
        want = mc.gold_pickup and (row.stack or 0) >= math.max(1, mc.gold or 1)
        why = "gold"
    else
        if reward then
            want, why = true, "hideout reward"
        elseif mc.uniques_all ~= false and item.rarity == "unique" then
            want, why = true, "unique"
        elseif (mc.min_value or 0) > 0 and (item.value or 0) >= mc.min_value then
            want, why = true, "value"
        else
            local ok, rule = Rules.decide({ rules = mc.rules, ignore = mc.ignore }, item)
            if ok then want, why = true, "rule: " .. Rules.describe(rule) end
        end
    end
    local verdict = { want = want, why = why, gold = gold, name = item.name or item.base or "item", item = item }
    if id then st.verdict[id] = verdict end
    return want, verdict
end

local function fits(item)
    local ok, cell, why = pcall(core.inventory.find_space, item.width or 1, item.height or 1, "main")
    if not ok then return true end
    return cell ~= nil or why ~= nil
end

M.fits = fits

function M.pickable(e, id, mc, reward)
    local ls = e:get_loot_state()
    if ls and ls.can_loot == false then return nil end
    if mc.apply_filter and not reward then
        local f = e:get_loot_filter()
        if f and f.hidden == true then return nil end
    end
    local want, v = M.wanted(e, mc, reward)
    return want and v or nil
end

local function stat(me, key)
    local ok, v = pcall(me.get_stat, me, key)
    return ok and type(v) == "number" and v or 0
end

local function can_townrun(ctx)
    local map = ctx.bot.map
    if not map then return false end
    if map.resume then return true end
    if ctx.cfg.clearing and ctx.cfg.clearing.town_when_full == false then return false end
    if stat(ctx.me, "disable_player_portals") >= 1 then return false end
    if (map.town_runs or 0) >= 2 then return false end
    local left = core.map.get_portals_left()
    return type(left) == "number" and left >= 1
end

M.can_townrun = can_townrun

function M.visible()
    return st.list
end

local BOSS_GONE_CELLS = 60

local function track_boss_loot(b, now)
    if st.dead[b.id] then return end
    if b.multi == 1 and (b.final or 0) == 0 then
        core.log("Bot: boss loot waiting ignores a non-final boss of a multi-boss fight: " .. tostring(b.path))
        st.bosses[b.id] = nil
        return
    end
    core.log("Bot: tracking boss loot of " .. tostring(b.path))
    st.bosses[b.id] = nil
    st.dead[b.id] = {
        id = b.id, x = b.x, y = b.y, path = b.path, start = now, last_loot = nil,
        limit = (b.delay or 0) + BOSS_EXTRA_WAIT_MS,
    }
end

local function boss_candidate(e,delay)
    if delay>0 then return true end
    local ok,t=pcall(e.get_threat,e)
    return ok and type(t)=="table" and t.boss==true
end

local function boss_states(b, e)
    local ok, sm = pcall(e.get_state_machine, e)
    if ok and type(sm) == "table" then
        if sm.part_of_multiple_boss_fight ~= nil then b.multi = sm.part_of_multiple_boss_fight end
        if sm.am_final_boss_in_fight ~= nil then b.final = sm.am_final_boss_in_fight end
    end
end

local function scan_bosses(ctx)
    for _, e in ipairs(core.object_manager.get_entities({ kind = "monster" }) or {}) do
        local id = e:get_id()
        if id and not st.checked[id] and not st.dead[id] then
            st.checked[id] = true
            local delay = stat(e, DROP_DELAY_STAT)
            if boss_candidate(e,delay) and e:is_alive() ~= false and e:is_hostile()==true then
                local p = pos_of(e)
                if p then
                    local b = { id = id, x = p.x, y = p.y, delay = delay, path = tostring(e:get_path() or "") }
                    boss_states(b, e)
                    st.bosses[id] = b
                end
            end
        end
    end
    for id, b in pairs(st.bosses) do
        local e = core.object_manager.get_entity(id)
        if not e then
            if math.max(math.abs(ctx.pos.x - b.x), math.abs(ctx.pos.y - b.y)) <= BOSS_GONE_CELLS then
                track_boss_loot(b, ctx.now)
            else
                st.bosses[id], st.checked[id] = nil, nil
            end
        else
            local p = pos_of(e)
            if p then b.x, b.y = p.x, p.y end
            boss_states(b, e)
            if e:is_alive() == false then track_boss_loot(b, ctx.now) end
        end
    end
end

function M.on_entity_died(e)
    local id = e and e:get_id()
    local b = id and st.bosses[id]
    if not b and id and not st.dead[id] then
        local delay=stat(e,DROP_DELAY_STAT)
        local p=pos_of(e)
        if p and boss_candidate(e,delay) then b={id=id,x=p.x,y=p.y,delay=delay,path=tostring(e:get_path() or "")} end
    end
    if not b then return end
    local p = pos_of(e)
    if p then b.x, b.y = p.x, p.y end
    boss_states(b, e)
    track_boss_loot(b, core.get_update_time())
end

function M.on_entity_added(e)
    if not e or e:get_kind() ~= "item" then return end
    local p = pos_of(e)
    if not p then return end
    local now = core.get_update_time()
    for _, d in pairs(st.dead) do
        if dist(p, d) <= BOSS_LOOT_DISTANCE then d.last_loot = now end
    end
    for id, b in pairs(st.bosses) do
        if dist(p, b) <= BOSS_LOOT_DISTANCE then
            local be = core.object_manager.get_entity(id)
            if be and be:is_alive() == false then
                track_boss_loot(b,now)
                if st.dead[id] then st.dead[id].last_loot=now end
            end
        end
    end
end

local function scan(ctx, mc)
    local r = tonumber(mc.radius) or 0
    local list,info = core.object_manager.get_entities({ kind = "item", max_distance = r > 0 and r or nil, report=true })
    st.scan_complete=type(info)=="table" and info.complete==true and type(list)=="table"
    list=list or {}
    local found, golds = {}, {}
    for _, e in ipairs(list) do
        local id = e:get_id()
        local v = id and M.pickable(e, id, mc, in_reward_zone(e, id))
        local p = v and pos_of(e)
        if p then
            local row = { id = id, x = p.x, y = p.y, name = v.name, why = v.why, value = v.item and v.item.value, item = v.item, gold = v.gold }
            if v.gold then golds[#golds + 1] = row else found[#found + 1] = row end
        end
    end
    local shown = {}
    local seen = {}
    for _, f in ipairs(found) do
        seen[f.id] = true
        st.memory[f.id] = f
        shown[#shown + 1] = f
    end
    for _, g in ipairs(golds) do
        seen[g.id] = true
        st.gold[g.id] = g
        shown[#shown + 1] = g
    end
    st.list = shown
    for id, f in pairs(st.memory) do
        if st.scan_complete and not seen[id] and Move.dist(ctx.pos, f) < 25 then st.used[id] = true end
    end
    for id, g in pairs(st.gold) do
        if st.scan_complete and not seen[id] and Move.dist(ctx.pos, g) < 25 then st.gold_used[id] = true end
    end
end

local function restore_memory(ctx)
    if st.restored then return end
    st.restored = true
    local ok, v = pcall(core.storage.get, MEMORY_KEY)
    if not ok or type(v) ~= "table" or v.area ~= ctx.area:get_id() or os.time() - (v.at or 0) > MEMORY_MAX_S then return end
    local n = 0
    for _, f in ipairs(v.list or {}) do
        if f.id and not st.memory[f.id] then
            st.memory[f.id] = { id = f.id, x = f.x, y = f.y, name = f.name, why = f.why, value = f.value, item = { width = f.w, height = f.h } }
            n = n + 1
        end
    end
    if n > 0 then core.log("Bot: remembering " .. n .. " items left on the ground") end
end

local function save_memory(ctx)
    local list, sig = {}, {}
    for id, f in pairs(st.memory) do
        if not st.used[id] and not ctx.tasks.blacklist["loot:" .. id] then
            local it = f.item
            list[#list + 1] = { id = id, x = f.x, y = f.y, name = tostring(f.name), why = tostring(f.why), value = tonumber(f.value), w = it and it.width or 1, h = it and it.height or 1 }
            sig[#sig + 1] = tostring(id)
        end
    end
    table.sort(sig)
    local key = table.concat(sig, ",")
    if key == st.saved then return end
    st.saved = key
    pcall(core.storage.set, MEMORY_KEY, { area = ctx.area:get_id(), at = os.time(), list = list })
end

function M.add_spot(x, y)
    st.memory[SPOT_ID] = { id = SPOT_ID, x = x, y = y, name = "left behind", why = "sent there", item = { width = 1, height = 1 } }
    st.used[SPOT_ID] = nil
end

function M.propose(ctx, out)
    local mc = ctx.mcfg(M.id)
    restore_memory(ctx)
    if ctx.now - st.at >= SCAN_MS then
        st.at = ctx.now
        M.check_pending(ctx)
        scan(ctx, mc)
        save_memory(ctx)
    end
    if ctx.now - st.boss_at >= BOSS_SCAN_MS then
        st.boss_at = ctx.now
        local ok, err = pcall(scan_bosses, ctx)
        if not ok then ctx.log_once("loot bosses", "Bot: loot boss scan failed: " .. tostring(err)) end
    end
    local prio = ctx.priority("looting")
    st.full = false
    local townrun = false
    local healthy = ctx.act.pool_share(ctx.me) >= GRAB_MIN_POOL
    for id, f in pairs(st.memory) do
        if not st.used[id] and not ctx.tasks.blacklist["loot:" .. id] then
            if fits(f.item) then
                local far = Move.dist(ctx.pos, f)
                out[#out + 1] = {
                    key = "loot:" .. id, kind = "loot", label = "Loot " .. tostring(f.name) .. " (" .. tostring(f.why) .. ")" .. (far > 80 and " (remembered)" or ""), entity_id = id,
                    cell = { x = f.x, y = f.y }, value = f.value, data = f, collect = true, interrupt = far <= PICKUP_RANGE, grab = healthy and far <= GRAB_RANGE,
                    score = ctx.score(100, prio, far),
                }
            else
                st.full = true
                if not townrun and can_townrun(ctx) then
                    townrun = true
                    out[#out + 1] = {
                        key = "loot:townrun", kind = "loot_townrun", label = "Town run (can't fit loot)", repeatable = true,
                        cell = { x = ctx.pos.x, y = ctx.pos.y }, interrupt = true, data = { name = f.name },
                        score = ctx.score(100000, 1, 0),
                    }
                end
            end
        end
    end
    do
        for id, g in pairs(st.gold) do
            if not st.gold_used[id] and not ctx.tasks.blacklist["gold:" .. id] then
                local far = Move.dist(ctx.pos, g)
                out[#out + 1] = {
                    key = "gold:" .. id, kind = "loot", label = "Looting gold", entity_id = id,
                    cell = { x = g.x, y = g.y }, data = g, collect = true,
                    score = ctx.score(100, prio, far),
                }
            end
        end
    end
    for id, d in pairs(st.dead) do
        local okR, reach = pcall(core.nav.is_reachable, { x = math.floor(d.x + 0.5), y = math.floor(d.y + 0.5) }, 1)
        if not okR or reach ~= false then
            out[#out + 1] = {
                key = "bossloot:" .. id .. ":" .. math.floor(d.start), kind = "bossloot", label = "Waiting for boss loot",
                cell = { x = d.x, y = d.y }, data = d, collect = true, interrupt = true, max_fails = 100,
                score = ctx.score(1e9, 1, 0),
            }
        end
    end
end

function M.inventory_full()
    return st.full
end

local function picked_up(ctx, id)
    local item = st.pending and st.pending[id]
    if not item then return end
    st.pending[id] = nil
    st.used[id] = true
    ctx.bot.note_loot(item)
    core.log("Bot: picked up " .. (item.stack > 1 and (item.stack .. "x ") or "") .. item.name)
end

local function check_pending(ctx)
    for id, item in pairs(st.pending or {}) do
        local e = core.object_manager.get_entity(id)
        if not e or e:get_kind() ~= "item" then
            if ctx.now - item.at < 5000 then picked_up(ctx, id) else st.pending[id] = nil end
        end
    end
end

local function run_item(task, ctx)
    local e = core.object_manager.get_entity(task.entity_id)
    if not e or e:get_kind() ~= "item" then
        if not e and task.data and Move.dist(ctx.pos, task.data) > 20 then
            local res, why = Move.to(ctx, task.data, task.key .. ":back", { near = 12 })
            if res == "fail" or res == "arrived" then
                st.used[task.entity_id] = true
                core.log("Bot: cannot get back to " .. tostring(task.data.name) .. " (" .. tostring(why or "the way ends before it") .. "), leaving it")
                return "fail", why or "the way ends before it"
            end
            return "running", "walking back to " .. tostring(task.data.name)
        end
        st.used[task.entity_id] = true
        picked_up(ctx, task.entity_id)
        return "done", "picked up"
    end
    if task.data and task.data.item and not fits(task.data.item) then return "fail", "does not fit" end
    task.state.tries = task.state.tries or 0
    local res, why = ctx.act.pickup(ctx, e, task.key)
    if res == "sent" then
        local row = e:get_item()
        st.pending = st.pending or {}
        st.pending[task.entity_id] = {
            name = tostring(task.data and task.data.name), stack = row and tonumber(row.stack) or 1, at = ctx.now,
            value = Items.value(row) or 0, value_ex = Items.value_ex(row) or 0, visual_id = row and row.visual_id,
        }
        task.state.tries = task.state.tries + 1
        if task.state.tries > MAX_TRIES then
            st.used[task.entity_id] = true
            return "fail", "could not pick it up"
        end
    end
    if res == "fail" then return "fail", why end
    return "running", res
end

local function walkable(cell)
    local x, y = math.floor(cell.x + 0.5), math.floor(cell.y + 0.5)
    local ok, c = pcall(core.nav.find_walkable_cell, x, y, 10, { reachable = true })
    if ok and type(c) == "table" and c.x then return { x = c.x, y = c.y } end
    return { x = x, y = y }
end

local function run_gold(task, ctx)
    local e = core.object_manager.get_entity(task.entity_id)
    if not e or e:get_kind() ~= "item" then
        st.gold_used[task.entity_id] = true
        return "done", "collected"
    end
    local p = pos_of(e)
    if not p then
        st.gold_used[task.entity_id] = true
        return "done", "gone"
    end
    local me = ctx.pos
    local d = dist(me, p)
    local target, key
    if d > GOLD_NEAR then
        target, key = p, task.key
    elseif d > 0 then
        target = { x = me.x + (p.x - me.x) / d * GOLD_OVERSHOOT, y = me.y + (p.y - me.y) / d * GOLD_OVERSHOOT }
        key = task.key .. ":over"
    else
        target = { x = me.x + 10, y = me.y + 10 }
        key = task.key .. ":over"
    end
    if key ~= task.key then
        if not task.state.over or task.state.over_key ~= key then
            task.state.over = walkable(target)
            task.state.over_key = key
            task.state.passes = (task.state.passes or 0) + 1
        end
        target = task.state.over
    else
        task.state.over = nil
        task.state.over_key = nil
    end
    if (task.state.passes or 0) > 3 then
        task.state.tries = task.state.tries or 0
        local res, why = ctx.act.pickup(ctx, e, task.key)
        if res == "sent" then
            task.state.tries = task.state.tries + 1
            if task.state.tries > MAX_TRIES then
                st.gold_used[task.entity_id] = true
                return "fail", "could not pick up the gold"
            end
        end
        if res == "fail" then return "fail", why end
        return "running", "picking up gold (" .. tostring(res) .. ")"
    end
    local res, why = Move.to(ctx, target, key, { near = 2 })
    if res == "fail" then return "fail", why end
    if res == "arrived" and key ~= task.key then
        task.state.over = nil
        task.state.over_key = nil
    end
    return "running", "walking over the gold"
end

local PORTAL_RUNS = 4

function M.portal_run(ctx, reason)
    local map = ctx.bot.map
    if not map then return "fail", "no map" end
    if not map.resume then
        if (map.town_runs or 0) >= PORTAL_RUNS then return "fail", "left too often" end
        if stat(ctx.me, "disable_player_portals") >= 1 then return "fail", "no portals here" end
        local left = core.map.get_portals_left()
        if type(left) ~= "number" or left < 1 then return "fail", "no portal left" end
    end
    local portal = ctx.act.own_portal(ctx.me, 150)
    if portal then
        local res, why = ctx.act.interact(ctx, portal, "loot_townrun", { force = true })
        if res == "sent" and not map.resume then
            map.resume = true
            map.town_runs = (map.town_runs or 0) + 1
            ctx.event(reason .. ", going to town and coming back")
        end
        if res == "fail" then return "fail", why end
        return "running", "taking the portal (" .. tostring(res) .. ")"
    end
    local ok, why = ctx.act.open_portal(ctx.now, ctx.cfg.movement and ctx.cfg.movement.portal_key)
    return "running", ok and "opening a portal" or ("opening a portal (" .. tostring(why) .. ")")
end

local function run_townrun(task, ctx)
    if not can_townrun(ctx) then return "fail", "town run not possible" end
    return M.portal_run(ctx, "loot does not fit (" .. tostring(task.data and task.data.name) .. ")")
end

local function nearest_mob(ctx)
    local best, bd = nil, CLEAR_AROUND_RANGE
    for _, r in ipairs(require("snapshot").threats({ range = CLEAR_AROUND_RANGE, limit = 20 }) or {}) do
        if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and r.x and r.y
            and not (r.id and ctx.bot.is_ignored(r.id)) then
            local d = dist(ctx.pos, r)
            if d <= bd then
                local okR, reach = pcall(core.nav.is_reachable, { x = math.floor(r.x + 0.5), y = math.floor(r.y + 0.5) }, 0)
                if not okR or reach ~= false then best, bd = r, d end
            end
        end
    end
    return best
end

local function pick_near_boss(d, ctx)
    local best, bd = nil, math.huge
    for _, t in ipairs(ctx.tasks.proposals or {}) do
        if t.module == M and (t.kind == "loot") and t.cell and dist(t.cell, d) <= BOSS_QUERY_RANGE
            and not ctx.tasks.blacklist[t.key] and not ctx.tasks.done[t.key] then
            local dd = dist(ctx.pos, t.cell)
            if dd < bd then best, bd = t, dd end
        end
    end
    return best
end

local function run_bossloot(task, ctx)
    local d = task.data
    if not d or st.dead[d.id] ~= d then return "done", "no longer waiting" end
    local now = ctx.now
    local okR, reach = pcall(core.nav.is_reachable, { x = math.floor(d.x + 0.5), y = math.floor(d.y + 0.5) }, 1)
    if okR and reach == false then st.dead[d.id]=nil;return "fail", "boss location is no longer reachable" end
    if not d.reached and dist(ctx.pos,d)>BOSS_REACHED_AT then
        local res,why=Move.to(ctx,d,task.key,{near=20})
        if res=="fail" then st.dead[d.id]=nil;return "fail",why end
        return "running","returning to the boss loot"
    end
    d.reached=true
    local clear,note,timeout=ctx.act.clear_area(ctx,d,task.key)
    if not clear then
        d.safe_at=nil
        if timeout then st.dead[d.id]=nil;return "fail",note end
        return "running",note
    end
    d.safe_at=d.safe_at or now
    ctx.bot.encounter_pause(now,350)
    local sub = task.state.sub
    if sub and (ctx.tasks.done[sub.key] or ctx.tasks.blacklist[sub.key]) then sub = nil end
    if not sub then
        local t = pick_near_boss(d, ctx)
        if t then
            sub = { key = t.key, kind = t.kind, label = t.label, entity_id = t.entity_id, data = t.data, value = t.value, module = M, state = {} }
            task.state.sub = sub
        end
    end
    if sub then
        local okS, status, note = pcall(M.run, sub, ctx)
        if not okS then status, note = "fail", tostring(status) end
        if status == "done" or status == "fail" then
            ctx.tasks.finish(sub, status, note)
            task.state.sub = nil
        end
        return "running", "looting near the boss: " .. tostring(sub.label) .. (note and (" (" .. tostring(note) .. ")") or "")
    end
    -- Only end after loot has been drained and the spawn/quiet window elapsed.
    local quiet=now-d.safe_at>=BOSS_LAST_LOOT_MS and (not d.last_loot or now-d.last_loot>=BOSS_LAST_LOOT_MS)
    if quiet and now>=d.start+d.limit and now-st.at<=SCAN_MS+100 and st.scan_complete then
        if st.full then
            core.log("Bot: boss loot check ended; inventory full, some items may remain")
            st.dead[d.id]=nil
            return "done","inventory full; normal loot town-run rules apply"
        end
        st.dead[d.id]=nil
        core.log("Bot: boss loot checked and eligible nearby loot collected")
        return "done","boss loot checked"
    end
    if not st.scan_complete and now>math.max(d.start+d.limit,d.safe_at)+5000 then
        st.dead[d.id]=nil;return "fail","boss loot scan stayed incomplete"
    end
    local left=string.format("%.1fs",math.max(0,math.max(d.start+d.limit,d.safe_at+BOSS_LAST_LOOT_MS)-now)/1000)
    local res, why = Move.to(ctx, d, task.key, { near = 3 })
    if res == "fail" then st.dead[d.id]=nil;return "fail", why end
    if res == "arrived" then return "running", "waiting for boss loot (limit " .. left .. ")" end
    return "running", "going to the boss location (limit " .. left .. ")"
end

M.check_pending = check_pending

function M.run(task, ctx)
    if task.kind == "bossloot" then return run_bossloot(task, ctx) end
    if task.kind == "loot_townrun" then return run_townrun(task, ctx) end
    if task.data and task.data.gold then return run_gold(task, ctx) end
    return run_item(task, ctx)
end

return M
