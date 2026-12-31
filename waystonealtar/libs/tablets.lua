local checker = require("regex").checker()

local MAX_MODS = 4
local SIDE = 2
local RANK = { normal = 1, magic = 2, rare = 3 }
local FOLDER = "Metadata/Items/TowerAugment/"

local Recipe = {
    class = "TowerAugmentation", one = "tablet", many = "tablets", group_key = "types", group_title = "Types", group_columns = 4, side = SIDE,
    limits = { "exalt", "chaos" }, regex_hint = '"rity$" "^monsters h"', banned_title = "Never these mods", counts_wishes = true, careful = true, sorts = true,
    closed_text = "Your tablets stay in the stash. The orbs come to them.",
}

Recipe.BONUSES = {}

Recipe.TYPES = {
    { key = "breach", label = "Breach", base = FOLDER .. "BreachAugment" },
    { key = "delirium", label = "Delirium", base = FOLDER .. "DeliriumAugment" },
    { key = "ritual", label = "Ritual", base = FOLDER .. "RitualAugment" },
    { key = "expedition", label = "Expedition", base = FOLDER .. "ExpeditionAugment" },
    { key = "abyss", label = "Abyss", base = FOLDER .. "AbyssAugment" },
    { key = "incursion", label = "Temple", base = FOLDER .. "IncursionAugment" },
    { key = "map_boss", label = "Overseer", base = FOLDER .. "MapBossAugment" },
    { key = "generic", label = "Irradiated", base = FOLDER .. "GenericAugment" },
}

Recipe.GOALS = {
    { key = "magic", title = "Quick and cheap", text = "Magic with 2 mods", mods = 2, orbs = { "transmute", "aug" } },
    { key = "juice", title = "Full juice", text = "Rare with all 4 mods", mods = 4, orbs = { "alch" } },
}

