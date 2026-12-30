local QUEST = "Metadata/Items/QuestItems/Gallows/Act5/"
local NPC = "Metadata/NPC/Four_Act5/"
local OBJ = "Metadata/Terrain/Gallows/Act5/"
local MON = "Metadata/Monsters/"
local SUMMON = "Metadata/MiscellaneousObjects/SummonAllyBase"
local SKULL = "Metadata/Items/QuestItems/Gallows/Act3/SpiritDraught3"
local ELWYN = NPC .. "Elwallian/"
local INNOCENCE = NPC .. "Innocence/"

local MAIN, WHEEL, VERONICA, DEN, BLIGHT = "Act5SiegeOfOriath", "Act5WaterWheel", "Act5TrarthanGladiator", "Act5DenOfPleasure", "Act5BlightedGraveyard"
local CEDRUS, ELWYNIAN, MENTOR = NPC .. "CedrusTown", ELWYN .. "Elwynian", NPC .. "HoodedMentorRampartEncampment"

local A = { act = 5, finish = "Act 5 is finished", start = "G5_1", town = "G5_town", town_flag = "Visited-G5_Town" }

A.links = {
    G5_town = { "G5_1", "G5_2" },
    G5_1 = { "G5_town" },
    G5_2 = { "G5_town", "G5_3_1" },
    G5_3_1 = { "G5_2", "G5_5" },
    G5_4 = { "G5_10", "G5_12" },
    G5_5 = { "G5_3_1", "G5_6", "G5_7" },
    G5_6 = { "G5_5" },
    G5_7 = { "G5_5", "G5_8_1" },
    G5_8_1 = { "G5_7", "G5_9", "G5_8_2" },
    G5_8_2 = { "G5_8_1" },
    G5_9 = { "G5_8_1", "G5_10" },
    G5_10 = { "G5_9", "G5_11", "G5_4" },
    G5_11 = { "G5_10", "G5_12" },
    G5_12 = { "G5_11", "G5_13" },
    G5_13 = { "G5_12", "G5_14" },
    G5_14 = { "G5_13", "G5_15" },
    G5_15 = { "G5_14", "G5_16" },
    G5_16 = { "G5_15" },
}

A.options = {
    { id = "ursea", label = "Ursea, Matron of the Slumborn", reward = "Boss with its own drops" },
    { id = "waterwheel", label = "Restoring the Supply", reward = "Mysterious Vial" },
    { id = "veronica", label = "Dear Veronica", reward = "Book of Specialisation" },
    { id = "blighted", label = "The Blighted", reward = "Gemcrust Skull and a skill gem" },
    { id = "den", label = "Pleasure and Pain", reward = "Book of Specialisation" },
    { id = "doctrine", label = "Twilight Doctrine", reward = "Experience" },
    { id = "bells", label = "Tolling Bells", reward = "Chance, Alchemy and Regal Orbs" },
}

A.levers = {
    G5_15 = { OBJ .. "5_15/Objects/SeaGateLever" },
}

A.ways = {
    ["G5_1>G5_town"] = { { "room", "5_1/Objects/RampartEncampmentEntranceQuestFlag" } },
    ["G5_2>G5_3_1"] = { { "room", "5_2/Objects/CisternExitAudioEvent" } },
    ["G5_3_1>G5_5"] = { { "room", "5_3_1/Objects/PlazaOfPatronsEntranceQuestFlag" } },
    ["G5_5>G5_6"] = { { "room", "5_5/Objects/GladiatorsArenaEntranceQuestFlag" } },
    ["G5_5>G5_7"] = { { "room", "5_5/Objects/EternalPantheonEntranceQuestFlag" } },
    ["G5_8_1>G5_8_2"] = { { "room", "5_8_1/Objects/BlightedCryptEntranceFlag" } },
    ["G5_8_1>G5_9"] = { { "room", "5_8_1/Objects/GardensOfCeciliaEntranceQuestFlag" } },
    ["G5_9>G5_10"] = { { "room", "5_9/Objects/FallenEstatesEntranceQuestFlag" } },
    ["G5_12>G5_13"] = { { "room", "5_12/Objects/CradleOfTheNineEntranceQuestFlag" } },
    ["G5_14>G5_15"] = { { "room", "5_14/Objects/NobleTerracesEntranceQuestFlag" } },
    ["G5_15>G5_16"] = { { "room", "5_15/Objects/SeaGate" } },
}

