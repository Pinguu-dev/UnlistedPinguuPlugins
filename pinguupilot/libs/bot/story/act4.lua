local QUEST = "Metadata/Items/QuestItems/Gallows/Act4/"
local NPC = "Metadata/NPC/Four_Act4/"
local OBJ = "Metadata/Terrain/Gallows/Act4/"
local ISLE = "Metadata/Terrain/Islands/Tiles/"
local MON = "Metadata/Monsters/"
local SUMMON = "Metadata/MiscellaneousObjects/SummonAllyBase"
local OVERLORD = MON .. "TwilightOrder/TwilightOrderExcavationOverlord/"
local CHIEF = MON .. "KaruiChieftain/"

local CREW = NPC .. "LilyRothsCrew/"
local MAKORU, MAKORU_LATE, RHODRI = CREW .. "BoatCaptainFemale", CREW .. "BoatCaptainFemaleTavakaiDefeated", CREW .. "LilyRothsCrewBrawnTownCaptain"
local MENTOR = NPC .. "HoodedMentorKingsmarch"
local DANNIG, TUJEN = NPC .. "Expedition/Dannig", NPC .. "Expedition/Tujen"
local KAIMANA, KAIMANA_TOWN = NPC .. "KaruiMedicineWoman", NPC .. "KaruiMedicineWomanKingsmarch"
local ELDER, NAVALI = NPC .. "KaruiElder", NPC .. "NavaliHallsOfTheDead"
local FREYA = MON .. "DeliriumEncounter/LilyRothMum"
local MAIN, MISTS, ELDERS, MEDICINE = "FindTheSpearPieces", "Act4DeliriumUnlock", "Act4KaruiElder", "Act4RescueMedicineWoman"
local ALL_PIECES = "Act4WeaponPiecesObtained3"

local A = { act = 4, finish = "Act 4 is finished", start = "G4_Town", town = "G4_town", town_flag = "Visited-G4_Town" }

A.ship = {
    captains = { MAKORU, MAKORU_LATE, RHODRI }, words = "Set Sail",
    deck = ISLE .. "KalguurShip/KalguurShip_Town_01_ghost.tdt", blocker = OBJ .. "4_town/Objects/BoatBlocker",
}

A.links = {
    G4_town = { "G4_1_1", "G4_2_1", "G4_3_1", "G4_4_1", "G4_5_1", "G4_7", "G4_8a", "G4_8b", "G4_11_1a", "G4_11_1b" },
    G4_1_1 = { "G4_town", "G4_1_2" },
    G4_1_2 = { "G4_1_1" },
    G4_2_1 = { "G4_town", "G4_2_2" },
    G4_2_2 = { "G4_2_1" },
    G4_3_1 = { "G4_town", "G4_3_2" },
    G4_3_2 = { "G4_3_1" },
    G4_4_1 = { "G4_town", "G4_4_2" },
    G4_4_2 = { "G4_4_1", "G4_4_3" },
    G4_4_3 = { "G4_4_2" },
    G4_5_1 = { "G4_town", "G4_5_2" },
    G4_5_2 = { "G4_5_1" },
    G4_7 = { "G4_town" },
    G4_8a = { "G4_town" },
    G4_8b = { "G4_town", "G4_10" },
    G4_10 = { "G4_8b" },
    G4_11_1a = { "G4_town" },
    G4_11_1b = { "G4_town", "G4_11_2" },
    G4_11_2 = { "G4_11_1b" },
}

A.options = {
    { id = "doomed", label = "Doomed Mine", reward = "Lesser Jeweller's Orb" },
    { id = "blindbeast", label = "The Blind Beast", reward = "Blank Greater Rune" },
    { id = "runeseeker", label = "The Runeseeker", reward = "Map pieces on the way are brought to Dannig, Plunder's Point is up to you" },
    { id = "mists", label = "Dark Mists", reward = "Mist-shrouded Tome and a skill gem" },
    { id = "medicine", label = "Tribal Medicine", reward = "Lesson of your choice" },
    { id = "ancestors", label = "Trial of the Ancestors", reward = "Tattoo of Hinekora" },
    { id = "tribes", label = "Tribe Tests", reward = "Three tattoos of your choice" },
    { id = "justice", label = "Goddess of Justice", reward = "30% more life or mana from flasks" },
    { id = "prisoner", label = "The Prisoner", reward = "One more island boss" },
    { id = "goldbells", label = "Golden Bells", reward = "Regal and Exalted Orb" },
}

A.lessons = {
    { id = "kaom", label = "Kaom", item = QUEST .. "KaomTotem" },
    { id = "rakiata", label = "Rakiata", item = QUEST .. "RakiataTotem" },
}

