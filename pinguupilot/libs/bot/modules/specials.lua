local Move = require("bot.move")
local okEF, EF = pcall(require, "bot.expfarmer")
if not okEF then EF = nil end

local M = {
    id = "specials",
    name = "Map Mechanics",
    icon = "key-round",
    scope = "map",
    text = "Pulls boss levers, chain anchors, ballista buttons and tower switches, walks onto boss triggers, revisits boss arenas whose force field changed and runs the per-map scripts (citadels, Gateway, towers, Simulacrum, Twisted Domain, Expedition bosses).",
    defaults = { enabled = true, sim_first = "Apex Predators", sim_second = "Escalating Threats" },
    priorities = { { key = "specials", label = "Map Mechanics", default = 1.5 } },
}

local SCAN_MS = 500
local RANGE = 150
local SEND_LIMIT = 6
local LEVER_SAFETY_RADIUS = 150
local SIM_PATROL_RADIUS = 300
local SIM_PORTAL_RANGE = 50

local INTERACT = {
    { path = "Maps/Augury/Objects/DoorLever" },
    { path = "Crypt/Objects/CryptSecretDoorSwitch" },
    { path = "PrisonBossDoorLever" },
    { path = "Objects/PrisonLever" },
    { path = "Castaway/PirateMarker" },
    { path = "UniqueLake/MirrorKalandra" },
    { path = "MiscellaneousObjects/AtlasPointDoodad" },
    { path = "Endgame/AnomalyObject", after_complete = true },
}

local WALK = {
    { path = "Maps/PrecursorTower/Objects/EntranceDoor", blockage_closed = true },
    { path = "UniqueReactor_01/Objects/EntranceDoor", blockage_closed = true },
    { path = "Islands/Precursor/StairButton", tstate = 1 },
    { path = "ArenaRisingPlatform_", min_closest = 30 },
}

local FORCE_FIELD = "BossForceFieldDoor"
local BALLISTA = "PrisonerBossArenaBallistaButton"
local KNEEL_BOSSES = { "PrisonerMonsterBoss", "PrisonerBoss/PrisonerBoss" }

local SIM_CHOICES = { "None", "Escalating Threats", "Apex Predators", "Pure Emotions" }
local SIM_SHARDS = {
    ["Escalating Threats"] = "Metadata/Terrain/Gallows/Leagues/Delirium/Objects/SimulacrumEscalationShardMods",
    ["Apex Predators"] = "Metadata/Terrain/Gallows/Leagues/Delirium/Objects/SimulacrumEscalationShardBoss",
    ["Pure Emotions"] = "Metadata/Terrain/Gallows/Leagues/Delirium/Objects/SimulacrumEscalationShardElite",
}

local AREAS = {
    MapVaalCity = "VaalCity",
    MapVaalFoundry = "VaalFoundry",
    MapWetlands = "Wetlands",
    MapSandspit = "Sandspit",
    MapSinkhole = "Sinkhole",
    MapSunTemple = "SunTemple",
    MapExcavation = "Digsite",
    MapRugosa = "Rugosa",
    MapUniqueInitialTower = "InitialTower",
    MapUniqueReactor_01 = "Gateway",
    MapUniqueReactor_02 = "Gateway",
    MapUniqueReactor_03 = "Gateway",
    MapHideoutFelled_Claimable = "ClaimableHideout",
    MapHideoutLimestone_Claimable = "ClaimableHideout",
    MapHideoutShrine_Claimable = "ClaimableHideout",
    MapHideoutCanal_Claimable = "ClaimableHideout",
    MapUberBoss_IronCitadel = "IronCitadel",
    MapUberBoss_IronCitadel_Quest = "IronCitadel",
    MapUberBoss_CopperCitadel = "CopperCitadel",
    MapUberBoss_CopperCitadel_Quest = "CopperCitadel",
    MapUberBoss_StoneCitadel = "StoneCitadel",
    MapUberBoss_StoneCitadel_Quest = "StoneCitadel",
    MapUberBoss_JadeCitadel = "TheJadeIsles",
    MapCavernCity = "SacredReservoir",
    Delirium_Act1Town = "Simulacrum",
    Delirium_Act1Town_Quest = "Simulacrum",
    MapUberBoss_Delirium = "WitheredWillow",
    Abyss_Pinnacle = "WellOfSouls",
    BreachDomain_01 = "TwistedDomain",
    ChayulaLeague_Tower = "HiveFortress",
    RitualLeagueBoss = "CruxOfNothingness",
    ExpeditionLeagueBoss = "KalguuranTomb",
    ExpeditionSubArea_MedvedBoss = "ExpeditionMedved",
    ExpeditionSubArea_VoranaBoss = "ExpeditionVorana",
    ExpeditionSubArea_UhtredBoss = "ExpeditionUhtred",
    ExpeditionSubArea_OlrothBoss = "ExpeditionOlroth",
    MapUberBoss_FallenStar = "Kingsmarch",
    ExpeditionLogBook_Atoll = "ExpeditionLogBook",
    ExpeditionLogBook_Basin = "ExpeditionLogBook",
    ExpeditionLogBook_Digsite = "ExpeditionLogBook",
    ExpeditionLogBook_Gully = "ExpeditionLogBook",
    ExpeditionLogBook_Peninsula = "ExpeditionLogBook",
    ExpeditionLogBook_Prairie = "ExpeditionLogBook",
    ExpeditionLogBook_Reef = "ExpeditionLogBook",
    ExpeditionLogBook_Tropical = "ExpeditionLogBook",
    ExpeditionLogBook_Tundra = "ExpeditionLogBook",
    ExpeditionLogBook_Wastes = "ExpeditionLogBook",
    MapAlpineRidge = "Tower",
    MapBluff = "Tower",
    MapLostTowers = "Tower",
    MapMesa = "Tower",
    MapPrecursorTowerSwamp = "Tower",
    MapPrecursorTowerMountain = "Tower",
    MapPrecursorTowerForest = "Tower",
    MapPrecursorTowerDesert = "Tower",
    MapPrecursorTowerGrass = "Tower",
    MapSwampTower = "Tower",
    MapUniqueMerchant03_Beach = "NamelessSeer",
    MapUniqueMerchant03_Tropical = "NamelessSeer",
    MapUniqueMerchant03_Raft = "NamelessSeer",
}

local function boss_kneeling()
    for _, pattern in ipairs(KNEEL_BOSSES) do
        for _, e in ipairs(core.object_manager.get_entities({ kind = "monster", path_contains = pattern, max_distance = 200 }) or {}) do
            if e:is_alive() then
                local ok, sm = pcall(e.get_state_machine, e)
                if ok and type(sm) == "table" and sm.kneeling == 1 then return true end
            end
        end
    end
    return false
end

local st = { at = -math.huge, list = {}, used = {}, sends = {}, fields = {} }
local forge = { seen = false, wait_until = nil, triggered = false, limit = 6800 }
local logbook = { start = nil, chunks = nil, done = false }
local sim = { patrol = nil }
local seer = { done = false, tries = 0 }

M.keep_on_resume = true

function M.on_area()
    st = { at = -math.huge, list = {}, used = {}, sends = {}, fields = {} }
    forge = { seen = false, wait_until = nil, triggered = false, limit = 6800 }
    logbook = { start = nil, chunks = nil, done = false }
    sim = { patrol = nil }
    seer = { done = false, tries = 0 }
end

local STONE_LOOK_MS = 8000
local STONE_LIMIT_MS = 90000

local ORACLE = "AbyssJusticeOracleIdentifier"

local function oracle_pending(ctx, waited)
    if ctx.area:get_id() ~= "Abyss_Pinnacle" or st.oracle_done then return false end
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = ORACLE }) or {}) do
        local id = e:get_id()
        local okN, npc = pcall(e.get_npc, e)
        if id and okN and type(npc) == "table" and (npc.has_quest ~= true or (st.sends[id] or 0) >= 3) then
            st.oracle_done = true
            core.log("Bot: the Lurking Creature has nothing more to say, leaving")
            return false
        end
        if id then
            st.stone_hunt = false
            return waited < STONE_LIMIT_MS
        end
    end
    if waited > STONE_LIMIT_MS then
        st.oracle_done = true
        core.log("Bot: the Lurking Creature was not found, leaving")
        return false
    end
    st.stone_hunt = true
    return true
end

local function state_of(e, key)
    local ok, sm = pcall(e.get_state_machine, e)
    if ok and type(sm) == "table" then return sm[key] end
    return nil
end

local TOWER_BEACON = "Metadata/MiscellaneousObjects/Endgame/TowerCompletion"

local function tower_beacons()
    return core.object_manager.get_entities({ path_contains = TOWER_BEACON, sleeping = true }) or {}
end

local function tower_pending(ctx, waited)
    if AREAS[tostring(ctx.area:get_id() or "")] ~= "Tower" or st.tower_done then return false end
    local present = false
    for _, e in ipairs(tower_beacons()) do
        present = true
        if state_of(e, "active") == 1 then
            st.tower_done = true
            core.log("Bot: Precursor Beacon active, the tower is done")
            return false
        end
        local p = e:get_position()
        if p and not st.tower_logged then
            st.tower_logged = true
            core.log(string.format("Bot: Precursor Beacon at %d,%d, %.0f cells away, targetable %s", p.x, p.y, Move.dist(ctx.pos, p), tostring(e:is_targetable())))
        end
    end
    local clear = ctx.bot.by_id.clear
    local searched = waited > STONE_LOOK_MS and not present and clear ~= nil and clear.explore_exhausted()
    if waited > STONE_LIMIT_MS or searched then
        st.tower_done = true
        core.log("Bot: Precursor Beacon " .. (present and "could not be activated" or "not found") .. ", leaving without it")
        return false
    end
    st.stone_hunt = not present and waited > 2000
    return true
end

function M.stone_pending(ctx, done_since)
    if oracle_pending(ctx, ctx.now - done_since) then return true end
    if tower_pending(ctx, ctx.now - done_since) then return true end
    if st.wisp_map == nil then
        local ok, saved = pcall(core.storage.get, "wisp_map")
        st.wisp_map = ok and type(saved) == "table" and saved.wisps == true and saved.area ~= "MapDerelictMansion" and saved.area == ctx.area:get_id() and os.time() - (tonumber(saved.at) or 0) < 3600
        if st.wisp_map then core.log("Bot: wisp map, the Draiocht Hengestone has to be used before leaving") end
    end
    st.stone_hunt = false
    if not st.wisp_map or st.stone_done then return false end
    local present = false
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Endgame/AnomalyObject", sleeping = true }) or {}) do
        local id = e:get_id()
        present = true
        if (st.sends[id] or 0) > 0 and e:is_targetable() ~= true then
            st.stone_done = true
            core.log("Bot: Draiocht Hengestone used")
            return false
        end
        local p = e:get_position()
        if p and not st.stone_logged then
            st.stone_logged = true
            core.log("Bot: Draiocht Hengestone at " .. p.x .. "," .. p.y .. ", targetable " .. tostring(e:is_targetable()))
        end
    end
    local waited = ctx.now - done_since
    local clear = ctx.bot.by_id.clear
    local searched = waited > STONE_LOOK_MS and not present and clear ~= nil and clear.explore_exhausted()
    if waited > STONE_LIMIT_MS or searched then
        if not st.stone_missed then
            st.stone_missed = true
            core.log("Bot: Draiocht Hengestone not found, leaving without it")
        end
        return false
    end
    st.stone_hunt = waited > STONE_LOOK_MS
    return true
end

function M.stone_hunting()
    return st.stone_hunt == true
end

function M.want_exit()
    return (seer.done or sim.done or st.leave) and "map done" or nil
end

function M.settings(mc, W)
    W.choice(mc, "sim_first", "Simulacrum: first shard", SIM_CHOICES, "Escalation shard activated between waves")
    W.choice(mc, "sim_second", "Simulacrum: second shard", SIM_CHOICES)
end

local function map_complete()
    local list = core.league.get_objectives({ which = "required" })
    return type(list) == "table" and #list == 0
end

local function interact_ok(rule, e)
    if e:is_targetable() ~= true then return false end
    if rule.after_complete and not map_complete() then return false end
    if rule.state then
        local v = state_of(e, rule.state)
        if v ~= nil and v >= (rule.done_value or 2) then return false end
    end
    local okT, t = pcall(e.get_transitionable, e)
    if okT and type(t) == "table" and t.fully then return false end
    return true
end

