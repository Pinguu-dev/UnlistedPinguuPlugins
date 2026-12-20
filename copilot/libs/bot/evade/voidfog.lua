local Shim = require("bot.evade.shim")
local CustomPatterns, PolygonsXY, Vector3, Infinity = Shim.CustomPatterns, Shim.PolygonsXY, Shim.Vector3, Shim.Infinity

local CustomPatterns_AmanamusVoidFog = CustomPatterns("AmanamusVoidFog")

CustomPatterns_AmanamusVoidFog.AmanamusVoidFogHighDanger = false
CustomPatterns_AmanamusVoidFog.AmanamusVoidFogRadius = 50
CustomPatterns_AmanamusVoidFog.centers = {}

CustomPatterns_AmanamusVoidFog:add("Metadata/Effects/Spells/monsters_effects/League_Abyss/general_effects/wells_of_darkness/ground_darkness.ao", function(actor, query)
	local loc = actor:getLocation()
	CustomPatterns_AmanamusVoidFog.centers[actor:getActorId()] = { x = loc.X, y = loc.Y, at = core.get_update_time() }
	query.addCircle(CustomPatterns_AmanamusVoidFog.AmanamusVoidFogHighDanger, actor:getActorId(), 100, actor:getLocation(), CustomPatterns_AmanamusVoidFog.AmanamusVoidFogRadius)
end)

return CustomPatterns_AmanamusVoidFog
