local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")

local ROD_PATH = "Metadata/MiscellaneousObjects/StormBlastRod"
local TORNADO_AOS = {
    "Metadata/Effects/Spells/bow_tornado_shot/tornado.ao",
    "Metadata/Effects/Microtransactions/Misc/uniques/TheFlameOfHope/tornado.ao",
}
local CLONE_DIR = "Metadata/Monsters/Clone/"
local CLONE_PART = "FourCloneImmobile"
local ROLL_DISTANCE = 15

local H = SkillHandler:extend()

H.shortName = "[S] Mirage Archer"
H.description = "Dodge rolls to proc the Mirage Archer gem next to a Rare+ when no clone is up. Gate: Stormblast rods or Blazing Vortex around the target, or an active fight with it."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "dodge"
end)

H.settings = {
    range = 80,
    procSource = "Rods",
    useMinRodCount = false,
    minRodCount = 1,
    radius = 20,
    minRarity = ERarity.Rare,
    canFly = true,
}

H.settingOptions = { procSource = { "Rods", "Blazing Vortex" } }
H.settingLabels = { procSource = "Proc on", useMinRodCount = "Use min count", minRodCount = "Min count", radius = "Count radius" }

function H:markers()
    local vortex = self.settings.procSource == "Blazing Vortex"
    return Poe.cached(vortex and "mirage_vortex" or "mirage_rods", function()
        local out = {}
        if vortex then
            for _, ao in ipairs(TORNADO_AOS) do
                for _, a in ipairs(Poe.getActorsByAnimatedMetaPath(ao)) do out[#out + 1] = a:getLocation() end
            end
        else
            for _, a in ipairs(Poe.getActorsByMetaPath(ROD_PATH)) do out[#out + 1] = a:getLocation() end
        end
        return out
    end)
end

function H:markerCount(loc, size)
    local r = (self.settings.radius or 20) + (size or 0)
    local n = 0
    for _, l in ipairs(self:markers()) do
        if not loc or l:getDistanceXY(loc) <= r then n += 1 end
    end
    return n
end

function H:minCount()
    if self.settings.useMinRodCount then return math.max(0, self.settings.minRodCount or 0) end
    return 0
end

function H:cloneCount()
    local me = Poe.getLocalPlayer()
    if not me then return 0 end
    local n = 0
    for _, a in ipairs(me:getDeployedObjects()) do
        local p = a:getMetaPath()
        if p:sub(1, #CLONE_DIR) == CLONE_DIR and p:find(CLONE_PART, 1, true) and a:isAlive() then n += 1 end
    end
    return n
end

function H:spawnReady()
    local row = Poe.findSkill("create_mirage")
    if not row then return false, "create_mirage not found" end
    if (row.max_uses or 0) > 0 and (row.uses_left or 0) <= 0 then return false, "mirage no charges" end
    return true, nil
end

function H:engaged(a)
    local me = Poe.getLocalPlayer()
    if not me then return false end
    local mine = S.actionState(me.e)
    if mine and mine.target_entity_id == a:getActorId() then return true end
    local theirs = S.actionState(a.e)
    return theirs ~= nil and theirs.target_entity_id == me:getActorId()
end

function H:procTarget()
    local needEngage = not self.settings.useMinRodCount
    local best, bm, bd = nil, -1, math.huge
    for _, a in ipairs(S.targets(self.settings.range + 10)) do
        if a:isAlive() and a:getRarity() >= (self.settings.minRarity or 0) and self:isInRange(a, self.settings.range, true, self.settings.canFly) then
            local m = self:markerCount(a:getLocation(), a:getObjectSize())
            if m >= self:minCount() and (not needEngage or self:engaged(a)) then
                local d = a:getDistanceToPlayer()
                if m > bm or (m == bm and d < bd) then best, bm, bd = a, m, d end
            end
        end
    end
    return best
end

function H:rollSpot(rare)
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local pLoc = me:getLocation()
    local from = rare and rare:getLocation()
    if not from or pLoc:getDistanceXY(from) < 1 then
        local c = Poe.getCursorLocation()
        if c then return pLoc:towards(c, ROLL_DISTANCE) end
        return pLoc:offset(ROLL_DISTANCE, 0)
    end
    local dx, dy = pLoc.X - from.X, pLoc.Y - from.Y
    local len = math.sqrt(dx * dx + dy * dy)
    return Poe.Loc(pLoc.X - dy / len * ROLL_DISTANCE, pLoc.Y + dx / len * ROLL_DISTANCE)
end

function H:canUse(target)
    if self:isCurrentAction() then return false, "current action" end
    local ok, why = self:baseCanUse(nil, { conditions = false })
    if not ok then return false, why end
    local rare = self:procTarget()
    if not rare then
        if self:minCount() > 0 then return false, "no rare+ with " .. self:minCount() .. "+ markers" end
        return false, "no engaged rare+ in range"
    end
    local roll = core.movement.get_dodge_roll()
    if roll and roll.active then return false, "already dodge rolling" end
    if self:cloneCount() > 0 then return false, "mirage clone already active" end
    local ready, rwhy = self:spawnReady()
    if not ready then return false, rwhy end
    self.rare = rare
    return true, nil
end

function H:use(target, location)
    local spot = location or self:rollSpot(self.rare)
    self.rare = nil
    if spot then self:super():use(nil, spot) end
end

function H:getActionFlag()
    return 0x0400
end

function H:debugText()
    return ("clones %d | %s near: %d"):format(self:cloneCount(), self.settings.procSource == "Blazing Vortex" and "vortexes" or "rods", self:markerCount(nil))
end

return H
