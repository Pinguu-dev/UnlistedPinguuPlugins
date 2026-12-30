local Move = require("bot.move")
local P = require("bot.expedition.planner")
local S = require("bot.expedition.solve")
local Exact = require("bot.expedition.exact")
local Store = require("bot.store")
local Items = require("bot.items")
local okEF, EF = pcall(require, "bot.expfarmer")
if not okEF then EF = nil end

local M = {
    id = "expedition",
    name = "Runes of Aldur",
    icon = "bomb",
    scope = "map",
    text = "Runs Expeditions: scouts markers and detonators, prepares rune remnants (clears around them, picks the recipe), plans the explosive chain, places and detonates it, follows the chain, kills the Expedition monsters and takes the remnant rewards. Also runs standalone rune remnants, Expedition chests and the Verisium Geode, and hunts leftover excavations while the map objective is open.",
    defaults = {
        enabled = true, min_slots = 0, max_slots = 0, remnant_timeout = 180, leave_empty_logbook = true,
        reroll = false, reroll_below = 0, auto_pref_min = 0, auto_black_max = 0,
        preference = "", blacklist = "", relic_always = "", relic_preferred = "", relic_blacklist = "", skip_targets = {},
        show_plan = true, sublevels = false, chain_wait = 3, exact_seconds = 5, grab_range = 30, algorithm = P.DEFAULT_ALGORITHM,
    },
    priorities = {
        { key = "expedition", label = "Runes of Aldur", default = 1.4 },
        { key = "expedition_leftover", label = "Runes of Aldur Leftover Hunt", default = 0.5 },
    },
}

local REMNANT_PATH = "Metadata/MiscellaneousObjects/Expedition2/Expedition2Encounter"
local GEODE_PATH = "Metadata/MiscellaneousObjects/Expedition2/Expedition2BlackKnightVerisiumGeode"
local EXPLOSIVE_PATH = "Metadata/MiscellaneousObjects/Expedition/ExpeditionExplosive"
local CHEST_PREFIX = "Metadata/Chests/LeaguesExpedition"
local MONSTER_PREFIX = "Metadata/Monsters/LeagueExpedition"
local DAEMON_AO = "Metadata/Monsters/Daemon/Daemon.ao"
local CLEAR_RADIUS = 120
local SCOUT_DISTANCE = 92
local MATCH_RADIUS = 20
local CHAIN_STANDOFF = 30
local GRID_SIZE = 10
local EXPLOSION_RANGE = 30
local EXPLOSION_RANGE_SPECIAL = 37
local PLACEMENT_RANGE = 90
local PLACEMENT_RANGE_SPECIAL = 108
local START_INTERVAL_MS = 3000
local RESUME_GAP_MS = 5000
local SEND_SAFETY_MS = 1500
local REFRESH_MS = 400
local SCAN_MS = 1000
local PLAN_BUDGET_S = 0.006
local BASE = 100

local MARKER_INFO = {
    RunicMonster = { name = "Runic Monster", value = 7 },
    Monster = { name = "Monster", value = 1 },
    ChestCurrency = { name = "Currency Chest", value = 10 },
    ChestUniques = { name = "Unique Chest", value = 5 },
    ChestMetamorph = { name = "Metamorph Chest", value = 5 },
    ChestLeague = { name = "League Chest", value = 5 },
    ChestArmour = { name = "Armour Chest", value = 2 },
    ChestGems = { name = "Gem Chest", value = 2 },
    ChestTrinkets = { name = "Trinket Chest", value = 2 },
    ChestWeapon = { name = "Weapon Chest", value = 2 },
    UnknownChest = { name = "Unknown Chest", value = 2 },
}
local MARKER_ORDER = { "RunicMonster", "Monster", "ChestCurrency", "ChestUniques", "ChestMetamorph", "ChestLeague", "ChestArmour", "ChestGems", "ChestTrinkets", "ChestWeapon", "UnknownChest" }
local CHEST_AO = {
    ["chestleague.ao"] = "ChestLeague", ["chestarmour.ao"] = "ChestArmour", ["chestmetamorph.ao"] = "ChestMetamorph",
    ["chestgems.ao"] = "ChestGems", ["chestuniques.ao"] = "ChestUniques", ["chesttrinkets.ao"] = "ChestTrinkets",
    ["chestcurrency.ao"] = "ChestCurrency", ["chestweapon.ao"] = "ChestWeapon",
}

local function early_bias(base)
    return function(placed, max)
        if max <= 0 then return base end
        return base * (1 - placed / max)
    end
end

local ACTOR_INFO = {
    SubareaEntrance = { name = "Subarea Entrance", value = 100, path = "Metadata/Terrain/Gallows/Leagues/Expedition/Objects/ExpeditionSubareaEntrance" },
    HeathHenge = { name = "Heath Henge", value = 1000, always = true, path = "Metadata/Terrain/Gallows/Leagues/Expedition/Logbook_Heath/Objects/HeathHenge" },
    GoblinRelic = { name = "Goblin Relic", fn = early_bias(300), path = "Metadata/Terrain/Gallows/Leagues/Expedition/Logbook_Peninsula/Objects/GoblinRelic" },
    ArenaGate = { name = "Arena Gate", value = 150, path = "Metadata/Terrain/Gallows/Leagues/Expedition/Logbook_Peninsula/Objects/ArenaGate" },
    VerisiumSentry = { name = "Verisium Sentry", value = 150, path = "Metadata/MiscellaneousObjects/Sentinel/SentinelRandomEncounterObject" },
    ExpeditionRelic = { name = "Expedition Relic", path = "Metadata/MiscellaneousObjects/Expedition/ExpeditionRelic" },
    ArmourerStrongbox = { name = "Armourer Strongbox", value = 50, path = "Metadata/Chests/StrongBoxes/ArmourerStrongboxExpedition" },
    CasterStrongbox = { name = "Caster Strongbox", value = 50, path = "Metadata/Chests/StrongBoxes/CasterStrongboxExpedition" },
    LargeStrongbox = { name = "Large Strongbox", value = 50, path = "Metadata/Chests/StrongBoxes/LargeStrongboxExpedition" },
    MartialStrongbox = { name = "Martial Strongbox", value = 50, path = "Metadata/Chests/StrongBoxes/MartialStrongboxExpedition" },
    OrnateStrongbox = { name = "Ornate Strongbox", value = 50, path = "Metadata/Chests/StrongBoxes/OrnateStrongboxExpedition" },
    ResearchStrongbox = { name = "Research Strongbox", value = 50, path = "Metadata/Chests/StrongBoxes/ResearchStrongboxExpedition" },
    BoxesOfGold = { name = "Boxes of Gold", value = 50, path = "Metadata/Terrain/Gallows/Leagues/Expedition/Objects/ExplodingFill_BoxxesofGold" },
    BeastSkin = { name = "Beast Skin", value = 40, path = "Metadata/Terrain/Leagues/Expedition/Objects/ExpeditionBeastSkin" },
    KaruiGate = { name = "Karui Gate", value = 40, path = "Metadata/Terrain/Leagues/Expedition/Objects/ExpeditionKaruiGateExplodable" },
    KaruiTotem = { name = "Karui Totem", value = 50, path = "Metadata/Terrain/Gallows/Leagues/Expedition/Logbook_Wastes/Objects/Totem" },
    GenericShatterable = { name = "Generic Shatterable", value = 3, path = "Metadata/Chests/LeaguesExpedition/GenericShatterable" },
    OilWell = { name = "Oil Well", value = 0, path = "Metadata/Terrain/Gallows/Leagues/Expedition/Logbook_Basin/Objects/OilWell" },
    OvergrownClam = { name = "Overgrown Clam", value = 100, path = "Metadata/Terrain/Gallows/Leagues/Expedition/Logbook_Reef/Objects/ClamChest" },
    SirenEgg = { name = "Siren Egg", value = 7, path = "Metadata/Terrain/Gallows/Leagues/Expedition/Logbook_Reef/Objects/SirenEgg" },
    WispTrapWild = { name = "Wisp Trap (Wild)", fn = early_bias(200), path = "Metadata/Terrain/Gallows/Leagues/Expedition/Logbook_Prairie/Objects/WispTrap_Wild" },
    WispTrapPrimal = { name = "Wisp Trap (Primal)", fn = early_bias(200), path = "Metadata/Terrain/Gallows/Leagues/Expedition/Logbook_Prairie/Objects/WispTrap_Primal" },
    WispTrapVivid = { name = "Wisp Trap (Vivid)", fn = early_bias(200), path = "Metadata/Terrain/Gallows/Leagues/Expedition/Logbook_Prairie/Objects/WispTrap_Vivid" },
}
local ACTOR_ORDER = {
    "SubareaEntrance", "HeathHenge", "GoblinRelic", "ArenaGate", "VerisiumSentry", "ExpeditionRelic", "ArmourerStrongbox",
    "CasterStrongbox", "LargeStrongbox", "MartialStrongbox", "OrnateStrongbox", "ResearchStrongbox", "BoxesOfGold", "BeastSkin",
    "KaruiGate", "KaruiTotem", "GenericShatterable", "OilWell", "OvergrownClam", "SirenEgg", "WispTrapWild", "WispTrapPrimal", "WispTrapVivid",
}
local ACTOR_BY_PATH = {}
for t, info in pairs(ACTOR_INFO) do ACTOR_BY_PATH[info.path] = t end
local ENCASED_NAME = "Encased Boss Monster"
local REMNANT_BASE_VALUE = 100
local PREF_MIN, PREF_MAX = 1.5, 10
local BOSS_FLOOR, BOSS_RATIO = 120, 1

