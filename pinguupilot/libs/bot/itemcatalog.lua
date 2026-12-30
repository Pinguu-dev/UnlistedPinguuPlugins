local Items = require("bot.items")

local C = {}

local SELECT = "SELECT b.Id AS Id, b.Name AS Name, c.Id AS Class, v.DDSFile AS Art FROM gd_BaseItemTypes b JOIN gd_ItemClasses c ON c._row = b.ItemClass LEFT JOIN gd_ItemVisualIdentity v ON v._row = b.ItemVisualIdentity "
local BY_CLASS = SELECT .. "WHERE c.Id = ? ORDER BY b.Name"
local BY_NAME = SELECT .. "WHERE b.Name LIKE ? ORDER BY b.Name LIMIT 400"
local KINDS = "SELECT c.Id AS Class, COUNT(DISTINCT b.Name) AS N, MIN(v.DDSFile) AS Art FROM gd_BaseItemTypes b JOIN gd_ItemClasses c ON c._row = b.ItemClass LEFT JOIN gd_ItemVisualIdentity v ON v._row = b.ItemVisualIdentity WHERE b.Name <> '' GROUP BY c.Id"
local PRICE_BUDGET_S = 0.0008
local MIN_LETTERS = 2

local NAMES = {
    StackableCurrency = "Currency", Omen = "Omens and Sagas", SoulCore = "Runes and Soul Cores", IncubatorStackable = "Incubators", TowerAugmentation = "Tablets",
    Expedition2Logbooks = "Expedition Logbooks", UltimatumKey = "Inscribed Ultimatums", ["Meta Skill Gem"] = "Meta Gems", MiscMapItem = "Other Map Items",
}
local PICTURES = {
    StackableCurrency = "divine", Map = "waystone", TowerAugmentation = "tablet", Omen = "omen", Breachstone = "breach", MapFragment = "ritual",
    UncutSkillGemStackable = "gem", Expedition2Logbooks = "logbook",
}
local MEMBERS = {
    { "StackableCurrency", "Omen", "SoulCore", "BrequelFruit", "IncubatorStackable" },
    { "Map", "TowerAugmentation", "Breachstone", "Expedition2Logbooks", "ItemisedSanctum", "UltimatumKey", "MapFragment", "PinnacleKeyStackable", "VaultKey", "MiscMapItem", "AtlasCurrency" },
    { "UncutSkillGemStackable", "UncutSupportGemStackable", "UncutReservationGemStackable", "Active Skill Gem", "Support Skill Gem", "Meta Skill Gem" },
    { "Ring", "Amulet", "Belt", "Jewel", "Relic", "UtilityFlask", "LifeFlask", "ManaFlask", "Quiver" },
    { "Helmet", "Body Armour", "Gloves", "Boots", "Focus", "Buckler", "Targe", "TowerShield", "CrestShield" },
    { "Bow", "Crossbow", "Spear", "Warstaff", "Staff", "Wand", "Sceptre", "Talisman", "One Hand Mace", "Two Hand Mace", "Flail", "One Hand Sword", "Two Hand Sword", "One Hand Axe", "Two Hand Axe", "Dagger", "Claw", "TrapTool", "FishingRod" },
}
C.GROUPS = { "Currency", "Maps", "Gems", "Jewellery and flasks", "Armour", "Weapons", "Other" }

local kinds = {}
local groups, everything = nil, nil
local classes_of = {}
local found = { text = nil, list = nil }
local filtered = { list = nil, text = nil, out = nil }

local function usable(name)
    return type(name) == "string" and name ~= "" and not name:find("^%[") and not name:find("DNT", 1, true)
end

