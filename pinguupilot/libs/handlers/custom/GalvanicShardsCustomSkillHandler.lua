local SkillHandler = require("handler")
local Crossbow = require("handlers.CrossbowSkillHandler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")

local RANGE_MIN, RANGE_MAX = 1, 120
local BOSS_SCAN = 120
local KITE_IDLE_MS = 400
local PATH_CACHE_MS = 3000
local LIGHTLESS = { "abyss_lightless_well_immune", "abyss_lightless_well" }
local GROUND_FRACTIONS = { 0.3, 0.45, 0.6, 0.75 }
local RARITY_KEYS = { [0] = "normal", [1] = "magic", [2] = "rare", [3] = "unique" }
local MOVE_ENDED = { failed = true, cancelled = true, arrived = true, releasing = true }

local H = Crossbow:extend()

H.shortName = "[S] Galvanic Shards"
H.description = "Cone pack shot: picks the enemy whose cone hits the most, can aim at the ground in front of a far pack. While an Abyss boss is invulnerable it clears the adds and, on the travel key, keeps its distance from the boss."
H.manualOnly = true
H.travelKeyOnly = true

H:setCanHandle(function(info)
    return info.id == "galvanic_shards"
end)

H.settings = {
    range = 60,
    canFly = true,
    minEnemiesForGroup = 3,
    swarmRange = 20,
    coneAngle = 90,
    skipUndamageable = true,
    improvedRarityTargeting = true,
    abyssFocus = true,
    useAmanamuKite = true,
    attackOtherTargetsWhileKiting = true,
    targetMetaSubstring = "Metadata/Monsters/LeagueAbyss",
    minTargetRarity = ERarity.White,
    kiteDistance = 80,
    kiteStep = 45,
    kiteMoveInterval = 80,
    requireLightlessWellDamageable = true,
    requireAttackable = true,
    requireTargetable = true,
}

H.settingLabels = {
    minEnemiesForGroup = "Min pack size",
    swarmRange = "Melee range (always aim direct)",
    improvedRarityTargeting = "Prefer the combat target and higher rarity",
    abyssFocus = "Focus Abyss boss when hittable",
    useAmanamuKite = "Kite the Abyss boss while it is invulnerable",
    attackOtherTargetsWhileKiting = "Clear adds while kiting",
    targetMetaSubstring = "Abyss boss path",
    minTargetRarity = "Min boss rarity",
    kiteDistance = "Kite distance",
    kiteStep = "Kite step",
    kiteMoveInterval = "Time between kite moves (ms)",
    requireLightlessWellDamageable = "Invulnerable when in a Lightless Well",
    requireAttackable = "Invulnerable when not attackable",
    requireTargetable = "Invulnerable when not targetable",
}

local function hasAny(a, list)
    for _, n in ipairs(list) do
        if a:hasBuff(n) then return true end
    end
    return false
end

function H:range()
    return math.clamp(self.settings.range or 60, RANGE_MIN, RANGE_MAX)
end

function H:damageable(a)
    if not a or not a:isAlive() then return false end
    if not self.settings.skipUndamageable then return true end
    if hasAny(a, LIGHTLESS) then return false end
    return a:isAttackable()
end

function H:isAbyss(a)
    if a:getRarity() < (self.settings.minTargetRarity or ERarity.White) then return false end
    local part = (self.settings.targetMetaSubstring or ""):lower()
    if part == "" then return false end
    local seen = self.abyssSeen
    if not seen or seen.part ~= part or Poe.now() - seen.at > PATH_CACHE_MS then
        seen = { part = part, at = Poe.now(), ids = {} }
        self.abyssSeen = seen
    end
    local id = a:getActorId()
    if seen.ids[id] == nil then
        seen.ids[id] = a:getMetaPath():lower():find(part, 1, true) ~= nil or a:getAnimatedMetaPath():lower():find(part, 1, true) ~= nil
    end
    return seen.ids[id]
end

function H:invulnerable(a)
    if self.settings.requireLightlessWellDamageable and hasAny(a, LIGHTLESS) then return true, "in lightless fog" end
    if self.settings.requireTargetable and not a:isTargetable() then return true, "not targetable" end
    if self.settings.requireAttackable and not a:isAttackable() then return true, "not attackable" end
    return false, "damageable"
end

function H:scanBoss()
    local open, hidden = nil, nil
    local list = require("snapshot").threats({ range = BOSS_SCAN, limit = 60 }) or {}
    for _, row in ipairs(list) do
        local a = row.entity and Poe.wrap(row.entity, row)
        if a and a:isAlive() and self:isAbyss(a) then
            if a.id == self.bossId then return a end
            if not open and a:isAttackable() then open = a end
            hidden = hidden or a
        end
    end
    return open or hidden
end

