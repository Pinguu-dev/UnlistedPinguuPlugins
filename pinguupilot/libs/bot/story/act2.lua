local QUEST = "Metadata/Items/QuestItems/Gallows/Act2/"
local NPC = "Metadata/NPC/Four_Act2/"
local OBJ = "Metadata/Terrain/Gallows/Act2/"
local DESERT = "Metadata/Terrain/Desert/"
local MON = "Metadata/Monsters/"
local CHEST = "Metadata/Chests/"
local THINGS = "Metadata/QuestObjects/Four_Act2/"

local ZARKA, ASALA = NPC .. "MarakethMystic", NPC .. "MarakethMatriarchCouncil"
local RISU, SHAMBRIN = NPC .. "RisuCouncil", NPC .. "MarakethTrader"
local ASALA_MODEL = NPC .. "MarakethMatriarch.ao"
local MAIN = "OpenTheDesertGates"
local ORB = "Metadata/Items/Currency/CurrencyAddEquipmentSocket"

local JAMANRA = { "fight", MON .. "PerennialKing/PerennialKingHuman.ao", gone = "flying_escape" }
local GATES = {
    { "click", OBJ .. "2_3/Objects/SummonAsala" }, { "stay", ASALA_MODEL, 50 },
    { "gate", "Metadata/Terrain/Doodads/Desert/Gates/KethDecoGateDoor.ao", "Metadata/Terrain/Doodads/Desert/Gates/gate_mechanism.ao" },
    JAMANRA, { "near", OBJ .. "2_3/Objects/SandstormTitle" }, { "tile", DESERT .. "Gates/Features/boss_arena.tdt" },
}
local SANDSTORM = { JAMANRA, { "near", OBJ .. "2_3/Objects/SandstormTitle" }, { "room", "2_3/Objects/SandstormTitle" }, { "tile", DESERT .. "Gates/Features/boss_arena.tdt" } }

local A = { act = 2, finish = "Act 2 is finished", start = "G2_1", town = "G2_town", town_flag = "Visited-G2_town", map_table = OBJ .. "2_town/Objects/MapTable" }

A.links = {
    G2_town = { "G2_1", "G2_2", "G2_3a", "G2_4_1", "G2_5_1", "G2_6", "G2_8", "G2_10_1", "G2_12" },
    G2_1 = { "G2_town" },
    G2_2 = { "G2_town", "G2_3" },
    G2_3 = { "G2_2" },
    G2_3a = { "G2_town" },
    G2_4_1 = { "G2_town", "G2_4_2" },
    G2_4_2 = { "G2_4_1", "G2_4_3" },
    G2_4_3 = { "G2_4_2" },
    G2_5_1 = { "G2_town", "G2_5_2" },
    G2_5_2 = { "G2_5_1" },
    G2_6 = { "G2_town", "G2_7" },
    G2_7 = { "G2_6" },
    G2_8 = { "G2_town", "G2_9_1" },
    G2_9_1 = { "G2_8", "G2_9_2" },
    G2_9_2 = { "G2_9_1" },
    G2_10_1 = { "G2_town", "G2_10_2" },
    G2_10_2 = { "G2_10_1" },
    G2_12 = { "G2_town" },
}

A.options = {
    { id = "warcache", label = "Faridun War Cache", reward = "Artificer's Orb" },
    { id = "bellchest", label = "Bell Chest", reward = "Skill gem" },
    { id = "balbala", label = "Balbala", reward = "Key to the first Trial" },
    { id = "kabala", label = "Kabala", reward = "2 skill points" },
    { id = "offering", label = "Elemental Offering", reward = "Ring of your choice" },
    { id = "bones", label = "Shrine of Bones", reward = "Support gem" },
    { id = "hollow", label = "The Forgotten Hollow", reward = "Artificer's Orb" },
    { id = "letter", label = "The Final Letter", reward = "2 skill points" },
    { id = "twins", label = "Watchful Twins", reward = "Djinn Barya" },
    { id = "vases", label = "Shifting Vases", reward = "Support gem" },
    { id = "sisters", label = "Sisters of Garukhan", reward = "+10% lightning resistance" },
}