local function read(sql, value)
    local ok, rows = pcall(core.data.sql, sql, value)
    if not ok or type(rows) ~= "table" then return nil end
    local list, seen = { priced = 0 }, {}
    for _, r in ipairs(rows) do
        if usable(r.Name) and not seen[r.Name] then
            seen[r.Name] = true
            list[#list + 1] = { name = r.Name, id = r.Id, class = r.Class, art = r.Art }
        end
    end
    return list
end

local function traded_first(a, b)
    if (a.ex ~= nil) ~= (b.ex ~= nil) then return a.ex ~= nil end
    return a.name < b.name
end

function C.kind(class)
    local list = kinds[class]
    if not list then
        list = read(BY_CLASS, class)
        kinds[class] = list
    end
    return list or {}
end

function C.art(class)
    local first = C.kind(class)[1]
    return first and first.art or nil
end

function C.class_of(name)
    if classes_of[name] == nil then
        local ok, rows = pcall(core.data.sql, SELECT .. "WHERE b.Name = ? LIMIT 1", name)
        classes_of[name] = ok and type(rows) == "table" and rows[1] and rows[1].Class or false
    end
    return classes_of[name] or nil
end

function C.label(class)
    local known = NAMES[class] or Items.class_labels()[class]
    if known then return known end
    local s = tostring(class):gsub("_OLD$", ""):gsub("(%l)(%u)", "%1 %2"):gsub("(%a)(%d)", "%1 %2"):gsub("(%d)(%u)", "%1 %2")
    return s
end

function C.picture(class)
    return PICTURES[class] or C.art(class)
end

local function by_label(a, b)
    if a.label ~= b.label then return a.label < b.label end
    return a.class < b.class
end

local function build_kinds()
    local ok, rows = pcall(core.data.sql, KINDS)
    if not ok or type(rows) ~= "table" or #rows == 0 then return false end
    local known = {}
    everything = {}
    for _, r in ipairs(rows) do
        local kind = { class = r.Class, label = C.label(r.Class), count = r.N }
        known[r.Class] = kind
        everything[#everything + 1] = kind
    end
    table.sort(everything, by_label)
    groups = {}
    local placed = {}
    for i, members in ipairs(MEMBERS) do
        groups[i] = {}
        for _, class in ipairs(members) do
            if known[class] then
                table.insert(groups[i], known[class])
                placed[class] = true
            end
        end
    end
    local rest = {}
    for _, kind in ipairs(everything) do
        if not placed[kind.class] then rest[#rest + 1] = kind end
    end
    groups[#groups + 1] = rest
    return true
end

function C.kinds(group, text)
    if not groups and not build_kinds() then return {} end
    if text == "" then return groups[group] end
    if #text < MIN_LETTERS then return {} end
    local out = {}
    for _, kind in ipairs(everything) do
        if kind.label:lower():find(text:lower(), 1, true) then out[#out + 1] = kind end
    end
    return out
end

function C.search(class, text)
    text = text:lower()
    if not class then
        if #text < MIN_LETTERS then return {} end
        if found.text ~= text then found.text, found.list = text, read(BY_NAME, "%" .. text .. "%") end
        return found.list or {}
    end
    local list = C.kind(class)
    if text == "" then return list end
    if filtered.list ~= list or filtered.text ~= text or filtered.priced ~= list.priced then
        local out = {}
        for _, row in ipairs(list) do
            if row.name:lower():find(text, 1, true) then out[#out + 1] = row end
        end
        filtered.list, filtered.text, filtered.priced, filtered.out = list, text, list.priced, out
    end
    return filtered.out
end

function C.price(list)
    if not list.priced or list.priced >= #list then return end
    local start = os.clock()
    while list.priced < #list and os.clock() - start < PRICE_BUDGET_S do
        list.priced += 1
        local row = list[list.priced]
        local ok, p = pcall(core.economy.get_price, row.id)
        row.ex = ok and type(p) == "table" and tonumber(p.exalted) or nil
        row.div = row.ex and tonumber(p.divine) or nil
    end
    if list.priced >= #list then table.sort(list, traded_first) end
end

function C.money(row)
    if not row.ex then return nil end
    if (row.div or 0) >= 1 then return string.format("%.1f div", row.div) end
    return string.format(row.ex >= 10 and "%.0f ex" or "%.2g ex", row.ex)
end

return C
