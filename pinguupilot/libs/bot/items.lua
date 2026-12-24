local Items = {}

local base_names = {}
local prices = {}
local class_list = nil

function Items.base_name(row)
    local id = row and row.id
    if not id then return nil end
    local cached = base_names[id]
    if cached ~= nil then return cached or nil end
    local ok, r = pcall(core.data.get, "BaseItemTypes:" .. id)
    local name = ok and type(r) == "table" and r.Name or nil
    base_names[id] = name or false
    return name
end

function Items.value(row)
    if not row then return nil end
    local key = row.id or row.name
    if not key then return nil end
    local key2 = tostring(key) .. "|" .. tostring(row.unique_name or "")
    local c = prices[key2]
    if c and core.get_update_time() - c.at < 60000 then return c.value end
    local ok, p = pcall(core.economy.get_price, row)
    local value = nil
    if ok and type(p) == "table" then
        if p.divine then value = p.divine elseif p.chaos then value = p.chaos / 100 end
        if value and (row.stack or 1) > 1 and p.total == nil then value = value * row.stack end
        if p.total and p.divine and p.chaos and p.chaos > 0 then value = p.total * p.divine / p.chaos end
    end
    prices[key2] = { value = value, at = core.get_update_time() }
    return value
end

local ex_prices = {}

function Items.value_ex(row)
    local id = row and (row.id or row.name)
    if not id then return nil end
    local key = tostring(id) .. "|" .. tostring(row.unique_name or "")
    local hit = ex_prices[key]
    if not hit or core.get_update_time() - hit.at > 60000 then
        local ok, p = pcall(core.economy.get_price, row)
        hit = { at = core.get_update_time(), ex = ok and type(p) == "table" and tonumber(p.exalted) or nil }
        ex_prices[key] = hit
    end
    return hit.ex and hit.ex * (row.stack or 1) or nil
end

local mod_lines = {}

function Items.mod_lines(m)
    if type(m) ~= "table" or not m.id then return {} end
    local key = tostring(m.id) .. ":" .. table.concat(m.values or {}, ",")
    local hit = mod_lines[key]
    if hit then return hit end
    local ok, lines = pcall(core.data.mod_text, m.id, m.values)
    if not ok or type(lines) ~= "table" then return {} end
    mod_lines[key] = lines
    return lines
end

local icons = {}

function Items.icon(row)
    local id = row and row.visual_id
    if not id then return nil end
    if icons[id] == nil then
        local ok, v = pcall(core.data.get, "ItemVisualIdentity:" .. tostring(id))
        icons[id] = ok and type(v) == "table" and v.DDSFile or false
    end
    return icons[id] or nil
end

local base_arts = {}
local base_art_at = -1

function Items.base_art(name)
    if base_arts[name] ~= nil then return base_arts[name] or nil end
    local now = core.get_update_time()
    if now == base_art_at then return nil end
    base_art_at = now
    base_arts[name] = false
    local ok, list = pcall(core.data.find, "BaseItemTypes", name, 20)
    for _, r in ipairs(ok and type(list) == "table" and list or {}) do
        local id = r.Name == name and r.ItemVisualIdentity or nil
        if id then
            local art = core.data.get("ItemVisualIdentity" .. (tonumber(id) and "#" or ":") .. tostring(id))
            base_arts[name] = art and art.DDSFile or false
            break
        end
    end
    return base_arts[name] or nil
end

function Items.tier(row)
    if row and tostring(row.class or "") == "Map" then
        local ok, info = pcall(core.endgame.get_waystone_info, row)
        if ok and type(info) == "table" then return info.tier end
    end
    return nil
end

local function mods_text(row)
    local parts = {}
    for _, m in ipairs(row.mods or {}) do
        if type(m) == "table" then
            if type(m.text) == "table" then
                for _, t in ipairs(m.text) do parts[#parts + 1] = tostring(t) end
            elseif m.text then
                parts[#parts + 1] = tostring(m.text)
            else
                if m.name then parts[#parts + 1] = tostring(m.name) end
                for _, t in ipairs(Items.mod_lines(m)) do parts[#parts + 1] = tostring(t) end
            end
        elseif type(m) == "string" then
            parts[#parts + 1] = m
        end
    end
    return table.concat(parts, " | ")
end
Items.mods_text = mods_text

function Items.normalize(row, with_value)
    if not row then return nil end
    return {
        row = row,
        class = row.class,
        base = Items.base_name(row) or row.name,
        name = row.unique_name or row.name,
        rarity = row.rarity or "normal",
        ilvl = row.ilvl,
        stack = row.stack or 1,
        identified = row.identified ~= false,
        corrupted = row.corrupted == true,
        width = row.w or 1,
        height = row.h or 1,
        tier = Items.tier(row),
        mods = mods_text(row),
        value = with_value and Items.value(row) or nil,
    }
end

function Items.classes()
    if class_list then return class_list end
    local out, seen = {}, {}
    local ok, rows = pcall(core.data.sql, "SELECT Id FROM gd_ItemClasses")
    if ok and type(rows) == "table" then
        for _, r in ipairs(rows) do
            local id = r.Id or r.id
            if id and not seen[id] then
                seen[id] = true
                out[#out + 1] = id
            end
        end
    end
    if #out == 0 then
        local ok2, list = pcall(core.data.find, "ItemClasses", "", 400)
        if ok2 and type(list) == "table" then
            for _, r in ipairs(list) do
                local id = r.Id or r.id
                if id and not seen[id] then
                    seen[id] = true
                    out[#out + 1] = id
                end
            end
        end
    end
    table.sort(out)
    class_list = out
    return out
end

local class_labels = nil

function Items.class_labels()
    if class_labels then return class_labels end
    local ok, rows = pcall(core.data.sql, "SELECT Id, Name FROM gd_ItemClasses")
    if not ok or type(rows) ~= "table" or #rows == 0 then return {} end
    local out, uses = {}, {}
    for _, r in ipairs(rows) do
        local name = r.Name
        if r.Id == "Meta Skill Gem" and (not name or name == "") then name = "Meta Skill Gems" end
        if r.Id and name and name ~= "" then
            out[r.Id] = name
            uses[name] = (uses[name] or 0) + 1
        end
    end
    for id, name in pairs(out) do
        if uses[name] > 1 then out[id] = name .. " (" .. id .. ")" end
    end
    class_labels = out
    return out
end

local pick_list = nil

function Items.pick_classes()
    if pick_list then return pick_list end
    local names = Items.class_labels()
    local out = {}
    for id in pairs(names) do out[#out + 1] = id end
    if #out == 0 then return Items.classes() end
    table.sort(out, function(a, b)
        if names[a] == names[b] then return a < b end
        return names[a] < names[b]
    end)
    pick_list = out
    return out
end

function Items.find_bases(text, limit)
    local out = {}
    if not text or #text < 2 then return out end
    local ok, list = pcall(core.data.find, "BaseItemTypes", text, limit or 40)
    if ok and type(list) == "table" then
        local seen = {}
        for _, r in ipairs(list) do
            local n = r.Name or r.name
            if n and n ~= "" and not seen[n] then
                seen[n] = true
                out[#out + 1] = n
            end
        end
    end
    return out
end

function Items.main()
    return core.inventory.get_items("main") or {}
end

function Items.count(base)
    local n = 0
    for _, it in ipairs(Items.main()) do
        local b = Items.base_name(it) or it.name
        if b == base then n = n + (it.stack or 1) end
    end
    return n
end

function Items.find(base)
    for _, it in ipairs(Items.main()) do
        local b = Items.base_name(it) or it.name
        if b == base then return it end
    end
    return nil
end

return Items
