local Move = require("bot.move")
local Tasks = require("bot.tasks")
local Accept = require("bot.accept")
local Leveling = require("bot.leveling")
local Store = require("bot.store")
local ACTS = { require("bot.story.act1"), require("bot.story.act2"), require("bot.story.act3"), require("bot.story.act4"), require("bot.story.act5"), require("bot.story.act6") }

local M = {
    id = "story",
    name = "Story",
    icon = "book-open",
    scope = "map",
    text = "Plays the campaign: quests, bosses, rewards and the way between the areas.",
    defaults = {
        enabled = true, charm = "ruby", deaths = 10, empty_bag = true, refill = true, fight_distance = 0,
        varric = true, campsite = true, beira = true, devourer = true, areagne = true, brambleghast = true, ervig = true, ritual = true,
        dryadic = true, crowbell = true, lute = true, tools = true, gallows = true, candlemass = true,
        ring = "ruby", warcache = true, bellchest = true, balbala = true, kabala = true, offering = true, bones = true, hollow = true,
        letter = true, twins = true, vases = true, sisters = true,
        rootdredge = true, orok = true, silverfist = true, venom = true, blackjaw = true, ignagduk = true, mektul = true, sacrifice = true,
        draught = "stone", bog_charm = "thawing",
        doomed = true, blindbeast = true, runeseeker = true, mists = true, medicine = true, ancestors = true, tribes = true, justice = true, prisoner = true, goldbells = true,
        ursea = true, waterwheel = true, veronica = true, blighted = true, den = true, doctrine = true, bells = true,
        kaladi = true, ivory = true, watcher = true, akoya = true,
        lesson = "kaom", blessing = "life", tawhoa = "resistance", tasalio = "resistance", ngamahu = "resistance",
    },
    priorities = { { key = "story", label = "Story", default = 1.0 } },
}

for k, v in pairs(Leveling.DEFAULTS) do
    M.defaults[k] = v
end

local WAYPOINT = "Metadata/MiscellaneousObjects/Waypoint"
local GEMS = { "Metadata/Items/Gems/SkillGemUncut", "Metadata/Items/Gems/SupportGemUncut", "Metadata/Items/Gems/ReservationGemUncut" }
local WEAPONS = {}
for _, class in ipairs({
    "Flail", "Two Hand Mace", "Two Hand Axe", "Two Hand Sword", "Staff", "Bow", "One Hand Sword", "One Hand Mace", "One Hand Axe",
    "Wand", "Dagger", "Claw", "Sceptre", "Warstaff", "Spear", "Crossbow",
}) do WEAPONS[class] = true end

local NO_PORTALS = "G1_1"
local WEAPON_ITEMS = { "Metadata/Items/Weapons/" }
local QUEST_MS = 500
local STEP_MS = 400
local SEEN_MS = 300
local NEAR_WAYPOINT = 120
local PORTAL_TRIES_MS = 20000
local PORTAL_PAUSE_MS = 120000
local TUTORIALS_DONE = 18
local BASE, TILE_BASE, WAY_BASE, GUARD_BASE, NOW = 300, 300, 250, 30, 1e6
local DIALOG_IDLE_MS = 1500
local USE_MS = 800
local TOWN_FREE_CELLS = 12
local BAG_CHECK_MS = 2000
local ROOM_W, ROOM_H = 2, 3
local MAX_BAG_RUNS = 4
local POCKET_CELLS, POCKET_JUMP, POCKET_STEP_MS, POCKET_REST_MS = 250, 60, 2000, 120000
local POCKET_LEAVE_MS, POCKET_RETRY_MS = 20000, 15000
local DULL_CELLS, DULL_MS = 90, 75000
local LEFT_CELLS, LEAVE_MS, LEAVE_TRIES = 80, 5000, 3
local GIFT_PRICE_MS = 15000
local GIFT_MS = 2000
local GIFT_TRIES = 5
local RESET_EXPLORE_MS = 20000
local HOLD_MS = 3000
local TILE_FAILS = 2
local TILE_PAUSE_MS = 60000
local SIDE_CELLS = 8
local SIDE_RANGE = 60
local MAP_CLOSE_MS = 2500
local REWARD_TRIES = 6
local STAIRS_NEAR = 10
local STAIRS_MS = 20000
local STAIRS_BASE = 900
local REWARD_PAUSE_MS = 4000
local ACT_MS = 1000
local PENDING_MS = 1000
local PENDING_LOST_MS = 30000
local CARAVAN_MS = 500
local TABLE_SENDS = 3
local MAP_OPEN_MS = 4000
local STALL_MS = 20000
local PIN_WAIT_MS = 1500
local MAP_READY_MS = 2500
local DETOUR_MS = 20000
local PINS_SQL = "select s.unk_48 as marker, s.unk_98 as place, (select max(_row) from gd_MapPins where Act = 2) as last from gd_CaravanStops s join gd_WorldAreas w on w._row = s.Area where w.Id = ?"
local UNDERWAY_MS = 60000
local SHELTER_HOLD_MS = 400
local SHELTER_NEAR = 4
local SHELTER_LEASH = 10
local SHELTER_FIGHT = 16
local SHELTER_ROLL = 18
local AROUND_CELLS = 150
local AROUND_MS = 30000
local EXIT_SEEN_CELLS = 12
local CROSSING_SEEN_CELLS = 35
local EXIT_EMPTY_MS = 1500
local SHUT_MS = 3000
local CLOSED_MS = 60000
local MAX_CLICKS = 12
local CLICK_REST_MS = 60000
local TOPIC_TRIES = 2
local SWITCH_REST_MS = 15000
local WATER_REST_MS = 60000
local DOOR_REST_MS = 15000
local BARRIER_REST_MS = 30000
local HUNT_CELLS = 120
local TRIAL_CELLS = 80
local ROOM_REST_MS = 60000
local ICON_REST_MS = 600000
local PLACE_REST_MS = 900000
local PAD_CELLS, PLACE_CELLS = 40, 500
local FRONT_MS, FRONT_STEP, GATE_MS = 20000, 12, 2000
local LADDER_MS, LADDER_REST_MS, LADDER_FAIL_MS = 9000, 600000, 60000
local WAIT_NEAR = 10
local MARKER_MS = 2000
local FOOT_MS = 1000
local DROP_NEAR = 20
local HOP_GAIN, HOP_NEAR, HOP_ENTITY, HOP_DONE = 250, 90, 15, 40
local HOP_READ_MS, HOP_TRY_MS, HOP_PAUSE_MS, HOP_GIVE_UP_MS = 2000, 25000, 15000, 300000
local STATUE_CELLS = 18
local PASSED_CELLS = 10
local ARENA_CELLS = 200
local STRIKE_CELLS = 14
local STRIKE_MS = 300
local STRIKE_NEAR = 9
local STRIKING_MS = 1500
local BARRIER_CELLS = 60
local MOVE_NEAR = 3

local quests, flags = {}, {}
local kept = { quests = {}, flags = {} }
local act_now = { at = -math.huge, index = 1 }
local pending = { at = -math.huge, rows = {}, lost = {} }
local caravan_seen = { at = -math.huge }
local closed = {}
local step_cache = { at = -math.huge, index = nil }
local unknown = {}

local function fresh()
    return { clicks = {}, dropped = {}, said = {}, table_sends = 0, stairs = {}, reward_again = -math.huge, visited = {}, paused = {}, exits = {}, shut = {}, rest = {}, altars = {}, explore = false, dialog_since = nil, no_portal_until = -math.huge, portal_since = nil, note = nil, reset_at = -math.huge, rewards = 0 }
end

local st = fresh()
local seen_cache = { at = -math.huge, by = {} }
local travel = { panel_until = -math.huge, sent_at = -math.huge }
local bot = nil

local function log_unknown(what)
    if unknown[what] then return end
    unknown[what] = true
    core.log_warning("Bot: story: " .. what)
end

local S = {}

function S.quest(name)
    local now = core.get_update_time()
    local q = quests[name]
    if q and now - q.at < QUEST_MS then return q.order end
    local r, why = core.quests.get_state(name)
    if r == nil and why ~= nil then
        if not tostring(why):find("loading", 1, true) then log_unknown("quest " .. name .. " not readable: " .. tostring(why)) end
        return kept.quests[name]
    end
    quests[name] = { at = now, order = r and r.order or nil }
    kept.quests[name] = quests[name].order
    return quests[name].order
end

function S.flag(name)
    local now = core.get_update_time()
    local f = flags[name]
    if f and (f.set or now - f.at < QUEST_MS) then return f.set end
    local v, why = core.quests.is_flag_set(name)
    if v == nil then
        if not tostring(why):find("loading", 1, true) then log_unknown("flag " .. name .. " not readable: " .. tostring(why)) end
        return kept.flags[name] == true
    end
    flags[name] = { at = now, set = v == true }
    kept.flags[name] = v == true
    return v == true
end

function S.pending(offer)
    local now = core.get_update_time()
    if now - pending.at >= PENDING_MS then
        pending.at = now
        pending.rows = core.quests.get_pending_rewards() or pending.rows
    end
    if pending.lost[offer] then return nil end
    for _, r in ipairs(pending.rows) do
        if r.offer == offer then return r end
    end
    return nil
end

local function act()
    local now = core.get_update_time()
    if now - act_now.at >= ACT_MS then
        act_now.at = now
        for i = #ACTS, 2, -1 do
            local seen = core.quests.is_flag_set("Visited-" .. ACTS[i].start)
            if seen == nil then break end
            if seen or i == 2 then
                act_now.index = seen and i or 1
                break
            end
        end
    end
    return ACTS[act_now.index]
end

local function does_of(step)
    if type(step.does) == "function" then return step.does(S) end
    return step.does or {}
end

function M.act()
    return act()
end

local function closed_way(area)
    if next(closed) == nil or area == act().town then return false end
    local way = M.path(act().town, area)
    local at = way and closed[way[2]]
    return at ~= nil and core.get_update_time() - at < CLOSED_MS
end

function M.open(step)
    if step.option and S.cfg[step.option] == false then return false, "off" end
    if step.unless and step.unless(S) then return false, "done" end
    if step.flag and S.flag(step.flag) then return false, "done" end
    if step.quest then
        local order = S.quest(step.quest)
        if order == nil then
            if step.started then return false, "later" end
        elseif order < step.min then
            return false, "done"
        end
    end
    if step.when and not step.when(S) then return false, "done" end
    if step.later and step.later(S) then return false, "later" end
    if closed_way(step.area) then return false, "later" end
    return true
end

function M.current(now)
    if not S.cfg then return nil end
    if now - step_cache.at >= STEP_MS or step_cache.act ~= act() then
        step_cache.at, step_cache.index, step_cache.act = now, nil, act()
        for i, step in ipairs(act().steps) do
            if M.open(step) then
                step_cache.index = i
                break
            end
        end
    end
    local i = step_cache.index
    return i and act().steps[i] or nil, i
end

function M.refresh(cfg)
    S.cfg = cfg
end

function M.progress(now)
    local step, index = M.current(now)
    local steps = act().steps
    if not step then return #steps, #steps end
    local done, total = 0, 0
    for i, s in ipairs(steps) do
        if not (s.option and S.cfg[s.option] == false) then
            total += 1
            if i < index then done += 1 end
        end
    end
    return done, total, step
end

function M.on_area()
    st = fresh()
    step_cache.at = -math.huge
    quests, flags = {}, {}
    seen_cache = { at = -math.huge, by = {} }
    Move.forget_regions()
end

function M.selecting()
    return core.get_update_time() < travel.panel_until
end

function M.explores()
    return st.explore == true
end

function M.allows_ritual()
    local step = M.current(core.get_update_time())
    return step ~= nil and step.ritual == true
end

local function area_name(id)
    local ok, row = pcall(core.data.get, "WorldAreas:" .. id)
    return ok and type(row) == "table" and row.Name or id
end

local function plain(path)
    return (tostring(path or ""):gsub("@.*$", ""))
end

local function listed(key, filter)
    local now = core.get_update_time()
    if now - seen_cache.at >= SEEN_MS then seen_cache = { at = now, by = {} } end
    if not seen_cache.by[key] then seen_cache.by[key] = core.object_manager.get_entities(filter) or {} end
    return seen_cache.by[key]
end