Recipe.MODS = {
    { "TowerMonsterEffectiveness", "Monster effectiveness", suffix = false, family = "MapMonsterEffectiveness", range = "10 to 15 %" },
    { "TowerDroppedItemRarityIncrease", "Item rarity", suffix = false, family = "MapDroppedItemRarityIncrease", range = "8 to 12 %", line = "%d%% increased rarity of items found in this area" },
    { "TowerPackSizeIncrease", "Pack size", suffix = false, family = "MapPackSizeIncrease", range = "5 to 7 %" },
    { "TowerMagicPackIncrease", "Magic packs", suffix = false, family = "MapMagicPackIncrease", range = "30 to 40 %" },
    { "TowerRarePackIncrease", "Rare packs", suffix = false, family = "MapRarePackIncrease", range = "25 to 35 %" },
    { "TowerMonsterRarityIncrease", "Monster rarity", suffix = false, family = "MapMonsterRarityIncrease", range = "15 to 20 %" },
    { "TowerDroppedGoldIncrease", "Gold piles", suffix = false, family = "MapDroppedGoldIncrease", range = "25 to 35 %" },
    { "TowerExperienceGainIncrease", "Experience", suffix = false, family = "MapExperienceGainIncrease", range = "12 to 18 %" },
    { "TowerRareChestCount", "Rare chests", suffix = false, family = "MapAdditionalChests", range = "2 to 3" },
    { "TowerMapDroppedMapsIncrease", "Waystone drops", suffix = true, family = "MapDroppedMapsIncrease", range = "30 to 40 %" },
    { "TowerAdditionalShrineChance", "Shrine chance", suffix = true, family = "MapAdditionalShrine", range = "70 to 100 %" },
    { "TowerAdditionalShrine", "Extra shrine", suffix = true, family = "MapAdditionalShrine", range = "1" },
    { "TowerAdditionalStrongboxChance", "Strongbox chance", suffix = true, family = "MapAdditionalStrongbox", range = "70 to 100 %" },
    { "TowerAdditionalStrongbox", "Extra strongbox", suffix = true, family = "MapAdditionalStrongbox", range = "1" },
    { "TowerAdditionalEssenceChance", "Essence chance", suffix = true, family = "MapAdditionalEssence", range = "70 to 100 %" },
    { "TowerAdditionalEssence", "Extra essence", suffix = false, family = "MapAdditionalEssence", range = "1" },
    { "TowerAdditionalSpiritChance", "Azmeri Spirit chance", suffix = true, family = "MapAdditionalSpirit", range = "70 to 100 %" },
    { "TowerAdditionalAzmeriWisp", "Extra Azmeri Spirit", suffix = false, family = "MapAdditionalAzmeriWisp", range = "1" },
    { "TowerAdditionalExileChance", "Rogue Exile chance", suffix = true, family = "MapAdditionalExile", range = "70 to 100 %" },
    { "TowerAdditionalExile", "Extra Rogue Exile", suffix = false, family = "MapAdditionalExile", range = "1" },
    { "TowerAdditionalStoneCircle", "Extra summoning circle", suffix = false, family = "MapAdditionalStoneCircle", range = "1" },
    { "TowerStoneCircleChance", "Summoning circle chance", suffix = true, family = "MapAdditionalStoneCircle", range = "70 to 100 %" },
    { "TowerMapAdditionalModifier", "Extra map modifier", suffix = true, family = "MapAdditionalModifier", range = "1" },
    { "TowerMapAdditionalUniqueMonsterModifier", "Extra unique monster modifier", suffix = true, family = "MapAdditionalUniqueMonsterModifier", range = "1" },
    { "TowerBreachHivebloodQuantity", "Hiveblood", suffix = true, family = "BreachHivebloodQuantity", range = "30 to 60 %", type = "breach" },
    { "TowerBreachWombgiftQuantity", "Wombgifts", suffix = true, family = "BreachWombgiftQuantity", range = "30 to 60 %", type = "breach" },
    { "TowerBreachWombgiftLevelChance", "Wombgift level", suffix = true, family = "BreachWombgiftLevelChance", range = "10 to 30 %", type = "breach" },
    { "TowerBreachBossChance", "Breach boss chance", suffix = true, family = "BreachBossChance", range = "20 to 50 %", type = "breach" },
    { "TowerBreachAdditionalRares", "Extra rare monsters", suffix = true, family = "BreachAdditionalRares", range = "1 to 2", type = "breach" },
    { "TowerBreachRareMonsterPotency", "Rare monster effectiveness", suffix = true, family = "BreachRareMonsterPotency", range = "5 to 20 %", type = "breach" },
    { "TowerBreachMonsterQuantity", "Breach monsters", suffix = true, family = "BreachMonsterQuantity", range = "5 to 15 %", type = "breach" },
    { "TowerExpeditionExplosionRadius", "Explosion radius", suffix = true, family = "ExpeditionExplosionRadius", range = "5 to 10 %", type = "expedition" },
    { "TowerExpeditionLogbookIncrease", "Logbook chance", suffix = true, family = "ExpeditionLogbookIncrease", range = "15 to 25 %", type = "expedition" },
    { "TowerExpeditionRunicMonsters", "Runic monster markers", suffix = true, family = "ExpeditionRunicMonsters", range = "15 to 25 %", type = "expedition" },
    { "TowerExpeditionIncreasedVerisium", "Verisium amount", suffix = true, family = "ExpeditionIncreasedVerisium", range = "15 to 25 %", type = "expedition" },
    { "TowerExpeditionUnearthedRares", "First runic monsters rare", suffix = true, family = "ExpeditionUnearthedRares", range = "1 to 2", type = "expedition" },
    { "TowerExpeditionAdditionalSentinels", "Extra sentinels", suffix = true, family = "ExpeditionAdditionalSentinels", range = "1 to 2", type = "expedition" },
    { "TowerExpeditionIncreasedMonsterRarity", "Expedition monster rarity", suffix = true, family = "ExpeditionIncreasedMonsterRarity", range = "15 to 25 %", type = "expedition" },
    { "TowerExpeditionFrozenBosses", "Extra frozen boss", suffix = true, family = "ExpeditionFrozenBosses", range = "1", type = "expedition" },
    { "TowerExpeditionBuriedStrongboxes", "Buried strongboxes", suffix = true, family = "ExpeditionBuriedStrongboxes", range = "1 to 2", type = "expedition" },
    { "TowerExpeditionVaalRemnants", "Vaal relics", suffix = true, family = "ExpeditionVaalRemnants", range = "1 to 2", type = "expedition" },
    { "TowerExpeditionChanceForVerisiumRemnant", "Extra remnants", suffix = true, family = "ExpeditionChanceForVerisiumRemnant", range = "30 to 40 %", type = "expedition" },
    { "TowerExpeditionChanceForTwinnedElites", "Twinned elites", suffix = true, family = "ExpeditionChanceForTwinnedElites", range = "30 to 40 %", type = "expedition" },
    { "TowerExpedition2RunicModPassoverChance", "Runic modifier carry-over", suffix = true, family = "Expedition2RunicModPassoverChance", range = "25 to 35 %", type = "expedition" },
    { "TowerDeliriumMonsterSplinterIncrease", "Splinter stack size", suffix = true, family = "DeliriumMonsterSplinterIncrease", range = "15 to 30 %", type = "delirium" },
    { "TowerDeliriumFogDissipationDelayNew", "Fog lasts longer", suffix = true, family = "DeliriumFogDissipationDelay", range = "6 to 12 s", type = "delirium" },
    { "TowerDeliriumFogPersistence", "Fog fades slower", suffix = true, family = "DeliriumFogPersistence", range = "20 to 30 %", type = "delirium" },
    { "TowerDeliriumDifficultyIncrease", "Deeper delirium", suffix = true, family = "DeliriumDifficultyIncrease", range = "15 to 30 %", type = "delirium" },
    { "TowerDeliriumPackSizeIncrease", "Delirium pack size", suffix = true, family = "DeliriumPackSizeIncrease", range = "15 to 30 %", type = "delirium" },
    { "TowerDeliriumDoodadsIncrease", "Fracturing mirrors", suffix = true, family = "DeliriumDoodadsIncrease", range = "15 to 30 %", type = "delirium" },
    { "TowerDeliriumRareMonsterPause", "Rares pause the timer", suffix = true, family = "DeliriumRareMonsterPause", range = "3 to 5 s", type = "delirium" },
    { "TowerDeliriumBossChance", "Delirium boss chance", suffix = true, family = "DeliriumBossChance", range = "15 to 30 %", type = "delirium" },
    { "TowerDeliriumAdditionalShardsChance", "Special event chance", suffix = true, family = "DeliriumAdditionalShardsChance", range = "12 to 26 %", type = "delirium" },
    { "TowerRitualTributeIncrease", "More tribute", suffix = true, family = "RitualTributeIncrease", range = "18 to 30 %", type = "ritual" },
    { "TowerRitualRerollCostIncrease", "Cheaper rerolls", suffix = true, family = "RitualRerollCostIncrease", range = "20 to 30 %", type = "ritual" },
    { "TowerRitualDeferCostIncrease", "Cheaper deferring", suffix = true, family = "RitualDeferCostIncrease", range = "20 to 30 %", type = "ritual" },
    { "TowerRitualDeferSpeed", "Deferred return sooner", suffix = true, family = "RitualDeferSpeed", range = "25 to 40 %", type = "ritual" },
    { "TowerRitualAdditionalReroll", "Extra rerolls", suffix = true, family = "RitualAdditionalReroll", range = "1 to 3", type = "ritual" },
    { "TowerRitualChanceForNoCost", "Free favour chance", suffix = true, family = "RitualChanceForNoCost", range = "3 to 6 %", type = "ritual" },
    { "TowerRitualRareMonsters", "Magic ritual monsters", suffix = true, family = "RitualRareMonsters", range = "35 to 70 %", type = "ritual" },
    { "TowerRitualMagicMonsters", "Rare ritual monsters", suffix = true, family = "RitualMagicMonsters", range = "25 to 40 %", type = "ritual" },
    { "TowerRitualOmenChance", "Omen chance", suffix = true, family = "RitualOmenChance", range = "35 to 70 %", type = "ritual" },
    { "TowerMapBossAdditionalStrongbox", "Boss map strongboxes", suffix = true, family = "MapBossAdditionalStrongbox", range = "1 to 2", type = "map_boss" },
    { "TowerMapBossAdditionalShrine", "Boss map shrines", suffix = true, family = "MapBossAdditionalShrine", range = "1 to 2", type = "map_boss" },
    { "TowerMapBossAdditionalEssence", "Boss map essences", suffix = true, family = "MapBossAdditionalEssence", range = "1 to 2", type = "map_boss" },
    { "TowerMapBossAdditionalSpirit", "Boss map Azmeri Spirits", suffix = true, family = "MapBossAdditionalSpirit", range = "1 to 2", type = "map_boss" },
    { "TowerMapBossWaystoneChance", "Boss waystone drops", suffix = true, family = "MapBossWaystoneChance", range = "18 to 30 %", type = "map_boss" },
    { "TowerMapBossExperience", "Boss experience", suffix = true, family = "MapBossExperience", range = "40 to 80 %", type = "map_boss" },
    { "TowerMapBossRarity", "Boss item rarity", suffix = true, family = "MapBossRarity", range = "35 to 60 %", type = "map_boss" },
    { "TowerMapBossQuantity", "Boss item quantity", suffix = true, family = "MapBossQuantity", range = "13 to 20 %", type = "map_boss" },
    { "TowerAbyssMonsterIncrease", "Abyss monsters", suffix = true, family = "AbyssMonsterIncrease", range = "20 to 30 %", type = "abyss" },
    { "TowerAbyssRareMonsterIncrease", "Extra rare abyss monsters", suffix = true, family = "AbyssRareMonsterIncrease", range = "2 to 3", type = "abyss" },
    { "TowerAbyssEffectivenessPerChasm", "Effectiveness per pit", suffix = true, family = "AbyssEnhancedMonstersPerChasm", range = "8 to 12 %", type = "abyss" },
    { "TowerAbyssDepthsChance", "Abyssal Depths chance", suffix = true, family = "AbyssDepthsChance", range = "10 to 20 %", type = "abyss" },
    { "TowerAbyssAdditionalChance", "Extra abyss", suffix = true, family = "AbyssAdditionalChance", range = "1", type = "abyss" },
    { "TowerAbyssIncreasedRewards", "Pits give rewards more often", suffix = true, family = "AbyssIncreasedRewards", range = "50 %", type = "abyss" },
    { "TowerAbyss4AdditionalChance", "Chance of 4 extra abysses", suffix = true, family = "Abyss4AdditionalChance", range = "20 to 40 %", type = "abyss" },
    { "TowerAbyssExtraModifiers", "Abyssal modifier chance", suffix = true, family = "AbyssExtraModifiers", range = "20 to 30 %", type = "abyss" },
    { "TowerAbyssExtraTickets", "Abyss ticket chance", suffix = true, family = "AbyssExtraTickets", range = "20 to 30 %", type = "abyss" },
    { "TowerIncursionPackSize", "Vaal Beacon pack size", suffix = true, family = "IncursionPackSize", range = "10 to 30 %", type = "incursion" },
    { "TowerIncursionExtraPacks", "Extra beacon pack", suffix = true, family = "IncursionExtraPacks", range = "1", type = "incursion" },
    { "TowerIncursionExtraPacksChance", "Extra beacon pack chance", suffix = true, family = "IncursionExtraPacks", range = "30 to 60 %", type = "incursion" },
    { "TowerIncursionSecondaryEncounters", "Second encounter chance", suffix = true, family = "IncursionSecondaryEncounters", range = "25 to 50 %", type = "incursion" },
    { "TowerIncursionTokenChance", "Token chance", suffix = true, family = "IncursionTokenChance", range = "5 to 10 %", type = "incursion" },
    { "TowerIncursionBossChance", "Beacon boss chance", suffix = true, family = "IncursionBossChance", range = "10 to 25 %", type = "incursion" },
    { "TowerIncursionRareChestChance", "Rare beacon chests", suffix = true, family = "IncursionRareChestChance", range = "30 to 60 %", type = "incursion" },
}