function H:boss(preferred)
    if not self.settings.useAmanamuKite then
        self.bossId = nil
        return nil
    end
    local fixed = preferred and preferred:isAlive() and self:isAbyss(preferred)
    if fixed or self.bossAt ~= Poe.now() then
        self.bossActor = fixed and preferred or self:scanBoss()
        self.bossAt = Poe.now()
        self.bossId = self.bossActor and self.bossActor:getActorId() or nil
    end
    return self.bossActor
end

function H:entries()
    return Poe.cached("galvanic_entries:" .. tostring(self), function()
        local out = {}
        local me = Poe.getLocalPlayer()
        if not me then return out end
        local pLoc = me:getLocation()
        local boss = self:boss()
        local addsOnly = boss ~= nil and self.settings.attackOtherTargetsWhileKiting and self:invulnerable(boss)
        for _, a in ipairs(S.targets(self:range() + 20)) do
            if self:damageable(a) then
                local abyss = self:isAbyss(a)
                if not (abyss and addsOnly) then
                    local loc = a:getLocation()
                    out[#out + 1] = {
                        actor = a, id = a:getActorId(), loc = loc, dx = loc.X - pLoc.X, dy = loc.Y - pLoc.Y,
                        dist = pLoc:getDistanceXY(loc), size = a:getObjectSize(), rarity = a:getRarity(),
                        blocked = abyss and self:invulnerable(a),
                    }
                end
            end
        end
        return out
    end)
end

function H:reachable(e)
    if e.near == nil then e.near = not e.blocked and self:isInRange(e.actor, self:range(), true, self.settings.canFly) end
    return e.near
end

function H:hitsAt(pLoc, aim, list)
    local range = self:range()
    local need = math.cos(math.rad((self.settings.coneAngle or 90) / 2))
    local ax, ay = aim.X - pLoc.X, aim.Y - pLoc.Y
    local al = math.sqrt(ax * ax + ay * ay)
    local n = 0
    for _, e in ipairs(list) do
        if e.dist <= range + e.size and (e.dist <= 0 or al <= 0 or (e.dx * ax + e.dy * ay) / (e.dist * al) >= need) then n += 1 end
    end
    return n
end

function H:evaluate(pLoc, loc, list)
    local hits = self:hitsAt(pLoc, loc, list)
    local dist = pLoc:getDistanceXY(loc)
    if dist <= (self.settings.swarmRange or 20) then return loc, hits, false end
    local best, most = nil, 0
    for _, f in ipairs(GROUND_FRACTIONS) do
        local d = math.min(dist * f, self:range() * 0.92)
        if d >= 5 then
            local p = pLoc:towards(loc, d)
            local spot = Poe.Loc(math.floor(p.X + 0.5), math.floor(p.Y + 0.5))
            local h = self:hitsAt(pLoc, spot, list)
            if h > most then best, most = spot, h end
        end
    end
    if best and most >= (self.settings.minEnemiesForGroup or 3) and most > hits then return best, most, true end
    return loc, hits, false
end

function H:favourite(preferred, list)
    if not self.settings.improvedRarityTargeting then return nil end
    local boss = self:boss(preferred)
    local others = self.settings.attackOtherTargetsWhileKiting
    if boss and not others and not self:invulnerable(boss) then return boss:getActorId() end
    local best, kept = nil, nil
    for _, e in ipairs(list) do
        if e.rarity >= (self.settings.minTargetRarity or ERarity.White) and self:reachable(e) then
            if preferred and e.id == preferred:getActorId() then return e.id end
            if e.id == self.favouriteId then kept = e end
            if not best or e.rarity > best.rarity or (e.rarity == best.rarity and e.dist < best.dist) then best = e end
        end
    end
    best = kept or best
    self.favouriteId = best and best.id or nil
    return self.favouriteId
end

function H:aimAt(pLoc, actor, list)
    local loc, hits, ground = self:evaluate(pLoc, actor:getLocation(), list)
    return { anchor = actor, loc = loc, hits = hits, ground = ground }
end

function H:choose(preferred)
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local pLoc = me:getLocation()
    local range, canFly = self:range(), self.settings.canFly
    local boss = self:boss()
    local list = self:entries()
    if boss then
        local immune = self:invulnerable(boss)
        if immune then
            if not self.settings.attackOtherTargetsWhileKiting then return nil end
        elseif self.settings.abyssFocus and self:isInRange(boss, range, true, canFly) then
            return self:aimAt(pLoc, boss, list)
        end
    elseif self.settings.abyssFocus then
        for _, e in ipairs(list) do
            if self:isAbyss(e.actor) and self:reachable(e) then return self:aimAt(pLoc, e.actor, list) end
        end
    end
    local favourite = self:favourite(preferred, list)
    local minGroup = self.settings.minEnemiesForGroup or 3
    local preferredId = preferred and preferred:getActorId()
    local best, top = nil, -math.huge
    for _, e in ipairs(list) do
        if self:reachable(e) then
            local loc, hits, ground = self:evaluate(pLoc, e.loc, list)
            local score = hits * hits * 800 + (hits >= minGroup and 4000 or 0) + e.rarity * 300 + math.max(0, range - e.dist) * 3 - e.dist * 15
            if e.id == preferredId then score += 1500 end
            if e.id == favourite then score += 1000 end
            if score > top then best, top = { anchor = e.actor, loc = loc, hits = hits, ground = ground }, score end
        end
    end
    return best
