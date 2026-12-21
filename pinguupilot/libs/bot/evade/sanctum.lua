local Shim = require("bot.evade.shim")
local CustomPatterns, PolygonsXY, Vector3, Infinity = Shim.CustomPatterns, Shim.PolygonsXY, Shim.Vector3, Shim.Infinity

local CustomPatterns_SanctumTraps = CustomPatterns("SanctumTraps")

CustomPatterns_SanctumTraps:add("Metadata/Monsters/MarakethSanctumTrial/Hazards/BulletHellProj.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 5)
end)
CustomPatterns_SanctumTraps:add("Metadata/Monsters/MarakethSanctumTrial/Hazards/ProxMine.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 12)
end)

return CustomPatterns_SanctumTraps