local function walk_ok(rule, e)
    if rule.blockage_closed then
        local ok, b = pcall(e.get_blockage, e)
        if not ok or type(b) ~= "table" or not b.enabled then return false end
    end
    if rule.tstate then
        local ok, t = pcall(e.get_transitionable, e)
        if not ok or type(t) ~= "table" or t.state ~= rule.tstate then return false end
    end
    if rule.min_closest then
        local ok, d = pcall(e.get_closest_distance, e)
        if ok and type(d) == "number" and d < rule.min_closest then return false end
    end
    if rule.state then
        local v = state_of(e, rule.state)
        if v == nil or v ~= rule.state_value then return false end
    end
    return true
end

local function field_closed(e)
    local okB, b = pcall(e.get_blockage, e)
    if okB and type(b) == "table" then return b.enabled == true end
    local okT, t = pcall(e.get_transitionable, e)
    if okT and type(t) == "table" then return t.state ~= 2 end
    return nil
end

local function first(path, opts)
    opts = opts or {}
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = path, kind = opts.kind, max_distance = opts.range or 200 }) or {}) do
        if not opts.alive or e:is_alive() then return e end
    end
    return nil
end

local function state_num(e, key)
    local v = state_of(e, key)
    return tonumber(v) or 0
end

local function reachable(p, r)
    local ok, v = pcall(core.nav.is_reachable, { x = p.x, y = p.y }, r or 0, { links = true })
    return not (ok and v == false)
end

local function walkable_near(x, y, r)
    return Move.spot(x, y, r or 20)
end

