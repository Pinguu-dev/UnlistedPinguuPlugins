local Match = {}

local codes = nil

local function currency(code)
    if not codes then
        local rows = core.merchant.currency_codes()
        if type(rows) ~= "table" then return nil end
        codes = {}
        for _, c in ipairs(rows) do codes[c.code] = { id = c.id, name = c.name } end
    end
    return codes[code]
end

local function same_number(a, b)
    a, b = tonumber(a), tonumber(b)
    return a ~= nil and b ~= nil and math.abs(a - b) < 0.0001
end

local function amount_text(n)
    n = tonumber(n)
    if not n then return "?" end
    if n == math.floor(n) then return string.format("%d", n) end
    return (string.format("%.2f", n):gsub("0+$", ""))
end

local function mod_keys(row)
    local out = {}
    for _, m in ipairs(row.mods or {}) do
        local values = {}
        for i, v in ipairs(m.values or {}) do values[i] = amount_text(v) end
        out[#out + 1] = tostring(m.id) .. ":" .. table.concat(values, ",")
    end
    return out
end

local function rune_keys(row)
    local out = {}
    for _, g in ipairs(row.gems or {}) do out[#out + 1] = tostring(g.id) end
    return out
end

local function shared(a, b)
    local left, n = {}, 0
    for _, k in ipairs(a) do left[k] = (left[k] or 0) + 1 end
    for _, k in ipairs(b) do
        if (left[k] or 0) > 0 then
            left[k] -= 1
            n += 1
        end
    end
    return n
end

function Match.item(row)
    return {
        id = row.id, name = tostring(row.name), unique_name = row.unique_name, rarity = row.rarity, ilvl = row.ilvl, quality = row.quality or 0,
        corrupted = row.corrupted == true, mirrored = row.mirrored == true, identified = row.identified ~= false, stack = row.stack or 1,
        gem_level = row.gem_level, w = row.w or 1, h = row.h or 1, class_name = row.class_name, visual_id = row.visual_id,
        mods = mod_keys(row), runes = rune_keys(row), complete = row.mods_complete ~= false and row.rarity ~= nil,
    }
end

function Match.title(item)
    if item.unique_name and item.unique_name ~= "" then return tostring(item.unique_name) end
    return item.name
end

function Match.price(raw)
    local amount = raw and tonumber(raw.amount)
    local cur = raw and currency(raw.currency)
    if not amount or not cur then return nil end
    return { amount = amount, id = cur.id, name = cur.name, text = amount_text(amount) .. " " .. cur.name }
end

local function price_lines(lines)
    local out = {}
    for _, l in ipairs(lines or {}) do
        if l.name ~= "Gold" and not tostring(l.id):find("GoldCoin", 1, true) then out[#out + 1] = l end
    end
    return out
end

function Match.same_price(want, lines)
    local cost = price_lines(lines)
    return #cost == 1 and cost[1].id == want.id and same_number(cost[1].amount, want.amount)
end

function Match.price_text(lines)
    local parts = {}
    for _, l in ipairs(price_lines(lines)) do parts[#parts + 1] = amount_text(l.amount) .. " " .. tostring(l.name) end
    return #parts > 0 and table.concat(parts, " + ") or "no price"
end

function Match.same_item(want, have)
    if want.id ~= have.id then return false, "a different base" end
    if want.rarity ~= have.rarity or (want.unique_name or "") ~= (have.unique_name or "") then return false, "a different item" end
    if (want.ilvl or 0) ~= (have.ilvl or 0) then return false, "a different item level" end
    if want.stack ~= have.stack then return false, "a different stack size" end
    if (want.gem_level or 0) ~= (have.gem_level or 0) then return false, "a different gem level" end
    if want.corrupted ~= have.corrupted or want.mirrored ~= have.mirrored or want.identified ~= have.identified then return false, "a changed item" end
    if want.quality ~= have.quality then return false, "a different quality" end
    if #want.mods ~= #have.mods or shared(want.mods, have.mods) ~= #want.mods then return false, "different mods" end
    if #want.runes ~= #have.runes or shared(want.runes, have.runes) ~= #want.runes then return false, "different runes" end
    return true
end

local function clean(name)
    return (tostring(name or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""))
end

local function only(list, test)
    local hit, n = nil, 0
    for _, c in ipairs(list) do
        if test(c) then hit, n = c, n + 1 end
    end
    return n == 1 and hit or nil
end

function Match.find(entry, rows, tabs)
    local captions = {}
    for _, t in ipairs(tabs) do captions[t.index] = clean(t.caption) end
    local want_tab = clean(entry.tab)
    local same, waiting, there = {}, false, nil
    for _, row in ipairs(rows) do
        local in_cell = row.x == entry.x and row.y == entry.y
        local in_tab = captions[row.tab] == want_tab
        if row.id == entry.item.id or in_cell and in_tab then
            local have = Match.item(row)
            local ok, why = Match.same_item(entry.item, have)
            if ok and have.complete then
                same[#same + 1] = { row = row, cell = in_cell, tab = in_tab, priced = Match.same_price(entry.price, row.price) }
            elseif not have.complete then
                waiting = true
            elseif in_cell and in_tab then
                there = why
            end
        end
    end
    if #same == 0 then return nil, waiting and "loading" or "missing", there and "In its cell: " .. there or "Not in this shop" end
    local priced = {}
    for _, c in ipairs(same) do
        if c.priced then priced[#priced + 1] = c end
    end
    if #priced == 0 then return nil, "price", "It costs " .. Match.price_text(same[1].row.price) .. " now" end
    local hit = only(priced, function(c) return c.cell and c.tab end) or only(priced, function() return true end) or only(priced, function(c) return c.cell end)
    if not hit then return nil, "twins", #priced .. " identical items, none in the listed cell" end
    return { row = hit.row, exact = hit.cell and hit.tab, tab_name = captions[hit.row.tab] ~= "" and captions[hit.row.tab] or tostring(hit.row.tab), mods = #entry.item.mods, runes = #entry.item.runes }
end

return Match
