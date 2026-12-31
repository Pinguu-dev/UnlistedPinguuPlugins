local Data = {
    {
        name = "Sorcerer Speed Alt Leveling",
        author = "Lazy Exile",
        class = "Sorceress",
        gear = {
            { slot = "Helm1", name = "Wings of Caelyn", from = 1 },
            { slot = "Helm1", name = "Thrillsteel", from = 27 },
            { slot = "BodyArmour1", name = "Foxshade", from = 1 },
            { slot = "BodyArmour1", name = "Tabula Rasa", from = 1 },
            { slot = "BodyArmour1", name = "The Wanderer", from = 1 },
            { slot = "Gloves1", name = "Northpaw", from = 1 },
            { slot = "Gloves1", name = "Jarngreipr", from = 6 },
            { slot = "Gloves1", name = "Lochtonial Caress", from = 16 },
            { slot = "Boots1", name = "Seven-League Step", from = 1 },
            { slot = "Amulet1", name = "Surefooted Sigil", from = 8 },
            { slot = "Belt1", name = "Midnight Braid", from = 1 },
            { slot = "Ring1", name = "Blackheart", from = 1 },
            { slot = "Ring1", name = "Polcirkeln", from = 12 },
            { slot = "Ring2", name = "Blackheart", from = 1 },
            { slot = "Weapon1", name = "Redbeak", from = 1 },
            { slot = "Weapon1", name = "Agnar", from = 9 },
            { slot = "Offhand1", name = "Redbeak", from = 1 },
            { slot = "Weapon2", name = "Greentusk", from = 1 },
            { slot = "Offhand2", name = "Greentusk", from = 1 },
            { slot = "Ring2", name = "Sapphire Ring", base = "Sapphire Ring", from = 41, least = 3, mods = {
                "+26% to Fire Resistance", "+26% to Cold Resistance", "Adds 3 to 6 Fire damage to Attacks",
                "9% increased Cast Speed", "Adds 1 to 10 Lightning damage to Attacks", "Adds 9 to 15 Cold damage to Attacks",
            } },
            { slot = "Flask1:0", name = "Best life flask", class = "LifeFlask", from = 1 },
            { slot = "Flask1:0", name = "Transcendent Life Flask", base = "Transcendent Life Flask", from = 50, mods = { "Instant Recovery", "50% reduced Amount Recovered" } },
            { slot = "Flask1:1", name = "Best mana flask", class = "ManaFlask", from = 1 },
            { slot = "Flask1:1", name = "Transcendent Mana Flask", base = "Transcendent Mana Flask", from = 50, mods = {
                "Gains 0.2 Charges per Second", "Instant Recovery", "50% reduced Amount Recovered",
            } },
            { slot = "Charm1:0", name = "Stone Charm", base = "Stone Charm", from = 8, mods = { "Recover 8 Life when Used" } },
            { slot = "Charm1:0", name = "Antidote Charm", base = "Antidote Charm", from = 24, mods = {
                "26% Chance to gain a charge when you kill an enemy", "21% increased Duration",
            } },
            { slot = "Charm1:1", name = "Stone Charm", base = "Stone Charm", from = 8, mods = { "Recover 8 Life when Used" } },
        },
        stages = {
            {
                from = 1, to = 40,
                passives = {
                "energy_shield15", "intelligence21", "intelligence20", "intelligence19", "witch_sorceress_notable2", "attributes39",
                "intelligence81", "attributes40", "intelligence5", "shadow_monk_notable1", "evasion_and_energy_shield26",
                "evasion_and_energy_shield35_", "evasion_and_energy_shield27", "shadow_monk_notable2", "cold28", "cold39__", "cold29", "dexterity5",
                "dexterity10", "dexterity11", "attack13_", "attack14", "attack16", "dexterity39", "dexterity40", "frenzy_charges2",
                "frenzy_charges1", "frenzy_charges7_", "elemental27", "elemental26", "elemental16", "elemental32", "elemental18", "elemental25",
                "elemental28", "dexterity34", "attributes36", "dexterity12_", "elemental_attacks6", "elemental_attacks8", "dexterity54",
                "attack_speed57", "attack_speed58", "attack_speed60_", "attack_speed46", "attack_speed37", "attack6", "attack2", "attack5",
                "attack_speed47", "dexterity55", "dexterity82_", "dexterity81", "attributes9", "dexterity80", "attributes37", "attributes20-",
                "attributes19", "dexterity64", "attributes47", "attributes43", "dexterity6",
                },
                skills = {
                    { id = "Metadata/Items/Gems/SkillGemBloodiedBlade", from = 1, supports = {
                        "Metadata/Items/Gems/SupportGemPrimalArmamentTwo",
                        "Metadata/Items/Gems/SupportGemMartialTempoTwo",
                        "Metadata/Items/Gem/SupportGemCadence",
                        "Metadata/Items/Gems/SupportGemRageThree",
                    } },
                    { id = "Metadata/Items/Gems/SkillGemChargedSlash", from = 1, supports = {
                        "Metadata/Items/Gems/SupportGemMartialTempoTwo",
                        "Metadata/Items/Gems/SupportGemPrimalArmamentTwo",
                        "Metadata/Items/Gem/SupportGemCadence",
                        "Metadata/Items/Gems/SupportGemConcentratedEffect",
                    } },
                    { id = "Metadata/Items/Gems/SkillGemHeraldOfIce", from = 10, supports = {
                        "Metadata/Items/Gems/SupportGemColdMastery",
                        "Metadata/Items/Gem/SupportGemEmbitter",
                        "Metadata/Items/Gems/SupportGemPrimalArmamentTwo",
                        "Metadata/Items/Gems/SupportGemMagnifiedEffectTwo",
                    } },
                    { id = "Metadata/Items/Gem/SkillGemFreezingMark", from = 22, supports = {
                        "Metadata/Items/Gems/SupportGemChargedMark",
                        "Metadata/Items/Gems/SupportGemMarkOfSiphoningTwo",
                        "Metadata/Items/Gems/SupportGemEternalMark",
                        "Metadata/Items/Gems/SupportGemPersistenceTwo",
                    } },
                },
                rotation = {
                    { id = "herald_of_ice", name = "Herald of Ice" },
                    { id = "freezing_mark", name = "Freezing Mark", conditions = { { label = "Enemy rarity >=", value = 3 } } },
                    { id = "channelled_bloodied_blade", name = "Bloodied Blade" },
                    { id = "charged_slash", name = "Charged Slash", during = "channelled_bloodied_blade" },
                },
            },
            {
                from = 41, to = 65,
                passives = {
                "energy_shield15", "intelligence21", "intelligence20", "intelligence19", "witch_sorceress_notable2", "attributes39",
                "intelligence81", "attributes40", "intelligence5", "shadow_monk_notable1", "evasion_and_energy_shield26",
                "evasion_and_energy_shield35_", "evasion_and_energy_shield27", "shadow_monk_notable2", "cold28", "cold39__", "cold29", "dexterity5",
                "dexterity10", "dexterity11", "attack13_", "attack14", "attack16", "dexterity39", "dexterity40", "frenzy_charges2",
                "frenzy_charges1", "frenzy_charges7_", "elemental27", "elemental26", "elemental16", "elemental32", "elemental18", "elemental25",
                "elemental28", "dexterity34", "attributes36", "dexterity12_", "elemental_attacks6", "elemental_attacks8", "dexterity54",
                "dexterity55", "dexterity82_", "dexterity81", "attributes9", "dexterity80", "attributes37", "azmerianimals32", "azmerianimals37",
                "azmerianimals68", "azmerianimals61", "azmerianimals67", "attributes20-", "attributes19", "dexterity64", "attributes43",
                "azmerianimals28", "azmerianimals29", "azmerianimals30", "attributes47", "bleed54", "bleed56", "bleed57", "bleed58",
                "movement_speed5", "movement_speed4", "movement_speed9", "attack_speed57", "attack_speed58", "attack_speed60_", "dexterity6",
                "attack41__", "attack42", "attack43", "attack_speed46", "attack_speed37", "attack45",
                },
                skills = {
                    { id = "Metadata/Items/Gems/SkillGemEviscerate", from = 41, supports = {
                        "Metadata/Items/Gems/SupportGemPrimalArmamentTwo",
                        "Metadata/Items/Gems/SupportGemIceBiteTwo",
                        "Metadata/Items/Gems/SupportGemCloseCombatTwo",
                        "Metadata/Items/Gem/SupportGemTwofold",
                    } },
                    { id = "Metadata/Items/Gems/SkillGemEngage", from = 1, supports = {
                        "Metadata/Items/Gems/SupportGemMartialTempoTwo",
                        "Metadata/Items/Gems/SupportGemAncestralAdvantage",
                        "Metadata/Items/Gem/SupportGemAncestralCallTwo",
                        "Metadata/Items/Gems/SupportGemProfusionTwo",
                    } },
                    { id = "Metadata/Items/Gem/SkillGemFreezingMark", from = 22, supports = {
                        "Metadata/Items/Gems/SupportGemChargedMark",
                        "Metadata/Items/Gems/SupportGemMarkOfSiphoningTwo",
                        "Metadata/Items/Gems/SupportGemEternalMark",
                        "Metadata/Items/Gems/SupportGemPersistenceTwo",
                    } },
                    { id = "Metadata/Items/Gems/SkillGemInfernalCry", from = 6, supports = {
                        "Metadata/Items/Gem/SupportGemTireless",
                        "Metadata/Items/Gem/SupportGemRagingCry",
                    } },
                    { id = "Metadata/Items/Gems/SkillGemHeraldOfIce", from = 10, supports = {
                        "Metadata/Items/Gems/SupportGemColdMastery",
                        "Metadata/Items/Gem/SupportGemEmbitter",
                        "Metadata/Items/Gems/SupportGemPrimalArmamentTwo",
                        "Metadata/Items/Gems/SupportGemMagnifiedEffectTwo",
                    } },
                },
                rotation = {
                    { id = "herald_of_ice", name = "Herald of Ice" },
                    { id = "engage", name = "Engage", set = 2 },
                    { id = "freezing_mark", name = "Freezing Mark", conditions = { { label = "Enemy rarity >=", value = 3 } } },
                    { id = "infernal_cry", name = "Infernal Cry", conditions = { { label = "I have buff with stacks >=", value = "frenzy_charge", count = 1 } } },
                    { id = "eviscerate", name = "Eviscerate", set = 1 },
                },
            },
        },
    },
}

