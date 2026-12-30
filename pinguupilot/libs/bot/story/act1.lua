local QUEST = "Metadata/Items/QuestItems/Gallows/Act1/"
local NPC = "Metadata/NPC/Four_Act1/"
local OBJ = "Metadata/Terrain/Gallows/Act1/"
local WOODS = "Metadata/Terrain/Woods/"
local MON = "Metadata/Monsters/"
local VARRIC = "Metadata/NPC/League/Conquerors/VarekTutorial"
local CART_DOOR = "Metadata/Terrain/Leagues/Conquerors/Encounters/PrisonerCartDoor"

local A = { act = 1, finish = "Act 1 is finished", start = "G1_1", town = "G1_town" }

A.links = {
    G1_town = { "G1_2" },
    G1_1 = { "G1_town" },
    G1_2 = { "G1_town", "G1_3", "G1_4" },
    G1_3 = { "G1_2" },
    G1_4 = { "G1_2", "G1_5", "G1_6" },
    G1_5 = { "G1_4" },
    G1_6 = { "G1_4", "G1_7" },
    G1_7 = { "G1_6", "G1_8", "G1_9", "G1_11" },
    G1_8 = { "G1_7" },
    G1_9 = { "G1_7" },
    G1_11 = { "G1_7", "G1_12", "G1_13_1" },
    G1_12 = { "G1_11" },
    G1_13_1 = { "G1_11", "G1_13_2" },
    G1_13_2 = { "G1_13_1", "G1_14" },
    G1_14 = { "G1_13_2", "G1_15" },
    G1_15 = { "G1_14" },
}

A.options = {
    { id = "varric", label = "Free Varric", reward = "Opens the way in Clearfell" },
    { id = "campsite", label = "Mysterious Campsite", reward = "Skill gem" },
    { id = "beira", label = "Beira of the Rotten Pack", reward = "+10% cold resistance" },
    { id = "devourer", label = "The Devourer", reward = "Skill gem" },
    { id = "areagne", label = "Areagne", reward = "Support gem" },
    { id = "brambleghast", label = "Brambleghast", reward = "Support gem" },
    { id = "ervig", label = "Ervig", reward = "Support gem" },
    { id = "ritual", label = "Ritual altar", reward = "Skill gem" },
    { id = "dryadic", label = "Dryadic Ritual", reward = "Skill gem" },
    { id = "crowbell", label = "The Crowbell", reward = "2 skill points" },
    { id = "lute", label = "Una's Lute", reward = "2 skill points" },
    { id = "tools", label = "Renly's Tools", reward = "Salvage Bench" },
    { id = "gallows", label = "Gallows", reward = "Support gem" },
    { id = "candlemass", label = "Candlemass", reward = "+20 life" },
}

A.charms = {
    { id = "ruby", label = "Fire", item = "Metadata/Items/Flasks/FourCharm8" },
    { id = "sapphire", label = "Cold", item = "Metadata/Items/Flasks/FourCharm9" },
    { id = "topaz", label = "Lightning", item = "Metadata/Items/Flasks/FourCharm10" },
}

local function charm(S)
    for _, c in ipairs(A.charms) do
        if c.id == S.cfg.charm then return c.item end
    end
    return nil
end

local function leitis_waits(S)
    local order = S.quest("TheExecutioner")
    return order == 3 or order == 2
end

local function has_spikes(S)
    return S.flag("TreeOfSoulsRunesTakenFromRenly")
end

local function mentor_free(S)
    return S.flag("TreeOfSoulsMentorReleased")
end

local function has_all_keys(S)
    local order = S.quest("GraveyardFight")
    return order ~= nil and order < 4
end

