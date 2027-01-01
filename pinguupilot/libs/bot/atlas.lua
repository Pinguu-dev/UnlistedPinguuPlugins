local P = require("bot.progression")
local Store = require("bot.store")
local Hideouts = require("bot.hideouts")
local Marks = require("bot.marks")
local King = require("bot.king")
local Rite = require("bot.rite")
local okEF, EF = pcall(require, "bot.expfarmer")
if not okEF then
    core.log_warning("Bot: Expedition Farmer unavailable: " .. tostring(EF))
    EF = nil
end

local A = {}

A.STRATEGIES = {
    "Default", "Biome Farmer", "Citadel Rusher", "Cleansed Farmer", "Corrupted Nexus Rusher", "Deliriousness Farmer", "Atlas Points",
    "Atlas Progression", "Jade Isles Rusher", "Expedition Farmer", "Ritual Farmer", King.NAME, "Breach Farmer", "Abyss Farmer", "Hideout Hunter", "Manual Map Clearer",
}

A.RITUAL_FARMER = "Ritual Farmer"
A.HEAD_OF_KING = King.NAME
A.BREACH_FARMER = "Breach Farmer"
A.ABYSS_FARMER = "Abyss Farmer"
A.HIDEOUT_HUNTER = "Hideout Hunter"

A.TEXT = {
    ["Default"] = "Picks the next open node by your preferences (unattempted, content, distance).",
    ["Biome Farmer"] = "Walks the Atlas towards nodes of your chosen biomes and runs them.",
    ["Citadel Rusher"] = "Heads for Citadels and follows wisp trails, running the maps on the way.",
    ["Cleansed Farmer"] = "Runs cleansed nodes close by, otherwise heads for a Corrupted Nexus.",
    ["Corrupted Nexus Rusher"] = "Heads for the closest Corrupted Nexus.",
    ["Deliriousness Farmer"] = "Runs Delirium fog nodes (deepest first), the Grand Mirror and natural Delirium maps.",
    ["Atlas Points"] = "Runs the nodes whose boss grants an Atlas passive point, skips trees that are maxed and follows the Fortress order.",
    ["Atlas Progression"] = "Works through the Atlas quest lines group by group, then point unlocks, marked targets and exploration.",
    ["Jade Isles Rusher"] = "Heads for The Jade Isles and runs them, exploring the Atlas until they are in reach.",
    ["Expedition Farmer"] = "Progresses the Expedition quest line, then farms Expedition Logbook (or boss subarea) nodes, expands the ocean with logbooks from the stash and runs Ocean/Island maps to reveal more.",
    ["Ritual Farmer"] = "Walks the Atlas to maps with Ritual altars and runs them. When none is close, it runs normal maps with a Ritual tablet.",
    [King.NAME] = "Runs the maps you picked with the Head of the King, the best bonus first. Without such a path it runs maps with Ritual altars or a Ritual tablet.",
    ["Breach Farmer"] = "Runs maps with a Breach and turns every other map into one with Breach tablets. Stays until every Breach is closed.",
    ["Abyss Farmer"] = "Walks the Atlas to maps with Abysses, the ones overrun by them first, and closes every pit before the boss. Maps on the way get Abyss tablets.",
    ["Hideout Hunter"] = "Walks to Player Hideouts with a reward, uses their beacon, runs every modified map and opens the reward chest. Without a hideout it uncovers new parts of the Atlas until one shows up.",
    ["Manual Map Clearer"] = "Never starts maps. You open and juice the map, the bot walks into your portal and clears it.",
}

A.JADE_ISLES = "MapUberBoss_JadeCitadel"

local FOG_STAT = "jank_custom_bits_are_map_endgame_fog_depth_and_fog_bank_id"
local BLOCKED_TYPES = { Town = true, Hideout = true, Merchant = true, Doodad = true, Reliquary = true }
local MAX_POINTS = { Expedition = 24, Atlas = 336, Breach = 32, Abyss = 35, Incursion = 36, Ritual = 34, Delirium = 31 }
local FORTRESS_ORDER = { "EndgameReactorPoweredEast", "EndgameReactorPoweredSouth", "EndgameReactorPoweredNorth", "FinalPinnacleBossKilled" }
local NO_FORTRESS_ORDER = 5
local DEFAULT_LOAD_LIMIT_S = 30
local DEFAULT_NODE_LIMIT = 10000
local TILE_MAX_ATTEMPTS = 3