M.TARGET_NAMES = {}
for _, t in ipairs(MARKER_ORDER) do M.TARGET_NAMES[#M.TARGET_NAMES + 1] = MARKER_INFO[t].name end
for _, t in ipairs(ACTOR_ORDER) do
    if not ACTOR_INFO[t].always then M.TARGET_NAMES[#M.TARGET_NAMES + 1] = ACTOR_INFO[t].name end
end
M.TARGET_NAMES[#M.TARGET_NAMES + 1] = ENCASED_NAME

local function fresh()
    return {
        declined = {}, skipped = {}, fired = {}, class = {}, prog = {}, records = {}, closest = {}, reach = {},
        det_pos = {}, known = {},
        plan = nil, snap = nil, snap_at = -math.huge, scan = nil, scan_at = -math.huge, tasks = {}, refresh_at = -math.huge,
        recipe_values = {}, counts = {}, visited = {}, view = nil, sends = {}, place = {}, rerolled = {}, chain = {}, chain_checked = {}, orbit = nil, sub = nil,
    }
end

local st = fresh()

M.keep_on_resume = true

function M.on_area()
    st = fresh()
end

local function dist(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

local function pos_of(e)
    local ok, p = pcall(e.get_position, e)
    return ok and p or nil
end

local function id_of(e)
    local ok, id = pcall(e.get_id, e)
    return ok and id or nil
end

local function path_of(e)
    local ok, p = pcall(e.get_path, e)
    return ok and tostring(p or "") or ""
end

local function ao_of(e)
    local ok, p = pcall(e.get_animated_path, e)
    return ok and p or nil
end

local function states_of(e)
    local ok, s = pcall(e.get_state_machine, e)
    return ok and type(s) == "table" and s or {}
end

local function targetable(e)
    local ok, v = pcall(e.is_targetable, e)
    return ok and v == true
end

local function alive(e)
    local ok, v = pcall(e.is_alive, e)
    return ok and v == true
end

local function size_of(e)
    local ok, z = pcall(e.get_object_size, e)
    if not ok or type(z) ~= "table" then return 0 end
    return math.max(0, tonumber(z.footprint) or tonumber(z.size) or 0)
end

local function split(text)
    local out = {}
    for w in string.gmatch(tostring(text or ""), "[^,]+") do
        local s = w:gsub("^%s+", ""):gsub("%s+$", "")
        if s ~= "" then out[#out + 1] = s end
    end
    return out
end

local function set_of(list)
    local s = {}
    for _, v in ipairs(list) do s[v] = true end
    return s
end

local function reachable(ctx, cell, radius)
    local key = math.floor(cell.x) .. "," .. math.floor(cell.y) .. ":" .. tostring(radius or 0)
    local r = st.reach[key]
    if r and ctx.now - r.at < 2000 then return r.ok end
    local ok, res = pcall(core.nav.is_reachable, { x = math.floor(cell.x + 0.5), y = math.floor(cell.y + 0.5) }, radius or 0, { links = true })
    local v = ok and res == true
    st.reach[key] = { at = ctx.now, ok = v }
    return v
end

local function in_logbook(ctx)
    return tostring(ctx.area:get_id() or ""):find("ExpeditionLogBook", 1, true) == 1
end

local function special_zone(ctx)
    if ctx.area:get_id() == "G4_13" then return true end
    local ok, t = pcall(ctx.area.get_area_type, ctx.area)
    return ok and (t == 39 or t == 28)
end

local function area_stat(ctx, key)
    local ok, stats = pcall(ctx.area.get_stats, ctx.area)
    return ok and type(stats) == "table" and tonumber(stats[key]) or 0
end

local RADIUS_MS = 1000

local function radius_info()
    local now = core.get_update_time()
    if st.radius and now - st.radius_at < RADIUS_MS then return st.radius end
    local ok, r = pcall(core.league.expedition.get_radius)
    if not ok or type(r) ~= "table" then return {} end
    st.radius, st.radius_at = r, now
    return r
end

local function explosion_base(ctx)
    local r = radius_info()
    if type(r.grand) == "boolean" then return r.grand and EXPLOSION_RANGE_SPECIAL or EXPLOSION_RANGE end
    return special_zone(ctx) and EXPLOSION_RANGE_SPECIAL or EXPLOSION_RANGE
end

local function check_cells(cells, from, placed)
    if #cells == 0 then return {} end
    local opts = { from = from }
    if placed then
        local list = {}
        for i, p in ipairs(placed) do list[i] = { x = math.floor(p.x + 0.5), y = math.floor(p.y + 0.5) } end
        opts.placed = list
    end
    local ok, res = pcall(core.league.expedition.check_placements, cells, opts)
    if ok and type(res) == "table" then return res end
    return nil
end

local function placement_ok(x, y)
    local ok, v = pcall(core.league.expedition.check_placement, x, y)
    if ok and type(v) == "table" then return v.ok == true and v.lands ~= false end
    local okC, can = pcall(core.league.expedition.can_place_at, x, y)
    return okC and can == true
end

local function explosion_stat(ctx)
    local r = radius_info()
    return tonumber(r.stat) or area_stat(ctx, "map_expedition_explosion_radius_+%")
end

local function explosion_area_stat(ctx)
    return tonumber(radius_info().aoe_stat) or area_stat(ctx, "map_expedition_explosion_area_of_effect_+%")
end

local function explosion_range(ctx)
    return P.effective_range(explosion_base(ctx), explosion_stat(ctx), explosion_area_stat(ctx), 0)
end

local function placement_range(ctx)
    local r = radius_info()
    if tonumber(r.reach) and r.reach > 0 then return r.reach end
    local base = special_zone(ctx) and PLACEMENT_RANGE_SPECIAL or PLACEMENT_RANGE
    local stat = tonumber(r.distance_stat) or area_stat(ctx, "map_expedition_maximum_placement_distance_+%")
    return math.floor(base * (stat + 100) / 100)
end

local function classify_marker(ao)
    if ao == nil then return nil end
    local low = tostring(ao):lower()
    if low:find("elitemarker", 1, true) then return "RunicMonster" end
    if low:find("monstermarker", 1, true) then return "Monster" end
    for k, v in pairs(CHEST_AO) do
        if low:find(k, 1, true) then return v end
    end
    if low:find("chestmarker", 1, true) then return "UnknownChest" end
    return nil
end

local function skip_set(mc)
    return type(mc.skip_targets) == "table" and mc.skip_targets or {}
end

local function marker_enabled(mc, t)
    local info = MARKER_INFO[t]
    return info ~= nil and not skip_set(mc)[info.name]
end

local function actor_enabled(mc, t)
    local info = ACTOR_INFO[t]
    if not info then return false end
    if info.always then return true end
    if t == "SubareaEntrance" and mc.sublevels ~= true then return false end
    return not skip_set(mc)[info.name]
end

local function price_ex(id)
    local ok, p = pcall(core.economy.get_price, id)
    if not ok or type(p) ~= "table" then
        local okD, row = pcall(core.data.get, "BaseItemTypes:" .. tostring(id))
        if okD and type(row) == "table" and type(row.Name) == "string" then ok, p = pcall(core.economy.get_price, row.Name) end
    end
    if ok and type(p) == "table" then return tonumber(p.exalted) or 0 end
    return 0
end

local function collect_items(t, out, depth)
    if depth > 3 or type(t) ~= "table" then return end
    for _, v in pairs(t) do
        if type(v) == "string" and v:sub(1, 15) == "Metadata/Items/" then
            out[#out + 1] = v
        elseif type(v) == "table" then
            collect_items(v, out, depth + 1)
        end
    end
end

local function recipe_value(ctx, id)
    local c = st.recipe_values[id]
    if c and (c.v > 0 or ctx.now - c.at < 10000) then return c.v end
    local ok, row = pcall(core.data.get, "Expedition2Recipes:" .. tostring(id))
    local items = {}
    if ok and type(row) == "table" then
        if type(row.Reward) == "number" then
            local okb, base = pcall(core.data.get, "BaseItemTypes#" .. tostring(row.Reward))
            if okb and type(base) == "table" and type(base.Id) == "string" then items[1] = base.Id end
        end
        if #items == 0 then collect_items(row, items, 0) end
    end
    local qty = 1
    if ok and type(row) == "table" and tonumber(row.RewardCount) and row.RewardCount > 0 then qty = row.RewardCount end
    if ok and type(row) == "table" and qty == 1 then
        for k, v in pairs(row) do
            if type(v) == "number" and tostring(k):lower():find("quantity", 1, true) and v > 0 then qty = v end
        end
    end
    if qty == 1 then qty = tonumber(tostring(id):match("(%d+)$")) or 1 end
    local v = items[1] and price_ex(items[1]) * qty or 0
    st.recipe_values[id] = { v = v, at = ctx.now }
    return v
end

local function choose_recipe(ctx, r, pref, black)
    local cands, by_id = {}, {}
    for _, t in ipairs(r.takeable or {}) do
        if t.discovered and t.unlocked ~= false and not black[t.recipe] then
            cands[#cands + 1] = t
            by_id[t.recipe] = t
        end
    end
    if #cands == 0 then return nil end
    for _, id in ipairs(pref) do
        if by_id[id] then return by_id[id] end
    end
    local best, bv = nil, -1
    for _, t in ipairs(cands) do
        local v = recipe_value(ctx, t.recipe)
        if v > bv then best, bv = t, v end
    end
    if bv > 0 then return best end
    return cands[1]
end

local function remnant_blacklisted(r, black)
    local any = false
    for _, t in ipairs(r.takeable or {}) do
        if t.discovered then
            any = true
            if not black[t.recipe] then return false end
        end
    end
    return any
end

local wishes = { preference = nil, blacklist = nil, pref = {}, black = {} }

local function prefs(mc)
    if wishes.preference ~= mc.preference then wishes.preference, wishes.pref = mc.preference, split(mc.preference) end
    if wishes.blacklist ~= mc.blacklist then wishes.blacklist, wishes.black = mc.blacklist, set_of(split(mc.blacklist)) end
    return wishes.pref, wishes.black
end

local function desired_for(ctx, mc, r)
    local pref, black = prefs(mc)
    return choose_recipe(ctx, r, pref, black)
end

local function wants_reroll(ctx, mc, r)
    if not mc.reroll or r.can_reroll ~= true or st.rerolled[r.id] then return false end
    if r.state ~= 1 and r.state ~= 2 then return false end
    local pref, black = prefs(mc)
    local d = choose_recipe(ctx, r, pref, black)
    if d == nil then return true end
    for _, id in ipairs(pref) do
        if id == d.recipe then return false end
    end
    local min = tonumber(mc.reroll_below) or 0
    if min > 0 then return recipe_value(ctx, d.recipe) < min end
    return #pref > 0
end

local function passes_slots(mc, r)
    local lo = (mc.min_slots or 0) > 0 and mc.min_slots or nil
    local hi = (mc.max_slots or 0) > 0 and mc.max_slots or nil
    if lo and hi and hi < lo then lo, hi = hi, lo end
    local n = r.sockets or 0
    if lo and n < lo then return false end
    if hi and n > hi then return false end
    return true
end

local function actionable(s)
    return s == 0 or s == 1 or s == 2 or s == 5 or s == 6
end

local function clear_progress(id)
    st.prog[id] = nil
end

local function mark_progress(ctx, id, sig)
    local p = st.prog[id] or {}
    st.prog[id] = p
    if p.seen == nil or ctx.now - p.seen > RESUME_GAP_MS or p.sig ~= sig then
        p.last = ctx.now
        p.sig = sig
    end
    p.seen = ctx.now
end

local function stalled(ctx, id, timeout_ms)
    local p = st.prog[id]
    if not p or p.started then return false end
    return p.last ~= nil and ctx.now - p.last >= timeout_ms
end

local function mark_started(id)
    clear_progress(id)
    st.prog[id] = { started = true }
end

local function timeout_ms(ctx)
    return (ctx.mcfg(M.id).remnant_timeout or 180) * 1000
end

local function clear_plan()
    st.plan = nil
end

local function decline(id)
    st.declined[id] = true
    st.class[id] = nil
    clear_progress(id)
    if st.plan and st.plan.remnant_ids[id] then clear_plan() end
end

local function set_class(id, c)
    st.class[id] = c
    clear_progress(id)
end

local function close_panel()
    pcall(core.game_ui.close, "expedition_remnant", { queued = true })
end

local function panel_open(r)
    if r and r.panel_open == true then return true end
    local ok, v = pcall(core.game_ui.is_open, "expedition_remnant")
    return ok and v == true
end

local MARKERS_MS = 1000

local function read_markers(now)
    if st.markers and now - st.markers_at < MARKERS_MS then return st.markers end
    local out = {}
    local ok, markers = pcall(core.league.expedition.get_markers)
    for _, m in ipairs(ok and type(markers) == "table" and markers or {}) do
        local e = m.entity
        local p = e and pos_of(e)
        local id = e and id_of(e)
        if p and id then
            local ao = m.ao_path or ao_of(e)
            out[#out + 1] = { id = id, entity = e, pos = p, path = path_of(e), type = classify_marker(ao), size = tonumber(m.extent) or size_of(e) }
        end
    end
    st.markers, st.markers_at = out, now
    return out
end

local function snapshot(ctx)
    if st.snap and ctx.now - st.snap_at < 150 then return st.snap end
    local s = { exc = {}, detonators = {}, markers = {}, remnants = {}, by_id = {}, explosives = {}, positions = {} }
    local okX, exc = pcall(core.league.expedition.get_excavations)
    local det_ents = core.object_manager.get_entities({ path_contains = "ExpeditionDetonator" }) or {}
    for _, x in ipairs(okX and type(exc) == "table" and exc or {}) do
        local det = x.detonator
        local known = det and (det.x ~= 0 or det.y ~= 0)
        if x.entity == nil and known then
            local function nearest_to(cell, limit)
                local best, bd = nil, limit
                for _, e in ipairs(det_ents) do
                    local p = pos_of(e)
                    local d = p and dist(p, cell)
                    if d and d <= bd then best, bd = e, d end
                end
                return best
            end
            local saved = st.det_pos[x.index]
            x.entity = nearest_to(det, MATCH_RADIUS) or (saved and nearest_to(saved, MATCH_RADIUS))
            if x.entity == nil and #(x.deployed or {}) > 0 then
                x.entity = nearest_to(x.deployed[1], placement_range(ctx) + MATCH_RADIUS)
            end
        end
        local real = x.entity and pos_of(x.entity)
        if real then
            st.det_pos[x.index] = { x = real.x, y = real.y }
            det, known = real, true
        elseif st.det_pos[x.index] and #(x.deployed or {}) > 0 then
            det, known = st.det_pos[x.index], true
        end
        local row = {
            index = x.index, det = known and { x = det.x, y = det.y } or nil, entity = x.entity, left = x.left, max = x.max,
            deployed = x.deployed or {}, state = x.state,
        }
        s.exc[#s.exc + 1] = row
        if row.det then s.positions[#s.positions + 1] = row.det end
        if x.entity then
            local p = pos_of(x.entity)
            local id = id_of(x.entity)
            if p and id then
                s.detonators[#s.detonators + 1] = { id = id, entity = x.entity, pos = p, exc = row, targetable = targetable(x.entity), distance = dist(ctx.pos, p) }
            end
        end
    end
    table.sort(s.detonators, function(a, b) return a.distance < b.distance end)
    s.markers = read_markers(ctx.now)
    local okR, rems = pcall(core.league.expedition.get_rune_remnants)
    for _, r in ipairs(okR and type(rems) == "table" and rems or {}) do
        local e = r.entity
        local p = e and pos_of(e)
        local id = e and id_of(e)
        if p and id then
            local a = states_of(e).activated
            if a == nil then a = r.state end
            local row = {
                id = id, entity = e, pos = p, state = a, sockets = r.sockets, takeable = r.takeable, chosen = r.chosen,
                panel_open = r.panel_open, can_reroll = r.can_reroll, size = 0, targetable = targetable(e), distance = dist(ctx.pos, p),
            }
            s.remnants[#s.remnants + 1] = row
            s.by_id[id] = row
        end
    end
    table.sort(s.remnants, function(a, b) return a.distance < b.distance end)
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = EXPLOSIVE_PATH }) or {}) do
        local p = pos_of(e)
        local id = id_of(e)
        if p and id and path_of(e) == EXPLOSIVE_PATH then
            s.explosives[#s.explosives + 1] = { id = id, entity = e, pos = p }
        end
    end
    st.snap, st.snap_at = s, ctx.now
    return s
end

local function is_spirit(path)
    return tostring(path or ""):find("TormentedSpirits", 1, true) ~= nil
end

local function has_expedition_mod(e)
    local ok, mods = pcall(e.get_mods, e)
    if not ok or type(mods) ~= "table" then return false end
    for _, m in ipairs(mods) do
        if tostring(m.id or ""):find("ExpeditionMonsterMod", 1, true) == 1 then return true end
    end
    return false
end

local MOD_RETRY_MS = 5000

local function known(e, id)
    local k = st.known[id]
    if not k then
        local path = path_of(e)
        k = { skip = is_spirit(path) or path:find("RuneEncounterController", 1, true) ~= nil, ours = path:find(MONSTER_PREFIX, 1, true) == 1, mod_at = -math.huge }
        if path == "" then return k end
        st.known[id] = k
    end
    return k
end

local function modded(e, k, now)
    if not k.mod and now - k.mod_at >= MOD_RETRY_MS then
        k.mod, k.mod_at = has_expedition_mod(e), now
    end
    return k.mod
end

local function scan(ctx)
    if st.scan and ctx.now - st.scan_at < SCAN_MS then return st.scan end
    local s = { actors = {}, encased = {}, monsters = {}, chests = {}, geodes = {} }
    local seen = {}
    local function add_actor(e)
        local id = id_of(e)
        if not id or seen[id] then return end
        seen[id] = true
        local path = path_of(e)
        local t = ACTOR_BY_PATH[path]
        local p = pos_of(e)
        if t and p then s.actors[#s.actors + 1] = { id = id, entity = e, pos = p, type = t, size = size_of(e) } end
        if path == GEODE_PATH and p then s.geodes[#s.geodes + 1] = { id = id, entity = e, pos = p } end
        if path:find(CHEST_PREFIX, 1, true) == 1 and p then
            local okO, opened = pcall(e.is_opened, e)
            if not (okO and opened == true) then s.chests[#s.chests + 1] = { id = id, entity = e, pos = p } end
        end
    end
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Expedition" }) or {}) do add_actor(e) end
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "SentinelRandomEncounterObject" }) or {}) do add_actor(e) end
    for _, e in ipairs(core.object_manager.get_entities({ kind = "monster" }) or {}) do
        local id = id_of(e)
        local k = id and known(e, id)
        if k and not k.skip and alive(e) then
            local p = pos_of(e)
            if p then
                if not targetable(e) then
                    local sm = states_of(e)
                    if sm.boss_life_bar ~= nil and sm.inherent_explosion_radius ~= nil then
                        s.encased[#s.encased + 1] = { id = id, entity = e, pos = p, size = size_of(e) }
                    end
                end
                local okH, hostile = pcall(e.is_hostile, e)
                if okH and hostile ~= false and (k.ours or (dist(ctx.pos, p) <= 200 and modded(e, k, ctx.now))) and not ctx.bot.is_ignored(id) and ao_of(e) ~= DAEMON_AO then
                    s.monsters[#s.monsters + 1] = { id = id, entity = e, pos = p }
                end
            end
        end
    end
    st.scan, st.scan_at = s, ctx.now
    return s
end

local function nearest_monster(ctx)
    if st.nearest_at == ctx.now then return st.nearest end
    local best, best_immune, bd = nil, true, math.huge
    for _, m in ipairs(scan(ctx).monsters) do
        if alive(m.entity) and targetable(m.entity) and reachable(ctx, m.pos, 0) then
            local okC, immune = pcall(m.entity.cannot_be_damaged, m.entity)
            immune = okC and immune == true
            local d = dist(ctx.pos, m.pos)
            if (immune == best_immune and d < bd) or (not immune and best_immune) then
                best, best_immune, bd = m, immune, d
            end
        end
    end
    st.nearest, st.nearest_at = best, ctx.now
    return best
end

local function reachable_geode(ctx)
    for _, g in ipairs(scan(ctx).geodes) do
        if targetable(g.entity) and reachable(ctx, g.pos, 24) then return g end
    end
    return nil
end

local function excavation_of(s, det_pos)
    local best, bd = nil, math.huge
    for _, x in ipairs(s.exc) do
        if x.det then
            local d = dist(det_pos, x.det)
            if d < bd then best, bd = x, d end
        end
    end
    if best and bd <= MATCH_RADIUS then return best end
    return nil
end

local function owning_excavation(s, loc)
    local best, bd = nil, math.huge
    for _, x in ipairs(s.exc) do
        if x.det then
            local d = dist(loc, x.det)
            if d < bd then best, bd = x, d end
        end
    end
    return best
end

local function belongs(s, loc, det_pos)
    if #s.positions == 0 then return true end
    local nearest, nd = nil, math.huge
    for _, p in ipairs(s.positions) do
        local d = dist(loc, p)
        if d < nd then nearest, nd = p, d end
    end
    return nearest ~= nil and dist(det_pos, nearest) <= MATCH_RADIUS
end

local function detonation_started(e)
    return states_of(e).activated == 1
end

local function excavation_done(x)
    if st.skipped[x.index] then return true end
    if x.entity and not targetable(x.entity) then return true end
    return false
end

local function awaiting(ctx, x)
    if not x.det or st.skipped[x.index] or st.fired[x.index] then return false end
    if x.entity then return targetable(x.entity) and not detonation_started(x.entity) end
    return #x.deployed > 0 or (in_logbook(ctx) and (x.left or 0) > 0)
end

local function unfinished_owning(ctx, s, loc)
    local own = owning_excavation(s, loc)
    if not own or excavation_done(own) then return false end
    if awaiting(ctx, own) then return true end
    for _, d in ipairs(s.detonators) do
        if d.targetable and dist(d.pos, own.det) <= MATCH_RADIUS then return true end
    end
    return false
end

local function footprint(ctx, s, det_pos, exc)
    local locs = { det_pos }
    for _, m in ipairs(s.markers) do
        if m.path ~= REMNANT_PATH and belongs(s, m.pos, det_pos) then locs[#locs + 1] = m.pos end
    end
    for _, p in ipairs(exc and exc.deployed or {}) do locs[#locs + 1] = p end
    local sc = scan(ctx)
    for _, a in ipairs(sc.actors) do
        if belongs(s, a.pos, det_pos) then locs[#locs + 1] = a.pos end
    end
    for _, m in ipairs(sc.encased) do
        if belongs(s, m.pos, det_pos) then locs[#locs + 1] = m.pos end
    end
    return locs
end

local function within_action(ctx, loc, fp)
    local reach = placement_range(ctx)
    for _, a in ipairs(fp) do
        if dist(loc, a) <= reach then return true end
    end
    return false
end

local function in_scope(ctx, loc, fp)
    if in_logbook(ctx) then return true end
    return fp ~= nil and within_action(ctx, loc, fp)
end

local function members_of(ctx, s, fp)
    local mc = ctx.mcfg(M.id)
    local out = {}
    for _, r in ipairs(s.remnants) do
        if not st.declined[r.id] and st.class[r.id] ~= "Standalone" and in_scope(ctx, r.pos, fp) then
            out[#out + 1] = { r = r, desired = desired_for(ctx, mc, r) }
        end
    end
    table.sort(out, function(a, b) return a.r.id < b.r.id end)
    return out
end

local function covered(loc, positions, buffer)
    for _, p in ipairs(positions) do
        if dist(loc, p) <= buffer then return true end
    end
    return false
end

local function flow_target(ctx, entry, positions)
    if entry.desired == nil then return false end
    local id = entry.r.id
    if st.class[id] == "Standalone" or st.declined[id] then return false end
    if not passes_slots(ctx.mcfg(M.id), entry.r) then return false end
    return covered(entry.r.pos, positions, explosion_range(ctx) + (entry.r.size or 0))
end

local function remnant_to_prepare(ctx, members, deployed)
    for _, m in ipairs(members) do
        local s = m.r.state
        if s ~= 5 and actionable(s) and m.r.chosen == nil and flow_target(ctx, m, deployed) then return m.r end
    end
    return nil
end

local function live_explosives(s, det_pos, exc, range)
    local by_id, used, ordered = {}, {}, {}
    for _, x in ipairs(s.explosives) do by_id[x.id] = x end
    for _, p in ipairs(exc and exc.deployed or {}) do
        local best, bd = nil, math.huge
        for id, x in pairs(by_id) do
            if not used[id] then
                local d = dist(x.pos, p)
                if d < bd then best, bd = x, d end
            end
        end
        if best and bd <= range then
            used[best.id] = true
            ordered[#ordered + 1] = best
        end
    end
    for id, x in pairs(by_id) do
        if not used[id] then ordered[#ordered + 1] = x end
    end
    local anchor = det_pos
    if not anchor and s.detonators[1] then anchor = s.detonators[1].pos end
    if anchor then
        table.sort(ordered, function(a, b) return dist(a.pos, anchor) < dist(b.pos, anchor) end)
    end
    return ordered
end

local function chain_frontier(list)
    for _, x in ipairs(list) do
        local ok, a = pcall(x.entity.get_animation, x.entity)
        local name = ok and type(a) == "table" and a.name or nil
        if name and tostring(name):find("^activate_") then return x end
    end
    for _, x in ipairs(list) do
        if states_of(x.entity).activated == 0 then return x end
    end
    return list[1]
end

local CHAIN_KEY = "exped_chain"

local function chain_save(ctx, c)
    local first = c.cells[1]
    pcall(core.storage.set, CHAIN_KEY, { area = ctx.area:get_id(), x = first.x, y = first.y, n = #c.cells, i = c.i })
end

local function chain_start(ctx, idx, cells, i)
    if #cells == 0 then return nil end
    local copy = {}
    for k, p in ipairs(cells) do copy[k] = { x = p.x, y = p.y } end
    local c = { cells = copy, i = i, fails = 0 }
    st.chain[idx] = c
    chain_save(ctx, c)
    return c
end

local function chain_live(s, cell)
    for _, x in ipairs(s.explosives) do
        if dist(x.pos, cell) <= 12 then
            local a = states_of(x.entity).activated
            if a == nil or a == 0 then return true end
        end
    end
    return false
end

local function chain_of(ctx, s, exc)
    local c = st.chain[exc.index]
    if c then return c end
    local cells = exc.deployed or {}
    if #cells == 0 then return nil end
    if not st.chain_checked[exc.index] then
        st.chain_checked[exc.index] = true
        local ok, v = pcall(core.storage.get, CHAIN_KEY)
        if ok and type(v) == "table" and v.area == ctx.area:get_id() and v.n == #cells and v.x == cells[1].x and v.y == cells[1].y then
            st.fired[exc.index] = true
            core.log("Bot: Expedition chain resumed at explosion " .. tostring(v.i) .. " of " .. #cells)
            return chain_start(ctx, exc.index, cells, v.i)
        end
    end
    if not st.fired[exc.index] then return nil end
    for i, cell in ipairs(cells) do
        if chain_live(s, cell) then return chain_start(ctx, exc.index, cells, i) end
    end
    return nil
end

local function chain_pending(idx)
    local c = st.chain[idx]
    if c and c.i <= #c.cells then return c end
    return nil
end

local function approach_point(ctx, target, standoff)
    local d = dist(ctx.pos, target)
    if d <= standoff then return nil end
    return { x = target.x + (ctx.pos.x - target.x) / d * standoff, y = target.y + (ctx.pos.y - target.y) / d * standoff }
end

local function det_by_index(s, index)
    for _, x in ipairs(s.exc) do
        if x.index == index then return x end
    end
    return nil
end

local function incomplete(ctx, s, exc, locs, members)
    local det = exc and exc.entity
    local done = det == nil or not targetable(det) or detonation_started(det)
    if det and not done and (exc.left == nil or exc.left > 0) then return "detonator_active", { entity = det, pos = pos_of(det) } end
    if done and exc and chain_pending(exc.index) then return "chain", nil end
    local mon = nearest_monster(ctx)
    if mon then return "expedition_monster", mon end
    local list = live_explosives(s, exc and exc.det, exc, placement_range(ctx))
    local fr = chain_frontier(list)
    if fr then return "chain_frontier", fr end
    for _, m in ipairs(members) do
        local state = m.r.state
        if state == 6 and m.r.targetable then return "lootable_remnant", m.r end
        if flow_target(ctx, m, locs) then
            if not done and (state == 0 or state == 5) then return "unreachable_remnant", m.r end
            if m.r.targetable and state ~= 0 and state ~= 1 and state ~= 2 and state ~= 5 then return "lootable_remnant", m.r end
        end
    end
    return nil, nil
end

local function record_locs(exc, s, ctx)
    local locs = {}
    for _, p in ipairs(exc and exc.deployed or {}) do locs[#locs + 1] = { x = p.x, y = p.y } end
    if #locs == 0 then
        for _, x in ipairs(live_explosives(s, exc and exc.det, exc, placement_range(ctx))) do locs[#locs + 1] = x.pos end
    end
    return locs
end

local function incomplete_for(ctx, s, exc)
    if st.skipped[exc.index] then return nil end
    chain_of(ctx, s, exc)
    local locs = record_locs(exc, s, ctx)
    local cluster = exc.entity and exc.det and footprint(ctx, s, exc.det, exc) or locs
    local members = members_of(ctx, s, cluster)
    return incomplete(ctx, s, exc, locs, members)
end

local function reconcile(ctx, s)
    for idx in pairs(st.records) do
        local x = det_by_index(s, idx)
        if not x or not incomplete_for(ctx, s, x) then st.records[idx] = nil end
    end
    for _, x in ipairs(s.exc) do
        if not st.records[x.index] and not st.skipped[x.index] and incomplete_for(ctx, s, x) then
            local locs = record_locs(x, s, ctx)
            if #locs > 0 then
                st.records[x.index] = { locs = locs }
                chain_of(ctx, s, x)
                core.log("Bot: Expedition rebuilt the detonation record of excavation " .. tostring(x.index) .. " (" .. #locs .. " explosives)")
            end
        end
    end
end

local function relic_classifier(mc)
    local always = set_of(split(mc.relic_always))
    local preferred = set_of(split(mc.relic_preferred))
    local black = set_of(split(mc.relic_blacklist))
    return function(e)
        local has_always, has_pref, has_black = false, false, false
        local ok, mods = pcall(e.get_mods, e)
        for _, m in ipairs(ok and type(mods) == "table" and mods or {}) do
            local name = tostring(m.id or "")
            if name:find("ExpeditionRelicUpside", 1, true) == 1 then
                if always[name] then has_always = true elseif preferred[name] then has_pref = true end
            elseif name:find("ExpeditionRelicDownside", 1, true) == 1 and black[name] then
                has_black = true
            end
        end
        if has_always then return "ALWAYS" end
        if has_black then return "FORBIDDEN" end
        if has_pref then return "PREFERRED" end
        return "PLAIN"
    end
end

local function linear(first, last)
    return function(placed, max)
        if max <= 1 then return first end
        return first + (last - first) * (placed / (max - 1))
    end
end

local function relic_value(cat, base)
    if cat == "ALWAYS" then return linear(base * 2.5, base * 2.1) end
    if cat == "PREFERRED" then return base end
    if cat == "PLAIN" then return base * 0.5 end
    return 0
end

local function rank_t(rank, total)
    if rank == nil or total == nil or total <= 0 then return 0 end
    if total == 1 then return 1 end
    rank = math.max(1, math.min(total, rank))
    return (total - rank) / (total - 1)
end

local function build_targets(ctx, s, det_pos, fp)
    local mc = ctx.mcfg(M.id)
    local targets, forbidden = {}, {}
    local marker_total = 0
    local marker_set = {}
    for _, m in ipairs(s.markers) do
        if m.type and marker_enabled(mc, m.type) and belongs(s, m.pos, det_pos) then
            local v = MARKER_INFO[m.type].value
            marker_total += v
            marker_set[m.id] = true
            targets[#targets + 1] = { kind = "marker", markerType = m.type, x = m.pos.x, y = m.pos.y, value = v, size = m.size }
        end
    end
    local base = math.max(marker_total, REMNANT_BASE_VALUE)
    local classify = relic_classifier(mc)
    local sc = scan(ctx)
    for _, t in ipairs(ACTOR_ORDER) do
        if actor_enabled(mc, t) then
            for _, a in ipairs(sc.actors) do
                if a.type == t and belongs(s, a.pos, det_pos) then
                    local value, cat
                    if t == "ExpeditionRelic" then
                        cat = classify(a.entity)
                        value = relic_value(cat, base)
                    else
                        value = ACTOR_INFO[t].fn or ACTOR_INFO[t].value
                    end
                    targets[#targets + 1] = { kind = "actor", actorType = t, x = a.pos.x, y = a.pos.y, value = value, size = a.size }
                    if cat == "FORBIDDEN" then forbidden[#forbidden + 1] = #targets end
                end
            end
        end
    end
    if not skip_set(mc)[ENCASED_NAME] then
        for _, m in ipairs(sc.encased) do
            if belongs(s, m.pos, det_pos) then
                targets[#targets + 1] = { kind = "monster", monsterType = "EncasedBossMonster", x = m.pos.x, y = m.pos.y, value = math.max(BOSS_FLOOR, BOSS_RATIO * base), size = m.size }
            end
        end
    end
    local pref = split(mc.preference)
    local lookup, count = {}, 0
    for _, id in ipairs(pref) do
        if lookup[id] == nil then
            count += 1
            lookup[id] = count
        end
    end
    local vmax = 0
    local rows = {}
    for _, r in ipairs(s.remnants) do
        if not st.declined[r.id] and passes_slots(mc, r) and in_scope(ctx, r.pos, fp) then
            local d = desired_for(ctx, mc, r)
            if d then
                rows[#rows + 1] = { r = r, d = d }
                if lookup[d.recipe] == nil then vmax = math.max(vmax, recipe_value(ctx, d.recipe)) end
            end
        end
    end
    for _, row in ipairs(rows) do
        local rank = lookup[row.d.recipe]
        local value
        local ex = recipe_value(ctx, row.d.recipe)
        if rank then
            ex = math.max(vmax, 10) * PREF_MIN * (PREF_MAX / PREF_MIN) ^ rank_t(rank, count)
            value = math.floor(base * PREF_MIN * (PREF_MAX / PREF_MIN) ^ rank_t(rank, count) + 0.5)
        else
            local prio = 0
            if vmax > 0 and base > 0 then prio = math.min(0.5 * recipe_value(ctx, row.d.recipe) / vmax, 0.5 - 1 / base) end
            value = math.floor(base * (1 + prio) + 0.5)
        end
        targets[#targets + 1] = { kind = "runeRemnant", id = row.r.id, x = row.r.pos.x, y = row.r.pos.y, value = value, ex = ex, size = row.r.size }
    end
    return targets, forbidden, marker_set
end

local function walkable_fn(ctx)
    local ok, t = pcall(ctx.area.get_terrain, ctx.area)
    if not ok or type(t) ~= "table" then return function() return true end end
    return function(x, y)
        local okW, w = pcall(t.is_walkable, math.floor(x), math.floor(y))
        return okW and w == true
    end
end

local function plan_params(ctx, s, det, exc, fp)
    local targets, forbidden = build_targets(ctx, s, det.pos, fp)
    local placed = {}
    for _, p in ipairs(exc.deployed or {}) do placed[#placed + 1] = { x = p.x, y = p.y } end
    return {
        detonator = { x = det.pos.x, y = det.pos.y }, spacing = tonumber(radius_info().spacing),
        origin = placed[#placed] or { x = det.pos.x, y = det.pos.y }, targets = targets, forbiddenTargetIndices = forbidden,
        placed = placed, placementRange = placement_range(ctx), explosionBaseRange = explosion_base(ctx),
        explosionStatPercent = explosion_stat(ctx), explosionAreaStatPercent = explosion_area_stat(ctx),
        explosivesLeft = exc.left or 0, gridSize = GRID_SIZE, isWalkable = walkable_fn(ctx), checkCells = check_cells,
        explosionRange = explosion_range(ctx), algorithm = P.resolve_algorithm(ctx.mcfg(M.id).algorithm),
    }
end

local function plan_cursor(exc)
    local p = st.plan
    if not p then return nil end
    p.max_seen = math.max(p.max_seen, #(exc.deployed or {}))
    return math.max(1, p.max_seen - p.at_build + 1)
end

local function set_plan(plan, at_build, index)
    local ids = {}
    for _, t in ipairs(plan.targets or {}) do
        if t.kind == "runeRemnant" and t.id then ids[t.id] = true end
    end
    st.plan = { plan = plan, at_build = at_build, max_seen = at_build, index = index, remnant_ids = ids }
    local old = st.view and st.view.index == index and st.view or nil
    local v = { index = index, planned = {}, placed = old and old.placed or {}, runes = {}, value = plan.totalValue or 0, at = -math.huge }
    for i = 1, at_build do v.planned[i] = old and old.planned[i] or false end
    local hit = {}
    for i, p in ipairs(plan.placements) do
        v.planned[at_build + i] = { x = p.x, y = p.y }
        for _, id in ipairs(p.coveredTargetIds or {}) do hit[id] = true end
    end
    for _, t in ipairs(plan.targets or {}) do
        if t.kind == "runeRemnant" then v.runes[#v.runes + 1] = { x = t.x, y = t.y, id = t.id, ex = t.ex or 0, planned = hit[t.id] == true } end
    end
    st.view = v
end

local function placeable_detonator(ctx, d)
    if not d.targetable or st.skipped[d.exc.index] then return false end
    if detonation_started(d.entity) then return false end
    return reachable(ctx, d.pos, 0)
end

local function objective_open()
    local ok, list = pcall(core.league.get_objectives, { which = "all" })
    for _, o in ipairs(ok and type(list) == "table" and list or {}) do
        if o.id == "Expedition" and o.available then return not o.completed end
    end
    return false
end

local function leftover_position(ctx, s)
    local cur=ctx.tasks.current
    local keep=cur and cur.key=="exped_leftover" and cur.cell or nil
    local best, bd = nil, math.huge
    for _, x in ipairs(s.exc) do
        if x.det and not excavation_done(x) and reachable(ctx, x.det, 0) then
            if keep and dist(keep,x.det)<=8 then return x.det end
            local d = dist(ctx.pos, x.det)
            if d < bd then best, bd = x.det, d end
        end
    end
    return best
end

local function frontier(ctx)
    local cur=ctx.tasks.current
    local id=cur and tostring(cur.key):match("^exped_explore:(.+)$")
    if id and cur.cell and not ctx.tasks.blacklist[cur.key] and not ctx.tasks.is_deferred(cur.key,ctx.now) then
        return {id=id,cell=cur.cell}
    end
    if ctx.now - (st.frontier_at or -math.huge) > 1500 then
        st.frontier_at = ctx.now
        local ok, f = pcall(core.nav.find_frontier, "minimap", { from = { x = ctx.pos.x, y = ctx.pos.y }, links = true })
        st.frontier = ok and type(f) == "table" and f.cell and f or nil
    end
    return st.frontier
end

local function classify_unprepared(ctx, s, fp)
    for _, r in ipairs(s.remnants) do
        if st.class[r.id] == nil and r.state == 5 then
            local c = "Standalone"
            if in_logbook(ctx) then
                c = "Expedition"
            elseif fp and in_scope(ctx, r.pos, fp) then
                c = "Expedition"
            elseif unfinished_owning(ctx, s, r.pos) then
                c = "Expedition"
            end
            set_class(r.id, c)
            mark_started(r.id)
        end
    end
end

local ENGAGE_SCORE = 15000
local ENGAGE_IDLE_MS = 30000

local REWARD_WAIT_MS = 4000
local REWARD_LAST_MS = 1500
local REWARD_RADIUS = 40

local function runes_of(ctx)
    local map = ctx.bot.map
    if not map then return nil end
    map.runes = map.runes or { by = {}, got = 0, got_div = 0, coming = 0, coming_div = 0, taken = 0, count = 0, unpriced = 0 }
    return map.runes
end

local function track_runes(ctx, s)
    local runes = runes_of(ctx)
    if not runes then return end
    local mc = ctx.mcfg(M.id)
    local planned = {}
    for _, r in ipairs(st.view and st.view.runes or {}) do planned[r.id] = r.planned end
    for _, r in ipairs(s.remnants) do
        local x = runes.by[r.id]
        if r.state == 7 or r.state == 8 then
            if x then x.taken = true end
        elseif not (x and x.taken) then
            local lootable = r.state == 6
            local left_out = st.declined[r.id] or planned[r.id] == false and st.class[r.id] ~= "Standalone"
            local recipe = r.chosen
            if not recipe and not left_out and passes_slots(mc, r) then
                local d = desired_for(ctx, mc, r)
                recipe = d and d.recipe
            end
            runes.by[r.id] = recipe and (lootable or not left_out) and { ex = recipe_value(ctx, recipe) } or nil
        end
    end
    runes.coming, runes.taken, runes.count, runes.unpriced = 0, 0, 0, 0
    for _, x in pairs(runes.by) do
        runes.count += 1
        if x.taken then
            runes.taken += 1
        elseif x.ex > 0 then
            runes.coming += x.ex
        else
            runes.unpriced += 1
        end
    end
    local divine = Items.value_ex({ id = "Metadata/Items/Currency/CurrencyModValues" }) or 0
    runes.coming_div = divine > 0 and runes.coming / divine or 0
    runes.got_div = divine > 0 and runes.got / divine or 0
end

local function count_reward(ctx, e)
    local runes = runes_of(ctx)
    local ok, row = pcall(e.get_item, e)
    if runes and ok and row then runes.got += Items.value_ex(row) or 0 end
end

local function new_items(pos, seen, record, reward_ctx)
    local fresh = 0
    for _, e in ipairs(core.object_manager.get_entities({ kind = "item" }) or {}) do
        local id = id_of(e)
        local p = id and not seen[id] and pos_of(e)
        if p and dist(p, pos) <= REWARD_RADIUS then
            fresh = fresh + 1
            if record then seen[id] = true end
            if reward_ctx then count_reward(reward_ctx, e) end
        end
    end
    return fresh
end

local function engage(ctx, id)
    if st.engaged and st.engaged.id == id then return end
    st.engaged = { id = id, busy_at = ctx.now, items = {} }
    core.log("Bot: Expedition staying at rune remnant " .. tostring(id) .. " until its reward is taken")
end

local function watch_rewards(ctx, s)
    st.rewards = st.rewards or {}
    for _, r in ipairs(s.remnants) do
        local w = st.rewards[r.id]
        if r.state == 6 and r.distance <= 120 then
            if not w then
                w = {}
                st.rewards[r.id] = w
            end
            new_items(r.pos, w, true)
        elseif w and (r.state == 7 or r.state == 8) then
            st.rewards[r.id] = nil
            if r.distance <= 80 then
                core.log("Bot: Expedition rune reward of " .. tostring(r.id) .. " taken, waiting for its loot")
                st.engaged = { id = r.id, busy_at = ctx.now, items = w, reward = true }
            end
        end
    end
end

local function engaged_remnant(ctx, s)
    local g = st.engaged
    if not g then return nil end
    local r = s.by_id[g.id]
    local why
    if r and (r.state == 7 or r.state == 8) then
        g.done_at = g.done_at or ctx.now
        if new_items(r.pos, g.items, true, ctx) > 0 then
            g.dropped_at = ctx.now
        end
        if g.dropped_at and ctx.now - g.dropped_at > REWARD_LAST_MS then
            why = "reward dropped"
        elseif not g.dropped_at and ctx.now - g.done_at > REWARD_WAIT_MS then
            why = "finished, no loot dropped"
        end
    elseif not g.reward and (st.declined[g.id] or st.class[g.id] == "Expedition") then
        why = "given up"
    elseif r and r.state ~= g.state then
        core.log("Bot: Expedition rune remnant " .. tostring(g.id) .. " state " .. tostring(g.state) .. " -> " .. tostring(r.state))
        g.state, g.busy_at = r.state, ctx.now
    elseif ctx.now - g.busy_at > ENGAGE_IDLE_MS then
        why = "nothing happened for 30 s"
    end
    if not why and r and not g.done_at then new_items(r.pos, g.items, true) end
    if why then
        core.log("Bot: Expedition leaving rune remnant " .. tostring(g.id) .. ": " .. why)
        st.engaged = nil
        return nil
    end
    return r
end

local GRAB_SCORE = 30000
local GRAB_LIMIT_MS = 4000
local GRAB_PAUSE_MS = 8000
local GRAB_MIN_POOL = 0.4

local pool_share = require("bot.act").pool_share

local function nearest_grab(ctx, s)
    local range = tonumber(ctx.mcfg(M.id).grab_range) or 30
    if range <= 0 or pool_share(ctx.me) < GRAB_MIN_POOL then return nil end
    st.grabs = st.grabs or {}
    local best, bd = nil, range
    local function consider(id, e, p, label)
        local g = st.grabs[id]
        if g and g.skip_until and ctx.now < g.skip_until then return end
        local d = dist(ctx.pos, p)
        if d <= bd and reachable(ctx, p, 8) then best, bd = { id = id, entity = e, pos = p, label = label }, d end
    end
    for _, c in ipairs(scan(ctx).chests) do
        if targetable(c.entity) then consider(c.id, c.entity, c.pos, "Opening Expedition chest") end
    end
    for _, r in ipairs(s.remnants) do
        if r.targetable and r.state == 6 then consider(r.id, r.entity, r.pos, "Taking rune reward") end
    end
    return best
end

local function run_grab(task, ctx)
    local id = task.entity_id
    local function finish(note)
        ctx.bot.hold_combat_until = nil
        return "done", note
    end
    local e = core.object_manager.get_entity(id)
    if not e then return finish("gone") end
    local okO, opened = pcall(e.is_opened, e)
    st.grabs = st.grabs or {}
    local g = st.grabs[id]
    if (okO and opened == true) or not targetable(e) then return finish("taken") end
    if not g or ctx.now - g.last > 1000 then
        g = { at = ctx.now }
        st.grabs[id] = g
    end
    g.last = ctx.now
    if ctx.now - g.at > GRAB_LIMIT_MS then
        g.skip_until = ctx.now + GRAB_PAUSE_MS
        core.log("Bot: Expedition " .. path_of(e) .. " did not open while fighting, trying again later")
        return finish("fighting first")
    end
    if pool_share(ctx.me) < GRAB_MIN_POOL then return finish("too little life") end
    ctx.bot.hold_combat_until = ctx.now + 200
    local res, why = ctx.act.interact(ctx, e, task.key, { retry_ms = 500, force = true })
    if res == "fail" then
        g.skip_until = ctx.now + GRAB_PAUSE_MS
        return finish(tostring(why))
    end
    return "running", res
end

local function refresh(ctx)
    local mc = ctx.mcfg(M.id)
    local s = snapshot(ctx)
    local out = {}
    local prio = ctx.priority("expedition")
    reconcile(ctx, s)
    watch_rewards(ctx, s)
    track_runes(ctx, s)
    local grab = nearest_grab(ctx, s)
    if grab then
        out[#out + 1] = {
            key = "exped_grab:" .. grab.id, kind = "grab", label = grab.label, entity_id = grab.id, cell = grab.pos,
            interrupt = true, grab = true, repeatable = true, score = GRAB_SCORE,
        }
    end
    local logbook = in_logbook(ctx)
    for _, m in ipairs(s.markers) do
        if m.type and marker_enabled(mc, m.type) then
            st.closest[m.id] = math.min(st.closest[m.id] or math.huge, dist(ctx.pos, m.pos))
        end
    end
    for _, d in ipairs(s.detonators) do
        st.closest[d.id] = math.min(st.closest[d.id] or math.huge, d.distance)
    end
    local chain_open = false
    for _, x in ipairs(s.exc) do
        if chain_pending(x.index) and not st.skipped[x.index] then chain_open = true end
    end
    if not logbook and not chain_open then
        local best, bd = nil, math.huge
        local function consider(id, p)
            if (st.closest[id] or math.huge) <= SCOUT_DISTANCE or ctx.tasks.blacklist["exped_scout:" .. id] then return end
            if not reachable(ctx, p, 0) then return end
            local d = id == st.scout_id and -1 or dist(ctx.pos, p)
            if d < bd then best, bd = { id = id, pos = p }, d end
        end
        for _, m in ipairs(s.markers) do
            if m.type and marker_enabled(mc, m.type) then consider(m.id, m.pos) end
        end
        for _, d in ipairs(s.detonators) do consider(d.id, d.pos) end
        if best and best.id ~= st.scout_id then
            st.scout_id = best.id
            core.log(string.format("Bot: Expedition scouting %s at %d,%d (distance %.0f)", tostring(best.id), best.pos.x, best.pos.y, bd))
        end
        if best then
            out[#out + 1] = {
                key = "exped_scout:" .. best.id, kind = "scout", label = "Scout expedition marker/detonator", cell = best.pos,
                data = { id = best.id }, score = ctx.score(BASE, prio),
            }
            st.tasks = out
            return
        end
    end
    local geode = reachable_geode(ctx)
    if geode then
        out[#out + 1] = {
            key = "exped_geode:" .. geode.id, kind = "geode", label = "Interacting with the Verisium Geode", entity_id = geode.id,
            cell = geode.pos, score = ctx.score(BASE, prio),
        }
    else
        for _, m in ipairs(scan(ctx).monsters) do
            if alive(m.entity) and targetable(m.entity) then
                out[#out + 1] = {
                    key = "exped_mob:" .. m.id, kind = "monster", label = "Expedition Monster", entity_id = m.id, cell = m.pos,
                    score = ctx.score(BASE, 1),
                }
            end
        end
    end
    for _, c in ipairs(scan(ctx).chests) do
        if targetable(c.entity) then
            out[#out + 1] = {
                key = "exped_chest:" .. c.id, kind = "chest", label = "Expedition Chest", entity_id = c.id, cell = c.pos,
                score = ctx.score(BASE, prio * 2),
            }
        end
    end
    local _, black = prefs(mc)
    local primary
    for _, d in ipairs(s.detonators) do
        if placeable_detonator(ctx, d) then
            primary = d
            break
        end
    end
    local resumed = nil
    if logbook and #s.exc == 1 and #s.exc[1].deployed > 0 and not s.exc[1].entity then
        for _, r in ipairs(s.remnants) do
            if r.state == 3 or r.state == 4 or r.state == 6 or r.state == 7 then st.fired[s.exc[1].index] = true end
        end
    end
    for _, x in ipairs(s.exc) do
        local before = st.counts[x.index] or 0
        st.counts[x.index] = #x.deployed
        if #x.deployed < before and x.entity and targetable(x.entity) and not detonation_started(x.entity) then
            core.log(string.format("Bot: Expedition explosives taken back (%d -> %d), planning again", before, #x.deployed))
            local job = st.place[x.index] and st.place[x.index].solve
            if job then pcall(job.handle.cancel, job.handle) end
            st.place[x.index], st.records[x.index], st.skipped[x.index], st.fired[x.index] = nil, nil, nil, nil
            st.view = nil
            st.chain[x.index] = nil
            clear_plan()
        end
        if x.entity then
            if #x.deployed > 0 and (detonation_started(x.entity) or not targetable(x.entity)) then st.fired[x.index] = true end
        elseif awaiting(ctx, x) then
            resumed = resumed or { pos = x.det, exc = x }
        end
    end
    if resumed then primary = resumed end
    local fp = primary and footprint(ctx, s, primary.pos, primary.exc) or nil
    classify_unprepared(ctx, s, fp)
    local nearest_unprepared, nud = nil, math.huge
    for _, r in ipairs(s.remnants) do
        if not st.declined[r.id] and passes_slots(mc, r) and st.class[r.id] == nil and r.state ~= 5 and actionable(r.state) then
            local standalone = not logbook and not unfinished_owning(ctx, s, r.pos) and (fp == nil or not within_action(ctx, r.pos, fp))
            if standalone then
                if remnant_blacklisted(r, black) and not wants_reroll(ctx, mc, r) then
                    decline(r.id)
                elseif reachable(ctx, r.pos, 8) and r.distance < nud then
                    nearest_unprepared, nud = r, r.distance
                end
            end
        end
    end
    if nearest_unprepared then
        out[#out + 1] = {
            key = "exped_prepare:" .. nearest_unprepared.id, kind = "prepare", label = "Prepare Runes of Aldur remnant",
            entity_id = nearest_unprepared.id, cell = nearest_unprepared.pos, score = ctx.score(BASE, prio),
        }
    end
    if primary and fp and st.plan and st.plan.index == primary.exc.index then
        for _, r in ipairs(s.remnants) do
            if not st.declined[r.id] and passes_slots(mc, r) and st.class[r.id] ~= "Standalone" and in_scope(ctx, r.pos, fp)
                and desired_for(ctx, mc, r) and not st.plan.remnant_ids[r.id] then
                core.log("Bot: Expedition plan cleared: new remnant " .. tostring(r.id) .. " in the footprint")
                clear_plan()
                break
            end
        end
    end
    local content = primary and fp and not st.skipped[primary.exc.index] and #(build_targets(ctx, s, primary.pos, fp)) > 0
    local nearest_standalone, nsd = nil, math.huge
    for _, r in ipairs(s.remnants) do
        local lootable = r.state == 6 and r.targetable
        if not st.declined[r.id] and (lootable or (passes_slots(mc, r) and st.class[r.id] == "Standalone" and actionable(r.state))) and reachable(ctx, r.pos, 0) and r.distance < nsd then
            nearest_standalone, nsd = r, r.distance
        end
    end
    local held = engaged_remnant(ctx, s)
    if held then nearest_standalone = held end
    if nearest_standalone then
        out[#out + 1] = {
            key = "exped_standalone:" .. nearest_standalone.id, kind = "standalone", label = "Runes of Aldur", entity_id = nearest_standalone.id,
            cell = nearest_standalone.pos, score = held and (st.engaged.done_at and 1 or ENGAGE_SCORE) or ctx.score(BASE, prio), interrupt = held ~= nil, grab = held ~= nil, repeatable = true,
        }
    end
    if primary and (resumed or (content and not detonation_started(primary.entity))) then
        local placing = #(primary.exc.deployed or {}) > 0
        if not placing then
            local okS, es = pcall(core.league.expedition.get_state)
            placing = okS and type(es) == "table" and es.placing == true
        end
        out[#out + 1] = {
            key = "exped_placement:" .. tostring(primary.exc.index), kind = "expedition", label = "Expedition", cell = primary.pos,
            data = { index = primary.exc.index }, interrupt = placing, repeatable = true, max_fails = placing and math.huge or nil, score = placing and 40000 or ctx.score(BASE, prio),
        }
    end
    for idx, rec in pairs(st.records) do
        local x = det_by_index(s, idx)
        if resumed and resumed.exc.index == idx then
            continue
        elseif x and incomplete_for(ctx, s, x) then
            if x.entity == nil or not targetable(x.entity) or detonation_started(x.entity) then
                local anchor = (x.entity and pos_of(x.entity)) or rec.locs[1] or x.det
                local chain = chain_pending(idx)
                if chain then anchor = chain.cells[chain.i] end
                if anchor then
                    out[#out + 1] = {
                        key = "exped_cleanup:" .. tostring(idx), kind = "cleanup", label = "Expedition cleanup", cell = anchor,
                        data = { index = idx }, repeatable = true, interrupt = true, max_fails = chain and math.huge or nil, score = ctx.score(BASE, chain and prio * 2 or prio),
                    }
                end
            end
        else
            st.records[idx] = nil
        end
    end
    if not logbook and objective_open() and primary == nil then
        local lp = leftover_position(ctx, s)
        if lp then
            out[#out + 1] = {
                key = "exped_leftover", kind = "goto", label = "Going to leftover excavation", cell = lp, data = { near = SCOUT_DISTANCE },
                repeatable = true, score = ctx.score(BASE, ctx.priority("expedition_leftover")),
            }
        else
            local f = frontier(ctx)
            if f and not ctx.tasks.blacklist["exped_explore:" .. tostring(f.id)] then
                out[#out + 1] = {
                    key = "exped_explore:" .. tostring(f.id), kind = "goto", label = "Exploring for leftover excavation", cell = f.cell,
                    data = { near = 23 }, score = ctx.score(BASE, ctx.priority("expedition_leftover")),
                }
            end
        end
    end
    st.tasks = out
end

local function logbook_empty(ctx)
    if st.refresh_at == -math.huge or #st.tasks > 0 or next(st.records) ~= nil then return false end
    local mc = ctx.mcfg(M.id)
    local s = snapshot(ctx)
    if #s.exc == 0 then return false end
    local sc = scan(ctx)
    if #sc.monsters > 0 or #sc.geodes > 0 then return false end
    for _, c in ipairs(sc.chests) do
        local okT, t = pcall(c.entity.is_targetable, c.entity)
        if okT and t == true then return false end
    end
    for _, d in ipairs(s.detonators) do
        if placeable_detonator(ctx, d) and #(build_targets(ctx, s, d.pos, nil)) > 0 then return false end
    end
    for _, r in ipairs(s.remnants) do
        if not st.declined[r.id] then
            if r.state == 6 and r.targetable then return false end
            if actionable(r.state) and passes_slots(mc, r) and desired_for(ctx, mc, r) then return false end
        end
    end
    return true
end

function M.want_exit(ctx)
    if EF then
        local okF, fr = pcall(EF.want_exit, ctx)
        if okF and fr then return fr end
    end
    if not in_logbook(ctx) or not ctx.enabled(M) then return nil end
    if ctx.mcfg(M.id).leave_empty_logbook == false then return nil end
    if st.leave_at and ctx.now - st.leave_at < REFRESH_MS then return st.leave end
    st.leave_at = ctx.now
    local ok, empty = pcall(logbook_empty, ctx)
    if ok and empty then st.empty_at = st.empty_at or ctx.now else st.empty_at = nil end
    local reason = st.empty_at and ctx.now - st.empty_at >= 5000 and "map done" or nil
    if reason and not st.leave then core.log("Bot: Expedition logbook has nothing wanted, leaving") end
    st.leave = reason
    return reason
end

function M.propose(ctx, out)
    if ctx.now - st.refresh_at >= REFRESH_MS then
        st.refresh_at = ctx.now
        local ok, err = pcall(refresh, ctx)
        if not ok then
            ctx.log_once("expedition refresh", "Bot: expedition refresh failed: " .. tostring(err))
            st.tasks = {}
        end
    end
    for _, t in ipairs(st.tasks) do
        local c = {}
        for k, v in pairs(t) do c[k] = v end
        out[#out + 1] = c
    end
end

local function fight(ctx, task, m, label)
    local reach = math.max(4, ctx.pilot.reach() * 0.6)
    local res, why = Move.to(ctx, m.pos, task.key .. ":fight:" .. tostring(m.id), { near = reach, circle = true })
    if res == "fail" then
        ctx.bot.ignore(m.id)
        return "running", label .. " (unreachable: " .. tostring(why) .. ")"
    end
    return "running", label
end

local ATTACK = {
    near = 18, range = 45, keep = 60, fuse_ms = 60000, hit_ms = 2500, no_damage_ms = 8000, skip_ms = 15000,
    kinds = { prepare = true, standalone = true, expedition = true, cleanup = true, scout = true, ["goto"] = true, chest = true, geode = true, monster = true },
}

function ATTACK.find(ctx)
    local a = st.attack
    if not a then
        a = { skip = {} }
        st.attack = a
    end
    local hit = ctx.now - ctx.bot.hit_at() < ATTACK.hit_ms
    local best, bd, kept = nil, math.huge, nil
    for _, t in ipairs(require("snapshot").threats({ range = ATTACK.keep, limit = 40 }) or {}) do
        local e = t.entity
        local wanted = t.distance < bd and t.distance <= (hit and ATTACK.range or ATTACK.near)
        if e and t.id and t.x and (wanted or a.id == t.id) and t.targetable ~= false and (t.health_percent == nil or t.health_percent > 0)
            and (a.skip[t.id] or -math.huge) < ctx.now and not is_spirit(path_of(e)) and alive(e) and targetable(e) then
            local okC, immune = pcall(e.cannot_be_damaged, e)
            local okH, hostile = pcall(e.is_hostile, e)
            local p = { x = t.x, y = t.y }
            if not (okC and immune == true) and okH and hostile ~= false and reachable(ctx, p, 0) then
                local row = { id = t.id, pos = p, hp = t.health_percent, distance = t.distance }
                if a.id == t.id then kept = row end
                if wanted then best, bd = row, t.distance end
            end
        end
    end
    local pick = best
    if kept and not (best and best.distance <= ATTACK.near and kept.distance > ATTACK.near) then pick = kept end
    if not pick then
        a.id = nil
        return nil
    end
    if a.id ~= pick.id then
        if not a.id then core.log("Bot: Expedition killing attacker " .. tostring(pick.id) .. " first (distance " .. math.floor(pick.distance) .. ")") end
        a.id, a.hp, a.near, a.at = pick.id, pick.hp, pick.distance, ctx.now
    end
    if pick.hp and (not a.hp or pick.hp < a.hp) then a.hp, a.at = pick.hp, ctx.now end
    if pick.distance < a.near - 3 then a.near, a.at = pick.distance, ctx.now end
    if ctx.now - a.at > ATTACK.no_damage_ms then
        a.skip[pick.id], a.id = ctx.now + ATTACK.skip_ms, nil
        return nil
    end
    return pick
end

local function move(ctx, task, cell, suffix, label, near)
    local res, why = Move.to(ctx, cell, task.key .. ":" .. suffix, { near = near or 6 })
    if res == "fail" then return "fail", why end
    return "running", label
end

local function interact(ctx, task, e, suffix, label)
    local res, why = ctx.act.interact(ctx, e, task.key .. ":" .. suffix, { retry_ms = 1200 })
    if res == "fail" then return "fail", why end
    return "running", label
end

local function send_once(ctx, key, sig, fn)
    local p = st.sends[key]
    if p and p.sig == sig and ctx.now - p.at < SEND_SAFETY_MS then return false end
    st.sends[key] = { sig = sig, at = ctx.now }
    fn()
    return true
end

function ATTACK.recover(ctx, task, r)
    local part = pool_share(ctx.me)
    if part < 0.55 and not st.recover then
        st.recover = {}
        core.log(string.format("Bot: Expedition leaving the rune to recover (%d%%)", math.floor(part * 100)))
        pcall(ctx.bot.report_damage)
    elseif part >= 0.85 and st.recover then
        st.recover = nil
        core.log("Bot: Expedition recovered, back to the rune")
    end
    if not st.recover then return nil end
    local d = dist(ctx.pos, r.pos)
    if d < 70 then
        local base = math.atan2(ctx.pos.y - r.pos.y, ctx.pos.x - r.pos.x)
        for _, turn in ipairs({ 0, 0.6, -0.6, 1.2, -1.2, 1.8, -1.8, 2.6, -2.6 }) do
            local okC, c = pcall(core.nav.find_walkable_cell, math.floor(r.pos.x + math.cos(base + turn) * 85), math.floor(r.pos.y + math.sin(base + turn) * 85), 12, { reachable = true })
            if okC and c and dist(c, r.pos) >= 70 then
                Move.to(ctx, { x = c.x, y = c.y }, task.key .. ":recover", { near = 6 })
                return "Recovering away from the rune"
            end
        end
        return nil
    end
    st.recover.cell = st.recover.cell or { x = ctx.pos.x, y = ctx.pos.y }
    ATTACK.orbit(ctx, task, st.recover.cell, "Recovering away from the rune")
    return "Recovering away from the rune"
end

local function clear_around(ctx, task, r)
    local best, bd = nil, math.huge
    for _, t in ipairs(require("snapshot").threats({ range = 250, limit = 60 }) or {}) do
        if t.targetable ~= false and (t.health_percent == nil or t.health_percent > 0) and t.id and not ctx.bot.is_ignored(t.id) and not is_spirit(t.entity and path_of(t.entity)) then
            local p = { x = t.x, y = t.y }
            if dist(p, r.pos) <= CLEAR_RADIUS and reachable(ctx, p, 0) and t.distance < bd then best, bd = { id = t.id, pos = p }, t.distance end
        end
    end
    if best then return fight(ctx, task, best, "Clearing mobs around expedition remnant") end
    local away = ATTACK.recover(ctx, task, r)
    if away then return "running", away end
    if dist(ctx.pos, r.pos) <= 25 then return ATTACK.orbit(ctx, task, r.pos, "Circling the expedition remnant") end
    return move(ctx, task, r.pos, "return", "Returning to expedition remnant", 10)
end

local function blocking_mobs(r)
    local n = 0
    for _, t in ipairs(require("snapshot").threats({ range = 250, limit = 60 }) or {}) do
        if t.targetable ~= false and (t.health_percent == nil or t.health_percent > 0) and dist({ x = t.x, y = t.y }, r.pos) <= CLEAR_RADIUS then n += 1 end
    end
    return n
end

local function presence(s)
    local has_exp = #s.exc > 0
    local has_alone = false
    for _, r in ipairs(s.remnants) do
        if st.class[r.id] == "Standalone" then has_alone = true end
    end
    return has_exp, has_alone
end

local function classify_resolved(ctx, s, r)
    if st.class[r.id] then return st.class[r.id] end
    if in_logbook(ctx) or r.state == 8 then return "Expedition" end
    local has_exp, has_alone = presence(s)
    if has_exp and not has_alone then return "Expedition" end
    if has_alone and not has_exp then return "Standalone" end
    return nil
end

local function classify_prepared(ctx, s, r)
    if in_logbook(ctx) then return "Expedition" end
    if unfinished_owning(ctx, s, r.pos) then return "Expedition" end
    for _, d in ipairs(s.detonators) do
        if placeable_detonator(ctx, d) and within_action(ctx, r.pos, footprint(ctx, s, d.pos, d.exc)) then return "Expedition" end
    end
    return "Standalone"
end

local function run_prepare(task, ctx, id, force)
    local s = snapshot(ctx)
    local r = s.by_id[id]
    if not r then return "done", "remnant gone" end
    local mc = ctx.mcfg(M.id)
    local state = r.state
    if not actionable(state) then return "done", "remnant not actionable" end
    if not force and state == 5 and st.class[id] == nil then return "done", "encounter running" end
    if not force and not passes_slots(mc, r) then return "done", "slot filter" end
    local desired
    if force then desired = choose_recipe(ctx, r, {}, {}) else desired = desired_for(ctx, mc, r) end
    local panel = panel_open(r)
    if not force and wants_reroll(ctx, mc, r) then
        if dist(ctx.pos, r.pos) > 60 then return move(ctx, task, r.pos, "reroll", "Moving to the remnant to reroll", 40) end
        send_once(ctx, "reroll:" .. id, "reroll", function()
            local res, why = core.league.expedition.reroll(r.entity)
            if res then
                st.rerolled[id] = true
                core.log("Bot: Expedition remnant " .. tostring(id) .. " rerolled with Liquid Verisium")
            else
                core.log("Bot: Expedition reroll refused: " .. tostring(why))
                if why ~= "too_far" then st.rerolled[id] = true end
            end
        end)
        return "running", "Rerolling expedition remnant recipes"
    end
    if desired == nil then
        if panel then
            close_panel()
            return "running", "closing the remnant panel"
        end
        if not force then
            decline(id)
            return "done", "no wanted recipe"
        end
    end
    local mobs = (state == 0 or state == 5) and blocking_mobs(r) or 0
    mark_progress(ctx, id, string.format("%s|%s|%d|%s", tostring(state), tostring(r.chosen or ""), mobs, tostring(panel)))
    if stalled(ctx, id, timeout_ms(ctx)) then
        core.log("Bot: Expedition abandoning remnant " .. tostring(id) .. " (no progress)")
        decline(id)
        return "done", "abandoning expedition remnant (no progress)"
    end
    if state == 0 or state == 5 then return clear_around(ctx, task, r) end
    if state == 6 then
        local c = classify_resolved(ctx, s, r)
        if c then
            set_class(id, c)
            if panel then
                close_panel()
                return "running", "closing the remnant panel"
            end
            return "done", "remnant classified as " .. c
        end
        return interact(ctx, task, r.entity, "redeem", "Redeeming expedition remnant")
    end
    if state ~= 1 and state ~= 2 then return "done", "remnant state " .. tostring(state) end
    if desired == nil then
        if not panel then return interact(ctx, task, r.entity, "open", "Opening expedition remnant panel") end
        return "running", "Waiting for expedition remnant recipes"
    end
    if r.chosen ~= desired.recipe then
        if not panel then return interact(ctx, task, r.entity, "open", "Opening expedition remnant panel") end
        send_once(ctx, "recipe:" .. id, tostring(r.chosen) .. ">" .. desired.recipe, function()
            local res, why = core.league.expedition.select_recipe(r.entity, desired.index)
            if not res then core.log("Bot: Expedition select_recipe refused: " .. tostring(why)) end
        end)
        return "running", "Selecting expedition remnant recipe"
    end
    if not panel then return interact(ctx, task, r.entity, "open", "Opening expedition remnant panel") end
    set_class(id, classify_prepared(ctx, s, r))
    if st.class[id] == "Standalone" then engage(ctx, id) end
    close_panel()
    return "done", "remnant prepared"
end

local function run_standalone(task, ctx, id)
    local s = snapshot(ctx)
    local r = s.by_id[id]
    if not r then return "done", "remnant gone" end
    local lootable = r.state == 6 and r.targetable
    if st.engaged and st.engaged.id == id then
        if blocking_mobs(r) > 0 then st.engaged.busy_at = ctx.now end
        if r.state ~= 1 and r.state ~= 2 and not lootable then return clear_around(ctx, task, r) end
    end
    if not lootable and (not actionable(r.state) or st.class[id] ~= "Standalone") then return "done", "not a standalone remnant" end
    local state = r.state
    local mobs = (state == 0 or state == 5) and blocking_mobs(r) or 0
    mark_progress(ctx, id, string.format("%s|%d|%s", tostring(state), mobs, tostring(panel_open(r))))
    if stalled(ctx, id, timeout_ms(ctx)) then
        core.log("Bot: Expedition abandoning remnant " .. tostring(id) .. " (no progress)")
        decline(id)
        return "done", "abandoning expedition remnant (no progress)"
    end
    if state == 0 or state == 5 then
        local mon = nearest_monster(ctx)
        if mon then return fight(ctx, task, mon, "Clearing mobs around expedition remnant") end
        return move(ctx, task, r.pos, "return", "Returning to expedition remnant", 10)
    end
    if state == 6 then return interact(ctx, task, r.entity, "loot", "Taking expedition remnant reward") end
    if state == 1 or state == 2 then
        if panel_open(r) then
            close_panel()
            return "running", "closing the remnant panel"
        end
        if dist(ctx.pos, r.pos) > 20 then
            if not reachable(ctx, r.pos, 0) then return "done", "remnant unreachable" end
            return move(ctx, task, r.pos, "approach", "Moving to expedition remnant for detonation", 15)
        end
        local p = st.prog[id]
        if p and p.last_start and ctx.now - p.last_start < START_INTERVAL_MS then return "running", "Waiting to detonate expedition remnant" end
        mark_started(id)
        engage(ctx, id)
        st.prog[id].last_start = ctx.now
        local res, why = core.league.expedition.start_encounter(r.entity)
        if not res then
            core.log("Bot: Expedition start_encounter refused: " .. tostring(why))
            local w = tostring(why)
            if w:find("already_started", 1, true) then
                set_class(id, "Expedition")
                return "done", "remnant belongs to the expedition chain"
            end
            if w:find("finished", 1, true) or w:find("not_owner", 1, true) then
                decline(id)
                return "done", "remnant cannot be engraved (" .. w .. ")"
            end
        end
        return "running", "Detonating expedition remnant"
    end
    return "done", "remnant state " .. tostring(state)
end

local function nearest_valid(ctx, exc, det_pos, planned, fm)
    local last = exc.deployed and exc.deployed[#exc.deployed]
    local head = last and { x = last.x, y = last.y } or det_pos
    local range = placement_range(ctx)
    local best, bd = nil, math.huge
    local cells = {}
    for x = planned.x - range, planned.x + range, GRID_SIZE do
        for y = planned.y - range, planned.y + range, GRID_SIZE do
            local cx, cy = math.floor(x + 0.5), math.floor(y + 0.5)
            if dist({ x = cx, y = cy }, head) <= range and not (fm and fm.active and fm.reject(cx, cy, nil, nil)) then cells[#cells + 1] = { x = cx, y = cy } end
        end
    end
    local okV, verdicts = pcall(core.league.expedition.check_placements, cells)
    if okV and type(verdicts) == "table" and #cells > 0 then
        for i, v in ipairs(verdicts) do
            if type(v) == "table" and v.ok == true and v.lands ~= false then
                local d = dist(cells[i], planned)
                if d < bd then best, bd = cells[i], d end
            end
        end
        return best
    end
    local set = P.reach_build(walkable_fn(ctx), head.x, head.y, range, P.REACH_GRID)
    for x = planned.x - range, planned.x + range, GRID_SIZE do
        for y = planned.y - range, planned.y + range, GRID_SIZE do
            if P.reachable(set, x, y) then
                local cx, cy = math.floor(x + 0.5), math.floor(y + 0.5)
                local ok, can = pcall(core.league.expedition.can_place_at, cx, cy)
                if ok and can == true and not (fm and fm.active and fm.reject(cx, cy, nil, nil)) then
                    local d = dist({ x = cx, y = cy }, planned)
                    if d < bd then best, bd = { x = cx, y = cy }, d end
                end
            end
        end
    end
    return best
end

local function place_state(idx)
    local ps = st.place[idx]
    if not ps then
        ps = {}
        st.place[idx] = ps
    end
    return ps
end

local function begin_detonation(task, ctx, s, exc, members)
    local ps = place_state(exc.index)
    ps.placement_done = true
    ps.reanchor = nil
    local ids = {}
    local cur = plan_cursor(exc)
    if st.plan and st.plan.index == exc.index and cur then
        for i = 1, math.min(cur - 1, #st.plan.plan.placements) do
            for _, id in ipairs(st.plan.plan.placements[i].coveredTargetIds or {}) do ids[#ids + 1] = id end
        end
    end
    ps.sweep, ps.swept = ids, {}
    st.records[exc.index] = { locs = record_locs(exc, s, ctx) }
    st.chain_checked[exc.index] = true
    chain_start(ctx, exc.index, st.records[exc.index].locs, 1)
    for _, m in ipairs(members) do mark_started(m.r.id) end
end

local function covered_needing_recipe(ctx, s, id)
    if st.declined[id] then return nil end
    local r = s.by_id[id]
    if not r then return nil end
    local mc = ctx.mcfg(M.id)
    if not actionable(r.state) or r.state == 6 then return nil end
    if r.state == 5 and st.class[id] == nil then return nil end
    if not passes_slots(mc, r) then return nil end
    local d = desired_for(ctx, mc, r)
    if not d or r.chosen == d.recipe then return nil end
    return r
end

local RECIPE_TRIES = 4

local function set_recipe(ps, ctx, mc, r)
    local d = desired_for(ctx, mc, r)
    if not d or r.chosen == d.recipe then return false end
    ps.recipes = ps.recipes or {}
    local last = ps.recipes[r.id]
    if not last or last.recipe ~= d.recipe then
        last = { recipe = d.recipe, tries = 0, at = -math.huge }
        ps.recipes[r.id] = last
    end
    if ctx.now - last.at < SEND_SAFETY_MS then return true end
    if last.tries >= RECIPE_TRIES then return false end
    last.tries = last.tries + 1
    last.at = ctx.now
    local res, why = core.league.expedition.select_recipe(r.entity, d.index)
    core.log(string.format("Bot: Expedition recipe %s for remnant %s: %s", d.recipe, tostring(r.id), res and "sent" or ("refused, " .. tostring(why))))
    return true
end

local function resume_plan(ps, ctx)
    local job = ps.job
    local started = os.clock()
    while coroutine.status(job.co) ~= "dead" and os.clock() - started < PLAN_BUDGET_S do
        local ok, res = coroutine.resume(job.co)
        if not ok then
            ps.job = nil
            core.log_warning("Bot: Expedition planner failed: " .. tostring(res))
            return "fail", "planner error"
        end
        if coroutine.status(job.co) == "dead" then
            ps.job = nil
            set_plan(res, job.at_build, job.index)
            core.log(string.format("Bot: Expedition plan (%s): %d explosives, value %.0f", P.algorithm_name(res.algorithm), #res.placements, res.totalValue or 0))
            return "running", "plan ready"
        end
    end
    local pct = math.floor(math.min(1, job.counter.progress or 0) * 10) * 10
    return "running", string.format("Planning expedition placement (%s %d%%)", P.algorithm_name(job.algorithm), pct)
end

local EXACT_SLICE_MS = 6

local function finish_exact(ps, job)
    local e = job.exact
    local r = e.last
    ps.solve = nil
    local plan = job.plan
    if r and r.value > plan.totalValue + 0.01 then
        local better = S.plan(Exact.best(e), job.params)
        if #better.placements > 0 then
            better.algorithm = "solve_exact"
            plan = better
        end
    end
    set_plan(plan, job.at_build, job.index)
    core.log(string.format("Bot: Expedition exact search: %.1f -> %.1f of at most %.1f ex%s (%d cells, %d targets, %d nodes, %.0f ms%s)", job.plan.totalValue,
        plan.totalValue, r and r.bound or 0, r and r.optimal and ", proven optimal" or "", e.count, e.targets, r and r.nodes or 0, e.used,
        r and r.reason and (", " .. tostring(r.reason)) or ""))
end

local function resume_exact(ps, job, slice)
    local r, why = Exact.step(job.exact, slice or EXACT_SLICE_MS)
    if not r then core.log_warning("Bot: Expedition exact search failed: " .. tostring(why)) end
    if not r or r.optimal or r.reason or core.get_update_time() >= job.exact_until then finish_exact(ps, job) end
end

local function resume_solve(ps, slice)
    local job = ps.solve
    if job.exact then return resume_exact(ps, job, slice) end
    local ok, r = pcall(job.handle.poll, job.handle)
    if not ok or type(r) ~= "table" or r.error then
        ps.solve = nil
        ps.no_solve = true
        core.log_warning("Bot: Expedition solve failed: " .. tostring(ok and type(r) == "table" and r.error or r))
        return
    end
    if not r.done then return end
    local plan = S.plan(r.best or {}, job.params)
    if #plan.placements == 0 then
        ps.solve = nil
        ps.no_solve = true
        core.log_warning("Bot: Expedition solve found no route")
        return
    end
    core.log(string.format("Bot: Expedition plan (solve): %d explosives, %d remnants, value %.1f of at most %.1f ex%s", #plan.placements, plan.runes,
        plan.totalValue, r.bound or 0, r.optimal and ", optimal" or ""))
    local seconds = tonumber(Store.module(M.id).exact_seconds) or 5
    if not r.optimal and seconds > 0 then
        local okE, exact, why = pcall(Exact.start, plan, job.params, S.worth, check_cells)
        if okE and exact then
            job.plan, job.exact, job.exact_until = plan, exact, core.get_update_time() + seconds * 1000
            return
        end
        core.log("Bot: Expedition exact search not usable: " .. tostring(okE and why or exact))
    end
    ps.solve = nil
    set_plan(plan, job.at_build, job.index)
end

local function run_expedition(task, ctx)
    local s = snapshot(ctx)
    local mc = ctx.mcfg(M.id)
    local exc = det_by_index(s, task.data.index)
    local det = exc and exc.entity
    local det_pos = (det and pos_of(det)) or (exc and awaiting(ctx, exc) and exc.det) or nil
    if not det_pos or (det and not targetable(det)) then return "done", "detonator used" end
    if det and detonation_started(det) then return "done", "detonation started" end
    local ps = place_state(exc.index)
    local function use_detonator(suffix, label)
        if det then
            ps.gone_at = nil
            return interact(ctx, task, det, suffix, label)
        end
        if dist(ctx.pos, det_pos) < 20 then
            ps.gone_at = ps.gone_at or ctx.now
            if ctx.now - ps.gone_at > 3000 then
                st.fired[exc.index] = true
                return "done", "the detonator is gone"
            end
        end
        return move(ctx, task, det_pos, "back", "Walking back to the detonator", 10)
    end
    local fp = footprint(ctx, s, det_pos, exc)
    local members = members_of(ctx, s, fp)
    local prep = remnant_to_prepare(ctx, members, exc.deployed or {})
    if prep then
        if set_recipe(ps, ctx, mc, prep) then return "running", "Selecting recipe" end
        local res, note = run_prepare(task, ctx, prep.id, false)
        return "running", "Preparing covered remnant before detonation (" .. tostring(note or res) .. ")"
    end
    local left = exc.left
    if left == nil then return move(ctx, task, det_pos, "wait", "Waiting for expedition excavation data", 15) end
    if not ps.placement_done then
        if ps.job then return resume_plan(ps, ctx) end
        if ps.solve then
            resume_solve(ps)
            if #(exc.deployed or {}) == 0 then return move(ctx, task, det_pos, "plan", "Solving the best explosive route", 15) end
            return "running", "Solving the best explosive route"
        end
        local plan = st.plan and st.plan.index == exc.index and st.plan.plan or nil
        if plan == nil and left > 0 then
            local params = plan_params(ctx, s, { pos = det_pos }, exc, fp)
            if not ps.no_solve then
                local handle, why = S.start(params)
                if handle then
                    ps.solve = { handle = handle, params = params, at_build = #(exc.deployed or {}), index = exc.index }
                    return "running", "Solving the best explosive route"
                end
                if tostring(why):lower():find("busy", 1, true) then return "running", "Waiting for the route solver" end
                ps.no_solve = true
                core.log("Bot: Expedition solve not usable (" .. tostring(why) .. "), using the built-in planner")
            end
            params.yieldCounter = { value = 0, slice = os.clock() }
            ps.job = {
                co = coroutine.create(function() return P.solve_all(params) end),
                at_build = #(exc.deployed or {}), index = exc.index, counter = params.yieldCounter, algorithm = params.algorithm,
            }
            return resume_plan(ps, ctx)
        end
        if plan then
            if plan.blockedByRelicBlacklist then
                st.skipped[exc.index] = true
                return "done", "Expedition skipped: blacklist blocks all safe placements"
            end
            local cursor = plan_cursor(exc)
            local ra = ps.reanchor
            if ra and (ra.plan ~= plan or cursor > ra.cursor) then
                ps.reanchor = nil
                ra = nil
            end
            local placement = (ra and ra.cursor == cursor and ra.placement) or plan.placements[cursor]
            if left > 0 and placement then
                local okS, es = pcall(core.league.expedition.get_state)
                es = okS and type(es) == "table" and es or {}
                if es.placing ~= true and (es.placed or 0) > 0 then
                    begin_detonation(task, ctx, s, exc, members)
                    return "running", "placement mode ended with explosives down"
                end
                if es.placing ~= true then
                    return use_detonator("placing", "Entering placement mode")
                end
                local count = #(exc.deployed or {})
                local pend = ps.pending
                if pend and count == pend.count and ctx.now - pend.at < SEND_SAFETY_MS then
                    return "running", "Waiting for the explosive to land"
                end
                ps.pending = nil
                local planned = { x = math.floor(placement.x + 0.5), y = math.floor(placement.y + 0.5) }
                local loc = planned
                if not placement_ok(planned.x, planned.y) then
                    local fb = nearest_valid(ctx, exc, det_pos, planned, plan.forbiddenModel)
                    if not fb then
                        core.log(string.format("Bot: Expedition no valid placement near (%d, %d), detonating the placed chain", planned.x, planned.y))
                        begin_detonation(task, ctx, s, exc, members)
                        return "running", "no valid placement left"
                    end
                    loc = fb
                end
                if loc ~= planned then
                    local nxt = plan.placements[cursor + 1]
                    if nxt and dist(loc, nxt) > placement_range(ctx) then
                        local placed = {}
                        for _, p in ipairs(exc.deployed or {}) do placed[#placed + 1] = { x = p.x, y = p.y } end
                        placed[#placed + 1] = { x = loc.x, y = loc.y }
                        local params = plan_params(ctx, s, { pos = det_pos }, exc, fp)
                        params.origin = { x = loc.x, y = loc.y }
                        params.targets = plan.targets
                        params.placed = placed
                        params.explosivesLeft = left - 1
                        params.forbiddenModel = plan.forbiddenModel
                        params.forbiddenTargetIndices = nil
                        local re = P.solve_next(params)
                        if re then ps.reanchor = { plan = plan, cursor = cursor + 1, placement = re } end
                    end
                end
                local fm = plan.forbiddenModel
                if fm and fm.active and fm.reject(loc.x, loc.y, nil, nil) then
                    core.log("Bot: Expedition refusing forbidden placement")
                    return "done", "forbidden placement refused"
                end
                if dist(ctx.pos, loc) > placement_range(ctx) then
                    local res, note = move(ctx, task, loc, "toward:" .. tostring(cursor), "Moving into placement range", placement_range(ctx) - 10)
                    if res ~= "fail" then return res, note end
                    if ps.fail_count ~= count then ps.fail_count, ps.fails = count, 0 end
                    ps.fails = ps.fails + 1
                    core.log(string.format("Bot: Expedition way to explosive %d at (%d, %d) failed (%s), try %d", count + 1, loc.x, loc.y, tostring(note), ps.fails))
                    if ps.fails < 4 then return "running", "Finding another way to the next explosive" end
                    if count == 0 then return "fail", note end
                    core.log("Bot: Expedition next explosive cannot be reached, detonating the placed chain")
                    begin_detonation(task, ctx, s, exc, members)
                    return "running", "next explosive unreachable"
                end
                local res, why = core.league.expedition.place(loc.x, loc.y)
                if res and res.sent then
                    ps.pending = { count = count, at = ctx.now }
                elseif why == "not_placing" then
                    if count > 0 then
                        begin_detonation(task, ctx, s, exc, members)
                        return "running", "placement mode ended with explosives down"
                    end
                    return use_detonator("placing", "Entering placement mode")
                elseif why == "bad_cell" then
                    core.log(string.format("Bot: Expedition cell (%d, %d) refused by the client", loc.x, loc.y))
                end
                return "running", "Placing expedition explosive (" .. tostring(left) .. " left)"
            end
        end
        begin_detonation(task, ctx, s, exc, members)
        return "running", "placement done"
    end
    local sweep = ps.sweep or {}
    for _, id in ipairs(sweep) do
        if not ps.swept[id] then
            local r = covered_needing_recipe(ctx, s, id)
            if r then
                if set_recipe(ps, ctx, mc, r) then return "running", "Selecting recipe" end
                if r.chosen ~= nil then
                    ps.swept[id] = true
                    continue
                end
                local res, note = run_prepare(task, ctx, id, false)
                if res == "done" then ps.swept[id] = true end
                return "running", "Setting plan-covered remnant before detonation (" .. tostring(note) .. ")"
            end
            ps.swept[id] = true
        end
    end
    if #(exc.deployed or {}) == 0 then
        st.skipped[exc.index] = true
        st.records[exc.index] = nil
        return "done", "nothing worth placing"
    end
    return use_detonator("detonate", "Detonating expedition")
end

local function finish_cleanup(idx, members)
    for _, m in ipairs(members) do decline(m.r.id) end
    st.records[idx] = nil
    clear_progress("cleanup:" .. tostring(idx))
    st.skipped[idx] = true
end

local ORBIT_RADIUS = 10
local HOLD_RADIUS = 25

local function orbit(ctx, task, center, label)
    local o = st.orbit
    if not o or dist(o.center, center) > 1 then
        o = { center = { x = center.x, y = center.y }, angle = math.atan2(ctx.pos.y - center.y, ctx.pos.x - center.x), n = 0 }
        st.orbit = o
    end
    if o.cell then
        local res = Move.to(ctx, o.cell, task.key .. ":orbit:" .. o.n, { near = 4 })
        if res ~= "arrived" and res ~= "fail" then return "running", label end
        o.cell = nil
    end
    for _ = 1, 6 do
        o.angle = o.angle + math.pi / 3
        local c = core.nav.find_walkable_cell(math.floor(center.x + math.cos(o.angle) * ORBIT_RADIUS), math.floor(center.y + math.sin(o.angle) * ORBIT_RADIUS), 6, { reachable = true })
        if c and dist(c, ctx.pos) > 4 then
            o.cell = { x = c.x, y = c.y }
            o.n = o.n + 1
            break
        end
    end
    return "running", label
end
ATTACK.orbit = orbit

local function chain_advance(ctx, c)
    c.i = c.i + 1
    c.hold, c.fails, c.near_live, c.live_since = nil, 0, nil, nil
    chain_save(ctx, c)
end

local function follow_chain(ctx, task, s, c)
    local cell = c.cells[c.i]
    local d = dist(ctx.pos, cell)
    local tag = c.i .. "/" .. #c.cells
    if not c.hold then
        local live = chain_live(s, cell)
        local near = live and CHAIN_STANDOFF or HOLD_RADIUS - 8
        if d > near + 6 then
            local target = live and approach_point(ctx, cell, CHAIN_STANDOFF) or cell
            local res, note = move(ctx, task, target, "chain:" .. c.i, "Going to explosion " .. tag, live and 6 or near)
            if res == "fail" then
                c.fails = c.fails + 1
                core.log("Bot: Expedition way to explosion " .. tag .. " failed (" .. tostring(note) .. "), try " .. c.fails)
                if c.fails >= 4 then chain_advance(ctx, c) end
            end
            return "running", "Going to explosion " .. tag
        end
        if live then
            c.near_live = c.near_live or { x = ctx.pos.x, y = ctx.pos.y }
            c.live_since = c.live_since or ctx.now
            if ctx.now - c.live_since > ATTACK.fuse_ms then
                local parts = {}
                for _, r in ipairs(s.remnants) do
                    parts[#parts + 1] = string.format("%s state %s class %s declined %s dist %d", tostring(r.id), tostring(r.state), tostring(st.class[r.id]), tostring(st.declined[r.id]), r.distance)
                end
                core.log("Bot: Expedition fuse to explosion " .. tag .. " does not burn on, giving up the chain (" .. table.concat(parts, "; ") .. ")")
                c.i = #c.cells + 1
                chain_save(ctx, c)
                return "running", "Explosion chain stopped"
            end
            return orbit(ctx, task, c.near_live, "Waiting for explosion " .. tag)
        end
        c.hold = { at = ctx.now }
    end
    local wait = (tonumber(ctx.mcfg(M.id).chain_wait) or 3) * 1000
    for _, r in ipairs(s.remnants) do
        if (r.state == 3 or r.state == 4) and dist(r.pos, cell) <= explosion_range(ctx) then
            wait = wait * 3
            break
        end
    end
    if ctx.now - c.hold.at < wait then return orbit(ctx, task, cell, "Holding explosion " .. tag) end
    core.log(string.format("Bot: Expedition explosion %s cleared after %.1f s", tag, (ctx.now - c.hold.at) / 1000))
    chain_advance(ctx, c)
    return "running", "Explosion " .. tag .. " done"
end

function M.sublevels(ctx)
    return ctx.mcfg(M.id).sublevels == true
end

function M.holding()
    for idx in pairs(st.records) do
        local c = chain_pending(idx)
        if c and (c.hold or c.near_live) then return true end
    end
    return false
end

function M.in_sublevel(ctx)
    if not in_logbook(ctx) then return false end
    if st.sub and ctx.now - st.sub.at < 1000 then return st.sub.v end
    local v = false
    for _, p in pairs(st.det_pos) do
        v = dist(p, ctx.pos) > 1500
    end
    st.sub = { at = ctx.now, v = v }
    return v
end

local RUNNING_IDLE_MS = 30000

local function running_remnant(ctx, remnants)
    st.running = st.running or {}
    local best, bd = nil, math.huge
    for _, r in ipairs(remnants) do
        if r.state == 5 and r.distance <= 150 then
            local g = st.running[r.id]
            if not g then
                g = {}
                st.running[r.id] = g
                core.log("Bot: Expedition rune " .. tostring(r.id) .. " is running, staying there until it is finished")
            end
            if not g.ignored then
                if r.distance > 25 or blocking_mobs(r) > 0 then g.idle_at = nil else g.idle_at = g.idle_at or ctx.now end
                if g.idle_at and ctx.now - g.idle_at > RUNNING_IDLE_MS then
                    g.ignored = true
                    core.log("Bot: Expedition rune " .. tostring(r.id) .. " does not continue, going on without it")
                elseif reachable(ctx, r.pos, 8) and r.distance < bd then
                    best, bd = r, r.distance
                end
            end
        elseif st.running[r.id] then
            core.log("Bot: Expedition rune " .. tostring(r.id) .. " is now in state " .. tostring(r.state))
            st.running[r.id] = nil
        end
    end
    return best
end

local function run_cleanup(task, ctx)
    local s = snapshot(ctx)
    local idx = task.data.index
    local rec = st.records[idx]
    local exc = det_by_index(s, idx)
    if not rec or not exc then return "done", "no detonation record" end
    local det = exc.entity
    if det and targetable(det) and not detonation_started(det) then return "done", "detonator not used yet" end
    local cluster = det and exc.det and footprint(ctx, s, exc.det, exc) or rec.locs
    local members = members_of(ctx, s, cluster)
    local anchor = (det and pos_of(det)) or rec.locs[1] or (members[1] and members[1].r.pos)
    local geode = reachable_geode(ctx)
    if geode then return interact(ctx, task, geode.entity, "geode", "Interacting with the Verisium Geode") end
    local reason, target = incomplete(ctx, s, exc, rec.locs, members)
    if reason == nil then
        finish_cleanup(idx, members)
        return "done", "expedition finished"
    end
    local pkey = "cleanup:" .. tostring(idx)
    local chain = chain_pending(idx)
    mark_progress(ctx, pkey, string.format("cleanup|%s|%d|%d", reason, #members, chain and chain.i or 0))
    if stalled(ctx, pkey, timeout_ms(ctx)) then
        core.log("Bot: Expedition abandoning cleanup of excavation " .. tostring(idx) .. " (stalled on " .. reason .. ")")
        finish_cleanup(idx, members)
        return "done", "cleanup abandoned"
    end
    local mon = nearest_monster(ctx)
    if mon and chain and dist(mon.pos, ctx.pos) > CLEAR_RADIUS then mon = nil end
    if mon then
        if chain and chain.hold then chain.hold.at = math.max(chain.hold.at, ctx.now - 1000) end
        return fight(ctx, task, mon, "Clearing expedition monsters")
    end
    for _, m in ipairs(members) do
        local state = m.r.state
        if m.r.targetable and state ~= 0 and state ~= 1 and state ~= 2 and state ~= 5 then
            return interact(ctx, task, m.r.entity, "loot:" .. m.r.id, "Taking expedition remnant reward")
        end
    end
    local busy = running_remnant(ctx, s.remnants)
    if busy then
        if chain and chain.hold then chain.hold.at = ctx.now end
        return clear_around(ctx, task, busy)
    end
    if chain then return follow_chain(ctx, task, s, chain) end
    local list = live_explosives(s, exc.det, exc, placement_range(ctx))
    local fr = chain_frontier(list)
    if fr then
        local ap = approach_point(ctx, fr.pos, CHAIN_STANDOFF)
        if ap then return move(ctx, task, ap, "chain", "Following expedition chain frontier", 8) end
        return "running", "At the expedition chain frontier"
    end
    if reason == "unreachable_remnant" and target then return move(ctx, task, target.pos, "remnant", "Moving to expedition remnants", 10) end
    if reason == "lootable_remnant" and target then return interact(ctx, task, target.entity, "loot2:" .. target.id, "Taking expedition remnant reward") end
    if #members > 0 then return move(ctx, task, members[1].r.pos, "members", "Moving to expedition remnants", 10) end
    if anchor then return move(ctx, task, anchor, "anchor", "Moving to expedition anchor", 10) end
    return "running", "waiting on " .. reason
end

function ATTACK.defend(task, ctx)
    if not ATTACK.kinds[task.kind] or core.game_ui.is_open("expedition_remnant") == true then return nil end
    local a = ATTACK.find(ctx)
    if not a then return nil end
    for _, p in pairs(st.prog) do
        if p.last then p.last = ctx.now end
    end
    if st.engaged then st.engaged.busy_at = ctx.now end
    local chain = task.kind == "cleanup" and chain_pending(task.data.index)
    if chain and chain.hold then chain.hold.at = ctx.now end
    return a
end

local SCOUT_LIMIT_MS = 60000

local function scout_stalled(ctx, id, cell)
    st.scouting = st.scouting or {}
    local d = dist(ctx.pos, cell)
    local w = st.scouting[id]
    if not w or d < w.near - 5 then
        st.scouting[id] = { near = d, spent = 0, at = ctx.now }
        return false
    end
    w.spent, w.at = w.spent + math.min(ctx.now - w.at, 250), ctx.now
    return w.spent > SCOUT_LIMIT_MS
end

function M.run(task, ctx)
    local enemy = ATTACK.defend(task, ctx)
    if enemy then return fight(ctx, task, enemy, "Killing the attacker first") end
    if task.kind == "scout" then
        if (st.closest[task.data.id] or math.huge) <= SCOUT_DISTANCE then return "done", "scouted" end
        if scout_stalled(ctx, task.data.id, task.cell) then
            core.log("Bot: Expedition giving up on scouting " .. tostring(task.data.id) .. ", no closer for 60 s")
            st.closest[task.data.id] = 0
            return "done", "not getting closer"
        end
        local res, why = Move.to(ctx, task.cell, task.key, { near = 10 })
        if res == "fail" then return "fail", why end
        if res == "arrived" then st.closest[task.data.id] = 0 end
        return "running", "scouting"
    end
    if task.kind == "goto" then
        local res, why = Move.to(ctx, task.cell, task.key, { near = task.data and task.data.near or 10 })
        if res == "fail" then return "fail", why end
        if res == "arrived" then return "done", "reached" end
        return "running", task.label
    end
    if task.kind == "prepare" then return run_prepare(task, ctx, task.entity_id, false) end
    if task.kind == "standalone" then return run_standalone(task, ctx, task.entity_id) end
    if task.kind == "expedition" then return run_expedition(task, ctx) end
    if task.kind == "cleanup" then return run_cleanup(task, ctx) end
    if task.kind == "grab" then return run_grab(task, ctx) end
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "done", "gone" end
    if task.kind == "monster" then
        if not alive(e) then return "done", "killed" end
        local p = pos_of(e)
        if not p then return "done", "gone" end
        return fight(ctx, task, { id = task.entity_id, pos = p }, "Expedition Monster")
    end
    if task.kind == "chest" then
        local okO, opened = pcall(e.is_opened, e)
        if (okO and opened == true) or not targetable(e) then return "done", "opened" end
    elseif task.kind == "geode" then
        if not targetable(e) then return "done", "used" end
    end
    return interact(ctx, task, e, "use", task.label)
end

local CELL_WORLD = 250 / 23

function M.preview(ctx)
    st = fresh()
    local s = snapshot(ctx)
    for _, x in ipairs(s.exc) do
        if x.det and (x.left or 0) > 0 then
            local params = plan_params(ctx, s, { pos = x.det }, x, footprint(ctx, s, x.det, x))
            local handle, why = S.start(params)
            if not handle then return false, tostring(why) end
            local ps = place_state(x.index)
            ps.solve = { handle = handle, params = params, at_build = #x.deployed, index = x.index }
            st.preview = ps
            return true
        end
    end
    return false, "no excavation with explosives left"
end

local DRAW_RANGE = 160 * CELL_WORLD

function M.overlay(theme)
    if st.preview then
        if st.preview.solve then resume_solve(st.preview, 1) else st.preview = nil end
    end
    local v = st.view
    if not v or Store.module(M.id).show_plan == false then return end
    local now = core.get_update_time()
    if now - v.at > 400 then
        v.at = now
        local area = core.object_manager.get_current_area()
        local id = area and area:get_id()
        v.area = v.area or id
        v.shown = id ~= nil and id == v.area
        if not v.shown then return end
        local ok, list = true, st.snap and now - st.snap_at < 1500 and st.snap.exc
        if not list then ok, list = pcall(core.league.expedition.get_excavations) end
        for _, x in ipairs(ok and type(list) == "table" and list or {}) do
            if x.index == v.index and (#(x.deployed or {}) > 0 or not st.fired[v.index]) then v.placed = x.deployed or {} end
        end
        local okR, r = pcall(core.league.expedition.get_radius)
        v.radius = okR and type(r) == "table" and tonumber(r.base_radius or r.radius) or v.radius or 30
        local function world(c)
            if not c then return false end
            local w = core.nav.grid_to_world(c.x, c.y)
            return w and { x = w.x, y = w.y, z = w.z or 0 } or false
        end
        v.wplan, v.wput, v.wrune = {}, {}, {}
        for i, c in ipairs(v.planned) do v.wplan[i] = world(c) end
        for i, c in ipairs(v.placed) do v.wput[i] = world(c) end
        for i, c in ipairs(v.runes) do v.wrune[i] = world(c) end
    end
    if not v.shown or not v.wplan then return end
    local plan_color, put_color, miss_color = theme.accent, { 80, 220, 120, 255 }, { 150, 150, 150, 220 }
    local wp = core.render.world()
    local me = core.object_manager.get_local_player()
    local at = me and me:get_world_position()
    if wp and at then
        local radius = v.radius * CELL_WORLD
        local function near(w)
            return w and math.abs(w.x - at.x) < DRAW_RANGE and math.abs(w.y - at.y) < DRAW_RANGE
        end
        for i, w in ipairs(v.wplan) do
            if near(w) and not v.wput[i] then
                wp:ring(w.x, w.y, radius, { width = 4, glow = 8, color = plan_color })
                wp:text(w.x, w.y, "Plan " .. i, { size = 15, font = "semibold", color = plan_color })
            end
        end
        for i, w in ipairs(v.wput) do
            if near(w) then
                wp:ring(w.x, w.y, radius, { width = 5, glow = 10, color = put_color })
                wp:text(w.x, w.y, "Placed " .. i, { size = 15, font = "semibold", color = put_color })
            end
        end
    end
    local okV, view = pcall(core.map.get_view)
    if not okV or not view then return end
    local p = core.render.painter()
    if not p then return end
    local function chain(points, color, thickness)
        local px, py
        for _, w in ipairs(points) do
            local x, y
            if w then x, y = view:project(w.x, w.y, w.z) end
            if type(x) == "number" and type(y) == "number" then
                if px then
                    local a, b, c, d = view:clip_line(px, py, x, y)
                    if type(a) == "number" and d then p:line(a, b, c, d, { thickness = thickness, color = color }) end
                end
                px, py = x, y
            else
                px, py = nil, nil
            end
        end
    end
    local function dots(points, color, r, ring)
        for i, w in ipairs(points) do
            if w then
                local x, y, inside = view:project(w.x, w.y, w.z)
                if type(x) == "number" and inside then
                    if ring then
                        p:circle(x, y, r, { color = { 0, 0, 0, 90 }, border = color, border_width = 2 })
                    else
                        p:circle(x, y, r, { color = color })
                    end
                    p:text(x, y - r - 14, tostring(i), { size = 12, font = "bold", color = color, align = "center", outline = { 0, 0, 0, 220 } })
                end
            end
        end
    end
    chain(v.wplan, plan_color, 2)
    chain(v.wput, put_color, 3)
    dots(v.wplan, plan_color, 7, true)
    dots(v.wput, put_color, 4, false)
    for i, w in ipairs(v.wrune) do
        local r = v.runes[i]
        if w then
            local x, y, inside = view:project(w.x, w.y, w.z)
            if type(x) == "number" and inside then
                p:text(x, y + 8, r.ex > 0 and string.format("%.0f ex", r.ex) or "no price", {
                    size = 12, font = "semibold", color = r.planned and plan_color or miss_color, align = "center", outline = { 0, 0, 0, 220 },
                })
            end
        end
    end
end

local function auto_fill(mc)
    local ok, rows = pcall(core.data.sql, "SELECT Id FROM gd_Expedition2Recipes")
    if not ok or type(rows) ~= "table" then return 0, 0 end
    local ctx = { now = core.get_update_time() }
    local pmin, bmax = tonumber(mc.auto_pref_min) or 0, tonumber(mc.auto_black_max) or 0
    local pref, black = {}, {}
    for _, row in ipairs(rows) do
        local id = row.Id
        if type(id) == "string" and id ~= "" then
            local v = recipe_value(ctx, id)
            if pmin > 0 and v >= pmin then pref[#pref + 1] = { id = id, v = v } end
            if bmax > 0 and v > 0 and v <= bmax then black[#black + 1] = id end
        end
    end
    table.sort(pref, function(a, b) return a.v > b.v end)
    local ids = {}
    for i, p in ipairs(pref) do ids[i] = p.id end
    if pmin > 0 then mc.preference = table.concat(ids, ", ") end
    if bmax > 0 then mc.blacklist = table.concat(black, ", ") end
    Store.touch()
    return #ids, #black
end

local fill_note = nil
local preview_note = nil
function M.settings(mc, W)
    W.toggle(mc, "show_plan", "Show the explosive plan", "Draws the planned route (accent colour) and the explosives really placed (green) on the map and in the world")
    if not require("bot.init").running and core.ui.kit.button("Preview route", { kind = "secondary" }) then
        local ok, why = require("bot.init").preview_expedition()
        preview_note = ok and "Planning, the route shows up on the map in a few seconds" or ("Not possible: " .. tostring(why))
    end
    if preview_note then core.ui.kit.text(preview_note, { muted = true }) end
    W.number(mc, "chain_wait", "Wait after an explosion", { min = 1, max = 15, unit = "s", detail = "Circles the crater this long for monsters before going to the next one; three times as long while a rune remnant there is still armed" })
    W.number(mc, "exact_seconds", "Exact route search", { min = 0, max = 30, unit = "s", detail = "After the fast solver: searches for a better route or proves the found one is the best. Ends early once it is proven; 0 = off" })
    W.number(mc, "grab_range", "Open chests and runes first within", { min = 0, max = 80, unit = "cells", detail = "Attacks pause for the moment it takes to open Expedition chests and rune rewards this close, even in a fight. Skipped below 40 % life and shield; 0 = off" })
    W.toggle(mc, "sublevels", "Enter Expedition sub-levels", "Sulphur Mines, Gilded Deposit and the like. Off: never enters them and the planner spends no explosives on their entrances")
    W.number(mc, "auto_pref_min", "Auto-fill: preferred from", { min = 0, max = 10000, unit = "ex", detail = "Recipes worth at least this go to the preferred list; 0 = leave it alone" })
    W.number(mc, "auto_black_max", "Auto-fill: blacklist up to", { min = 0, max = 10000, unit = "ex", detail = "Recipes worth at most this go to the blacklist; 0 = leave it alone" })
    if core.ui.kit.button("Auto-fill", { kind = "secondary" }) then
        local np, nb = auto_fill(mc)
        fill_note = string.format("%d preferred, %d blacklisted (prices still loading count as 0 - press again later)", np, nb)
    end
    if fill_note then core.ui.kit.text(fill_note, { muted = true }) end
    W.text(mc, "preference", "Preferred recipes", "Expedition2Recipes Ids in order of preference, comma separated")
    W.text(mc, "blacklist", "Blacklisted recipes", "Expedition2Recipes Ids never to engrave, comma separated")
    W.toggle(mc, "reroll", "Reroll weak remnants", "Uses one Liquid Verisium per remnant when no preferred recipe is offered")
    if mc.reroll then
        W.number(mc, "reroll_below", "Reroll below", { min = 0, max = 1000, unit = "ex", detail = "Also reroll when the best recipe is worth less; 0 = off" })
    end
    W.number(mc, "min_slots", "Minimum sockets", { min = 0, max = 10, detail = "0 = off" })
    W.number(mc, "max_slots", "Maximum sockets", { min = 0, max = 10, detail = "0 = off" })
    W.toggle(mc, "leave_empty_logbook", "Leave logbooks with nothing wanted", "In an Expedition logbook, leaves the area once no wanted remnant, marker or object is left")
    W.number(mc, "remnant_timeout", "Remnant timeout", { min = 30, max = 900, unit = "s", detail = "Give up a remnant or a cleanup without progress after this long" })
    W.set(mc, "skip_targets", "Skip these targets", M.TARGET_NAMES, "The planner ignores these markers and objects")
    W.text(mc, "relic_always", "Relics: always take upsides", "Mod Ids (ExpeditionRelicUpside...), comma separated")
    W.text(mc, "relic_preferred", "Relics: preferred upsides", "Mod Ids (ExpeditionRelicUpside...), comma separated")
    W.text(mc, "relic_blacklist", "Relics: blacklisted downsides", "Mod Ids (ExpeditionRelicDownside...); explosions never touch these relics")
end

return M
