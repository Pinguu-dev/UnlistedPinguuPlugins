local Store = require("bot.store")

local EF = {}

EF.NAME = "Expedition Farmer"
EF.TEXT = "Progresses the Expedition quest line, then farms Expedition Logbook (or boss subarea) nodes: runs reachable targets, paths toward the closest one, expands the ocean with a logbook from the stash, or runs Ocean/Island maps to reveal one."
EF.KINGSMARCH = "MapUberBoss_FallenStar"
EF.MODES = { "Logbook Farming", "Expedition Boss Farming" }
EF.POLICIES = { "Actively Run", "Run If Needed", "Blacklist" }

local QUEST = "EndgameLeagueExpedition"
local LOGBOOK_ID = "Metadata/Items/Expedition/Expedition2Logbook"
local LOGBOOK_PREFIX = "ExpeditionLogBook"
local SUBAREA_PREFIX = "ExpeditionSubArea"
local OCEAN_SETTLE_MS = 15000
local OCEAN_REVEAL_MS = 15000
local OCEAN_CLICK_MS = 1000
local SAGA_TOGGLE_MS = 5000
local SAGA_USE_MS = 600
local KM_IDLE_SCANS = 3
local KM_MIN_MS = 5000

local DANNIG = "Metadata/NPC/League/Expedition/DannigRuinedKingsmarch"
local MAKORU_KM = "Metadata/NPC/League/Expedition/MakoruRuinedKingsmarch_"
local GWENNEN_KM = "Metadata/NPC/League/Expedition/GwennenRuinedKingsmarch"
local ROG_KM = "Metadata/NPC/League/Expedition/RogRuinedKingsmarch"
local MAKORU_TOWN = "Metadata/NPC/Four_Act4/LilyRothsCrew/BoatCaptainFemaleEndgameTown"
local BRAWN = "Metadata/NPC/Four_Endgame/LilyRothsCrewBrawnFallenStar"
local BARRIER = "Metadata/Monsters/CyclopsSpiderBoss/Objects/BarrierKeyHole"
local CYCLOPS_AO = "Metadata/Monsters/CyclopsSpiderBoss/CyclopsSpiderBoss.ao"
local QUEST_ITEMS = "Metadata/Items/QuestItems/Gallows/Endgame/"
local BARRIER_DISTANCE = 30
local BARRIER_KEY = QUEST_ITEMS .. "ExpeditionPinnacleKeyQuest"
local BARRIER_TRIES = 15

local LOGBOOK_STATES = { [27] = true, [42] = true, [57] = true, [77] = true }
local BARRIER_STATES = { [6] = true, [7] = true }
local MAKORU_STATES = { [5] = true, [8] = true, [11] = true }
local ZIGGURAT_MIN, ZIGGURAT_MAX = 82, 83
local BOSS_HUNT = { { 20, 26 }, { 35, 41 }, { 50, 56 }, { 66, 76 } }
local CYCLES = {
    { min = 9, max = 9, take = { [9] = true }, item = QUEST_ITEMS .. "ExpeditionPinnacleKeyQuest", reward = { "The Triskelion Reforged", "Take the Triskelion Reforged" }, npc = DANNIG },
    { min = 10, max = 19, take = { [13] = true, [18] = true }, item = QUEST_ITEMS .. "ExpeditionPinnacleKeyShardQuest", reward = { "Recover Shattered Triskelion" }, npc = DANNIG },
    { min = 28, max = 34, take = { [28] = true }, item = QUEST_ITEMS .. "ExpeditionQuestLogbook4", reward = { "Olroth's Logbook" }, npc = DANNIG },
    { min = 43, max = 49, take = { [43] = true }, item = QUEST_ITEMS .. "ExpeditionQuestLogbook3", reward = { "Uhtred's Logbook" }, npc = ROG_KM },
    { min = 58, max = 65, take = { [59] = true }, item = QUEST_ITEMS .. "ExpeditionQuestLogbook2", reward = { "Vorana's Logbook" }, npc = GWENNEN_KM },
    { min = 78, max = 81, take = { [78] = true }, item = QUEST_ITEMS .. "ExpeditionQuestLogbook1", reward = { "Makoru's Logbook" }, npc = MAKORU_KM },
}
local KM_SEL = { key = "passive:AtlasKingsmarch", test = function(r) return r.passive_key == "AtlasKingsmarch" end }

local qcache = { at = -math.huge, s = nil }
local settle = { start = nil, seen = -math.huge, centered = false }
local pending_quest = false
local oc = nil
local km = { key = nil, idle = 0, busy = nil }
local last = { why = nil, stage = nil }
local barrier = { tries = 0 }
local skip_quest = false
local reentered, reentered_map = nil, nil

