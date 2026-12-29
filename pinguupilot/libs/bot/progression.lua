local Store = require("bot.store")

local P = {}

local static_list = nil
local sel_cache = {}
local flag_ids = {}

local function statics()
    if static_list then return static_list end
    local ok, rows = pcall(core.endgame.get_static_nodes)
    if ok and type(rows) == "table" and #rows > 0 then static_list = rows end
    return static_list or {}
end

local function flag_id(name)
    if flag_ids[name] == nil then
        local ok, id = pcall(core.quests.league_flag_id, name)
        flag_ids[name] = (ok and type(id) == "number") and id or false
    end
    return flag_ids[name] or nil
end

local flag_cache = {}
local FLAG_CACHE_MS = 1000

function P.flag_set(name)
    local now = core.get_update_time()
    local c = flag_cache[name]
    if c and now - c.at < FLAG_CACHE_MS then return c.v end
    local ok, v = pcall(core.quests.is_league_flag_set, name)
    local set = ok and v == true
    flag_cache[name] = { v = set, at = now }
    return set
end

local function lqf(name)
    return function() return P.flag_set(name) end
end

local function all_lqf(...)
    local names = { ... }
    return function()
        for _, n in ipairs(names) do
            if not P.flag_set(n) then return false end
        end
        return true
    end
end

local function passive(...)
    local keys = {}
    for _, k in ipairs({ ... }) do keys[k] = true end
    return { key = "passive:" .. table.concat({ ... }, ","), test = function(r) return r.passive_key ~= nil and keys[r.passive_key] == true end }
end

local function lqf_req(name)
    return { key = "lqf:" .. name, test = function(r)
        local id = flag_id(name)
        return id ~= nil and (r.quest_flag == id or r.blocked_flag == id)
    end }
end

local function objective(id)
    return { key = "objective:" .. id, test = function(r) return r.objective == id end }
end

