local W = require("bot.widgets")

local P = {}

local ITEM = "Art/2DItems/"
local TREE = "Art/2DArt/SkillIcons/passives/AtlasTrees/"
local TABLET = ITEM .. "Currency/PrecursorTablets/PrecursorTablet"

P.PATHS = {
    abyss = TREE .. "AbyssNotable1.dds",
    alchemy = ITEM .. "Currency/CurrencyUpgradeToRare.dds",
    biome = TREE .. "ForestBiome.dds",
    book = ITEM .. "QuestItems/Skillbooks/AbyssAtlasSkillBook.dds",
    boss = TREE .. "BossNotablePlusOneLevel.dds",
    breach = ITEM .. "Currency/Breach/Breachstone.dds",
    chaos = ITEM .. "Currency/CurrencyRerollRare.dds",
    chest = TREE .. "StrongboxNode1.dds",
    citadel = TREE .. "CityBiome.dds",
    cleansed = ITEM .. "Currency/Harvest/SacredLifeforce.dds",
    corrupted = ITEM .. "Currency/CurrencyVaal.dds",
    delirium = ITEM .. "Maps/DeliriumFragment.dds",
    divine = ITEM .. "Currency/CurrencyModValues.dds",
    essence = ITEM .. "Currency/Essence/LifeEssenceLesser.dds",
    exalted = ITEM .. "Currency/CurrencyAddModToRare.dds",
    exiles = TREE .. "AnarchyNotable1.dds",
    expedition = ITEM .. "Currency/Expedition2/ExpeditionLogbook5.dds",
    experience = TREE .. "BossNotableGrantMoreExperience.dds",
    gem = ITEM .. "Gems/UncutSkillGem.dds",
    gold = ITEM .. "Currency/Ruthless/CoinPileTier2.dds",
    items = TREE .. "BossNotableDropMoreItems.dds",
    jade = TREE .. "WaterBiome.dds",
    logbook = ITEM .. "Currency/Expedition2/ExpeditionLogbook5.dds",
    map_node = TREE .. "Mapnode.dds",
    mirror = ITEM .. "Currency/CurrencyDuplicate.dds",
    monoliths = TREE .. "StoneCircles.dds",
    omen = ITEM .. "Currency/Omens/VoodooOmens1Dark.dds",
    pack = TREE .. "ItemQuantityandRarity.dds",
    playerhideout = TREE .. "MapDuplication.dds",
    points = TREE .. "AtlasMasteryGeneric.dds",
    portal = ITEM .. "Currency/CurrencyPortal.dds",
    regal = ITEM .. "Currency/CurrencyUpgradeMagicToRare.dds",
    ritual = ITEM .. "Currency/Ritual/VoodooKingEffigy.dds",
    shrines = TREE .. "Shrines.dds",
    strongbox = TREE .. "StrongboxNotable1.dds",
    tablet = TABLET .. "Generic.dds",
    tablet_abyss = TABLET .. "Abyss.dds",
    tablet_boss = TABLET .. "Boss.dds",
    tablet_breach = TABLET .. "Breach.dds",
    tablet_delirium = TABLET .. "Delirium.dds",
    tablet_expedition = TABLET .. "Expedition.dds",
    tablet_ritual = TABLET .. "Ritual.dds",
    tablet_temple = TABLET .. "Incursion.dds",
    unique = TREE .. "UniqueMaps.dds",
    vaal = TREE .. "AlvaNotable1.dds",
    vaaltemple = TABLET .. "Incursion.dds",
    waystone = ITEM .. "Maps/EndgameMaps/EndgameMap15.dds",
    wildwood = TREE .. "MoreWildWisps.dds",
    wisdom = ITEM .. "Currency/CurrencyIdentification.dds",
}

function P.draw(p, x, y, size, picture, icon, color, alpha)
    local path = P.PATHS[picture] or picture
    if path then
        local _, why = p:image(x, y, path, { size = size, tint = { 255, 255, 255, alpha or 255 } })
        if why ~= "missing" then return end
    end
    local small = math.floor(size * 0.62)
    local inset = (size - small) / 2
    p:icon(x + inset, y + inset, W.icon(icon) or W.icon("sparkles") or "x", { size = small, color = { color[1], color[2], color[3], alpha or 255 } })
end

return P
