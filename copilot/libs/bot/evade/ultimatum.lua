local Shim = require("bot.evade.shim")
local CustomPatterns, PolygonsXY, Vector3, Infinity = Shim.CustomPatterns, Shim.PolygonsXY, Shim.Vector3, Shim.Infinity

local CustomPatterns_Ultimatum = CustomPatterns("Ultimatum")

CustomPatterns_Ultimatum:add("Metadata/Monsters/LeagueUltimatum/Daemon/UltimatumVolatile.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "spellcast_01" then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 30)
	end
end)
CustomPatterns_Ultimatum:add("Metadata/Effects/Spells/monsters_effects/League_Sanctum/TheSentinels/volatiledead_fireorb.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "end" then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 20)
	end
end)
CustomPatterns_Ultimatum:add("Metadata/Effects/Spells/monsters_effects/Gallows/Act1/LivingBlood/LivingBlood.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 20)
end)
CustomPatterns_Ultimatum:add("Metadata/Monsters/LeagueUltimatum/Revenant/Revenant.ao", function(actor, query)
	query.addCircle(actor:isAttacking(), actor:getActorId(), 100, actor:getLocation(), 20)
end)
CustomPatterns_Ultimatum:add("Metadata/Effects/Spells/monsters_effects/League_Ultimatum/trialmaster_boss/ao/Heart.ao", function(actor, query)
	if actor:getCurrentAnimationName() == "tether_heart_snap_01" then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 40)
	end
end)
CustomPatterns_Ultimatum:add("Metadata/Effects/Spells/monsters_effects/League_Ultimatum/mechanics/rune_trap_01.ao", function(actor, query)
	local stateValueMap = actor:getStateValueMap()

	if stateValueMap.chargestate == 3 then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 15 + stateValueMap.rank * 5)
	end
end)
CustomPatterns_Ultimatum:add("Metadata/Effects/Spells/monsters_effects/League_Ultimatum/mechanics/doomcircle.ao", function(actor, query)
	if actor:isCurrentlyLiveObject() then
		local animation = actor:getCurrentAnimation()

		if animation ~= nil and animation.position >= 12 then
			query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Donut(actor:getLocation(), 35, 130, 20))
		end
	end
end)
CustomPatterns_Ultimatum:add("Metadata/Effects/Spells/monsters_effects/League_Incursion/Vaal_Architects/spells/ultimate_spells/laser_pyramid/pyramid_totem.ao", function(actor, query)
	query.addCircle(false, actor:getActorId(), 100, actor:getLocation(), 30)
end)

return CustomPatterns_Ultimatum