local function tiles(...)
    local out = {}
    for _, path in ipairs({ ... }) do out[#out + 1] = { "tile", path } end
    return out
end

local function plus(list, more)
    for _, x in ipairs(more) do list[#list + 1] = x end
    return list
end

A.steps = {
    {
        name = "Reach the Bloated Miller", area = "G1_1", all = true,
        when = function(S)
            local order = S.quest("TheMiller")
            return order == nil or order >= 5
        end,
        does = {
            { "click", OBJ .. "1_1/Objects/TutorialNPCZombie" },
            { "click", "Metadata/Chests/GallowsTutorialChest1" }, { "click", "Metadata/Chests/GallowsTutorialChest2" },
            { "click", OBJ .. "1_1/Objects/TutorialChest1" }, { "click", OBJ .. "1_1/Objects/TutorialChest2" },
            { "fight", MON .. "SwollenMiller/SwollenMiller.ao" }, { "weapon" }, { "loot", { "Metadata/Items/Gem" } },
            { "rooms", "1_1/Objects/TutorialBlocker" }, { "room", "SwollenMiller/Objects/BossRoomMinimapIcon" },
        },
    },
    {
        name = "Enter Clearfell Encampment", area = "G1_town", quest = "TheMiller", min = 3, started = true,
        way = { { "near", OBJ .. "1_1/Objects/EncampmentSpikeLadder" }, { "near", MON .. "SwollenMiller/Objects/BossRoomMinimapIcon" } },
    },
    {
        name = "Talk to Renly", area = "G1_town", quest = "TheMiller", min = 2, started = true, reward = true,
        does = { { "click", NPC .. "RenlyIntro" }, { "click", NPC .. "Renly" } },
    },
    {
        name = "Take Renly's reward", area = "G1_town", quest = "TheMiller", min = 1, started = true, reward = true,
        does = { { "talk", NPC .. "Renly", "Mercy for the Miller Reward" } },
    },
    {
        name = "Free Varric", area = "G1_2", flag = "ConquerorsVarekRescued", option = "varric",
        when = function(S) return S.flag("ConquerorsG1_2PrisonCartSeen") end,
        does = {
            { "click", CART_DOOR }, { "talk", VARRIC, "Introduction", skip = true }, { "near", VARRIC }, { "near", CART_DOOR }, { "icon", "ConquerorsEncounter" },
        },
    },
    {
        name = "Mysterious Campsite", area = "G1_2", flag = "ClearfellCampsiteGemAcquired", option = "campsite",
        does = { { "gems" }, { "click", OBJ .. "1_2/Objects/CampsiteChest" }, { "tile", "Metadata/Terrain/forced_blank.tdt" } },
    },
    {
        name = "Kill Beira", area = "G1_2", flag = "CroneDropUsed", option = "beira", use = QUEST .. "CroneDrop",
        does = plus({ { "loot", QUEST .. "CroneDrop" }, { "fight", MON .. "Hags/Carrion_Crone.ao" } }, tiles(
            WOODS .. "Slash/HagWitchArena_01.tdt", WOODS .. "Slash/HagWitchArena_02.tdt", WOODS .. "Slash/HagWitchArena_03.tdt",
            WOODS .. "Slash/HagWitchArena_04.tdt", WOODS .. "Slash/HagWitchArena_05.tdt")),
    },
    {
        name = "Kill the Devourer", area = "G1_3", quest = "MudBurrower", min = 2, option = "devourer",
        does = {
            { "fight", MON .. "MudBurrower/MudBurrowerHeadBoss.ao" }, { "fight", MON .. "MudBurrower/MudBurrowerHead.ao" },
            { "tile", "Metadata/Terrain/forced_blank_noDLP.tdt" },
        },
    },
    {
        name = "Reward for the Devourer", area = "G1_town", quest = "MudBurrower", min = 1, option = "devourer", reward = true,
        does = { { "talk", NPC .. "Renly", "Treacherous Ground Reward" } },
    },
    {
        name = "Kill Areagne", area = "G1_4", flag = "WitchRareMonsterUncutSupportGemAcquired", option = "areagne",
        does = { { "gems" }, { "fight", MON .. "BansheeRemake/WitchHut/Screecher.ao" }, { "tile", WOODS .. "OldForestWoods/Feature/BurnTheWitch_01.tdt" } },
    },
    {
        name = "Kill Brambleghast", area = "G1_4", flag = "OldForestBossSupportGemAcquired", option = "brambleghast",
        does = { { "gems" }, { "fight", MON .. "CarnivorousPlantEater/OldForest/CarnivorousPlantEater.ao" }, { "tile", WOODS .. "OldForestWoods/Feature/PlantBoss_01.tdt" } },
    },
    {
        name = "Collect the Runes of Power", area = "G1_5", quest = "TreeOfSouls", min = 13, all = true, unless = has_spikes,
        does = {
            { "fight", MON .. "RustKing/TheRustKing.ao" },
            { "loot", QUEST .. "RunedArtifact1" }, { "loot", QUEST .. "RunedArtifact2" }, { "loot", QUEST .. "RunedArtifact3" },
            { "guard", OBJ .. "1_5/Objects/QuestChestBase" }, { "click", OBJ .. "1_5/Objects/QuestChestBase" },
        },
    },
    {
        name = "Take the Runed Spikes", area = "G1_town", quest = "TreeOfSouls", min = 11, reward = true, unless = has_spikes,
        does = { { "talk", NPC .. "Renly", "Take the Runed Spikes" } },
    },
    {
        name = "Free the Hooded One", area = "G1_4", quest = "TreeOfSouls", min = 3, all = true, unless = mentor_free,
        does = {
            { "click", OBJ .. "1_4/Objects/TreeOfSoulsNailStake1" }, { "click", OBJ .. "1_4/Objects/TreeOfSoulsNailStake2" },
            { "click", OBJ .. "1_4/Objects/TreeOfSoulsNailStake3" }, { "near", OBJ .. "1_4/Objects/TreeOfSoulsNailStake1" },
        },
    },
    {
        name = "Talk to Una", area = "G1_town", quest = "TreeOfSouls", min = 1,
        does = { { "click", NPC .. "UnaHoodedOneInjured" } },
    },
    {
        name = "Clear the roots with Una", area = "G1_6", quest = "ReviveHoodedMentor", min = 6, all = true,
        does = { { "click", OBJ .. "1_6/Objects/SummonAlly" }, { "click", NPC .. "UnaGrimTangleSummon" } },
    },
    {
        name = "Kill Ervig", area = "G1_6", flag = "GrimTangleBossSupportGemAcquired", option = "ervig",
        does = { { "gems" }, { "fight", MON .. "BeehiveBehemoth/FungusBehemoth/FungusBehemoth.ao" }, { "tile", WOODS .. "GrimTangle/feature/BossArena_01.tdt" } },
    },
    { name = "Go through the Grim Tangle", area = "G1_7", quest = "ReviveHoodedMentor", min = 5 },
    {
        name = "Asinia's key", area = "G1_9", flag = "GraveyardKey1Held", unless = has_all_keys,
        does = { { "loot", QUEST .. "GraveyardKey1" }, { "fight", MON .. "WifeMonster/WifeMonster.ao" }, { "tile", WOODS .. "GraveyardDungeons/Feature/TombBoss_ArenaFloor.tdt" } },
    },
    {
        name = "Draven's key", area = "G1_8", flag = "GraveyardKey2Held", unless = has_all_keys,
        does = { { "loot", QUEST .. "GraveyardKey2" }, { "fight", MON .. "HusbandMonster/HusbandMonster.ao" }, { "tile", WOODS .. "GraveyardDungeons/Feature/MausoleumBoss_ArenaFloor.tdt" } },
    },
    {
        name = "Open the Memorial Gate", area = "G1_7", quest = "GraveyardFight", min = 3,
        does = { { "click", OBJ .. "1_7/Objects/GraveyardArenaDoor" }, { "tile", WOODS .. "Graveyard/Feature/walkway_St_thinwall_BossGate_01.tdt" } },
    },
    {
        name = "Fight Lachlann", area = "G1_7", quest = "GraveyardFight", min = 1,
        does = { { "fight", MON .. "BitterGuy/BitterGuyBoss.ao" }, { "tile", WOODS .. "Graveyard/Feature/GraveyardArena.tdt" }, { "follow", "Metadata/NPC/Four_Act1/BitterGuy.ao" } },
    },
    {
        name = "Take Lachlann's ring", area = "G1_7", quest = "ReviveHoodedMentor", min = 3,
        does = {
            { "loot", QUEST .. "RingOfTheCount" }, { "icon", "QuestItem" }, { "fight", MON .. "BitterGuy/BitterGuyBoss.ao" },
            { "tile", WOODS .. "Graveyard/Feature/GraveyardArena.tdt" }, { "follow", "Metadata/NPC/Four_Act1/BitterGuy.ao" },
        },
    },
    {
        name = "Bring the ring to Una", area = "G1_town", quest = "ReviveHoodedMentor", min = 2,
        does = { { "click", NPC .. "UnaHoodedOneInjured" } },
    },
    {
        name = "Witness the revival", area = "G1_town", quest = "ReviveHoodedMentor", min = 1,
        does = { { "click", NPC .. "HoodedMentorInjured" }, { "click", NPC .. "UnaHoodedOneInjured" } },
    },
    {
        name = "Ritual altar", area = "G1_11", flag = "HuntingGroundsSkillGemPickedUp", option = "ritual", ritual = true,
        does = { { "gems" }, { "ritual" }, { "tile", WOODS .. "HuntingGrounds/RitualClearing01.tdt" } },
    },
    {
        name = "Dryadic Ritual", area = "G1_11", flag = "StoneHengeGemAcquired", option = "dryadic",
        does = { { "gems" }, { "fight", MON .. "RootedGuys/RootedGuy04/RootedGuy04Variant01.ao" }, { "tile", WOODS .. "Features_Cairns/GrassHole_01.tdt" } },
    },
    {
        name = "Kill the Crowbell", area = "G1_11", flag = "CrowbellSkillBookUsed", option = "crowbell", use = QUEST .. "CrowbellSkillBook",
        does = {
            { "loot", QUEST .. "CrowbellSkillBook" }, { "blocked", OBJ .. "1_11/Objects/EinharTrapGate2" }, { "fight", MON .. "CrowBell/CrowBell.ao" },
            { "tile", WOODS .. "Features_Cairns/CairnBrecon.tdt" }, { "tile", WOODS .. "Features_Cairns/DolmenDeAzutan_03.tdt" },
        },
    },
    {
        name = "Kill the King in the Mists", area = "G1_12", use = QUEST .. "SpiritDraught1", ritual = true,
        when = function(S)
            local order = S.quest("TheOutcast")
            return order == nil or order >= 2 or not S.flag("SpiritDraught1Used")
        end,
        does = {
            { "loot", QUEST .. "SpiritDraught1" },
            { "altars", OBJ .. "1_12/Objects/CanopyRitualAltar", 3, WOODS .. "Canopy/canopyforcedblank.tdt" },
            { "fight", MON .. "VoodooKing/VoodooKingBoss.ao" }, { "fight", MON .. "VoodooKing/VoodooKingBoss2.ao" }, { "fight", MON .. "VoodooKing/VoodooKingBoss3.ao" },
            { "boss_altar", OBJ .. "1_12/Objects/CanopyBossRitualAltar" }, { "tile", WOODS .. "Canopy/Features/CanopyArena.tdt" },
        },
    },
    {
        name = "Take the charm", area = "G1_town", quest = "TheOutcast", min = 1, reward = charm,
        when = function(S) return charm(S) ~= nil end,
        does = { { "talk", NPC .. "Finn", "Ominous Altars Reward" } },
    },
    {
        name = "Find Una's Lute", area = "G1_13_1", quest = "UnaLute", min = 4, option = "lute",
        does = { { "loot", QUEST .. "Lute" }, { "click", "Metadata/Chests/QuestChests/Una/Lutebox" }, { "tile", WOODS .. "Village/RoadFields/Feature/YurtUna_01.tdt" } },
    },
    {
        name = "Bring the lute to Una", area = "G1_town", quest = "UnaLute", min = 2, option = "lute", reward = true,
        does = { { "talk", NPC .. "UnaAfterHealHoodedMentor", "The Lost Lute Reward" } },
    },
    { name = "Read Una's book", area = "G1_town", quest = "UnaLute", min = 1, option = "lute", use = QUEST .. "UnaSkillBook", does = {} },
    {
        name = "Find Renly's Tools", area = "G1_13_2", quest = "RenlysTools", min = 2, option = "tools", later = leitis_waits,
        does = { { "loot", QUEST .. "CraftingBenchTools" }, { "click", OBJ .. "1_13_2/Objects/BlacksmithChest" }, { "tile", WOODS .. "Village/Blacksmith_Large.tdt" } },
    },
    {
        name = "Bring the tools to Renly", area = "G1_town", quest = "RenlysTools", min = 1, option = "tools", later = leitis_waits,
        does = { { "click", NPC .. "Renly" } },
    },
    {
        name = "Kill the Executioner", area = "G1_13_2", quest = "TheExecutioner", min = 4,
        does = { { "fight", MON .. "GuillotineExecutioner/GuillotineExecutioner.ao" }, { "tile", WOODS .. "Village/Huts/VillageArena_02.tdt" } },
    },
    {
        name = "Free Leitis", area = "G1_13_2", quest = "TheExecutioner", min = 3,
        does = {
            { "click", MON .. "GuillotineExecutioner/Objects/TortureDevice", true }, { "click", MON .. "GuillotineExecutioner/Objects/StageBlocking", true },
            { "tile", WOODS .. "Village/Huts/VillageArena_02.tdt" },
        },
    },
    {
        name = "Talk to Leitis", area = "G1_13_2", quest = "TheExecutioner", min = 2,
        does = { { "click", NPC .. "ExecutionerFemaleNPC", true }, { "tile", WOODS .. "Village/Huts/VillageArena_02.tdt" } },
    },
    {
        name = "Reward from Leitis", area = "G1_town", quest = "TheExecutioner", min = 1, reward = true,
        does = { { "talk", NPC .. "ExecutionerFemaleNPCTown", "The Trail of Corruption Reward" } },
    },
    {
        name = "Gallows", area = "G1_14", flag = "GallowsHangingBodyDropped", option = "gallows",
        does = { { "click", OBJ .. "1_14/Objects/HangingBody" }, { "tile", WOODS .. "Manor/CourtyardFeatures/Gallows_02.tdt" } },
    },
    {
        name = "Kill Candlemass", area = "G1_15", flag = "ManorGargoyleUsed", option = "candlemass", use = QUEST .. "ManorGargoyleDrop",
        does = { { "loot", QUEST .. "ManorGargoyleDrop" }, { "wake", MON .. "Gargoyle/GargoyleBoss/GargoyleGlyph", MON .. "Gargoyle/GargoyleBoss/ManorGargoyleBoss.ao" }, { "fight", MON .. "Gargoyle/GargoyleBoss/ManorGargoyleBoss.ao" }, { "tile", WOODS .. "Manor/Features/Chapel_boss_01.tdt" } },
    },
    {
        name = "Kill Count Geonor", area = "G1_15", quest = "TheIronCount", min = 3, all = true,
        does = {
            { "fight", MON .. "Baron/Phase2/BaronPhase2.ao" }, { "fight", MON .. "Baron/Phase3/BaronPhase3.ao" }, { "fight", MON .. "Baron/Phase2/BaronPhase2Wolf.ao" },
            { "click", OBJ .. "1_15/Objects/BossElevatorTransitionDown" }, { "stairs" }, { "tile", WOODS .. "Manor/Features/ArenaTop_01.tdt" },
            { "tile", WOODS .. "Manor/Interior/Features/ThickWall_StairsDown_Cc_01.tdt" },
        },
    },
    {
        name = "Leave for Act 2", area = "G1_town", quest = "TheIronCount", min = 1,
        does = { { "talk", NPC .. "HoodedMentorAfterIronCount", "Follow the Beast's trail" } },
    },
}

return A
