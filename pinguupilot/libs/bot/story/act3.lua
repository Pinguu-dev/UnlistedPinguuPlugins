local QUEST = "Metadata/Items/QuestItems/Gallows/Act3/"
local NPC = "Metadata/NPC/Four_Act3/"
local OBJ = "Metadata/Terrain/Gallows/Act3/"
local JUNGLE = "Metadata/Terrain/Jungle/"
local DUNGEON = "Metadata/Terrain/Dungeon/"
local MON = "Metadata/Monsters/"
local CHEST = "Metadata/Chests/"

local SERVI, OSWALD = NPC .. "ServiZigguratEncampment", NPC .. "OswaldZigguratEncampment"
local ALVA, ALVA_LATE = NPC .. "AlvaZigguratEncampment", NPC .. "AlvaZigguratEncampmentCapturedDoryani"
local MAIN = "SearchForTheVaalRepository"
local SPEAR = "Metadata/Items/QuestItems/Gallows/Act2/SpiritDraught2"
local HEART_TILE = JUNGLE .. "Aggorat/Outerwall/AggoratOuterArena_02.tdt"

local A = { act = 3, finish = "Act 3 is finished", start = "G3_1", town = "G3_town", town_flag = "Visited-G3_town" }

A.links = {
    G3_town = { "G3_1", "G3_3", "G3_8", "G3_12", "G3_14" },
    G3_1 = { "G3_town" },
    G3_2_1 = { "G3_3", "G3_5" },
    G3_2_2 = { "G3_3", "G3_7" },
    G3_3 = { "G3_town", "G3_2_1", "G3_2_2", "G3_4" },
    G3_4 = { "G3_3" },
    G3_5 = { "G3_2_1", "G3_6_1" },
    G3_6_1 = { "G3_5", "G3_6_2" },
    G3_6_2 = { "G3_6_1" },
    G3_7 = { "G3_2_2" },
    G3_8 = { "G3_town", "G3_9", "G3_11" },
    G3_9 = { "G3_8" },
    G3_11 = { "G3_8" },
    G3_12 = { "G3_town" },
    G3_14 = { "G3_town", "G3_16" },
    G3_16 = { "G3_14", "G3_17" },
    G3_17 = { "G3_16" },
}

A.options = {
    { id = "rootdredge", label = "Rootdredge", reward = "Skill gem" },
    { id = "orok", label = "Orok Campfire", reward = "Lesser Jeweller's Orb" },
    { id = "silverfist", label = "Mighty Silverfist", reward = "2 skill points" },
    { id = "venom", label = "Corpse-snake Venom", reward = "Venom Draught of your choice" },
    { id = "blackjaw", label = "Blackjaw", reward = "+10% fire resistance" },
    { id = "ignagduk", label = "Ignagduk", reward = "+30 Spirit and a charm" },
    { id = "mektul", label = "Mektul", reward = "Skill gem and Artificer's Orb" },
    { id = "sacrifice", label = "Blood Sacrifice", reward = "2 skill points" },
}

A.draughts = {
    { id = "stone", label = "Stone", item = QUEST .. "SnakeLadyPotionConsumable" },
    { id = "veil", label = "The Veil", item = QUEST .. "SnakeLadyPotionConsumable2" },
    { id = "clarity", label = "Clarity", item = QUEST .. "SnakeLadyPotionConsumable3" },
}

A.bog_charms = {
    { id = "thawing", label = "Freeze", item = "Metadata/Items/Flasks/FourCharm1" },
    { id = "staunching", label = "Bleeding", item = "Metadata/Items/Flasks/FourCharm2" },
    { id = "antidote", label = "Poison", item = "Metadata/Items/Flasks/FourCharm3" },
    { id = "dousing", label = "Ignite", item = "Metadata/Items/Flasks/FourCharm4" },
    { id = "grounding", label = "Shock", item = "Metadata/Items/Flasks/FourCharm5" },
}

A.picks = {
    { key = "draught", rows = A.draughts, label = "Venom Draught of", detail = "Servi's reward for the Venom Crypts" },
    { key = "bog_charm", rows = A.bog_charms, label = "Charm against", detail = "Servi's reward for Ignagduk" },
}

local function picked(rows, key)
    return function(S)
        for _, r in ipairs(rows) do
            if r.id == S.cfg[key] then return r.item end
        end
        return rows[1].item
    end
end

local function town(name, message, does, more)
    local step = { name = name, area = "G3_town", quest = MAIN, min = message, reward = true, does = does }
    for k, v in pairs(more or {}) do step[k] = v end
    return step
end

local function pending(name, offer, option)
    return { name = name, area = "G3_town", option = option, reward = true, when = function(S) return S.pending(offer) ~= nil end, does = { { "pending", offer } } }
end

