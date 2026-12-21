local Shim = require("bot.evade.shim")
local CustomPatterns, PolygonsXY, Vector3, Infinity = Shim.CustomPatterns, Shim.PolygonsXY, Shim.Vector3, Shim.Infinity

local CustomPatterns_Effects = CustomPatterns("Effects")

CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/monster_mods/exploding_orbs/exploding_orb.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "charge" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 20, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Abyss/general_effects/exploding_orb/abyssal_orb.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "charge" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 20, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Monsters/MonsterMods/VolatilePlants/volatile.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "spellcast_01" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 20, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Monsters/LeagueRitual/Daemons/volatile.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "spellcast_01" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 20, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Ritual/chaos_ritual/bloom_pod_large.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "ramping_01" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 15, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Monsters/Cenobite/CenobiteBloater/Bloater_01.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "death_blast_01" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 25, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Monsters/Cenobite/CenobiteBloater/Bloater_02.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "death_blast_01" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 25, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Abyss/PaleWalker/mine_01.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "explode" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 15, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Abyss/PaleWalker/mine_02.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "explode" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 15, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Abyss/PaleWalker/mine_03.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "explode" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 15, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Abyss/PaleWalker/mine_04.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "explode" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 15, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Abyss/PaleWalker/mine_05.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "explode" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 15, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Abyss/PaleWalker/mine_06.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "explode" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 15, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Abyss/PaleWalker/mine_07.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "explode" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 15, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Abyss/PaleWalker/mine_08.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "explode" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 15, 20))
	end
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/Act4_FOUR/Ngamahu/BlackbarkDemolisher/line_slam.ao", function(slam, query)
	query.addPolygon(true, slam:getActorId(), 100, PolygonsXY.Pill(slam:getLocation(), slam:getLocation() + Vector3(0, -40, 0):getRotatedZ(slam:getRotation()), 10, 20))
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Expedition_New/expeditionTornado/ExpeditionTornado.ao", function(tornado, query)
	query.addCircle(true, tornado:getActorId(), 100, tornado:getLocation(), 20)
end)
CustomPatterns_Effects:add("Metadata/Terrain/Doodads/Islands/Precursor/PrecursorCentipedeTrainTracks_T_01.ao", function(track, query)
	if track:getStateValue("lit_up") == 1 then
		query.addCircle(false, track:getActorId(), 100, track:getLocation(), 40)
	end
end)
CustomPatterns_Effects:duplicate("Metadata/Terrain/Doodads/Islands/Precursor/PrecursorCentipedeTrainTracks_T_01.ao", "Metadata/Terrain/Doodads/Islands/Precursor/PrecursorCentipedeTrainTracks_st_01.ao")
CustomPatterns_Effects:duplicate("Metadata/Terrain/Doodads/Islands/Precursor/PrecursorCentipedeTrainTracks_T_01.ao", "Metadata/Terrain/Doodads/Islands/Precursor/PrecursorCentipedeTrainTracks_St_02.ao")
CustomPatterns_Effects:duplicate("Metadata/Terrain/Doodads/Islands/Precursor/PrecursorCentipedeTrainTracks_T_01.ao", "Metadata/Terrain/Doodads/Islands/Precursor/PrecursorCentipedeTrainTracks_St_03.ao")
CustomPatterns_Effects:duplicate("Metadata/Terrain/Doodads/Islands/Precursor/PrecursorCentipedeTrainTracks_T_01.ao", "Metadata/Terrain/Doodads/Islands/Precursor/PrecursorCentipedeTrainTracks_Cv_01.ao")
CustomPatterns_Effects:duplicate("Metadata/Terrain/Doodads/Islands/Precursor/PrecursorCentipedeTrainTracks_T_01.ao", "Metadata/Terrain/Doodads/Islands/Precursor/PrecursorCentipedeTrainTracks_Cv_02.ao")
CustomPatterns_Effects:add("Metadata/Monsters/PrecursorCentipedeTrain/PrecursorCentipedeTrainStart.ao", function(train, query)
	query.addCircle(true, train:getActorId(), 100, train:getLocation(), 40)
end)
CustomPatterns_Effects:duplicate("Metadata/Monsters/PrecursorCentipedeTrain/PrecursorCentipedeTrainStart.ao", "Metadata/Monsters/PrecursorCentipedeTrain/PrecursorCentipedeTrainMid.ao")
CustomPatterns_Effects:duplicate("Metadata/Monsters/PrecursorCentipedeTrain/PrecursorCentipedeTrainStart.ao", "Metadata/Monsters/PrecursorCentipedeTrain/PrecursorCentipedeTrainEnd.ao")
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/League_Abyss/ConsumeBoss/abyss_orb.ao", function(actor, query)
	local animationName = actor:getCurrentAnimationName()

	if animationName == "idle" or animationName == "blast" then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 30)
	elseif animationName == "form" then
		query.addCircle(false, actor:getActorId(), 100, actor:getLocation(), 30)
	end
end)
CustomPatterns_Effects:add("Metadata/Terrain/Gallows/Leagues/Abyss/AbyssalCity/Objects/CircleVaalBall.ao", function(ball, query)
	query.addPolygon(true, ball:getActorId(), 100, PolygonsXY.Rectangle(ball:getLocation(), ball:getLocation() + Vector3(0, -200, 0):getRotatedZ(ball:getRotation()), 30))
end)
CustomPatterns_Effects:add("Metadata/Terrain/Gallows/Leagues/Abyss/AbyssalCity/Objects/VaalBall.ao", function(ball, query)
	query.addPolygon(true, ball:getActorId(), 100, PolygonsXY.Rectangle(ball:getLocation(), ball:getLocation() + Vector3(0, -200, 0):getRotatedZ(ball:getRotation()), 30))
end)
CustomPatterns_Effects:add("Metadata/Effects/misc/objects/Expedition2/TidalRune/waveProj.ao", function(proj, query)
	query.addPolygon(true, proj:getActorId(), 100, PolygonsXY.Rectangle(proj:getLocation(), proj:getLocation() + Vector3(0, -40, 0):getRotatedZ(proj:getRotation()), 30))
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/monster_mods/tormented_spirits/ox_spirit/warning_line.ao", function(proj, query)
	query.addPolygon(false, proj:getActorId(), 100, PolygonsXY.Rectangle(proj:getLocation(), proj:getLocation() + Vector3(0, -200, 0):getRotatedZ(proj:getRotation()), 40))
end)
CustomPatterns_Effects:add("Metadata/Monsters/TormentedSpirits/Ox/SpiritOfTheOxStampede.ao", function(proj, query)
	query.addPolygon(true, proj:getActorId(), 100, PolygonsXY.Rectangle(proj:getLocation(), proj:getLocation() + Vector3(0, -200, 0):getRotatedZ(proj:getRotation()), 20))
end)
CustomPatterns_Effects:add("Metadata/Effects/Spells/monsters_effects/Act1_FOUR/Baron/blood_comet_impact.ao", function(proj, query)
	query.addCircle(true, proj:getActorId(), 100, proj:getLocation(), 35)
end)

return CustomPatterns_Effects
