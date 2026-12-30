local QUEST = "Metadata/Items/QuestItems/Gallows/Act6/"
local NPC = "Metadata/NPC/Four_Act6/"
local OBJ = "Metadata/Terrain/Gallows/Act6/"
local MON = "Metadata/Monsters/"
local SUMMON = "Metadata/MiscellaneousObjects/SummonAllyBase"
local REFUGE = "G_Endgame_Town"
local BOOKS = { QUEST .. "OrianaSkillBook", QUEST .. "BeastKilledSkillBook" }

local MAIN = "A6Beast"

local A = { act = 6, finish = "The campaign is finished", start = "G6_Town", town = "G6_town", town_flag = "Visited-G6_Town" }

A.links = {
    G6_town = { "G6_1" },
    G6_1 = { "G6_town", "G6_2", "G6_3", "G6_4", "G6_5" },
    G6_2 = { "G6_1" },
    G6_3 = { "G6_1" },
    G6_4 = { "G6_1" },
    G6_5 = { "G6_1", "G6_6_1" },
    G6_6_1 = { "G6_5", "G6_6_2" },
    G6_6_2 = { "G6_6_1", REFUGE },
    [REFUGE] = { "G6_6_2" },
}

A.options = {
    { id = "kaladi", label = "Kaladi's gift", reward = "A unique item: one for your guide, else the most valuable" },
    { id = "ivory", label = "Ivory Allegiance", reward = "Rare monsters in Asala's Dream" },
    { id = "watcher", label = "Doryani's Watcher", reward = "Rare monster in Doryani's Dream" },
    { id = "akoya", label = "Shell of Akoya", reward = "Rare monster in Tavakai's Dream" },
}

A.on_way = {
    ["G6_6_1>G6_6_2"] = { { "click", OBJ .. "6_6_1/Objects/NexusDoor" } },
}

A.ways = {
    ["G6_1>G6_2"] = { { "room", "6_1/Objects/AsalasDreamEntranceQuestFlag" } },
    ["G6_1>G6_3"] = { { "room", "6_1/Objects/RedRealmsEntranceQuestFlag" } },
    ["G6_1>G6_4"] = { { "room", "6_1/Objects/TavakaisDreamEntranceQuestFlag" } },
    ["G6_1>G6_5"] = { { "room", "6_1/Objects/OrianasDreamDoor" }, { "room", "6_1/Objects/OrianaDreamBlockageMinimapIcon" } },
    ["G6_6_1>G6_6_2"] = { { "room", "6_6_1/Objects/NexusOfNightmareEntranceQuestFlag" }, { "room", "6_6_1/Objects/NexusDoor" } },
}

local function room(area, object)
    return { "room", area .. "/Objects/" .. object }
end

local function boss(ao, area, icon)
    return { "fight", MON .. ao }, { "icon", icon }, room(area, "BossRoomMinimapIcon")
end

local ORIANA = room("6_5", "GardenInverseFade")
local HOLES = { { x = 1871, y = 2084 }, { x = 2895, y = 1547 }, { x = 6008, y = 856 }, { x = 7692, y = 1466 } }
local EDGE, SPHINX = { x = 10098, y = 1205 }, { x = 9316, y = 1388 }

local function stage(name, area, min, does, more)
    local step = { name = name, area = area, quest = MAIN, min = min, does = does }
    for k, v in pairs(more or {}) do step[k] = v end
    return step
end

local function patient(step, ms)
    local unless, does, since = step.unless, step.does, nil
    step.does = function(S)
        since = since or core.get_update_time()
        return does
    end
    step.unless = function(S)
        if unless and unless(S) then return true end
        if not since or core.get_update_time() - since < ms then return false end
        if not step.told then
            step.told = true
            core.log("Bot: story: " .. step.name .. " takes too long, going on")
        end
        return true
    end
    return step
end

local HOODED = {
    { "talk", NPC .. "HoodedMentorPathOfExileSummon", "Oriana's Dream" },
    { "talk", MON .. "NPC/HoodedMentorPathOfExileSummon", "Oriana's Dream" },
    { "talk", NPC .. "HoodedMentorOrianaSummon", "Oriana's Dream" },
    { "person", "The Hooded One" },
    { "click", SUMMON },
    { "icon", "G6_1_OrianaEntranceActive" },
    { "room", "SummonAllyBase" },
    room("6_1", "OrianaDreamBlockageMinimapIcon"),
    room("6_1", "OrianasDreamDoor"),
}

local function dreams_open(S)
    local order = S.quest(MAIN)
    return order ~= nil and order <= 27 and order >= 22
end

local steps = {
    stage("Speak to the Hooded One", "G6_town", 31, {
        { "talk", NPC .. "HoodedMentorAct6Town", "Pursuing the Beast" }, { "click", NPC .. "HoodedMentorAct6TownStart", true, wait = 4000 }, { "person", "The Hooded One" }, { "marker" }, { "stairs" },
    }),
    stage("Enter the Corrupted Expanse", "G6_1", 30, {}),
    stage("Find the sealed dream", "G6_1", 29, HOODED),
    stage("Speak to the Hooded One in the Expanse", "G6_1", 28, HOODED),
}