local function objects(path)
    local out, wanted = {}, path:lower()
    for _, e in ipairs(listed("path:" .. path, { path_contains = path })) do
        if plain(e:get_path()):lower() == wanted then out[#out + 1] = e end
    end
    return out
end

local function by_model(ao)
    return listed("ao:" .. ao, { ao_path = ao })
end

local function spot(p, range)
    return Move.spot(p.x, p.y, range or 20)
end

local function add(ctx, out, t)
    t.key = "story:" .. t.key
    t.repeatable = true
    t.retry_path = true
    t.collect = true
    t.score = t.score or ctx.score(t.base or BASE, ctx.priority("story"), 0)
    out[#out + 1] = t
    return true
end

local function add_goto(ctx, out, key, label, p, base, near)
    return add(ctx, out, { key = key, kind = "goto", label = label, cell = { x = p.x, y = p.y }, base = base, data = { near = near or 6 } })
end

local function add_use(ctx, out, e, label)
    local p = ctx.act.position(e)
    if not p then return false end
    local cell, side = spot(p), nil
    if not cell or Move.dist(cell, p) > SIDE_CELLS then
        side = spot(p, SIDE_RANGE)
        if not side and Move.dist(ctx.pos, p) > SIDE_RANGE then return false end
        cell = side or p
    end
    local npc = e:get_kind() == "npc"
    return add(ctx, out, {
        key = (npc and "talk:" or "click:") .. e:get_id(), kind = npc and "talk" or "click", label = label, entity_id = e:get_id(),
        cell = { x = cell.x, y = cell.y }, data = { side = side and { x = side.x, y = side.y } or nil },
    })
end

local function free_item(row, wanted)
    if type(wanted) == "string" then return row.id == wanted end
    for _, prefix in ipairs(wanted) do
        if tostring(row.id):sub(1, #prefix) == prefix then return true end
    end
    return false
end

local DO = {}
M.does = DO

local function loot(ctx, out, wanted, step)
    local found = false
    for _, e in ipairs(listed("items", { kind = "item" })) do
        local row = e:get_item()
        local p = row and free_item(row, wanted) and ctx.act.position(e)
        if p and type(wanted) == "string" then st.dropped[wanted] = { x = p.x, y = p.y, name = tostring(row.name) } end
        if p then found = add(ctx, out, { key = "item:" .. e:get_id(), kind = "item", label = "Take " .. tostring(row.name), entity_id = e:get_id(), cell = spot(p) or p, base = BASE * 2 }) end
    end
    local seen = not found and type(wanted) == "string" and st.dropped[wanted]
    if seen then
        local cell = spot(seen)
        if cell and Move.dist(ctx.pos, cell) > DROP_NEAR then return add_goto(ctx, out, "dropped:" .. wanted, "Go back to " .. seen.name, cell, BASE * 2) end
        if cell then st.dropped[wanted] = nil end
    end
    return found
end

function DO.gems(ctx, out) return loot(ctx, out, GEMS) end
function DO.loot(ctx, out, d) return loot(ctx, out, d[2]) end

function DO.weapon(ctx, out)
    if #(core.inventory.get_items("Weapon1") or {}) > 0 then return false end
    for _, row in ipairs(core.inventory.get_items("main") or {}) do
        if WEAPONS[row.class] then return false end
    end
    return loot(ctx, out, WEAPON_ITEMS)
end

local function state_of(e)
    local sm = e:get_state_machine()
    return type(sm) == "table" and sm or {}
end

local function by_foot(ctx, cell)
    local f = st.foot
    if not f or ctx.now - f.at > FOOT_MS or Move.dist(f, cell) > 15 then
        f = { at = ctx.now, x = cell.x, y = cell.y, ok = core.nav.is_reachable({ x = math.floor(cell.x), y = math.floor(cell.y) }, 20) == true }
        st.foot = f
    end
    return f.ok
end

function DO.fight(ctx, out, d, step)
    local found = false
    for _, e in ipairs(by_model(d[2])) do
        if e:get_kind() == "monster" and e:is_alive() ~= false and e:is_hostile() ~= false and not bot.is_ignored(e:get_id()) and not (d.gone and state_of(e)[d.gone] == 1) then
            local p = ctx.act.position(e)
            local cell = p and spot(p, d.reach or 80)
            if cell and not (d.foot and not by_foot(ctx, cell)) then
                found = add(ctx, out, { key = "fight:" .. e:get_id(), kind = "fight", label = "Fight " .. tostring(e:get_name() or step.name), entity_id = e:get_id(), cell = { x = cell.x, y = cell.y }, boss = true })
            end
        end
    end
    return found
end

local function clicked_enough(ctx, e)
    local c = st.clicks[e:get_id()]
    if not c or c.n < MAX_CLICKS then return false end
    if ctx.now - c.at < CLICK_REST_MS then return true end
    st.clicks[e:get_id()] = nil
    return false
end

local function waited(ctx, e, cell, ms)
    st.waits = st.waits or {}
    local id = e:get_id()
    if not st.waits[id] and Move.dist(ctx.pos, cell) <= WAIT_NEAR then st.waits[id] = ctx.now end
    if not st.waits[id] or ctx.now - st.waits[id] < ms then return false end
    ctx.log_once("story wait " .. id, string.format("Bot: story: %s at %.0f,%.0f cannot be spoken to, looking elsewhere", plain(e:get_path()), cell.x, cell.y))
    return true
end

function DO.click(ctx, out, d, step)
    local found = false
    for _, e in ipairs(objects(d[2])) do
        if clicked_enough(ctx, e) then
            ctx.log_once("story click " .. d[2], "Bot: story: " .. d[2] .. " does not react, trying something else")
        elseif e:is_targetable() == true then
            found = add_use(ctx, out, e, step.name) or found
        elseif d[1] ~= "wake" and d[3] and not d.skip then
            local p = ctx.act.position(e)
            local cell = p and spot(p, 30)
            if cell and not (d.wait and waited(ctx, e, cell, d.wait)) then found = add_goto(ctx, out, "wait:" .. e:get_id(), step.name, cell, BASE) end
        end
    end
    return found
end

DO.talk = DO.click

function DO.person(ctx, out, d, step)
    for _, e in ipairs(listed("npcs", { kind = "npc" })) do
        local npc = e:is_targetable() == true and not clicked_enough(ctx, e) and e:get_npc()
        if npc and npc.name == d[2] and add_use(ctx, out, e, step.name) then return true end
    end
    return false
end

function DO.pending(ctx, out, d, step)
    local seen = false
    for _, r in ipairs(pending.rows) do
        if r.offer == d[2] and not pending.lost[d[2]] and DO.click(ctx, out, { "click", r.npc, true }, step) then return true end
        seen = seen or r.offer == d[2]
    end
    if not seen then return false end
    st.pending_since = st.pending_since or ctx.now
    if ctx.now - st.pending_since > PENDING_LOST_MS then
        pending.lost[d[2]] = true
        core.log("Bot: story: nobody here gives the reward " .. d[2] .. ", going on")
    end
    return false
end

local function goto_entity(ctx, out, e, key, label, near)
    local p = ctx.act.position(e)
    local cell = p and spot(p, 60)
    return cell ~= nil and add_goto(ctx, out, key .. ":" .. e:get_id(), label, cell, BASE, near)
end

local function animation_of(e)
    local a = e:get_animation()
    return type(a) == "table" and a.name or nil
end

function DO.stay(ctx, out, d, step)
    for _, e in ipairs(by_model(d[2])) do
        local p = ctx.act.position(e)
        if p and Move.dist(ctx.pos, p) > d[3] then return goto_entity(ctx, out, e, "stay", "Staying with " .. tostring(e:get_name() or "them"), d[3] * 0.4) end
    end
    return false
end

function DO.gate(ctx, out, d, step)
    for _, gate in ipairs(by_model(d[2])) do
        local b, p = gate:get_blockage(), ctx.act.position(gate)
        if p and b and b.enabled then
            local best, bd = nil, math.huge
            for _, e in ipairs(by_model(d[3])) do
                local q = ctx.act.position(e)
                local dist = q and Move.dist(q, p) or math.huge
                if dist < bd then best, bd = e, dist end
            end
            if best and goto_entity(ctx, out, best, "gate", "Holding the gate", 12) then return true end
        end
    end
    return false
end

function DO.ballista(ctx, out, d, step)
    for _, boss in ipairs(by_model(d[3])) do
        if boss:is_alive() ~= false and state_of(boss).kneeling == 1 then
            local best, bd = nil, math.huge
            for _, e in ipairs(objects(d[2])) do
                local p = ctx.act.position(e)
                local dist = p and e:is_targetable() == true and Move.dist(ctx.pos, p) or math.huge
                if dist < bd then best, bd = e, dist end
            end
            if not best or not add_use(ctx, out, best, "Fire the ballista") then return false end
            out[#out].score, out[#out].interrupt = NOW, true
            return true
        end
    end
    return false
end

function DO.playing(ctx, out, d, step)
    for _, e in ipairs(by_model(d[2])) do
        if animation_of(e) == d[3] then return goto_entity(ctx, out, e, "watch", step.name, 30) end
    end
    return false
end

local function boss_move(ctx)
    local find = act().moves and act().moves[ctx.area:get_id()]
    if not find then return false end
    local cell, note = find({
        model = by_model, objects = objects, position = ctx.act.position, dist = Move.dist,
        first = function(path)
            local e = objects(path)[1]
            return e and ctx.act.position(e)
        end,
        reachable = function(p) return spot(p) ~= nil end,
    })
    if not cell then return false end
    ctx.bot.hold_combat_until = ctx.now + SHELTER_HOLD_MS
    local dist = Move.dist(ctx.pos, cell)
    if dist > MOVE_NEAR and not (dist > SHELTER_ROLL and Move.roll(ctx, cell, 900, true)) and ctx.act.every("story_shelter", 150, ctx.now) then Move.urgent(ctx, cell) end
    return true, note
end

function M.shelter(ctx)
    local moving, how = boss_move(ctx)
    if moving then return true, how end
    local storm = act().storm
    if not storm or storm.area ~= ctx.area:get_id() then return false end
    local helper = nil
    for _, e in ipairs(by_model(storm.helper)) do
        if e:is_alive() ~= false then helper = e end
    end
    local p = helper and ctx.act.position(helper)
    if not p then return false end
    if state_of(helper)[storm.state] ~= 1 and #by_model(storm.effect) == 0 and ctx.me:has_buff(storm.buff) ~= true then
        st.sheltered = nil
        return false
    end
    if not st.sheltered then
        st.sheltered = "outside"
        core.log(string.format("Bot: story: sandstorm, going into the shield at %d,%d, %.0f cells away", p.x, p.y, Move.dist(ctx.pos, p)))
        core.combat.stop_action()
    end
    ctx.bot.shelter = { x = p.x, y = p.y, r = SHELTER_FIGHT, till = ctx.now + SHELTER_HOLD_MS }
    local dist = Move.dist(ctx.pos, p)
    if dist <= SHELTER_NEAR then st.sheltered = "inside" end
    if st.sheltered == "inside" and dist <= SHELTER_LEASH then
        ctx.bot.hold_combat_until = nil
        if dist > SHELTER_NEAR and not ctx.pilot.target_id() and not ctx.pilot.casting() and ctx.act.every("story_shelter", 400, ctx.now) then Move.urgent(ctx, p) end
        return true, ctx.pilot.target_id() and "fighting in the shield" or "waiting in the shield"
    end
    if st.sheltered == "inside" then
        st.sheltered = "outside"
        core.combat.stop_action()
    end
    ctx.bot.hold_combat_until = ctx.now + SHELTER_HOLD_MS
    if not (dist > SHELTER_ROLL and Move.roll(ctx, p, 900, true)) and ctx.act.every("story_shelter", 150, ctx.now) then Move.urgent(ctx, p) end
    return true, "going into the shield"
end

function DO.release(ctx, out, d, step)
    for _, e in ipairs(by_model(d[2])) do
        if animation_of(e) == d[3] then
            for _, helper in ipairs(by_model(d[4])) do
                if helper:is_targetable() == true then return add_use(ctx, out, helper, step.name) end
            end
        end
    end
    return false
end

local function caravan_state(now)
    if now - caravan_seen.at >= CARAVAN_MS then
        local s, why = core.caravan.get_state()
        caravan_seen = { at = now, state = s, why = why }
    end
    return caravan_seen.state, caravan_seen.why
end

local function at_stop(now, to)
    local s = caravan_state(now)
    return s ~= nil and s.current_stop ~= nil and s.current_stop.area_id == to
end

local function wait_for_caravan(ctx, out)
    if core.game_ui.is_open("world_map") == true and ctx.now - travel.sent_at > MAP_OPEN_MS then ctx.act.close_panels(ctx.now) end
    return add(ctx, out, { key = "caravan wait", kind = "goto", label = "Waiting for the caravan", cell = { x = ctx.pos.x, y = ctx.pos.y }, base = WAY_BASE, data = { near = 200 } })
end

local function underway(ctx, to, how)
    travel.sent_at, travel.sent_to, st.pins, st.table_sends = ctx.now, to, nil, 0
    core.log("Bot: story: the caravan goes to " .. to .. " (" .. how .. ")")
    return "done", "the caravan is on its way"
end

local function send_caravan(ctx, out, to, again)
    local s, why = caravan_state(ctx.now)
    if not s then
        ctx.log_once("story caravan", "Bot: story: caravan not readable: " .. tostring(why))
        return false
    end
    if not again and (at_stop(ctx.now, to) or travel.sent_to == to and ctx.now - travel.sent_at < UNDERWAY_MS) then return wait_for_caravan(ctx, out) end
    if travel.sent_to ~= to and ctx.now - travel.sent_at < DETOUR_MS then return wait_for_caravan(ctx, out) end
    for _, row in ipairs(s.stops or {}) do
        if row.area_id == to and row.can_travel == false and not again then
            if st.pins and st.pins.clicked == to then
                underway(ctx, to, "clicked, map closed")
                return wait_for_caravan(ctx, out)
            end
            ctx.log_once("story stop " .. to, "Bot: story: the caravan cannot go to " .. area_name(to) .. " yet")
            closed[to] = ctx.now
            return false
        end
    end
    for _, e in ipairs(objects(act().map_table)) do
        local p = ctx.act.position(e)
        local cell = p and (spot(p) or p)
        if cell then
            return add(ctx, out, { key = "caravan:" .. to, kind = "caravan", label = "Send the caravan to " .. area_name(to), entity_id = e:get_id(), cell = { x = cell.x, y = cell.y }, data = { to = to } })
        end
    end
    return false
end

function DO.caravan(ctx, out, d, step)
    return send_caravan(ctx, out, d[2])
end

function DO.wake(ctx, out, d, step)
    local immune = false
    for _, e in ipairs(by_model(d[3])) do
        if e:is_alive() ~= false and e:cannot_be_damaged() == true then immune = true end
    end
    return immune and DO.click(ctx, out, d, { name = "Wake the boss" })
end

local function next_stairs(ctx)
    if not st.stair_rows then
        local rows = ctx.area:get_exits()
        if type(rows) ~= "table" then return nil end
        st.stair_rows = rows
        local known = {}
        for _, r in ipairs(rows) do
            if not r.area then known[#known + 1] = r.x .. "," .. r.y .. (spot(r) and " reachable" or "") .. (r.arena and " arena" or "") .. (r.disabled and " closed" or "") end
        end
        core.log("Bot: story: stairs here: " .. table.concat(known, " | "))
    end
    local best, bd, key = nil, math.huge, nil
    for _, r in ipairs(st.stair_rows) do
        local id = "stairs " .. r.x .. "," .. r.y
        if not r.area and r.disabled ~= true and not st.visited[id] and not bot.by_id.transitions.taken(r) then
            local cell = spot(r)
            local dist = cell and Move.dist(ctx.pos, cell) or math.huge
            if dist < bd then best, bd, key = cell, dist, id end
        end
    end
    return best, key
end

function DO.stairs(ctx, out, d, step)
    local best, bd = nil, math.huge
    for _, e in ipairs(listed("transitions", { kind = "transition" })) do
        local id, p = e:get_id(), ctx.act.position(e)
        if p and e:is_targetable() == true and bot.by_id.transitions.unused(e, ctx.area:get_id()) and spot(p) then
            local dist = Move.dist(ctx.pos, p)
            if dist < STAIRS_NEAR then st.stairs[id] = st.stairs[id] or ctx.now end
            if dist < bd and (not st.stairs[id] or ctx.now - st.stairs[id] < STAIRS_MS) then best, bd = e, dist end
        end
    end
    if best then
        if not add_use(ctx, out, best, "Take the stairs") then return false end
        out[#out].score = ctx.score(STAIRS_BASE, ctx.priority("story"), 0)
        return true
    end
    local cell, key = next_stairs(ctx)
    if not cell then return false end
    add_goto(ctx, out, key, "Go to the stairs", cell, STAIRS_BASE, 4)
    out[#out].data.tile = key
    return true
end

function DO.follow(ctx, out, d, step)
    for _, e in ipairs(by_model(d[2])) do
        local p = ctx.act.position(e)
        local cell = p and spot(p, 30)
        if cell then return add_goto(ctx, out, "follow:" .. e:get_id(), step.name, cell, BASE, 12) end
    end
    return false
end

local function go_once(ctx, out, id, label, cell, near, rest)
    add_goto(ctx, out, id, label, cell, BASE, near)
    out[#out].data.rest = { id = id, ms = rest }
    return true
end

local function rested(ctx, id)
    return ctx.now >= (st.rest[id] or 0)
end

function DO.cores(ctx, out, d, step)
    local held = false
    for _, row in ipairs(core.inventory.get_items("main") or {}) do held = held or table.find(d[2], row.id) ~= nil end
    if held then
        for _, path in ipairs(d[3]) do
            if DO.click(ctx, out, { "click", path }, step) then return true end
        end
    end
    for _, id in ipairs(d[2]) do
        if loot(ctx, out, id, step) then return true end
    end
    return DO.icon(ctx, out, { "icon", "QuestItem" }, step)
end

function DO.barrier(ctx, out, d, step)
    for _, e in ipairs(objects(d[2])) do
        local id, b, p = "barrier:" .. e:get_id(), e:get_blockage(), ctx.act.position(e)
        local cell = p and (state_of(e).active == 1 or b and b.enabled) and rested(ctx, id) and spot(p, 30)
        if cell then return go_once(ctx, out, id, "Go to the spirit barrier", cell, 12, BARRIER_REST_MS) end
    end
    return false
end

function DO.marker(ctx, out, d, step)
    if not st.markers or ctx.now - st.markers.at > MARKER_MS then
        st.markers = { at = ctx.now, rows = core.quests.get_markers() or {} }
        local notes = {}
        for _, m in ipairs(st.markers.rows) do notes[#notes + 1] = string.format("%s %s %.0f,%.0f", tostring(m.kind), tostring(m.icon or m.source), m.x, m.y) end
        ctx.log_once("story markers", "Bot: story: quest markers here: " .. (#notes > 0 and table.concat(notes, " | ") or "none"))
    end
    local best, bd, key = nil, math.huge, nil
    for _, m in ipairs(st.markers.rows) do
        local id = "marker:" .. m.x .. "," .. m.y
        local cell = not m.hidden and rested(ctx, id) and spot(m, 30)
        local dist = cell and Move.dist(ctx.pos, cell) or math.huge
        if dist <= WAIT_NEAR and #st.markers.rows > 1 then st.rest[id] = ctx.now + (d.lost and ICON_REST_MS or ROOM_REST_MS) end
        if dist > WAIT_NEAR and dist < bd then best, bd, key = cell, dist, id end
    end
    return best ~= nil and go_once(ctx, out, key, step.name, best, 6, ROOM_REST_MS)
end

local function room_object(ctx, name)
    st.rooms = st.rooms or {}
    local r = st.rooms[name]
    if r == nil then
        local rows = ctx.area:get_room_objects({ contains = name, limit = 1 })
        if type(rows) ~= "table" then return nil end
        r = rows[1] and { x = rows[1].x, y = rows[1].y } or false
        st.rooms[name] = r
    end
    return r or nil
end

function DO.seam(ctx, out, d, step)
    local r = room_object(ctx, d[2])
    if r then Move.bridge_seam(ctx, r) end
    return false
end

function DO.pads(ctx, out, d, step)
    local here = Move.region(ctx.pos)
    if not here then return false end
    for _, pad in ipairs(d[2]) do
        local near = core.nav.find_walkable_cell(pad.x, pad.y, PAD_CELLS)
        if near and Move.region(near) == here then
            for _, kind in ipairs({ "portal", "transition" }) do
                for _, e in ipairs(listed("pads:" .. kind, { kind = kind })) do
                    local p = ctx.act.position(e)
                    if p and Move.dist(p, pad) <= PAD_CELLS and e:is_targetable() == true and add_use(ctx, out, e, step.name) then return true end
                end
            end
            return add_goto(ctx, out, "pad:" .. pad.x .. "," .. pad.y, step.name, { x = near.x, y = near.y }, BASE)
        end
    end
    return false
end

function DO.place(ctx, out, d, step)
    local cell = Move.dist(ctx.pos, d[2]) < PLACE_CELLS and spot(d[2], 15)
    if not cell then return false end
    return add_goto(ctx, out, "place:" .. d[2].x .. "," .. d[2].y, step.name, cell, BASE)
end

local LADDER = "Metadata/MiscellaneousObjects/Ladder"

local function before_block(ctx, goal)
    local f = st.front
    if f and ctx.now - f.at < FRONT_MS then
        if f.cell and Move.dist(ctx.pos, f.cell) <= 8 then f.cell = nil end
        return f.cell
    end
    st.front = { at = ctx.now }
    local path = core.nav.find_path(ctx.pos, { x = goal.x, y = goal.y }, { live_blockers = false })
    if type(path) ~= "table" then return nil end
    local last = nil
    for i = 1, #path, FRONT_STEP do
        local c = path[i]
        if core.nav.is_reachable({ x = math.floor(c.x), y = math.floor(c.y) }, 2) ~= true then break end
        last = c
    end
    if not last or Move.dist(ctx.pos, last) <= 12 then return nil end
    core.log(string.format("Bot: story: the way is blocked behind %.0f,%.0f, going there", last.x, last.y))
    st.front.cell = { x = last.x, y = last.y }
    return st.front.cell
end

local function climb_to(ctx, out, goal)
    local gate = st.gate
    if not gate or ctx.now - gate.at > GATE_MS then
        gate = { at = ctx.now, open = core.nav.is_reachable({ x = math.floor(goal.x), y = math.floor(goal.y) }, 25) ~= false }
        st.gate = gate
    end
    if gate.open then return false end
    local best, bd = nil, math.huge
    local cell = nil
    for _, e in ipairs(listed("ladders", { path_contains = "Ladder" })) do
        local path = plain(e:get_path())
        local p = (path:find("LadderController", 1, true) or path:find("LadderBlocker", 1, true)) and ctx.act.position(e)
        local at = p and rested(ctx, "ladder:" .. math.floor(p.x / 10) .. "," .. math.floor(p.y / 10)) and spot(p, 25)
        local dist = at and Move.dist(ctx.pos, p) or math.huge
        if dist < bd then best, bd, cell = e, dist, at end
    end
    if not best then
        local front = goal and before_block(ctx, goal)
        return front ~= nil and add_goto(ctx, out, "front", "Go to what blocks the way", front, WAY_BASE)
    end
    if not cell then return false end
    return add(ctx, out, { key = "climb:" .. best:get_id(), kind = "climb", label = "Climb the ladder", entity_id = best:get_id(), cell = { x = cell.x, y = cell.y } })
end

local function climb(ctx, task)
    local e = core.object_manager.get_entity(task.entity_id)
    local p = e and ctx.act.position(e)
    if not p then return "done", "gone" end
    st.climb = st.climb or {}
    local id = "ladder:" .. math.floor(p.x / 10) .. "," .. math.floor(p.y / 10)
    local data = st.climb[id] or {}
    st.climb[id] = data
    local from = data.from
    if from and Move.dist(from, ctx.pos) > 14 and Move.dist(p, ctx.pos) > 6 then
        st.rest[id], st.climb[id] = ctx.now + LADDER_REST_MS, nil
        ctx.event("story: climbed the ladder")
        ctx.bot.by_id.clear.reset_explored()
        return "done", "up"
    end
    if Move.dist(ctx.pos, task.cell) > 8 and not from then
        local res, why = Move.to(ctx, task.cell, task.key, { near = 5 })
        if res == "fail" then return "fail", why end
        if res ~= "arrived" then return "running", Move.status end
    end
    if not from then
        data.from, data.since = { x = ctx.pos.x, y = ctx.pos.y }, ctx.now
        from = data.from
        core.log(string.format("Bot: story: stepping onto the ladder at %.0f,%.0f", p.x, p.y))
    end
    if ctx.now - data.since > LADDER_MS then
        st.rest[id], st.climb[id] = ctx.now + LADDER_FAIL_MS, nil
        core.log(string.format("Bot: story: the ladder at %.0f,%.0f does not take me", p.x, p.y))
        return "fail", "the ladder does not take me"
    end
    local far, fd = nil, -1
    for _, part in ipairs({ "Lower", "Upper" }) do
        for _, x in ipairs(objects(LADDER .. part)) do
            local q = ctx.act.position(x)
            if q and Move.dist(q, p) < 14 and Move.dist(q, from) > fd then far, fd = q, Move.dist(q, from) end
        end
    end
    if far and ctx.act.every("story_climb", 300, ctx.now) then
        local dx, dy = far.x - from.x, far.y - from.y
        local n = math.max(1, math.sqrt(dx * dx + dy * dy))
        Move.urgent(ctx, { x = far.x + dx / n * 12, y = far.y + dy / n * 12 })
    end
    return "running", "on the ladder"
end

function DO.rooms(ctx, out, d, step)
    st.places = st.places or {}
    if not st.places[d[2]] then
        local rows = ctx.area:get_room_objects({ contains = d[2], limit = 60 })
        if type(rows) ~= "table" then return false end
        st.places[d[2]] = rows
    end
    local best, bd, id = nil, math.huge, nil
    for _, r in ipairs(st.places[d[2]]) do
        local key = "place:" .. r.x .. "," .. r.y
        if rested(ctx, key) and not Tasks.blacklist["story:" .. key] then
            local cell = spot(r, 30)
            local at = cell or r
            local dist = Move.dist(ctx.pos, at) + (cell and 0 or 5000)
            if cell and dist <= 12 then
                st.rest[key] = ctx.now + PLACE_REST_MS
            elseif dist < bd then
                best, bd, id = { x = at.x, y = at.y }, dist, key
            end
        end
    end
    return best ~= nil and go_once(ctx, out, id, step.name, best, 8, PLACE_REST_MS)
end

function DO.room(ctx, out, d, step)
    local r = room_object(ctx, d[2])
    if not r then return false end
    local cell = spot(r, 30)
    if not cell and Move.dist(ctx.pos, r) < AROUND_CELLS then Move.note_shut(r, d[2]) end
    if not cell or not rested(ctx, "room:" .. d[2]) then return false end
    if Move.dist(ctx.pos, cell) <= 10 then
        st.rest["room:" .. d[2]] = ctx.now + ROOM_REST_MS
        return false
    end
    return go_once(ctx, out, "room:" .. d[2], step.name, cell, 8, ROOM_REST_MS)
end

function DO.doorstep(ctx, out, d, step)
    local middle, outside = room_object(ctx, d[2]), room_object(ctx, d[3])
    if not middle or not outside or spot(middle, 15) then return false end
    local far = Move.dist(middle, outside)
    if far <= d[4] then return false end
    local k = d[4] / far
    local cell = spot({ x = middle.x + (outside.x - middle.x) * k, y = middle.y + (outside.y - middle.y) * k }, 10)
    return cell ~= nil and add_goto(ctx, out, "doorstep:" .. d[2], step.name, cell, BASE, 6)
end

local function out_of_reach(id)
    st.unreachable = st.unreachable or {}
    if Tasks.blacklist["story:hunt:" .. id] then st.unreachable[id] = true end
    return st.unreachable[id] == true
end

function DO.trial(ctx, out, d, step)
    local controller = objects(d[2])[1]
    local p = controller and ctx.act.position(controller)
    if not p or Move.dist(ctx.pos, p) > TRIAL_CELLS then return false end
    return DO.hunt(ctx, out, d, step)
end

function DO.hunt(ctx, out, d, step)
    local best, bd = nil, HUNT_CELLS
    for _, e in ipairs(listed("monsters", { kind = "monster", max_distance = HUNT_CELLS })) do
        if e:is_alive() == true and e:is_hostile() == true and e:is_targetable() == true and e:cannot_be_damaged() ~= true then
            local p = ctx.act.position(e)
            local dist = p and Move.dist(ctx.pos, p) or math.huge
            if dist < bd and not out_of_reach(e:get_id()) and spot(p) then best, bd = e, dist end
        end
    end
    if not best then return false end
    local p = ctx.act.position(best)
    return add(ctx, out, { key = "hunt:" .. best:get_id(), kind = "fight", label = "Fight " .. tostring(best:get_name() or "monsters"), entity_id = best:get_id(), cell = { x = p.x, y = p.y } })
end

local function closest(ctx, path, to)
    local best, bd = nil, ARENA_CELLS
    for _, e in ipairs(objects(path)) do
        local p = ctx.act.position(e)
        local dist = p and Move.dist(p, to) or math.huge
        if dist <= bd then best, bd = e, dist end
    end
    return best
end

function DO.arena(ctx, out, d, step)
    local controller = objects(d[2])[1]
    local p = controller and ctx.act.position(controller)
    if not p then return DO.barrier(ctx, out, { "barrier", d[5] }, step) or DO.icon(ctx, out, { "icon", d[6] }, step) or DO.tile(ctx, out, { "tile", d[7] }, step) end
    local cell = spot(p, 15)
    if not cell then
        local barrier = closest(ctx, d[5], p)
        return barrier ~= nil and goto_entity(ctx, out, barrier, "arena door", step.name, 10)
    end
    if S.flag(d[3]) then return DO.hunt(ctx, out, d, step) or add_goto(ctx, out, "arena", step.name, cell, BASE, 8) end
    local totem = closest(ctx, d[4], p)
    if totem and totem:is_targetable() == true then return add_use(ctx, out, totem, step.name) end
    return add_goto(ctx, out, "arena", step.name, cell, BASE, 8)
end

function DO.totem(ctx, out, d, step)
    local controller = objects(d[4])[1]
    local p = controller and ctx.act.position(controller)
    local totem = p and closest(ctx, d[2], p)
    return totem ~= nil and totem:is_targetable() == true and add_use(ctx, out, totem, step.name)
end

function DO.goddess(ctx, out, d, step)
    local statue = objects(d[2])[1]
    local p = statue and ctx.act.position(statue)
    if not p then return false end
    local cell = spot(p, 30)
    if Move.dist(ctx.pos, p) > STATUE_CELLS and cell and Move.dist(ctx.pos, cell) > 5 then return add_goto(ctx, out, "goddess_statue", "Go to the Goddess of Justice", cell, BASE, 3) end
    local g = st.goddess or { sends = 0, opened = false }
    st.goddess = g
    if not core.quests.get_goddess_justice() or not g.opened then
        if ctx.act.every("story_goddess_open", 2500, ctx.now) then
            g.opened, g.sends = true, 0
            ctx.act.send_interact(statue)
        end
        return add_goto(ctx, out, "goddess", step.name, ctx.pos, BASE, 200)
    end
    if ctx.act.every("story_goddess", 1500, ctx.now) then
        g.sends += 1
        if g.sends > 3 then g.opened = false end
        local mana = S.cfg[d[3]] == "mana"
        local r, why = core.quests.choose_goddess_side(mana and "left" or "right")
        core.log("Bot: story: choosing 30% more " .. (mana and "mana" or "life") .. " from flasks: " .. (r and "sent" or tostring(why)))
    end
    return add_goto(ctx, out, "goddess", step.name, ctx.pos, BASE, 200)
end

function DO.field(ctx, out, d, step)
    for _, e in ipairs(objects(d[2])) do
        local b, p = e:get_blockage(), ctx.act.position(e)
        local cell = b and b.enabled and p and spot(p, 30)
        if cell then return add(ctx, out, { key = "strike:" .. e:get_id(), kind = "strike", label = "Break the force field", entity_id = e:get_id(), cell = { x = cell.x, y = cell.y } }) end
    end
    return false
end

local function nearest_segment(ctx)
    local best, bd = nil, BARRIER_CELLS
    for _, e in ipairs(listed("barrier", { path_contains = "BarrierSegment", max_distance = BARRIER_CELLS })) do
        local p = e:is_alive() == true and ctx.act.position(e)
        local d = p and Move.dist(ctx.pos, p) or math.huge
        if d < bd then best, bd = p, d end
    end
    return best, bd
end

function M.striking(now)
    return st.striking ~= nil and now - st.striking < STRIKING_MS
end

local function strike(ctx, task)
    local e = core.object_manager.get_entity(task.entity_id)
    local b, p = e and e:get_blockage(), e and ctx.act.position(e)
    if not p or not (b and b.enabled) then return "done", "the force field is gone" end
    local wall, away = nearest_segment(ctx)
    if wall then
        if away > STRIKE_NEAR then
            local res, why = Move.to(ctx, wall, task.key .. ":wall", { near = STRIKE_NEAR })
            if res == "fail" then return "fail", why end
            if res ~= "arrived" then return "running", Move.status end
        end
        st.striking = ctx.now
        if not ctx.pilot.target_id() and ctx.act.every("story_strike", STRIKE_MS, ctx.now) then ctx.pilot.strike(wall) end
        return "running", "attacking the barrier"
    end
    if Move.dist(ctx.pos, p) > STRIKE_CELLS then
        local res, why = Move.to(ctx, task.cell, task.key, { near = 6 })
        if res == "fail" then return "fail", why end
        if res ~= "arrived" then return "running", Move.status end
    end
    if not ctx.pilot.target_id() and ctx.act.every("story_strike", STRIKE_MS, ctx.now) then ctx.pilot.strike(p) end
    return "running", "attacking the force field"
end

function DO.lever(ctx, out, d, step)
    for _, e in ipairs(objects(d[3])) do
        local b = e:get_blockage()
        if b and b.enabled then return DO.click(ctx, out, { "click", d[2] }, step) end
    end
    return false
end

function DO.switches(ctx, out, d, step)
    local best, bd, bid = nil, math.huge, nil
    for _, e in ipairs(listed("path:" .. d[2], { path_contains = d[2] })) do
        local id = "switch:" .. e:get_id()
        local p = not tostring(e:get_path()):find(d[4], 1, true) and (state_of(e)[d[3]] or 0) == 0 and rested(ctx, id) and ctx.act.position(e)
        local dist = p and Move.dist(ctx.pos, p) or math.huge
        local cell = dist < bd and spot(p, 6)
        if cell then best, bd, bid = cell, dist, id end
    end
    return best ~= nil and go_once(ctx, out, bid, "Step on the water switch", best, 1, SWITCH_REST_MS)
end

function DO.water(ctx, out, d, step)
    if not bot.by_id.clear.explore_exhausted() then return false end
    for _, e in ipairs(listed("path:" .. d[2], { path_contains = d[2] })) do
        local id, p = "water:" .. e:get_id(), ctx.act.position(e)
        local cell = p and state_of(e)[d[3]] == 0 and rested(ctx, id) and spot(p, 40)
        if cell then return go_once(ctx, out, id, "Look where the water went", cell, 15, WATER_REST_MS) end
    end
    return false
end

function DO.toward(ctx, out, d, step)
    local goal = nil
    for _, t in ipairs(bot.by_id.clear.tiles(ctx) or {}) do
        if t.path == d[2] and t.cell then goal = t.cell end
    end
    if not goal then return false end
    local best, bd, bid = nil, math.huge, nil
    for _, e in ipairs(listed("path:" .. d[3], { path_contains = d[3] })) do
        local id, p = "door:" .. e:get_id(), ctx.act.position(e)
        local dist = p and rested(ctx, id) and tostring(e:get_path()):find(d[4], 1, true) and Move.dist(p, goal) or math.huge
        local cell = dist < bd and spot(p, 15)
        if cell then best, bd, bid = cell, dist, id end
    end
    return best ~= nil and go_once(ctx, out, bid, "Go to the next door", best, 8, DOOR_REST_MS)
end

function DO.near(ctx, out, d, step)
    for _, e in ipairs(objects(d[2])) do
        local p = ctx.act.position(e)
        local cell = p and spot(p, 40)
        if cell then return add_goto(ctx, out, "near:" .. e:get_id(), step.name, cell, GUARD_BASE, d.near or 10) end
    end
    return false
end

function DO.pass(ctx, out, d, step)
    st.passed = st.passed or {}
    for _, e in ipairs(objects(d[2])) do
        local id, p = e:get_id(), ctx.act.position(e)
        if p and Move.dist(ctx.pos, p) <= PASSED_CELLS then st.passed[id] = true end
        local cell = p and not st.passed[id] and spot(p, 8)
        if cell then return add_goto(ctx, out, "pass:" .. id, step.name, cell, BASE, 2) end
    end
    return false
end

function DO.after(ctx, out, d, step)
    for _, e in ipairs(objects(d[2])) do
        local p = ctx.act.position(e)
        if p and Move.dist(ctx.pos, p) < PASSED_CELLS then st.follow = d[3] end
    end
    if st.follow ~= d[3] then return false end
    for _, e in ipairs(objects(d[3])) do
        local p = ctx.act.position(e)
        local cell = p and Move.dist(ctx.pos, p) > PASSED_CELLS and spot(p, 40)
        if cell and Move.dist(ctx.pos, cell) > 3 then return add_goto(ctx, out, "after:" .. e:get_id(), step.name, cell, BASE, 2) end
    end
    st.follow = nil
    return false
end

function DO.guard(ctx, out, d, step)
    for _, e in ipairs(objects(d[2])) do
        local t = e:get_transitionable()
        if e:is_targetable() ~= true and t and t.state == 1 then
            local p = ctx.act.position(e)
            local cell = p and spot(p, 30)
            if cell then return add_goto(ctx, out, "guard:" .. e:get_id(), "Hold the obelisk", cell, GUARD_BASE, 12) end
        end
    end
    return false
end

function DO.blocked(ctx, out, d, step)
    for _, e in ipairs(objects(d[2])) do
        local b = e:get_blockage()
        local p = b and b.enabled and ctx.act.position(e)
        local cell = p and spot(p, 30)
        if cell and Move.dist(ctx.pos, cell) > 8 then return add_goto(ctx, out, "gate:" .. e:get_id(), step.name, cell, BASE) end
    end
    return false
end

function DO.icon(ctx, out, d, step)
    local icons = core.map.get_icons({ icons = { d[2] } }) or {}
    for _, i in ipairs(icons) do
        local cell, id = spot(i, 30), "icon:" .. math.floor(i.x) .. "," .. math.floor(i.y)
        if cell and #icons > 1 and Move.dist(ctx.pos, cell) <= 8 then st.rest[id] = ctx.now + ICON_REST_MS end
        if cell and Move.dist(ctx.pos, cell) > 8 and (#icons == 1 or rested(ctx, id)) then return add_goto(ctx, out, "icon:" .. i.x .. "," .. i.y, step.name, cell, BASE) end
    end
    return false
end

local function tile_goal(ctx, step)
    local g = st.goal
    if not g then return nil end
    if g.step ~= step or st.visited[g.id] then
        st.goal = nil
        return nil
    end
    local key = "story:tile:" .. g.id
    local fails = (Tasks.path_fails[key] or 0) + (Tasks.failed[key] or 0)
    if fails >= TILE_FAILS or Tasks.blacklist[key] then
        core.log("Bot: story: no way to the hint at " .. g.cell.x .. "," .. g.cell.y .. ", trying another one")
        st.paused[g.id] = ctx.now + TILE_PAUSE_MS
        Tasks.path_fails[key], Tasks.failed[key], Tasks.waiting[key], Tasks.blacklist[key] = nil, nil, nil, nil
        st.goal = nil
        return nil
    end
    Tasks.waiting[key] = nil
    return g
end

local function nearest_tile(ctx, rows, path, skip)
    local list = {}
    for i, t in ipairs(rows) do
        if t.path == path and t.cell and not skip[i] and not st.visited[i] and ctx.now >= (st.paused[i] or 0) and ctx.now >= (st.shut[i] or 0) then
            list[#list + 1] = { id = i, cell = t.cell, dist = Move.dist(ctx.pos, t.cell) }
        end
    end
    table.sort(list, function(a, b) return a.dist < b.dist end)
    for _, t in ipairs(list) do
        if Move.part(t.cell) == "open" then return t.id end
        local cell, why = spot(t.cell, 6)
        if cell then return t.id end
        if why ~= "later" then st.shut[t.id] = ctx.now + SHUT_MS end
        return nil
    end
    return nil
end

local NONE = {}

function DO.slay(ctx, out, d, step)
    local best, bd = nil, math.huge
    for _, e in ipairs(listed("slay:" .. d[2], { kind = "monster", path_contains = d[2] })) do
        if e:is_alive() == true and e:is_targetable() == true and not out_of_reach(e:get_id()) then
            local p = ctx.act.position(e)
            local dist = p and Move.dist(ctx.pos, p) or math.huge
            if dist < bd and spot(p, 30) then best, bd = e, dist end
        end
    end
    if not best then return false end
    local cell = spot(ctx.act.position(best), 30)
    return add(ctx, out, { key = "hunt:" .. best:get_id(), kind = "fight", label = "Destroy " .. tostring(best:get_name() or step.name), entity_id = best:get_id(), cell = { x = cell.x, y = cell.y } })
end

local function look_around(ctx, cell)
    if Move.dist(ctx.pos, cell) > AROUND_CELLS or not ctx.act.every("story_around", AROUND_MS, ctx.now) then return end
    local rows = {}
    for _, e in ipairs(core.object_manager.get_entities({ max_distance = AROUND_CELLS, path_contains = "/Objects/" }) or {}) do
        local p = ctx.act.position(e)
        if p and #rows < 25 then
            rows[#rows + 1] = string.format("%s %d,%d%s%s", plain(e:get_path()):match("([^/]+)$") or "?", p.x, p.y, e:is_targetable() == true and " usable" or "", spot(p) and " reachable" or "")
        end
    end
    core.log("Bot: story: around " .. math.floor(ctx.pos.x) .. "," .. math.floor(ctx.pos.y) .. ": " .. table.concat(rows, " | "))
end

function DO.tile(ctx, out, d, step)
    local g = tile_goal(ctx, step)
    if not g then
        local rows, done = bot.by_id.clear.tiles(ctx)
        if not rows then return false end
        local best = nearest_tile(ctx, rows, d[2], done)
        if not best and (d[2]:find("Arena", 1, true) or d[2]:find("BossWall", 1, true) or bot.by_id.clear.explore_exhausted()) then best = nearest_tile(ctx, rows, d[2], NONE) end
        if not best then return false end
        g = { step = step, id = best, cell = { x = rows[best].cell.x, y = rows[best].cell.y } }
        st.goal = g
    end
    add_goto(ctx, out, "tile:" .. g.id, step.name, g.cell, TILE_BASE)
    out[#out].data.tile = g.id
    look_around(ctx, g.cell)
    return true
end

function DO.ritual(ctx)
    local s = core.league.ritual.get_state()
    return type(s) == "table" and s.in_ritual == true
end

function DO.altars(ctx, out, d, step)
    local open, n = nil, 0
    for _, e in ipairs(objects(d[2])) do
        local id = e:get_id()
        if state_of(e).current_state == 3 then st.altars[id] = true elseif not open then open = e end
    end
    for _ in pairs(st.altars) do n += 1 end
    if open then
        if open:is_targetable() == true then return add_use(ctx, out, open, "Ritual altar " .. (n + 1) .. " of " .. d[3]) end
        local p = ctx.act.position(open)
        local cell = p and spot(p, 30)
        if cell then return add_goto(ctx, out, "altar:" .. open:get_id(), "Ritual altar " .. (n + 1) .. " of " .. d[3], cell, GUARD_BASE, 15) end
    end
    if n >= d[3] then return false end
    return DO.tile(ctx, out, { "tile", d[4] }, step)
end

function DO.boss_altar(ctx, out, d, step)
    for _, e in ipairs(objects(d[2])) do
        if e:is_targetable() == true and (state_of(e).boss_killed or 0) == 0 then return add_use(ctx, out, e, "Call the King in the Mists") end
        local p = ctx.act.position(e)
        local cell = p and spot(p, 30)
        if cell then return add_goto(ctx, out, "near:" .. e:get_id(), step.name, cell, GUARD_BASE, 15) end
    end
    return false
end

local function no_way_yet(ctx, out, first)
    for i = first, #out do
        local key = out[i].key
        if not Tasks.blacklist[key] and ctx.now >= (Tasks.waiting[key] or 0) then return false end
    end
    return #out >= first
end

local function run_list(ctx, out, step, list)
    local any = false
    for _, d in ipairs(list or {}) do
        local f, first = DO[d[1]], #out + 1
        if f and f(ctx, out, d, step) then
            any = true
            if not step.all and not no_way_yet(ctx, out, first) then return true end
        end
    end
    return any
end

function M.path(from, to, links)
    links = links or act().links
    if from == to then return { from } end
    local came, queue, head = { [from] = from }, { from }, 1
    while head <= #queue do
        local a = queue[head]
        head += 1
        for _, b in ipairs(links[a] or {}) do
            if not came[b] then
                came[b] = a
                if b == to then
                    local path = { b }
                    while path[1] ~= from do table.insert(path, 1, came[path[1]]) end
                    return path
                end
                queue[#queue + 1] = b
            end
        end
    end
    return nil
end

function M.route(here, to, unlocked)
    local walk = M.path(here, to)
    local best, bn = nil, walk and #walk - 1 or math.huge
    for _, id in ipairs(unlocked) do
        local p = id ~= here and M.path(id, to)
        if p and #p - 1 < bn then best, bn = id, #p - 1 end
    end
    return best, walk
end

local function unlocked_areas(ctx)
    if not st.unlocked or ctx.now - st.unlocked_at > 2000 then
        st.unlocked, st.unlocked_at = core.waypoints.get_unlocked() or {}, ctx.now
    end
    return st.unlocked
end

local function waypoint(ctx)
    local best, bd = nil, math.huge
    for _, e in ipairs(listed("waypoint", { path_contains = WAYPOINT })) do
        local p = ctx.act.position(e)
        local d = p and Move.dist(ctx.pos, p) or math.huge
        if d < bd then best, bd = e, d end
    end
    return best, bd
end

local function use_waypoint(ctx, out, to)
    local e, d = waypoint(ctx)
    if not e or not (ctx.area:is_town() or d <= NEAR_WAYPOINT) then return false end
    local p = ctx.act.position(e)
    return add(ctx, out, { key = "waypoint:" .. to, kind = "waypoint", label = "Travel to " .. area_name(to), entity_id = e:get_id(), cell = spot(p) or p, data = { to = to } })
end

local function use_portal(ctx, out, path, limit)
    for _, e in ipairs(listed("portals", { kind = "portal" })) do
        local to = e:get_target_area()
        for i = 2, #path do
            if to == path[i] and #path - i <= limit then return add_use(ctx, out, e, "Take the portal to " .. area_name(to)) end
        end
    end
    return false
end

local function note_exits(ctx)
    for _, e in ipairs(listed("transitions", { kind = "transition" })) do
        local to = e:get_target_area()
        local p = to and ctx.act.position(e)
        local old, open = st.exits[to], e:is_targetable() == true
        local before = old and old.id and old.id ~= e:get_id() and core.object_manager.get_entity(old.id)
        if p and (open or not before or before:is_targetable() ~= true) then st.exits[to] = { x = p.x, y = p.y, id = e:get_id(), open = open } end
    end
    if st.exits_read then return end
    local rows = ctx.area:get_exits()
    if type(rows) ~= "table" then return end
    st.exits_read = true
    for _, r in ipairs(rows) do
        if r.area then
            local exit = st.exits[r.area] or { x = r.x, y = r.y }
            exit.places = exit.places or {}
            exit.places[#exit.places + 1] = { x = r.x, y = r.y }
            st.exits[r.area] = exit
        end
    end
end

local function leave_caravan(ctx, out, to)
    local rows, way = {}, nil
    for _, e in ipairs(listed("transitions", { kind = "transition" })) do
        local target, open, p = e:get_target_area(), e:is_targetable() == true, ctx.act.position(e)
        if target == to or open and target then rows[#rows + 1] = string.format("%s at %s,%s %s", target, p and p.x or "?", p and p.y or "?", open and "open" or "closed") end
        if open and target == to then way = e end
    end
    if ctx.act.every("story_caravan_exits", 10000, ctx.now) then core.log("Bot: story: caravan at " .. to .. ", exits: " .. table.concat(rows, " | ")) end
    if way and add_use(ctx, out, way, "Go to " .. area_name(to)) then return true end
    st.stalled_at = st.stalled_at or ctx.now
    if ctx.now - math.max(st.stalled_at, travel.sent_at) > STALL_MS then return send_caravan(ctx, out, to, true) end
    return wait_for_caravan(ctx, out)
end

local function next_place(ctx, exit, to)
    for _, p in ipairs(exit.places or {}) do
        local cell = not p.empty and spot(p, 40)
        if cell then
            if Move.dist(ctx.pos, cell) > EXIT_SEEN_CELLS then
                p.since = nil
                return cell
            end
            p.since = p.since or ctx.now
            if ctx.now - p.since < EXIT_EMPTY_MS then return cell end
            p.empty = true
            core.log("Bot: story: no way into " .. to .. " at " .. p.x .. "," .. p.y .. ", trying the next place")
        end
    end
    return spot(exit, 40)
end

local function set_sail(ctx, out, step, to)
    local ship = act().ship
    st.sail = to
    for _, path in ipairs(ship.captains) do
        for _, e in ipairs(objects(path)) do
            local p = ctx.act.position(e)
            local cell = p and e:is_targetable() == true and spot(p)
            if cell then return add(ctx, out, { key = "ship:" .. to, kind = "waypoint", label = "Sail to " .. area_name(to), entity_id = e:get_id(), cell = { x = cell.x, y = cell.y }, data = { to = to } }) end
        end
    end
    local on_deck = { name = "Go to the ship" }
    return DO.tile(ctx, out, { "tile", ship.deck }, on_deck) or DO.near(ctx, out, { "near", ship.blocker }, on_deck)
end

local function next_crossing(ctx, out, to, label)
    local rows = bot.by_id.clear.tiles(ctx)
    if not rows then return false end
    if not st.crossings then
        st.crossings = {}
        for _, t in ipairs(rows) do
            if t.cell and tostring(t.path):find("AreaTransition", 1, true) then st.crossings[#st.crossings + 1] = { x = t.cell.x, y = t.cell.y, path = t.path } end
        end
        local notes = {}
        for _, r in ipairs(ctx.area:get_exits() or {}) do notes[#notes + 1] = string.format("%s %s,%s %s", tostring(r.area or r.inferred_area or r.name), tostring(r.x), tostring(r.y), tostring(r.path):match("([^/]+)$") or "") end
        core.log("Bot: story: exit to " .. to .. " not known here, " .. #st.crossings .. " crossings to look at, exits: " .. table.concat(notes, " | "))
    end
    local best, bd = nil, math.huge
    for _, c in ipairs(st.crossings) do
        local d = Move.dist(ctx.pos, c)
        if d <= CROSSING_SEEN_CELLS then c.seen = true end
        if not c.seen and d < bd then
            local cell = spot(c, 30)
            if cell then best, bd = cell, d end
        end
    end
    return best ~= nil and add_goto(ctx, out, "crossing:" .. best.x .. "," .. best.y, label, best, WAY_BASE, 8)
end

local function walk_on(ctx, out, step, to)
    local by_caravan = act().map_table ~= nil and ctx.area:get_id() == act().town
    if by_caravan then
        if not at_stop(ctx.now, to) then return send_caravan(ctx, out, to) end
        return leave_caravan(ctx, out, to)
    end
    if act().ship and ctx.area:get_id() == act().town then return set_sail(ctx, out, step, to) end
    note_exits(ctx)
    local exit = st.exits[to]
    local label = "Go to " .. area_name(to)
    local on_way = act().on_way and act().on_way[ctx.area:get_id() .. ">" .. to]
    if exit then
        local e = exit.id and core.object_manager.get_entity(exit.id)
        if e and e:is_targetable() == true and (not on_way or spot(ctx.act.position(e) or exit)) then return add_use(ctx, out, e, label) end
    end
    if on_way and run_list(ctx, out, step, on_way) then return true end
    if exit and climb_to(ctx, out, exit) then return true end
    if exit then
        local e = exit.id and core.object_manager.get_entity(exit.id)
        local cell = exit.id and spot(exit, 40) or not exit.id and next_place(ctx, exit, to)
        if cell and (not e or Move.dist(ctx.pos, cell) > 8) then return add_goto(ctx, out, "exit:" .. to, label, cell, WAY_BASE) end
    end
    if step.way and run_list(ctx, out, step, step.way) then return true end
    local ways = not exit and act().ways and act().ways[ctx.area:get_id() .. ">" .. to]
    if ways and run_list(ctx, out, step, ways) then return true end
    return not exit and ctx.area:is_town() == true and next_crossing(ctx, out, to, label)
end

function DO.leave(ctx, out, d, step)
    return walk_on(ctx, out, step, d[2])
end

local function reachable_areas(ctx)
    local open, a = unlocked_areas(ctx), act()
    if not a.town_flag or table.find(open, a.town) or not S.flag(a.town_flag) then return open end
    local out = table.clone(open)
    out[#out + 1] = a.town
    return out
end

local function go(ctx, out, step)
    local here, to = ctx.area:get_id(), step.area
    local jump, walk = M.route(here, to, reachable_areas(ctx))
    local limit = jump and #M.path(jump, to) - 1 or math.huge
    if walk and use_portal(ctx, out, walk, limit) then return true end
    if jump then
        if table.find(unlocked_areas(ctx), jump) and use_waypoint(ctx, out, jump) then return true end
        if ctx.area:is_town() then return walk ~= nil and walk_on(ctx, out, step, walk[2]) end
        if ctx.now >= st.no_portal_until then
            add(ctx, out, { key = "portal", kind = "portal", label = "Go to town", cell = { x = ctx.pos.x, y = ctx.pos.y }, base = WAY_BASE })
            return true
        end
    end
    if not walk then
        ctx.log_once("story way", "Bot: story: no way known from " .. tostring(here) .. " to " .. to)
        return false
    end
    return walk_on(ctx, out, step, walk[2])
end

local function main_items()
    return core.inventory.get_items("main") or {}
end

local function need_town(ctx)
    if S.cfg.empty_bag == false or ctx.area:is_town() then return false end
    local ok, free = pcall(core.inventory.get_free_cells, "main")
    if ok and type(free) == "number" and free == 0 then return true end
    if ctx.act.every("story_bag", BAG_CHECK_MS, ctx.now) then
        st.crowded = not ctx.act.has_room(ROOM_W, ROOM_H) and M.clutter() >= TOWN_FREE_CELLS
    end
    return st.crowded == true and bot.map ~= nil and (bot.map.resume == true or (bot.map.town_runs or 0) < MAX_BAG_RUNS)
end

function M.clutter()
    local stash = bot.by_id.stash
    if not stash or not bot.enabled(stash) then return 0 end
    local cells = 0
    for _, row in ipairs(stash.to_stash(Store.module("stash"))) do cells += (row.w or 1) * (row.h or 1) end
    return cells
end

function M.bag_low(trip)
    if S.cfg.empty_bag == false then return false end
    if trip or Leveling.wants_room() then return true end
    local ok, free = pcall(core.inventory.get_free_cells, "main")
    return ok and type(free) == "number" and free < TOWN_FREE_CELLS or M.clutter() >= TOWN_FREE_CELLS
end

M.STUCK_REASON = "the boss does not wake up"

local function boss_beside(ctx)
    local step = M.current(ctx.now)
    if not step or step.area ~= ctx.area:get_id() then return false end
    for _, d in ipairs(does_of(step)) do
        if d[1] == "fight" then
            for _, e in ipairs(by_model(d[2])) do
                local p = e:get_kind() == "monster" and e:is_alive() ~= false and e:is_hostile() ~= false and ctx.act.position(e)
                if p and Move.dist(ctx.pos, p) < DULL_CELLS then return true end
            end
        end
    end
    return false
end

local function dull_fight(ctx)
    if bot.map and bot.map.resume and st.dull_go then return true end
    if ctx.act.every("story_dull", 1000, ctx.now) then
        local v = ctx.me:get_vitals()
        local life = v and v.life and v.life.current or 0
        if ctx.pilot.target_id() or life < (st.dull_life or life) or not boss_beside(ctx) then st.dull_since = nil else st.dull_since = st.dull_since or ctx.now end
        st.dull_life = life
        st.dull_go = st.dull_since ~= nil and ctx.now - st.dull_since > DULL_MS
    end
    return st.dull_go == true
end

function M.leave_fight(ctx)
    local way = st.way_out
    if not way then
        way = { x = ctx.pos.x, y = ctx.pos.y, tries = 0 }
        st.way_out = way
    end
    if not way.gate and Move.dist(ctx.pos, way) > LEFT_CELLS and way.tries > 0 then
        ctx.event("story: left the arena by checkpoint, starting the fight again")
        st.way_out, st.dull_since, st.dull_go, st.left_at = nil, nil, nil, ctx.now
        return true
    end
    if not way.gate then
        for _, e in ipairs(listed("bosscheckpoint", { path_contains = "MiscellaneousObjects/CheckpointBoss" })) do
            local p = ctx.act.position(e)
            local cell = p and spot(p, 12)
            if cell and Move.dist(ctx.pos, cell) > LEFT_CELLS then way.gate = { x = cell.x, y = cell.y } end
        end
        if way.gate then core.log(string.format("Bot: story: walking out of the arena to %.0f,%.0f", way.gate.x, way.gate.y)) end
    end
    if way.gate then
        local res = Move.to(ctx, way.gate, "leave_fight", { near = 8 })
        if res == "arrived" then
            ctx.event("story: out of the arena, starting the fight again")
            st.way_out, st.dull_since, st.dull_go = nil, nil, nil
            return true
        end
        if res ~= "fail" then return true end
        way.gate = nil
    end
    if way.tries >= LEAVE_TRIES then return false end
    if ctx.act.every("story_leave_fight", LEAVE_MS, ctx.now) then
        way.tries += 1
        local best, bd = nil, math.huge
        for _, c in ipairs(core.checkpoints.get() or {}) do
            local d = c.x and c.y and Move.dist(ctx.pos, c) or math.huge
            if d > LEFT_CELLS and d < bd then best, bd = c, d end
        end
        local r, why = nil, "no checkpoint known"
        if best then r, why = core.checkpoints.travel(best) end
        core.log("Bot: story: leaving the arena by checkpoint" .. (best and string.format(" at %.0f,%.0f", best.x, best.y) or "") .. ": " .. (r and "sent" or tostring(why)))
    end
    return true
end

function M.need_town(ctx)
    if ctx.area:get_id() == NO_PORTALS or act().town_flag and not S.flag(act().town_flag) then return nil end
    if dull_fight(ctx) then return M.STUCK_REASON end
    if need_town(ctx) then return "inventory full" end
    if Leveling.wants_town(ctx) then return Leveling.TOWN_REASON end
    return nil
end

function M.keeps(row)
    return row.class == "QuestItem" or tostring(row.id):find("Metadata/Items/QuestItems/", 1, true) == 1 or free_item(row, GEMS) or Leveling.keeps(row)
end

local function put_down(ctx)
    local c = core.cursor.get()
    if not c or c.empty ~= false or not c.item then return false end
    if (st.arming or 0) > 0 and WEAPONS[c.item.class] and #(core.inventory.get_items("Weapon1") or {}) == 0 then
        if ctx.act.every("story_weapon", USE_MS, ctx.now) then
            st.arming -= 1
            local r, why = core.inventory.place("Weapon1", 0, 0)
            if not r then ctx.log_once("story weapon", "Bot: story: weapon not equipped: " .. tostring(why)) end
        end
        return true, "taking up " .. tostring(c.item.name)
    end
    if ctx.act.every("story_place", USE_MS, ctx.now) then
        local cell = core.inventory.find_space(c.item.w or 1, c.item.h or 1, "main")
        if cell then core.inventory.place("main", cell.x, cell.y) end
    end
    return true, "putting an item into the bag"
end

local function equip_weapon(ctx)
    if st.armed then return false end
    if #(core.inventory.get_items("Weapon1") or {}) > 0 then
        st.armed = true
        return false
    end
    for _, row in ipairs(main_items()) do
        if WEAPONS[row.class] then
            if ctx.act.every("story_weapon", USE_MS, ctx.now) then
                local r, why = core.inventory.lift("main", row)
                if r then st.arming = 3 end
                if not r then ctx.log_once("story weapon", "Bot: story: weapon not equipped: " .. tostring(why)) end
            end
            return true, "taking up " .. tostring(row.name)
        end
    end
    return false
end

local function use_item(ctx, step)
    if not step or not step.use then return false end
    for _, row in ipairs(main_items()) do
        if row.id == step.use or type(step.use) == "table" and table.find(step.use, row.id) then
            if ctx.act.every("story_use", USE_MS, ctx.now) then
                local r, why = core.inventory.use("main", row)
                if r then ctx.event("used " .. tostring(row.name)) else ctx.log_once("story use", "Bot: story: " .. tostring(row.name) .. " not used: " .. tostring(why)) end
            end
            return true, "using " .. tostring(row.name)
        end
    end
    return false
end

local function first_login(ctx)
    if st.first_done then return end
    if not ctx.act.every("story_first", 2000, ctx.now) then return end
    local up = core.movement.choose_input_mode("click", { dry_run = true })
    if up and up.shown then
        local mode = core.movement.get_input_mode()
        local r, why = core.movement.choose_input_mode(mode and mode.saved_option == "wasd" and "wasd" or "click")
        if not r then ctx.log_once("story input", "Bot: story: movement question not answered: " .. tostring(why)) end
        return
    end
    if S.flag("CompletedAllTutorials") then
        st.first_done = true
        return
    end
    core.quests.complete_tutorial(TUTORIALS_DONE)
end

local function close_map(ctx)
    if not st.map_close_at or ctx.now < st.map_close_at or core.npc.get_dialog() then return end
    if core.game_ui.is_open("world_map") == true then
        ctx.act.close_panels(ctx.now)
    elseif ctx.now > st.map_close_at + MAP_CLOSE_MS then
        st.map_close_at = nil
    end
end

local function best_gift(items)
    local best, value, missing = nil, -1, 0
    for _, row in ipairs(items) do
        if Leveling.keeps(row) then return row, 0 end
        local ok, p = pcall(core.economy.get_price, row)
        local worth = ok and type(p) == "table" and tonumber(p.exalted or p.chaos) or nil
        if not worth then missing += 1 end
        if (worth or 0) > value then best, value = row, worth or 0 end
    end
    return best, missing
end

local function take_gift(ctx, step)
    local open = core.game_ui.is_open("purchase") == true
    if not step.gift then
        if st.gift and open then ctx.act.close_panels(ctx.now) end
        st.gift = nil
        return nil
    end
    if not open then return nil end
    st.gift = st.gift or { since = ctx.now, tries = 0 }
    local items = core.inventory.get_items("vendor") or {}
    if #items == 0 then return "reading the gifts" end
    local row, missing = best_gift(items)
    if missing > 0 and ctx.now - st.gift.since < GIFT_PRICE_MS then return "looking up what the gifts are worth" end
    if st.gift.tries >= GIFT_TRIES or not ctx.act.has_room(row.w or 1, row.h or 1) then
        ctx.log_once("story gift", "Bot: story: the gift could not be taken, free bag cells " .. tostring(core.inventory.get_free_cells("main")))
        ctx.act.close_panels(ctx.now)
        return "the gift could not be taken"
    end
    if ctx.act.every("story_gift", GIFT_MS, ctx.now) then
        st.gift.tries += 1
        local r, why = core.vendor.buy(row)
        core.log("Bot: story: taking the gift " .. tostring(row.unique_name or row.name) .. " (1 of " .. #items .. "): " .. (r and "sent" or tostring(why)))
    end
    return "taking " .. tostring(row.unique_name or row.name)
end

local take_reward

function M.takeover(ctx)
    if not bot or not bot.story_on() then return nil end
    M.refresh(ctx.mcfg(M.id))
    first_login(ctx)
    close_map(ctx)
    local step = M.current(ctx.now)
    if not step then
        if act_now.index < #ACTS then return "running", "waiting for Act " .. ACTS[act_now.index + 1].act end
        bot.stop(act().finish, true)
        return "done", "finished"
    end
    local gift = take_gift(ctx, step)
    if gift then return "running", gift end
    local picking, picked = take_reward(ctx, step)
    if picking then return "running", picked end
    local guided = ctx.area:get_id() ~= NO_PORTALS and Leveling.step(ctx)
    if guided then return "running", guided end
    for _, f in ipairs({ put_down, equip_weapon }) do
        local busy, note = f(ctx)
        if busy then return "running", note end
    end
    local busy, note = use_item(ctx, step)
    if busy then return "running", note end
    return nil
end

local function leave_window(ctx)
    if not ctx.act.every("story_leave", USE_MS, ctx.now) then return end
    core.game_ui.close_panels()
    core.combat.stop_action({ queued = true })
end

function take_reward(ctx, step)
    if core.game_ui.is_open("reward") ~= true then return false end
    local win = core.quests.get_reward_window()
    local items = win and win.items or {}
    if not step.reward and #items ~= 1 or win and (win.taken == true or #items == 0) then
        leave_window(ctx)
        return true, "closing the reward window"
    end
    if ctx.now < st.reward_again then
        leave_window(ctx)
        return true, "the reward did not come out, talking again"
    end
    if ctx.act.every("story_reward", USE_MS, ctx.now) then
        if st.rewards >= REWARD_TRIES then
            core.log_warning("Bot: story: " .. step.name .. ": the reward did not come out, free bag cells " .. tostring(core.inventory.get_free_cells("main")))
            st.rewards, st.reward_again = 0, ctx.now + REWARD_PAUSE_MS
            return true, "the reward did not come out, talking again"
        end
        st.rewards += 1
        local wanted = type(step.reward) == "function" and step.reward(S) or nil
        if wanted and #items == 1 and st.not_offered == wanted then wanted = nil end
        local choices = not wanted and core.quests.get_reward_choices() or {}
        local id = wanted or choices[1] and choices[1].id or items[1] and items[1].id
        local r, why
        if id and (wanted or st.rewards % 3 ~= 0) then r, why = core.quests.take_reward(id) else r, why = core.quests.take_all_rewards() end
        if wanted then st.not_offered = not r and why == "no_such_choice" and wanted or nil end
        core.log("Bot: story: taking the reward " .. tostring(id) .. ": " .. (r and tostring(r.error or "sent") or tostring(why)))
    end
    return true, "taking the reward"
end

local function words_of(step)
    for _, d in ipairs(does_of(step)) do
        if d[1] == "talk" or d[1] == "totem" then return d[3] end
        local row = d[1] == "pending" and S.pending(d[2])
        if row then return row.text end
    end
    return nil
end

local function quest_topic(d, step)
    local who = d.talker and plain(d.talker:get_path()):lower()
    local ours = false
    for _, x in ipairs(does_of(step)) do ours = ours or (who ~= nil and type(x[2]) == "string" and x[2]:lower() == who) end
    if not ours then return nil end
    for _, c in ipairs(d.choices or {}) do
        local key = step.name .. ":" .. tostring(c.text)
        if (c.kind == "Quests" or c.kind == "QuestReward") and c.enabled ~= false and not tostring(c.text):find("^Travel to") and (st.said[key] or 0) < TOPIC_TRIES then
            return c, key
        end
    end
    return nil
end

local function pick_line(d, words)
    for _, c in ipairs(d.choices or {}) do
        if c.kind == "Continue" and c.enabled ~= false then return c end
    end
    if not words then return nil end
    for _, c in ipairs(d.choices or {}) do
        if c.text == words and c.enabled ~= false then return c end
    end
    return nil
end

local function converse(ctx, step)
    local busy, note = take_reward(ctx, step)
    if busy then return true, note end
    local d = core.npc.get_dialog()
    if not d then
        st.dialog_since = nil
        Accept.reset()
        return false
    end
    st.dialog_since = st.dialog_since or ctx.now
    travel.panel_until = ctx.now + 3 * MAP_CLOSE_MS
    st.map_close_at = ctx.now + MAP_CLOSE_MS
    local line = Accept.choice(d) or pick_line(d, st.sail and act().ship.words or words_of(step))
    if line then
        if ctx.act.every("story_talk", 500, ctx.now) then
            core.npc.pick(line.index)
            st.dialog_since = ctx.now
        end
        return true, "talking to " .. tostring(d.name or "them")
    end
    local pressed, why = Accept.press(ctx.now, #(d.choices or {}) == 0)
    if pressed ~= "absent" then
        st.dialog_since = ctx.now
        return true, pressed == "blocked" and "cannot click Accept Quest: " .. tostring(why) or "accepting the quest"
    end
    local topic, key = quest_topic(d, step)
    if topic then
        if ctx.act.every("story_talk", 500, ctx.now) then
            st.said[key] = (st.said[key] or 0) + 1
            core.npc.pick(topic.index)
            st.dialog_since = ctx.now
        end
        return true, "talking about " .. tostring(topic.text)
    end
    if ctx.now - st.dialog_since > DIALOG_IDLE_MS then
        leave_window(ctx)
        if ctx.act.every("story_dialog_log", 15000, ctx.now) then
            local texts = {}
            for i, c in ipairs(d.choices or {}) do texts[i] = tostring(c.text) end
            core.log("Bot: story: nothing more to say (" .. table.concat(texts, " | ") .. ")")
        end
    end
    return true, "listening"
end

local function hold(ctx, out, step, found)
    if found then
        st.last = nil
        for _, t in ipairs(out) do
            if t.kind == "goto" or t.kind == "fight" then
                st.last = { step = step, at = ctx.now, task = t }
                break
            end
        end
        return true
    end
    local last = st.last
    if not last or last.step ~= step or ctx.now - last.at > HOLD_MS then return false end
    local t = last.task
    if t.data and t.data.tile and not st.goal then return false end
    if t.kind == "goto" and Move.dist(ctx.pos, t.cell) <= SIDE_CELLS then return false end
    if t.kind == "fight" then
        local e = core.object_manager.get_entity(t.entity_id)
        if not e or e:is_alive() == false then return false end
    end
    out[#out + 1] = {
        key = t.key, kind = t.kind, label = t.label, cell = t.cell, entity_id = t.entity_id, data = t.data, boss = t.boss, base = t.base,
        repeatable = true, retry_path = true, collect = true, score = ctx.score(t.base or BASE, ctx.priority("story"), 0),
    }
    return true
end

local PASSING_CELLS = 90
local LEVER_GONE_CELLS = 20

local function in_passing(ctx, out)
    for _, d in ipairs(act().passing or {}) do
        if S.cfg[d.option] ~= false then
            if loot(ctx, out, d.item) then return true end
            for _, e in ipairs(objects(d.path)) do
                local p = ctx.act.position(e)
                if p and e:is_targetable() == true and Move.dist(ctx.pos, p) <= PASSING_CELLS and not clicked_enough(ctx, e) and add_use(ctx, out, e, d.name) then return true end
            end
        end
    end
    return false
end

local LEVER_NEAR = 7
local LEVER_TRY_MS = 45000
local LEVER_HOLD_MS = 8000
local LEVER_SURE_MS = 3000

local function lever_state(e)
    local t = e:get_transitionable()
    return type(t) == "table" and t or nil
end

local function stand_by(ctx, out, id, cell)
    bot.hold_combat_until = ctx.now + 400
    add_goto(ctx, out, "lever_hold:" .. id, "Pulling the lever", cell, BASE, LEVER_NEAR + 2)
    out[#out].score, out[#out].interrupt = NOW, true
    return true
end

local function levers(ctx, out)
    local paths = act().levers and act().levers[ctx.area:get_id()]
    if not paths then return false end
    st.levers = st.levers or {}
    for _, path in ipairs(paths) do
        for _, e in ipairs(objects(path)) do
            local id, p = e:get_id(), ctx.act.position(e)
            if p then
                local l = st.levers[id]
                if not l then
                    l = {}
                    st.levers[id] = l
                    core.log(string.format("Bot: story: lever %s at %.0f,%.0f%s", path:match("([^/]+)$"), p.x, p.y, e:is_targetable() == true and ", can be pulled" or ", cannot be pulled now"))
                end
                local ready, t = e:is_targetable() == true, lever_state(e)
                if l.ready and not ready and l.since then l.moving = ctx.now end
                if ready then l.moving = nil end
                local pulled = t ~= nil and t.open == true and not ready and (not l.moving or ctx.now - l.moving > LEVER_SURE_MS)
                if not l.pulled and l.since and (pulled or l.moving and ctx.now - l.moving > LEVER_HOLD_MS) then
                    pulled = true
                    core.log(string.format("Bot: story: lever at %.0f,%.0f is pulled after %.1f s", p.x, p.y, (ctx.now - l.since) / 1000))
                end
                l.pulled = l.pulled or pulled
                if l.pulled then l.moving, ready = nil, false end
                l.x, l.y, l.ready = p.x, p.y, ready
                if l.moving and Move.dist(ctx.pos, p) < LEVER_GONE_CELLS then return stand_by(ctx, out, id, { x = ctx.pos.x, y = ctx.pos.y }) end
            end
        end
    end
    local best, bd, bid = nil, math.huge, nil
    for id, l in pairs(st.levers) do
        local d = Move.dist(ctx.pos, l)
        if l.since and ctx.now - l.since > LEVER_TRY_MS and not l.stuck and not l.pulled then
            l.stuck = true
            core.log(string.format("Bot: story: lever at %.0f,%.0f does not move, leaving it", l.x, l.y))
        end
        if l.ready and not l.stuck and d < bd and not Tasks.blacklist["story:click:" .. id] and not Tasks.blacklist["story:lever:" .. id] and spot(l) then best, bd, bid = l, d, id end
    end
    if not best then return false end
    local e = core.object_manager.get_entity(bid)
    local cell = spot(best)
    if e and Move.dist(ctx.pos, cell) <= LEVER_NEAR then
        best.since = best.since or ctx.now
        bot.hold_combat_until = ctx.now + 400
        if not add_use(ctx, out, e, "Pull the lever") then return false end
        out[#out].score, out[#out].interrupt = NOW, true
        return true
    end
    if not e and bd < LEVER_GONE_CELLS then
        best.ready = false
        return false
    end
    return add_goto(ctx, out, "lever:" .. bid, "Go to the lever", cell, BASE, LEVER_NEAR - 3)
end

local function note_people(ctx)
    local rows = {}
    for _, e in ipairs(core.object_manager.get_entities({}) or {}) do
        local kind = e:get_kind()
        if kind == "npc" or kind == "transition" or kind == "portal" then
            local p = ctx.act.position(e)
            local t = kind ~= "npc" and e:get_area_transition()
            local leads = t and string.format(" to %s, %s, ready %s%s", tostring(t.area), tostring(t.kind), tostring(t.ready), t.lands and string.format(", lands %.0f,%.0f", t.lands.x, t.lands.y) or "") or ""
            rows[#rows + 1] = string.format("%s %s %.0f,%.0f%s%s%s", kind, plain(e:get_path()):match("([^/]+)$") or "?", p and p.x or 0, p and p.y or 0, e:is_targetable() == true and " usable" or "", p and spot(p, 30) and " reachable" or "", leads)
        end
    end
    core.log(string.format("Bot: story: at %.0f,%.0f, people and ways here: %s", ctx.pos.x, ctx.pos.y, #rows > 0 and table.concat(rows, " | ") or "none"))
end

local function checkpoints(ctx)
    if not st.checkpoints or ctx.now - st.checkpoints.at > HOP_READ_MS then
        st.checkpoints = { at = ctx.now, rows = core.checkpoints.get_known() or {} }
    end
    return st.checkpoints.rows
end

local function closest_checkpoint(ctx, p, except)
    local best, bd = nil, math.huge
    for _, c in ipairs(checkpoints(ctx)) do
        local d = Move.dist(c, p)
        if c ~= except and d < bd then best, bd = c, d end
    end
    return best, bd
end

local function checkpoint_at(p)
    for _, e in ipairs(listed("checkpoints", { has_type = "checkpoint" })) do
        local at = e:get_position()
        if at and Move.dist(at, p) <= HOP_ENTITY and e:is_targetable() == true then return e end
    end
    return nil
end

local function hop(ctx, out, first)
    if ctx.now < (st.no_hop or 0) then return end
    local task = nil
    for i = first, #out do
        if out[i].cell and (not task or out[i].score > task.score) then task = out[i] end
    end
    local far = task and Move.dist(ctx.pos, task.cell) or 0
    if far < HOP_GAIN then return end
    local from, walk = closest_checkpoint(ctx, ctx.pos)
    if not from or walk > HOP_NEAR then return end
    local to, rest = closest_checkpoint(ctx, task.cell, from)
    if not to or far - walk - rest < HOP_GAIN or not spot(from, 15) then return end
    local e = checkpoint_at(from)
    if not e then return end
    add(ctx, out, {
        key = "hop:" .. to.id, kind = "hop", label = "Travel by checkpoint", entity_id = e:get_id(), cell = { x = from.x, y = from.y },
        data = { id = to.id, x = to.x, y = to.y, saves = math.floor(far - walk - rest) }, score = task.score * 1.5,
    })
end

local function run_hop(task, ctx)
    local d = task.data
    if Move.dist(ctx.pos, d) <= HOP_DONE then
        ctx.event("travelled by checkpoint, saved about " .. d.saves .. " cells")
        st.hop_since, st.no_hop = nil, ctx.now + HOP_PAUSE_MS
        return "done"
    end
    st.hop_since = st.hop_since or ctx.now
    if ctx.now - st.hop_since > HOP_TRY_MS then
        core.log("Bot: story: the checkpoint does not take me anywhere, walking")
        st.hop_since, st.no_hop = nil, ctx.now + HOP_GIVE_UP_MS
        ctx.act.close_panels(ctx.now)
        return "done"
    end
    travel.panel_until = ctx.now + 3000
    if core.checkpoints.is_panel_open() == true then
        if ctx.act.every("story_hop", 1200, ctx.now) then
            local r, why = core.checkpoints.travel(d.id, { require_panel = true })
            core.log("Bot: story: checkpoint travel to " .. math.floor(d.x) .. "," .. math.floor(d.y) .. ": " .. (r and "sent" or tostring(why)))
        end
        return "running", "choosing the checkpoint"
    end
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "done", "gone" end
    local res, why = ctx.act.interact(ctx, e, task.key, { retry_ms = 2500 })
    if res == "fail" then
        st.hop_since, st.no_hop = nil, ctx.now + HOP_GIVE_UP_MS
        return "fail", why
    end
    return "running", "using the checkpoint"
end

local function pocket_used(ctx, p)
    for _, u in ipairs(st.pocket_used or {}) do
        if ctx.now < u.till and (Move.dist(p, u.from) <= POCKET_JUMP or Move.dist(p, u.to) <= POCKET_JUMP) then return u end
    end
    return nil
end

local function leave_pocket(ctx, out)
    local pocket = st.pocket
    if pocket and Move.dist(ctx.pos, pocket) > POCKET_JUMP and ctx.now - pocket.at < POCKET_STEP_MS then
        local till = ctx.now + POCKET_REST_MS
        local used, again = st.pocket_used or {}, pocket_used(ctx, pocket.door)
        if again then
            again.back, again.till = true, till
        else
            used[#used + 1] = { from = { x = pocket.door.x, y = pocket.door.y }, to = { x = ctx.pos.x, y = ctx.pos.y }, till = till }
        end
        st.pocket, st.pocket_until, st.pocket_used, st.pocket_calm = nil, nil, used, till
        ctx.event("story: back out of the dead end")
        ctx.bot.by_id.clear.reset_explored()
        return false
    end
    if ctx.now < (st.pocket_rest or 0) then return false end
    if ctx.now < (st.pocket_calm or 0) and not st.pocket_until and not ctx.bot.by_id.clear.explore_exhausted() then return false end
    if st.pocket_until and ctx.now >= st.pocket_until then
        st.pocket_until, st.pocket_rest = nil, ctx.now + POCKET_RETRY_MS
        return false
    end
    local best, bd, door = nil, POCKET_CELLS, nil
    local back, back_d, back_door = nil, POCKET_CELLS, nil
    for _, e in ipairs(listed("doors out", { kind = "transition", max_distance = POCKET_CELLS })) do
        local t = e:is_targetable() == true and e:get_area_transition()
        local p = t and t.disabled ~= true and t.ready ~= false and (t["local"] or t.kind == "local" or t.kind == "teleport") and ctx.act.position(e)
        local d = p and spot(p, 15) and Move.dist(ctx.pos, p) or math.huge
        local used = p and pocket_used(ctx, p)
        if not used then
            if d < bd then best, bd, door = e, d, p end
        elseif not used.back and d < back_d then
            back, back_d, back_door = e, d, p
        end
    end
    if not best then best, door = back, back_door end
    if not best or not add_use(ctx, out, best, "Leave the dead end") then return false end
    st.pocket = { x = ctx.pos.x, y = ctx.pos.y, at = ctx.now, door = door }
    st.pocket_until = st.pocket_until or ctx.now + POCKET_LEAVE_MS
    return true
end

local function when_lost(ctx, out, step)
    if st.lost ~= step then return false end
    for _, d in ipairs(does_of(step)) do
        local place = type(d[2]) == "string" and d[2]:match("([^/]+/Objects/.+)$")
        if place and d[1] ~= "room" and DO.room(ctx, out, { "room", place }, step) then return true end
    end
    return DO.marker(ctx, out, { "marker", lost = true }, step) == true or leave_pocket(ctx, out)
end

function M.propose(ctx, out)
    st.explore = false
    if not ctx.bot.story_on() then return end
    M.refresh(ctx.mcfg(M.id))
    local step = M.current(ctx.now)
    if not step then return end
    if st.step ~= step then
        st.step, st.rewards, st.lost = step, 0, nil
        ctx.event("story: " .. step.name)
    end
    if core.game_ui.is_open("reward") == true or core.npc.get_dialog() then
        add(ctx, out, { key = "dialog", kind = "dialog", label = step.name, cell = { x = ctx.pos.x, y = ctx.pos.y }, interrupt = true, score = NOW })
        return
    end
    st.sail = nil
    local first = #out + 1
    if in_passing(ctx, out) or levers(ctx, out) then return end
    if st.pocket_until and leave_pocket(ctx, out) then return end
    local found
    if ctx.area:get_id() ~= step.area then
        found = go(ctx, out, step)
    else
        found = run_list(ctx, out, step, does_of(step)) or when_lost(ctx, out, step)
    end
    found = hold(ctx, out, step, found)
    if found then hop(ctx, out, first) end
    st.explore = not found or no_way_yet(ctx, out, first)
    if not found and ctx.bot.by_id.clear.explore_exhausted() and ctx.now - st.reset_at > RESET_EXPLORE_MS then
        st.reset_at, st.lost = ctx.now, step
        ctx.bot.by_id.clear.reset_explored()
        ctx.bot.door_search = true
        ctx.event("story: everything seen here, looking again for: " .. step.name)
        note_people(ctx)
    end
end

local function open_portal(ctx, task)
    local portal = ctx.act.own_portal(ctx.me, 60)
    if portal then
        st.portal_since = nil
        local res, why = ctx.act.interact(ctx, portal, "story_portal")
        if res == "fail" then return "fail", why end
        return "running", "entering the portal"
    end
    st.portal_since = st.portal_since or ctx.now
    if ctx.now - st.portal_since > PORTAL_TRIES_MS then
        st.portal_since, st.no_portal_until = nil, ctx.now + PORTAL_PAUSE_MS
        return "fail", "no portal here, walking instead"
    end
    ctx.act.open_portal(ctx.now, ctx.cfg.movement.portal_key)
    return "running", "opening a portal"
end

local function use_way(ctx, task)
    st.map_close_at = nil
    if core.game_ui.is_open("world_map") == true then
        travel.panel_until = ctx.now + 5000
        if ctx.act.every("story_travel", 1500, ctx.now) then
            local ok, why = core.waypoints.travel(task.data.to)
            if not ok and act().ship and ctx.area:get_id() == act().town then
                local r, no = core.waypoints.teleport(task.data.to)
                ok, why = r ~= nil, r == nil and tostring(why) .. ", " .. tostring(no) or nil
            end
            if not ok then ctx.log_once("story travel " .. tostring(why), "Bot: story: travel to " .. task.data.to .. " refused: " .. tostring(why)) end
            if why == "not_at_waypoint" then core.game_ui.close_panels() end
        end
        return "running", "choosing the area"
    end
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "fail", "waypoint gone" end
    travel.panel_until = ctx.now + 5000
    local res, why = ctx.act.interact(ctx, e, task.key, { retry_ms = 2500 })
    if res == "fail" then return "fail", why end
    return "running", "walking to the waypoint"
end

local function gate_of(to)
    local s = core.caravan.get_state()
    for _, row in ipairs(s and s.stops or {}) do
        if row.area_id == to then return row.can_travel end
    end
    return nil
end

local function map_page()
    local control = core.game_ui.get_element({ "WorldScreen", "map_control" }, { children = true })
    for _, c in ipairs(control and control.children or {}) do
        if c.on_screen == true then
            local layer = core.game_ui.get_element({ "WorldScreen", "map_control", c.index, 3 })
            if layer and layer.child_count > 0 then return { path = { "WorldScreen", "map_control", c.index, 3 }, count = layer.child_count } end
        end
    end
    return nil
end

local function stop_spots(page, to, spots, kinds)
    local ok, rows = pcall(core.data.sql, PINS_SQL, to)
    local row = ok and type(rows) == "table" and rows[1]
    if not row then
        core.log("Bot: story: no map point known for " .. to .. ": " .. tostring(rows))
        return
    end
    for _, kind in ipairs(kinds) do
        local path = table.clone(page.path)
        path[#path + 1] = row[kind] - (row.last - page.count)
        local el = core.game_ui.get_element(path)
        local r = el and el.on_screen == true and el.rect
        if r and (r.w or 0) > 0 then
            spots[#spots + 1] = { to = to, kind = kind, x = math.floor(r.x + r.w / 2), y = math.floor(r.y + r.h / 2) }
        end
    end
end

local function find_spots(page, to)
    local spots, notes = {}, {}
    stop_spots(page, to, spots, { "marker", "place" })
    local s, others, own = core.caravan.get_state(), {}, spots[1]
    for _, other in ipairs(s and s.stops or {}) do
        if other.area_id ~= to and other.can_travel == true then stop_spots(page, other.area_id, others, { "marker" }) end
    end
    for _, p in ipairs(others) do
        if not own or p.x ~= own.x or p.y ~= own.y then spots[#spots + 1] = p end
    end
    for i, p in ipairs(spots) do notes[i] = p.to .. " " .. p.kind .. " " .. p.x .. "," .. p.y end
    core.log("Bot: story: places on the map for " .. to .. ": " .. (#notes > 0 and table.concat(notes, " | ") or "none"))
    return spots
end

local function choose_stop(ctx, to)
    st.pins = st.pins or { opened_at = ctx.now, next = 1, at = -math.huge }
    local pins, name = st.pins, area_name(to)
    if ctx.now - pins.opened_at < MAP_READY_MS then return "running", "waiting for the map" end
    if not pins.spots then
        local page = map_page()
        if not page then return "running", "waiting for the map" end
        pins.spots = find_spots(page, to)
    end
    if ctx.now - pins.at < PIN_WAIT_MS then return "running", "choosing " .. name end
    if pins.clicked and gate_of(pins.clicked) == false then return underway(ctx, pins.clicked, "clicked") end
    local p = pins.spots[pins.next]
    if not p then
        ctx.act.close_panels(ctx.now)
        return "fail", "no place on the map worked"
    end
    pins.at = ctx.now
    local ok, why = core.input.click("left", p.x, p.y)
    if not ok then return "running", "cannot click the map: " .. tostring(why) end
    core.log("Bot: story: clicked " .. p.to .. " " .. p.kind .. " at " .. p.x .. "," .. p.y)
    pins.clicked, pins.next = p.to, pins.next + 1
    return "running", "choosing " .. name
end

local function use_caravan(ctx, task)
    st.map_close_at = nil
    travel.panel_until = ctx.now + 5000
    if core.game_ui.is_open("world_map") == true then return choose_stop(ctx, task.data.to) end
    local clicked = st.pins and st.pins.clicked
    if clicked and gate_of(clicked) == false then return underway(ctx, clicked, "clicked, map closed") end
    st.pins = nil
    if st.table_sends >= TABLE_SENDS then
        st.table_sends = 0
        return "fail", "the desert map does not open"
    end
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "fail", "map table gone" end
    local res, why = ctx.act.interact(ctx, e, task.key, { retry_ms = 2500 })
    if res == "fail" then return "fail", why end
    if res == "sent" then st.table_sends += 1 end
    return "running", "opening the desert map"
end

function M.run(task, ctx)
    local step = M.current(ctx.now)
    if not step then return "done" end
    if task.kind == "dialog" then
        local busy, note = converse(ctx, step)
        if not busy then return "done" end
        return "running", note
    end
    if task.kind == "portal" then return open_portal(ctx, task) end
    if task.kind == "hop" then return run_hop(task, ctx) end
    if task.kind == "waypoint" then return use_way(ctx, task) end
    if task.kind == "caravan" then return use_caravan(ctx, task) end
    if task.kind == "strike" then return strike(ctx, task) end
    if task.kind == "climb" then return climb(ctx, task) end
    if task.kind == "goto" then
        local res, why = Move.to(ctx, task.cell, task.key, { near = task.data.near })
        if res == "fail" then return "fail", why end
        if res == "arrived" and task.data.tile then st.visited[task.data.tile] = true end
        if res == "arrived" and task.data.rest then st.rest[task.data.rest.id] = ctx.now + task.data.rest.ms end
        return "running", res == "arrived" and "waiting here" or Move.status
    end
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "done", "gone" end
    if task.kind == "fight" then return ctx.bot.by_id.clear.fight(task, ctx) end
    if task.kind == "item" then
        local res, why = ctx.act.pickup(ctx, e, task.key)
        if res == "fail" then return "fail", why end
        return "running", "picking it up"
    end
    local side = task.data and task.data.side
    if side then
        local res, why = Move.to(ctx, side, task.key .. ":side", { near = 3 })
        if res == "fail" then return "fail", why end
        if res ~= "arrived" then return "running", Move.status end
        if ctx.act.every("story_side", 2500, ctx.now) then ctx.act.send_interact(e) end
        return "running", task.kind == "talk" and "talking from here" or "using it from here"
    end
    local res, why = ctx.act.interact(ctx, e, task.key, { retry_ms = task.kind == "talk" and 2500 or 1200 })
    if res == "fail" then return "fail", why end
    if res == "sent" then
        local c = st.clicks[task.entity_id] or { n = 0 }
        c.n, c.at = c.n + 1, ctx.now
        st.clicks[task.entity_id] = c
    end
    return "running", task.kind == "talk" and "talking" or "using it"
end

local BRIEF_MS = 500
local brief = { at = -math.huge, row = nil }

local function option_of(step)
    for _, o in ipairs(step.option and act().options or {}) do
        if o.id == step.option then return o end
    end
    return nil
end

local function way_to(step)
    local area = core.object_manager.get_current_area()
    local here = area and area:get_id()
    if not here then return nil end
    if here == step.area then return "Here in " .. area_name(here) end
    local jump, path = M.route(here, step.area, st.unlocked or {})
    if jump then path = M.path(jump, step.area) end
    if not path then return "In " .. area_name(step.area) end
    local names = {}
    for i = jump and 1 or 2, #path do names[#names + 1] = area_name(path[i]) end
    return "Way: " .. table.concat(names, " > ")
end

local function after(index)
    local steps = act().steps
    local now = steps[index]
    for i = index + 1, #steps do
        local s = steps[i]
        if (s.option == nil or s.option ~= now.option) and M.open(s) then return s end
    end
    return nil
end

function M.brief(now)
    local step, index = M.current(now)
    if not step then return nil end
    if brief.row and brief.row.step == step and now - brief.at < BRIEF_MS then return brief.row end
    local done, total = M.progress(now)
    local o, nxt = option_of(step), after(index)
    brief.at = now
    brief.row = {
        step = step, side = step.option ~= nil, name = step.name, quest = o and o.label, reward = o and o.reward, way = way_to(step),
        next = nxt and nxt.name, next_side = nxt ~= nil and nxt.option ~= nil, count = (done + 1) .. " of " .. total,
    }
    return brief.row
end

local RETRY_CELLS = 25

function M.on_teleport()
    for _, list in ipairs({ Tasks.blacklist, Tasks.waiting, Tasks.path_fails, Tasks.failed }) do
        for key in pairs(list) do
            if key:find("^story:") or key:find("^transitions:") then list[key] = nil end
        end
    end
    st.goal, st.last, st.paused, st.shut = nil, nil, {}, {}
    Move.forget_regions()
end

function M.retry(ctx)
    local given_up = nil
    for key in pairs(Tasks.blacklist) do
        if key:find("^story:") and not key:find("^story:hunt:") then given_up = key break end
    end
    if not given_up then return false end
    core.log("Bot: story: trying " .. given_up:gsub("^story:", "") .. " again from another spot")
    M.on_teleport()
    local a = math.random() * math.pi * 2
    local cell = core.nav.find_walkable_cell(ctx.pos.x + math.cos(a) * RETRY_CELLS, ctx.pos.y + math.sin(a) * RETRY_CELLS, RETRY_CELLS, { reachable = true })
    if cell then Move.step(ctx, cell) end
    return true
end

function M.attach(b)
    bot = b
end

return M
