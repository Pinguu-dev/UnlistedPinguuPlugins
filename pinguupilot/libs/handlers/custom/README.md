# Custom skill handlers

1. Copy `CustomExampleSkillHandler.lua` to `MyThingSkillHandler.lua` in this folder.
2. Add `"MyThingSkillHandler"` to `list.lua`.
3. Save. Co-Pilot reloads, the handler shows up in every skill's **Handler** dropdown and in the **Handlers** tab.

## Skeleton

```lua
local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local H = SkillHandler:extend()
H.shortName = "My Thing"
H.description = "Shown under the dropdown."
H:setCanHandle(function(info) return info.id == "my_skill_id" end)
H.settings = { range = 60, canFly = true, minRarity = ERarity.Rare, mode = "A" }
H.settingOptions = { mode = { "A", "B" } }

function H:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if target == nil then return false, "no target" end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    return true, nil
end

return H
```

Settings get a UI automatically: number -> number field, boolean -> switch, a key containing `Rarity` -> rarity dropdown, a string listed in `settingOptions` -> dropdown, other strings -> text field. Values are saved per skill.

## Lifecycle (every tick, while the combat key is active)

| Method | When |
|---|---|
| `onPulse()` | every tick, before anything else |
| `onSkillExecute()` | the game started this skill (any source) |
| `updateTarget(target)` | every tick; channel handlers aim / release here |
| `canUse(target)` -> `ok, reason` | rotation and combos, top to bottom |
| `use(target, location)` | after `canUse` said yes |
| `shouldPreventMovement(target)` | true while your action must not be interrupted |
| `travel(dest, locations, costs)` | travel key held, orbwalker, or the bot walking (the last two only when the handler was picked in the dropdown, not with Auto); `locations`/`costs` = path to `dest`. Return true while the skill moves you, false to walk |
| `stopAttacking()` / `stopTravel()` | the combat / travel key was let go |
| `debugText()` | optional, shown live in the skill's panel |

## Useful calls

- Casting: `self:super():use(target, location)`, `self:useOnSelf()`, `self:useAt(loc)`, `self:startAction(target, loc)`, `self:stopAction()`, `self:releaseSkill()`, `self:updateActionLocation(target, loc)`, `self:useAuraAction(true|false|count)`, `self:interact(actor)`, `self:useSkillKey(skillKey, target, loc)`
- Checks: `self:baseCanUse(target, { cost = false, cooldown = false, conditions = false })`, `self:isInRange(target|loc, range, lineOfSight, canFly)`, `self:isCurrentAction()`, `self:getChannelDurationMs()`
- Stats: `self:getStat("attack_duration_ms")`, `self:hasStat(name)`, `self:getPlayerStat(name)`, `self:getRage()`, `self:getComboCount()`, `self:getAssociatedBuffs()`, `self:calculateAnimationDuration()`
- World (`Poe`): `getLocalPlayer()`, `getPotentialCombatTargets(range)`, `getActorsByMetaPath(path)`, `getActorsByAnimatedMetaPath(ao)`, `getUseableCorpses(range)`, `countEnemiesAround(loc, r)`, `hasLineOfSight(a, b, canFly)`, `getCursorLocation()`, `isInDanger(loc)`, `findSkill(id)`, `skillStat(id, name)`, `cached(key, fn)` (once per tick), `now()` (ms)
- Actor: `getLocation()`, `getDistanceToPlayer()`, `getRarity()`, `hasBuff(id)`, `getBuffCharges(id)`, `getHpPercentage()`, `isCullable()`, `getCloseAttackableEnemyCount(r)`, `getAnimatedMetaPath()`, `getObjectSize()`, `isAlive()`, `getActorId()`; raw entity: `actor.e`
- Locations are grid cells: `Poe.Loc(x, y)`, `loc:getDistanceXY(other)`, `loc:towards(other, dist)`, `loc:offset(dx, dy)`

Inherit from an existing handler with `local Base = require("handlers.SnipeSkillHandler")` and `Base:extend()`.