local function rows_of(sel)
    local c = sel_cache[sel.key]
    if c then return c end
    local list = statics()
    if #list == 0 then return { rows = {}, by_row = {}, by_xy = {} } end
    c = { rows = {}, by_row = {}, by_xy = {} }
    for _, r in ipairs(list) do
        if sel.test(r) then
            c.rows[#c.rows + 1] = r
            if r.atlas_row then c.by_row[r.atlas_row] = true end
            if r.x and r.y then c.by_xy[r.x .. "," .. r.y] = true end
        end
    end
    sel_cache[sel.key] = c
    return c
end

local function on_static(sel, n)
    local c = rows_of(sel)
    if n.atlas_row and c.by_row[n.atlas_row] then return true end
    return n.x ~= nil and c.by_xy[n.x .. "," .. n.y] == true
end

local static_by_row = nil

function P.static_row(n)
    if not n.atlas_row then return nil end
    if not static_by_row then
        local list = statics()
        if #list == 0 then return nil end
        static_by_row = {}
        for _, r in ipairs(list) do
            if r.atlas_row then static_by_row[r.atlas_row] = r end
        end
    end
    return static_by_row[n.atlas_row]
end

local function by_predicate(pred)
    return function(_, nodes, dist)
        local best, bc, matched = nil, math.huge, false
        for _, n in ipairs(nodes) do
            if pred(n) then
                matched = true
                local c = dist[n.id]
                if c ~= nil and c < bc then best, bc = n, c end
            end
        end
        return best, not matched
    end
end

local function next_static(sel) return by_predicate(function(n) return on_static(sel, n) end) end
local function next_id(id) return by_predicate(function(n) return n.area == id end) end
local function next_lqf_req(name)
    return by_predicate(function(n)
        local r = P.static_row(n)
        local id = flag_id(name)
        return r ~= nil and id ~= nil and (r.quest_flag == id or r.blocked_flag == id)
    end)
end
local function next_stat(key)
    return by_predicate(function(n)
        local v = n.stats and n.stats[key]
        return v ~= nil and v > 0
    end)
end
local function next_content(key)
    local k = key:lower()
    return by_predicate(function(n)
        for _, c in ipairs(n.content or {}) do
            if tostring(c):lower() == k then return true end
        end
        return false
    end)
end

local function dest_static(sel) return function(_, n) return on_static(sel, n) end end
local function dest_id(id) return function(_, n) return n.area == id end end

local function module_on(id, name)
    return function()
        local mc = Store.module(id)
        if mc.enabled == false then return "Module " .. name .. " is disabled" end
        return nil
    end
end

local function setting_on(id, key, text)
    return function()
        local mc = Store.module(id)
        if mc[key] ~= true then return text end
        return nil
    end
end

local function state(t)
    t.default_on = t.default_on ~= false
    t.checks = t.checks or {}
    t.next = t.next or function() return nil, false end
    t.dest = t.dest or function() return false end
    return t
end

local function group(name, states)
    return { name = name, states = states }
end

local function hub(sel, extra)
    local t = { next = next_static(sel), dest = dest_static(sel), load = sel }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

local function st(name, done, body)
    body = body or {}
    body.name = name
    body.done = done
    return state(body)
end

local ABYSS_HUB = passive("AtlasLeagueAbyssHub")
local HILDA_CAMP = passive("AtlasHildaCampsite")
local BREACH_HUB = passive("AtlasLeagueBreachHub")
local DELIRIUM_HUB = passive("AtlasLeagueDeliriumHub")
local RITUAL_HUB = passive("AtlasLeagueRitualHub")
local KINGSMARCH = passive("AtlasKingsmarch")

local function merge(a, b)
    for k, v in pairs(b) do a[k] = v end
    return a
end

local derelict = passive("AtlasQuestMansion_")

local mansion_line = nil

local function mansion_log(n, nodes, dist)
    local function text(w)
        local f = {}
        for k, v in pairs(w.state or {}) do if v == true then f[#f + 1] = k end end
        table.sort(f)
        return tostring(w.area_name or w.area) .. " " .. w.x .. "," .. w.y .. " (" .. table.concat(f, ",") .. ") dist " .. tostring(dist and dist[w.id])
    end
    local parts = { "Bot: mansion " .. text(n) .. " unlock_met " .. tostring(n.state and n.state.unlock_met) }
    for _, w in ipairs(nodes) do
        if w.id ~= n.id and w.state and w.state.wisps then parts[#parts + 1] = text(w) end
    end
    local line = table.concat(parts, " | ")
    if line ~= mansion_line then
        mansion_line = line
        core.log(line)
    end
end

local function mansion_next(_, nodes, dist)
    local rows = rows_of(derelict).rows
    local loc = rows[1]
    if not loc or not loc.x then return nil, true end
    for _, n in ipairs(nodes) do
        if n.x == loc.x and n.y == loc.y then
            if n.state and n.state.traversable then return n, false end
            mansion_log(n, nodes, dist)
            local wisps, wd = nil, math.huge
            for _, w in ipairs(nodes) do
                if w.state and w.state.wisps and w.id ~= n.id and not w.state.completed and (not dist or dist[w.id]) then
                    local d = math.sqrt((w.x - loc.x) ^ 2 + (w.y - loc.y) ^ 2)
                    if d < wd and d < 20 then wisps, wd = w, d end
                end
            end
            return wisps, wisps == nil
        end
    end
    return nil, true
end

local inner_delirium = lqf_req("DeliriumStrangeMirrorShattered")

local function simulacrum_next(_, nodes, dist)
    for _, n in ipairs(nodes) do
        if n.area == "Delirium_Act1Town_Quest" then return n, false end
    end
    local best, bc = nil, math.huge
    for _, n in ipairs(nodes) do
        if on_static(inner_delirium, n) and dist[n.id] and dist[n.id] < bc then best, bc = n, dist[n.id] end
    end
    return best, best == nil
end

P.GROUPS = {
    group("Legacy of the Precursors", {
        st("Travel to the Precursor Tower", lqf("EndgamePrecursorBeaconActivated"), { next = next_id("MapUniqueInitialTower"), dest = dest_id("MapUniqueInitialTower") }),
        st("Explore the Ancient Gateway", lqf("EndgameReactorPoweredEast"), { next = next_id("MapUniqueReactor_02"), dest = dest_id("MapUniqueReactor_02") }),
        st("Explore the Burning Monolith", lqf("EndgamePinnacleTowerAreaVisited"), { next = next_id("MapUberBoss_Monolith"), dest = dest_id("MapUberBoss_Monolith") }),
        st("Explore the Western Gateway", lqf("EndgameReactorPoweredSouth"), { next = next_id("MapUniqueReactor_01"), dest = dest_id("MapUniqueReactor_01") }),
        st("Explore the Eastern Gateway", lqf("EndgameReactorPoweredNorth"), { next = next_id("MapUniqueReactor_03"), dest = dest_id("MapUniqueReactor_03") }),
        st("Defeat Count Geonor", lqf("BaronPinnacleBossDefeated"), { next = next_id("MapUberBoss_IronCitadel_Quest"), dest = dest_id("MapUberBoss_IronCitadel_Quest") }),
        st("Defeat Doryani", lqf("DoryaniPinnacleBossDefeated"), { next = next_id("MapUberBoss_StoneCitadel_Quest"), dest = dest_id("MapUberBoss_StoneCitadel_Quest") }),
        st("Defeat the Arbiter of Ash", lqf("FinalPinnacleBossKilled"), { next = next_id("MapUberBoss_Monolith"), dest = dest_id("MapUberBoss_Monolith") }),
        st("Defeat Phyx, Sentinel of the Spark", lqf("MotherSoulPieceGuardianMaleKilled"), { next = next_id("MapMothersoul_Male_Quest"), dest = dest_id("MapMothersoul_Male_Quest") }),
        st("Defeat Phya, Sentinel of the Cradle", lqf("MotherSoulPieceGuardianFemaleKilled"), { next = next_id("MapMothersoul_Female_Quest"), dest = dest_id("MapMothersoul_Female_Quest") }),
        st("Defeat the Arbiter of Divinity", lqf("EndgameArbiterOfDivinityKilled"), { next = next_id("MapUberBoss_Divinity"), dest = dest_id("MapUberBoss_Divinity") }),
    }),
    group("Abyssal Power", {
        st("Speak to the Lurking Creature (North)", lqf("AbyssLurkingEndgameNorthCrackSeen"), { next = next_static(ABYSS_HUB), dest = dest_static(ABYSS_HUB), load = ABYSS_HUB }),
        st("Close the Northern Abyssal Wounds", lqf("EndgameAbyssDarkDomainBossDefeated"), {
            next = next_static(lqf_req("AbyssLurkingEndgameNorthCrackSeen")), load = lqf_req("AbyssLurkingEndgameNorthCrackSeen"),
            checks = { module_on("abyss", "Abyss"), setting_on("abyss", "enter_dark_domain", "Abyss: Enter the Dark Domain is off") },
        }),
        st("Speak to the Lurking Creature (South)", lqf("AbyssLurkingEndgameSouthCrackSeen"), { next = next_static(ABYSS_HUB), dest = dest_static(ABYSS_HUB), load = ABYSS_HUB, checks = { module_on("abyss", "Abyss") } }),
        st("Close the Southern Abyssal Wounds", lqf("EndgameAbyssOverrunMapComplete"), {
            next = next_static(lqf_req("AbyssLurkingEndgameSouthCrackSeen")), load = lqf_req("AbyssLurkingEndgameSouthCrackSeen"), checks = { module_on("abyss", "Abyss") },
        }),
        st("Speak to the Lurking Creature (East)", lqf("AbyssLurkingEndgameEastCrackSeen"), { next = next_static(ABYSS_HUB), dest = dest_static(ABYSS_HUB), load = ABYSS_HUB }),
        st("Close the Eastern Abyssal Wounds", lqf("EndgameAbyssLightlessVoidBossDefeated"), {
            next = next_static(lqf_req("AbyssLurkingEndgameEastCrackSeen")), load = lqf_req("AbyssLurkingEndgameEastCrackSeen"),
            checks = { module_on("abyss", "Abyss"), setting_on("abyss", "enter_lightless_void", "Abyss: Enter the Lightless Void is off") },
        }),
        st("Defeat the Vessel of Kulemak", lqf("AbyssPinnacleBossKilled"), merge(hub(ABYSS_HUB), { disabled = true })),
    }),
    group("Keepers of the Flame", {
        st("Stabilise Breaches", lqf("EndgameBreachBreachesStabilised"), { next = next_static(objective("Breach")), load = objective("Breach"), checks = { module_on("breach", "Breach") } }),
        st("Use the Breachstone", lqf("EndgameQuestBreachCityRevealed"), { disabled = true, reason = "Handled by the Map Device quest region action; wait for Breach City reveal" }),
        st("Explore the Hive Fortress", lqf("EndgameBreachHiveFortressEncounterCompleted"), hub(passive("AtlasLeagueBreachSkyhive1", "AtlasLeagueBreachSkyhive2"), { checks = { module_on("breach", "Breach") } })),
        st("Defeat Esh and Tul", lqf("EndgameBreachEshAndTulKilled"), hub(passive("AtlasLeagueBreachCentralNode"), { checks = { module_on("breach", "Breach") } })),
        st("Defeat Xesht", lqf("BreachBossKilledQuest"), { disabled = true, reason = "Requires the Breach pinnacle encounter, not the Monastery hub" }),
    }),
    group("Strange Reflection", {
        st("Defeat Delirious Map Bosses", lqf("DeliriumMapBossesDefeated5"), { next = next_static(objective("Delirium")), load = objective("Delirium"), checks = { module_on("delirium", "Delirium") } }),
        st("Unlock Decanter of Madness", lqf("DeliriumHubCraftingBenchUnlocked"), hub(DELIRIUM_HUB)),
        st("Investigate the Grand Mirror", lqf("DeliriumStrangeMirrorShattered"), hub(passive("AtlasLeagueDeliriumGigaMirror"), { checks = { module_on("delirium", "Delirium") } })),
        st("Reach the Simulacrum of Delusion", lqf("SimulacrumDeliriumCompleted"), { next = simulacrum_next, load = inner_delirium, dest = dest_id("Delirium_Act1Town_Quest") }),
        st("Defeat the Raven Trickster", lqf("EndgameDeliriumPinnacleBossDefeated"), hub(DELIRIUM_HUB)),
    }),
    group("Legacy of the Maji", {
        st("Complete Rituals and offer Tribute to the King", lqf("RitualQuestAudienceDropped"), {
            next = next_static(objective("Ritual")), load = objective("Ritual"),
            checks = { module_on("ritual", "Ritual"), setting_on("ritual", "king", "Ritual: King's Offering is off") },
        }),
        st("Reveal the Crux of Nothingness", lqf("EndgameQuestForestKingRevealed"), { disabled = true }),
        st("Defeat the King in the Mists", lqf("RitualQuestAudienceWithTheKingBossDefeated"), merge(hub(passive("AtlasLeagueRitualEndgameMapKing")), { disabled = true })),
        st("Activate the Rite of the Nameless", lqf("EndgameRitualMemoryLineMapsChosen"), merge(hub(RITUAL_HUB), { disabled = true })),
        st("Collect the Effigy Pieces", all_lqf("RitualPinnacleEffigyPiece1Dropped", "RitualPinnacleEffigyPiece2Dropped", "RitualPinnacleEffigyPiece3Dropped", "RitualPinnacleEffigyPiece4Dropped", "RitualPinnacleEffigyPiece5Dropped"), { next = next_stat("map_is_rite_of_the_nameless") }),
        st("Defeat the Bodach", lqf("RitualEndgamePinnacleBossDefeated"), merge(hub(RITUAL_HUB), { disabled = true })),
    }),
    group("The Grand Expedition", {
        st("Travel to the Ruins of Kingsmarch", lqf("EndgameExpeditionHubVisited"), merge(hub(KINGSMARCH), { disabled = true, reason = "Outposts like Kingsmarch are always skipped" })),
        st("Use Makoru's Logbook", lqf("ExpeditionQuestLogbook1Used"), merge(hub(KINGSMARCH), { disabled = true })),
        st("Defeat Medved", lqf("ExpeditionMedvedDefeated"), { next = next_id("ExpeditionSubArea_MedvedBoss"), dest = dest_id("ExpeditionSubArea_MedvedBoss"), disabled = true }),
        st("Use Vorana's Logbook", lqf("ExpeditionQuestLogbook2Used"), merge(hub(KINGSMARCH), { disabled = true })),
        st("Defeat Vorana", lqf("ExpeditionVoranaDefeated"), { next = next_id("ExpeditionSubArea_VoranaBoss"), dest = dest_id("ExpeditionSubArea_VoranaBoss"), disabled = true }),
        st("Use Uthred's Logbook", lqf("ExpeditionQuestLogbook3Used"), merge(hub(KINGSMARCH), { disabled = true })),
        st("Defeat Uthred", lqf("ExpeditionUhtredDefeated"), { next = next_id("ExpeditionSubArea_UhtredBoss"), dest = dest_id("ExpeditionSubArea_UhtredBoss"), disabled = true }),
        st("Use Olroth's Logbook", lqf("ExpeditionQuestLogbook4Used"), merge(hub(KINGSMARCH), { disabled = true })),
        st("Defeat Olroth", lqf("OlrothDefeatedLeague"), { next = next_id("ExpeditionSubArea_OlrothBoss"), dest = dest_id("ExpeditionSubArea_OlrothBoss"), disabled = true }),
        st("Defeat the Aberration", lqf("ExpeditionPinnacleBossDefeated"), merge(hub(KINGSMARCH), { disabled = true })),
    }),
    group("Hilda's Hunting", {
        st("Find Hilda", lqf("EndgameHildaHubEntered"), hub(HILDA_CAMP)),
        st("Get Hilda's first bounty", lqf("EndgameHildaFirstMissionAdded"), hub(HILDA_CAMP)),
        st("Defeat the first Great Beast", lqf("EndgameBountyBossDefeated1"), { next = next_content("HildaHuntBoss"), load = passive("AtlasHildaBackupMap1") }),
        st("Get Hilda's second bounty", lqf("EndgameHildaSecondMissionAdded"), hub(HILDA_CAMP)),
        st("Defeat the second Great Beast", lqf("EndgameBountyBossDefeated2"), { next = next_content("HildaHuntBoss"), load = passive("AtlasHildaBackupMap2") }),
        st("Get Hilda's third bounty", lqf("EndgameHildaThirdMissionAdded"), hub(HILDA_CAMP)),
        st("Defeat the third Great Beast", lqf("EndgameBountyBossDefeated3"), { next = next_content("HildaHuntBoss"), load = passive("AtlasHildaBackupMap3") }),
        st("Get Hilda's fourth bounty", lqf("EndgameHildaFourthMissionAdded"), hub(HILDA_CAMP)),
        st("Defeat the fourth Great Beast", lqf("EndgameBountyBossDefeated4"), { next = next_content("HildaHuntBoss"), load = passive("AtlasHildaBackupMap4") }),
    }),
    group("Doryani's Science", {
        st("Defeat the source of the Corruption (1)", lqf("EndgameSanctifiedBossesDefeated1"), { next = by_predicate(function(n) return n.state and n.state.nexus end) }),
        st("Defeat the source of the Corruption (2)", lqf("EndgameSanctifiedBossesDefeated2"), { next = by_predicate(function(n) return n.state and n.state.nexus end) }),
        st("Defeat the source of the Corruption (3)", lqf("EndgameSanctifiedBossesDefeated3"), { next = by_predicate(function(n) return n.state and n.state.nexus end) }),
        st("Defeat the Immured Fury", lqf("EndgameSanctifiedBossesDefeated4"), { next = next_content("ImmuredFuryQuest") }),
    }),
    group("Jado's Spycraft", {
        st("Complete the Jade Isles", lqf("JadeIslesBossDefeated"), hub(passive("AtlasQuestMaelstrom_"))),
        st("Complete the Sealed Vault", lqf("SealedVaultBossDefeated"), hub(passive("AtlasQuestVaalVault_"))),
        st("Complete the Sacred Reservoir", lqf("SacredReservoirBossDefeated"), hub(passive("AtlasQuestSandstorm"))),
        st("Complete the Derelict Mansion", lqf("DerelictMansionBossDefeated"), { next = mansion_next, dest = dest_static(derelict), load = derelict }),
    }),
}

function P.settings(mc)
    mc.progression = mc.progression or {}
    local p = mc.progression
    p.groups = p.groups or {}
    p.states = p.states or {}
    for _, g in ipairs(P.GROUPS) do
        if p.groups[g.name] == nil then p.groups[g.name] = true end
        p.states[g.name] = p.states[g.name] or {}
        for _, s in ipairs(g.states) do
            if p.states[g.name][s.name] == nil then p.states[g.name][s.name] = s.default_on end
        end
    end
    return p
end

function P.errors(s)
    local out = {}
    for _, check in ipairs(s.checks) do
        local m = check(s)
        if m then out[#out + 1] = m end
    end
    return #out > 0 and out or nil
end

function P.enabled(p, g, s)
    return p.groups[g.name] == true and (p.states[g.name] or {})[s.name] == true
end

function P.runnable(p, g, s)
    return P.enabled(p, g, s) and not s.disabled and not s.done() and P.errors(s) == nil
end

function P.current(g)
    for _, s in ipairs(g.states) do
        if not s.done() then return s end
    end
    return nil
end

function P.next_state(p, g)
    if p.groups[g.name] ~= true then return nil end
    local s = P.current(g)
    if s and P.runnable(p, g, s) then return s end
    return nil
end

function P.load_rows(sel)
    return rows_of(sel).rows
end

function P.statics()
    return statics()
end

function P.flag_id(name)
    return flag_id(name)
end

function P.reset()
    static_list = nil
    sel_cache = {}
    flag_ids = {}
    flag_cache = {}
    static_by_row = nil
end

return P