local function words(text)
    local out = {}
    for part in string.gmatch(text or "", "[^,]+") do
        local w = part:gsub("^%s+", ""):gsub("%s+$", "")
        if w ~= "" then out[#out + 1] = w end
    end
    return out
end

function EF.quest()
    local now = core.get_update_time()
    if now - qcache.at < 1000 then return qcache.s end
    local ok, s = pcall(core.quests.get_state, QUEST)
    qcache = { at = now, s = (ok and type(s) == "table") and s or nil }
    return qcache.s
end

function EF.quest_state()
    local s = EF.quest()
    return s and tonumber(s.order) or nil
end

function EF.questline_active(mc)
    if mc.exp_auto_quest == false or skip_quest then return false end
    local s = EF.quest()
    if not s or s.complete == true then return false end
    local o = tonumber(s.order)
    return o ~= nil and o >= 1
end

local function in_ranges(v, ranges)
    for _, r in ipairs(ranges) do
        if v >= r[1] and v <= r[2] then return true end
    end
    return false
end

local function is_boss_hunt(o) return o ~= nil and in_ranges(o, BOSS_HUNT) end
local function is_ziggurat(o) return o ~= nil and o >= ZIGGURAT_MIN and o <= ZIGGURAT_MAX end

local function cycle_of(o)
    if o == nil or MAKORU_STATES[o] then return nil end
    for _, c in ipairs(CYCLES) do
        if o >= c.min and o <= c.max then return c end
    end
    return nil
end

local function area(n) return tostring(n.area or "") end
local function is_main(n) return area(n):find(LOGBOOK_PREFIX, 1, true) == 1 end
local function is_sub(n) return area(n):find(SUBAREA_PREFIX, 1, true) == 1 end
local function is_map(n) return area(n):match("^Map") ~= nil end
local function is_km(n) return area(n) == EF.KINGSMARCH end
local function st_of(n) return n.state or {} end

function EF.is_grand(n)
    if is_main(n) then return true end
    for _, c in ipairs(n.content or {}) do
        if c == "GrandExpedition" then return true end
    end
    return false
end
local function tier_ok(n, tier) return (tonumber(n.required_tier) or 0) <= tier end

local function unlock_ok(n, H)
    if st_of(n).unlock_met == false then return false end
    if H and H.quest_ok then
        local ok, v = pcall(H.quest_ok, n)
        if ok and v == false then return false end
    end
    return true
end

local function runnable(n, tier, blacklist)
    local s = st_of(n)
    local e = tostring(s.pin_state or ""):lower()
    return (e == "available" or e == "failed") and s.traversable == true and not s.in_progress and not s.completed
        and not blacklist[n.id] and tier_ok(n, tier)
end

local function heap_push(h, item, pri)
    h[#h + 1] = { item = item, pri = pri }
    local i = #h
    while i > 1 do
        local p = math.floor(i / 2)
        if h[p].pri <= h[i].pri then break end
        h[p], h[i] = h[i], h[p]
        i = p
    end
end

local function heap_pop(h)
    local top = h[1]
    local tail = table.remove(h)
    if #h > 0 then
        h[1] = tail
        local i = 1
        while true do
            local l, r, m = i * 2, i * 2 + 1, i
            if l <= #h and h[l].pri < h[m].pri then m = l end
            if r <= #h and h[r].pri < h[m].pri then m = r end
            if m == i then break end
            h[m], h[i] = h[i], h[m]
            i = m
        end
    end
    return top.item, top.pri
end

local function nearest(frontier, is_target, is_hop, cost, by_id, blacklist)
    local dist, prev, done, heap = {}, {}, {}, {}
    for _, n in ipairs(frontier) do
        local c = cost(n)
        if dist[n.id] == nil or c < dist[n.id] then
            dist[n.id] = c
            heap_push(heap, n.id, c)
        end
    end
    while #heap > 0 do
        local id, d = heap_pop(heap)
        if not done[id] and d <= dist[id] then
            done[id] = true
            local n = by_id[id]
            if n and is_target(n) then
                local hop = id
                while prev[hop] ~= nil do hop = prev[hop] end
                return by_id[hop], n, d
            end
            for _, c in ipairs((n and n.connections) or {}) do
                local m = by_id[c]
                if m and not done[c] and not blacklist[c] and (is_target(m) or is_hop(m)) then
                    local nd = d + cost(m)
                    if dist[c] == nil or nd < dist[c] then
                        dist[c] = nd
                        prev[c] = id
                        heap_push(heap, c, nd)
                    end
                end
            end
        end
    end
    return nil
end

local function node_name(n)
    return tostring(n.area_name or n.area or n.id)
end

local function find_runnable(q, nodes, by_id, tier, blacklist)
    local frontier, werr = {}, nil
    for _, n in ipairs(nodes) do
        local s = st_of(n)
        local trav = s.traversable == true
        if trav and not s.in_progress and q.target(n) then
            if tier_ok(n, tier) then return n, nil, n, 0 end
            local need = tostring(math.max(1, tonumber(n.required_tier) or 1))
            werr = werr or ("The waystone (T" .. tostring(tier) .. ") is below the tier the " .. q.what(n) .. " node '" .. area(n) .. "' needs (T" .. need .. "); stash a waystone of at least T" .. need .. " or check the waystone specs.")
        end
        if q.hop(n) and runnable(n, tier, blacklist) then frontier[#frontier + 1] = n end
    end
    local hop, target, weight = nearest(frontier, function(n) return q.target(n) and st_of(n).traversable ~= true end, q.hop, q.cost, by_id, blacklist)
    if hop then return hop, nil, target, weight end
    return nil, werr
end

local function loading(H, nodes, now, sel)
    local count = #nodes
    if H.load_pending(count, now) then return true end
    if sel and H.load_static and H.load_static(sel, nodes, count, now) then return true end
    return H.load_all(nodes, count, now) == true
end

local function cost_fn(mc)
    local attempted = tonumber(mc.attempted_cost) or 1.5
    return function(n) return st_of(n).attempted and attempted or 1 end
end

local function config(mc)
    return {
        boss = mc.exp_mode == EF.MODES[2],
        policy = mc.exp_subarea_policy or EF.POLICIES[2],
    }
end

local function is_target_node(n, cfg)
    if cfg.boss then return is_sub(n) end
    if is_main(n) then return true end
    return cfg.policy == EF.POLICIES[1] and is_sub(n)
end

local function is_path_hop(n, cfg, tier, blacklist)
    if blacklist[n.id] or not tier_ok(n, tier) then return false end
    if is_map(n) then
        if is_km(n) and cfg.boss then return false end
        return true
    end
    if is_sub(n) then
        if cfg.boss or cfg.policy == EF.POLICIES[3] then return false end
        return true
    end
    return false
end

local function is_ocean_map(n, tier)
    if not is_map(n) or not tier_ok(n, tier) then return false end
    local b = tostring(n.biome_id or "")
    if b == "Island" or b == "Ocean" then return true end
    local low = (b .. " " .. tostring(n.biome or "")):lower()
    return low:find("ocean", 1, true) ~= nil or low:find("island", 1, true) ~= nil
end

local function target_label(n, cfg)
    if cfg.boss or is_sub(n) then return "Expedition subarea" end
    return "Expedition Logbook"
end

local function result(pick, target, label)
    if not pick then return nil end
    if target and target.id ~= pick.id then
        return pick, label .. ": on the way to " .. node_name(target)
    end
    return pick, label .. ": " .. node_name(pick)
end

local function region_actions(visible)
    local ok, list = pcall(core.endgame.get_region_actions, visible and { visible = true } or nil)
    if not ok or type(list) ~= "table" then return {} end
    local out = {}
    for _, a in ipairs(list) do
        local ocean = a.id == "Ocean" or type(a.rumours) == "table" or (a.id == nil and tostring(a.text or ""):lower():find("expedition", 1, true) ~= nil)
        if ocean then out[#out + 1] = a end
    end
    return out
end

local function usable_ocean()
    local out = {}
    for _, a in ipairs(region_actions(true)) do
        if a.visible ~= false and a.action ~= nil then out[#out + 1] = a end
    end
    return out
end

local function center_on_current()
    local okH, here = pcall(core.endgame.get_current_node)
    if not okH or type(here) ~= "table" then return end
    pcall(core.endgame.center_camera, here.id or { x = here.x, y = here.y })
end

local function observe_ocean(now)
    if now - settle.seen > 5000 then settle.start, settle.centered = nil, false end
    settle.seen = now
    if not settle.centered then
        settle.centered = true
        center_on_current()
    end
    if #region_actions(true) > 0 then return "visible" end
    if settle.start == nil then
        settle.start = now
        return "waiting"
    end
    if now - settle.start < OCEAN_SETTLE_MS then return "waiting" end
    return "none"
end

local function ocean(quest, why)
    pending_quest = quest
    settle.start, settle.centered = nil, false
    return nil, why, "ocean"
end

local function index(nodes)
    local by_id = {}
    for _, n in ipairs(nodes) do by_id[n.id] = n end
    return by_id
end

local function completed_map_neighbor(n, by_id)
    for _, c in ipairs(n.connections or {}) do
        local m = by_id[c]
        if m and is_map(m) and st_of(m).completed then return true end
    end
    return false
end

local function kingsmarch(mc, nodes, by_id, tier, blacklist, now, H)
    local cost = cost_fn(mc)
    local function allowed(n) return is_map(n) and tier_ok(n, tier) and not blacklist[n.id] end
    local function activatable(n) return unlock_ok(n, H) and completed_map_neighbor(n, by_id) end
    local reachable = false
    for _, n in ipairs(nodes) do
        if is_km(n) and not st_of(n).failed and allowed(n) and activatable(n) then reachable = true end
    end
    if (mc.exp_load_until_found == false or not reachable) and loading(H, nodes, now, KM_SEL) then
        return nil, "Expedition quest: loading the Atlas towards the Ruins of Kingsmarch", "wait"
    end
    local targets, any = {}, false
    for _, n in ipairs(nodes) do
        if is_km(n) and allowed(n) then
            if activatable(n) then return n, "Expedition quest: the Ruins of Kingsmarch" end
            targets[n.id] = true
            any = true
        end
    end
    if any then
        local frontier = {}
        for _, n in ipairs(nodes) do
            if not is_km(n) and allowed(n) and runnable(n, tier, blacklist) and unlock_ok(n, H) then frontier[#frontier + 1] = n end
        end
        local hop, target = nearest(frontier, function(n) return targets[n.id] == true end, allowed, cost, by_id, blacklist)
        if hop then return result(hop, target, "Expedition quest") end
    end
    local best, bd = nil, -1
    for _, n in ipairs(nodes) do
        if not is_km(n) and allowed(n) and runnable(n, tier, blacklist) and unlock_ok(n, H) then
            local d = math.sqrt((n.x or 0) ^ 2 + (n.y or 0) ^ 2)
            if d > bd then best, bd = n, d end
        end
    end
    if best then return best, "Expedition quest: no path to the Ruins of Kingsmarch, running the farthest map " .. node_name(best) end
    return nil, "Expedition quest: no more Atlas nodes to run towards the Ruins of Kingsmarch", "stop"
end

local function boss_hunt(mc, nodes, by_id, tier, blacklist, now, H)
    local q = {
        target = function(n)
            return is_sub(n) and not st_of(n).completed and not blacklist[n.id] and unlock_ok(n, H)
        end,
        hop = function(n)
            if blacklist[n.id] or not tier_ok(n, tier) or not unlock_ok(n, H) then return false end
            if is_map(n) then return not is_km(n) end
            return is_sub(n) or is_main(n)
        end,
        cost = cost_fn(mc),
        what = function() return "Expedition subarea" end,
    }
    local node, werr, target = find_runnable(q, nodes, by_id, tier, blacklist)
    if (node == nil or mc.exp_load_until_found == false) and loading(H, nodes, now) then
        return nil, "Expedition quest: loading more Atlas nodes", "wait"
    end
    if node then return result(node, target, "Expedition quest boss hunt") end
    if werr then return nil, werr, "stop" end
    return nil, "Expedition quest: no runnable Atlas path to an Expedition subarea (none traversable or reachable with the waystone and map filter)", "stop"
end

local function questline(mc, nodes, by_id, tier, blacklist, now, H)
    local o = EF.quest_state()
    if is_ziggurat(o) then
        return nil, "Expedition quest: travel to the Ziggurat Refuge and talk to Farrow (not automated)", "stop"
    end
    if LOGBOOK_STATES[o] then return ocean(true, "Expedition quest: using the quest logbook on the Atlas ocean") end
    if is_boss_hunt(o) then return boss_hunt(mc, nodes, by_id, tier, blacklist, now, H) end
    return kingsmarch(mc, nodes, by_id, tier, blacklist, now, H)
end

local function farming(mc, nodes, by_id, tier, blacklist, now, H)
    local cfg = config(mc)
    if mc.exp_force_extend == true then return ocean(false, "Expedition Farmer: extending the ocean (forced)") end
    local q = {
        target = function(n)
            return is_target_node(n, cfg) and not st_of(n).completed and not blacklist[n.id] and unlock_ok(n, H)
        end,
        hop = function(n) return is_path_hop(n, cfg, tier, blacklist) and unlock_ok(n, H) end,
        cost = cost_fn(mc),
        what = function(n) return target_label(n, cfg) end,
    }
    local node, werr, target = find_runnable(q, nodes, by_id, tier, blacklist)
    if (node == nil or mc.exp_load_until_found == false) and loading(H, nodes, now) then
        return nil, "Expedition Farmer: loading more Atlas nodes", "wait"
    end
    if node then return result(node, target, target and target_label(target, cfg) or "Expedition") end
    if werr then return nil, werr, "stop" end
    local seen = observe_ocean(now)
    if seen == "waiting" then return nil, "Expedition Farmer: waiting for ocean action buttons to settle", "wait" end
    if seen == "visible" then return ocean(false, "Expedition Farmer: expanding the ocean with a logbook") end
    local mq = {
        target = function(n)
            return is_ocean_map(n, tier) and not st_of(n).completed and not blacklist[n.id] and unlock_ok(n, H)
        end,
        hop = q.hop,
        cost = q.cost,
        what = function() return "Ocean/Island map" end,
    }
    local mnode, merr, mtarget = find_runnable(mq, nodes, by_id, tier, blacklist)
    if mnode then return result(mnode, mtarget, "Ocean/Island map") end
    if merr then return nil, merr, "stop" end
    return nil, "Expedition Farmer is stuck: no runnable Expedition target, no visible ocean action button and no reachable Ocean or Island map to reveal one. Stash Expedition Logbooks or waystones, or widen the map filter.", "stop"
end

function EF.choose(mc, nodes, tier, blacklist, now, H)
    tier = tonumber(tier) or 16
    blacklist = blacklist or {}
    local by_id = index(nodes)
    local quest = EF.questline_active(mc)
    last.stage = quest and "Quest Line" or "Farming"
    local pick, why, mode
    if quest then
        pick, why, mode = questline(mc, nodes, by_id, tier, blacklist, now, H)
    else
        pick, why, mode = farming(mc, nodes, by_id, tier, blacklist, now, H)
    end
    last.why = why
    if pick then settle.start, settle.centered = nil, false end
    return pick, why, mode
end

function EF.no_waystone(mc, node)
    return mc ~= nil and mc.strategy == EF.NAME and node ~= nil and node.area == EF.KINGSMARCH
end

local function tab_names(D, text, any)
    if any then return D.all_tab_names(function(t) return not t.remove_only end) end
    return D.list_of(text)
end

local function logbook_row(rows)
    for _, row in ipairs(rows or {}) do
        if row.id == LOGBOOK_ID then return row end
    end
    return nil
end

local function ensure_logbook(ctx, mc, D)
    if logbook_row(D.main_rows(ctx)) then return nil end
    local tabs = tab_names(D, mc.exp_logbook_tabs, mc.exp_logbook_any == true)
    if #tabs == 0 then return "fail", "No logbook stash tabs configured." end
    local open, note = D.open_stash(ctx)
    if not open then return "running", note end
    local r, n = D.ensure_tabs(ctx, tabs, "logbook")
    if r then return r, n end
    for _, s in ipairs((D.loaded_rows(tabs))) do
        if s.row.id == LOGBOOK_ID then
            if not ctx.act.has_room(s.row.w, s.row.h) then return "fail", "No inventory space for an Expedition Logbook" end
            if ctx.act.every("ef_logbook_withdraw", 700, ctx.now) then
                local res, why = D.withdraw_from(s.row, s.tab)
                if not res then core.log("Bot: logbook withdraw refused: " .. tostring(why)) end
            end
            return "running", "withdrawing an Expedition Logbook from " .. D.tab_label(s.tab)
        end
    end
    local names = {}
    for i, t in ipairs(tabs) do names[i] = tostring(t) end
    return "fail", "No Expedition Logbook found in stash tabs: " .. table.concat(names, ", ")
end

local function saga_row(D, rows, name)
    local keep = nil
    for _, row in ipairs(rows or {}) do
        if D.base_of(row) == name or row.name == name then
            if keep == nil or (row.toggled == true and keep.toggled ~= true) then keep = row end
        end
    end
    return keep
end

local function ensure_sagas(ctx, mc, D)
    local names = words(mc.exp_sagas)
    if #names == 0 then return nil end
    local optional = mc.exp_sagas_optional == true
    oc.saga_skip = oc.saga_skip or {}
    oc.saga_at = oc.saga_at or {}
    local rows = D.main_rows(ctx)
    for _, name in ipairs(names) do
        if not oc.saga_skip[name] then
            local row = saga_row(D, rows, name)
            if row == nil then
                oc.saga_at[name] = nil
                local tabs = tab_names(D, mc.exp_saga_tabs, mc.exp_saga_any == true)
                if #tabs == 0 then
                    if not optional then return "fail", "No saga stash tabs configured (required Saga: " .. name .. ")" end
                    oc.saga_skip[name] = true
                else
                    local open, note = D.open_stash(ctx)
                    if not open then return "running", note end
                    local r, n = D.ensure_tabs(ctx, tabs, "saga")
                    if r then return r, n end
                    local found = nil
                    for _, s in ipairs((D.loaded_rows(tabs))) do
                        if D.base_of(s.row) == name or s.row.name == name then found = s end
                    end
                    if not found then
                        if not optional then return "fail", "Required Saga not found in saga stash tabs (" .. name .. ")" end
                        oc.saga_skip[name] = true
                    elseif not ctx.act.has_room(found.row.w, found.row.h) then
                        if not optional then return "fail", "Cannot fit Saga in inventory: " .. name end
                        oc.saga_skip[name] = true
                    else
                        if ctx.act.every("ef_saga_withdraw", 700, ctx.now) then
                            local res, why = D.withdraw_from(found.row, found.tab)
                            if not res then core.log("Bot: saga withdraw refused: " .. tostring(why)) end
                        end
                        return "running", "withdrawing saga " .. name
                    end
                end
            elseif row.toggled ~= true then
                oc.saga_at[name] = oc.saga_at[name] or ctx.now
                if ctx.now - oc.saga_at[name] > SAGA_TOGGLE_MS then
                    if not optional then return "fail", "Saga could not be activated: " .. name end
                    oc.saga_skip[name] = true
                else
                    if ctx.act.every("ef_saga_use", SAGA_USE_MS, ctx.now) then
                        local r, why = core.inventory.use("main", row)
                        if not r then core.log("Bot: saga toggle refused: " .. tostring(why)) end
                    end
                    return "running", "toggling saga " .. name
                end
            end
        end
    end
    return nil
end

function EF.ocean_begin(now)
    oc = { at = now, quest = pending_quest }
end

function EF.ocean_step(ctx, mc, D)
    if not oc then EF.ocean_begin(ctx.now) end
    if oc.clicked then
        local still = false
        if core.endgame.is_open() == true then
            for _, a in ipairs(usable_ocean()) do
                if a.x == oc.clicked.x and a.y == oc.clicked.y and a.action == oc.clicked.action then still = true end
            end
        end
        if not still or ctx.now - oc.clicked.at > OCEAN_REVEAL_MS then
            oc = nil
            return "done", "ocean action used"
        end
        return "running", "waiting for the ocean to reveal"
    end
    if not oc.quest then
        local r, note = ensure_logbook(ctx, mc, D)
        if r then return r, note end
        local r2, note2 = ensure_sagas(ctx, mc, D)
        if r2 then return r2, note2 end
    end
    if D.stash_open() then
        ctx.act.close_panels(ctx.now)
        return "running", "closing the stash"
    end
    if core.endgame.is_open() ~= true then
        local dev = core.endgame.get_map_device()
        if not dev then return "fail", "no map device in this area" end
        ctx.act.interact(ctx, dev, "map_device", { retry_ms = 1500 })
        return "running", "opening the map device for the ocean"
    end
    local list = usable_ocean()
    if #list == 0 then
        oc.empty_at = oc.empty_at or ctx.now
        if ctx.act.every("ef_ocean_load", 3000, ctx.now) then
            center_on_current()
            pcall(core.endgame.load_tiles)
        end
        if ctx.now - oc.empty_at > OCEAN_SETTLE_MS then
            if oc.quest then return "fail", "Expedition quest: no usable ocean action button for the quest logbook" end
            return "fail", "Withdrew an Expedition Logbook but no ocean action button became usable"
        end
        return "running", "loading the Atlas until an ocean action is usable"
    end
    oc.empty_at = nil
    local b = list[1]
    local label = tostring(b.text or "Expedition logbook") .. " at " .. tostring(b.x) .. "," .. tostring(b.y)
    if ctx.act.every("ef_ocean_click", OCEAN_CLICK_MS, ctx.now) then
        local okA, r, why = pcall(core.endgame.node_action, b.x, b.y, b.action)
        if okA and type(r) == "table" and r.sent ~= false then
            oc.clicked = { x = b.x, y = b.y, action = b.action, at = ctx.now }
            if mc.exp_force_extend == true then
                mc.exp_force_extend = false
                Store.touch()
            end
            ctx.event("used " .. label)
            return "running", "used " .. label
        end
        ctx.log_once("ef ocean " .. tostring(why), "Bot: ocean action refused: " .. tostring(okA and why or r))
    end
    return "running", "using " .. label
end

local function in_kingsmarch(ctx)
    return tostring(ctx.area:get_id() or "") == EF.KINGSMARCH
end

local function quest_npc(S, out, fallback)
    for _, e in ipairs(S.ents({ kind = "npc", max_distance = 600 })) do
        if S.targetable(e) and S.has_quest(e) then
            S.use(out, e, "Talking to " .. tostring(e:get_name() or "the quest NPC"), { talk = true })
            return true
        end
    end
    local q = EF.quest()
    local text = tostring(q and (q.message or q.text) or ""):lower()
    local wanted = text:match("^speak to (.+)") or text:match("^speak with (.+)") or text:match("^talk to (.+)")
    for _, e in ipairs(S.ents({ kind = "npc", max_distance = 600 })) do
        local name = tostring(e:get_name() or "")
        local hit = false
        if wanted then
            hit = name ~= "" and wanted:find(name:lower(), 1, true) ~= nil
        elseif fallback then
            hit = tostring(e:get_path() or ""):find(fallback, 1, true) ~= nil
        end
        if hit and S.targetable(e) then
            S.use(out, e, "Talking to " .. name, { talk = true })
            return true
        end
    end
    return false
end

local function talk_to(S, out, path, label, choice, walk)
    for _, e in ipairs(S.by_path(path, { range = 600 })) do
        local p = e:get_position()
        if p and (S.reachable(p, 3) or S.near(e) <= 20) then
            S.use(out, e, label, { talk = true, choice = choice })
            return true
        end
        if walk and p then
            S.live(out, "km_walk_" .. tostring(e:get_id()), S.nav_of(e), "Walking to " .. tostring(e:get_name() or "the NPC"), 3)
            return true
        end
        return false
    end
    return false
end

local function take_reward(ctx, S, out, item)
    local ok, win = pcall(core.quests.get_reward_window)
    if not ok or type(win) ~= "table" then return false end
    for _, it in ipairs(win.items or {}) do
        if it.id == item then
            if ctx.act.every("ef_take_reward", 1000, ctx.now) then
                local okT, r, why = pcall(core.quests.take_reward, it.id)
                if not (okT and r) then ctx.log_once("ef reward " .. tostring(why), "Bot: taking the quest item refused: " .. tostring(okT and why or r)) end
            end
            S.hold(ctx, out, "km_reward", "Taking the quest item")
            return true
        end
    end
    return false
end

local function first_by_path(S, path)
    return S.by_path(path, { range = 600 })[1]
end

local function key_row(inventory)
    for _, row in ipairs(core.inventory.get_item_rows(inventory) or {}) do
        if row.id == BARRIER_KEY then return row end
    end
    return nil
end

local function barrier_filled(b)
    local ok, rec = pcall(core.league.abyss.get_skull, b)
    local slot = ok and type(rec) == "table" and rec.slots and rec.slots[1]
    return slot and slot.filled == true or false
end

local function barrier_step(ctx, b)
    local held, stored = key_row("cursor"), key_row("main")
    local okR, rec, whyR = pcall(core.league.abyss.get_skull, b)
    if not okR or type(rec) ~= "table" then whyR = okR and whyR or rec; rec = {} end
    local slot = rec.slots and rec.slots[1]
    local filled = slot ~= nil and slot.filled == true
    if barrier.tries >= BARRIER_TRIES or not (held or stored or filled) and barrier.tries == 0 then
        if held then
            local at = core.inventory.find_space(held.w or 1, held.h or 1, "main")
            if at then core.inventory.place("main", at.x, at.y) end
        end
        skip_quest = true
        ctx.event("the barrier did not take the Triskelion Flame, skipping the Expedition quest and farming")
        return false
    end
    barrier.tries = barrier.tries + 1
    local what, okS, r, why = "reading the socket", false, whyR, nil
    if filled then
        what = "activating the barrier"
        okS, r, why = pcall(core.world.activate_receptacle, b)
    elseif slot and held then
        what = "socketing the key"
        okS, r, why = pcall(core.world.socket_receptacle, b, slot.index)
    elseif slot and stored then
        what = "taking the key"
        okS, r, why = pcall(core.inventory.lift, "main", stored)
    end
    core.log("Bot: barrier try " .. barrier.tries .. ": " .. what .. " -> " .. (okS and type(r) == "table" and "sent" or tostring(okS and why or r)))
    return true
end

local function km_handlers(ctx, out, S, o)
    if o == nil or is_ziggurat(o) or LOGBOOK_STATES[o] then return false end
    for _, boss in ipairs(S.by_ao(CYCLOPS_AO, { kind = "monster", range = 600 })) do
        local p = boss:is_alive() and S.targetable(boss) and boss:get_position()
        if p and S.reachable(p, 3) then
            S.fight(ctx, out, "km_cyclops", boss, "Killing the barrier guardian")
            return true
        end
    end
    local gate = first_by_path(S, BARRIER)
    if gate and barrier_filled(gate) and S.state_num(gate, "barrier_down") ~= 1 then
        if S.dist(ctx, gate) > BARRIER_DISTANCE then
            S.live(out, "km_barrier_walk", S.nav_of(gate), "Walking to the barrier", BARRIER_DISTANCE * 0.5)
            return true
        end
        if S.state_num(gate, "activated") == 1 then
            S.hold(ctx, out, "km_barrier_anim", "Waiting for the barrier animation")
            return true
        end
        if not skip_quest then
            if ctx.act.every("ef_barrier_key", 800, ctx.now) and not barrier_step(ctx, gate) then return false end
            S.hold(ctx, out, "km_barrier_key", "Activating the barrier")
            return true
        end
    end
    if o == 1 then
        if talk_to(S, out, DANNIG, "Talking to Dannig", nil, false) then return true end
        return talk_to(S, out, BRAWN, "Talking to Brawn (Return to Ship)", "Return to Ship", true)
    end
    if o == 2 then return quest_npc(S, out, DANNIG) end
    if o == 3 or o == 4 then
        local b = first_by_path(S, BARRIER)
        if not b then return false end
        local down = S.state_num(b, "barrier_down")
        if S.state_num(b, "activated") == 1 and down == 0 then
            S.hold(ctx, out, "km_barrier_anim", "Waiting for the barrier animation")
            return true
        end
        do
            for _, boss in ipairs(S.by_ao(CYCLOPS_AO, { kind = "monster", range = 600 })) do
                if boss:is_alive() then
                    local p = boss:get_position()
                    if p and S.reachable(p, 3) then
                        S.fight(ctx, out, "km_cyclops", boss, "Killing the barrier guardian")
                    else
                        S.live(out, "km_cyclops_walk", S.nav_of(boss), "Walking to the barrier guardian", 6)
                    end
                    return true
                end
            end
        end
        return false
    end
    if MAKORU_STATES[o] then
        return talk_to(S, out, MAKORU_TOWN, "Talking to Makoru (Verisium Crater)", "Travel to the Verisium Crater", true)
    end
    if BARRIER_STATES[o] then
        local b = first_by_path(S, BARRIER)
        if not b then return false end
        local p = b:get_position()
        if p and S.dist(ctx, b) > BARRIER_DISTANCE then
            S.live(out, "km_barrier_walk", S.nav_of(b), "Walking to the barrier", BARRIER_DISTANCE * 0.5)
            return true
        end
        if S.state_num(b, "activated") == 1 then
            S.hold(ctx, out, "km_barrier_anim", "Waiting for the barrier animation")
            return true
        end
        if ctx.act.every("ef_barrier_key", 800, ctx.now) and not barrier_step(ctx, b) then return false end
        S.hold(ctx, out, "km_barrier_key", "Placing the Triskelion Flame into the Barrier")
        return true
    end
    local c = cycle_of(o)
    if c then
        if c.take[o] then
            if take_reward(ctx, S, out, c.item) then return true end
            return talk_to(S, out, c.npc, "Asking for " .. c.reward[1], c.reward, true)
        end
        return quest_npc(S, out, c.npc)
    end
    if is_boss_hunt(o) then return quest_npc(S, out) end
    return false
end

function EF.kingsmarch_done()
    if skip_quest then return true end
    local mc = Store.module("device")
    if mc.strategy ~= EF.NAME or not EF.questline_active(mc) then return false end
    local o = EF.quest_state()
    return o ~= nil and (LOGBOOK_STATES[o] or is_ziggurat(o) or is_boss_hunt(o)) and true or false
end

function EF.searching(ctx)
    if not in_kingsmarch(ctx) or not EF.quest_only(EF.KINGSMARCH) or EF.kingsmarch_done() then return false end
    return km.key == (ctx.map and ctx.map.started or ctx.area:get_id()) and km.idle >= KM_IDLE_SCANS
end

function EF.no_clearing(area_id)
    local id = tostring(area_id or "")
    return id:find(LOGBOOK_PREFIX, 1, true) == 1 or EF.quest_only(id)
end

function EF.quest_only(area_id)
    if area_id ~= EF.KINGSMARCH then return false end
    local mc = Store.module("device")
    return mc.strategy == EF.NAME and EF.questline_active(mc)
end

function EF.kingsmarch(ctx, out, S)
    if not in_kingsmarch(ctx) then return end
    local mc = Store.module("device")
    local key = ctx.map and ctx.map.started or ctx.area:get_id()
    if km.key ~= key then km = { key = key, idle = 0, busy = nil } end
    if mc.strategy ~= EF.NAME or not EF.questline_active(mc) then
        km.idle = km.idle + 1
        return
    end
    local before = #out
    local ok, err = pcall(km_handlers, ctx, out, S, EF.quest_state())
    if not ok then ctx.log_once("ef kingsmarch", "Bot: Kingsmarch quest logic error: " .. tostring(err)) end
    if #out > before then
        km.idle = 0
        km.busy = out[#out].label
    else
        km.idle = km.idle + 1
        km.busy = nil
    end
end

function EF.at_barrier(ctx)
    if not in_kingsmarch(ctx) or not EF.quest_only(EF.KINGSMARCH) then return false end
    local o = EF.quest_state()
    return o ~= nil and o >= 3 and o <= 7
end

function EF.want_exit(ctx)
    local mc = Store.module("device")
    if mc.strategy ~= EF.NAME then return nil end
    local id = tostring(ctx.area:get_id() or "")
    local km_here = id == EF.KINGSMARCH
    if not (km_here or id:find(LOGBOOK_PREFIX, 1, true) == 1 or id:find(SUBAREA_PREFIX, 1, true) == 1) then return nil end
    local m = ctx.map
    if mc.exp_use_time_limit ~= false and not EF.at_barrier(ctx) and m and m.started then
        local limit = tonumber(mc.exp_time_limit) or 10
        if limit > 0 and (ctx.now - m.started) / 1000 > limit * 60 then return "time limit (Expedition)" end
    end
    if km_here and m and m.started and km.key == m.started and km.idle >= KM_IDLE_SCANS and ctx.now - m.started > KM_MIN_MS then
        if not EF.searching(ctx) then return "Kingsmarch: nothing left to do for the quest" end
        local clear = ctx.bot.by_id.clear
        if clear and clear.explore_exhausted() then
            local s = EF.quest()
            if reentered ~= EF.quest_state() or reentered_map == m.started then
                reentered, reentered_map = EF.quest_state(), m.started
                return "Kingsmarch: quest target not in this part, entering again"
            end
            ctx.bot.stop("Expedition quest: the target of this step was not found in the Ruins of Kingsmarch (" .. tostring(s and (s.message or s.text) or "?") .. ")")
        end
    end
    return nil
end

function EF.status()
    local s = EF.quest()
    return {
        stage = last.stage,
        why = last.why,
        quest_order = s and s.order or nil,
        quest_text = s and (s.message or s.text) or nil,
        quest_complete = s and s.complete or nil,
        kingsmarch = km.busy,
    }
end

function EF.reset()
    qcache = { at = -math.huge, s = nil }
    settle = { start = nil, seen = -math.huge, centered = false }
    oc = nil
    pending_quest = false
    barrier = { tries = 0 }
    skip_quest = false
    reentered, reentered_map = nil, nil
end

EF.LOGBOOK_ID = LOGBOOK_ID

return EF