local function has_medium_core(S)
    return S.flag("MediumSoulCoreHeld") or S.flag("MediumSoulCoreHeld2") or S.flag("MediumSoulCoreHeld3") or S.flag("MediumSoulCoreHeld4")
end

local function needs_past(S)
    local order = S.quest(MAIN)
    return order ~= nil and order >= 6 and order <= 16
end

local function generators(S)
    if not has_medium_core(S) then return { { "loot", { QUEST .. "VaalKeyGemMedium" } }, { "icon", "QuestItem" } } end
    return {
        { "loot", { QUEST .. "VaalKeyGemMedium" } }, { "click", OBJ .. "3_6_2/Objects/MachinariumGeneratorButton" },
        { "tile", JUNGLE .. "VaalInterior/VaalGenerator/VaalGenerator.tdt" }, { "icon", "QuestItem" },
    }
end

local function sacrifice(S)
    if S.flag("SacrificialHeartPlaced") then return { { "click", OBJ .. "3_16/Objects/SacrificialHeartDestroy" }, { "tile", HEART_TILE } } end
    local dagger, heart = S.flag("AggoratDaggerHeld"), S.flag("SacrificialHeartHeld")
    if dagger and heart then return { { "click", OBJ .. "3_16/Objects/SacrificialHeartPlace" }, { "tile", HEART_TILE } } end
    local list = { { "loot", QUEST .. "AggoratDagger" }, { "loot", QUEST .. "SacrificialHeart" } }
    if not dagger then list[#list + 1] = { "tile", HEART_TILE } end
    return list
end

local CORES = {
    "cores", { QUEST .. "VaalKeyGem", QUEST .. "VaalKeyGem2", QUEST .. "VaalKeyGem3", QUEST .. "VaalKeyGem4", QUEST .. "VaalKeyGem5" },
    { OBJ .. "3_6_1/Objects/KeyPedestal_Entrance", OBJ .. "3_6_1/Objects/KeyPedestal_Boss", OBJ .. "3_6_1/Objects/KeyPedestal_Exit", OBJ .. "3_6_1/Objects/KeyPedestal_Landmark" },
}

A.on_way = {
    ["G3_6_1>G3_6_2"] = { CORES },
    ["G3_town>G3_8"] = { { "click", OBJ .. "3_town/Objects/SunkenCityEntrance" }, { "near", OBJ .. "3_town/Objects/SunkenCityEntrance" }, { "room", "3_town/Objects/SunkenCityEntrance" } },
}

A.steps = {
    {
        name = "Kill Rootdredge", area = "G3_1", flag = "RootEdgeBossGemAcquired", option = "rootdredge",
        does = { { "gems" }, { "fight", MON .. "DredgeFiend/DredgeFiend.ao" }, { "tile", JUNGLE .. "SandsweptMarsh/bossman.tdt" } },
    },
    {
        name = "Orok Campfire", area = "G3_1", flag = "CannibalEncounterItemTaken", option = "orok",
        does = {
            { "loot", "Metadata/Items/Currency/CurrencyAddSkillGemSocket3" }, { "click", CHEST .. "CarverTribeWickerBasketLandmark02" },
            { "fight", MON .. "VaalSavage/CannibalVaalSavageGiant.ao" }, { "fight", MON .. "VaalSavage/CannibalTribeShaman.ao" },
            { "near", CHEST .. "CarverTribeWickerBasketLandmark02" }, { "tile", JUNGLE .. "JungleExterior/Fills/JungleGroundPuddle_04.tdt" },
        },
    },
    {
        name = "Mighty Silverfist", area = "G3_3", flag = "QuadrillaBossSkillBookUsed", option = "silverfist", use = QUEST .. "QuadrillaSkillBook",
        does = { { "loot", QUEST .. "QuadrillaSkillBook" }, { "fight", MON .. "Quadrilla/QuadrillaW.ao" }, { "tile", JUNGLE .. "JungleExterior/RuinedThinwall/RuinedThinwall_Cnr_02.tdt" } },
    },
    {
        name = "Find the Corpse-snake Venom", area = "G3_4", quest = "CleanseTheSnakePit", min = 6, option = "venom",
        does = { { "loot", QUEST .. "SnakeLadyPotion" }, { "click", CHEST .. "QuestChests/SnakePit/SnakeLadyPotionChest" }, { "tile", JUNGLE .. "SnakePit/ForcedBlank_01.tdt" } },
    },
    {
        name = "Bring the Venom to Servi", area = "G3_town", quest = "CleanseTheSnakePit", min = 5, started = true, option = "venom", reward = true,
        does = { { "click", SERVI, true } },
    },
    {
        name = "Take and drink the Draught", area = "G3_town", quest = "CleanseTheSnakePit", min = 1, started = true, option = "venom",
        reward = picked(A.draughts, "draught"), use = { A.draughts[1].item, A.draughts[2].item, A.draughts[3].item },
        does = { { "talk", SERVI, "The Slithering Dead Reward 1" } },
    },
    pending("Servi's second reward", "CleanseTheSnakePit2", "venom"),
    {
        name = "Defeat Xyclucian", area = "G3_5", quest = MAIN, min = 50,
        does = {
            { "loot", "Metadata/Items/QuestItems/UltimatumKeyQuest" }, { "fight", MON .. "ChimeraWetlandsBoss/ChimeraWetlandsBoss.ao" },
            { "tile", JUNGLE .. "JungleExterior/AreaTransitions/Observatory_Entrance_01.tdt" },
        },
    },
    {
        name = "Defeat Blackjaw", area = "G3_6_1", flag = "SoulCoreConsumableUsed", option = "blackjaw", use = QUEST .. "SoulCoreConsumable",
        does = {
            { "loot", QUEST .. "SoulCoreConsumable" }, { "fight", MON .. "BlackJawSuperunique/BlackJawSuperunique.ao", reach = 5 },
            CORES, { "tile", DUNGEON .. "NextFeatures/dungeon_rootwall_St_01.tdt" },
        },
    },
    { name = "Open Jiquani's Sanctum", area = "G3_6_1", flag = "UpperMachinariumDoorOpen", does = { CORES } },
    { name = "Power two generators", area = "G3_6_2", quest = MAIN, min = 39, all = true, does = generators },
    {
        name = "Take the Large Soul Core", area = "G3_6_2", quest = MAIN, min = 36,
        does = {
            { "loot", QUEST .. "VaalSoulGem" }, { "click", OBJ .. "3_6_2/Objects/BossPowerGem" }, { "fight", MON .. "VaalBossStatue/VaalBossStatue.ao" },
            { "tile", DUNGEON .. "Machinarium/BossWall01.tdt" },
        },
    },
    {
        name = "Open the Waterways", area = "G3_3", quest = MAIN, min = 35,
        does = { { "click", OBJ .. "3_2_1/Objects/WaterwaysUnlockControl" }, { "tile", JUNGLE .. "JungleExterior/Feature/Jungle_WaterwayAltar_01.tdt" } },
    },
    {
        name = "Drain the Waterways", area = "G3_2_2", quest = MAIN, min = 33,
        does = {
            { "click", OBJ .. "3_2_2/Objects/WaterLevelLever_FinalLever" }, { "switches", OBJ .. "3_2_2/Objects/WaterLevelLever", "water_level", "FinalLever" },
            { "water", JUNGLE .. "JungleExterior/Waterway/Water/Jungle_Water", "flow_state" },
        },
    },
    town("Tell Alva about the city", 32, { { "click", NPC .. "AlvaTownFollow", true }, { "click", ALVA, true }, { "leave", "G3_8" } }),
    {
        name = "Kill Ignagduk", area = "G3_7", flag = "SpiritDraught2Used", option = "ignagduk", use = SPEAR,
        does = {
            { "loot", SPEAR }, { "loot", QUEST .. "BogWitchBroom" }, { "fight", MON .. "IgnagdukBogWitch/IgnagdukBogWitch.ao" },
            { "tile", JUNGLE .. "JungleExterior/Bog/Features/BurningWitchArena.tdt" },
        },
    },
    {
        name = "Take Ignagduk's Spear", area = "G3_7", quest = "KillTheBogWitch", min = 3, option = "ignagduk",
        does = {
            { "loot", QUEST .. "BogWitchBroom" }, { "fight", MON .. "IgnagdukBogWitch/IgnagdukBogWitch.ao" },
            { "tile", JUNGLE .. "JungleExterior/Bog/Features/BurningWitchArena.tdt" },
        },
    },
    {
        name = "Bring the Spear to Servi", area = "G3_town", quest = "KillTheBogWitch", min = 2, started = true, option = "ignagduk", reward = true,
        does = { { "click", SERVI, true } },
    },
    {
        name = "Servi's charm", area = "G3_town", quest = "KillTheBogWitch", min = 1, started = true, option = "ignagduk", reward = picked(A.bog_charms, "bog_charm"),
        does = { { "talk", SERVI, "Tribal Vengeance Reward" } },
    },
    {
        name = "Kill Mektul", area = "G3_9", quest = "RaidTheTreasureVault", min = 3, option = "mektul",
        does = {
            { "loot", QUEST .. "VaalForgermasterHammer" }, { "fight", MON .. "VaalForgeMaster/VaalForgeMaster.ao", reach = 8 },
            { "click", MON .. "VaalForgeMaster/Objects/VaalForgeMasterSluceLever" },
            { "lever", OBJ .. "3_9/Objects/FlowingMetal_StartButton", OBJ .. "3_9/Objects/FlowBlocker" },
            { "click", OBJ .. "3_9/Objects/BossLiftTransitionDown" }, { "tile", DUNGEON .. "TreasureVault/BossChannel_02.tdt" },
        },
    },
    {
        name = "Bring the Hammer to Oswald", area = "G3_town", quest = "RaidTheTreasureVault", min = 1, started = true, option = "mektul", reward = true,
        does = { { "click", OSWALD, true } },
    },
    pending("Oswald's first reward", "RaidTheTreasureVault", "mektul"),
    pending("Oswald's second reward", "RaidTheTreasureVault2", "mektul"),
    {
        name = "Kill the Queen of Filth", area = "G3_11", quest = MAIN, min = 26,
        does = { { "loot", QUEST .. "ZigguratDoorKey" }, { "fight", MON .. "QueenOfFilth/QueenOfFilth.ao" }, { "tile", JUNGLE .. "Aggorat/Features/AggoratArena_01.tdt" } },
    },
    town("Open the Temple of Kopec", 24, { { "click", OBJ .. "3_town/Objects/SunkenDoor" }, { "click", ALVA, true }, { "near", OBJ .. "3_town/Objects/SunkenDoor" } }),
    {
        name = "Defeat Ketzuli", area = "G3_12", quest = MAIN, min = 21,
        does = {
            { "fight", MON .. "VaalSunWorshipper/SunWorshipper.ao" }, { "tile", DUNGEON .. "Ziggurat/ziggurat_outerwall_end_stairsup_01.tdt" },
            { "tile", DUNGEON .. "Ziggurat/ziggurat_outerwall_end_stairsup_02.tdt" }, { "stairs" },
        },
    },
    {
        name = "Ask Alva about the platform", area = "G3_12", quest = MAIN, min = 18, ritual = true, reward = true,
        does = { { "click", OBJ .. "3_12/Objects/SummonAlva" }, { "talk", NPC .. "AlvaZiggurat", "Investigate Platform" }, { "near", OBJ .. "3_12/Objects/SummonAlva" } },
    },
    {
        name = "Go up to the Time Portal", area = "G3_town", quest = MAIN, min = 17,
        does = { { "near", OBJ .. "3_12/Objects/TimePortal" }, { "near", OBJ .. "3_town/Objects/TimeDevice" } },
    },
    {
        name = "Enter the Time Portal", area = "G3_town", flag = "G3InThePast", when = needs_past,
        does = {
            { "click", OBJ .. "3_12/Objects/TimePortal", true }, { "click", OBJ .. "3_town/Objects/TimePortal", true }, { "click", OBJ .. "3_12/Objects/TimePortalQuick", true },
        },
    },
    {
        name = "Kill Viper Napuatzi", area = "G3_14", quest = MAIN, min = 13,
        does = {
            { "fight", MON .. "VaalMonsters/ViperNapuatzi/ViperNapuatzi.ao" },
            { "tile", JUNGLE .. "AreaTransitions/SunkenCity/jungle_pyramid_entrance_atziri_01_metatile.tdt" },
        },
    },
    { name = "Blood Sacrifice", area = "G3_16", flag = "SacrificialHeartDestroyed", option = "sacrifice", does = sacrifice },
    {
        name = "Capture Doryani", area = "G3_17", quest = MAIN, min = 8,
        does = {
            { "fight", MON .. "DoryaniMechSuit/CrabMech.ao", reach = 5 }, { "fight", MON .. "Doryani/TrueDoryani/TrueDoryani.ao", reach = 5 },
            { "tile", DUNGEON .. "DoryanisSanctum/Features/Doryani_Arena_01.tdt" },
            { "toward", DUNGEON .. "DoryanisSanctum/Features/Doryani_Arena_01.tdt", OBJ .. "3_17/Objects/", "Auto" },
        },
    },
    town("Speak to Doryani in the past", 6, { { "click", NPC .. "DoryaniZigguratEndgameSequence", true } }),
    town("Survive the Cataclysm", 5, { { "near", OBJ .. "3_12/Objects/TimePortalPast" }, { "near", OBJ .. "3_town/Objects/TimePortalPast" } }),
    town("Return to the present", 4, { { "click", OBJ .. "3_12/Objects/TimePortalPast", true }, { "click", OBJ .. "3_town/Objects/TimePortalPast", true } }),
    town("Speak to Doryani", 3, { { "click", NPC .. "DoryaniZigguratEncampment", true } }),
    town("Speak to Alva", 2, { { "click", ALVA_LATE, true }, { "click", ALVA, true } }),
    town("Leave for Act 4", 1, { { "talk", ALVA_LATE, "Travel to Kingsmarch" }, { "talk", ALVA, "Travel to Kingsmarch" } }),
}

return A