A.blessings = { { id = "life", label = "30% more life from flasks" }, { id = "mana", label = "30% more mana from flasks" } }

A.tribes = {
    {
        key = "tawhoa", name = "Tawhoa", quest = "HallsOfTheDeadBlankTattoo1", started = "G4_4_2_TawhoasTrialStarted", icon = "G4_4_2_Encounter_ValakoTribeActive",
        controller = OBJ .. "4_4_2/Objects/ArenaController_Fight_01", blank = QUEST .. "BlankTattoo1",
        rows = { { id = "resistance", label = "Lightning resistance", item = QUEST .. "Tattoo1_2" }, { id = "attribute", label = "Dexterity", item = QUEST .. "Tattoo1" } },
    },
    {
        key = "tasalio", name = "Tasalio", quest = "HallsOfTheDeadBlankTattoo2", started = "G4_4_2_TasaliosTrialStarted", icon = "G4_4_2_Encounter_TasalioTribeActive",
        controller = OBJ .. "4_4_2/Objects/ArenaController_Fight_02", blank = QUEST .. "BlankTattoo2",
        rows = { { id = "resistance", label = "Cold resistance", item = QUEST .. "Tattoo2_2" }, { id = "attribute", label = "Intelligence", item = QUEST .. "Tattoo2" } },
    },
    {
        key = "ngamahu", name = "Ngamahu", quest = "HallsOfTheDeadBlankTattoo3", started = "G4_4_2_NgakamusTrialStarted", icon = "G4_4_2_Encounter_NgamahuTribeActive",
        controller = OBJ .. "4_4_2/Objects/ArenaController_Fight_03", blank = QUEST .. "BlankTattoo3",
        rows = { { id = "resistance", label = "Fire resistance", item = QUEST .. "Tattoo3_2" }, { id = "attribute", label = "Strength", item = QUEST .. "Tattoo3" } },
    },
}