end

function H:pick(preferred)
    return Poe.cached("galvanic_pick:" .. tostring(self) .. ":" .. tostring(preferred and preferred:getActorId()), function()
        return self:choose(preferred)
    end)
end

function H:isReloading()
    local row = self:getAmmoRow()
    return row ~= nil and (row.recoil_s or 0) > 0
end

function H:canUse(target)
    if not self:isAmmoLoaded() then
        if self:isReloading() then return false, "reloading" end
        return self:baseCanUse(target)
    end
    local p = self:pick(target)
    if not p then
        local boss = self:boss()
        if boss and self:invulnerable(boss) then return false, "no other target while kiting" end
        return false, "no valid target"
    end
    local ok, why = self:baseCanUse(p.anchor)
    if not ok then return false, why end
    if p.ground and not self:isInRange(p.loc, self:range(), true, self.settings.canFly) then return false, "cast location out of range" end
    self.lastHits = p.hits
    return true, nil
end

function H:use(target, location)
    if not self:isAmmoLoaded() then return Crossbow.use(self, target, location) end
    local p = self:pick(target)
    if not p then return end
    local loc = location or p.loc
    if p.ground then
        if not self:isInRange(loc, self:range(), true, self.settings.canFly) then return end
        self:super():use(nil, loc)
    else
        self:super():use(p.anchor, loc)
    end
end

function H:kiteSpot(boss)
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local pLoc, bLoc = me:getLocation(), boss:getLocation()
    local dist = pLoc:getDistanceXY(bLoc)
    local keep = self.settings.kiteDistance or 80
    if dist >= keep then return nil end
    local step = math.max(self.settings.kiteStep or 45, keep - dist)
    local spot
    if dist < 1 then
        local f = boss.e:get_facing() or { x = 0, y = -1 }
        spot = pLoc:offset(f.x * step, f.y * step)
    else
        spot = pLoc:offset((pLoc.X - bLoc.X) / dist * step, (pLoc.Y - bLoc.Y) / dist * step)
    end
    local safe = core.nav.find_safe_cell(spot:grid(), { target = bLoc:grid(), max_distance = self:range(), target_rarity = RARITY_KEYS[boss:getRarity()], reachable = false })
    if safe and safe.safe then spot = Poe.Loc(safe.x, safe.y) end
    local cell = spot:grid()
    local walk = core.nav.find_walkable_cell(cell.x, cell.y, 20, { reachable = true })
    return walk and Poe.Loc(walk.x, walk.y) or spot
end

function H:walkTo(loc)
    if self.moveTicket then
        local done, why = core.combat.poll_action(self.moveTicket)
        if not done and why == "pending" then return end
        self.moveTicket = nil
    end
    local w = loc:toWorld()
    local ctx = core.combat.get_context({ unattended = true })
    if not w or not ctx then return end
    if self.moveHandle then
        local r = core.movement.update_request(self.moveHandle, w, ctx)
        if r and not MOVE_ENDED[r.state] then
            self.lastKiteMove = Poe.now()
            return
        end
        self:stopTravel()
    end
    local r = core.combat.move_to(w, ctx, { flags = 0, options = 3 })
    if not r then return end
    self.moveTicket, self.moveHandle = r.ticket, r.handle
    self.lastKiteMove = Poe.now()
end

function H:tryMove()
    local boss = self:boss()
    local immune, why = false, nil
    if boss then immune, why = self:invulnerable(boss) end
    if not immune then
        self.kiteNote = nil
        return false
    end
    local spot = self:kiteSpot(boss)
    if not spot then
        self.kiteNote = "holding kite distance: " .. why
        return false
    end
    self.kiteAt = Poe.now()
    self.kiteNote = "kiting: " .. why
    if Poe.now() - (self.lastKiteMove or -math.huge) >= (self.settings.kiteMoveInterval or 80) then self:walkTo(spot) end
    return true
end

function H:travel(destination, locations, costs)
    return self:tryMove()
end

function H:stopTravel()
    local handle = self.moveHandle
    self.moveHandle = nil
    if handle then core.movement.release_request(handle) end
end

function H:onPulse()
    if self.moveHandle and Poe.now() - (self.kiteAt or 0) > KITE_IDLE_MS then self:stopTravel() end
end

function H:shouldPreventMovement(target)
    local boss = self:boss(target)
    if boss and self:invulnerable(boss) then return false end
    return Crossbow.shouldPreventMovement(self, target)
end

function H:getCurrentMaxSkillDistance()
    return self:range(), self.settings.canFly ~= false
end

function H:debugText()
    return "last cone hits: " .. tostring(self.lastHits or "-") .. (self.kiteNote and " | " .. self.kiteNote or "")
end

return H