local sorcerer = Data[1]

local function with_passives(k, passives)
    local stage = table.clone(sorcerer.stages[k])
    stage.passives = passives
    return stage
end

Data[2] = {
    name = "Duelist Speed Alt Leveling",
    author = sorcerer.author,
    class = "Duelist",
    rotations = sorcerer.name,
    gear = sorcerer.gear,
    stages = {
        with_passives(1, {
        "projectiles18", "attack_speed2_", "attack_speed14", "attack_speed1", "projectiles21_", "duelist_mercenary_notable2",
        "dexterity28", "strength43", "dexterity33", "attributes67", "dexterity66", "attack7", "attack10", "attack11", "dexterity65_",
        "immobilisation1", "immobilisation4", "immobilisation5", "immobilisation6", "strength87", "dexterity64", "attributes19",
        "attributes20-", "attributes37", "dexterity75", "dexterity76", "attributes8_", "dexterity77", "attack_speed42", "attack_speed45",
        "attack_speed43", "attack_speed35", "companions58", "companions59", "companions54", "attack_speed9", "attack_speed22",
        "attack_speed24", "attack_speed20", "dexterity80", "attributes9", "dexterity81", "dexterity82_", "movement_speed5",
        "movement_speed4", "movement_speed9",
        }),
        with_passives(2, {
        "projectiles18", "attack_speed2_", "attack_speed1", "attack_speed14", "projectiles21_", "duelist_mercenary_notable2",
        "dexterity28", "strength43", "dexterity33", "attributes67", "dexterity66", "attack7", "attack10", "attack11", "dexterity65_",
        "immobilisation1", "immobilisation4", "immobilisation5", "immobilisation6", "strength87", "dexterity64", "attributes19",
        "attributes20-", "attributes37", "companions58", "companions59", "companions54", "dexterity75", "dexterity76", "attributes8_",
        "dexterity77", "attack_speed42", "attack_speed45", "attack_speed43", "attack_speed35", "attack_speed9", "attack_speed22",
        "attack_speed24", "attack_speed20", "azmerianimals32", "azmerianimals37", "azmerianimals68", "dexterity80", "azmerianimals61",
        "azmerianimals67", "attributes9", "dexterity81", "dexterity82_", "movement_speed5", "movement_speed4", "movement_speed9",
        "attributes47", "bleed54", "bleed56", "bleed57", "bleed58", "attributes43", "azmerianimals28", "azmerianimals29",
        "azmerianimals30", "dexterity55", "dexterity54", "attack6", "attack2", "attack5", "dexterity12_", "elemental_attacks6",
        "elemental_attacks8", "attributes36", "dexterity34", "elemental28", "elemental25", "elemental18", "elemental32", "elemental16",
        "elemental26", "elemental27", "dexterity40", "frenzy_charges2", "frenzy_charges1", "frenzy_charges7_",
        }),
    },
}

return Data