A.on_way = {
    ["G5_10>G5_11"] = { { "room", "5_10/Objects/EstateOfTheHighTemplarEntranceQuestFlag" } },
    ["G5_10>G5_4"] = { { "click", OBJ .. "5_10/Objects/DenOfPleasureTransition" }, { "room", "5_10/Objects/DenOfPleasureTransition" } },
}

local function room(area, object)
    return { "room", area .. "/Objects/" .. object }
end

local function boss(ao, area, icon)
    return { "fight", MON .. ao }, { "icon", icon }, room(area, "BossRoomMinimapIcon")
end

local function at(quest, ...)
    local wanted = { ... }
    return function(S) return table.find(wanted, S.quest(quest) or -1) ~= nil end
end

local function stage(name, area, min, does, more)
    local step = { name = name, area = area, quest = MAIN, min = min, does = does }
    for k, v in pairs(more or {}) do step[k] = v end
    return step
end

local function town(name, min, does)
    return stage(name, "G5_town", min, does, { reward = true })
end

local function patient(step, ms)
    local does, unless, since = step.does, step.unless, nil
    step.does = function(S)
        since = since or core.get_update_time()
        return type(does) == "function" and does(S) or does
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

local function busts(S)
    local does = {}
    for i = 1, 4 do
        if not S.flag("DominusBustHeldBefore" .. i) then
            does[#does + 1] = { "loot", QUEST .. "DominusBust" .. i }
            does[#does + 1] = { "click", OBJ .. "5_11/Objects/KeyBustDispenser" .. i }
        end
    end
    does[#does + 1] = { "icon", "G5_11_Bust" }
    does[#does + 1] = { "rooms", "5_11/Objects/Key_" }
    return does
end

local rung = {}

local function bells_done(S)
    if (S.quest(MAIN) or 99) <= 4 then return true end
    local told = 0
    for _, bell in ipairs({ "Chance", "Alchemy", "Regal" }) do
        if S.flag("Act5NobleTerraces" .. bell .. "BellUsed") then told += 1 end
    end
    if told == 3 then return true end
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "5_15/Objects/Bell", max_distance = 150 }) or {}) do
        local bell = tostring(e:get_path()):match("/Bell(%u%l+)$")
        local states = bell and e:get_state_machine()
        if states and tonumber(states.used) == 1 then rung[bell] = true end
    end
    if next(rung) == nil then return false end
    for _, bell in ipairs({ "Chance", "Alchemy", "Regal" }) do
        if not rung[bell] and #(core.map.get_icons({ icons = { "G5_15_Bell" .. bell .. "Active" } }) or {}) > 0 then return false end
    end
    return true
end

local function bells(S)
    local clicks, ways = {}, {}
    for _, bell in ipairs({ "Chance", "Alchemy", "Regal" }) do
        if not rung[bell] and not S.flag("Act5NobleTerraces" .. bell .. "BellUsed") then
            clicks[#clicks + 1] = { "click", OBJ .. "5_15/Objects/Bell" .. bell }
            ways[#ways + 1] = { "icon", "G5_15_Bell" .. bell .. "Active" }
            ways[#ways + 1] = room("5_15", "Bell" .. bell)
        end
    end
    return table.move(ways, 1, #ways, #clicks + 1, clicks)
end

local SOCKETS = {}
for i = 1, 4 do SOCKETS[i] = { "click", OBJ .. "5_11/Objects/KeySocket" .. i } end
SOCKETS[5] = { "click", OBJ .. "5_11/Objects/Fireplace" }
SOCKETS[6] = { "near", OBJ .. "5_11/Objects/Fireplace" }
SOCKETS[7] = { "icon", "G5_11_BossActive" }
SOCKETS[8] = room("5_11", "Fireplace")
SOCKETS[9] = room("5_11", "BossRoomMinimapIcon")

local SARCOPHAGUS = OBJ .. "5_13/Objects/CradleSarcophagus"

local function book_open(S)
    return not S.flag("ReadEstatesBedroomBook") and not S.flag("Visited-G5_4") and not S.flag("DenOfPleasureSecretEntranceOpened")
end

local function den_known(S)
    return S.flag("Visited-G5_4") or S.flag("ReadEstatesBedroomBook") or S.flag("DenOfPleasureSecretEntranceOpened")
end

local COVER_CELLS, COVER_MS = 9, 12000
local cover = { id = nil, till = 0 }

A.moves = {
    G5_13 = function(lib)
        local shield = lib.objects(MON .. "EssiePaulius/Objects/NukeOfTheGodsShield")[1]
        local boss = shield and lib.model(MON .. "EssiePaulius/KnightPaulius.ao")[1]
        if not boss or boss:is_targetable() == true then return nil end
        local now, s, b = core.get_update_time(), lib.position(shield), lib.position(boss)
        if cover.id ~= shield:get_id() then cover.id, cover.till = shield:get_id(), now + COVER_MS end
        local far = s and b and lib.dist(s, b) or 0
        if far < 1 or now >= cover.till then return nil end
        local k = COVER_CELLS / far
        local cell = { x = math.floor(s.x + (s.x - b.x) * k + 0.5), y = math.floor(s.y + (s.y - b.y) * k + 0.5) }
        return lib.reachable(cell) and cell or s, "hiding behind the shield of Paulius"
    end,
}

local GENERALS = MON .. "TwilightOrder/"

A.steps = {
    stage("Speak to the Hooded One in the harbour", "G5_1", 72, { { "talk", NPC .. "HoodedMentorHarbour", "Corruption" }, room("5_1", "WharfArrivalAudioEvent") }),
    stage("Free the stranded man", "G5_1", 70, { { "click", OBJ .. "5_1/Objects/CedrusCrossInteract", true }, { "icon", "G5_1_CedrusActive" }, room("5_1", "CedrusCrossInteract") }),
    stage("Speak to Cedrus", "G5_1", 69, { { "click", MON .. "NPC/Cedrus/Cedrus", true }, { "click", OBJ .. "5_1/Objects/CedrusCrossInteract", true }, room("5_1", "CedrusCrossInteract") }),
    stage("Defeat Odyg", "G5_1", 67, { boss("TwilightOrder/TwilightOrderHarbourGuard/HarbourGuardBoss.ao", "5_1", "G5_1_BossActive") }),
    town("Meet Cedrus in the Hideaway", 63, { { "person", "Cedrus" }, { "click", NPC .. "CedrusTownIntro", true, wait = 4000 }, { "click", NPC .. "CedrusTownAfterFirstConvo", true, wait = 4000 }, { "click", CEDRUS, true, wait = 4000 }, { "click", MON .. "NPC/Cedrus/Cedrus", true }, { "stairs" } }),
    town("Speak to the Hooded One", 62, { { "person", "The Hooded One" }, { "talk", MENTOR, "Introduction", wait = 4000 }, { "click", NPC .. "HoodedMentorTownIntro", true, wait = 4000 }, { "click", MENTOR .. "HoodDown", true, wait = 4000 }, { "marker" }, { "stairs" } }),
    {
        name = "Defeat Ursea", area = "G5_2", flag = "SlumsBossDefeated", option = "ursea",
        does = { boss("MidWifeandBaby/Midwife/MidwifePregnant.ao", "5_2", "G5_2_BossActive") },
    },
    {
        name = "Free the Waterwheel", area = "G5_3_1", flag = "A5WaterWheelRestarted", option = "waterwheel",
        does = { { "slay", MON .. "SewersMonsterCockroach/SewerCockroachNest" }, { "icon", "G5_3_1_WaterwheelActive" }, room("5_3_1", "WaterWheelMinimapIcon") },
    },
    stage("Defeat the Vermin Lord", "G5_3_1", 57, { { "seam", "5_3_1/Objects/BossRoomMinimapIcon" }, boss("RatKing/RatKing.ao", "5_3_1", "G5_3_1_BossActive") }),
    {
        name = "Elwynian's reward", area = "G5_town", quest = WHEEL, when = at(WHEEL, 5, 4, 1), min = 0, started = true, option = "waterwheel", reward = true, use = QUEST .. "WaterWheelVial",
        does = { { "talk", ELWYNIAN, "Restoring the Supply Reward", wait = 4000 }, { "marker" }, { "stairs" } },
    },
    {
        name = "Speak to Cedrus in the Plaza", area = "G5_5", quest = VERONICA, min = 11, option = "veronica",
        does = { { "talk", NPC .. "CedrusPlazaOfPatrons", "The Cyclops of Trarthus" }, { "click", OBJ .. "5_5/Objects/SummonAlly" }, { "click", SUMMON }, room("5_5", "SummonAlly") },
    },
    {
        name = "Defeat Thrax", area = "G5_6", quest = VERONICA, min = 6, option = "veronica",
        does = {
            { "loot", QUEST .. "CyclopsBossDrop" }, { "fight", MON .. "CyclopsMiniBoss/CyclopsMiniBoss.ao", foot = true }, { "click", OBJ .. "5_6/Objects/BossElevatorTransitionUp" },
            { "icon", "G5_6_BossActive" }, room("5_6", "BossRoomMinimapIcon"), room("5_6", "BossElevatorTransition"),
        },
    },
    {
        name = "Bring Veronica to Cedrus", area = "G5_town", quest = VERONICA, min = 1, started = true, option = "veronica", reward = true, use = QUEST .. "CyclopsBossSkillBook",
        does = { { "talk", CEDRUS, "Dear Veronica Reward", wait = 4000 }, { "marker" }, { "stairs" } },
    },
    stage("Reach the Temple of Innocence", "G5_7", 51, { { "click", OBJ .. "5_7/Objects/SummonAlly" }, { "click", SUMMON }, { "icon", "G5_7_InnocenceActive" }, room("5_7", "SummonAlly"), room("5_7", "InnocenceTempleMinimapIcon") }),
    stage("Follow Cedrus and the Hooded One", "G5_7", 50, { { "click", INNOCENCE .. "InnocenceTemple" }, { "near", NPC .. "HoodedMentorPantheon", near = 4 }, { "near", NPC .. "CedrusPantheon", near = 4 }, room("5_7", "InnocenceTempleDoor") }),
    stage("Speak to Innocence", "G5_7", 49, { { "click", INNOCENCE .. "InnocenceTemple", true }, room("5_7", "InnocenceTempleMinimapIcon") }),
    {
        name = "Speak to Elwynian in the crypt", area = "G5_8_2", quest = BLIGHT, min = 10, option = "blighted",
        does = { { "talk", ELWYN .. "ElwynianBlightedCryptSummon", "Blighted Crypt" }, { "click", OBJ .. "5_8_2/Objects/SummonAlly" }, { "click", SUMMON }, room("5_8_2", "SummonAlly") },
    },
    {
        name = "Destroy the Heart of the Blight", area = "G5_8_2", quest = BLIGHT, min = 4, started = true, option = "blighted", use = SKULL,
        does = { { "loot", SKULL }, { "trial", OBJ .. "5_8_2/Objects/BossRoomMinimapIcon" }, { "fight", "Metadata/Terrain/Oriath/OriathCrypt/Feature/BlightCore01.ao" }, { "icon", "G5_8_2_BossActive" }, room("5_8_2", "BossRoomMinimapIcon") },
    },
    {
        name = "Elwynian's reward for the crypt", area = "G5_8_2", quest = BLIGHT, min = 1, started = true, option = "blighted", reward = true, use = SKULL,
        does = { { "talk", ELWYN .. "ElwynianBlightedCryptPostfight", "The Blighted Reward" }, room("5_8_2", "BossRoomMinimapIcon") },
    },
    stage("Cross the Hallowed Tombs", "G5_9", 46, {}),
    stage("Cross the Gardens of Cecilia", "G5_10", 44, {}),
    patient({
        name = "Find the Den of Pleasure", area = "G5_10", when = book_open, option = "den",
        does = { { "click", OBJ .. "5_10/Objects/Landmark_BedroomBook" }, room("5_10", "Landmark_BedroomBook"), room("5_10", "DenOfPleasureTransition"), { "click", OBJ .. "5_10/Objects/DenOfPleasureTransition" } },
    }, 1200000),
    {
        name = "Defeat Armando", area = "G5_4", quest = DEN, min = 1, when = den_known, option = "den", use = QUEST .. "DwarvenPipeBossSkillBook",
        does = { { "loot", QUEST .. "DwarvenPipeBossSkillBook" }, boss("DwarvenPipeCaster/DwarvenPipeCaster.ao", "5_4", "G5_4_BossActive") },
    },
    stage("Reach the sealed gate", "G5_10", 42, { { "click", OBJ .. "5_10/Objects/SummonAlly" }, { "click", SUMMON }, { "icon", "G5_10_GateActive" }, room("5_10", "SummonAlly"), room("5_10", "GateRoomMinimapIcon") }),
    stage("Speak to Cedrus at the gate", "G5_10", 41, { { "talk", NPC .. "CedrusEstates", "Another Way In" }, room("5_10", "SummonAlly") }),
    stage("Speak to Elwynian in the Estate", "G5_11", 38, { { "talk", ELWYN .. "ElwynianDominusSummon", "Hidden Passage" } }),
    stage("Find the four busts", "G5_11", 34, busts),
    stage("Place the busts", "G5_11", 32, SOCKETS),
    stage("Defeat Siro", "G5_11", 31, { boss("GemlingPetMiniboss/GemlingPetMiniboss.ao", "5_11", "G5_11_BossActive") }),
    stage("Cross the Undercroft", "G5_13", 28, {}),
    stage("Summon Cedrus in the Cradle", "G5_13", 26, { { "click", OBJ .. "5_13/Objects/SummonAlly" }, { "click", SUMMON }, room("5_13", "SummonAlly"), { "stairs" } }),
    stage("Speak to Cedrus in the Cradle", "G5_13", 25, { { "talk", NPC .. "CedrusCradleOfTheNine", "The Cradle" }, room("5_13", "SummonAlly") }),
    patient({
        name = "Read the Twilight Doctrine", area = "G5_13", flag = "Act5CradleLibraryScrollUsed", option = "doctrine", when = function(S) return (S.quest(MAIN) or 0) >= 24 end, use = QUEST .. "CradleScroll",
        does = { { "loot", QUEST .. "CradleScroll" }, { "click", OBJ .. "5_13/Objects/LibraryScrollChest" }, { "icon", "G5_13_LibraryActive" }, room("5_13", "LibraryScrollChest") },
    }, 600000),
    stage("Find the Choosing Ceremony", "G5_13", 22, { { "near", SARCOPHAGUS, near = 5 }, { "icon", "G5_13_BossActive" }, room("5_13", "CradleSarcophagus"), room("5_13", "BossRoomMinimapIcon"), { "stairs" } }),
    stage("Speak to Essie", "G5_13", 21, { { "click", MON .. "EssiePaulius/EssiePaulius_Essie", true }, { "near", SARCOPHAGUS, near = 5 }, room("5_13", "CradleSarcophagus") }),
    stage("Defeat Paulius", "G5_13", 20, { boss("EssiePaulius/KnightPaulius.ao", "5_13", "G5_13_BossActive") }),
    stage("Look at the sarcophagus", "G5_13", 19, { { "click", SARCOPHAGUS, true }, room("5_13", "CradleSarcophagus") }),
    stage("Speak to Innocence at the sarcophagus", "G5_13", 18, { { "talk", INNOCENCE .. "InnocenceCradle", "Our Duty" }, { "near", SARCOPHAGUS } }),
    stage("Watch the Transference", "G5_13", 17, { { "near", INNOCENCE .. "InnocenceCradle" }, { "near", SARCOPHAGUS } }),
    stage("Let the Hooded One help", "G5_13", 16, { { "talk", NPC .. "HoodedMentorCradle", "Sacrifice" }, { "near", SARCOPHAGUS } }),
    stage("Speak to Innocence once more", "G5_13", 15, { { "person", "Innocence" }, { "click", INNOCENCE .. "InnocenceCradleMortal", true, wait = 4000 }, { "click", INNOCENCE .. "InnocenceCradle", true, wait = 4000 }, { "near", SARCOPHAGUS } }),
    stage("Defeat Nero", "G5_14", 12, { boss("TwilightOrder/TwilightOrderHighPriest/TwilightOrderHighPriest.ao", "5_14", "G5_14_BossActive") }),
    stage("Watch Lumerius' speech", "G5_15", 8, { { "fight", MON .. "TwilightOrder/TwilightOrderTenderizer/TwilightOrderTenderizer.ao" }, { "near", OBJ .. "5_15/Objects/LumeriusDomes" }, { "icon", "G5_15_BossActive" }, room("5_15", "BossRoomMinimapIcon") }),
    stage("Defeat Magnus", "G5_15", 7, { boss("TwilightOrder/TwilightOrderTenderizer/TwilightOrderTenderizer.ao", "5_15", "G5_15_BossActive") }),
    patient({
        name = "Tolling Bells", area = "G5_15", flag = "Act5NobleTerracesBellsComplete", option = "bells",
        does = bells, unless = bells_done,
    }, 420000),
    stage("Open the Sea Gate", "G5_15", 6, { { "click", OBJ .. "5_15/Objects/SeaGateLever" }, room("5_15", "SeaGateLever") }),
    stage("Speak to the Hooded One in the square", "G5_16", 4, { { "talk", NPC .. "HoodedMentorSquare", "Facing the Beast" }, { "click", ELWYN .. "ElwynianSquare" }, room("5_16", "HoodedOne") }),
    stage("Defeat Lumerius", "G5_16", 2, { { "fight", GENERALS .. "TwilightOrderSoldiers/TwilightOrderGuardSquareMiniboss.ao" }, { "fight", GENERALS .. "TwilightOrderExcavationOverlord/TwilightOrderOverlordSquareMiniboss.ao" }, { "doorstep", "5_16/Objects/ArenaMiddle", "5_16/Objects/LumeriusBossFightTavakaiDefenceLocation", 54 }, boss("Domerius/Domerius.ao", "5_16", "G5_16_BossActive") }),
    patient({
        name = "Take Lumerius' loot", area = "G5_16", flag = "LumeriusLootSeen", when = function(S) return S.flag("Act5BossDefeated") end, reward = true,
        does = { { "talk", NPC .. "LumeriusLootCache", "Lumerius's Loot" }, { "near", OBJ .. "5_16/Objects/ArenaMiddle" } },
    }, 60000),
    stage("Leave for Act 6", "G5_16", 1, { { "talk", NPC .. "HoodedMentorLumeriusSummon", "Slay the Beast" }, { "click", SUMMON }, { "near", OBJ .. "5_16/Objects/ArenaMiddle" }, room("5_16", "ArenaMiddle") }),
}

return A
