local Store = require("bot.store")
local Catalog = require("bot.itemcatalog")
local Pictures = require("bot.pictures")
local W = require("bot.widgets")
local D = require("draw")

local P = {}

local kit = require("kit")
local faded = D.faded

local TILE_MIN, TILE_H, GAP, ROWS = 220, 52, 8, 7
local PICTURE = 36
local BAR_H = 40
local MIN_LETTERS = 2

local function sorted_keys(t)
    local out = {}
    for k in pairs(t or {}) do out[#out + 1] = k end
    table.sort(out)
    return out
end

local function chosen_chips(rule)
    local names, keys = {}, {}
    for _, c in ipairs(sorted_keys(rule.classes)) do
        names[#names + 1] = "All " .. Catalog.label(c)
        keys[#keys + 1] = { "classes", c }
    end
    for _, b in ipairs(sorted_keys(rule.bases)) do
        names[#names + 1] = b
        keys[#keys + 1] = { "bases", b }
    end
    if #names == 0 then
        kit.text("Nothing chosen yet. Pick a kind, then click the items you want.", { muted = true })
        return
    end
    local gone = kit.chips("chosen", names)
    if gone then
        rule[keys[gone][1]][keys[gone][2]] = nil
        Store.touch()
    end
end

local function set_class(rule, class, on)
    rule.classes[class] = on or nil
    if on then
        for _, row in ipairs(Catalog.kind(class)) do rule.bases[row.name] = nil end
    end
    Store.touch()
end

local function toggle_item(rule, row)
    if rule.classes[row.class] then
        rule.classes[row.class] = nil
        rule.bases[row.name] = true
    else
        rule.bases[row.name] = not rule.bases[row.name] or nil
    end
    Store.touch()
end

local function chosen_in(rule)
    local out = {}
    for name in pairs(rule.bases) do
        local class = Catalog.class_of(name)
        if class then out[class] = (out[class] or 0) + 1 end
    end
    return out
end

local function kind_tile(rule, kind, some)
    local whole = rule.classes[kind.class] == true
    local count = some[kind.class]
    return {
        title = kind.label, picture = Catalog.picture(kind.class), icon = "layers", on = whole or count ~= nil, enter = true,
        text = whole and "All chosen" or count and count .. " of " .. kind.count .. " chosen" or kind.count .. (kind.count == 1 and " item" or " items"),
    }
end

local function item_tile(rule, row, inside)
    local whole = rule.classes[row.class] == true
    return {
        title = row.name, picture = row.art, icon = "package", on = whole or rule.bases[row.name] == true,
        text = Catalog.money(row) or not inside and Catalog.label(row.class) or nil,
    }
end

local function draw_tile(p, theme, x, y, w, tile)
    local over, clicked = p:hit(x, y, w, TILE_H)
    p:rect(x, y, w, TILE_H, {
        color = tile.on and faded(theme.accent, over and 50 or 30) or over and faded(theme.muted, 34) or { 0, 0, 0, 50 }, rounding = 9,
        border = tile.on and faded(theme.accent, 170) or faded(theme.muted, 40), border_width = 1,
    })
    Pictures.draw(p, x + 8, y + (TILE_H - PICTURE) / 2, PICTURE, tile.picture, tile.icon, theme.muted)
    local left, right = x + PICTURE + 18, x + w - 12
    if tile.enter or tile.on then
        p:icon(right - 14, y + TILE_H / 2 - 7, tile.enter and "chevron-right" or "check", { size = 14, color = tile.on and theme.accent or theme.muted })
        right -= 22
    end
    local font = { size = 13, font = "semibold" }
    p:text(left, y + (tile.text and 9 or 17), D.fit(p, tile.title, right - left, font), { size = 13, font = "semibold", color = theme.text })
    if tile.text then p:text(left, y + 28, D.fit(p, tile.text, right - left, { size = 11 }), { size = 11, color = tile.on and theme.accent or theme.muted }) end
    return clicked
end

local function draw_tiles(st, count, tile_of)
    local theme = core.ui.theme()
    local cols = math.max(1, math.floor((kit.width() + GAP) / (TILE_MIN + GAP)))
    local per_page = cols * ROWS
    local pages = math.max(1, math.ceil(count / per_page))
    st.page = math.min(st.page, pages)
    local first = (st.page - 1) * per_page
    local rows = pages > 1 and ROWS or math.ceil(count / cols)
    local hit = nil
    kit.canvas(nil, rows * (TILE_H + GAP), function(p)
        local w = (p:size() - GAP * (cols - 1)) / cols
        for i = 0, math.min(per_page, count - first) - 1 do
            if draw_tile(p, theme, i % cols * (w + GAP), i // cols * (TILE_H + GAP), w, tile_of(first + i + 1)) then hit = first + i + 1 end
        end
    end)
    if pages > 1 then
        local ch, page = kit.pager("item_pages", st.page, pages)
        if ch then st.page = page end
    end
    return hit
end

local function enter(st, class)
    st.class, st.query, st.page = class, "", 1
end

local function kind_bar(st, rule)
    local theme = core.ui.theme()
    local back, flipped = false, false
    local whole = rule.classes[st.class] == true
    kit.canvas(nil, BAR_H, function(p)
        local w, h = p:size()
        local over, hit = p:hit(0, 2, 112, h - 4)
        back = hit
        p:rect(0, 2, 112, h - 4, { color = faded(theme.muted, over and 60 or 34), rounding = 9 })
        p:icon(10, h / 2 - 8, "chevron-left", { size = 16, color = theme.text })
        p:text(32, h / 2 - 9, "All kinds", { size = 13, font = "semibold", color = theme.text })
        Pictures.draw(p, 126, h / 2 - 14, 28, Catalog.picture(st.class), "layers", theme.muted)
        local font = { size = 15, font = "semibold" }
        p:text(162, h / 2 - 11, D.fit(p, Catalog.label(st.class), w - 162 - 150, font), { size = 15, font = "semibold", color = theme.text })
        local _, flip = p:hit(w - 130, 2, 130, h - 4)
        flipped = flip
        p:text(w - 48, h / 2 - 9, "Take all", { size = 13, color = whole and theme.text or theme.text2, align = "right" })
        D.switch(p, w - 38, h / 2 - 9, whole, theme)
    end)
    if back then enter(st, nil) elseif flipped then set_class(rule, st.class, not whole) end
end

local function group_bar(st)
    if st.query ~= "" then return end
    local ch, i = kit.segmented("item_groups", Catalog.GROUPS, st.group)
    if ch then st.group, st.page = i, 1 end
end

function P.start(rule)
    local class = sorted_keys(rule.classes)[1]
    local base = not class and sorted_keys(rule.bases)[1]
    return { class = class or base and Catalog.class_of(base) or nil, query = "", page = 1, group = 1 }
end

function P.draw(st, rule)
    chosen_chips(rule)
    local ch, q = kit.input("find_item", st.query, { hint = st.class and "Search in " .. Catalog.label(st.class) or "Search every item, e.g. Divine Orb" })
    if ch then st.query, st.page = q, 1 end
    if st.class then kind_bar(st, rule) else group_bar(st) end
    kit.space(2)
    local items = Catalog.search(st.class, st.query)
    Catalog.price(st.class and Catalog.kind(st.class) or items)
    if st.class then
        if #items == 0 then
            kit.text("No item with this name.", { muted = true })
            return
        end
        local hit = draw_tiles(st, #items, function(i) return item_tile(rule, items[i], true) end)
        if hit then toggle_item(rule, items[hit]) end
        return
    end
    local kinds = Catalog.kinds(st.group, st.query)
    if #kinds + #items == 0 then
        kit.text(#st.query < MIN_LETTERS and "Type one more letter." or "Nothing with this name.", { muted = true })
        return
    end
    local some = chosen_in(rule)
    local hit = draw_tiles(st, #kinds + #items, function(i)
        if i <= #kinds then return kind_tile(rule, kinds[i], some) end
        return item_tile(rule, items[i - #kinds], false)
    end)
    if not hit then return end
    if hit <= #kinds then enter(st, kinds[hit].class) else toggle_item(rule, items[hit - #kinds]) end
end

return P
