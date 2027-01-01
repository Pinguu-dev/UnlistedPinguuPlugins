local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")
local State = require("handlers.custom.evistate")

local ROD_PATH = "Metadata/MiscellaneousObjects/StormBlastRod"
local TORNADO_AOS = {
    "Metadata/Effects/Spells/bow_tornado_shot/tornado.ao",
    "Metadata/Effects/Microtransactions/Misc/uniques/TheFlameOfHope/tornado.ao",
}
local CLONE_PATTERN = "^Metadata/Monsters/Clone/.+FourCloneImmobile(.*)$"
local RODS, VORTEX = "Stormblast Rods", "Blazing Vortex"
local SPAWN_WAIT_MS = 1500
local RETRY_DELAY_MS = 3000
local MAX_ATTEMPTS = 2
local MAX_AIM = 115
local PATH_AHEAD = 20

local H = SkillHandler:extend()

H.shortName = "[S] Projected Mirage"
H.description = "Dodge rolls to trigger Projected Mirage when no Mirage is out. Without a minimum count it only rolls while you and the target fight each other. With a minimum count it needs that many Stormblast Rods or Blazing Vortexes around the target. Rolls along the path, else towards the cursor. Stops after two rolls without a Mirage on the same target."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "dodge"
end)

H.settings = {
    range = 80,
    procSource = RODS,
    useMinRodCount = false,
    minRodCount = 1,
    radius = 20,
    minRarity = ERarity.Rare,
    canFly = true,
}

H.settingOptions = { procSource = { RODS, VORTEX } }
H.settingLabels = {
    range = "Target range",
    procSource = "Proc on",
    useMinRodCount = "Require a minimum count",
    minRodCount = "Minimum count near the target",
    radius = "Count radius",
    minRarity = "Minimum rarity",
    canFly = "Can fly (over gaps)",
}

function H:setup()
    if self.settings.procSource ~= VORTEX then self.settings.procSource = RODS end
end

function H:markers()
    local vortex = self.settings.procSource == VORTEX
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
        if l:getDistanceXY(loc) <= r then n += 1 end
    end
    return n
end

function H:minCount()
    if self.settings.useMinRodCount then return math.max(1, self.settings.minRodCount or 1) end
    return 0
end

function H:cloneCount()
    local n = Poe.cached("mirage_clones", function()
        local rows = core.object_manager.get_deployed_objects()
        if not rows then return -1 end
        local count = 0
        for _, row in ipairs(rows) do
            local e = row.entity
            local suffix = e and (e:get_path() or ""):match(CLONE_PATTERN)
            if suffix and (suffix == "" or suffix:match("^@%d+$")) and (e:is_alive() ~= false or (e:get_max_health() or 0) <= 0) then count += 1 end
        end
        return count
    end)
    if n < 0 then return nil end
    return n
end

function H:spawnRow()
    local set = self.item.set or Poe.activeWeaponSet()
    local best, top = nil, -1
    for _, row in ipairs(Poe.getSkills()) do
        if row.id == "create_mirage" and row.weapon_ok ~= false then
            local mask = row.weapon_sets or 0
            local bound = set ~= nil and mask > 0
            if not bound or bit32.btest(mask, bit32.lshift(1, set - 1)) then
                local score = bound and 2 or 0
                local key = row.skill_key or row.instance_id
                if set and key and key % 2 == set - 1 then score += 1 end
                if score > top then best, top = row, score end
            end
        end
    end
    return best
end

function H:spawnReady()
    local row = self:spawnRow()
    if not row then return false, "Projected Mirage gem not found" end
    local max = row.max_uses or 0
    if max > 0 then
        if (row.uses_left or max) <= 0 then return false, "Projected Mirage has no charges" end
    elseif (row.cooldown_ms or 0) > 0 then
        return false, "Projected Mirage on cooldown"
    end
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
    local min = self:minCount()
    local best, bm, bd = nil, 0, math.huge
    local refused = nil
    for _, a in ipairs(S.targets(self.settings.range + 20)) do
        if a:getRarity() >= (self.settings.minRarity or 0) and a:isAlive()
            and self:isInRange(a, self.settings.range, true, self.settings.canFly) and (min > 0 or self:engaged(a)) then
            local m = min > 0 and self:markerCount(a:getLocation(), a:getObjectSize()) or 0
            local d = a:getDistanceToPlayer()
            if m >= min then
                if (self.failures and self.failures[a:getActorId()] or 0) >= MAX_ATTEMPTS then
                    refused = "no Mirage after two rolls on this target"
                elseif m > bm or (m == bm and d < bd) then
                    local ok, why = self:checkConditions(a)
                    if ok then
                        best, bm, bd = a, m, d
                    else
                        refused = "condition failed (" .. tostring(why) .. ")"
                    end
                end
            end
        end
    end
    if best then return best, nil end
    if refused then return nil, refused end
    if min > 0 then return nil, ("no target with %d+ %s"):format(min, self.settings.procSource) end
    return nil, "no engaged target in range at minimum rarity"
