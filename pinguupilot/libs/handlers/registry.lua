local Registry = {}

Registry.HandlerNames = {
    "OffensiveSkillHandler",
    "CrossbowSkillHandler",
    "CrossbowAmmoSkillHandler",
    "TravelSkillHandler",
    "PalmTravelSkillHandler",
    "AuraSkillHandler",
    "SummonSkillHandler",
    "TriggeredSkillHandler",
    "AncestralWarriorTotemSkillHandler",
    "ArtilleryBallistaSkillHandler",
    "BarrageSkillHandler",
    "BlinkSkillHandler",
    "BonestormSkillHandler",
    "ChargedStaffSkillHandler",
    "ContagionSkillHandler",
    "CullTheWeakSkillHandler",
    "DarkEffigySkillHandler",
    "DetonateDeadSkillHandler",
    "ElectrocutingArrowSkillHandler",
    "ElementalInvocationSkillHandler",
    "ElementalSunderingSkillHandler",
    "ExplosiveSpearSkillHandler",
    "FireballSkillHandler",
    "FlameWallSkillHandler",
    "FreezingMarkSkillHandler",
    "FreezingSalvoSkillHandler",
    "GasArrowSkillHandler",
    "GatheringStormSkillHandler",
    "HexblastSkillHandler",
    "IceNovaSkillHandler",
    "IceShotSkillHandler",
    "KillingPalmSkillHandler",
    "LightningRodSkillHandler",
    "LightningSpearSkillHandler",
    "LightningWarpSkillHandler",
    "MaulSkillHandler",
    "OrbOfStormsSkillHandler",
    "PainOfferingSkillHandler",
    "ParrySkillHandler",
    "PerfectStrikeSkillHandler",
    "PrimalStrikeSkillHandler",
    "RaiseZombieSkillHandler",
    "RakeSkillHandler",
    "RampageSkillHandler",
    "ShockwaveTotemSkillHandler",
    "SnipersMarkSkillHandler",
    "SnipeSkillHandler",
    "SoulOfferingSkillHandler",
    "StormLanceSkillHandler",
    "SummonRhoaMountSkillHandler",
    "TailwindSkillHandler",
    "TempestBellSkillHandler",
    "TempestFlurrySkillHandler",
    "TornadoShotSkillHandler",
    "ToxicGrowthSkillHandler",
    "TwisterSkillHandler",
    "UnboundAvatarSkillHandler",
    "UnearthSkillHandler",
    "VoltaicMarkSkillHandler",
    "WhirlingSlashSkillHandler",
    "FollowerBlinkSkillHandler",
    "DebugSpamSkillHandler",
}

Registry.List = {}
Registry.NameMap = {}
Registry.NamesByHandler = {}
Registry.Labels = {}
Registry.Errors = {}

local function add(name, module)
    local ok, handler = pcall(require, module)
    if not ok or type(handler) ~= "table" then
        Registry.Errors[#Registry.Errors + 1] = name .. ": " .. tostring(handler)
        return
    end
    Registry.List[#Registry.List + 1] = handler
    Registry.NameMap[name] = handler
    Registry.NamesByHandler[handler] = name
    Registry.Labels[#Registry.Labels + 1] = handler.shortName or name
end

for _, name in ipairs(Registry.HandlerNames) do add(name, "handlers." .. name) end

local okList, customNames = pcall(require, "handlers.custom.list")
if okList and type(customNames) == "table" then
    for _, name in ipairs(customNames) do add(name, "handlers.custom." .. name) end
end

function Registry.ByName(name)
    return Registry.NameMap[name]
end

function Registry.NameOf(handler)
    return Registry.NamesByHandler[handler]
end

function Registry.IndexOf(name)
    for i, h in ipairs(Registry.List) do
        if Registry.NamesByHandler[h] == name then return i end
    end
    return nil
end

function Registry.GetDefault(info)
    if info == nil then return "OffensiveSkillHandler" end
    if info.stat("skill_is_triggered") ~= 0 then return "TriggeredSkillHandler" end
    for i = #Registry.List, 1, -1 do
        local h = Registry.List[i]
        local ok, yes = pcall(h.canHandle, info)
        if ok and yes and not h.manualOnly then return Registry.NamesByHandler[h] end
    end
    return "OffensiveSkillHandler"
end

return Registry
