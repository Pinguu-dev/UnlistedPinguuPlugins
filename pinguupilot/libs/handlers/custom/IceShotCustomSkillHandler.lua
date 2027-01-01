local SkillHandler = require("handler")
local GasArrow = require("handlers.custom.GasArrowCustomSkillHandler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local TORNADO_AOS = {
    "Metadata/Effects/Spells/bow_tornado_shot/tornado.ao",
    "Metadata/Effects/Microtransactions/Misc/uniques/TheFlameOfHope/tornado.ao",
}

local H = GasArrow:extend()

H.shortName = "[S] Ice Shot"
H.description = "Prefers a Blazing Vortex or Tornado Shot near the target. If none is in range it shoots the target when it has at least the chosen rarity. With 'Only into a tornado' on it holds fire when none is in range."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "ice_shot"
end)

H.settings = {
    range = 80,
    canFly = true,
    tornadoRadius = 60,
    onlyVortex = false,
    minRarity = ERarity.White,
}

function H:onlyVortex()
    return self.settings.onlyVortex == true
end

function H:tornadoes()
    return Poe.cached("ice_tornadoes", function()
        local out = {}
        for _, ao in ipairs(TORNADO_AOS) do
            for _, a in ipairs(Poe.getActorsByAnimatedMetaPath(ao)) do out[#out + 1] = a:getLocation() end
        end
        return out
    end)
end

return H
