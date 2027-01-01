local Gear = {}

Gear.SLOTS = {
    { key = "weapon1", label = "Weapon" }, { key = "offhand1", label = "Off hand" }, { key = "helm", label = "Helmet" }, { key = "body", label = "Body armour" }, { key = "gloves", label = "Gloves" },
    { key = "boots", label = "Boots" }, { key = "amulet", label = "Amulet" }, { key = "ring1", label = "Left ring" }, { key = "ring2", label = "Right ring" }, { key = "belt", label = "Belt" },
    { key = "weapon2", label = "Weapon, set 2" }, { key = "offhand2", label = "Off hand, set 2" },
}

local GOOD_LEVEL, GOOD_SOCKETS = 20, 5
local LABEL = {}
for _, s in ipairs(Gear.SLOTS) do LABEL[s.key] = s.label end

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function rows_of(v)
    return type(v) == "table" and v or {}
end

local function with_text(row)
    for _, m in ipairs(rows_of(row.mods)) do
        if type(m.text) ~= "table" then
            local lines = call(core.data.mod_text, m.id, m.values)
            m.text = type(lines) == "table" and lines or nil
        end
    end
    return row
end

function Gear.sig(row)
    local parts = { tostring(row.id), tostring(row.rarity), tostring(row.unique_name), tostring(row.corrupted == true), tostring(row.quality or 0) }
    for _, m in ipairs(rows_of(row.mods)) do parts[#parts + 1] = tostring(m.id) .. ":" .. table.concat(m.values or {}, ",") end
    return "s" .. core.util.fnv1a(table.concat(parts, "|"))
end

function Gear.name(row)
    return tostring(row.rarity == "unique" and row.unique_name or row.name)
end

function Gear.read()
    local worn, why = call(core.inventory.get_items, "equipment", { details = true })
    if type(worn) ~= "table" then return nil, why end
    local out = {}
    local function add(key, label, row)
        with_text(row)
        out[#out + 1] = { key = key, label = label, row = row, sig = Gear.sig(row), name = Gear.name(row), base = tostring(row.name), rarity = tostring(row.rarity or "normal"), visual_id = row.visual_id }
    end
    for _, row in ipairs(worn) do
        local key = tostring(row.slot_name)
        if LABEL[key] then add(key, LABEL[key], row) end
    end
    for _, row in ipairs(rows_of(call(core.inventory.get_items, "flasks", { details = true }))) do
        local x = tonumber(row.x) or 0
        if x < 2 then add("flask" .. x + 1, x == 0 and "Life flask" or "Mana flask", row) else add("charm" .. x - 1, "Charm " .. x - 1, row) end
    end
    for i, j in ipairs(rows_of(call(core.passives.get_jewels))) do
        if type(j.item) == "table" then add("jewel" .. i, "Jewel " .. i, j.item) end
    end
    local n = 0
    for _, g in ipairs(rows_of(call(core.gems.get_skills))) do
        for _, support in ipairs(rows_of(g.supports)) do
            local name = support.name or support.gem_name
            local known = name and call(core.economy.get_price, name)
            if type(known) == "table" and known.chaos and known.chaos > 0 then
                n += 1
                out[#out + 1] = {
                    key = "gem" .. n, label = "Support gem in " .. tostring(g.name or g.skill_id), row = { id = support.id, name = name, class = "Support Skill Gem", rarity = "gem", w = 1, h = 1 },
                    sig = "gem " .. name, name = name, base = name, rarity = "gem", base_id = support.id, visual_id = support.visual_id, listed = { chaos = known.chaos, tier = "same", count = tonumber(known.listings) or 0, offers = {}, at = os.time(), listed = true },
                }
            end
        end
        if g.name and (g.level >= GOOD_LEVEL or g.socket_count >= GOOD_SOCKETS) then
            n += 1
            local row = { id = g.base_id, name = g.name, class = "Active Skill Gem", rarity = "gem", gem_level = g.level, sockets = g.socket_count, quality = g.quality, w = 1, h = 1, corrupted = g.corrupted }
            out[#out + 1] = { key = "gem" .. n, label = "Skill gem", row = row, sig = table.concat({ "skill", g.name, g.level, g.socket_count, g.quality }, " "), name = g.name, base = g.name, rarity = "gem", base_id = g.base_id }
        end
    end
    return out
end

return Gear
