local Rules = {}

local function set(list)
    local out = {}
    for _, v in ipairs(list) do out[v] = true end
    return out
end

local GEMS = set({ "Active Skill Gem", "Support Skill Gem", "Meta Skill Gem", "UncutSkillGemStackable", "UncutSupportGemStackable", "UncutReservationGemStackable" })
local FLASKS = set({ "LifeFlask", "ManaFlask", "UtilityFlask" })
local JEWELS = set({ "Jewel", "AbyssJewel" })
local RELICS = set({ "Relic", "SmallRelic", "MediumRelic", "LargeRelic", "SanctumSpecialRelic" })
local LOGBOOKS = set({ "ExpeditionLogbook", "Expedition2Logbooks" })
local KEYS = set({ "MapFragment", "AtlasCurrency", "MiscMapItem", "VaultKey", "PinnacleKeyStackable", "UltimatumKey", "ItemisedSanctum" })
local WEAPONS = set({
    "Claw", "Dagger", "Wand", "One Hand Sword", "One Hand Axe", "One Hand Mace", "Bow", "Staff", "Two Hand Sword", "Two Hand Axe",
    "Two Hand Mace", "Quiver", "Sceptre", "Warstaff", "Spear", "Crossbow", "Focus", "Flail", "Talisman", "TrapTool", "FishingRod",
})
local ARMOUR = set({ "Gloves", "Boots", "Body Armour", "Helmet", "TowerShield", "Buckler", "Targe", "CrestShield" })
local ACCESSORIES = set({ "Amulet", "Ring", "Belt" })
local CURRENCY = set({ "StackableCurrency", "Currency", "SkillGemToken" })

local function currency_path(...)
    local parts = { ... }
    return function(row)
        if not CURRENCY[row.class] then return false end
        for _, p in ipairs(parts) do
            if row.id:find(p, 1, true) then return true end
        end
        return false
    end
end

local is_essence = currency_path("Essence")
local is_emotion = currency_path("DistilledEmotion", "Delirium", "Affliction")
local is_ritual = currency_path("CurrencyRitual")
local is_breach = currency_path("CurrencyBreach", "JewelleryQuality", "JewelQuality")
local is_expedition = currency_path("Expedition", "Verisium", "Kalguur")
local is_abyss = currency_path("Abyss")

Rules.CATEGORIES = {
    { id = "any", label = "Any item", icon = "boxes", match = function() return true end },
    { id = "unique", label = "Uniques", icon = "star", hints = { "unique" }, match = function(r) return r.rarity == "unique" end },
    { id = "essence", label = "Essences", icon = "wand-sparkles", hints = { "essence" }, match = is_essence },
    { id = "rune", label = "Runes & Soul Cores", icon = "puzzle", hints = { "augment", "socketable", "rune", "soul" }, match = function(r) return r.class == "SoulCore" end },
    { id = "delirium", label = "Liquid Emotions", icon = "brain", hints = { "delirium", "emotion" }, match = is_emotion },
    {
        id = "ritual", label = "Omens & Ritual", icon = "sparkles", hints = { "ritual", "omen" },
        match = function(r) return r.class == "Omen" and not r.id:find("Expedition", 1, true) or is_ritual(r) end,
    },
    { id = "wombgift", label = "Wombgifts", icon = "heart", hints = { "wombgift" }, match = function(r) return r.class == "BrequelFruit" end },
    {
        id = "breach", label = "Breach & Catalysts", icon = "target", hints = { "breach", "catalyst" },
        match = function(r) return r.class == "BrequelFruit" or r.class == "Breachstone" or is_breach(r) end,
    },
    {
        id = "expedition", label = "Expedition", icon = "compass", hints = { "expedition", "logbook" },
        match = function(r) return LOGBOOKS[r.class] or r.class == "Omen" and r.id:find("Expedition", 1, true) ~= nil or is_expedition(r) end,
    },
    { id = "abyss", label = "Abyss", icon = "skull", hints = { "abyss" }, match = is_abyss },
    { id = "currency", label = "Currency", icon = "coins", hints = { "currency", "curr", "orb" }, match = function(r) return CURRENCY[r.class] == true end },
    { id = "waystone", label = "Waystones", icon = "map", hints = { "waystone", "map" }, match = function(r) return r.class == "Map" end },
    { id = "tablet", label = "Tablets", icon = "layers", hints = { "tablet" }, match = function(r) return r.class == "TowerAugmentation" end },
    { id = "key", label = "Fragments & Keys", icon = "key", hints = { "fragment", "frag", "key", "trial" }, match = function(r) return KEYS[r.class] == true end },
    { id = "gem", label = "Gems", icon = "gem", hints = { "gem" }, match = function(r) return GEMS[r.class] == true end },
    { id = "jewel", label = "Jewels", icon = "gem", hints = { "jewel" }, match = function(r) return JEWELS[r.class] == true end },
    { id = "flask", label = "Flasks & Charms", icon = "flask-conical", hints = { "flask", "charm" }, match = function(r) return FLASKS[r.class] == true end },
    { id = "relic", label = "Relics", icon = "library", hints = { "relic" }, match = function(r) return RELICS[r.class] == true end },
    { id = "weapon", label = "Weapons", icon = "swords", hints = { "weapon" }, match = function(r) return WEAPONS[r.class] == true end },
    { id = "armour", label = "Armour", icon = "shield", hints = { "armour", "armor" }, match = function(r) return ARMOUR[r.class] == true end },
    { id = "accessory", label = "Rings, Amulets & Belts", icon = "trophy", hints = { "ring", "amulet", "jewellery", "jewelry" }, match = function(r) return ACCESSORIES[r.class] == true end },
    {
        id = "gear", label = "All Gear", icon = "shield", hints = { "gear", "rare" },
        match = function(r) return WEAPONS[r.class] or ARMOUR[r.class] or ACCESSORIES[r.class] or false end,
    },
}