A.picks = {
    { key = "lesson", rows = A.lessons, label = "Lesson of", detail = "Kaimana's reward for the Shark Fin" },
    { key = "blessing", rows = A.blessings, label = "Goddess of Justice", detail = "Permanent blessing from the prison chapel" },
}
for _, t in ipairs(A.tribes) do A.picks[#A.picks + 1] = { key = t.key, rows = t.rows, label = t.name .. "'s tattoo", detail = "Reward for " .. t.name .. "'s Test" } end

local function picked(rows, key)
    return function(S)
        for _, r in ipairs(rows) do
            if r.id == S.cfg[key] then return r.item end
        end
        return rows[1].item
    end
end

local function items_of(rows)
    local out = {}
    for i, r in ipairs(rows) do out[i] = r.item end
    return out
end

local function at(quest, ...)
    local wanted = { ... }
    return function(S) return table.find(wanted, S.quest(quest) or -1) ~= nil end
end

local function town(name, message, does, more)
    local step = { name = name, area = "G4_town", quest = MAIN, min = message, reward = true, does = does }
    for k, v in pairs(more or {}) do step[k] = v end
    return step
end

local function pending(name, offer, option)
    return { name = name, area = "G4_town", option = option, reward = true, when = function(S) return S.pending(offer) ~= nil end, does = { { "pending", offer } } }
end

local CHIEFTAIN_HIDDEN_MS = 10000
local CHIEFTAIN_WAIT_MS = 45000
local CHIEFTAIN_SEEN_MS = 3000
local chieftain = { since = nil, goal = nil, till = 0 }
local WITNESS_MS, WITNESS_MAX_MS = 75000, 300000
local BOSS_ROOMS = { G4_3_2 = "4_3_2/Objects/SirenBossRoomMinimapIcon", G4_1_2 = "4_1_2/Objects/BossRoomMinimapIcon" }

local function waited(since, place, S)
    local ms = since and core.get_update_time() - since or 0
    return ms > WITNESS_MAX_MS or ms > WITNESS_MS and S.flag("Act4HoodedMentorSummoned" .. place) == true
end

local function witness(area, place, where, seen, fight, tile)
    local since = nil
    local list = { { "click", SUMMON }, { "click", NPC .. "HoodedMentor" .. place .. "Summon", true }, fight, tile }
    if BOSS_ROOMS[area] then list[5] = { "room", BOSS_ROOMS[area] } end
    return {
        name = "Watch the Hooded One " .. where, area = area, flag = seen,
        unless = function(S) return S.flag(ALL_PIECES) or waited(since, place, S) end,
        does = function()
            since = since or core.get_update_time()
            return list
        end,
    }
end

local CAGE, CAGED_ELDER = OBJ .. "4_1_2/Objects/KaruiElderCage", NPC .. "KaruiElderTrappedVolcanicWarrens"
local DANNIG_MS = 40000
local handing = { since = nil }

local function map_piece_in_town(S)
    local area = core.object_manager.get_current_area()
    if not area or area:get_id() ~= "G4_town" then
        handing.since = nil
        return false
    end
    if handing.since and core.get_update_time() - handing.since > DANNIG_MS then return false end
    for i = 1, 4 do
        if S.flag("Act4MapFragment" .. i .. "Held") and not S.flag("Act4MapFragment" .. i .. "Used") then return true end
    end
    return false
end

local function to_dannig()
    handing.since = handing.since or core.get_update_time()
    return { { "click", DANNIG, true } }
end

local NO_SHOW_MS = 30000
local watch = { since = nil }

local function in_warrens()
    local area = core.object_manager.get_current_area()
    return area ~= nil and area:get_id() == "G4_1_2"
end

local function krutog_piece_skipped(S)
    if S.flag(ALL_PIECES) then return true end
    if S.flag("Act4HoodedMentorSummonedVolcanicWarrens") then return false end
    if S.flag("Act4SirenHoodedMentorSeenBefore") and S.flag("Act4PrisonerHoodedMentorSeenBefore") then return false end
    if not in_warrens() then
        watch.since = nil
        return true
    end
    if not watch.since or core.get_update_time() - watch.since < NO_SHOW_MS then return false end
    if not watch.told then
        watch.told = true
        core.log("Bot: story: the Hooded One does not come after Krutog, moving on, three of the four weapon pieces are enough")
    end
    return true
end

local function after_cage(step)
    local rest = step.does()
    step.unless = krutog_piece_skipped
    step.does = function(S)
        watch.since = watch.since or core.get_update_time()
        local order = S.quest(ELDERS)
        if order == 22 then return { { "click", CAGE }, rest[1], rest[2], rest[3], rest[4] } end
        if order == 21 then return { { "click", CAGED_ELDER }, rest[1], rest[2], rest[3], rest[4] } end
        return rest
    end
    return step
end

local SHRIKE = { { "fight", MON .. "Bird2/MutantBird2.ao" }, { "tile", ISLE .. "Island/ShrikeIsland/ShrikeIslandArena.tdt" } }
local KRUTOG = { { "fight", MON .. "Goblins/GoblinGiantBoss/GoblinGiantBoss.ao" }, { "icon", "VolcanicWarrensBossActive" }, { "tile", ISLE .. "CoralDungeon/Features/GoblinCaveArena/GoblinCaveArena_01.tdt" } }
local SIREN = { { "fight", MON .. "SirenMonster/SirenMonsterA.ao" }, { "tile", ISLE .. "CoralDungeon/Features/SirenDonut_01.tdt" } }
local PRISON = {
    { "ballista", OBJ .. "4_5_2/Objects/PrisonerBossArenaBallistaButton", MON .. "PrisonerMonsterBoss/PrisonerMonsterBoss.ao" }, { "fight", MON .. "PrisonerMonsterBoss/PrisonerMonsterBoss.ao" },
    { "click", OBJ .. "4_5_2/Objects/PrisonBossDoorLeverFinal" }, { "click", OBJ .. "4_5_2/Objects/PrisonBossDoorLever" },
    { "tile", ISLE .. "Prison/Features/LowerPrison/PrisonerArena01.tdt" },
}
local FREYA_TILE = { "tile", ISLE .. "Island/Features/Features2/Karui_Prison_01.tdt" }
local CHAPEL = { "tile", ISLE .. "Prison/Features/dungeon_prison_chapel_01.tdt" }
local BARRIER = { "barrier", OBJ .. "4_4_1/Objects/ArenaSpiritBarrier" }
local BENEDICTUS = {
    { "fight", OVERLORD .. "TwilightOrderExcavationOverlord.ao" }, { "tile", ISLE .. "TwilightIsland/PrecursorRuins/Arena/BossArena_Forge_PCR_01.tdt" },
    { "icon", "G4_10_BossActive" }, { "near", OVERLORD .. "Objects/BossRoomMinimapIcon" },
}

local FORAEL = MON .. "NecromancerRemakeBook/SpinedNecromancerChapel"

local function chapel(S)
    if S.flag("Act4PrisonKeyHeld") then return { { "click", OBJ .. "4_5_2/Objects/JusticeDoorLocked", true }, CHAPEL } end
    return { { "loot", QUEST .. "PrisonKey" }, { "hunt" }, { "near", FORAEL }, { "room", "4_5_1/Objects/NecromancerPackRarityOnKill" } }
end

local function no_scale(S)
    return S.flag("Act4PrisonKeyUsed") and not S.flag("GoddessOfJusticePoweredReceivedBefore") and not S.flag("JusticeScaleActive1") and not S.flag("JusticeScaleActive2")
end

local function no_rune(S)
    return not (S.flag("GreaterRuneBlankQuestHeld") or S.flag("GreaterRuneBlankQuestUsed") or S.flag("G4_1_1BlindBeastGreaterBlankRunePickedUp"))
end

local function no_fin(S)
    local order = S.quest(MEDICINE)
    return (order == nil or order >= 9) and not S.flag("GreatWhiteOneDropHeld") and not S.flag("Act4MedicineWomanSharkFinTurnedIn")
end

local function village_open(S)
    local order = S.quest(MEDICINE)
    return order ~= nil and order > 0 and order < 9 and order ~= 6 and order ~= 5 and order ~= 3 and not S.flag("ExcavationHoodedMentorWeaponForged")
end

local function at_kaimana(S)
    local does = { { "talk", KAIMANA, "Tribal Medicine Reward" } }
    if not S.flag("Act4TavakaiMaraeIntroductionSeen") then does[2] = { "click", NPC .. "KaruiWarshipCaptainMarae", true } end
    does[#does + 1] = { "click", KAIMANA .. "Marae", true }
    return does
end

local METTLE = {
    { flag = "EyeOfHinekoraKaomTrialSuccess", controller = OBJ .. "4_4_1/Objects/ArenaController_Kaom", icon = "G4_4_1TrialKaomActive" },
    { flag = "EyeOfHinekoraMaataTrialSuccess", controller = OBJ .. "4_4_1/Objects/ArenaController_Kiloava", icon = "G4_4_1TrialMaataActive" },
    { flag = "EyeOfHinekoraRakiataTrialSuccess", controller = OBJ .. "4_4_1/Objects/ArenaController_Rakiata", icon = "G4_4_1TrialRakiataActive" },
}

local function tests_of_mettle(S)
    local open = {}
    for _, t in ipairs(METTLE) do
        if not S.flag(t.flag) then open[#open + 1] = t end
    end
    local does = {}
    for _, t in ipairs(open) do does[#does + 1] = { "trial", t.controller } end
    does[#does + 1] = BARRIER
    for _, t in ipairs(open) do does[#does + 1] = { "near", t.controller } end
    for _, t in ipairs(open) do does[#does + 1] = { "icon", t.icon } end
    does[#does + 1] = { "tile", ISLE .. "CoralDungeon/Fill_01_forcedblank.tdt" }
    return does
end

local FORGED = { { "click", NPC .. "4_10/HoodedMentorDigsite", true }, BENEDICTUS[2] }
local FORGE = {
    { "fight", BENEDICTUS[1][2] }, { "after", OBJ .. "4_12/Objects/AssembleTrigger", OBJ .. "4_12/Objects/PrecursorForgeZoom" },
    { "pass", OBJ .. "4_12/Objects/TunnelPlatform" }, { "pass", OBJ .. "4_12/Objects/WalkZoneStart" }, { "click", NPC .. "4_10/HoodedMentorDigsite" },
    { "near", OBJ .. "4_12/Objects/AssembleTrigger", near = 3 }, { "near", OBJ .. "4_12/Objects/PrecursorForgeZoom", near = 3 }, { "near", OBJ .. "4_12/Objects/PrecursorForge" },
    { "click", NPC .. "4_10/HoodedMentorDigsite", true }, BENEDICTUS[2],
}

local function forge(S)
    return S.quest(MAIN) == 12 and FORGED or FORGE
end

A.passing = {}
for i = 1, 4 do
    A.passing[i] = { option = "runeseeker", name = "Take the treasure map piece", path = "Metadata/Chests/QuestChests/IslandMap/IslandMapFragment0" .. i, item = QUEST .. "MapFragment" .. i }
end

A.levers = {
    G4_5_1 = { OBJ .. "4_5_1/Objects/PrisonLever" },
    G4_5_2 = { OBJ .. "4_5_2/Objects/PrisonBossDoorLever", OBJ .. "4_5_2/Objects/PrisonBossDoorLeverFinal" },
}

A.on_way = {
    ["G4_4_2>G4_4_3"] = {
        { "click", OBJ .. "4_4_2/Objects/AncestorPortal" }, { "click", OBJ .. "4_4_2/Objects/BodyTransition" }, { "near", OBJ .. "4_4_2/Objects/AncestorPortal" }, BARRIER,
        { "tile", ISLE .. "HallsOfTheDead/Features/Sinkhole/Sinkhole_Quarter_BridgeDown_01.tdt" },
    },
    ["G4_5_1>G4_5_2"] = { { "tile", ISLE .. "Prison/Features/dungeon_prison_entrance_down_v01_01.tdt" } },
}

local function lerp(a, b, k)
    return { x = a.x + (b.x - a.x) * k, y = a.y + (b.y - a.y) * k }
end

A.moves = {
    G4_10 = function(lib)
        local boss = lib.model(OVERLORD .. "TwilightOrderExcavationOverlord.ao")[1]
        local anim = boss and boss:get_animation()
        if type(anim) ~= "table" then return nil end
        local at_s, p = anim.position_s or 0, lib.position(boss)
        local middle = lib.first(OVERLORD .. "Objects/ArenaMiddle")
        if anim.name == "pillar_destruction_01" then return middle, "going to the middle, the pillars break" end
        if anim.name ~= "wall_escape_01" or not p then return nil end
        if at_s <= 5.687 then return p, "following Benedictus through the wall" end
        if at_s > 12.106 then return nil end
        local one, two = lib.first(OVERLORD .. "Objects/MazeSpawnMarkerStart1"), lib.first(OVERLORD .. "Objects/MazeSpawnMarkerStart2")
        local note = "running through the maze"
        if one and two and lib.dist(one, p) < 10 then return lerp(one, two, 1.1), note end
        if one and two and lib.dist(two, p) < 10 then return lerp(two, one, 1.1), note end
        if middle and (one or two) and lib.dist(middle, p) < 10 then return lerp(middle, one or two, 1.1), note end
        return nil
    end,
    G4_11_2 = function(lib)
        local forest = lib.first(CHIEF .. "objects/KaruiCaptainBossGodPlantGround")
        if forest then return forest, "standing in the forest" end
        local boss = nil
        for _, form in ipairs({ "KaruiChieftainT3.ao", "KaruiChieftainT2.ao", "KaruiChieftainT1.ao" }) do boss = boss or lib.model(CHIEF .. form)[1] end
        local now, hidden, seen = core.get_update_time(), boss ~= nil, false
        for _, form in ipairs({ "KaruiChieftainT3.ao", "KaruiChieftainT2.ao", "KaruiChieftainT1.ao" }) do
            for _, e in ipairs(lib.model(CHIEF .. form)) do
                local gone = e:has_buff("hidden_monster") == true
                hidden = hidden and gone
                seen = seen or not gone
            end
        end
        chieftain.since = hidden and (chieftain.since or now) or nil
        chieftain.seen = seen and (chieftain.seen or now) or nil
        if seen and now - chieftain.seen > CHIEFTAIN_SEEN_MS then chieftain.goal, chieftain.over = nil, false end
        if chieftain.goal and now >= chieftain.till then chieftain.goal, chieftain.over = nil, true end
        if not chieftain.over and (chieftain.goal or hidden and now - chieftain.since > CHIEFTAIN_HIDDEN_MS) then
            local far, fy = chieftain.goal, chieftain.goal and chieftain.goal.y or -math.huge
            for _, e in ipairs(lib.objects(CHIEF .. "objects/KaruiCaptainBossPhase2PathMarker")) do
                local at = lib.position(e)
                if at and at.y > fy and lib.reachable(at) then far, fy = { x = at.x, y = at.y }, at.y end
            end
            if far then
                if far ~= chieftain.goal then
                    chieftain.goal, chieftain.till = far, now + CHIEFTAIN_WAIT_MS
                    core.log(string.format("Bot: story: following Tavakai outside to %.0f,%.0f", far.x, far.y))
                end
                return far, "following Tavakai outside"
            end
        end
        local p = boss and lib.position(boss)
        if not p or lib.reachable(p) then return nil end
        for _, door in ipairs(lib.objects(CHIEF .. "objects/KaruiCaptainBossDoorSmash")) do
            for _, field in ipairs(lib.objects("Metadata/MiscellaneousObjects/BossForceFieldDoor")) do
                local a, b, wall = lib.position(door), lib.position(field), field:get_blockage()
                if a and b and wall and wall.enabled and lib.dist(a, b) < 10 then return b, "waiting at the door for Tavakai" end
            end
        end
        return nil
    end,
}

local TAVAKAI = {
    { "fight", CHIEF .. "KaruiChieftainT3.ao" }, { "fight", CHIEF .. "KaruiChieftainT2.ao" }, { "fight", CHIEF .. "KaruiChieftainT1.ao" },
    { "icon", "G4_11_2_BossActive" }, { "tile", ISLE .. "BloodFever/Features/ArenaCombined/ArenaCombined_01.tdt" },
}

A.steps = {
    town("Speak to Doryani", 57, { { "click", NPC .. "DoryaniTownKingsmarchIntro", true } }),
    town("Meet Alva in Kingsmarch", 55, { { "click", NPC .. "AlvaKingsmarchIntroOverBridge", true }, { "click", NPC .. "AlvaKingsmarchIntro", true } }),
    town("Take the Boat Charter from Rog", 54, { { "talk", NPC .. "Expedition/RogKingsmarchIntro", "Take Boat Charter" } }, { reward = function() return QUEST .. "BoatCharter" end }),
    town("Hire Makoru's ship", 53, { { "click", MAKORU, true }, { "tile", A.ship.deck }, { "near", A.ship.blocker } }),
    { name = "Kill the Scourge of the Skies", area = "G4_7", quest = "Act4ScourgeSkies", min = 1, does = SHRIKE },
    witness("G4_7", "ShrikeIsland", "on Shrike Island", "Act4ShrikeIslandHoodedMentorSeenBefore", SHRIKE[1], SHRIKE[2]),
    {
        name = "Doomed Mine", area = "G4_1_1", flag = "G4_1_1DelveSiteJewellersOrbPickedUp", option = "doomed",
        does = {
            { "loot", "Metadata/Items/Currency/CurrencyAddSkillGemSocket3" }, { "click", OBJ .. "4_1_1/Objects/Landmark_Chest" }, { "icon", "IsleOfKinDelveRoomLandmarkActive" },
            { "tile", ISLE .. "Island/Volcano/FailedDelveHub_01.tdt" },
        },
    },
    { name = "Bring the map piece to Dannig", area = "G4_town", when = map_piece_in_town, option = "runeseeker", does = to_dannig },
    {
        name = "Kill the Blind Beast", area = "G4_1_1", when = no_rune, option = "blindbeast", use = QUEST .. "BlindBeastSkillBook",
        does = {
            { "loot", QUEST .. "BlindBeastSkillBook" }, { "loot", "Metadata/Items/QuestItems/SoulCores/GreaterRuneBlankQuest" }, { "fight", MON .. "Goblins/Beast/GoblinBeast.ao" },
            { "icon", "IsleOfKinBossActive" }, { "near", MON .. "Goblins/Beast/BossRoomMinimapIcon" }, { "tile", ISLE .. "Island/Volcano/Goblins/Features/GoblinTownArena_01.tdt" },
        },
    },
    { name = "Kill Krutog", area = "G4_1_2", quest = "Act4KillGoblinGiant", min = 1, does = KRUTOG },
    {
        name = "Free the caged Elder", area = "G4_1_2", quest = ELDERS, min = 22, started = true, option = "ancestors",
        does = { { "click", CAGE }, { "near", CAGE }, KRUTOG[3] },
    },
    after_cage(witness("G4_1_2", "VolcanicWarrens", "in the Warrens", "Act4VolcanicWarrensHoodedMentorSeenBefore", KRUTOG[1], KRUTOG[3])),
    {
        name = "Speak to the freed Elder", area = "G4_1_2", quest = ELDERS, min = 21, started = true, option = "ancestors",
        does = { { "click", CAGED_ELDER, true }, { "near", CAGE }, KRUTOG[3] },
    },
    {
        name = "Find Tujen in the mists", area = "G4_2_2", quest = MISTS, min = 13, option = "mists",
        does = { { "click", NPC .. "TujenJourneysEndSummon", true }, { "click", OBJ .. "4_2_2/Objects/SummonAlly" }, FREYA_TILE },
    },
    {
        name = "Defeat Captain Hartlin", area = "G4_2_2", quest = MISTS, min = 10, option = "mists",
        does = { { "loot", QUEST .. "Verisium" }, { "fight", MON .. "Pirates/CaptainRoth.ao" }, { "icon", "G4_2_2_BossActive" }, { "tile", ISLE .. "Island/JourneysEnd/BossArena_02.tdt" } },
    },
    {
        name = "Take the Verisium Spikes", area = "G4_town", quest = MISTS, min = 8, started = true, option = "mists", reward = function() return QUEST .. "VerisiumSpikes" end,
        does = { { "talk", DANNIG, "Verisium Spikes" } },
    },
    {
        name = "Free Freya Hartlin", area = "G4_2_2", quest = MISTS, min = 6, started = true, option = "mists",
        does = { { "click", OBJ .. "4_2_2/Objects/KaruiPrisonStatue" }, { "click", FREYA, true }, FREYA_TILE },
    },
    {
        name = "Survive the Madness", area = "G4_2_2", quest = MISTS, min = 5, started = true, option = "mists",
        does = {
            { "fight", MON .. "LeagueDelirium/Demons/DeliriumDemonPhysicalBoss.ao" }, { "hunt" }, { "click", OBJ .. "4_2_2/Objects/KaruiPrisonStatue" },
            { "near", OBJ .. "4_2_2/Objects/DeliriumEncounterNew" }, { "near", OBJ .. "4_2_2/Objects/DeliriumEncounter" }, FREYA_TILE,
        },
    },
    {
        name = "Tujen's reward", area = "G4_town", quest = MISTS, min = 1, started = true, option = "mists", reward = true, use = QUEST .. "BlindBeastSkillBook",
        does = { { "talk", TUJEN, "Dark Mists Reward" } },
    },
    {
        name = "Defeat the Great White One", area = "G4_3_1", when = no_fin, option = "medicine",
        does = {
            { "loot", QUEST .. "GreatWhiteOneDrop" }, { "fight", MON .. "GreatWhiteOne/GreatWhiteOne.ao" }, { "icon", "G4_3_1_BossActive" },
            { "near", OBJ .. "4_3_1/Objects/SharkBossRoomMinimapIcon" },
        },
    },
    { name = "Kill Diamora", area = "G4_3_2", quest = "Act4KillSiren", min = 1, does = SIREN },
    witness("G4_3_2", "SingingCaverns", "in the Caverns", "Act4SirenHoodedMentorSeenBefore", SIREN[1], SIREN[2]),
    {
        name = "Bring the Shark Fin to Kaimana", area = "G4_11_1a", when = village_open, option = "medicine", reward = picked(A.lessons, "lesson"), use = items_of(A.lessons),
        does = at_kaimana,
    },
    {
        name = "Kaimana's reward in Kingsmarch", area = "G4_town", when = at(MEDICINE, 6, 3), option = "medicine", reward = picked(A.lessons, "lesson"), use = items_of(A.lessons),
        does = { { "talk", KAIMANA_TOWN, "Tribal Medicine Reward" } },
    },
    { name = "Meet Matiki at the Eye of Hinekora", area = "G4_4_1", quest = ELDERS, min = 18, started = true, option = "ancestors", does = { { "click", ELDER, true }, { "stairs" } } },
    { name = "Look into the Well of Passing", area = "G4_4_1", quest = ELDERS, min = 17, started = true, option = "ancestors", does = { { "click", OBJ .. "4_4_2/Objects/TOTA_Bowl", true }, { "stairs" } } },
    {
        name = "Tests of Mettle", area = "G4_4_1", quest = ELDERS, min = 14, started = true, option = "ancestors",
        does = tests_of_mettle,
    },
}

local function add(step) A.steps[#A.steps + 1] = step end

for _, t in ipairs(A.tribes) do
    local mine = function(S) return S.flag("KaruiElderFreed") and (S.quest(ELDERS) or 99) <= 13 end
    local arena = { "arena", t.controller, t.started, OBJ .. "4_4_2/Objects/ArenaTotem", BARRIER[2], t.icon, ISLE .. "HallsOfTheDead/halls_forced_blank.tdt" }
    local base = { option = "tribes", quest = t.quest }
    local function step(more)
        for k, v in pairs(base) do if more[k] == nil then more[k] = v end end
        add(more)
    end
    step({ name = t.name .. "'s Test", area = "G4_4_2", min = 8, when = mine, does = { arena } })
    step({ name = "Take the Blank Tattoo of " .. t.name, area = "G4_4_2", min = 7, started = true, does = { { "loot", t.blank }, arena } })
    step({ name = "Hand in " .. t.name .. "'s tattoo", area = "G4_4_2", min = 0, when = at(t.quest, 6), started = true, does = { { "totem", OBJ .. "4_4_2/Objects/ArenaTotem", t.name .. "'s Test", t.controller }, arena } })
    step({
        name = t.name .. "'s reward", area = "G4_4_2", min = 0, when = at(t.quest, 5, 2, 1), started = true, reward = picked(t.rows, t.key), use = items_of(t.rows),
        does = { { "totem", OBJ .. "4_4_2/Objects/ArenaTotem", t.name .. "'s Test Reward", t.controller }, arena },
    })
    step({ name = "Hand in " .. t.name .. "'s tattoo to Navali", area = "G4_4_3", min = 0, when = at(t.quest, 4), started = true, does = { { "talk", NAVALI, t.name .. "'s Test" } } })
    step({
        name = t.name .. "'s reward from Navali", area = "G4_4_3", min = 0, when = at(t.quest, 3), started = true, reward = picked(t.rows, t.key), use = items_of(t.rows),
        does = { { "talk", NAVALI, t.name .. "'s Test Reward" } },
    })
end

for _, step in ipairs({
    {
        name = "Defeat Yama the White", area = "G4_4_2", quest = ELDERS, min = 9, started = true, option = "ancestors",
        does = {
            { "loot", QUEST .. "BlankTattoo4" }, { "fight", MON .. "FallenYamaTheWhite/FallenYamaTheWhite.ao" }, BARRIER, { "icon", "G4_4_2_YamaActive" },
            { "tile", ISLE .. "CoralDungeon/Thickwall/CoralSinkhole/Arena/YamaArena_01.tdt" },
        },
    },
    { name = "Speak to Navali", area = "G4_4_3", quest = ELDERS, min = 4, started = true, option = "ancestors", reward = true, does = { { "talk", NAVALI, "Trial of the Ancestors" } } },
    {
        name = "Take the Tattoo of Hinekora", area = "G4_4_3", quest = ELDERS, min = 2, started = true, option = "ancestors",
        reward = function() return QUEST .. "Tattoo4" end, use = QUEST .. "Tattoo4", does = { { "talk", NAVALI, "Trial of the Ancestors Reward" } },
    },
    { name = "Unlock the prison chapel", area = "G4_5_1", flag = "Act4PrisonKeyUsed", option = "justice", does = chapel },
    { name = "Choose the Goddess' blessing", area = "G4_5_1", when = no_scale, option = "justice", does = { { "goddess", OBJ .. "4_5_2/Objects/GoddessOfJusticeUI", "blessing" }, CHAPEL } },
    { name = "Slay the Prisoner", area = "G4_5_2", quest = "Act4KillPrisoner", min = 1, option = "prisoner", does = PRISON },
    witness("G4_5_2", "SolitaryConfinement", "in the prison", "Act4PrisonerHoodedMentorSeenBefore", PRISON[2], PRISON[5]),
    pending("Reward for Shrike Island", "Act4ScourgeSkies"),
    pending("Reward for Diamora", "Act4KillSiren"),
    pending("Reward for the Prisoner", "Act4KillPrisoner", "prisoner"),
    town("Speak to the Hooded One", 31, { { "click", MENTOR, true } }),
    town("Ask Makoru about the Weapon", 29, { { "click", MAKORU, true }, { "click", RHODRI, true }, { "tile", A.ship.deck } }),
    {
        name = "Ask about the Weapon in Arastas", area = "G4_8b", quest = MAIN, min = 26,
        does = { { "click", NPC .. "TwilightOrderIsland" }, { "near", OBJ .. "4_8b/Objects/ChurchBellsAudio" } },
    },
    {
        name = "Survive the ambush in the church", area = "G4_8b", quest = MAIN, min = 23,
        does = { { "click", OBJ .. "4_8b/Objects/ChurchFrontDoor" }, { "field", OBJ .. "4_8b/Objects/ChurchForceFieldDoor" }, { "hunt" }, { "near", OBJ .. "4_8b/Objects/ChurchBellsAudio" } },
    },
    {
        name = "Golden Bells", area = "G4_8b", flag = "G4_8b_BellsFound", option = "goldbells",
        does = {
            { "click", OBJ .. "4_8b/Objects/BellRegal" }, { "click", OBJ .. "4_8b/Objects/BellExalted" }, { "tile", ISLE .. "TwilightIsland/Feature/bell_feature_01.tdt" },
            { "tile", ISLE .. "TwilightIsland/Feature/TwilightOverlook.tdt" }, { "tile", ISLE .. "TwilightIsland/Feature/TwilightLighthouse.tdt" },
        },
    },
    {
        name = "Defeat Torvian", area = "G4_8b", quest = MAIN, min = 21,
        does = { { "fight", MON .. "TwilightOrder/TwilightOrderSoldiers/TwilightOrderGuardBoss.ao" }, { "icon", "G4_8b_BossActive" }, { "tile", ISLE .. "TwilightIsland/Feature/TwilightArena.tdt" } },
    },
    { name = "Defeat Benedictus", area = "G4_10", quest = MAIN, min = 17, does = BENEDICTUS },
    {
        name = "Watch the Weapon being forged", area = "G4_10", quest = MAIN, min = 12, reward = true,
        does = forge,
    },
    town("Speak to Rhodri", 10, { { "click", RHODRI, true }, { "tile", A.ship.deck } }),
    { name = "Defeat Tavakai", area = "G4_11_2", quest = MAIN, min = 5, does = TAVAKAI },
    { name = "Watch Tavakai being cured", area = "G4_11_2", quest = MAIN, min = 4, does = { { "click", NPC .. "HoodedMentorHeartOfTheTribe", true }, TAVAKAI[5] } },
    town("Return to the Hooded One", 2, { { "click", MENTOR, true } }),
    town("Leave for Act 5", 1, { { "talk", MAKORU_LATE, "Travel to Oriath" }, { "talk", MAKORU, "Travel to Oriath" }, { "tile", A.ship.deck } }),
}) do add(step) end

return A