local function live(out, key, p, label, near, extra)
    if not p then return end
    local t = { id = key, x = p.x, y = p.y, kind = "walk", label = label, live = true, near = near or 6 }
    for k, v in pairs(extra or {}) do t[k] = v end
    out[#out + 1] = t
end

local function anim_name(e)
    local ok, an = pcall(e.get_animation, e)
    return ok and type(an) == "table" and an.name or nil
end

local function anim_of(e)
    local ok, an = pcall(e.get_animation, e)
    if ok and type(an) == "table" then return an.name, an.position_s end
    return nil, nil
end

local function ents(opts)
    local list = core.object_manager.get_entities(opts)
    return type(list) == "table" and list or {}
end

local function by_path(path, opts)
    opts = opts or {}
    return ents({ path_contains = path, kind = opts.kind, max_distance = opts.range or 400 })
end

local function by_ao(ao, opts)
    opts = opts or {}
    return ents({ ao_path = ao, kind = opts.kind, max_distance = opts.range or 400 })
end

local function dist_of(ctx, e)
    local p = e:get_position()
    return p and Move.dist(ctx.pos, p) or math.huge
end

local function nav_of(e)
    local p = e:get_position()
    if not p then return nil end
    return walkable_near(p.x, p.y, 15) or p
end

local function facing(e)
    local ok, f = pcall(e.get_facing, e)
    if ok and type(f) == "table" and f.x and f.y then return f end
    return nil
end

local function flag(name)
    local ok, v = pcall(core.quests.is_flag_set, name)
    return ok and v == true
end

local function is_complete()
    return flag("MapComplete") or map_complete()
end

local function targetable(e)
    local ok, v = pcall(e.is_targetable, e)
    return ok and v == true
end

local function reward_left_at(npc)
    local left = core.storage.get("left_rewards")
    if type(left) ~= "table" or not next(left) then return false end
    local okP, pending = pcall(core.quests.get_pending_rewards)
    for _, r in ipairs(okP and type(pending) == "table" and pending or {}) do
        if left[r.offer] and r.npc == npc then return true end
    end
    return false
end

local function has_quest(e)
    local okN, n = pcall(e.get_npc, e)
    return okN and type(n) == "table" and n.has_quest == true and not reward_left_at(n.id)
end

local function use(out, e, label, extra)
    local p = e:get_position()
    if not p then return end
    local t = { id = e:get_id(), x = p.x, y = p.y, kind = "interact", label = label, recheck = true }
    for k, v in pairs(extra or {}) do t[k] = v end
    out[#out + 1] = t
end

local function fight(ctx, out, key, e, label, extra, near)
    live(out, key, e:get_position(), label, near or math.max(6, ctx.pilot.reach() * 0.6), extra)
end

local function hold(ctx, out, key, label, extra)
    live(out, key, { x = ctx.pos.x, y = ctx.pos.y }, label, 1000000, extra)
end

local function threat_ok(ctx, r)
    return (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not ctx.bot.is_ignored(r.id)
end

local function nearest_threat(ctx, range, check)
    for _, r in ipairs(require("snapshot").threats({ range = range, limit = 60 }) or {}) do
        if threat_ok(ctx, r) and (not check or check(r)) then return r end
    end
    return nil
end

local function boss_of(aos)
    local any = nil
    for _, ao in ipairs(aos) do
        for _, e in ipairs(by_ao(ao, { kind = "monster" })) do
            local b = e
            local okP, par = pcall(e.get_parent, e)
            if okP and par and par:get_kind() == "monster" then b = par end
            if b:is_alive() then return b end
            any = any or b
        end
    end
    return any
end

local function boss_near(ctx, aos, range)
    for _, ao in ipairs(aos) do
        for _, e in ipairs(by_ao(ao)) do
            if dist_of(ctx, e) < range and e:is_alive() then return true end
        end
    end
    return false
end

local function boss_alive(b)
    return b ~= nil and b:is_alive() and state_num(b, "dead") ~= 1
end

local function safe_lever(ctx, out, lever, label)
    local lp = lever:get_position()
    if not lp then return end
    local mob = nearest_threat(ctx, 300, function(r)
        local dx, dy = r.x - lp.x, r.y - lp.y
        return dx * dx + dy * dy < LEVER_SAFETY_RADIUS * LEVER_SAFETY_RADIUS and reachable(r, 3)
    end)
    if mob then
        live(out, "lever_mob" .. tostring(lever:get_id()), { x = mob.x, y = mob.y }, "Clearing mobs around the lever", math.max(4, ctx.pilot.reach() * 0.6))
    else
        use(out, lever, label)
    end
end

local function lerp(a, b, t)
    local x, y = a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t
    return walkable_near(x, y, 10) or { x = x, y = y }
end

local function first_pos(path)
    for _, e in ipairs(by_path(path)) do
        local p = e:get_position()
        if p then return p end
    end
    return nil
end

local function holodeck(out)
    for _, tr in ipairs(by_path("Metadata/Terrain/Maps/Arenas/Holodeck/HolodeckTransitionReturn")) do
        if targetable(tr) then
            use(out, tr, "Return to the Ancient Enigma")
            return
        end
    end
end

local function hit_point(from, to)
    local ok, r = pcall(core.nav.raycast, { x = from.x, y = from.y }, { x = to.x, y = to.y }, { layer = "walk" })
    if ok and type(r) == "table" and r.blocked then return r.last_free or r.hit or to end
    return to
end

local MAP = {}

local KING_AOS = { "Metadata/Monsters/VoodooKing/VoodooKingBoss3.ao", "Metadata/Monsters/VoodooKing/VoodooKingBoss2.ao", "Metadata/Monsters/VoodooKing/VoodooKingBoss.ao" }

function MAP.CruxOfNothingness(ctx, out)
    if math.floor(ctx.pos.x / 23) >= 22 then
        for _, portal in ipairs(by_path("Metadata/MiscellaneousObjects/PortalToggleableReverseVoodooKing")) do
            local pp = portal:get_position()
            if pp and reachable(pp, 3) then
                out[#out + 1] = { id = portal:get_id(), x = pp.x, y = pp.y, kind = "interact", label = "Take the maze portal", urgent = true, recheck = true }
                return
            end
        end
        live(out, "crux_portal", { x = 908, y = 540 }, "Walk to the maze portal", 8, { urgent = true })
        return
    end
    local boss = boss_of(KING_AOS)
    if boss_alive(boss) then
        local bp = boss:get_position()
        if bp and reachable(bp, 3) then live(out, "king_fight", bp, "Fighting the King in the Mists", 6, { urgent = true }) end
    end
end

function MAP.StoneCitadel(ctx, out)
    for _, d in ipairs(by_ao("Metadata/Monsters/Doryani/TrueDoryani/TrueDoryani.ao")) do
        if state_num(d, "first_aggro") == 0 and dist_of(ctx, d) < 100 then
            live(out, "doryani_start", nav_of(d), "Walk to Doryani to start the fight", 8, { urgent = true })
            return
        end
    end
    holodeck(out)
end

function MAP.IronCitadel(ctx, out)
    for _, fog in ipairs(by_ao("Metadata/Effects/Spells/monsters_effects/Act1_FOUR/Baron/fog_border.ao")) do
        local name = anim_name(fog)
        if name == "fadein" or name == "idle" then
            live(out, "fog_center", fog:get_position(), "Move to the fog center", 6, { urgent = true })
            return
        end
    end
    for _, circle in ipairs(by_path("Metadata/Terrain/Gallows/Act1/1_15/Objects/StoneCircle")) do
        if state_num(circle, "smashed") == 0 then
            live(out, "stone_circle" .. tostring(circle:get_id()), circle:get_position(), "Walk into the circle to start the boss fight", 3)
        end
    end
    holodeck(out)
end

function MAP.Sinkhole(ctx, out)
    for _, clone in ipairs(by_ao("Metadata/Characters/Str/StrFour.ao")) do
        if anim_name(clone) == "idle_unarmed_01" then
            live(out, "strfour", clone:get_position(), "Walk to the clone", 4, { urgent = true })
            return
        end
    end
end

function MAP.Rugosa(ctx, out)
    for _, boss in ipairs(by_ao("Metadata/Monsters/SirenMonster/SirenBossMap.ao")) do
        if boss:is_alive() then
            live(out, "syvora", boss:get_position(), "Fighting Syvora, Daughter of the Deep", 40)
            return
        end
    end
end

function MAP.VaalCity(ctx, out)
    for _, boss in ipairs(by_ao("Metadata/Monsters/VaalMonsters/ViperNapuatzi/ViperNapuatzi.ao")) do
        if boss:is_alive() and not targetable(boss) and dist_of(ctx, boss) < 100 then
            local p = boss:get_position()
            local f = facing(boss)
            if p and f then
                local x, y = p.x + f.x * 50, p.y + f.y * 50
                live(out, "viper_start", walkable_near(x, y, 20) or { x = x, y = y }, "Moving to boss activation", 6, { urgent = true })
                return
            end
        end
    end
end

function MAP.Sandspit(ctx, out)
    for _, boss in ipairs(by_ao("Metadata/Monsters/GreatWhiteOne/GreatWhiteOneMAP.ao")) do
        if boss:is_alive() and dist_of(ctx, boss) < 200 and boss:has_buff("hidden_monster") == true then
            for _, mid in ipairs(by_path("Metadata/Terrain/Gallows/Act4/4_3_1/Objects/SharkBossArenaMiddle")) do
                local p = mid:get_position()
                local f = facing(mid)
                if p and f then
                    local dest = hit_point(p, { x = math.floor(p.x + f.x * 200 + 0.5), y = math.floor(p.y + f.y * 200 + 0.5) })
                    live(out, "shark_start", walkable_near(dest.x, dest.y, 20) or dest, "Moving to boss", 6, { urgent = true })
                    return
                end
            end
        end
    end
end

function MAP.SunTemple(ctx, out)
    for _, boss in ipairs(by_ao("Metadata/Monsters/VaalSunWorshipper/SunWorshipper.ao")) do
        if boss:is_alive() and dist_of(ctx, boss) < 200 and state_of(boss, "first_aggro") == 0 then
            local p = nav_of(boss)
            if p and reachable(p, 0) then
                live(out, "sun_start", p, "Moving to boss", 4, { urgent = true })
                return
            end
        end
    end
end

function MAP.Wetlands(ctx, out)
    local boss = false
    for _, b in ipairs(by_ao("Metadata/Monsters/MudBurrower/MudBurrowerHead.ao", { kind = "monster" })) do
        if b:is_alive() then boss = true end
    end
    if not boss then return end
    for _, trigger in ipairs(by_path("Metadata/Monsters/MudBurrower/Objects/MapTriggerObject")) do
        if targetable(trigger) then
            use(out, trigger, "Interacting with boss trigger")
            return
        end
    end
end

function MAP.VaalFoundry(ctx, out)
    local blocked = false
    for _, b in ipairs(by_path("Metadata/Terrain/Gallows/Act3/3_9/Objects/FlowBlocker")) do
        local ok, bl = pcall(b.get_blockage, b)
        if ok and type(bl) == "table" and bl.enabled then blocked = true end
    end
    if blocked then
        for _, lever in ipairs(by_path("Metadata/Terrain/Gallows/Act3/3_9/Objects/FlowingMetal_StartButton")) do
            if targetable(lever) and state_of(lever, "lever_pull") ~= 2 then safe_lever(ctx, out, lever, "Pull the flowing metal lever") end
        end
    end
    for _, lever in ipairs(by_path("Metadata/Monsters/VaalForgeMaster/Objects/VaalForgeMasterSluceLever")) do
        if targetable(lever) and state_of(lever, "lever_pulled") ~= 2 then safe_lever(ctx, out, lever, "Pull the sluice lever") end
    end
end

function MAP.Tower(ctx, out)
    if not map_complete() then return end
    for _, beacon in ipairs(tower_beacons()) do
        if state_of(beacon, "active") ~= 1 then
            if targetable(beacon) then
                use(out, beacon, "Interacting with Precursor Beacon", { urgent = true })
            else
                live(out, "tower_beacon", nav_of(beacon), "Moving to Precursor Beacon", 3, { urgent = true })
            end
            return
        end
    end
end

function MAP.InitialTower(ctx, out)
    for _, d in ipairs(by_path("Metadata/NPC/Four_Endgame/Doryani/DoryaniTowerMapSummon")) do
        if state_of(d, "emerging") ~= 2 then
            live(out, "doryani_emerge" .. tostring(d:get_id()), nav_of(d), "Waiting for Doryani to emerge", 3)
        elseif has_quest(d) then
            use(out, d, "Talking to Doryani", { talk = true })
        end
    end
    for _, beacon in ipairs(by_path(TOWER_BEACON)) do
        if targetable(beacon) then use(out, beacon, "Interacting with Precursor Beacon") end
    end
end

local GATEWAY_LIFTS = {
    "Metadata/Terrain/Maps/UniqueReactor_01/Objects/Lifts/BossLift",
    "Metadata/Terrain/Maps/UniqueReactor_02/Objects/BossLift",
    "Metadata/Terrain/Maps/UniqueReactor_03/Objects/BossLift",
}
local GATEWAY_BEACONS = {
    "Metadata/Terrain/Maps/UniqueReactor_01/Objects/PrecursorBeaconSouth",
    "Metadata/Terrain/Maps/UniqueReactor_02/Objects/PrecursorBeaconEast",
    "Metadata/Terrain/Maps/UniqueReactor_03/Objects/PrecursorBeaconNorth",
}
local GATEWAY_LEVER = "Metadata/Terrain/Maps/UniqueReactor_02/Objects/BossPlatformLever"

local function gateway_lift()
    for _, path in ipairs(GATEWAY_LIFTS) do
        for _, lift in ipairs(by_path(path, { range = 600 })) do return lift end
    end
    return nil
end

-- Only the Western Gateway has the four boss-platform levers.
function M.gateway_locked(ctx)
    if tostring(ctx.area:get_id() or "")~="MapUniqueReactor_02" then return false end
    if st.gateway_all_four then return false end
    local lift=gateway_lift()
    local count=lift and tonumber(state_of(lift,"levers"))
    if count and count>=4 then
        st.gateway_all_four=true
        core.log("Bot: Gateway all four platform levers verified (4/4); boss route unlocked")
        return false
    end
    return true
end

function MAP.Gateway(ctx, out)
    local lift = gateway_lift()
    local lp = lift and lift:get_position()
    -- Keep the same platform lever task through its activation animation,
    -- even when the entity temporarily becomes untargetable.
    if st.gateway_pending then
        local pending=st.gateway_pending
        out[#out+1]=pending.task
        return
    end
    if lift and state_num(lift, "levers") >= 4 then
        if lp and not reachable(lp, 6) then
            for _, lever in ipairs(by_path(GATEWAY_LEVER, { range = 600 })) do
                live(out, "gateway_watch" .. tostring(lever:get_id()), lever:get_position(), "Observing Gateway boss lift from lever location", 10)
            end
        end
    else
        -- Prioritize the closest reachable, unpulled platform lever.
        local best, best_dist
        for _, lever in ipairs(by_path(GATEWAY_LEVER, { range = 600 })) do
            local p = lever:get_position()
            if targetable(lever) and not st.used[lever:get_id()] and p and reachable(p, 12) then
                local d = Move.dist(ctx.pos, p)
                if not best_dist or d < best_dist then best, best_dist = lever, d end
            end
        end
        if best then
            use(out, best, "Pull the boss platform lever", { urgent = true, gateway_lever = true, platform_lever = true })
            return
        end
    end
    for _, summon in ipairs(by_path("Metadata/Terrain/Maps/UniqueReactor_02/Objects/SummonDoryani")) do
        if targetable(summon) then use(out, summon, "Summoning Doryani") end
    end
    for _, d in ipairs(by_path("Metadata/NPC/Four_Endgame/Doryani/DoryaniEndgameSarcophagus")) do
        if targetable(d) then use(out, d, "Talking to Doryani", { talk = true }) end
    end
    for _, path in ipairs(GATEWAY_BEACONS) do
        for _, b in ipairs(by_path(path, { range = 600 })) do
            local p = b:get_position()
            if p and reachable(p, 6) then
                if targetable(b) then
                    use(out, b, "Interacting with Gateway precursor beacon")
                elseif Move.dist(ctx.pos, p) > 10 then
                    live(out, "gateway_beacon" .. tostring(b:get_id()), p, "Moving to Gateway precursor beacon", 3)
                end
            end
        end
    end
    for _, el in ipairs(by_path("Metadata/Terrain/Maps/UniqueReactor_01/Objects/Lifts/LiftLower_Transition")) do
        local okA, at = pcall(el.get_area_transition, el)
        local known = okA and type(at) == "table" and at.lands ~= nil
        if targetable(el) and not known then use(out, el, "Taking the entrance lift") end
    end
    if not is_complete() then
        if lift and lp and state_num(lift, "levers") >= 4 and reachable(lp, 6) then
            if targetable(lift) then
                use(out, lift, "Taking Gateway boss lift", { urgent = true, gateway_lever = true })
            elseif Move.dist(ctx.pos,lp) > 10 then
                live(out, "gateway_lift", nav_of(lift), "Moving to Gateway boss lift to progress the map", 4, { urgent = true })
            end
            return
        end
        for _, door in ipairs(by_path("Metadata/Terrain/Maps/UniqueReactor_01/Objects/DoorQuest", { range = 600 })) do
            local okB, bl = pcall(door.get_blockage, door)
            local closed = okB and type(bl) == "table" and bl.enabled == true
            local dp = door:get_position()
            if dp and not closed and not reachable(dp, 0) then
                live(out, "gateway_door" .. tostring(door:get_id()), nav_of(door), "Checking on Gateway quest door", 6, { fallback = true })
                return
            end
        end
    end
end

function MAP.HiveFortress(ctx, out)
    local okS, stab = pcall(core.league.breach.get_stabiliser)
    if not okS or type(stab) ~= "table" or not stab.status or stab.status == "not_started" or stab.status == "started" then return end
    for _, e in ipairs(by_path("Metadata/MiscellaneousObjects/AreaTransition_Animate", { range = 600 })) do
        local okA, at = pcall(e.get_area_transition, e)
        local label = okA and type(at) == "table" and tostring(at.label or "") or ""
        if label:find("Stairs", 1, true) or tostring(e:get_name() or ""):find("Stairs", 1, true) then
            local p = nav_of(e)
            if p and reachable(p, 0) then
                use(out, e, "Escaping the Hive Fortress", { urgent = true })
                return
            end
        end
    end
end

function MAP.ClaimableHideout(ctx, out)
    local best, bd = nil, math.huge
    for _, e in ipairs(ents({ kind = "monster", max_distance = 600 })) do
        if e:is_alive() and e:is_hostile() == true and not ctx.bot.is_ignored(e:get_id()) then
            local d = dist_of(ctx, e)
            if d < bd then best, bd = e, d end
        end
    end
    if best then fight(ctx, out, "hideout_mob", best, "Clear hideout mob", { fallback = true }) end
end

function MAP.KalguuranTomb(ctx, out)
    for _, boss in ipairs(by_ao("Metadata/Monsters/LeagueExpeditionNew/Olroth/Olroth.ao")) do
        if boss:is_alive() then
            fight(ctx, out, "olroth", boss, "Fighting Olroth")
            return
        end
    end
end

local JAMANRA_AOS = { "Metadata/Monsters/PerennialKingStage2/PerennialKingStage2.ao" }

function MAP.CopperCitadel(ctx, out)
    if not boss_near(ctx, JAMANRA_AOS, 100) then return end
    local boss = boss_of(JAMANRA_AOS)
    if not boss_alive(boss) then return end
    local asala = nil
    for _, a in ipairs(by_ao("Metadata/NPC/Four_Act2/MarakethMatriarch.ao")) do
        asala = asala or a
    end
    if asala and targetable(asala) and anim_name(boss) == "death_idle_01" then
        use(out, asala, "Talk to Asala", { urgent = true, talk = true })
        return
    end
    local storm = #by_ao("Metadata/Effects/Spells/monsters_effects/Act2_FOUR/PerennialKing/ao/sand_storm_arena.ao") > 0
    if storm and asala then
        live(out, "asala_cover", asala:get_position(), "Moving to Asala", 4, { urgent = true })
        return
    end
    local bp = boss:get_position()
    if bp and reachable(bp, 3) then fight(ctx, out, "jamanra", boss, "Fighting Jamanra", { urgent = true }) end
end

local WILLOW = "Metadata/Monsters/DeliriumTangmazu/"
local WILLOW_KEYS = {
    ["Metadata/Items/Currency/Delirium/DeliriumPinnacleKey"] = true,
    ["Metadata/Items/QuestItems/Gallows/Endgame/DeliriumPinnacleKeyQuest"] = true,
}

local function league_flag(name)
    local ok, v = pcall(core.quests.is_league_flag_set, name)
    return ok and v == true
end

local function willow_key(inventory)
    for _, row in ipairs(core.inventory.get_item_rows(inventory) or {}) do
        if WILLOW_KEYS[tostring(row.id)] then return row end
    end
    return nil
end

local function willow_mirror(ctx, mirror)
    if not ctx.act.every("willow_mirror", 1200, ctx.now) then return end
    local what, res, why
    if league_flag("DeliriumPinnacleKeyUsed") then
        what, res, why = "activating the mirror", core.world.activate_receptacle(mirror)
    else
        local cursor = core.cursor.get()
        if cursor and cursor.empty == false then
            if willow_key("cursor") then
                what, res, why = "socketing the Raven's Reflection", core.world.socket_receptacle(mirror, 0)
            else
                local cell = core.inventory.find_space(cursor.w or 2, cursor.h or 4, "main")
                if not cell then
                    ctx.log_once("willow cursor", "Bot: no room to free the cursor for the Raven's Reflection")
                    return
                end
                what, res, why = "freeing the cursor", core.inventory.place("main", cell.x, cell.y)
            end
        else
            local row = willow_key("main")
            if not row then return end
            what, res, why = "picking up the Raven's Reflection", core.inventory.lift("main", row)
        end
    end
    core.log("Bot: Withered Willow: " .. what .. " -> " .. (res and "ok" or tostring(why)))
end

function MAP.WitheredWillow(ctx, out)
    for _, madox in ipairs(by_path("Metadata/NPC/League/Affliction/ElderMadoxHub")) do
        local wants = has_quest(madox) or not league_flag("DeliriumHubCraftingBenchUnlocked")
        if wants and not st.reward_left and targetable(madox) and (st.sends[madox:get_id()] or 0) < 3 or core.game_ui.is_open("reward") == true then
            use(out, madox, "Talking to Elder Madox", { talk = true, urgent = true })
            return
        end
    end
    if not league_flag("SimulacrumDeliriumCompleted") or league_flag("EndgameDeliriumPinnacleBossDefeated") then return end
    if not league_flag("EndgameDeliriumPinnacleBossOpened") then
        if not league_flag("DeliriumPinnacleKeyUsed") and not willow_key("main") and not willow_key("cursor") then
            ctx.log_once("willow key", "Bot: Withered Willow: no Raven's Reflection in the inventory")
            return
        end
        for _, mirror in ipairs(by_path(WILLOW .. "Objects/TangmazuGrottoMirror", { range = 1500 })) do
            live(out, "willow_mirror", nav_of(mirror), "Opening the mirror", 20, { urgent = true, at_target = function(c)
                local e = core.object_manager.get_entity(mirror:get_id())
                if e then willow_mirror(c, e) end
            end })
            return
        end
        return
    end
    local boss = boss_of({ WILLOW .. "TangmazuBoss.ao" })
    if boss and boss:is_alive() then
        local p = boss:get_position()
        if p and reachable(p, 3) then
            fight(ctx, out, "willow_boss", boss, "Fighting the Raven Trickster", { urgent = true })
            return
        end
    end
    for _, name in ipairs({ "GrottoTransition", "TangmazuMindEntranceAreaTransition_Animate" }) do
        for _, e in ipairs(by_path(WILLOW .. "Objects/" .. name, { range = 1500 })) do
            local p = e:get_position()
            if p and targetable(e) and reachable(p, 8) then
                st.sends[e:get_id()] = 0
                use(out, e, "Using the " .. (name == "GrottoTransition" and "Grotto" or "Mind") .. " transition", { urgent = true })
                return
            end
        end
    end
    for _, e in ipairs(by_path(WILLOW .. "Objects/MindSceneBlocking", { range = 1500 })) do
        local p = e:get_position()
        if p and reachable(p, 8) then
            live(out, "willow_scene", nav_of(e), "Watching the Mind scene", 4, { urgent = true })
            return
        end
    end
end

local LURKING = "Metadata/NPC/Hideout/JusticeOracleIdentifier/AbyssJusticeOracleIdentifier"
local KULEMAK_FX = "Metadata/Effects/Spells/monsters_effects/League_Abyss/Kulemak/"
local WOUNDS = {
    { seen = "AbyssLurkingEndgameNorthCrackSeen", done = "EndgameAbyssDarkDomainBossDefeated" },
    { seen = "AbyssLurkingEndgameSouthCrackSeen", done = "EndgameAbyssOverrunMapComplete" },
    { seen = "AbyssLurkingEndgameEastCrackSeen", done = "EndgameAbyssLightlessVoidBossDefeated" },
}

local function lurking_creature(ctx, out)
    for _, e in ipairs(by_path(LURKING, { range = 1500 })) do
        local p = e:get_position()
        local near = p and walkable_near(p.x, p.y, 25)
        if near then
            if targetable(e) then
                use(out, e, "Talking to the Lurking Creature", { talk = true, urgent = true, stand = near })
            else
                live(out, "lurking_walk", near, "Moving to the Lurking Creature", 6, { urgent = true })
            end
            return e
        end
    end
    return nil
end

local function well_jump(out)
    for _, name in ipairs({ "AbyssJumpInteractableActivated", "AbyssJumpInteractableQuest" }) do
        for _, e in ipairs(by_path("Metadata/MiscellaneousObjects/Abyss/" .. name, { range = 1500 })) do
            local p = e:get_position()
            if p and targetable(e) and reachable(p, 8) then
                use(out, e, "Jumping down the Well", { urgent = true })
                return true
            end
        end
    end
    return false
end

function MAP.WellOfSouls(ctx, out)
    for _, w in ipairs(WOUNDS) do
        if not league_flag(w.done) then
            if league_flag(w.seen) then
                st.leave = "spoke to the Lurking Creature"
                return
            end
            for _, e in ipairs(by_path(LURKING, { range = 1500 })) do
                if not has_quest(e) and core.npc.get_dialog() == nil then
                    st.leave = "the Lurking Creature has no quest"
                    return
                end
            end
            lurking_creature(ctx, out)
            return
        end
    end
    if league_flag("AbyssPinnacleBossKilledQuest") then return end
    if league_flag("AbyssBossKilled1") then
        hold(ctx, out, "kulemak_phase", "Waiting after the first Kulemak", { urgent = true })
        return
    end
    if league_flag("AbyssPinnacleBossInitiatedQuest") then
        if well_jump(out) then return end
        if #by_ao(KULEMAK_FX .. "ven_degen.ao", { range = 1500 }) > 0 then
            local x, y, n = 0, 0, 0
            for _, e in ipairs(by_ao(KULEMAK_FX .. "ven_degen_inner.ao", { range = 1500 })) do
                local p = e:get_position()
                if p then x, y, n = x + p.x, y + p.y, n + 1 end
            end
            local cell = n > 0 and walkable_near(math.floor(x / n + 0.5), math.floor(y / n + 0.5), 25)
            if cell then
                live(out, "kulemak_circle", cell, "Staying inside the circle", 4, { urgent = true })
                return
            end
        end
        local boss = boss_of({ "Metadata/Monsters/LeagueAbyss/LichBoss/LichBoss.ao" })
        if boss and boss:is_alive() then
            fight(ctx, out, "kulemak", boss, "Fighting Kulemak", { urgent = true })
            return
        end
    end
    if flag("AbyssPinnacleKeyQuestHeld") then
        if well_jump(out) then return end
        for _, e in ipairs(by_path("Metadata/Terrain/Gallows/Leagues/Abyss/AbyssPinnacle/Objects/AbyssUberBossDoorQuest", { range = 1500 })) do
            if targetable(e) then
                use(out, e, "Opening the door to the arena", { urgent = true })
                return
            end
        end
        return
    end
    lurking_creature(ctx, out)
end

local BENEDICTUS_AOS = {
    "Metadata/Monsters/TwilightOrder/TwilightOrderExcavationOverlord/TwilightOrderExcavationOverlord.ao",
    "Metadata/Monsters/TwilightOrder/TwilightOrderExcavationOverlord/TwilightOrderOverlordMAP.ao",
}
local BENEDICTUS_OBJ = "Metadata/Monsters/TwilightOrder/TwilightOrderExcavationOverlord/Objects/"

function MAP.Digsite(ctx, out)
    if not boss_near(ctx, BENEDICTUS_AOS, 100) then return end
    local boss = boss_of(BENEDICTUS_AOS)
    if not boss_alive(boss) then return end
    local bp = boss:get_position()
    local name, at = anim_of(boss)
    if name == "pillar_destruction_01" then
        local mid = first_pos(BENEDICTUS_OBJ .. "ArenaMiddle")
        if mid then live(out, "bene_middle", walkable_near(mid.x, mid.y, 15) or mid, "Moving to the arena middle", 4, { urgent = true }) end
        return
    end
    if name == "wall_escape_01" and at and bp then
        if at <= 5.687 then
            live(out, "bene_follow", walkable_near(bp.x, bp.y, 15) or bp, "Following Benedictus", 3, { urgent = true })
            return
        end
        if at <= 12.106 then
            local m1 = first_pos(BENEDICTUS_OBJ .. "MazeSpawnMarkerStart1")
            local m2 = first_pos(BENEDICTUS_OBJ .. "MazeSpawnMarkerStart2")
            local mid = first_pos(BENEDICTUS_OBJ .. "ArenaMiddle")
            if m1 and Move.dist(m1, bp) < 10 then
                if m2 then live(out, "bene_escape", lerp(m1, m2, 1.1), "Escaping the maze", 3, { urgent = true }) end
                return
            end
            if m2 and Move.dist(m2, bp) < 10 then
                if m1 then live(out, "bene_escape", lerp(m2, m1, 1.1), "Escaping the maze", 3, { urgent = true }) end
                return
            end
            if mid and Move.dist(mid, bp) < 10 then
                local other = m1 or m2
                if other then
                    live(out, "bene_escape", lerp(mid, other, 1.1), "Escaping the maze", 3, { urgent = true })
                    return
                end
            end
        end
    end
    if bp and reachable(bp, 3) then fight(ctx, out, "benedictus", boss, "Fighting Benedictus", { urgent = true }) end
end

local TAVAKAI_AOS = {
    "Metadata/Monsters/KaruiChieftain/KaruiChieftainT3.ao",
    "Metadata/Monsters/KaruiChieftain/KaruiChieftainT2.ao",
    "Metadata/Monsters/KaruiChieftain/KaruiChieftainT1.ao",
}

function MAP.TheJadeIsles(ctx, out)
    if not boss_near(ctx, TAVAKAI_AOS, 100) then return end
    local boss = boss_of(TAVAKAI_AOS)
    if not boss_alive(boss) then return end
    local bp = boss:get_position()
    if bp and not reachable(bp, 0) then
        for _, door in ipairs(by_path("Metadata/Monsters/KaruiChieftain/objects/KaruiCaptainBossDoorSmash")) do
            local dp = door:get_position()
            for _, ff in ipairs(by_path("Metadata/MiscellaneousObjects/BossForceFieldDoor")) do
                local fp = ff:get_position()
                if dp and fp and field_closed(ff) == true and Move.dist(fp, dp) < 10 then
                    live(out, "tavakai_door", walkable_near(fp.x, fp.y, 15) or fp, "Moving to the boss door", 4, { urgent = true })
                    return
                end
            end
        end
    end
    for _, forest in ipairs(by_path("Metadata/Monsters/KaruiChieftain/objects/KaruiCaptainBossGodPlantGround")) do
        local fp = forest:get_position()
        if fp then
            live(out, "tavakai_forest", walkable_near(fp.x, fp.y, 15) or fp, "Moving into the god plant", 3, { urgent = true })
            return
        end
    end
    if bp and reachable(bp, 3) then fight(ctx, out, "tavakai", boss, "Fighting Tavakai", { urgent = true }) end
end

local AZMADI_AOS = { "Metadata/Monsters/FaridunOlroth/FaridunBlackPrince.ao" }

function MAP.SacredReservoir(ctx, out)
    if not boss_near(ctx, AZMADI_AOS, 100) then return end
    local boss = boss_of(AZMADI_AOS)
    if not boss_alive(boss) then return end
    if anim_name(boss) == "clone_strike_ultimate_01" then
        local d = core.nav.get_danger(ctx.pos)
        local f = facing(boss)
        if d and d.high and f then
            local p = ctx.pos
            local rx, ry = -f.y, f.x
            local a = hit_point(p, { x = math.floor(p.x - rx * 100 + 0.5), y = math.floor(p.y - ry * 100 + 0.5) })
            local b = hit_point(p, { x = math.floor(p.x + rx * 100 + 0.5), y = math.floor(p.y + ry * 100 + 0.5) })
            local best = Move.dist(p, a) > Move.dist(p, b) and a or b
            local len = Move.dist(p, best)
            if len > 0 then
                live(out, "azmadi_roll", { x = p.x + (best.x - p.x) / len * 10, y = p.y + (best.y - p.y) / len * 10 }, "Rolling out of the clone strike", 1, { urgent = true, roll = true })
                return
            end
        end
    end
    local bp = boss:get_position()
    if bp and reachable(bp, 3) then fight(ctx, out, "azmadi", boss, "Fighting Azmadi", { urgent = true }) end
end

local function circle_edge(ctx, d)
    local cx, cy = math.floor(d.x / 23), math.floor(d.y / 23)
    local radius = (d.radius or 0) / 23
    local function dest(tx, ty)
        local okT, tile = pcall(ctx.area.get_tile, ctx.area, tx * 23 + 11, ty * 23 + 11)
        if okT and type(tile) == "table" and tile.cell and reachable(tile.cell, 0) then return tile.cell end
        return nil
    end
    local dx, dy = 0, math.floor(radius + 0.5)
    while dx <= dy do
        local cell = dest(cx + dx, cy + dy) or dest(cx + dx, cy - dy) or dest(cx - dx, cy + dy) or dest(cx - dx, cy - dy)
            or dest(cx + dy, cy + dx) or dest(cx + dy, cy - dx) or dest(cx - dy, cy + dx) or dest(cx - dy, cy - dx)
        if cell then return cell end
        dx = dx + 1
        local r2 = radius * radius - dx * dx
        if r2 < 0 then break end
        dy = math.floor(math.sqrt(r2) + 0.5)
    end
    return nil
end

local function tile_explored(ex, cell)
    if not ex or not cell then return false end
    local ok, v = pcall(ex.get_value, cell.x, cell.y)
    return ok and type(v) == "number" and v >= 0.9
end

function MAP.TwistedDomain(ctx, out)
    local okD, d = pcall(core.league.breach.get_domain)
    if not okD or type(d) ~= "table" then return end
    if d.state == 0 then
        for _, b in ipairs(by_path("Metadata/MiscellaneousObjects/Breach/EndGameBreach", { range = 1000 })) do
            live(out, "domain_start", nav_of(b), "Starting breach", 4, { urgent = true })
            return
        end
        return
    end
    if d.state == 1 then
        local mob = nearest_threat(ctx, 400, function(r) return reachable(r, 0) end)
        if mob then
            live(out, "domain_mob", { x = mob.x, y = mob.y }, "Fighting mob", math.max(6, ctx.pilot.reach() * 0.6), { urgent = true })
            return
        end
        local cell = circle_edge(ctx, d)
        if cell then
            live(out, "domain_edge", cell, "Moving to circle edge", 6, { urgent = true })
            return
        end
        hold(ctx, out, "domain_idle", "No circle edge found", { urgent = true })
        return
    end
    if flag("DefeatedBoss") then return end
    for _, x in ipairs(by_ao("Metadata/Monsters/Breach/BreachOverseerBoss/ItThatReturned.ao", { range = 600 })) do
        local xp = x:get_position()
        if anim_name(x) == "barrage_flick_01" then
            local f = facing(x)
            if xp and f then
                local bx, by = xp.x - f.x * 20, xp.y - f.y * 20
                local c = core.nav.find_walkable_cell(bx, by, 30)
                live(out, "xesht_behind", c or { x = bx, y = by }, "Xesht barrage, moving behind him", 3, { urgent = true })
                return
            end
        end
        fight(ctx, out, "xesht", x, "Fighting Xesht", { urgent = true })
        return
    end
    local okT, tiles = pcall(ctx.area.get_tiles, ctx.area, { match = "Breach_Boss_01" })
    if okT and type(tiles) == "table" then
        local okE, ex = pcall(ctx.area.get_exploration, ctx.area)
        ex = okE and type(ex) == "table" and ex or nil
        local best, bd = nil, math.huge
        for _, t in ipairs(tiles) do
            if t.cell and not tile_explored(ex, t.cell) then
                local dd = Move.dist(ctx.pos, t.cell)
                if dd < bd and reachable(t.cell, 0) then best, bd = t.cell, dd end
            end
        end
        if best then live(out, "domain_arena", best, "Moving to boss arena", 10, { fallback = true }) end
    end
end

local function logbook_chunks(ctx)
    local okT, tiles = pcall(ctx.area.get_tiles, ctx.area)
    if not okT or type(tiles) ~= "table" then return nil end
    local grid, list = {}, {}
    for _, t in ipairs(tiles) do
        if t.walkable and t.cell then
            grid[t.tx] = grid[t.tx] or {}
            grid[t.tx][t.ty] = t
            list[#list + 1] = t
        end
    end
    local by_tile, main = {}, nil
    for _, t in ipairs(list) do
        if by_tile[t] == nil then
            local chunk = { t }
            by_tile[t] = chunk
            local stack = { t }
            while #stack > 0 do
                local cur = table.remove(stack)
                for ddx = -1, 1 do
                    for ddy = -1, 1 do
                        local col = grid[cur.tx + ddx]
                        local nb = (ddx ~= 0 or ddy ~= 0) and col and col[cur.ty + ddy]
                        if nb and by_tile[nb] == nil then
                            by_tile[nb] = chunk
                            chunk[#chunk + 1] = nb
                            stack[#stack + 1] = nb
                        end
                    end
                end
            end
            if main == nil or #chunk > #main then main = chunk end
        end
    end
    return { by_tile = by_tile, grid = grid, main = main or {} }
end

function MAP.ExpeditionLogBook(ctx, out)
    if logbook.done then return end
    logbook.start = logbook.start or { x = ctx.pos.x, y = ctx.pos.y }
    if not logbook.chunks then
        logbook.chunks = logbook_chunks(ctx)
        if not logbook.chunks then return end
    end
    local c = logbook.chunks
    local col = c.grid[math.floor(logbook.start.x / 23)]
    local start_tile = col and col[math.floor(logbook.start.y / 23)]
    local chunk = start_tile and c.by_tile[start_tile]
    if not chunk or chunk == c.main then
        logbook.done = true
        return
    end
    local okE, ex = pcall(ctx.area.get_exploration, ctx.area)
    ex = okE and type(ex) == "table" and ex or nil
    local cands = {}
    for _, t in ipairs(chunk) do
        if not tile_explored(ex, t.cell) then cands[#cands + 1] = { t = t, d = Move.dist(ctx.pos, t.cell) } end
    end
    table.sort(cands, function(a, b) return a.d < b.d end)
    for _, cand in ipairs(cands) do
        if reachable(cand.t.cell, 0) then
            live(out, "logbook_island", cand.t.cell, "Exploring logbook sub-island", 23, { mult = 0.6 })
            return
        end
    end
end

local function expedition_quest_mobs(ctx, out)
    local best, bd = nil, math.huge
    for _, m in ipairs(ents({ kind = "monster", max_distance = 600 })) do
        local r = m:get_rarity()
        if (r == "rare" or r == "unique") and m:is_alive() and m:is_hostile() == true and not ctx.bot.is_ignored(m:get_id()) then
            local okP, par = pcall(m.get_parent, m)
            local p = m:get_position()
            if not (okP and par) and p and reachable(p, 3) then
                local d = Move.dist(ctx.pos, p)
                if d < bd then best, bd = m, d end
            end
        end
    end
    if best then fight(ctx, out, "exp_quest_mob", best, (best:get_rarity() == "unique" and "Killing Unique Quest Mob" or "Killing Rare Quest Mob")) end
end

local function expedition_boss(ctx, out, ao, label)
    for _, boss in ipairs(by_ao(ao, { range = 600 })) do
        local p = boss:get_position()
        if boss:is_alive() and p and reachable(p, 32) then
            live(out, "exp_boss", p, label, 32)
            return true
        end
    end
    return false
end

local function expedition_talk(out, path, label)
    for _, npc in ipairs(by_path(path, { range = 600 })) do
        local p = npc:get_position()
        if has_quest(npc) and p and reachable(p, 3) then
            use(out, npc, label, { talk = true })
            return true
        end
    end
    return false
end

local function expedition_use(out, path, label, check_reach)
    for _, e in ipairs(by_path(path, { range = 600 })) do
        local p = e:get_position()
        if targetable(e) and p and (not check_reach or reachable(p, 3)) then
            use(out, e, label)
            return true
        end
    end
    return false
end

local function expedition_rune_door(out)
    for _, door in ipairs(by_path("Metadata/Terrain/Gallows/Leagues/Expedition/SubArea_Olroth_Boss/Objects/RuneDoor_Wall", { range = 600 })) do
        local p = door:get_position()
        if state_num(door, "open") == 0 and p and reachable(p, 10) then
            live(out, "exp_rune_door" .. tostring(door:get_id()), nav_of(door), "Exploding rune door", 3)
            return true
        end
    end
    return false
end

local function expedition_guide(out, npc, key, talk_label, walk_label)
    local p = npc:get_position()
    if not p or not reachable(p, 3) then return false end
    if has_quest(npc) then
        use(out, npc, talk_label, { talk = true })
        return true
    end
    if not targetable(npc) and state_of(npc, "hide") ~= 1 then
        live(out, key, nav_of(npc), walk_label, 3)
        return true
    end
    return false
end

local function abyss_jump(ctx, out)
    local name = anim_name(ctx.me)
    if name and tostring(name):match("^abyss_jump") then
        hold(ctx, out, "exp_jump", "Waiting for the jump to land", { urgent = true })
        return true
    end
    return false
end

local EXP_SUBAREA = "Metadata/Terrain/Gallows/Leagues/Expedition/SubArea_Medved_Boss/Objects/SubAreaTransition"

function MAP.ExpeditionMedved(ctx, out)
    if abyss_jump(ctx, out) then return end
    expedition_quest_mobs(ctx, out)
    if expedition_boss(ctx, out, "Metadata/Monsters/LeagueExpeditionNew/Medved/MedvedBoss.ao", "Killing Medved Boss") then return end
    for _, path in ipairs({ "Metadata/Terrain/Gallows/Leagues/Expedition/SubArea_Medved_Boss/Objects/MedvedTitle", "Metadata/Monsters/LeagueExpeditionNew/Medved/IntroPool" }) do
        for _, hint in ipairs(by_path(path, { range = 600 })) do
            local okC, closest = pcall(hint.get_closest_distance, hint)
            local p = hint:get_position()
            if okC and type(closest) == "number" and closest > 50 and p and reachable(p, 32) then
                live(out, "medved_hint" .. tostring(hint:get_id()), nav_of(hint), "Approaching Medved Hint", 32)
                return
            end
        end
    end
    if expedition_use(out, EXP_SUBAREA, "Descending!", false) then return end
    if expedition_use(out, "Metadata/Terrain/Gallows/Leagues/Expedition/SubArea_Medved_Boss/Objects/ExpeditionDetonator_BossEntrance", "Detonating the entrance detonator", true) then return end
    if expedition_talk(out, "Metadata/Terrain/Gallows/Leagues/Expedition/SubArea_Medved_Boss/Objects/GwennenSummonMedvedArena", "Talking with Gwennen about Medved") then return end
    for _, g in ipairs(by_ao("Metadata/Monsters/NPC/Gwennen.ao", { range = 600 })) do
        if expedition_guide(out, g, "medved_gwennen", "Talking to Gwennen", "Approaching Gwennen") then return end
    end
    for _, tr in ipairs(by_path(EXP_SUBAREA, { range = 600 })) do
        local p = tr:get_position()
        if p and reachable(p, 32) then
            live(out, "medved_transition", nav_of(tr), "Moving to the area transition", 3)
            return
        end
    end
end

function MAP.ExpeditionVorana(ctx, out)
    if abyss_jump(ctx, out) then return end
    expedition_quest_mobs(ctx, out)
    if expedition_boss(ctx, out, "Metadata/Monsters/LeagueExpeditionNew/Vorana/Vorana.ao", "Killing Vorana Boss") then return end
    if expedition_use(out, EXP_SUBAREA, "Descending!", false) then return end
    if expedition_use(out, "Metadata/Terrain/Gallows/Leagues/Expedition/SubArea_Vorana_Boss/Objects/ExpeditionDetonator_BossEntrance", "Detonating the entrance detonator", true) then return end
    if expedition_talk(out, "Metadata/Terrain/Gallows/Leagues/Expedition/SubArea_Vorana_Boss/Objects/TujenSummonVoranaArena", "Talking with Tujen about Vorana") then return end
    for _, t in ipairs(by_path("Metadata/NPC/League/Expedition/TujenVoranaIsland", { range = 600 })) do
        if expedition_guide(out, t, "vorana_tujen", "Talking to Tujen", "Approaching Tujen") then return end
    end
    for _, tr in ipairs(by_path(EXP_SUBAREA, { range = 600 })) do
        local p = tr:get_position()
        if p then
            local c = core.nav.find_walkable_cell(p.x, p.y, 35)
            live(out, "vorana_transition" .. tostring(tr:get_id()), c or p, "Moving to the area transition", 35)
        end
    end
end

function MAP.ExpeditionOlroth(ctx, out)
    expedition_quest_mobs(ctx, out)
    if expedition_boss(ctx, out, "Metadata/Monsters/LeagueExpeditionNew/Olroth/Olroth.ao", "Killing Olroth Boss") then return end
    if expedition_talk(out, "Metadata/Terrain/Gallows/Leagues/Expedition/SubArea_Olroth_Boss/Objects/DannigSummonOlrothArena", "Talking to (Summoned) Dannig") then return end
    if expedition_use(out, "Metadata/Terrain/Gallows/Leagues/Expedition/SubArea_Olroth_Boss/Objects/ExpeditionDetonator_BossEntrance", "Detonating the entrance detonator", true) then return end
    if expedition_talk(out, "Metadata/NPC/League/Expedition/DannigOlrothIsland", "Talking to Dannig") then return end
    expedition_rune_door(out)
end

function MAP.ExpeditionUhtred(ctx, out)
    expedition_quest_mobs(ctx, out)
    if expedition_boss(ctx, out, "Metadata/Monsters/LeagueExpeditionNew/Uhtred/Uhtred.ao", "Killing Uhtred Boss") then return end
    if expedition_talk(out, "Metadata/Terrain/Gallows/Leagues/Expedition/SubArea_Uhtred_Boss/Objects/RogSummonUhtredArena_", "Talking to (Summoned) Rog") then return end
    if expedition_use(out, "Metadata/Terrain/Gallows/Leagues/Expedition/SubArea_Uhtred_Boss/Objects/ExpeditionDetonator_BossEntrance", "Detonating the entrance detonator", true) then return end
    if expedition_talk(out, "Metadata/NPC/League/Expedition/RogUhtredIsland", "Talking to Rog") then return end
    expedition_rune_door(out)
end

function MAP.Kingsmarch(ctx, out)
    if not EF then return end
    local order = EF.quest_state()
    if st.quest_order ~= order then
        st.quest_order = order
        st.used, st.sends = {}, {}
    end
    EF.kingsmarch(ctx, out, {
        by_path = by_path, by_ao = by_ao, ents = ents, use = use, live = live, hold = hold, fight = fight,
        has_quest = has_quest, reachable = reachable, nav_of = nav_of, targetable = targetable, state_num = state_num, dist = dist_of,
        near = function(e) return dist_of(ctx, e) end,
    })
end

local function loot_pending(ctx)
    for _, t in ipairs(ctx.tasks.proposals or {}) do
        if t.module and t.module.id == "loot" then return true end
    end
    return false
end

local function sim_inside(p, radius)
    local ok, v = pcall(core.nav.is_reachable, { x = math.floor(p.x), y = math.floor(p.y) }, radius or 0)
    return ok and v == true
end

local function sim_patrol_point(ctx, center)
    if not sim.patrol or Move.dist(sim.patrol.center, center) > 20 then
        sim.patrol = { center = { x = center.x, y = center.y }, next = nil }
    end
    local pt = sim.patrol
    if pt.next and Move.dist(ctx.pos, pt.next) >= 10 and sim_inside(pt.next) then return pt.next end
    pt.next = nil
    for _ = 1, 24 do
        local a = math.random() * math.pi * 2
        local r = math.random(0, math.floor(SIM_PATROL_RADIUS / 10)) * 10
        local p = { x = math.floor(center.x + r * math.cos(a)), y = math.floor(center.y + r * math.sin(a)) }
        if sim_inside(p) and Move.dist(ctx.pos, p) >= 10 then
            pt.next = p
            break
        end
    end
    pt.next = pt.next or { x = center.x, y = center.y }
    return pt.next
end

function MAP.Simulacrum(ctx, out)
    local mob = nearest_threat(ctx, 400, function(r) return sim_inside(r, 8) end) or nearest_threat(ctx, 400)
    if mob then live(out, "sim_mob", { x = mob.x, y = mob.y }, "Killing monster", math.max(6, ctx.pilot.reach() * 0.6)) end
    local okS, s = pcall(core.league.simulacrum.get_state)
    if not okS or type(s) ~= "table" or not s.possible then return end
    local init_id = s.initiator and s.initiator:get_id()
    if init_id then
        st.used[init_id] = nil
        if (st.sends[init_id] or 0) >= SEND_LIMIT - 1 and targetable(s.initiator) then sim.need_shard = s.wave end
        if not targetable(s.initiator) or (st.sends[init_id] or 0) >= SEND_LIMIT then st.sends[init_id] = nil end
    end
    local mc = ctx.mcfg(M.id)
    local skip_shards = ctx.area:get_id() == "Delirium_Act1Town_Quest" and sim.need_shard ~= s.wave
    for _, choice in ipairs(skip_shards and {} or { mc.sim_first or "None", mc.sim_second or "None" }) do
        local path = SIM_SHARDS[choice]
        if path then
            for _, shard in ipairs(by_path(path, { range = 600 })) do
                local p = nav_of(shard)
                if targetable(shard) and p and reachable(p, 0) and state_num(shard, "detonate") == 0 then
                    use(out, shard, "Activating " .. choice)
                    return
                end
            end
        end
    end
    if s.finishable and s.finalizer and targetable(s.finalizer) then
        use(out, s.finalizer, "Interacting with the final mirror")
        return
    end
    if not mob then
        for _, mirror in ipairs(by_path("Objects/SimulacrumEndMirror", { range = 1000 })) do
            local over = state_num(mirror, "simulacrum_over")
            if over and over > 0 and targetable(mirror) then
                if not loot_pending(ctx) then use(out, mirror, "Interacting with the final mirror") end
                return
            end
        end
    end
    if s.finished then sim.over = true end
    if not sim.over and ctx.area:get_id() == "Delirium_Act1Town_Quest" then
        local okF, set = pcall(core.quests.is_league_flag_set, "SimulacrumDeliriumCompleted")
        sim.over = okF and set == true
    end
    if sim.over then
        if loot_pending(ctx) then return end
        sim.finished_at = sim.finished_at or ctx.now
        if ctx.now - sim.finished_at < 7000 then
            hold(ctx, out, "sim_loot", "Waiting for the final mirror loot")
            return
        end
        local portal, pd = nil, math.huge
        for _, e in ipairs(by_path("Metadata/MiscellaneousObjects/MultiplexPortal", { range = 1000 })) do
            local d = dist_of(ctx, e)
            if d < pd then portal, pd = e, d end
        end
        if portal and pd >= SIM_PORTAL_RANGE then
            live(out, "sim_portal_walk", nav_of(portal), "Moving to the portal", SIM_PORTAL_RANGE - 5)
        elseif portal and targetable(portal) then
            use(out, portal, "Final wave finished, exiting map")
        elseif not portal then
            if not sim.entrance then
                local okE, exits = pcall(ctx.area.get_exits, ctx.area)
                local ex = okE and type(exits) == "table" and exits[1] or nil
                sim.entrance = ex and core.nav.find_walkable_cell(ex.x, ex.y, 300, { reachable = true }) or false
                core.log("Bot: no portal here, entrance " .. (sim.entrance and (sim.entrance.x .. "," .. sim.entrance.y) or "unknown"))
            end
            if sim.entrance and not sim.at_entrance then
                if Move.dist(ctx.pos, sim.entrance) <= 15 then
                    sim.at_entrance = true
                else
                    live(out, "sim_entrance", sim.entrance, "Going back to the entrance portal", 10)
                    return
                end
            end
            sim.done = true
        end
        return
    end
    local ready = s.initiator and targetable(s.initiator)
    if not mob and loot_pending(ctx) then return end
    if s.phase == "active" or (s.phase == "starting" and not ready) then
        local center = nil
        if s.initiator then center = nav_of(s.initiator) end
        center = center or s.initiator_pos
        if center then live(out, "sim_patrol", sim_patrol_point(ctx, center), "Searching the arena for monsters", 6) end
        return
    end
    local init = s.initiator
    local ip = init and nav_of(init)
    if init and targetable(init) and ip and reachable(ip, 0) then
        use(out, init, "Starting the next wave")
        return
    end
    local loc = s.initiator_pos or ip
    if loc then
        if not reachable(loc, 0) then loc = core.nav.find_walkable_cell(loc.x, loc.y, 2300, { reachable = true }) or loc end
        live(out, "sim_initiator", loc, "Moving to the initiator", 6)
    end
end

local SEER = "Metadata/NPC/Four_Endgame/WanderingUniques"
local SEER_PRICE_WAIT_MS = 15000

local function seer_best(items)
    local best, value, missing = nil, -1, 0
    local names = {}
    for _, row in ipairs(items) do
        local ok, p = pcall(core.economy.get_price, row)
        local ex = ok and type(p) == "table" and tonumber(p.exalted or p.chaos) or nil
        if not ex then missing = missing + 1 end
        names[#names + 1] = tostring(row.unique_name or row.name) .. " " .. (ex and string.format("%.1f ex", ex) or "no price")
        if (ex or 0) > value then best, value = row, ex or 0 end
    end
    return best, value, missing, table.concat(names, ", ")
end

local function seer_owned(name)
    local n = 0
    for _, row in ipairs(core.inventory.get_items("main") or {}) do
        if tostring(row.unique_name or row.name) == name then n = n + 1 end
    end
    return n
end

function MAP.NamelessSeer(ctx, out)
    if seer.done then return end
    if seer.name and seer_owned(seer.name) > seer.before then
        ctx.event("took " .. seer.name .. " from the Nameless Seer")
        seer.done = true
        ctx.act.close_panels(ctx.now)
        return
    end
    if core.game_ui.is_open("purchase") == true and core.vendor.get_mode() == "buy" then
        local items = core.inventory.get_items("vendor") or {}
        hold(ctx, out, "seer_gift", "Choosing the gift of the Nameless Seer", { urgent = true })
        if #items == 0 then return end
        seer.opened = seer.opened or ctx.now
        local best, value, missing, text = seer_best(items)
        if missing > 0 and ctx.now - seer.opened < SEER_PRICE_WAIT_MS then return end
        if missing == #items then
            ctx.log_once("seer prices", "Bot: no prices for the gifts of the Nameless Seer, waiting (" .. text .. ")")
            return
        end
        if ctx.act.every("seer_take", 2000, ctx.now) then
            seer.tries = seer.tries + 1
            if seer.tries > 5 then
                ctx.event("the Nameless Seer's gift could not be taken, is the inventory full?")
                seer.done = true
                return
            end
            seer.name = tostring(best.unique_name or best.name)
            seer.before = seer_owned(seer.name)
            core.log("Bot: Nameless Seer offers " .. text)
            local r, why = core.vendor.buy(best)
            core.log(string.format("Bot: taking %s (%.1f ex): %s", seer.name, value, r and "sent" or tostring(why)))
        end
        return
    end
    local d = core.npc.get_dialog()
    if d and tostring(d.name) == "Nameless Seer" and #(d.choices or {}) > 0 then
        local gift, speech = false, false
        for _, x in ipairs(d.choices) do
            if x.kind == "ChooseOneUnique" and x.enabled ~= false then gift = true end
            if x.menu == "speech" or tostring(x.text) == "Continue" then speech = true end
        end
        if not gift and not speech then
            core.log("Bot: the Nameless Seer has no gift left")
            seer.done = true
            ctx.act.close_panels(ctx.now)
            return
        end
    end
    local npc = by_path(SEER, { range = 600 })[1]
    if npc and not d and (st.sends[npc:get_id()] or 0) >= 2 then
        for _, line in ipairs(core.npc.get_talks(npc) or {}) do
            if line.category == "ChooseOneUnique" and line.enabled == false then
                ctx.event("the Nameless Seer's gift is already taken")
                seer.done = true
                return
            end
        end
    end
    if npc and targetable(npc) then use(out, npc, "Taking the gift of the Nameless Seer", { talk = true, choice = "Take Gift", urgent = true }) end
end

function M.hold_still(ctx)
    local okB, has = pcall(ctx.me.has_buff, ctx.me, "voodoo_king_punishment_moving")
    if not okB or has ~= true then return false end
    local d = core.nav.get_danger(ctx.pos)
    return not (d and d.high)
end

local function map_scripts(ctx, out)
    local logic = AREAS[tostring(ctx.area:get_id() or "")]
    if logic and MAP[logic] then
        local okL, errL = pcall(MAP[logic], ctx, out)
        if not okL then ctx.log_once("map logic " .. logic, "Bot: " .. logic .. " map logic error: " .. tostring(errL)) end
    end

    for _, lv in ipairs(core.object_manager.get_entities({ path_contains = "Maps/Augury/Objects/DoorLever" }) or {}) do
        local okT, targ = pcall(lv.is_targetable, lv)
        local lp = lv:get_position()
        if okT and targ == true and lp then
            local mob = nil
            for _, r in ipairs(require("snapshot").threats({ range = 200, limit = 30 }) or {}) do
                if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not ctx.bot.is_ignored(r.id) then
                    local dx, dy = r.x - lp.x, r.y - lp.y
                    if dx * dx + dy * dy < 150 * 150 and (not mob or r.distance < mob.distance) then mob = r end
                end
            end
            if mob then
                live(out, "lever_mob", { x = mob.x, y = mob.y }, "Clearing mobs around the lever", math.max(4, ctx.pilot.reach() * 0.6), { urgent = true })
            else
                out[#out + 1] = { id = lv:get_id(), x = lp.x, y = lp.y, kind = "interact", label = "Pull the arena lever", urgent = true }
            end
            break
        end
    end

    local seal_open = false
    for i = 1, 3 do
        for _, sl in ipairs(core.object_manager.get_entities({ path_contains = "Gallows/Act2/2_2/Objects/BossChainAnchor_" .. i, max_distance = 200 }) or {}) do
            local okT, targ = pcall(sl.is_targetable, sl)
            local okY, types = pcall(sl.get_types, sl)
            local inter = false
            for _, t in ipairs(okY and type(types) == "table" and types or {}) do
                if t == "interactable" then inter = true end
            end
            local sp = sl:get_position()
            if okT and targ == true and inter and sp and not seal_open then
                out[#out + 1] = { id = sl:get_id(), x = sp.x, y = sp.y, kind = "interact", label = "Activate the Runic Seal", urgent = true, seal = true }
                seal_open = true
            end
        end
    end

    -- Match the boss, NOT the nearby fog daemon which is also a monster.
    local balbala=nil
    for _,e in ipairs(core.object_manager.get_entities({path_contains="Metadata/Monsters/Balbala/Balbala",kind="monster",max_distance=200}) or {}) do
        local path=tostring(e:get_path())
        if not path:find("BalbalaFog",1,true) and e:is_alive() then balbala=e; break end
    end
    if balbala and not seal_open then
        local okH,h=pcall(balbala.get_health_percent,balbala)
        local bp=balbala:get_position()
        if okH and type(h)=="number" and h<99.5 and bp then
            local a=tostring(anim_name(balbala) or ""):lower()
            local hidden=balbala:is_targetable()==false
            for _,b in ipairs(balbala:get_buffs() or {}) do
                local name=tostring(b.name or ""):lower()
                if name=="hidden_monster" or name:find("invulnerable",1,true) then hidden=true end
            end
            local fog=hidden or a:find("fog",1,true) or a:find("vanish",1,true) or a:find("hide",1,true) or a:find("disappear",1,true)
            if fog then
                local f=st.balbala_fog
                local center=first("BalbalaFogMarker",{range=200})
                center=center and center:get_position()
                if not f then
                    f={i=1,last_at=0}; st.balbala_fog=f
                    core.log("Bot: Balbala poison phase — release Cyclone and search arena perimeter")
                end
                ctx.bot.hold_combat_until=math.max(ctx.bot.hold_combat_until or 0,ctx.now+700)
                if ctx.pilot.interrupt_channel then ctx.pilot.interrupt_channel("Balbala poison phase") end
                local points={}
                for _,e in ipairs(core.object_manager.get_entities({path_contains="BalbalaArenaMarker",max_distance=180}) or {}) do
                    local p=e:get_position()
                    if p and (not center or Move.dist(p,center)>30) then table.insert(points,p) end
                end
                if center then table.sort(points,function(a,b) return math.atan2(a.y-center.y,a.x-center.x)<math.atan2(b.y-center.y,b.x-center.x) end) end
                local goal
                -- Hidden boss coordinates are useful only if away from the fog centre.
                if bp and (not center or Move.dist(bp,center)>25) and Move.dist(bp,ctx.pos)>7 and reachable(bp,3) then goal=bp end
                if not goal and #points>0 then
                    if not f.initialized then
                        local best=math.huge
                        for i,p in ipairs(points) do local d=Move.dist(ctx.pos,p); if d<best then best=d; f.i=i end end
                        f.initialized=true
                    end
                    local p=points[f.i]
                    if not p or Move.dist(ctx.pos,p)<8 or ctx.now-f.last_at>2200 then
                        f.i=f.i%#points+1; f.last_at=ctx.now; p=points[f.i]
                    end
                    goal=p and (walkable_near(p.x,p.y,8) or p)
                end
                if goal then live(out,"balbala_fog",goal,"Balbala: search poison phase",3,{urgent=true}) end
            else
                if st.balbala_fog then
                    st.balbala_fog=nil; core.log("Bot: Balbala visible again — resuming boss combat")
                end
                live(out,"balbala",bp,"Fight Balbala",math.max(6,ctx.pilot.reach()*0.6),{urgent=true})
            end
        end
    else st.balbala_fog=nil end

    local levers, pulled = 0, 0
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Maps/Augury/Objects/DoorLever", max_distance = 400 }) or {}) do
        levers = levers + 1
        if e:is_targetable() ~= true then pulled = pulled + 1 end
    end
    if levers > 0 and pulled >= 3 then
        local door = first("Maps/Augury/Objects/ArenaDoor", { range = 400 })
        local dp = door and door:get_position()
        local okT, t = false, nil
        if door then okT, t = pcall(door.get_transitionable, door) end
        if dp and not (okT and type(t) == "table" and t.state == 2) then
            out[#out + 1] = { id = "augury_door", x = dp.x, y = dp.y, kind = "walk", label = "Walk to the Augury door", near = 10 }
        end
    end

    local proxy = first("TitanBoss/Objects/BossLootProxy", { range = 400 })
    if proxy then
        local pp = proxy:get_position()
        local titan = first("TitanBoss/TitanBoss", { kind = "monster", alive = true, range = 400 })
        if titan and state_num(titan, "dead") ~= 1 then
            forge.seen = true
            local okD, delay = pcall(titan.get_stat, titan, "monster_delay_item_drops_millis")
            if okD and type(delay) == "number" and delay > 0 then forge.limit = delay + 2000 end
        elseif forge.seen and not forge.wait_until then
            forge.wait_until = ctx.now + forge.limit
        end
        if forge.wait_until and ctx.now < forge.wait_until and pp then
            live(out, "forge_loot", walkable_near(pp.x, pp.y, 15) or pp, "Wait for the Titan loot", 10, { urgent = true })
        end
        local okTB, tbar = pcall(core.game_ui.get_boss_bar)
        if okTB and type(tbar) == "table" and tbar.visible == true and #(tbar.bars or {}) > 0 then forge.triggered = true end
        local mid = first("TitanBoss/MiddleTarget", { range = 400 })
        local mp = mid and mid:get_position()
        if not forge.triggered and pp and mp then
            local dx, dy = mp.x - pp.x, mp.y - pp.y
            local len = math.sqrt(dx * dx + dy * dy)
            if len > 0 then
                local tl = { x = pp.x + dx / len * 40, y = pp.y + dy / len * 40 }
                local d = Move.dist(ctx.pos, tl)
                if d < 10 then
                    forge.triggered = true
                elseif d < 150 and reachable(tl, 0) then
                    live(out, "forge_start", tl, "Start the Titan fight", 6, { urgent = true })
                end
            end
        end
    end
end

local QUEST_NPCS = {
    { path = "Metadata/Monsters/NPC/Torment/TormentNPC", name = "Delwyn" },
    { ao = "Metadata/NPC/League/Torment/TormentNPC.ao", name = "Delwyn" },
    { ao = "Metadata/Monsters/AiofeDruidsWife/AiofeDruidsWife.ao", name = "Aoife" },
    { ao = "Metadata/NPC/League/Incursion/TreasureHunter.ao", name = "the Treasure Hunter" },
    { ao = "Metadata/NPC/Hideout/JusticeOracleIdentifier/AbyssJusticeOracleIdentifier.ao", name = "the Oracle" },
    { path = "Metadata/NPC/Four_Endgame/Doryani/DoryaniTowerMapSummon", name = "Doryani" },
    { path = "Metadata/NPC/Four_Act3/DoryaniEndgameTownAtlasTalk", name = "Doryani", approach = true },
}
local NPC_TALK_LIMIT = 3
local OWN_MODULE_NPCS = { "League/Affliction/ElderMadox", "Monsters/Breach/NPC/ChayulaFarmer" }

local function other_quest_npcs(ctx, present, out)
    if AREAS[tostring(ctx.area:get_id() or "")] then return end
    for _, e in ipairs(ents({ kind = "npc", max_distance = 600 })) do
        local id, p, path = e:get_id(), e:get_position(), tostring(e:get_path() or "")
        local own = false
        for _, part in ipairs(OWN_MODULE_NPCS) do own = own or path:find(part, 1, true) ~= nil end
        local known = id and st.npcs[id]
        if known and p and not own and not present[id] and not has_quest(e) then
            present[id] = true
            if known.wanted and (st.sends[id] or 0) > 0 then core.log("Bot: finished talking to " .. tostring(known.name)) end
            if (st.sends[id] or 0) > 0 then known.done = true end
            known.wanted = false
        end
        if id and p and not own and not present[id] and has_quest(e) then
            present[id] = true
            local name = tostring(e:get_name() or "the NPC")
            local k = st.npcs[id]
            if not k or k.name ~= name then
                k = { closest = Move.dist(ctx.pos, p), x = p.x, y = p.y, name = name }
                st.npcs[id] = k
                core.log("Bot: quest NPC " .. name .. " wants to talk (" .. path .. ")")
            end
            k.done = (st.sends[id] or 0) >= NPC_TALK_LIMIT
            k.wanted = not k.done
            k.seen_at = k.seen_at or ctx.now
            if k.wanted and reachable(p, 8) then
                if targetable(e) then
                    use(out, e, "Talking to " .. name, { talk = true })
                elseif ctx.now - k.seen_at < 20000 then
                    live(out, "npc_wait_" .. tostring(id), nav_of(e), "Waiting for " .. name .. " to talk", 15)
                end
            end
        end
    end
end

local function quest_npcs(ctx, out)
    st.npcs = st.npcs or {}
    local dialog = core.npc.get_dialog() ~= nil
    local present = {}
    for _, cfg in ipairs(QUEST_NPCS) do
        for _, e in ipairs(cfg.path and by_path(cfg.path, { range = 600 }) or by_ao(cfg.ao, { range = 600 })) do
            local id, p = e:get_id(), e:get_position()
            if id and p and not present[id] then
                present[id] = true
                local d = Move.dist(ctx.pos, p)
                local k = st.npcs[id]
                if not k then
                    k = { closest = d }
                    st.npcs[id] = k
                    core.log("Bot: quest NPC " .. cfg.name .. " in the map, quest " .. tostring(has_quest(e)) .. ", targetable " .. tostring(targetable(e)))
                end
                k.x, k.y, k.name = p.x, p.y, cfg.name
                k.closest = math.min(k.closest, d)
                local talks = st.sends[id] or 0
                if talks > 0 and not dialog and (not has_quest(e) or talks >= NPC_TALK_LIMIT) then k.done = true end
                k.wanted = not k.done and has_quest(e)
                if k.wanted and targetable(e) and reachable(p, 8) then
                    use(out, e, "Talking to " .. cfg.name, { talk = true })
                elseif cfg.approach and k.closest > 40 and reachable(p, 8) then
                    live(out, "npc_near_" .. tostring(id), nav_of(e), "Walking to " .. cfg.name, 30)
                end
            end
        end
    end
    other_quest_npcs(ctx, present, out)
    local okI, icons = pcall(core.map.get_icons, { icons = { "NPC" } })
    for _, i in ipairs(okI and type(icons) == "table" and icons or {}) do
        local id = i.entity_id
        if id and not present[id] and not st.npcs[id] then
            if core.object_manager.get_entity(id) then
                st.npcs[id] = { done = true, closest = 0, x = i.x, y = i.y, name = "NPC" }
            elseif reachable(i, 15) then
                core.log("Bot: NPC on the map at " .. i.x .. "," .. i.y .. ", having a look")
                st.npcs[id] = { wanted = true, closest = math.huge, x = i.x, y = i.y, name = "the NPC on the map" }
            end
        end
    end
    for id, k in pairs(st.npcs) do
        if not present[id] and k.wanted and not k.done and reachable(k, 8) then
            k.back_since = k.back_since or ctx.now
            if Move.dist(ctx.pos, k) <= 40 or ctx.now - k.back_since > 60000 then
                k.done = true
            else
                live(out, "npc_back_" .. tostring(id), { x = k.x, y = k.y }, "Going back to " .. k.name, 30)
            end
        end
    end
end

local function scan(ctx)
    local out = {}
    local okN, errN = pcall(quest_npcs, ctx, out)
    if not okN then ctx.log_once("quest npcs", "Bot: quest NPC scan error: " .. tostring(errN)) end
    local okM, errM = pcall(map_scripts, ctx, out)
    if not okM then ctx.log_once("map scripts", "Bot: map script error: " .. tostring(errM)) end
    if boss_kneeling() then
        local best, bd = nil, math.huge
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = BALLISTA, max_distance = 200 }) or {}) do
            local p = e:get_position()
            local d = p and Move.dist(ctx.pos, p) or math.huge
            if e:is_targetable() ~= false and d < bd then best, bd = e, d end
        end
        local p = best and best:get_position()
        if p then
            out[#out + 1] = { id = best:get_id(), x = p.x, y = p.y, kind = "interact", label = "Fire the ballista (boss is kneeling)", ballista = true }
        end
    else
        for id in pairs(st.sends) do
            if type(id) == "number" and st.ballista_ids and st.ballista_ids[id] then
                st.sends[id] = nil
                st.used[id] = nil
            end
        end
    end
    for _, e in ipairs(core.object_manager.get_entities({ max_distance = RANGE }) or {}) do
        local id = e:get_id()
        local path = tostring(e:get_path() or "")
        local p = e:get_position()
        if id and p and not st.used[id] then
            if path:find(FORCE_FIELD, 1, true) then
                local closed = field_closed(e)
                local f = st.fields[id]
                if not f then
                    st.fields[id] = { closed = closed, x = p.x, y = p.y }
                elseif closed ~= nil and f.closed ~= nil and closed ~= f.closed then
                    f.closed = closed
                    f.revisit = true
                    st.used["field" .. id] = nil
                end
            else
                for _, rule in ipairs(INTERACT) do
                    if path:find(rule.path, 1, true) and interact_ok(rule, e) then
                        out[#out + 1] = { id = id, x = p.x, y = p.y, kind = "interact", label = "Use " .. tostring(e:get_name() or rule.path) }
                        break
                    end
                end
                for _, rule in ipairs(WALK) do
                    if path:find(rule.path, 1, true) and walk_ok(rule, e) then
                        out[#out + 1] = { id = id, x = p.x, y = p.y, kind = "walk", label = "Trigger " .. tostring(e:get_name() or rule.path), near = 10, hold = true }
                        break
                    end
                end
            end
        end
    end
    local okB, bar = pcall(core.game_ui.get_boss_bar)
    local boss_fight = okB and type(bar) == "table" and bar.visible == true and #(bar.bars or {}) > 0
    for id, f in pairs(st.fields) do
        if f.revisit and not boss_fight then
            if Move.dist(ctx.pos, f) < 25 then
                f.revisit = false
            else
                local best, bd = nil, math.huge
                for a = 0, 330, 30 do
                    local r = math.rad(a)
                    local c = core.nav.find_walkable_cell(f.x + math.cos(r) * 20, f.y + math.sin(r) * 20, 6, { reachable = true })
                    if c then
                        local d = Move.dist(ctx.pos, c)
                        if d < bd then best, bd = c, d end
                    end
                end
                if best then out[#out + 1] = { id = "field" .. id, x = best.x, y = best.y, kind = "walk", label = "Check the boss arena", field = id } end
            end
        end
    end
    return out
end

function M.propose(ctx, out)
    if ctx.now - st.at >= SCAN_MS then
        st.at = ctx.now
        local ok, list = pcall(scan, ctx)
        st.list = ok and list or {}
        st.list_has_ballista = nil
        for _, t in ipairs(st.list) do
            if t.ballista then st.list_has_ballista = true end
        end
        if not ok then ctx.log_once("scan specials", "Bot: specials scan failed: " .. tostring(list)) end
    end
    if ctx.now - st.at >= 150 and st.list_has_ballista ~= nil then
        st.at = -math.huge
    end
    if st.talk and ctx.now - st.talk.at < 60000 then
        local okD, d = pcall(core.npc.get_dialog)
        if okD and type(d) == "table" or core.game_ui.is_open("reward") == true then
            out[#out + 1] = {
                key = "special:dialog", kind = "dialog", label = "Finishing the conversation",
                cell = { x = ctx.pos.x, y = ctx.pos.y }, data = { id = "dialog", kind = "dialog", choice = st.talk.choice },
                score = 50000, interrupt = true, repeatable = true,
            }
        end
    end
    for _, t in ipairs(st.list) do
        if t.ballista then
            st.ballista_ids = st.ballista_ids or {}
            st.ballista_ids[t.id] = true
        end
        if t.seal or not st.used[t.id] then
            out[#out + 1] = {
                key = "special:" .. tostring(t.id), kind = t.kind, label = t.label, entity_id = type(t.id) == "number" and t.id or nil,
                cell = { x = t.x, y = t.y }, data = t,
                score = (t.ballista and 1000000) or (t.urgent and 50000) or (t.fallback and 1) or 150 * ctx.priority("specials") * (t.mult or 1),
                interrupt = t.ballista or t.urgent or nil,
                repeatable = t.kind == "interact" or t.live or t.recheck or nil,
            }
        end
    end
end

local function listed(id)
    for _, x in ipairs(st.list) do
        if x.id == id then return x end
    end
    return nil
end

local function dialog_step(ctx, choice)
    if core.game_ui.is_open("reward") == true then
        if st.reward_left then
            if ctx.act.every("specials_reward_close", 800, ctx.now) then
                local okI, whyI = core.input.press_action("close_panels")
                ctx.log_once("reward close " .. tostring(whyI), "Bot: closing the reward window with the close key -> " .. tostring(okI) .. " " .. tostring(whyI))
            end
            return true
        end
        if ctx.act.every("specials_reward", 1500, ctx.now) then
            local ids = {}
            local okC, choices = pcall(core.quests.get_reward_choices)
            for _, ch in ipairs(okC and type(choices) == "table" and choices or {}) do ids[#ids + 1] = tostring(ch.id) end
            local key = table.concat(ids, ",")
            st.reward_tries = st.reward_key == key and (st.reward_tries or 0) + 1 or 1
            st.reward_key = key
            if st.reward_tries > 3 then
                st.reward_left = true
                local okW, win = pcall(core.quests.get_reward_window)
                local offer = okW and type(win) == "table" and win.offer
                if offer then
                    local left = core.storage.get("left_rewards")
                    left = type(left) == "table" and left or {}
                    left[offer] = true
                    core.storage.set("left_rewards", left)
                end
                st.talk = nil
                core.log("Bot: this quest reward needs a choice, left for you: " .. key)
                return true
            end
            local okR, res, why = pcall(core.quests.take_all_rewards)
            core.log("Bot: taking the quest rewards -> " .. (okR and res and "ok" or tostring(okR and why or res)))
        end
        return true
    end
    local okD, d = pcall(core.npc.get_dialog)
    if not okD or type(d) ~= "table" then return false end
    if choice then
        local wanted = type(choice) == "table" and choice or { choice }
        for _, c in ipairs(d.choices or {}) do
            local text = tostring(c.text or ""):lower()
            for _, w in ipairs(wanted) do
                if w ~= "" and c.enabled ~= false and text:find(tostring(w):lower(), 1, true) then
                    if ctx.act.every("specials_talk", 600, ctx.now) then pcall(core.npc.pick, c.index) end
                    return true
                end
            end
        end
    end
    for _, c in ipairs(d.choices or {}) do
        if c.enabled ~= false and (c.menu == "speech" or tostring(c.text) == "Continue") then
            if ctx.act.every("specials_talk", 600, ctx.now) then pcall(core.npc.pick, c.index) end
            return true
        end
    end
    ctx.act.close_panels(ctx.now)
    return true
end

function M.run(task, ctx)
    local t = task.data
    if t.kind == "dialog" then
        if dialog_step(ctx, t.choice) then return "running", "talking" end
        return "done", "conversation finished"
    end
    if t.roll then
        local x = listed(t.id)
        if x then Move.roll(ctx, { x = x.x, y = x.y }, nil, true) end
        return "done", "rolled"
    end
    if t.live then
        local x = listed(t.id)
        if not x then return "done", "no longer needed" end
        task.cell = { x = x.x, y = x.y }
        local res, why = Move.to(ctx, task.cell, task.key, { near = t.near or 6, urgent = t.urgent })
        if res == "fail" then return "fail", why end
        if x.at_target and Move.dist(ctx.pos, task.cell) <= (t.near or 6) + 4 then x.at_target(ctx) end
        return "running", t.label
    end
    if t.kind == "walk" then
        local res, why = Move.to(ctx, task.cell, task.key, { near = t.near or 6 })
        if res == "arrived" then
            if t.field and st.fields[t.field] then st.fields[t.field].revisit = false end
            if t.hold then
                st.hold_since = st.hold_since or {}
                local now = core.get_update_time()
                st.hold_since[t.id] = st.hold_since[t.id] or now
                if now - st.hold_since[t.id] < 60000 then return "done", "reached, waiting for it to open" end
            end
            st.used[t.id] = true
            return "done", "reached"
        end
        if res == "fail" then
            st.used[t.id] = true
            return "fail", why
        end
        return "running", "walking to the trigger"
    end
    if t.platform_lever and st.gateway_pending and st.gateway_pending.task.id==t.id then
        local p=st.gateway_pending
        local lever=core.object_manager.get_entity(t.id)
        local lift=gateway_lift()
        local count=lift and tonumber(state_of(lift,"levers"))
        local advanced=type(count)=="number" and type(p.count)=="number" and count>p.count
        if lever and lever:is_targetable()==false then p.quiet=p.quiet or ctx.now else p.quiet=nil end
        if advanced or (count==nil and p.quiet and ctx.now-p.quiet>=1400 and ctx.now-p.at>=1800) then
            core.log("Bot: Gateway platform lever confirmed pulled "..tostring(t.id))
            st.gateway_pending=nil; st.used[t.id]=true; st.at=-math.huge
            ctx.bot.hold_combat_until=nil
            M.gateway_locked(ctx)
            return "done","lever confirmed pulled"
        end
        if ctx.now-p.at<2500 then
            Move.stop_moving()
            if ctx.pilot.interrupt_channel then ctx.pilot.interrupt_channel("confirming Gateway lever") end
            ctx.bot.encounter_pause(ctx.now,500)
            return "running","waiting for actual lever activation"
        end
        st.gateway_pending=nil; st.at=-math.huge
        ctx.bot.hold_combat_until=nil
        if not lever or lever:is_targetable()~=true then return "defer","lever activation not confirmed; revisit" end
        core.log("Bot: Gateway platform lever not confirmed, retrying "..tostring(t.id))
    end
    if t.recheck and not listed(t.id) then
        if t.talk and dialog_step(ctx, t.choice) then return "running", "closing the dialog" end
        return "done", "no longer needed"
    end
    if t.talk and dialog_step(ctx, t.choice) then return "running", "talking" end
    if t.ballista and not boss_kneeling() then return "done", "the boss stood up" end
    local e = core.object_manager.get_entity(t.id)
    if not e or e:is_targetable() ~= true then
        local sent = (st.sends[t.id] or 0) > 0
        if sent and not (t.talk and e and has_quest(e)) then
            if not t.seal then st.used[t.id] = true end
            return "done", "used"
        end
        if not e or not listed(t.id) then return "done", "not usable yet" end
        st.wait_usable = st.wait_usable or {}
        local resW, whyW = Move.to(ctx, task.cell, task.key, { near = 12, urgent = t.urgent })
        if resW == "fail" then return "fail", whyW end
        if resW == "arrived" then
            st.wait_usable[t.id] = st.wait_usable[t.id] or ctx.now
            if ctx.now - st.wait_usable[t.id] > 20000 then
                st.used[t.id] = true
                core.log("Bot: " .. t.label .. ": never became usable, giving up")
                return "done", "never became usable"
            end
        end
        return "running", "waiting until it can be used"
    end
    if st.wait_usable then st.wait_usable[t.id] = nil end
    if t.stand and Move.dist(ctx.pos, t.stand) > 6 then
        local resS, whyS = Move.to(ctx, t.stand, task.key, { near = 4, urgent = t.urgent })
        if resS == "fail" then return "fail", whyS end
        if resS ~= "arrived" then return "running", "moving" end
    end
    local before_count
    if t.platform_lever then
        local lift=gateway_lift()
        before_count=lift and tonumber(state_of(lift,"levers"))
        if Move.dist(ctx.pos,task.cell)<=20 and ctx.pilot.interrupt_channel and ctx.pilot.interrupt_channel("pulling Gateway lever") then
            return "running","releasing Cyclone for lever"
        end
    end
    local res, why = ctx.act.interact(ctx, e, task.key, { force = true, retry_ms = 900, range = t.stand and 40 or nil, quick_chest = t.gateway_lever or nil })
    if res == "fail" then
        if not t.gateway_lever then st.used[t.id] = true end
        return "fail", why
    end
    if res == "sent" then
        if t.talk then st.talk = { at = ctx.now, choice = t.choice } end
        st.sends[t.id] = (st.sends[t.id] or 0) + 1
        if t.platform_lever then
            st.gateway_pending={task=t,at=ctx.now,count=before_count}
            ctx.bot.hold_combat_until=ctx.now+2600
            st.at=-math.huge
            Move.stop_moving()
            ctx.bot.encounter_pause(ctx.now,500)
            if st.sends[t.id]>=SEND_LIMIT then
                st.sends[t.id]=0
                core.log("Bot: Gateway lever still unconfirmed; retaining retryable task")
            end
            return "running","confirming lever activation"
        end
        if st.sends[t.id] >= SEND_LIMIT and not t.seal then
            st.used[t.id] = true
            return "done", "no reaction"
        end
    end
    return "running", res
end

return M
