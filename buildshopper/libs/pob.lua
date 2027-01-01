local Pob = {}

Pob.SLOTS = {
    ["Weapon 1"] = { "weapon1", "Weapon" }, ["Weapon 2"] = { "offhand1", "Off hand" }, ["Weapon 1 Swap"] = { "weapon2", "Weapon, set 2" }, ["Weapon 2 Swap"] = { "offhand2", "Off hand, set 2" },
    Helmet = { "helm", "Helmet" }, ["Body Armour"] = { "body", "Body armour" }, Gloves = { "gloves", "Gloves" }, Boots = { "boots", "Boots" }, Amulet = { "amulet", "Amulet" }, Belt = { "belt", "Belt" },
    ["Ring 1"] = { "ring1", "Left ring" }, ["Ring 2"] = { "ring2", "Right ring" }, ["Ring 3"] = { "ring3", "Third ring" }, ["Flask 1"] = { "flask1", "Life flask" }, ["Flask 2"] = { "flask2", "Mana flask" },
    ["Charm 1"] = { "charm1", "Charm 1" }, ["Charm 2"] = { "charm2", "Charm 2" }, ["Charm 3"] = { "charm3", "Charm 3" },
}
local ORDER = { "weapon1", "offhand1", "helm", "body", "gloves", "boots", "belt", "amulet", "ring1", "ring2", "ring3", "weapon2", "offhand2", "flask1", "flask2", "charm1", "charm2", "charm3" }
local ENTITY = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'" }
local NOISE = { "^Can roll ", "Modifiers? allowed$", "^Corrupted$", "^Mirrored$", "^Sanctified$", "^Split$", "^Requires ", "^Has %d+ Charm Slots?$" }
local FILE = "import.bin"
local CODE_MIN = 40

local bases = {}

local function plain(s)
    s = s:gsub("&#(%d+);", function(n) return utf8.char(tonumber(n)) end)
    return (s:gsub("&(%a+);", ENTITY))
end

local function attrs(tag)
    local out = {}
    for k, v in tag:gmatch('([%w_]+)="([^"]*)"') do out[k] = plain(v) end
    return out
end

local digits = {}
for i, c in ipairs({ ("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"):byte(1, -1) }) do digits[c] = i - 1 end
digits[("+"):byte()], digits[("-"):byte()], digits[("/"):byte()], digits[("_"):byte()] = 62, 62, 63, 63