local function words(text)
    local out = {}
    for part in string.gmatch(text or "", "[^,]+") do
        local w = part:gsub("^%s+", ""):gsub("%s+$", ""):lower()
        if w ~= "" then out[#out + 1] = w end
    end
    return out
end

local static_rows = nil

local qflags = {}

local function league_flag(id)
    local now = core.get_update_time()
    local c = qflags[id]
    if c and now - c.at < 5000 then return c.ok, c.v end
    local ok, v = pcall(core.quests.is_league_flag_set, id)
    qflags[id] = { ok = ok, v = v, at = now }
    return ok, v
end

function A.quest_ok(n)
    local s = n.state or {}
    if s.unlock_met == false then return false end
    if not n.atlas_row then return true end
    if not static_rows then
        static_rows = {}
        for _, r in ipairs(core.endgame.get_static_nodes() or {}) do
            if r.atlas_row then static_rows[r.atlas_row] = r end
        end
    end
    local r = static_rows[n.atlas_row]
    if r and r.quest_flag and r.quest_flag ~= 0 then
        local ok, set = league_flag(r.quest_flag)
        if ok and set == false then return false end
    end
    return true
end

function A.base_ok(n)
    if not A.quest_ok(n) then return false end
    if n.map_type and BLOCKED_TYPES[n.map_type] and not Hideouts.is_hideout(n) then return false end
    local label = (tostring(n.area or "") .. " " .. tostring(n.area_name or "") .. " " .. tostring(n.map_pin or "")):lower()
    if label:find("recruit", 1, true) or label:find("outpost", 1, true) or label:find("kingsmarch", 1, true) then return false end
    return true
end

function A.allowed(mc, n)
    local t = n.map_type
    local s = n.state or {}
    if not A.base_ok(n) or Hideouts.is_hideout(n) then return false end
    if t == "Unique" and not mc.allow_unique then return false end
    if (t == "Citadel" or s.citadel) and not mc.allow_citadels then return false end
    if t == "Anomaly" and not mc.allow_anomalies then return false end
    if (t == "Hub" or t == "Quest" or t == "Expedition" or t == "Conquerors" or t == "Recruit") and not mc.allow_special then return false end
    if mc.avoid_corrupted and s.corrupted then return false end
    return true
end

local function open_state(n, tier, blacklist)
    local s = n.state or {}
    local e = tostring(s.pin_state or ""):lower()
    return (e == "available" or e == "failed") and s.traversable == true and not s.in_progress and not s.completed and not blacklist[n.id] and (n.required_tier or 0) <= tier
end

local function runnable(mc, n, tier, blacklist)
    return open_state(n, tier, blacklist) and A.allowed(mc, n)
end

local function passable(mc, n, is_dest)
    if A.allowed(mc, n) then return true end
    return mc.dest_start == true and is_dest(n) and A.base_ok(n)
end

local REVISIT_LIMIT = 2
A.revisits = {}

local function revisitable(mc, n, blacklist, is_dest)
    local s = n.state or {}
    return mc.dest_start == true and s.completed == true and s.traversable == true and not s.in_progress and not s.failed
        and not blacklist[n.id] and (A.revisits[n.id] or 0) < REVISIT_LIMIT and is_dest(n) and A.base_ok(n)
end

local function startable(mc, n, tier, blacklist, is_dest)
    if runnable(mc, n, tier, blacklist) then return true end
    if is_dest and revisitable(mc, n, blacklist, is_dest) then return true end
    return mc.dest_start == true and is_dest(n) and open_state(n, tier, blacklist) and A.base_ok(n)
end

local function search(nodes, mc, tier, blacklist, is_dest)
    local function shut(n, s) return s.completed or s.failed and not (mc.again and mc.again(n)) end
    local by_id = {}
    for _, n in ipairs(nodes) do by_id[n.id] = n end
    local attempted_cost = mc.attempted_cost or 1.5
    local function cost(n) return (n.state and n.state.attempted) and attempted_cost or 1 end
    local dist, origin, prev, done, open = {}, {}, {}, {}, {}
    for _, n in ipairs(nodes) do
        if startable(mc, n, tier, blacklist, is_dest) then
            dist[n.id] = cost(n)
            origin[n.id] = n.id
            open[#open + 1] = n.id
        end
    end
    while #open > 0 do
        local bi, bd = 1, math.huge
        for i, id in ipairs(open) do
            if dist[id] < bd then bi, bd = i, dist[id] end
        end
        local id = table.remove(open, bi)
        if not done[id] then
            done[id] = true
            local n = by_id[id]
            local s = n and n.state or {}
            if n and not shut(n, s) and s.unlock_met ~= false and passable(mc, n, is_dest) then
                for _, c in ipairs(n.connections or {}) do
                    local m = by_id[c]
                    local ms = m and m.state or {}
                    if m and not done[c] and not shut(m, ms) and not blacklist[c] and (A.allowed(mc, m) or is_dest(m)) then
                        local nd = dist[id] + cost(m)
                        if nd < (dist[c] or math.huge) then
                            dist[c] = nd
                            origin[c] = origin[id]
                            prev[c] = id
                            open[#open + 1] = c
                        end
                    end
                end
            end
        end
    end
    return dist, origin, by_id, prev
end

local function best_target(nodes, dist, is_dest, limit, tiebreak)
    local best, bk = nil, math.huge
    for _, n in ipairs(nodes) do
        local d = dist[n.id]
        if d and is_dest(n) and (not limit or d <= limit) then
            local k = d * 1000 - (tiebreak and tiebreak(n) or 0)
            if k < bk then best, bk = n, k end
        end
    end
    return best
end

local function expansion(nodes, mc, tier, blacklist, skip)
    local by_id = {}
    for _, n in ipairs(nodes) do by_id[n.id] = n end
    local best, bk = nil, -math.huge
    for _, n in ipairs(nodes) do
        if runnable(mc, n, tier, blacklist) and not (skip and skip(n)) then
            local opens = false
            for _, c in ipairs(n.connections or {}) do
                local m = by_id[c]
                if m and m.state and not m.state.traversable and not m.state.completed then opens = true end
            end
            local far = math.sqrt((n.x or 0) ^ 2 + (n.y or 0) ^ 2)
            local k = (opens and 1e9 or 0) + far
            if k > bk then best, bk = n, k end
        end
    end
    return best
end

local function fog_depth(n)
    local b = n.stat_bits and n.stat_bits[FOG_STAT]
    if n.stats and n.stats[FOG_STAT] ~= nil then return b and b.a or 0 end
    return nil
end

local function path_to(target, dist, origin, by_id, label)
    local start = by_id[origin[target.id]]
    if not start then return nil end
    local name = target.area_name or target.area or tostring(target.id)
    if start.id == target.id then return start, label .. ": " .. name end
    return start, label .. ": on the way to " .. name .. " (" .. string.format("%.1f", dist[target.id]) .. " steps)"
end

local function route(nodes, mc, tier, blacklist, is_dest, limit, tiebreak, label)
    local dist, origin, by_id = search(nodes, mc, tier, blacklist, is_dest)
    local target = best_target(nodes, dist, is_dest, limit, tiebreak)
    if not target then return nil end
    return path_to(target, dist, origin, by_id, label)
end

local STALL_KEEP_MS = 60000
local tiles = { loading = nil, attempts = {} }
local limits = { load_ms = DEFAULT_LOAD_LIMIT_S * 1000, nodes = DEFAULT_NODE_LIMIT }

function A.set_limits(mc)
    local s = tonumber(mc and mc.atlas_load_limit_s) or DEFAULT_LOAD_LIMIT_S
    local n = tonumber(mc and mc.atlas_node_limit) or DEFAULT_NODE_LIMIT
    limits.load_ms = math.max(1, s) * 1000
    limits.nodes = math.max(1, math.floor(n))
end

function A.node_limit()
    return limits.nodes
end

function A.limit_nodes(nodes, here)
    if #nodes <= limits.nodes then return nodes end
    local hx, hy = here and here.x or 0, here and here.y or 0
    local keyed = {}
    for i, n in ipairs(nodes) do
        local dx, dy = (n.x or 0) - hx, (n.y or 0) - hy
        keyed[i] = { n = n, d = dx * dx + dy * dy }
    end
    table.sort(keyed, function(a, b) return a.d < b.d end)
    local out = {}
    for i = 1, limits.nodes do out[i] = keyed[i].n end
    return out
end

local function load_pending(count, now)
    local l = tiles.loading
    if l and l.count == count and now - l.at < limits.load_ms then return true end
    if l and l.count == count then tiles.stalled = { count = count, at = now } end
    tiles.loading = nil
    return false
end

local function request_tile(x, y, count, now)
    if count >= limits.nodes then return false end
    local ok, r = pcall(core.endgame.load_tiles, { x = x, y = y })
    if ok and type(r) == "table" and r.started == true then
        tiles.loading = { count = count, at = now }
        return true
    end
    return false
end

local function load_more(count, now)
    if count >= limits.nodes then return false end
    local s = tiles.stalled
    if s and s.count == count and now - s.at < STALL_KEEP_MS then return false end
    local ok, r = pcall(core.endgame.load_tiles)
    if ok and type(r) == "table" and r.started == true then
        tiles.loading = { count = count, at = now }
        return true
    end
    return false
end

local BLOCK = 16
local PIN_CAP = 2048
local FLOOD_QUEUE = 4
local FLOOD_TRIES = 3
local FLOOD_SETTLE_MS = 1000
local flood = { asked = {}, tickets = {}, count = 0, last = nil }

local function flood_poll(now)
    local waiting = {}
    for _, t in ipairs(flood.tickets) do
        local ok, r, why = pcall(core.endgame.poll_tiles, t.ticket)
        if ok and r == nil and why == "pending" then
            waiting[#waiting + 1] = t
        elseif ok and type(r) == "table" then
            flood.asked[t.key] = FLOOD_TRIES
            if r.started then flood.last = now end
        end
    end
    flood.tickets = waiting
end

local function load_all(nodes, count, now)
    if count < flood.count * 0.5 then flood = { asked = {}, tickets = {}, count = 0, last = nil } end
    flood.count = count
    if count >= math.min(limits.nodes, PIN_CAP) then return false end
    flood_poll(now)
    local have, blocks = {}, {}
    for _, n in ipairs(nodes) do
        if n.x and n.y then
            local bx, by = math.floor(n.x / BLOCK), math.floor(n.y / BLOCK)
            local key = bx .. "," .. by
            if not have[key] then
                have[key] = true
                blocks[#blocks + 1] = { x = bx, y = by }
            end
        end
    end
    local busy = {}
    for _, t in ipairs(flood.tickets) do busy[t.key] = true end
    local open, seen = {}, {}
    for _, b in ipairs(blocks) do
        for dx = -1, 1 do
            for dy = -1, 1 do
                local x, y = b.x + dx, b.y + dy
                local key = x .. "," .. y
                if not have[key] and not seen[key] and not busy[key] and (flood.asked[key] or 0) < FLOOD_TRIES then
                    seen[key] = true
                    open[#open + 1] = { x = x, y = y, key = key, d = x * x + y * y }
                end
            end
        end
    end
    table.sort(open, function(a, b) return a.d < b.d end)
    for _, b in ipairs(open) do
        if #flood.tickets >= FLOOD_QUEUE then break end
        local ok, r, why = pcall(core.endgame.load_tiles, { at = { x = b.x * BLOCK + BLOCK / 2, y = b.y * BLOCK + BLOCK / 2 }, queued = true })
        if ok and type(r) == "table" and r.ticket then
            flood.asked[b.key] = (flood.asked[b.key] or 0) + 1
            flood.tickets[#flood.tickets + 1] = { ticket = r.ticket, key = b.key }
        elseif ok and why == "queue_full" then
            return true
        else
            flood.asked[b.key] = (flood.asked[b.key] or 0) + 1
        end
    end
    if #flood.tickets > 0 or #open > 0 then return true end
    return flood.last ~= nil and now - flood.last < FLOOD_SETTLE_MS
end

local SWEEP_KEEP_MS = 60000

local function sweep(nodes, now)
    if tiles.swept_at and now - tiles.swept_at < SWEEP_KEEP_MS then return false end
    tiles.sweeping = tiles.sweeping or now
    if now - tiles.sweeping < limits.load_ms and load_all(nodes, #nodes, now) then return true end
    tiles.sweeping, tiles.swept_at = nil, now
    return false
end

local function present_rows(nodes)
    local rows, xy = {}, {}
    for _, n in ipairs(nodes) do
        if n.atlas_row then rows[n.atlas_row] = true end
        if n.x and n.y then xy[n.x .. "," .. n.y] = true end
    end
    return rows, xy
end

local function is_present(r, rows, xy)
    if r.atlas_row and rows[r.atlas_row] then return true end
    return r.x ~= nil and r.y ~= nil and xy[r.x .. "," .. r.y] == true
end

local STATIC_TRIES = 3

local function load_static(sel, nodes, count, now)
    tiles.static_tries = tiles.static_tries or {}
    local rows, xy = present_rows(nodes)
    local loading = false
    local tried = 0
    for _, r in ipairs(P.load_rows(sel)) do
        local key = tostring(r.x) .. "," .. tostring(r.y)
        if r.x and r.y and not is_present(r, rows, xy) and (tiles.static_tries[key] or 0) < STATIC_TRIES then
            if tried >= 3 then break end
            tried += 1
            if request_tile(r.x, r.y, count, now) then
                loading = true
                tiles.static_tries[key] = (tiles.static_tries[key] or 0) + 1
            end
        end
    end
    return loading
end

local function maxed_trees()
    local ok, pts = pcall(core.atlas.get_points)
    if not ok or type(pts) ~= "table" then return {} end
    local unlocked = { Atlas = pts.granted or 0 }
    for _, s in ipairs(pts.subtrees or {}) do
        if s.id then unlocked[s.id] = s.unlocked or 0 end
    end
    local out = {}
    for id, max in pairs(MAX_POINTS) do out[id] = max <= (unlocked[id] or 0) end
    return out
end

local function tree_maxed(r, maxed)
    return maxed[r.subtree or "Atlas"] == true
end

A.maxed_trees = maxed_trees

local function node_points(n, r)
    if type(n.atlas_points) == "number" then return n.atlas_points end
    local st = type(n.stats) == "table" and n.stats or nil
    if st then
        return st.map_spawn_atlas_point_doodad_after_boss_kill == 1 and 1 or 0
    end
    if type(n.content) == "table" then
        for _, c in ipairs(n.content) do
            if c == "PowerfulMapBoss" then return 1 end
        end
        return 0
    end
    return r and r.points or 0
end

A.node_points = node_points

function A.point_value(n, maxed)
    local r = P.static_row(n)
    local pts = node_points(n, r)
    if pts <= 0 then return 0 end
    if type(n.atlas_points) ~= "number" and maxed and r and tree_maxed(r, maxed) then return 0 end
    return pts
end

local function fortress_order()
    local out = {}
    for i, name in ipairs(FORTRESS_ORDER) do
        local id = P.flag_id(name)
        if id then out[id] = i end
    end
    return out
end

local function entry_met(r)
    if not r.quest_flag or r.quest_flag == 0 then return true end
    local ok, set = league_flag(r.quest_flag)
    return ok and set == true
end

local function next_point_unlock(nodes, dist)
    local maxed = maxed_trees()
    local order_of = fortress_order()
    local best, bc, bo, bp = nil, math.huge, math.huge, 0
    for _, n in ipairs(nodes) do
        local r = P.static_row(n)
        if r and not tree_maxed(r, maxed) then
            local order = (r.quest_flag and order_of[r.quest_flag]) or NO_FORTRESS_ORDER
            local pts = node_points(n, r)
            local c = dist[n.id]
            if order <= bo and pts > 0 and pts >= bp and c ~= nil and c <= bc then
                best, bc, bo, bp = n, c, order, pts
            end
        end
    end
    return best
end

local function load_point_maps(nodes, count, now)
    local rows, xy = present_rows(nodes)
    local maxed = nil
    local tried = 0
    for _, r in ipairs(P.statics()) do
        if tried >= 3 then return false end
        local key = tostring(r.x) .. "," .. tostring(r.y)
        local tries = tiles.attempts[key] or 0
        if r.x and r.y and tries < TILE_MAX_ATTEMPTS and (r.points or 0) > 0 and entry_met(r) and not is_present(r, rows, xy) then
            maxed = maxed or maxed_trees()
            if not tree_maxed(r, maxed) then
                tried += 1
                if request_tile(r.x, r.y, count, now) then
                    tiles.attempts[key] = tries + 1
                    return true
                end
                tiles.attempts[key] = TILE_MAX_ATTEMPTS
            end
        end
    end
    return false
end

local function explore_points(nodes, mc, tier, blacklist)
    local best, bd, bp = nil, math.huge, 0
    for _, n in ipairs(nodes) do
        if runnable(mc, n, tier, blacklist) then
            local r = P.static_row(n)
            local pts = node_points(n, r)
            local d = math.sqrt((n.x or 0) ^ 2 + (n.y or 0) ^ 2)
            if bp < pts or (pts == bp and d < bd) then best, bd, bp = n, d, pts end
        end
    end
    return best
end

local function atlas_points(mc, nodes, tier, blacklist, now)
    local count = #nodes
    if load_pending(count, now) then return nil, "Atlas Points: loading Atlas tiles", "wait" end
    local maxed = maxed_trees()
    local dest_memo = {}
    local function is_dest(n)
        local m = dest_memo[n.id]
        if m ~= nil then return m end
        local r = P.static_row(n)
        local known = type(n.atlas_points) == "number"
        m = (known or r ~= nil) and node_points(n, r) > 0 and (known or not tree_maxed(r, maxed)) and not n.state.completed
        dest_memo[n.id] = m
        return m
    end
    local okH, here = pcall(core.endgame.get_current_node)
    here = okH and type(here) == "table" and here or nil
    local near, nd = nil, math.huge
    for _, n in ipairs(nodes) do
        if is_dest(n) and runnable(mc, n, tier, blacklist) then
            local d = here and ((n.x - here.x) ^ 2 + (n.y - here.y) ^ 2) or 0
            if d < nd then near, nd = n, d end
        end
    end
    if near then return near, "Atlas point: " .. tostring(near.area_name or near.area or near.id) end
    local dist, origin, by_id = search(nodes, mc, tier, blacklist, is_dest)
    local target = next_point_unlock(nodes, dist)
    if target then return path_to(target, dist, origin, by_id, "Atlas point") end
    if load_point_maps(nodes, count, now) then return nil, "Atlas Points: loading more Atlas nodes for point unlocks", "wait" end
    return nil
end

local function progression(mc, nodes, tier, blacklist, now)
    local p = P.settings(mc)
    local count = #nodes
    local markers = {}
    for _, g in ipairs(P.GROUPS) do
        for _, s in ipairs(g.states) do
            if P.runnable(p, g, s) then markers[#markers + 1] = s end
        end
    end
    local function is_dest(n)
        for _, s in ipairs(markers) do
            if s.dest(s, n) then return true end
        end
        return false
    end
    local pmc = setmetatable({ dest_start = true }, { __index = mc })
    local dist, origin, by_id = search(nodes, pmc, tier, blacklist, is_dest)
    local best, bd, bs, pending = nil, math.huge, nil, {}
    local seen = {}
    for _, g in ipairs(P.GROUPS) do
        local s = P.next_state(p, g)
        if s then
            local target = s.next(s, nodes, dist)
            seen[#seen + 1] = s.name .. " = " .. (target and (tostring(target.area_name or target.area) .. " " .. (dist[target.id] and string.format("%.1f", dist[target.id]) or "unreachable")) or "no node")
            if target and dist[target.id] then
                if dist[target.id] < bd then best, bd, bs = target, dist[target.id], s end
            else
                pending[#pending + 1] = s
            end
        end
    end
    local line = table.concat(seen, " | ")
    for _, s in ipairs(pending) do
        local t = s.next(s, nodes, dist)
        if t and not dist[t.id] then
            local function flags(n)
                local f = {}
                for k, v in pairs(n.state or {}) do if v == true or k == "unlock_met" then f[#f + 1] = k .. "=" .. tostring(v) end end
                table.sort(f)
                return tostring(n.area_name or n.area) .. " [" .. table.concat(f, ",") .. "] filter=" .. tostring(A.allowed(mc, n)) .. " blocked=" .. tostring(blacklist[n.id])
            end
            local text = "Bot: no route to " .. flags(t)
            for _, c in ipairs(t.connections or {}) do text ..= " <- " .. (by_id[c] and flags(by_id[c]) or "not loaded") end
            if text ~= tiles.route_line then
                tiles.route_line = text
                core.log(text)
            end
        end
    end
    if line ~= tiles.progress_line then
        tiles.progress_line = line
        core.log("Bot: progression candidates (" .. count .. " nodes): " .. line)
    end
    local hunt = tiles.hunt
    if not hunt or now - hunt.seen > 45000 then
        hunt = { start = now, seen = now }
        tiles.hunt = hunt
        tiles.attempts = {}
        tiles.static_tries = {}
        flood = { asked = {}, tickets = {}, count = 0, last = nil }
    end
    hunt.seen = now
    if best and bd > 1.5 and #pending > 0 and now - hunt.start < 15000 then
        if load_pending(count, now) then return nil, "loading the Atlas for closer progression targets", "wait" end
        local names = {}
        for _, s in ipairs(pending) do
            if s.load and load_static(s.load, nodes, count, now) then names[#names + 1] = s.name end
        end
        if #names > 0 then
            core.log("Bot: loading the Atlas for targets that may be closer: " .. table.concat(names, ", "))
            return nil, "loading the Atlas for closer progression targets", "wait"
        end
    end
    if best then
        local start, why = path_to(best, dist, origin, by_id, bs.name)
        if start then return start, why end
    end
    if #pending > 0 then
        if load_pending(count, now) then return nil, "loading the Atlas for progression targets", "wait" end
        local guided, unguided = {}, {}
        for _, s in ipairs(pending) do
            if s.load and load_static(s.load, nodes, count, now) then
                guided[#guided + 1] = s.name
            else
                unguided[#unguided + 1] = s.name
            end
        end
        if #guided > 0 then return nil, "loading the Atlas guided for: " .. table.concat(guided, ", "), "wait" end
        if #unguided > 0 and load_all(nodes, count, now) then return nil, "loading the Atlas for: " .. table.concat(unguided, ", "), "wait" end
    end
    local unlock = next_point_unlock(nodes, dist)
    if unlock then
        local start, why = path_to(unlock, dist, origin, by_id, "point unlock")
        if start then return start, why end
    end
    if load_point_maps(nodes, count, now) then return nil, "loading more Atlas nodes for point unlocks", "wait" end
    local marker = best_target(nodes, dist, function(n)
        return is_dest(n) and not n.state.attempted and not n.state.completed
    end)
    if marker then
        local start, why = path_to(marker, dist, origin, by_id, "marked target")
        if start then return start, why end
    end
    local ex = explore_points(nodes, mc, tier, blacklist)
    if ex then return ex, "Atlas Progression: exploration" end
    if load_more(count, now) then return nil, "loading Atlas nodes for exploration", "wait" end
    return nil, "No more atlas nodes to run", "stop"
end

local function jade_isles(mc, nodes, tier, blacklist, now)
    local count = #nodes
    local function jade(n) return n.area == A.JADE_ISLES end
    local jmc = setmetatable({ dest_start = true }, { __index = mc })
    local dist, origin, by_id = search(nodes, jmc, tier, blacklist, jade)
    local target = best_target(nodes, dist, function(n)
        return jade(n) and not n.state.completed and (not mc.jade_only_unlock or not n.state.traversable)
    end)
    if target then
        local start, why = path_to(target, dist, origin, by_id, "The Jade Isles")
        if start then return start, why end
    end
    if load_pending(count, now) then return nil, "loading more Atlas nodes", "wait" end
    if load_more(count, now) then return nil, "loading more Atlas nodes", "wait" end
    local ex = expansion(nodes, mc, tier, blacklist, jade)
    if ex then return ex, "Jade Isles Rusher: exploration" end
    return nil, "No more atlas nodes to run", "stop"
end

function A.is_ritual(n)
    if n.map_pin == "Ritual" then return true end
    for _, c in ipairs(n.content or {}) do
        if c == "Ritual" then return true end
    end
    for k, v in pairs(n.stats or {}) do
        if v > 0 and k:find("contains_ritual", 1, true) then return true end
    end
    return false
end

local function ritual_maps(mc, nodes, tier, blacklist, now, name, label)
    local skip_attempted = mc.skip_attempted ~= false
    local function dest(n)
        local s = n.state or {}
        if s.completed or s.in_progress or (skip_attempted and s.attempted) or (n.required_tier or 0) > tier then return false end
        return A.is_ritual(n) and A.allowed(mc, n)
    end
    local dist, origin, by_id = search(nodes, mc, tier, blacklist, dest)
    local near = best_target(nodes, dist, dest, mc.cost_limit or 5)
    if near then
        local start, why = path_to(near, dist, origin, by_id, label)
        if start then return start, why, start.id == near.id and "ritual" or "transit" end
    end
    if sweep(nodes, now) then return nil, "loading the rest of the Atlas, no Ritual map close by", "wait" end
    local far = best_target(nodes, dist, dest)
    if far then
        local start, why = path_to(far, dist, origin, by_id, label)
        if start then return start, why, start.id == far.id and "ritual" or "tablet" end
    end
    local ex = expansion(nodes, mc, tier, blacklist, function(n)
        return n.tablet_slots == 0 or (n.state and n.state.attempted) == true
    end) or expansion(nodes, mc, tier, blacklist)
    if ex then return ex, name .. ": no Ritual map in reach, running a normal map", "tablet" end
    return nil, name .. ": no node fits"
end

local function ritual_farmer(mc, nodes, tier, blacklist, now)
    if Store.module("ritual").enabled == false then
        return nil, "Ritual Farmer needs the Ritual module, switch it on", "stop"
    end
    return ritual_maps(mc, nodes, tier, blacklist, now, A.RITUAL_FARMER, "Ritual")
end

local KING_DONE = "The path of the Head of the King is done, attach a new one"
local KING_HUNT_KEEP_MS = 45000

local function king_bonus(entry)
    local best, weight = nil, -1
    for _, m in ipairs(entry.mods or {}) do
        local w = King.WEIGHTS[m.id] or 0
        if m.id and w > weight then best, weight = m, w end
    end
    local lines = best and core.data.mod_text(best.id, best.values)
    if not lines or #lines == 0 then return "" end
    return ", " .. Rite.plain(table.concat(lines, ", "))
end

local function king_load(nodes, missing, lost, now)
    local count = #nodes
    local hunt = tiles.king
    if #missing > 0 and now - hunt.start < limits.load_ms then
        if load_pending(count, now) then return true end
        local asked = false
        for _, e in ipairs(missing) do
            local key = e.x .. "," .. e.y
            local tries = hunt.tries[key] or 0
            if tries < TILE_MAX_ATTEMPTS then
                hunt.tries[key] = tries + 1
                asked = request_tile(e.x, e.y, count, now) or asked
            end
        end
        if asked then return true end
    end
    if #lost > 0 and now - hunt.start < limits.load_ms then
        if load_pending(count, now) then return true end
        local have = {}
        for _, n in ipairs(nodes) do have[math.floor(n.x / BLOCK) .. "," .. math.floor(n.y / BLOCK)] = true end
        for _, e in ipairs(lost) do
            for dx = -1, 1 do
                for dy = -1, 1 do
                    local x, y = math.floor(e.x / BLOCK) + dx, math.floor(e.y / BLOCK) + dy
                    local key = "block " .. x .. "," .. y
                    if not have[x .. "," .. y] and not hunt.tries[key] then
                        hunt.tries[key] = 1
                        if request_tile(x * BLOCK + BLOCK / 2, y * BLOCK + BLOCK / 2, count, now) then return true end
                    end
                end
            end
        end
    end
    return (#lost > 0 or #missing > 0) and sweep(nodes, now)
end

local function king_blocked(line, here, tier, blacklist)
    local open, over, dead = nil, true, false
    for i in ipairs(line) do
        local n = here[i]
        local s = n and n.state or {}
        dead = dead or n ~= nil and not s.completed and (blacklist[n.id] == true or s.failed and not King.again(n))
        local waits = s.in_progress or n and (n.required_tier or 0) > tier
        if not s.completed and (waits or not dead and not s.failed) then over = false end
    end
    for i in ipairs(line) do
        local n = here[i]
        local s = n and n.state or {}
        if not s.completed and not (s.failed and not King.again(n)) then
            local name = n and (n.area_name or n.area) or ("map " .. i)
            if s.in_progress then
                open = name .. " is open right now"
            elseif n and (n.required_tier or 0) > tier then
                open = name .. " needs a tier " .. n.required_tier .. " waystone"
            elseif n and blacklist[n.id] then
                open = name .. " is on the skip list"
            else
                open = "no way to " .. name
            end
            break
        end
    end
    return open and ("The path of the Head of the King cannot go on: " .. open) or KING_DONE, King.attaches() and over and "attach" or nil
end

local function king_line(mc, nodes, tier, blacklist, now)
    if not tiles.king or now - tiles.king.seen > KING_HUNT_KEEP_MS then
        tiles.king = { start = now, tries = {} }
        tiles.sweeping = nil
    end
    tiles.king.seen = now
    local line, ready = King.line(now)
    if #line == 0 and not ready then return nil, "reading the path of the Head of the King", "wait" end
    if #line == 0 then return nil, KING_DONE, King.attaches() and King.known() and "attach" or nil end
    local place, here, at = {}, {}, {}
    for i, e in ipairs(line) do
        place[e.x] = place[e.x] or {}
        place[e.x][e.y] = i
    end
    for _, n in ipairs(nodes) do
        local i = place[n.x] and place[n.x][n.y]
        if i then here[i], at[n.id] = n, i end
    end
    local function dest(n)
        local s = n.state or {}
        return at[n.id] ~= nil and not s.completed and (not s.failed or King.again(n)) and not s.in_progress and not blacklist[n.id] and (n.required_tier or 0) <= tier
    end
    local dist, origin, by_id = search(nodes, setmetatable({ dest_start = true, again = King.again }, { __index = mc }), tier, blacklist, dest)
    local function best_of(attempted)
        local best, weight, steps = nil, -1, math.huge
        for i, e in ipairs(line) do
            local n = here[i]
            local d = n and dest(n) and dist[n.id]
            if d then
                local tried = n.state.attempted == true or tostring(n.state.pin_state or ""):lower() == "failed"
                local w = King.weight(e)
                if tried == attempted and (w > weight or (w == weight and d < steps)) then best, weight, steps = i, w, d end
            end
        end
        return best, weight
    end
    local best, weight = best_of(false)
    local missing, lost = {}, {}
    for i, e in ipairs(line) do
        if King.weight(e) > weight then
            local n = here[i]
            if not n then
                missing[#missing + 1] = e
            elseif dest(n) and not dist[n.id] then
                lost[#lost + 1] = e
            end
        end
    end
    if king_load(nodes, missing, lost, now) then return nil, "loading the Atlas to find the maps of the Head of the King", "wait" end
    best = best or best_of(true)
    if not best then
        local why, mode = king_blocked(line, here, tier, blacklist)
        if mode or not King.auto() then return nil, why, mode end
        core.log("Bot: " .. why)
        local near, nd = nil, math.huge
        for _, n in ipairs(nodes) do
            if runnable(mc, n, tier, blacklist) and not at[n.id] and not (n.state or {}).attempted then
                for i, e in ipairs(line) do
                    local d = (here[i] == nil or dest(here[i])) and (n.x - e.x) ^ 2 + (n.y - e.y) ^ 2 or math.huge
                    if d < nd then near, nd = n, d end
                end
            end
        end
        if near then return near, King.NAME .. ": going closer to the path, " .. why, A.is_ritual(near) and "ritual" or "transit" end
        return nil, why
    end
    local function title(i)
        local n = here[i]
        return string.format("%s (map %d of %d)", tostring(n.area_name or n.area or n.id), i, #line)
    end
    local target = here[best]
    local start = by_id[origin[target.id]]
    local step = at[start.id]
    local later = 0
    for i in ipairs(line) do
        if i ~= step and (here[i] == nil or dest(here[i])) then later += 1 end
    end
    King.note_map(start, later)
    if step == best then return start, King.NAME .. ": " .. title(best) .. king_bonus(line[best]), "rite" end
    local way = string.format("on the way to %s, %.1f steps", title(best), dist[target.id])
    if step then return start, King.NAME .. ": " .. title(step) .. king_bonus(line[step]) .. ", " .. way, "rite" end
    return start, King.NAME .. ": " .. way, "transit"
end

local function king(mc, nodes, tier, blacklist, now)
    local node, why, mode = king_line(mc, nodes, tier, blacklist, now)
    A.king_note = not node and mode == nil and why ~= KING_DONE and why or nil
    if node or mode then return node, why, mode end
    if King.settings().only_path == true and not King.auto() then return nil, why, "stop" end
    return ritual_maps(mc, nodes, tier, blacklist, now, King.NAME, King.NAME .. ", Ritual map")
end

A.MONASTERY = "ChayulaLeague"
local HIVE_AREAS = { MapHive = true, ChayulaLeague_Tower = true }

local function has_content(n, id)
    if n.map_pin == id then return true end
    for _, c in ipairs(n.content or {}) do
        if c == id then return true end
    end
    for _, c in ipairs(n.contents or {}) do
        if type(c) == "table" and c.id == id then return true end
    end
    return false
end

local function has_stat(n, id)
    return n.stats ~= nil and (tonumber(n.stats[id]) or 0) > 0
end

function A.is_hive(n)
    return HIVE_AREAS[n.area] == true or has_content(n, "BreachHive") or has_stat(n, "map_brequel_force_established_encounter")
end

function A.is_breach(n)
    return has_content(n, "Breach") or has_stat(n, "map_contains_breach") or has_stat(n, "map_atlas_node_has_breach")
end

function A.breach_role(n)
    return A.is_hive(n) and "hive" or A.is_breach(n) and "breach" or "tablet"
end

local WATER = { Water = true, Ocean = true }

function A.is_water(n)
    return WATER[tostring(n.biome_id or n.biome or "")] == true
end

local function breach_farmer(mc, nodes, tier, blacklist, now)
    if Store.module("breach").enabled == false then
        return nil, "Breach Farmer needs the Breach module, switch it on", "stop"
    end
    local hives = mc.breach_hives == true
    local skip_attempted = mc.skip_attempted ~= false
    local bmc = hives and setmetatable({ dest_start = true }, { __index = mc }) or mc
    local function dest(n)
        local s = n.state or {}
        if s.completed or s.in_progress or (skip_attempted and s.attempted) or (n.required_tier or 0) > tier then return false end
        if A.is_hive(n) then return hives and A.base_ok(n) end
        return A.is_breach(n) and A.allowed(mc, n)
    end
    local function unwanted(n)
        return n.tablet_slots == 0 or (n.state and n.state.attempted) == true or not hives and A.is_hive(n)
    end
    local dist, origin, by_id = search(nodes, bmc, tier, blacklist, dest)
    local near = best_target(nodes, dist, dest, mc.cost_limit or 5)
    if near then
        local start, why = path_to(near, dist, origin, by_id, "Breach")
        if start then return start, why, A.breach_role(start) end
    end
    if sweep(nodes, now) then return nil, "loading the rest of the Atlas, no Breach map found yet", "wait" end
    if mc.breach_tablets ~= false then
        local normal = mc.breach_no_water ~= false and expansion(nodes, mc, tier, blacklist, function(n) return unwanted(n) or A.is_water(n) end)
            or expansion(nodes, mc, tier, blacklist, unwanted)
        if normal then return normal, "Breach Farmer: a normal map with Breach tablets", "tablet" end
    end
    local far = best_target(nodes, dist, dest)
    if far then
        local start, why = path_to(far, dist, origin, by_id, "Breach")
        if start then return start, why, A.breach_role(start) end
    end
    local ex = mc.breach_no_water ~= false and expansion(nodes, mc, tier, blacklist, A.is_water) or expansion(nodes, mc, tier, blacklist)
    if ex then return ex, "Breach Farmer: no Breach map in reach, running a normal map", A.breach_role(ex) end
    return nil, "Breach Farmer: no node fits"
end

local RICH_ABYSS = { "AbyssOverrun", "AbyssFissure", "AbyssDepths" }
local RICH_BONUS = 1500

function A.is_rich_abyss(n)
    for _, id in ipairs(RICH_ABYSS) do
        if has_content(n, id) then return true end
    end
    return has_stat(n, "map_abyss_overrun_extra_pits") or has_stat(n, "map_is_abyss_fissure") or has_stat(n, "map_contains_abyss_depths")
end

function A.is_abyss(n)
    return has_content(n, "Abyss") or has_stat(n, "map_spawn_abysses") or has_stat(n, "map_atlas_node_has_abyss") or A.is_rich_abyss(n)
end

function A.abyss_role(n)
    return A.is_abyss(n) and "abyss" or "tablet"
end

local function abyss_bonus(n)
    return A.is_rich_abyss(n) and RICH_BONUS or 0
end

local function abyss_farmer(mc, nodes, tier, blacklist, now)
    if Store.module("abyss").enabled == false then
        return nil, "Abyss Farmer needs the Abyss module, switch it on", "stop"
    end
    local skip_attempted = mc.skip_attempted ~= false
    local function dest(n)
        local s = n.state or {}
        if s.completed or s.in_progress or (skip_attempted and s.attempted) or (n.required_tier or 0) > tier then return false end
        return A.is_abyss(n) and A.allowed(mc, n)
    end
    local dist, origin, by_id = search(nodes, mc, tier, blacklist, dest)
    local near = best_target(nodes, dist, dest, mc.cost_limit or 5, abyss_bonus)
    if near then
        local start, why = path_to(near, dist, origin, by_id, "Abyss")
        if start then return start, why, A.abyss_role(start) end
    end
    if sweep(nodes, now) then return nil, "loading the rest of the Atlas, no Abyss map close by", "wait" end
    local far = best_target(nodes, dist, dest, nil, abyss_bonus)
    if far then
        local start, why = path_to(far, dist, origin, by_id, "Abyss")
        if start then return start, why, A.abyss_role(start) end
    end
    local function unwanted(n) return n.tablet_slots == 0 or (n.state and n.state.attempted) == true end
    local ex = mc.abyss_no_water ~= false and expansion(nodes, mc, tier, blacklist, function(n) return unwanted(n) or A.is_water(n) end)
        or expansion(nodes, mc, tier, blacklist, unwanted) or expansion(nodes, mc, tier, blacklist)
    if ex then return ex, "Abyss Farmer: no Abyss map in reach, running a normal map", A.abyss_role(ex) end
    return nil, "Abyss Farmer: no node fits"
end

local HIDEOUT_MAPS = 4
local TOWER_RANGE = 10

A.hunt = nil

local function show_route(kind, target, prev, by_id, nodes)
    local path, id = {}, target.id
    while id do
        table.insert(path, 1, by_id[id])
        id = prev[id]
    end
    Hideouts.set_route(kind, path, nodes)
end

local function hideout_hunter(mc, nodes, tier, blacklist, now)
    if Store.module("playerhideout").enabled == false then
        return nil, "Hideout Hunter needs the Player Hideouts module, switch it on", "stop"
    end
    local count = #nodes
    if not tiles.hideout_seen or now - tiles.hideout_seen > 45000 then
        tiles.hideout_tries = {}
        flood = { asked = {}, tickets = {}, count = 0, last = nil }
    end
    tiles.hideout_seen = now
    local missing = Hideouts.sync(nodes)
    if #missing > 0 then
        local asked = false
        for _, c in ipairs(missing) do
            local key = c.x .. "," .. c.y
            local tries = tiles.hideout_tries[key] or 0
            if tries < TILE_MAX_ATTEMPTS and not load_pending(count, now) then
                tiles.hideout_tries[key] = tries + 1
                asked = request_tile(c.x, c.y, count, now) or asked
            end
        end
        if asked or load_pending(count, now) then return nil, "loading the maps a beacon modified", "wait" end
    end
    local hmc = setmetatable({ dest_start = true }, { __index = mc })
    local function open(n)
        local s = n.state or {}
        return not s.completed and not s.in_progress and (n.required_tier or 0) <= tier
    end
    local function modded(n) return open(n) and Hideouts.is_modded(n) and A.base_ok(n) end
    local function hideout(n) return open(n) and Hideouts.is_hideout(n) and not Hideouts.skipped(n) and Hideouts.worth(n, mc) end
    local function tower(n) return open(n) and (n.map_type == "Tower" or (n.state or {}).tower == true) and A.allowed(mc, n) end
    local marked, hideouts = 0, 0
    for _, n in ipairs(nodes) do
        if modded(n) then marked += 1 elseif hideout(n) then hideouts += 1 end
    end
    A.hunt = { marked = marked, hideouts = hideouts }
    if marked > 0 then
        local dist, origin, by_id, prev = search(nodes, hmc, tier, blacklist, modded)
        local target = best_target(nodes, dist, modded)
        if target then
            show_route("modified", target, prev, by_id, nodes)
            local reward = Hideouts.reward(target)
            return path_to(target, dist, origin, by_id, "Modified map" .. (reward and (" for " .. reward) or ""))
        end
    end
    if hideouts > 0 then
        local dist, origin, by_id, prev = search(nodes, hmc, tier, blacklist, hideout)
        local target, best = nil, -math.huge
        for _, n in ipairs(nodes) do
            local d = dist[n.id]
            if d and hideout(n) then
                local value = Hideouts.value(Hideouts.reward(n)) or math.max(1, mc.hideout_min_ex or 0)
                local rate = value / (d + HIDEOUT_MAPS)
                if rate > best then target, best = n, rate end
            end
        end
        if target then
            show_route("hideout", target, prev, by_id, nodes)
            return path_to(target, dist, origin, by_id, "Player Hideout (" .. tostring(Hideouts.reward(target) or "unknown reward") .. ")")
        end
    end
    if load_pending(count, now) or load_all(nodes, count, now) then return nil, "loading the Atlas for Player Hideouts", "wait" end
    if mc.hideout_towers ~= false then
        local dist, origin, by_id, prev = search(nodes, mc, tier, blacklist, tower)
        local target = best_target(nodes, dist, tower, TOWER_RANGE)
        if target then
            show_route("uncover", target, prev, by_id, nodes)
            return path_to(target, dist, origin, by_id, "No Player Hideout, uncovering the Atlas with a tower")
        end
    end
    local ex = expansion(nodes, mc, tier, blacklist)
    if ex then
        Hideouts.set_route("uncover", { ex }, nodes)
        return ex, "No Player Hideout, uncovering new parts of the Atlas"
    end
    if load_more(count, now) then return nil, "loading Atlas nodes to uncover", "wait" end
    return nil, "No more atlas nodes to run", "stop"
end

function A.pick_cluster(mc, possible, nodes, tier)
    local by_id, by_xy = {}, {}
    for _, n in ipairs(nodes) do
        by_id[n.id] = n
        by_xy[n.x .. "," .. n.y] = n
    end
    local filtered = words(mc.map_filter)
    local function good(n)
        local s = n.state or {}
        if s.completed or s.in_progress then return 0 end
        if (n.required_tier or 0) > tier or not A.allowed(mc, n) then return -1.5 end
        local name = tostring(n.area_name or n.area or ""):lower()
        for _, w in ipairs(filtered) do
            if name:find(w, 1, true) then return -1.5 end
        end
        return s.attempted and 0.3 or 1
    end
    local dist = search(nodes, mc, tier, {}, function() return false end)
    local best, best_node, best_score = nil, nil, -math.huge
    for _, p in ipairs(possible) do
        local n = (p.id and by_id[p.id]) or by_xy[p.x .. "," .. p.y]
        if n then
            local around, bad = 0, 0
            for _, c in ipairs(n.connections or {}) do
                local g = by_id[c] and good(by_id[c]) or 0
                if g > 0 then around += g else bad += g end
            end
            local own = good(n)
            local score = own * 2 + math.min(around, HIDEOUT_MAPS) + bad - (dist[n.id] or 10) * 0.4 - (own <= 0 and 20 or 0)
            if score > best_score then best, best_node, best_score = p, n, score end
        end
    end
    return best, best_node
end

local EF_HELP = { load_pending = load_pending, load_more = load_more, load_static = load_static, load_all = load_all, quest_ok = A.quest_ok }

local marks_swept = nil

function A.marked(mc, nodes, tier, blacklist, marks)
    if #marks.run == 0 and #marks.missing == 0 and not next(marks.prefer) then return nil end
    A.set_limits(mc)
    local now = core.get_update_time()
    local wanted = {}
    for id in pairs(marks.prefer) do wanted[id] = true end
    for _, n in ipairs(marks.run) do wanted[n.id] = true end
    local function dest(n)
        local s = n.state or {}
        return wanted[n.id] == true and not s.completed and not s.in_progress and (n.required_tier or 0) <= tier
    end
    local dist, origin, by_id = search(nodes, setmetatable({ dest_start = true }, { __index = mc }), tier, blacklist, dest)
    local first, lost = nil, {}
    for _, m in ipairs(marks.missing) do lost[#lost + 1] = Marks.key(m.x, m.y) end
    for i, n in ipairs(marks.run) do
        local key = Marks.key(n.x, n.y)
        if dest(n) and dist[n.id] then
            first = first or { node = n, place = i }
            Marks.notes[key] = string.format("%d maps away", math.max(0, math.ceil(dist[n.id]) - 1))
        elseif (n.required_tier or 0) > tier then
            Marks.notes[key] = "needs a tier " .. n.required_tier .. " waystone"
        elseif (n.state or {}).in_progress then
            Marks.notes[key] = "open right now"
        else
            Marks.notes[key] = "no way there yet"
            lost[#lost + 1] = key
        end
    end
    if first then return path_to(first.node, dist, origin, by_id, "picked map") end
    if #lost > 0 then
        local sig = table.concat(lost, " ")
        if sig ~= marks_swept then
            if sweep(nodes, now) then return nil, "loading the Atlas to find a way to your picked maps", "wait" end
            marks_swept = sig
            core.log("Bot: no way to " .. #lost .. " picked maps yet, going on with the goal")
        end
    end
    local near = best_target(nodes, dist, function(n) return marks.prefer[n.id] == true and dest(n) end, mc.mark_range or 3)
    if near then return path_to(near, dist, origin, by_id, "preferred map") end
    return nil
end

function A.choose(mc, nodes, tier, blacklist)
    local strategy = mc.strategy or "Default"
    if strategy == "Default" or strategy == "Manual Map Clearer" then return nil end
    blacklist = blacklist or {}
    A.set_limits(mc)
    local now = core.get_update_time()
    if strategy == "Atlas Progression" then return progression(mc, nodes, tier, blacklist, now) end
    if strategy == "Jade Isles Rusher" then return jade_isles(mc, nodes, tier, blacklist, now) end
    if strategy == A.RITUAL_FARMER then return ritual_farmer(mc, nodes, tier, blacklist, now) end
    if strategy == A.HEAD_OF_KING then return king(mc, nodes, tier, blacklist, now) end
    if strategy == A.BREACH_FARMER then return breach_farmer(mc, nodes, tier, blacklist, now) end
    if strategy == A.ABYSS_FARMER then return abyss_farmer(mc, nodes, tier, blacklist, now) end
    if strategy == A.HIDEOUT_HUNTER then return hideout_hunter(mc, nodes, tier, blacklist, now) end
    if strategy == "Expedition Farmer" then
        if not EF then return nil, "Expedition Farmer failed to load", "stop" end
        return EF.choose(mc, nodes, tier, blacklist, now, EF_HELP)
    end
    local skip_attempted = mc.skip_attempted ~= false
    local limit = mc.cost_limit or 5
    local pick, why, mode = nil, nil, nil
    local looking = "loading the rest of the Atlas, no target found yet"
    if strategy == "Biome Farmer" then
        local biomes = words(mc.biomes)
        pick, why = route(nodes, mc, tier, blacklist, function(n)
            local b = tostring(n.biome or ""):lower()
            if b == "" or (skip_attempted and n.state.attempted) or n.state.completed then return false end
            for _, w in ipairs(biomes) do
                if b:find(w, 1, true) then return true end
            end
            return false
        end, limit, nil, "biome")
    elseif strategy == "Citadel Rusher" then
        local cmc = setmetatable({ allow_citadels = true }, { __index = mc })
        pick, why = route(nodes, cmc, tier, blacklist, function(n)
            if n.state.completed then return false end
            return n.state.citadel or n.map_type == "Citadel" or tostring(n.area or ""):find("Mothersoul", 1, true) ~= nil or n.state.wisps
        end, nil, nil, "citadel")
    elseif strategy == "Cleansed Farmer" then
        local function cleansed(n)
            return n.state.cleansed and not n.state.completed and not (skip_attempted and n.state.attempted)
        end
        pick, why = route(nodes, mc, tier, blacklist, cleansed, limit, nil, "cleansed")
        if not pick then
            if sweep(nodes, now) then return nil, looking, "wait" end
            pick, why = route(nodes, mc, tier, blacklist, function(n) return n.state.nexus and not n.state.completed end, nil, nil, "nexus")
        end
        if not pick then pick, why = route(nodes, mc, tier, blacklist, cleansed, nil, nil, "cleansed") end
    elseif strategy == "Corrupted Nexus Rusher" then
        pick, why = route(nodes, mc, tier, blacklist, function(n) return n.state.nexus and not n.state.completed end, nil, nil, "nexus")
    elseif strategy == "Deliriousness Farmer" then
        local max = mc.max_delirium or 200
        pick, why = route(nodes, mc, tier, blacklist, function(n)
            local depth = fog_depth(n)
            return depth ~= nil and depth <= max and not n.state.attempted and not n.state.completed and not n.state.in_fog
        end, nil, function(n) return (fog_depth(n) or 0) / 1000 end, "delirium fog")
        if not pick then
            pick, why = route(nodes, mc, tier, blacklist, function(n)
                return n.stats and n.stats.map_delirium_has_giga_mirror == 1 and not n.state.attempted and not n.state.completed
            end, nil, nil, "Grand Mirror")
        end
        if not pick then
            pick, why = route(nodes, mc, tier, blacklist, function(n)
                return n.stats and n.stats.map_atlas_node_has_delirium == 1 and not n.state.attempted and not n.state.completed
            end, nil, nil, "Delirium map")
        end
    elseif strategy == "Atlas Points" then
        pick, why, mode = atlas_points(mc, nodes, tier, blacklist, now)
        if mode then return nil, why, mode end
    end
    if pick then return pick, why end
    if strategy ~= "Atlas Points" and sweep(nodes, now) then return nil, looking, "wait" end
    local ex = expansion(nodes, mc, tier, blacklist)
    if ex then return ex, strategy .. ": nothing in reach, expanding the Atlas" end
    return nil, strategy .. ": no node fits"
end

function A.reset()
    flood = { asked = {}, tickets = {}, count = 0, last = nil }
    static_rows = nil
    if EF then EF.reset() end
    tiles = { loading = nil, attempts = {} }
    P.reset()
end

return A