A.storm = {
    area = "G2_12", helper = ASALA_MODEL, state = "sandstorm_defence", buff = "perennial_king_sand_storm",
    effect = "Metadata/Effects/Spells/monsters_effects/Act2_FOUR/PerennialKing/ao/sand_storm_arena.ao",
}

A.rings = {
    { id = "ruby", label = "Fire", item = "Metadata/Items/Rings/FourRing3", altar = "Fire" },
    { id = "sapphire", label = "Cold", item = "Metadata/Items/Rings/FourRing4", altar = "Cold" },
    { id = "topaz", label = "Lightning", item = "Metadata/Items/Rings/FourRing5", altar = "Lightning" },
}

local function tiles(...)
    local out = {}
    for _, path in ipairs({ ... }) do out[#out + 1] = { "tile", path } end
    return out
end

local function plus(list, more)
    for _, x in ipairs(more) do list[#list + 1] = x end
    return list
end

local function town(name, message, npc, more)
    local step = { name = name, area = "G2_town", quest = MAIN, min = message, reward = true, does = { { "click", npc, true } } }
    for k, v in pairs(more or {}) do step[k] = v end
    return step
end

local function flag_talk(name, flag, npc)
    return { name = name, area = "G2_town", flag = flag, reward = true, does = { { "click", npc, true } } }
end

local function pending(name, offer)
    return { name = name, area = "G2_town", reward = true, when = function(S) return S.pending(offer) ~= nil end, does = { { "pending", offer } } }
end

local function balbala_done(S)
    return S.flag("SanctumDeleteQuestKey") or S.flag("A2AscendancyQuestBegun")
end

local function letter_done(S)
    return S.flag("SuicideNoteDelivered")
end

local function horn_ready(S)
    return S.flag("EyeOfTheTitanUsed") and S.flag("EssenceOfTheWaterGodUsed")
end

local function horn_used(S)
    return S.flag("SandstormHornUsed") or S.flag("Visited-G2_8")
end

local offering = {}
for _, r in ipairs(A.rings) do
    offering[r.id] = {
        { "loot", r.item }, { "click", OBJ .. "2_4_2/Objects/MarakethOffering" .. r.altar },
        { "tile", DESERT .. "Maraketh/Floor/Floortrim_BossMedallion_01.tdt" },
    }
end

A.steps = {
    {
        name = "Kill Rathbreaker", area = "G2_1", quest = "CaravanRescue", min = 3,
        does = { { "fight", MON .. "HyenaMonster/Rathbreaker.ao" }, { "tile", DESERT .. "UnwalkableDune/DunePlatform/Dune_Platform_Feature_01.tdt" } },
    },
    {
        name = "Tell Zarka", area = "G2_1", quest = "CaravanRescue", min = 2, reward = true,
        does = { { "click", NPC .. "MarakethVastiriOutskirts", true }, { "tile", DESERT .. "TraidingTown/TradingTownRearCart_01.tdt" } },
    },
    town("Board the caravan", 42, NPC .. "HoodedMentorCaravan"),
    town("Speak to the Sekhema", 41, NPC .. "MarakethMatriarchWalk"),
    town("Consult with Asala", 40, ASALA),
    pending("Asala's reward", "CaravanRescue"),
    {
        name = "Faridun War Cache", area = "G2_10_1", flag = "MawdunQuarryArtificerOrbPickedUp", option = "warcache",
        does = { { "loot", ORB }, { "click", CHEST .. "Caravan/DreadnoughtMarakethChestQuarryLandmark" }, { "tile", "Metadata/Terrain/forced_blank.tdt" } },
    },
    {
        name = "Defeat Rudja", area = "G2_10_2", quest = MAIN, min = 33,
        does = { { "fight", MON .. "RudjaDreadEngineer/RudjaDreadEngineer.ao" }, { "tile", DESERT .. "Foundry/Features/Foundry_Bossroom_01.tdt" } },
    },
    {
        name = "Free the defector", area = "G2_10_2", quest = MAIN, min = 32,
        does = { { "click", OBJ .. "2_10_2/Objects/RisuCage" }, { "click", NPC .. "Risu", true }, { "tile", DESERT .. "Foundry/Features/Foundry_Bossroom_01.tdt" } },
    },
    {
        name = "Look at the Halani Gates", area = "G2_3a", flag = "LockedGateSeen",
        does = { { "near", OBJ .. "2_3a/Objects/LockedGateProximityTrigger" }, { "click", ASALA, true }, { "person", "Sekhema Asala" }, { "room", "2_3a/Objects/LockedGateProximityTrigger" } },
    },
    flag_talk("Ask Risu about the gates", "DefectorQuestGiveSeen", RISU),
    flag_talk("Ask Risu for another way", "RisuRevealedTraitorsPassage", RISU),
    flag_talk("Tell Asala about the passage", "AsalaResponseAboutBurialSpiresSeen", ASALA),
    {
        name = "Bell Chest", area = "G2_2", flag = "G2_2LandmarkChestUncutSkillGemPickedUp", option = "bellchest",
        does = { { "gems" }, { "click", CHEST .. "TraitorsPassageChestLandmark" }, { "tile", DESERT .. "CavePath/Features/Landmark_feature_01.tdt" } },
    },
    {
        name = "Free and defeat Balbala", area = "G2_2", flag = "SanctumIntroNewHaveQuestTexts", option = "balbala", unless = balbala_done,
        does = {
            { "loot", "Metadata/Items/QuestItems/Sanctum/SanctumKeyQuest" }, { "click", OBJ .. "2_2/Objects/BossDoor" }, { "click", OBJ .. "2_2/Objects/BossChainAnchor_1" },
            { "click", OBJ .. "2_2/Objects/BossChainAnchor_2" }, { "click", OBJ .. "2_2/Objects/BossChainAnchor_3" },
            { "fight", MON .. "Balbala/Balbala.ao" }, { "tile", DESERT .. "Maraketh/TraitorsPassage/TraitorsPassage_Arena_01.tdt" },
        },
    },
    {
        name = "Open the Halani Gates", area = "G2_3", quest = MAIN, min = 21,
        does = function(S) return S.quest(MAIN) == 21 and SANDSTORM or GATES end,
    },
    town("Tell Zarka about the sandstorm", 20, ZARKA),
    town("Speak to Asala about the horn", 19, ASALA),
    pending("Reward for the gates", MAIN),
    {
        name = "Kill Kabala", area = "G2_4_1", flag = "SerpentClanCasterBossDropUsed", option = "kabala", use = QUEST .. "SerpentClanCasterBossDrop",
        does = {
            { "loot", QUEST .. "SerpentClanCasterBossDrop" }, { "fight", MON .. "SerpentClanMonster/SerpentClanCasterBoss.ao" },
            { "tile", DESERT .. "BuriedCity/Features/QueenKabalaRoom_01_meta01.tdt" },
        },
    },
    {
        name = "Elemental Offering", area = "G2_4_3", flag = "KethSanctumRingPickedUp", option = "offering",
        does = function(S) return offering[S.cfg.ring] or offering.ruby end,
    },
    {
        name = "Release the Water Goddess", area = "G2_4_3", quest = "BurnTheWaterGoddess", min = 3,
        does = plus({
            { "loot", QUEST .. "EssenceOfTheWaterGod" }, { "fight", MON .. "ForsakenSon/ForsakenSon.ao" }, { "click", THINGS .. "WaterGoddess_BurnInteract" },
            { "click", THINGS .. "WaterGoddess_Fire" }, { "click", NPC .. "WaterGoddessUnnamed" }, { "playing", NPC .. "WaterGoddess.ao", "burn_01" },
        }, plus(tiles(DESERT .. "Maraketh/Arena/Thickwall_GoddessStatue_01.tdt", DESERT .. "Maraketh/Arena/CentrePattern_01.tdt",
            DESERT .. "Maraketh/Features/Thickwall_BossTransition_01.tdt"), { { "stairs" } })),
    },
    {
        name = "Bring the Essence to Zarka", area = "G2_town", quest = "BurnTheWaterGoddess", min = 1, reward = true,
        does = { { "talk", ZARKA, "The City of Seven Waters Reward" } },
    },
    {
        name = "Shrine of Bones", area = "G2_5_1", flag = "MastodonRewardRoomGemPickedUp", option = "bones",
        does = { { "gems" }, { "click", CHEST .. "EffigyRewardChest" }, { "tile", DESERT .. "Badlands/Features/Landmark_feature_02.tdt" } },
    },
    {
        name = "Take the Mastodon Tusks", area = "G2_5_2", quest = "StealTheMastodonTusks", min = 3,
        does = {
            { "loot", QUEST .. "MastodonTusks" }, { "fight", MON .. "BoneCultists/BoneCultists_Necromancer/BoneCultists_NecromancerBoss.ao" },
            { "fight", MON .. "MastodonBoss/MastodonBoss.ao" }, { "tile", DESERT .. "Badlands/Features/MastodonArena_01.tdt" },
        },
    },
    {
        name = "Bring the Tusks to Zarka", area = "G2_town", quest = "StealTheMastodonTusks", min = 1, reward = true,
        does = { { "talk", ZARKA, "A Theft of Ivory Reward" } },
    },
    {
        name = "Activate the Ancient Seals", area = "G2_6", quest = "PryTheFlameRuby", min = 7, all = true,
        does = plus({ { "click", THINGS .. "TitanValley_Switch" }, { "click", THINGS .. "TitanValley_Switch2" }, { "click", THINGS .. "TitanValley_Switch3" } }, tiles(
            DESERT .. "UnwalkableDune/Titans/Feature/TitanQuest01.tdt", DESERT .. "UnwalkableDune/Titans/Feature/TitanQuest02.tdt",
            DESERT .. "UnwalkableDune/Titans/Feature/TitanQuest03.tdt")),
    },
    {
        name = "Defeat Zalmarath", area = "G2_7", quest = "PryTheFlameRuby", min = 3,
        does = { { "loot", QUEST .. "EyeOfTheTitan" }, { "fight", MON .. "TitanBoss/TitanBoss.ao" }, { "tile", DESERT .. "CaveTitans/Features/Titan_Arena_01.tdt" } },
    },
    {
        name = "Bring the Flame Ruby to Zarka", area = "G2_town", quest = "PryTheFlameRuby", min = 1, reward = true,
        does = { { "talk", ZARKA, "A Crown of Stone Reward" } },
    },
    {
        name = "Take the Horn of the Vastiri", area = "G2_town", flag = "AncientGateKeyHeld", reward = true, when = horn_ready, unless = horn_used,
        does = { { "talk", ZARKA, "The Horn of the Vastiri" } },
    },
    {
        name = "Return to the sandstorm", area = "G2_town", flag = "InSandstormTown", unless = horn_used,
        does = { { "caravan", "G2_3s" } },
    },
    {
        name = "Sound the horn", area = "G2_town", flag = "SandstormHornUsed", unless = horn_used,
        does = { { "click", OBJ .. "2_town/Objects/ClearSandstorm", true } },
    },
    town("Speak to Asala about Deshar", 14, ASALA),
    {
        name = "The Forgotten Hollow", area = "G2_8", flag = "DesharArtificerOrbPickedUp", option = "hollow",
        does = { { "loot", ORB }, { "click", OBJ .. "2_8/Objects/LandmarkSkeletonChest" }, { "tile", DESERT .. "Pillars/Base/Pillar_landmark_01.tdt" } },
    },
    {
        name = "Find the Final Letter", area = "G2_8", flag = "SuicideNoteHeld", option = "letter", unless = letter_done,
        does = { { "loot", QUEST .. "SuicideNote" }, { "click", CHEST .. "SpireCorpseChest" }, { "tile", DESERT .. "Pillars/Base/PillarBase_Cv_01.tdt" } },
    },
    {
        name = "Watchful Twins", area = "G2_8", flag = "BurialSpiresLandmarkSanctumKeyPickedUp", option = "twins",
        does = {
            { "loot", "Metadata/Items/Sanctum/SanctumKey" }, { "fight", MON .. "VultureZombie/GrimdropGrappleclaw_Lightning.ao" },
            { "fight", MON .. "VultureZombie/GrimdropGrappleclaw_Cold.ao" }, { "tile", DESERT .. "Pillars/Base/Arena/bossroom_02.tdt" },
        },
    },
    {
        name = "Give Shambrin the Final Letter", area = "G2_town", flag = "SuicideNoteDelivered", option = "letter",
        does = { { "talk", SHAMBRIN, "Give Shambrin the Final Letter" } },
    },
    {
        name = "Shambrin's reward", area = "G2_town", quest = "FindTheSuicideNote", min = 2, option = "letter", reward = true,
        does = { { "talk", SHAMBRIN, "Tradition's Toll Reward" } },
    },
    { name = "Read Shambrin's book", area = "G2_town", quest = "FindTheSuicideNote", min = 1, option = "letter", use = QUEST .. "FinalLetterSkillBook", does = {} },
    {
        name = "Shifting Vases", area = "G2_9_1", flag = "MournersPathGemAcquired", option = "vases",
        does = { { "gems" }, { "click", OBJ .. "2_9/Objects/TrappedChest" }, { "tile", DESERT .. "Pillars/Lower/Pillar_TinyBalcony_feature_01.tdt" } },
    },
    {
        name = "Sisters of Garukhan", area = "G2_9_2", flag = "KinarhaShrineActivated", option = "sisters",
        does = { { "click", OBJ .. "2_9_2/Objects/KinarhaActivator" }, { "tile", DESERT .. "Pillars/Tops/PillarTopWide_Shrine_01.tdt" } },
    },
    {
        name = "Defeat Tor Gul", area = "G2_9_2", quest = MAIN, min = 8,
        does = { { "fight", MON .. "GreatSnakeSkeletonBoss/GreatSnakeSkeletonBoss.ao" }, { "tile", DESERT .. "Pillars/Tops/PillarArena.tdt" } },
    },
    town("Speak to Asala about the Dreadnought", 7, ASALA),
    {
        name = "Defeat Jamanra", area = "G2_12", quest = MAIN, min = 4,
        does = {
            { "release", MON .. "PerennialKingStage2/PerennialKingStage2.ao", "death_idle_01", ASALA_MODEL },
            { "fight", MON .. "PerennialKingStage2/PerennialKingStage2.ao" }, { "tile", DESERT .. "FarudinCarts/Features/DreadnoughtArena_02.tdt" },
            { "tile", DESERT .. "FarudinCarts/Features/DreadnoughtArena_03.tdt" },
        },
    },
    {
        name = "Find the Hooded One", area = "G2_town", quest = MAIN, min = 2,
        does = { { "click", NPC .. "HoodedMentorReveal", true }, { "tile", DESERT .. "SinReveal/GarukhanShrine.tdt" } },
    },
    {
        name = "Leave for Act 3", area = "G2_town", quest = MAIN, min = 1,
        does = { { "talk", ASALA, "Travel to the Sandswept Marsh" } },
    },
}

return A
