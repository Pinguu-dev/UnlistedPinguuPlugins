local PATH = "Metadata/Items/Currency/"

local Orbs = { ORB = {}, KEY_OF = {} }

Orbs.LIST = {
    { key = "wisdom", id = PATH .. "CurrencyIdentification", name = "Scroll of Wisdom", short = "Wisdom" },
    { key = "transmute", id = PATH .. "CurrencyUpgradeToMagic", name = "Orb of Transmutation", short = "Transmutation" },
    { key = "aug", id = PATH .. "CurrencyAddModToMagic", name = "Orb of Augmentation", short = "Augmentation" },
    { key = "alch", id = PATH .. "CurrencyUpgradeToRare", name = "Orb of Alchemy", short = "Alchemy" },
    { key = "regal", id = PATH .. "CurrencyUpgradeMagicToRare", name = "Regal Orb", short = "Regal" },
    { key = "exalt", id = PATH .. "CurrencyAddModToRare", name = "Exalted Orb", short = "Exalted" },
    { key = "chaos", id = PATH .. "CurrencyRerollRare", name = "Chaos Orb", short = "Chaos" },
    { key = "vaal", id = PATH .. "CurrencyCorrupt", name = "Vaal Orb", short = "Vaal" },
}

for _, o in ipairs(Orbs.LIST) do
    Orbs.ORB[o.key] = o
    Orbs.KEY_OF[o.id] = o.key
end

return Orbs
