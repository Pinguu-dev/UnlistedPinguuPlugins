local P = require("bot.progression")

local A = {}

A.STRATEGIES = {
    "Default", "Biome Farmer", "Citadel Rusher", "Cleansed Farmer", "Corrupted Nexus Rusher", "Deliriousness Farmer", "Atlas Points",
    "Atlas Progression", "Jade Isles Rusher", "Manual Map Clearer",
}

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
        local ok, set = pcall(core.quests.is_league_flag_set, r.quest_flag)
        if ok and set == false then return false end
    end
    return true
end

function A.base_ok(n)
    if not A.quest_ok(n) then return false end
    if n.map_type and BLOCKED_TYPES[n.map_type] then return false end
    local label = (tostring(n.area or "") .. " " .. tostring(n.area_name or "") .. " " .. tostring(n.map_pin or "")):lower()
    if label:find("recruit", 1, true) or label:find("outpost", 1, true) or label:find("kingsmarch", 1, true) then return false end
    return true
end

function A.allowed(mc, n)
    local t = n.map_type
    local s = n.state or {}
    if not A.base_ok(n) then return false end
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

local function startable(mc, n, tier, blacklist, is_dest)
    if runnable(mc, n, tier, blacklist) then return true end
    return mc.dest_start == true and is_dest(n) and open_state(n, tier, blacklist) and A.base_ok(n)
end

local function search(nodes, mc, tier, blacklist, is_dest)
    local by_id = {}
    for _, n in ipairs(nodes) do by_id[n.id] = n end
    local attempted_cost = mc.attempted_cost or 1.5
    local function cost(n) return (n.state and n.state.attempted) and attempted_cost or 1 end
    local dist, origin, done, open = {}, {}, {}, {}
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
            if n and not s.completed and not s.failed and s.unlock_met ~= false and passable(mc, n, is_dest) then
                for _, c in ipairs(n.connections or {}) do
                    local m = by_id[c]
                    local ms = m and m.state or {}
                    if m and not done[c] and not ms.completed and not ms.failed and not blacklist[c] and (A.allowed(mc, m) or is_dest(m)) then
                        local nd = dist[id] + cost(m)
                        if nd < (dist[c] or math.huge) then
                            dist[c] = nd
                            origin[c] = origin[id]
                            open[#open + 1] = c
                        end
                    end
                end
            end
        end
    end
    return dist, origin, by_id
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
    local ok, r = pcall(core.endgame.load_tiles)
    if ok and type(r) == "table" and r.started == true then
        tiles.loading = { count = count, at = now }
        return true
    end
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

local function load_static(sel, nodes, count, now)
    local rows, xy = present_rows(nodes)
    local loading = false
    for _, r in ipairs(P.load_rows(sel)) do
        if r.x and r.y and not is_present(r, rows, xy) then
            loading = request_tile(r.x, r.y, count, now) or loading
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

function A.point_value(n, maxed)
    local r = P.static_row(n)
    local pts = r and r.points or 0
    if pts <= 0 then return 0 end
    if maxed and tree_maxed(r, maxed) then return 0 end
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
    local ok, set = pcall(core.quests.is_league_flag_set, r.quest_flag)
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
            local pts = r.points or 0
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
    for _, r in ipairs(P.statics()) do
        local key = tostring(r.x) .. "," .. tostring(r.y)
        local tries = tiles.attempts[key] or 0
        if r.x and r.y and tries < TILE_MAX_ATTEMPTS and (r.points or 0) > 0 and entry_met(r) and not is_present(r, rows, xy) then
            maxed = maxed or maxed_trees()
            if not tree_maxed(r, maxed) then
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
            local pts = r and r.points or 0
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
    local function is_dest(n)
        local r = P.static_row(n)
        return r ~= nil and (r.points or 0) > 0 and not tree_maxed(r, maxed) and not n.state.completed
    end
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
    for _, g in ipairs(P.GROUPS) do
        local s = P.next_state(p, g)
        if s then
            local target = s.next(s, nodes, dist)
            if target and dist[target.id] then
                if dist[target.id] < bd then best, bd, bs = target, dist[target.id], s end
            else
                pending[#pending + 1] = s
            end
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
        if #unguided > 0 and load_more(count, now) then return nil, "loading the Atlas for: " .. table.concat(unguided, ", "), "wait" end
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

function A.choose(mc, nodes, tier, blacklist)
    local strategy = mc.strategy or "Default"
    if strategy == "Default" or strategy == "Manual Map Clearer" then return nil end
    blacklist = blacklist or {}
    A.set_limits(mc)
    local now = core.get_update_time()
    if strategy == "Atlas Progression" then return progression(mc, nodes, tier, blacklist, now) end
    if strategy == "Jade Isles Rusher" then return jade_isles(mc, nodes, tier, blacklist, now) end
    local skip_attempted = mc.skip_attempted ~= false
    local limit = mc.cost_limit or 5
    local pick, why, mode = nil, nil, nil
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
        pick, why = route(nodes, mc, tier, blacklist, function(n)
            return n.state.cleansed and not n.state.completed and not (skip_attempted and n.state.attempted)
        end, limit, nil, "cleansed")
        if not pick then
            pick, why = route(nodes, mc, tier, blacklist, function(n) return n.state.nexus and not n.state.completed end, nil, nil, "nexus")
        end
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
    local ex = expansion(nodes, mc, tier, blacklist)
    if ex then return ex, strategy .. ": nothing in reach, expanding the Atlas" end
    return nil, strategy .. ": no node fits"
end

function A.reset()
    static_rows = nil
    tiles = { loading = nil, attempts = {} }
    P.reset()
end

return A