local function add(step) steps[#steps + 1] = step end

for _, d in ipairs({
    { who = "Asala", area = "G6_2", key = "6_2", quest = "A6Asala", ao = "Asala/AsalaDreamBoss.ao", cocoon = "AsalaDreamCocoon", rescue = "AsalaDreamRescue", extra = {
        name = "Ivory Allegiance", flag = "Act6AsalasDreamAmbushComplete", option = "ivory",
        does = { { "trial", OBJ .. "6_2/Objects/AmbushDetector" }, { "icon", "G6_2_AmbushActive" }, room("6_2", "RareAmbushMinimapIcon"), room("6_2", "AmbushDetector") },
    } },
    { who = "Doryani", area = "G6_3", key = "6_3", quest = "A6Doryani", ao = "Doryani/DoryaniDreamVersion/DoryaniDreamVersion.ao", cocoon = "DoryaniDreamCocoon", rescue = "DoryaniDreamRescue", extra = {
        name = "Doryani's Watcher", flag = "Act6DoryanisDreamRareDead", option = "watcher",
        does = { { "icon", "G6_3_DoryaniWatcherActive" }, room("6_3", "DoryaniCompass") },
    } },
    { who = "Tavakai", area = "G6_4", key = "6_4", quest = "A6Tavakai", ao = "KaruiJadePalaceBoss/KaruiJadePalaceBoss.ao", cocoon = "TavakaiDreamCocoon", rescue = "TavakaiDreamRescue", extra = {
        name = "Shell of Akoya", flag = "Act6TavakaisDreamRareDead", option = "akoya",
        does = { { "fight", MON .. "LeagueAncestral/Chieftains/Akoya/JadeAkoyaRare.ao" }, { "icon", "G6_4_JadeAkoyaActive" }, room("6_4", "RareMinimapIcon") },
    } },
}) do
    local cocoon = OBJ .. d.key .. "/Objects/" .. d.cocoon
    local exit = OBJ .. d.key .. "/Objects/BossExitTeleport"
    local function dream(name, min, does, more)
        local step = { name = name, area = d.area, quest = d.quest, min = min, when = dreams_open, does = does }
        for k, v in pairs(more or {}) do step[k] = v end
        add(step)
    end
    dream("Find " .. d.who .. " in the dream", 7, { { "fight", MON .. d.ao }, { "near", cocoon, near = 6 }, room(d.key, d.cocoon), { "icon", "G" .. d.key .. "_BossActive" } })
    dream("Speak to the Hooded One in " .. d.who .. "'s Dream", 6, { { "click", NPC .. "HoodedMentorCocoon" }, { "person", "The Hooded One" }, { "click", cocoon }, { "near", cocoon, near = 6 }, room(d.key, d.cocoon) })
    dream("Reach " .. d.who .. "'s nightmare", 4, { { "click", cocoon }, boss(d.ao, d.key, "G" .. d.key .. "_BossActive") })
    dream("Defeat " .. d.who .. "'s nightmare", 3, { boss(d.ao, d.key, "G" .. d.key .. "_BossActive") })
    dream("Open " .. d.who .. "'s cocoon", 2, { { "click", cocoon }, { "click", exit }, { "near", cocoon, near = 6 }, room(d.key, d.cocoon) })
    dream("Speak to " .. d.who, 1, { { "talk", NPC .. d.rescue, "Awakening" }, { "click", cocoon }, { "click", exit }, { "near", cocoon, near = 6 }, room(d.key, d.cocoon) })
    d.extra.area = d.area
    d.extra.when = function(S)
        local order = S.quest(d.quest)
        return dreams_open(S) and order ~= nil and order <= 5 and order >= 3
    end
    table.insert(d.extra.does, 1, { "fight", MON .. d.ao })
    table.insert(steps, #steps - 3, patient(d.extra, 480000))
    if d.area == "G6_2" then
        table.insert(steps, #steps - 3, patient({
            name = "Kaladi's gift", area = d.area, flag = "G6_2UniqueGiftTaken", option = "kaladi", gift = true, when = d.extra.when,
            does = { { "fight", MON .. d.ao }, { "talk", NPC .. "WaterPriestess", "Take Gift" }, { "icon", "G6_2_WaterPriestessActive" }, room("6_2", "WaterfallRoomMinimapIcon") },
        }, 480000))
    end
end

