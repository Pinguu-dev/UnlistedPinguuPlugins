local Store = require("bot.store")

local L = { COLS = 12, ROWS = 5 }

local RECT_MS = 200
local rect = { at = -math.huge, x = 0, y = 0, cell = nil }
local key_was_down = false

local function cfg()
    return Store.module("stash")
end

local function key_of(x, y)
    return "c" .. tostring(x) .. "_" .. tostring(y)
end

local function each_cell(row, fn)
    local x0, y0 = tonumber(row.x) or 0, tonumber(row.y) or 0
    for x = x0, x0 + (row.w or 1) - 1 do
        for y = y0, y0 + (row.h or 1) - 1 do
            if fn(key_of(x, y)) then return true end
        end
    end
    return false
end

function L.cell_locked(x, y)
    return cfg().ignored[key_of(x, y)] == true
end

function L.is_locked(row)
    local map = cfg().ignored
    if next(map) == nil then return false end
    return each_cell(row, function(k) return map[k] == true end)
end

function L.is_locked_item(row)
    local mc = cfg()
    if next(mc.ignored) == nil then return false end
    return each_cell(row, function(k) return mc.ignored[k] == true and mc.locked_ids[k] ~= nil and mc.locked_ids[k] == row.id end)
end

function L.toggle(row)
    local mc = cfg()
    local on = nil
    if not L.is_locked(row) then on = true end
    each_cell(row, function(k)
        mc.ignored[k] = on
        mc.locked_ids[k] = on and row.id or nil
    end)
    Store.touch()
end

function L.count()
    local n = 0
    for _, on in pairs(cfg().ignored) do
        if on == true then n += 1 end
    end
    return n
end

function L.clear()
    local mc = cfg()
    table.clear(mc.ignored)
    table.clear(mc.locked_ids)
    Store.touch()
end

local function names(text)
    local out = {}
    for part in string.gmatch(text or "", "[^,]+") do
        local s = part:gsub("^%s+", ""):gsub("%s+$", "")
        if s ~= "" then out[#out + 1] = s end
    end
    return out
end

function L.keeps(...)
    local list = names(cfg().keep_text)
    for i = 1, select("#", ...) do
        local name = select(i, ...)
        if name ~= nil and table.find(list, tostring(name)) then return true end
    end
    return false
end

function L.set_kept(name, on)
    local mc = cfg()
    local list = names(mc.keep_text)
    local at = table.find(list, name)
    if on and not at then
        list[#list + 1] = name
    elseif not on and at then
        table.remove(list, at)
    end
    mc.keep_text = table.concat(list, ", ")
    Store.touch()
end

local function find_rect(now)
    if now - rect.at < RECT_MS then return rect.cell end
    rect.at, rect.cell = now, nil
    local first = core.inventory.get_cell_rect("main", 0, 0)
    local last = first and core.inventory.get_cell_rect("main", L.COLS - 1, L.ROWS - 1)
    if last then rect.x, rect.y, rect.cell = first.x, first.y, (last.x + last.w - first.x) / L.COLS end
    return rect.cell
end

local function item_at(x, y)
    for _, row in ipairs(core.inventory.get_items("main") or {}) do
        if x >= row.x and x < row.x + (row.w or 1) and y >= row.y and y < row.y + (row.h or 1) then return row end
    end
    return { x = x, y = y }
end

local function lock_under_mouse(cell)
    local mouse = core.input.get_mouse_position()
    if not mouse then return end
    local x, y = math.floor((mouse.x - rect.x) / cell), math.floor((mouse.y - rect.y) / cell)
    if x < 0 or y < 0 or x >= L.COLS or y >= L.ROWS then return end
    L.toggle(item_at(x, y))
end

function L.render(theme)
    local mc = cfg()
    local vk = tonumber(mc.lock_key) or 0
    local icons = mc.lock_icons ~= false and next(mc.ignored) ~= nil
    if vk == 0 and not icons then return end
    local cell = find_rect(core.get_update_time())
    local down = vk ~= 0 and core.input.is_key_down(vk) == true
    if cell and down and not key_was_down then lock_under_mouse(cell) end
    key_was_down = down
    if not cell or not icons then return end
    local p = core.render.painter()
    if not p then return end
    local size = math.floor(cell * 0.34)
    for x = 0, L.COLS - 1 do
        for y = 0, L.ROWS - 1 do
            if mc.ignored[key_of(x, y)] == true then
                local left, top = rect.x + x * cell, rect.y + y * cell
                p:rect(left + 1, top + 1, cell - 2, cell - 2, { border = { theme.warning[1], theme.warning[2], theme.warning[3], 120 }, border_width = 1, rounding = 2 })
                p:icon(left + cell - size - 3, top + cell - size - 3, "lock", { size = size, color = theme.warning })
            end
        end
    end
end

return L