local by_id, order_of = {}, {}
for i, c in ipairs(Rules.CATEGORIES) do
    by_id[c.id], order_of[c.id] = c, i
end

function Rules.category(id)
    return by_id[id] or by_id.any
end

function Rules.category_of(row)
    for _, c in ipairs(Rules.CATEGORIES) do
        if c.id ~= "any" and c.match(row) then return c.id, "", c.label end
    end
    local name = tostring(row.class_name or row.class)
    return "any", name:lower(), name
end

function Rules.assign(rules, need, tab, new_uid)
    for _, r in ipairs(rules) do
        if r.cat == need.cat and tostring(r.text or ""):lower() == need.text then
            r.tabs[#r.tabs + 1] = tab
            r.enabled = true
            return
        end
    end
    Rules.insert(rules, { uid = new_uid(), cat = need.cat, text = need.text, tabs = { tab }, enabled = true })
end

function Rules.matches(rule, row)
    if rule.enabled == false or not Rules.category(rule.cat).match(row) then return false end
    local text = tostring(rule.text or ""):lower()
    if text == "" then return rule.cat ~= "any" end
    local name = (tostring(row.name) .. " " .. tostring(row.unique_name or "") .. " " .. tostring(row.class_name or row.class) .. " " .. tostring(row.rarity or "")):lower()
    for word in text:gmatch("%S+") do
        if not name:find(word, 1, true) then return false end
    end
    return true
end

function Rules.find(rules, row)
    for i, rule in ipairs(rules) do
        if #rule.tabs > 0 and Rules.matches(rule, row) then return rule, i end
    end
    return nil
end

function Rules.insert(rules, rule)
    local at = #rules + 1
    for i, r in ipairs(rules) do
        if (order_of[r.cat] or 0) > order_of[rule.cat] then
            at = i
            break
        end
    end
    table.insert(rules, at, rule)
    return at
end

local function hinted(name, hint)
    for word in name:lower():gmatch("%a+") do
        if word == hint or word == hint .. "s" then return true end
    end
    return false
end

function Rules.suggest(rules, tabs, new_uid)
    local have, added = {}, 0
    for _, r in ipairs(rules) do have[r.cat] = true end
    for _, c in ipairs(Rules.CATEGORIES) do
        if c.hints and not have[c.id] then
            local names, seen = {}, {}
            for _, t in ipairs(tabs) do
                for _, h in ipairs(c.hints) do
                    if not t.remove_only and not seen[t.name] and hinted(t.name, h) then
                        seen[t.name] = true
                        names[#names + 1] = t.name
                    end
                end
            end
            if #names > 0 then
                Rules.insert(rules, { uid = new_uid(), cat = c.id, text = "", tabs = names, enabled = true })
                added += 1
            end
        end
    end
    return added
end

return Rules
