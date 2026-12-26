local NAMES = {
    AdditionalChains = { "Chaining" },
    AdditionalProjectiles = { "Additional Projectiles", true },
    AlwaysBleed = { "Always Bleeds" },
    AlwaysPoison = { "Always Poisons" },
    AreaOfEffect = { "Increased Area of Effect" },
    ArmourPenetration = { "Breaks Armour" },
    BlindingAura = { "Blinding Aura" },
    Bombardier = { "Bombardier" },
    BoneArmour = { "Bone Armour" },
    BurningGroundOnDeath = { "Burning Ground on Death" },
    BurningGroundTrail = { "Trail of Fire" },
    CannotLeech = { "Cannot be Leeched" },
    ChaosResistance = { "Chaos Resistant" },
    ChilledGroundOnDeath = { "Chilled Ground on Death" },
    ChilledGroundTrail = { "Trail of Ice" },
    ColdResistance = { "Cold Resistant" },
    CorpseExploder = { "Explodes Nearby Corpses", true },
    CriticalStrikeChance = { "Extra Crits", true },
    DamageGainedAsChaos = { "Extra Chaos Damage" },
    DamageGainedAsCold = { "Extra Cold Damage" },
    DamageGainedAsFire = { "Extra Fire Damage" },
    DamageGainedAsLightning = { "Extra Lightning Damage" },
    EnergyShieldAura = { "Energy Shield Aura" },
    ExtraArmour = { "Armoured" },
    ExtraEnergyShield = { "Extra Energy Shield" },
    ExtraEvasion = { "Evasive" },
    FireResistance = { "Fire Resistant" },
    FlameBeacons = { "Periodic Fire Explosions" },
    Flamewaller = { "Conjures Flamewalls" },
    FlaskRemovalAura = { "Siphons Flask Charges", true },
    FreezeDamageIncrease = { "All Damage Chills" },
    FrostBeacons = { "Periodic Cold Explosions" },
    GlacialPrison = { "Conjures Ice Prisons", true },
    HealingNova = { "Heals Allies, Suppresses Recovery" },
    HinderAura = { "Hinder Aura" },
    IgniteChanceIncrease = { "All Damage Ignites" },
    ImmuneAura = { "Periodic Invulnerability Aura", true },
    ImmuneAuraMinion = { "Periodic Invulnerability Aura", true },
    ImmuneToSlow = { "Slow Resistant" },
    ImmuneToStun = { "Cannot be Stunned" },
    ImpaleChance = { "Impales" },
    IncreasedAccuracy = { "Accurate" },
    IncreasedSpeed = { "Hasted", true },
    IncreasedSpeedAura = { "Haste Aura" },
    IsHexproof = { "Hexproof" },
    LifeRegenerationRatePercentage = { "Regenerates Life" },
    LightningBeacons = { "Periodic Lightning Explosions" },
    LightningMirage = { "Lightning Mirage When Hit", true },
    LightningResistance = { "Lightning Resistant" },
    LightningStorms = { "Conjures Lightning Storms" },
    MagmaBarrier = { "Magma Barrier", true },
    ManaSiphonAura = { "Siphons Mana", true },
    MinionsTakeLifeInstead = { "Damage Taken From Minions First" },
    ModReducedCritMulti = { "Crit Resistant" },
    PeriodicEnrage = { "Periodically Enrages", true },
    PhysicalDamageAura = { "Physical Damage Aura" },
    PreventRecoveryAura = { "Prevents Recovery Above 50%", true },
    PrismaticBeacons = { "Periodic Prismatic Explosions" },
    ProjectilesGainDamage = { "Far Shot" },
    ProximalTangibility = { "Proximal Tangibility", true },
    ResistanceAura = { "Elemental Resistance Aura" },
    RevivesMinions = { "Reviving Minions" },
    ShockChanceIncrease = { "All Damage Shocks" },
    ShockedGroundOnDeath = { "Shocked Ground on Death" },
    ShockedGroundTrail = { "Trail of Lightning" },
    ShroudWalker = { "Shroud Walker", true },
    SmokeClone = { "Smoke Clone" },
    SoulEater = { "Soul Eater", true },
    SpecialBloodbound = { "Bloodbound" },
    SpawningWatchers = { "Watchers" },
    StrongerMinions = { "Powerful Minions" },
    StunDamageIncrease = { "Stuns" },
    StunResilience = { "Stun Resistant" },
    TemporalAura = { "Temporal Bubble", true },
    VolatilePlants = { "Volatile Plants", true },
    VolatileRocks = { "Volatile Crag", true },
}

local SAME = { ["Resists Aura"] = "Elemental Resistance Aura", ["Speed Aura"] = "Haste Aura" }
local ROLLED = { prefix = true, suffix = true }

local Labels = {}
local made = {}

local function label(id)
    local known = made[id]
    if known then return known end
    local key, tier = id:gsub("^PlayerMonster", ""):gsub("^Monster", ""):gsub("Hidden", ""):match("^(.-)(%d*)$")
    local hit = NAMES[key]
    if hit then
        known = { text = (tonumber(tier) or 1) > 1 and "Empowered " .. hit[1] or hit[1], danger = hit[2] == true }
    else
        known = { text = key:gsub("(%l)(%u)", "%1 %2"), danger = false }
    end
    made[id] = known
    return known
end

function Labels.mods(list)
    local out, seen = {}, {}
    for _, m in ipairs(list) do
        if ROLLED[m.generation] and m.id then
            local l = label(m.id)
            if not seen[l.text] then
                seen[l.text] = true
                out[#out + 1] = l
            end
        end
    end
    table.sort(out, function(a, b)
        if a.danger ~= b.danger then return a.danger end
        return a.text < b.text
    end)
    return out
end

function Labels.buffs(list, mods, now)
    local taken, out = {}, {}
    for _, m in ipairs(mods) do taken[m.text:lower()] = true end
    for _, b in ipairs(list) do
        local text = SAME[b.display_name] or b.display_name
        if text and text ~= "" and not b.debuff and not b.invisible and not taken[text:lower()] then
            taken[text:lower()] = true
            local left = b.time_left
            local timed = left and b.time_max and b.time_max > 0 and left > 0 and left < 3600
            out[#out + 1] = { text = text, ends = timed and now + left * 1000 or nil }
        end
    end
    table.sort(out, function(a, b) return a.text < b.text end)
    return out
end

return Labels