end

function H:resetTracking()
    self.area, self.playerId, self.attempt = nil, nil, nil
    self.failures, self.retryAt, self.lastResult = nil, nil, nil
end

function H:context()
    if self.item.enabled == false then
        self:resetTracking()
        return nil, "skill is disabled"
    end
    if not State.areaReady() then
        self:resetTracking()
        return nil, "area loading"
    end
    local me = Poe.getLocalPlayer()
    if not me or not me:isAlive() then
        self:resetTracking()
        return nil, "player unavailable"
    end
    local area, id = State.area(), me:getActorId()
    if self.area ~= area or self.playerId ~= id then
        self:resetTracking()
        self.area, self.playerId = area, id
    end
    local now, paused = State.combatTime()
    if paused then return nil, "paused" end
    return now, nil
end

function H:rolling()
    if self:isCurrentAction() or self:getPlayerStat("is_dodge_rolling") > 0 then return true end
    local roll = core.movement.get_dodge_roll()
    return roll ~= nil and roll.active == true
end

function H:observe(now)
    local attempt = self.attempt
    local count = self:cloneCount()
    if count and count > 0 then
        if attempt then self.lastResult = "Mirage seen" end
        self.attempt, self.failures, self.retryAt = nil, nil, nil
    elseif attempt then
        if self:rolling() then attempt.rolled = true end
        if now - attempt.start >= SPAWN_WAIT_MS then
            self.failures = self.failures or {}
            self.failures[attempt.target] = attempt.number
            self.attempt, self.retryAt = nil, now + RETRY_DELAY_MS
            self.lastResult = attempt.rolled and "rolled, no Mirage" or "no roll seen"
        end
    end
    return count
end

function H:onPulse()
    if not self.area then return end
    local now = self:context()
    if now and (self.attempt or self.failures) then self:observe(now) end
end

function H:dodgeSpot(explicit)
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local pLoc = me:getLocation()
    local spot = explicit
    if not spot then
        local Move = require("bot.move")
        local pos = { x = pLoc.X, y = pLoc.Y }
        if Move.travelling(Poe.now(), pos) then
            local ahead = Move.ahead(pos, PATH_AHEAD)
            local c = ahead and ahead[#ahead]
            if c then spot = Poe.Loc(c.x, c.y) end
        end
    end
    spot = spot or Poe.getCursorLocation()
    return spot and S.clamp(pLoc, spot, MAX_AIM)
end

function H:decide(location)
    local now, why = self:context()
    if not now then return nil, why end
    local ok, bwhy = self:baseCanUse(nil, { conditions = false })
    if not ok then return nil, bwhy end
    local dodge = self:getSkillObject()
    if (dodge.max_uses or 0) <= 0 and (dodge.cooldown_ms or 0) > 0 then return nil, "dodge on cooldown" end
    local count = self:observe(now)
    if count == nil then return nil, "Mirage count unavailable" end
    if count > 0 then return nil, "Projected Mirage already active" end
    if self.attempt then return nil, "waiting for the Mirage" end
    if self.retryAt and now < self.retryAt then return nil, "waiting before retry" end
    if self:rolling() then return nil, "already dodge rolling" end
    local ready, rwhy = self:spawnReady()
    if not ready then return nil, rwhy end
    local monster, mwhy = self:procTarget()
    if not monster then return nil, mwhy end
    local spot = self:dodgeSpot(location)
    if not spot then return nil, "no dodge direction (path/cursor)" end
    return monster, nil, spot, now
end

function H:canUse(target)
    local monster, why = self:decide(nil)
    if not monster then return false, why end
    return true, nil
end

function H:use(target, location)
    local monster, _, spot, now = self:decide(location)
    if not monster or not self:startAction(nil, spot) then return end
    self:onUse()
    local id = monster:getActorId()
    local number = (self.failures and self.failures[id] or 0) + 1
    self.attempt = { start = now, target = id, number = number, rolled = false }
    self.lastResult = ("roll %d of %d"):format(number, MAX_ATTEMPTS)
end

function H:getActionFlag()
    return 0x0400
end

function H:debugText()
    return ("Mirages %s | last: %s"):format(tostring(self:cloneCount() or "unknown"), self.lastResult or "no roll yet")
end

return H