local MOD, TYPE_OF, TYPE_LABEL = {}, {}, {}
for _, m in ipairs(Recipe.MODS) do MOD[m[1]] = m end
for _, t in ipairs(Recipe.TYPES) do
    TYPE_OF[t.base] = t.key
    TYPE_LABEL[t.key] = t.label
end

local locked = {}

function Recipe.refresh()
    local ok, regal = pcall(core.quests.is_league_flag_set, "TabletRegalUnlock")
    local ok2, alch = pcall(core.quests.is_league_flag_set, "TabletAlchemyExaltUnlock")
    locked = { regal = ok and regal == false, alch = ok2 and alch == false, exalt = ok2 and alch == false }
end

function Recipe.goal(key)
    for _, g in ipairs(Recipe.GOALS) do
        if g.key == key then return g end
    end
    return Recipe.GOALS[2]
end

function Recipe.groups()
    return Recipe.TYPES
end

local function pool_of(kind)
    local out = {}
    for _, m in ipairs(Recipe.MODS) do
        if m.type == nil or m.type == kind then out[#out + 1] = m end
    end
    return out
end

function Recipe.sections(cfg)
    local out = { { title = "On every tablet", mods = {} } }
    for _, m in ipairs(Recipe.MODS) do
        if not m.type then table.insert(out[1].mods, m) end
    end
    for _, t in ipairs(Recipe.TYPES) do
        if cfg.types[t.key] then
            local list = {}
            for _, m in ipairs(Recipe.MODS) do
                if m.type == t.key then list[#list + 1] = m end
            end
            if #list > 0 then out[#out + 1] = { title = t.label .. " only", mods = list } end
        end
    end
    return out
end

function Recipe.below(mod)
    return mod.range
end

function Recipe.parents(states)
    local out = {}
    for _, s in ipairs(states) do
        if s.layout == "breach" and not s.hidden and not s.parent and (s.count or 0) > 0 then out[#out + 1] = s end
    end
    return out
end

function Recipe.problem()
    return nil
end

function Recipe.holds(state, parents)
    return parents[state.parent] == true or parents[state.record] == true or state.layout == "grid" and not state.hidden
end

local function lines_of(row)
    local out = { tostring(row.name):lower(), "rarity: " .. tostring(row.rarity) }
    if row.unique_name then out[#out + 1] = tostring(row.unique_name):lower() end
    for _, m in ipairs(row.mods or {}) do
        local text = type(m.text) == "table" and m.text or {}
        for _, line in ipairs(text) do out[#out + 1] = line:lower() end
        local known = MOD[(tostring(m.id):gsub("%d+$", ""))]
        if #text == 0 and known and known.line and m.values and m.values[1] then out[#out + 1] = string.format(known.line, m.values[1]) end
    end
    if row.corrupted then out[#out + 1] = "corrupted" end
    if row.identified == false then out[#out + 1] = "unidentified" end
    return out
end

function Recipe.read(row, record)
    local mods, parts = {}, {}
    for _, m in ipairs(row.mods or {}) do
        if not m.implicit and not m.enchant then
            local stem = tostring(m.id):gsub("%d+$", "")
            local known = MOD[stem]
            local text = type(m.text) == "table" and table.concat(m.text, ", ") or nil
            local suffix = m.kind == "suffix"
            mods[#mods + 1] = { stem = stem, label = known and known[2] or text or tostring(m.name or m.id), text = text, suffix = suffix }
            parts[#parts + 1] = tostring(m.id) .. table.concat(m.values or {}, ",")
        end
    end
    local kind = TYPE_OF[row.id] or "other"
    local uses = row.properties and row.properties.uses_remaining
    return {
        key = record .. ":" .. row.x .. ":" .. row.y, record = record, x = row.x, y = row.y, base = row.id, row = row, name = tostring(row.name), visual_id = row.visual_id,
        group = kind, order = 0, title = (TYPE_LABEL[kind] or tostring(row.name)), rarity = row.rarity, identified = row.identified ~= false,
        corrupted = row.corrupted == true, mods = mods, lines = lines_of(row), uses = uses, readable = row.rarity ~= nil and row.mods_complete ~= false, bonus = {},
        sig = table.concat({ tostring(row.rarity), tostring(row.identified), tostring(row.corrupted), table.concat(parts, "|") }, "/"),
    }
end

function Recipe.banned(w, cfg)
    for _, m in ipairs(w.mods) do
        if cfg.banned[m.stem] then return m end
    end
    return nil
end

function Recipe.wanted(stem, cfg)
    return cfg.want_mods[stem] == true
end

local function wishes(kind, cfg)
    local out = {}
    for _, m in ipairs(pool_of(kind)) do
        if cfg.want_mods[m[1]] then out[#out + 1] = m end
    end
    return out
end

local function families(list, taken)
    local seen, n = {}, { [true] = 0, [false] = 0 }
    for _, m in ipairs(list) do
        if not taken[m.family] and not seen[m.family] then
            seen[m.family] = true
            n[m.suffix] += 1
        end
    end
    return n
end

local function progress(w, cfg, goal)
    local list = wishes(w.group, cfg)
    local got, taken, free = 0, {}, { [true] = SIDE, [false] = SIDE }
    for _, m in ipairs(w.mods) do
        if cfg.want_mods[m.stem] then got += 1 end
        if MOD[m.stem] then taken[MOD[m.stem].family] = true end
        free[m.suffix] -= 1
    end
    local side = goal.mods / 2
    local all = families(list, {})
    local need = math.min(cfg.want_count, math.min(side, all[true]) + math.min(side, all[false]))
    local left = families(list, taken)
    local reach = got + math.min(math.max(0, free[true]), left[true]) + math.min(math.max(0, free[false]), left[false])
    return got, need, reach
end

local function wish_text(got, need)
    return got .. " of " .. need .. " good mods"
end

local function mods_text(w)
    return #w.mods .. (#w.mods == 1 and " mod" or " mods")
end

local function unlocked(orb)
    if locked[orb] then return "aside", nil, "Orb not unlocked in this league" end
    return "roll", orb
end

local function miss(why)
    return "aside", nil, why, true
end

local function regex_text(hits, rx)
    return "Regex " .. hits .. " of " .. rx.wanted
end

function Recipe.regex_error(cfg)
    return checker(cfg.regex).error
end

function Recipe.matches(w, cfg)
    local rx, check = checker(cfg.regex)
    local hits, excluded = check(w)
    return not rx.error and not excluded and hits >= rx.wanted
end

function Recipe.judge(w, cfg, stock, chaos_used)
    local goal = Recipe.goal(cfg.goal)
    local rank = RANK[w.rarity]
    if not w.readable then return "wait", nil, "Not readable yet" end
    if not rank then return "aside", nil, "Unique" end
    if w.corrupted then return "aside", nil, "Corrupted" end
    if w.uses == 0 then return "aside", nil, "Used up" end
    if not w.identified then return "roll", "wisdom" end
    local rx, check = checker(cfg.regex)
    if rx.error then return "aside", nil, "The regex has an error" end
    local hits, excluded = check(w)
    local got, need, reach = progress(w, cfg, goal)
    local juice = goal.key == "juice"
    local careful = juice and cfg.careful and (need > 0 or rx.wanted > 0)
    if rank == 1 then
        if juice and not careful then return unlocked("alch") end
        return "roll", "transmute"
    end
    local bad = Recipe.banned(w, cfg) or excluded and { label = "Excluded by the regex" }
    if rank == 2 then
        if not juice then
            if bad then return miss(bad.label) end
            if #w.mods < goal.mods then return "roll", "aug" end
            if got < need then return miss(wish_text(got, need)) end
            if hits < rx.wanted then return miss(regex_text(hits, rx)) end
            return "done", nil, mods_text(w)
        end
        if careful and not bad then
            if #w.mods < 2 then return "roll", "aug" end
            if (got > 0 or hits > 0) and reach >= need and not locked.regal and (stock.regal or 0) > 0 then return "roll", "regal" end
        end
        if not bad and (locked.alch or (stock.alch or 0) == 0) and not locked.regal and (stock.regal or 0) > 0 then return "roll", "regal" end
        return unlocked("alch")
    end
    local can_chaos = cfg.chaos and (chaos_used or 0) < cfg.chaos_max
    local why = bad and bad.label
    if not why and got < need and (not juice or #w.mods >= MAX_MODS or reach < need) then why = wish_text(got, need) end
    if not why and hits < rx.wanted and (not juice or #w.mods >= MAX_MODS) then why = regex_text(hits, rx) end
    if why then
        if juice and can_chaos then return "roll", "chaos" end
        return miss(why)
    end
    if juice and #w.mods < MAX_MODS then return unlocked("exalt") end
    return "done", nil, mods_text(w)
end

function Recipe.good(w, cfg)
    return (Recipe.judge(w, cfg, {}, math.huge)) == "done"
end

function Recipe.estimate(w, cfg, stock, need)
    local status, orb = Recipe.judge(w, cfg, stock, 0)
    if status ~= "roll" then return end
    local goal = Recipe.goal(cfg.goal)
    local juice, plain = goal.key == "juice", w.rarity == "normal"
    if orb == "wisdom" then need.wisdom += 1 end
    if w.rarity == "rare" then
        if orb == "chaos" then need.chaos += 1 end
        if juice then need.exalt += math.max(0, MAX_MODS - #w.mods) end
        return
    end
    local start_magic = not juice or cfg.careful and (next(cfg.want_mods) ~= nil or checker(cfg.regex).wanted > 0)
    if start_magic then
        if plain then need.transmute += 1 end
        if #w.mods < 2 then need.aug += 1 end
    end
    if not juice then return end
    if orb == "regal" and not start_magic then
        need.regal += 1
        need.exalt += math.max(0, MAX_MODS - #w.mods - 1)
        return
    end
    need.alch += 1
    if start_magic then
        need.regal += 1
        need.exalt += 1
    end
end

local function roll(pool, count, mods, cap)
    local sides, taken, out, left = { [true] = 0, [false] = 0 }, {}, {}, table.clone(pool)
    for _, m in ipairs(mods) do
        sides[m.suffix] += 1
        taken[m.family] = true
        out[#out + 1] = m
    end
    while #out < count and #left > 0 do
        local i = math.random(#left)
        local m = left[i]
        left[i] = left[#left]
        left[#left] = nil
        if sides[m.suffix] < cap and not taken[m.family] then
            sides[m.suffix] += 1
            taken[m.family] = true
            out[#out + 1] = m
        end
    end
    return out
end

function Recipe.chance(cfg)
    if next(cfg.want_mods) == nil and next(cfg.banned) == nil then return nil end
    local goal, kinds = Recipe.goal(cfg.goal), {}
    for _, t in ipairs(Recipe.TYPES) do
        if cfg.types[t.key] and (next(cfg.want_mods) == nil or #wishes(t.key, cfg) > 0) then kinds[#kinds + 1] = t.key end
    end
    if #kinds == 0 then return nil end
    local hits, tries = 0, 3000
    local juice = goal.key == "juice"
    for n = 1, tries do
        local kind = kinds[n % #kinds + 1]
        local pool = pool_of(kind)
        local function judge(mods)
            local fake = { group = kind, mods = {} }
            for i, m in ipairs(mods) do fake.mods[i] = { stem = m[1], suffix = m.suffix } end
            local got, need, reach = progress(fake, cfg, goal)
            return got, need, reach, Recipe.banned(fake, cfg) ~= nil
        end
        local mods = nil
        if juice and cfg.careful then
            local start = roll(pool, 2, {}, 1)
            local got, _, reach, bad = judge(start)
            local _, need = judge(start)
            if got > 0 and reach >= need and not bad then mods = roll(pool, 4, start, SIDE) end
        end
        mods = mods or roll(pool, goal.mods, {}, goal.mods / 2)
        local got, need, _, bad = judge(mods)
        if got >= need and not bad then hits += 1 end
    end
    return hits / tries
end

return Recipe