for _, step in ipairs({
    stage("Return to the Hooded One in the Expanse", "G6_1", 20, HOODED),
    stage("Enter Oriana's Dream", "G6_5", 19, {}),
    stage("Find Oriana", "G6_5", 18, { { "near", NPC .. "TheCountess", near = 6 }, { "icon", "G6_5_BossActive" }, ORIANA }),
    stage("Speak to Oriana", "G6_5", 17, { { "talk", NPC .. "TheCountess", "It's Over" }, { "person", "Oriana" }, { "icon", "G6_5_BossActive" }, ORIANA }),
    stage("Enter the Church of the Fractured", "G6_5", 16, { { "click", OBJ .. "6_5/Objects/BossRoomTeleport" }, { "fight", MON .. "TwilightCountessOrder/TwilightCountessOrder.ao" }, { "near", OBJ .. "6_5/Objects/BossRoomTeleport", near = 5 }, { "near", NPC .. "TheCountess", near = 6 }, { "icon", "G6_5_BossActive" }, ORIANA, room("6_5", "BossRoomMinimapIcon") }),
    stage("Defeat Oriana", "G6_5", 15, { { "click", OBJ .. "6_5/Objects/BossRoomTeleport" }, { "fight", MON .. "TwilightCountessOrder/TwilightCountessOrder.ao" }, { "icon", "G6_5_BossActive" }, ORIANA, room("6_5", "BossRoomMinimapIcon") }),
    patient({
        name = "Take Oriana's Book of Specialisation", area = "G6_5", flag = "OrianaSkillBookUsed", use = BOOKS,
        when = function(S) return S.flag("Act6OrianaBossDefeated") and S.quest(MAIN) == 14 end,
        does = { { "loot", BOOKS[1] }, room("6_5", "BossRoomMinimapIcon") },
    }, 60000),
    stage("Enter the Domain of the Beast", "G6_6_1", 14, {}),
    stage("Cross the Domain of the Beast", "G6_6_2", 12, { { "click", OBJ .. "6_6_1/Objects/NexusDoor" } }),
    stage("Find the Beast", "G6_6_2", 11, { { "click", OBJ .. "6_6_2/Objects/BeastArenaDoor" }, { "pads", HOLES }, { "fight", MON .. "TheBeast/Phase3/TheBeastNervousSystem.ao" }, { "fight", MON .. "TheBeast/Phase2/BeastSphinx.ao" }, { "fight", MON .. "TheBeast/Phase1/BeastLeviathan.ao" }, { "place", SPHINX }, { "place", EDGE }, { "icon", "G6_6_2_BossActive" }, room("6_6_2", "BeastArenaDoor"), room("6_6_2", "BossRoomMinimapIcon") }),
    stage("Defeat the Beast", "G6_6_2", 10, {
        { "fight", MON .. "TheBeast/Phase3/TheBeastNervousSystem.ao" }, { "fight", MON .. "TheBeast/Phase2/BeastSphinx.ao" }, { "fight", MON .. "TheBeast/Phase1/BeastLeviathan.ao" },
        { "click", OBJ .. "6_6_2/Objects/BeastArenaDoor" }, { "pads", HOLES }, { "place", SPHINX }, { "place", EDGE }, { "icon", "G6_6_2_BossActive" }, room("6_6_2", "BossRoomMinimapIcon"),
    }),
    stage("Watch the Hooded One", "G6_6_2", 9, { { "talk", NPC .. "HoodedMentorTheBeastSummon", "Freedom" }, { "click", SUMMON }, { "near", NPC .. "HoodedMentorTheBeastSummon" }, { "near", NPC .. "HoodedMentorTheBeastPhase2" }, room("6_6_2", "BossRoomMinimapIcon") }),
    patient({
        name = "Take the Beast's loot", area = "G6_6_2", flag = "BeastLootSeen", reward = true,
        when = function(S) return S.flag("Beast_Killed") and not S.flag("Visited-" .. REFUGE) end,
        does = { { "talk", NPC .. "BeastLootCache", "The Beast's Loot" } },
    }, 45000),
    stage("Speak to Doryani on the beach", "G6_6_2", 7, { { "talk", NPC .. "DoryaniEndgameTransition", "A Chance to Rebuild" }, { "person", "Doryani" } }, {
        unless = function(S) return S.flag("A6BeastDoryaniSpokenTo") or S.flag("Visited-" .. REFUGE) end,
    }),
    stage("Travel to the Ziggurat Refuge", "G6_6_2", 2, {
        { "talk", NPC .. "DoryaniEndgameTransition", "Travel to Utzaal" }, { "click", OBJ .. "6_6_2/EndgameTransition/Objects/AreaTransitionEndgameTown" }, { "person", "Doryani" },
    }, { unless = function(S) return S.flag("Visited-" .. REFUGE) end }),
    stage("Enter the Ziggurat Refuge", REFUGE, 1, {
        { "talk", NPC .. "DoryaniZigguratEntrance", "The Ziggurat Refuge" }, { "person", "Doryani" }, { "marker" }, { "stairs" },
    }, { when = function(S) return S.flag("Visited-" .. REFUGE) end }),
    patient({
        name = "Doryani's reward for the Beast", area = REFUGE, flag = "BeastKilledSkillBookUsed", reward = true, use = BOOKS,
        when = function(S) return S.flag("Beast_Killed") and S.flag("Visited-" .. REFUGE) and not S.flag("BeastKilled-InterludeFinalSkillBookUsed") end,
        does = { { "talk", "Metadata/NPC/Four_Act3/DoryaniEndgameTown", "The Edge of Oblivion Reward" }, { "person", "Doryani" }, { "marker" }, { "stairs" } },
    }, 120000),
}) do add(step) end

A.steps = steps

return A
