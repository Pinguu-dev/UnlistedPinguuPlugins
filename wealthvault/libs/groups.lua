local Groups = {}

Groups.LIST = {
    { key = "currency", label = "Currency", color = { 92, 200, 250, 255 } },
    { key = "tablets", label = "Tablets", color = { 167, 139, 250, 255 } },
    { key = "waystones", label = "Waystones", color = { 96, 130, 246, 255 } },
    { key = "uniques", label = "Uniques", color = { 251, 146, 90, 255 } },
    { key = "gems", label = "Gems", color = { 45, 212, 191, 255 } },
    { key = "sockets", label = "Runes", color = { 244, 114, 182, 255 } },
    { key = "essences", label = "Essences", color = { 129, 220, 130, 255 } },
    { key = "omens", label = "Omens", color = { 248, 113, 113, 255 } },
    { key = "league", label = "League", color = { 250, 204, 110, 255 } },
    { key = "other", label = "Other", color = { 148, 163, 184, 255 } },
}

local OF = {
    Currency = "currency", Vaal = "currency", PrecursorTablets = "tablets", Essences = "essences", Ritual = "omens", UncutGems = "gems", LineageSupportGems = "gems",
    SkillGems = "gems", SoulCores = "sockets", Idols = "sockets", Runes = "sockets", Fragments = "league", Abyss = "league", Expedition = "league", Delirium = "league",
    Breach = "league", Verisium = "league", Forgemarks = "league", Waystones = "waystones",
}
local CLASS = { Map = "waystones", TowerAugmentation = "tablets", StackableCurrency = "currency", SoulCore = "sockets" }

Groups.BY_KEY = {}
for _, g in ipairs(Groups.LIST) do Groups.BY_KEY[g.key] = g end

function Groups.of(row, kind, line)
    if row.rarity == "unique" then return "uniques" end
    return line and (OF[line.type] or OF[line.category]) or OF[kind] or CLASS[row.class] or tostring(row.class):find("Gem", 1, true) and "gems" or "other"
end

return Groups