local function bytes_of(code)
    local n = #code
    local out = buffer.create(n * 3 // 4 + 3)
    local bits, have, at = 0, 0, 0
    for i = 1, n do
        local d = digits[code:byte(i)]
        if not d then return nil end
        bits, have = bits * 64 + d, have + 6
        if have >= 8 then
            have -= 8
            local unit = 2 ^ have
            local byte = bits // unit
            buffer.writeu8(out, at, byte)
            bits -= byte * unit
            at += 1
        end
    end
    return buffer.readstring(out, 0, at)
end

function Pob.xml(text)
    local code = tostring(text or ""):gsub("%s+", "")
    if code == "" then return nil, "The clipboard is empty. Copy the code in Path of Building first." end
    if code:find("^https?:") or code:find("^pobb%.in") then return nil, "That is a link. I need the long code itself." end
    code = code:gsub("=+$", "")
    local packed = #code >= CODE_MIN and bytes_of(code) or nil
    if not packed then return nil, "This is not a Path of Building code." end
    local ok, why = core.storage.export_file(FILE, packed, { binary = true })
    if not ok then return nil, "The code could not be unpacked: " .. tostring(why) end
    local xml = core.storage.read_export(FILE, { compressed = true })
    if type(xml) ~= "string" then return nil, "This code is damaged. Copy it again, all of it." end
    if not xml:find("<PathOfBuilding2", 1, true) then return nil, xml:find("<PathOfBuilding", 1, true) and "This is a Path of Exile 1 build." or "This is not a Path of Building code." end
    return xml, code
end

local function base_named(name)
    if bases[name] == nil then
        local ok, rows = pcall(core.data.sql, "SELECT b.Id AS id, b.Name AS name, b.Width AS w, b.Height AS h, c.Id AS class, r.ReqStr AS str, r.ReqDex AS dex, r.ReqInt AS int FROM gd_BaseItemTypes b JOIN gd_ItemClasses c ON b.ItemClass = c._row LEFT JOIN gd_AttributeRequirements r ON r.BaseItemType = b._row WHERE b.Name = ? ORDER BY b.DropLevel DESC LIMIT 1", name)
        bases[name] = ok and type(rows) == "table" and rows[1] or false
    end
    return bases[name] or nil
end
Pob.base = base_named

local function base_inside(line)
    local words = {}
    for w in line:gmatch("%S+") do words[#words + 1] = w end
    for size = #words, 1, -1 do
        for from = 1, #words - size + 1 do
            local b = base_named(table.concat(words, " ", from, from + size - 1))
            if b then return b end
        end
    end
    return nil
end

local function rolled(line, range)
    return (line:gsub("([%+%-]?)%((%-?%d+%.?%d*)%-(%-?%d+%.?%d*)%)", function(sign, low, high)
        low, high = tonumber(low), tonumber(high)
        local v = low + (high - low) * range
        v = low % 1 == 0 and high % 1 == 0 and math.floor(v + 0.5) or math.floor(v * 100 + 0.5) / 100
        return (v < 0 and sign == "+" and "" or sign) .. v
    end))
end

local function noise(line)
    for _, n in ipairs(NOISE) do
        if line:find(n) then return true end
    end
    return false
end

function Pob.item(head, body)
    local ranges = {}
    for tag in body:gmatch("<ModRange ([^>]*)>") do
        local a = attrs(tag)
        ranges[tonumber(a.id) or 0] = tonumber(a.range)
    end
    local lines = {}
    for line in plain((body:gsub("<[^>]*>", ""))):gmatch("[^\r\n]+") do
        line = line:match("^%s*(.-)%s*$")
        if line ~= "" then lines[#lines + 1] = line end
    end
    local rarity = (lines[1] or ""):match("^Rarity: (%a+)")
    if not rarity then return nil end
    rarity = rarity:lower()
    if rarity == "relic" then rarity = "unique" end
    local titled = rarity == "rare" or rarity == "unique"
    local base = titled and lines[3] and base_named(lines[3]) or base_inside(lines[titled and 3 or 2] or "")
    if not base then return nil, lines[2] end

    local chosen = {}
    for k, v in pairs(attrs(head)) do
        if k:find("^variant") then chosen[v] = true end
    end
    local row = { id = base.id, name = base.name, class = base.class, class_name = base.class, rarity = rarity, unique_name = rarity == "unique" and lines[2] or nil, w = base.w, h = base.h, mods = {}, runes = {}, title = lines[2] }
    row.need = { str = tonumber(base.str) or 0, dex = tonumber(base.dex) or 0, int = tonumber(base.int) or 0 }
    local implicits, index = nil, 0
    for i = titled and 4 or 3, #lines do
        local line = lines[i]
        if not implicits then
            local key, value = line:match("^([%a #%d]+): (.*)$")
            if key == "Implicits" then implicits = tonumber(value) or 0
            elseif key == "Rune" and value ~= "None" then row.runes[#row.runes + 1] = value
            elseif key == "Selected Variant" then chosen[value] = true end
        else
            index += 1
            local flags, text = {}, line
            text = text:gsub("{([^}]*)}", function(tag)
                local k, v = tag:match("^(%a+):?(.*)$")
                if k then flags[k] = v end
                return ""
            end)
            local mine = not flags.variant
            for v in (flags.variant or ""):gmatch("%d+") do mine = mine or chosen[v] == true end
            if text == "Corrupted" then row.corrupted = true end
            if mine and not noise(text) then
                row.mods[#row.mods + 1] = {
                    text = { rolled(text, tonumber(flags.range) or ranges[index] or 0.5) }, implicit = index <= implicits and not flags.enchant and not flags.rune or flags.implicit ~= nil or nil,
                    enchant = (flags.enchant ~= nil or flags.rune ~= nil) or nil,
                }
            end
        end
    end
    return row
end

local function section(xml, name)
    local from = xml:find("<" .. name .. "[ >]")
    local _, to = xml:find("</" .. name .. ">", from or 1, true)
    return from and to and xml:sub(from, to) or ""
end

function Pob.read(xml, want_set)
    local head = attrs(xml:match("<Build ([^>]*)>") or "")
    local stats = {}
    for tag in xml:gmatch("<PlayerStat ([^>]*)>") do
        local a = attrs(tag)
        if a.stat then stats[a.stat] = tonumber(a.value) end
    end
    local B = { class = head.className or "?", ascendancy = head.ascendClassName ~= "None" and head.ascendClassName or nil, level = tonumber(head.level) or 1, stats = stats, slots = {}, sets = {}, gems = {}, unknown = {} }

    local part = section(xml, "Items")
    local items = {}
    for tag, body in part:gmatch("<Item ([^>]*)>(.-)</Item>") do
        local id = attrs(tag).id
        if id then items[id] = { tag, body } end
    end
    local active = attrs(part:match("^<Items([^>]*)>") or "").activeItemSet
    local worn, first, picked = nil, nil, nil
    for tag, body in part:gmatch("<ItemSet ([^>]*)>(.-)</ItemSet>") do
        local a = attrs(tag)
        B.sets[#B.sets + 1] = { id = a.id, title = a.title and a.title ~= "" and a.title or "Set " .. tostring(a.id) }
        first = first or body
        if a.id == active then worn, B.set = body, #B.sets end
        if want_set == #B.sets then picked = body end
    end
    if picked then worn, B.set = picked, want_set end
    worn = worn or first or part
    B.set = B.set or 1

    local by_key = {}
    local function add(key, label, id)
        local raw = items[id]
        if not raw then return end
        local row, name = Pob.item(raw[1], raw[2])
        if row then by_key[key] = { key = key, label = label, row = row } elseif name then B.unknown[#B.unknown + 1] = name end
    end
    for tag in worn:gmatch("<Slot ([^>]*)>") do
        local a = attrs(tag)
        local slot = Pob.SLOTS[a.name]
        if slot and a.itemId ~= "0" then add(slot[1], slot[2], a.itemId) end
    end
    for _, key in ipairs(ORDER) do B.slots[#B.slots + 1] = by_key[key] end

    local tree = section(xml, "Tree")
    local spec, n = tonumber(attrs(tree:match("^<Tree([^>]*)>") or "").activeSpec) or 1, 0
    local jewel = 0
    for body in tree:gmatch("<Spec[^>]*>(.-)</Spec>") do
        n += 1
        if n == spec then
            for tag in body:gmatch("<Socket ([^>]*)>") do
                local id = attrs(tag).itemId
                if id and items[id] then
                    jewel += 1
                    add("jewel" .. jewel, "Jewel " .. jewel, id)
                    B.slots[#B.slots + 1] = by_key["jewel" .. jewel]
                end
            end
        end
    end

    local skills = section(xml, "Skills")
    local set = attrs(skills:match("^<Skills([^>]*)>") or "").activeSkillSet
    local used = skills
    for tag, body in skills:gmatch("<SkillSet ([^>]*)>(.-)</SkillSet>") do
        if attrs(tag).id == set or used == skills then used = body end
    end
    local at = {}
    local function want(kind, name, level)
        local key = kind .. name
        local g = at[key]
        if not g then
            g = { kind = kind, name = name, level = level, count = 0 }
            at[key] = g
            B.gems[#B.gems + 1] = g
        end
        g.count += 1
        g.level = math.max(g.level or 0, level or 0)
        return g
    end
    for tag, body in used:gmatch("<Skill ([^>]*)>(.-)</Skill>") do
        local group = attrs(tag)
        if group.enabled ~= "false" then
            for gem in body:gmatch("<Gem ([^>]*)>") do
                local a = attrs(gem)
                local support = tostring(a.gemId):find("SupportGem", 1, true) ~= nil
                local granted = group.source or tostring(a.gemId):find("Ascendancy", 1, true)
                if a.nameSpec and a.nameSpec ~= "" and a.enabled ~= "false" and (support or not granted) then want(support and "support" or "skill", a.nameSpec, tonumber(a.level)).id = a.gemId end
            end
        end
    end
    for _, s in ipairs(B.slots) do
        for _, rune in ipairs(s.row.runes) do want("rune", rune) end
    end
    if #B.slots == 0 then return nil, #items == 0 and next(items) == nil and "This build has no items in it." or "None of the items in this build could be read." end
    return B
end

return Pob
