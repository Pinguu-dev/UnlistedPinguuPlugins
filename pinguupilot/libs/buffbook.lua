local B = {}

local KEY = "buff_book"
local SCAN_MS = 400
local SAVE_MS = 10000
local OTHER = "Other (type the id)"

local book = nil
local dirty = false
local saved_at = 0
local scan_at = -math.huge
local keys_at = -math.huge
local live = { me = {}, enemy = {} }
local first = { id = nil, names = {} }
local my_keys = {}
local custom = {}

local function load()
    if book then return end
    local v = core.storage.get(KEY)
    book = type(v) == "table" and v or {}
    book.me = book.me or {}
    book.enemy = book.enemy or {}
end

local function note(side, b, stacks, now)
    local row = book[side][b.name]
    local name = b.display_name or b.definition_name
    if not row then
        book[side][b.name] = { name = name or b.name, icon = b.buff_visual_dds, max = stacks, seen = now }
        dirty = true
        return
    end
    if b.buff_visual_dds and row.icon ~= b.buff_visual_dds then
        row.icon = b.buff_visual_dds
        dirty = true
    end
    if name and row.name ~= name then
        row.name = name
        dirty = true
    end
    if stacks > (row.max or 0) then
        row.max = stacks
        dirty = true
    end
    row.seen = now
end

local function collect(e)
    local out = {}
    for _, b in ipairs((e and e:get_buffs()) or {}) do
        if b.name and b.name ~= "" then
            local stacks = math.max(1, tonumber(b.charges) or 0)
            local cur = out[b.name]
            if not cur then
                out[b.name] = { stacks = stacks, count = 1, buff = b }
            else
                cur.count += 1
                cur.stacks = math.max(cur.stacks, stacks)
            end
        end
    end
    for _, v in pairs(out) do v.stacks = math.max(v.stacks, v.count) end
    return out
end

local function refresh_keys(now)
    if now - keys_at < 30000 then return end
    keys_at = now
    my_keys = {}
    for _, row in ipairs(require("snapshot").skills() or {}) do
        if row.skill_key then my_keys[row.skill_key] = true end
        if row.instance_id then my_keys[row.instance_id] = true end
    end
end

function B.scan(me, target, now)
    load()
    if now - scan_at < SCAN_MS then return end
    scan_at = now
    refresh_keys(now)
    live.me = collect(me)
    for _, v in pairs(live.me) do note("me", v.buff, v.stacks, now) end
    live.enemy = {}
    if target and target:is_valid() then
        local id = target:get_id()
        local buffs = collect(target)
        if first.id ~= id then
            first.id = id
            first.names = {}
            for name in pairs(buffs) do first.names[name] = true end
        end
        live.enemy = buffs
        for name, v in pairs(buffs) do
            local b = v.buff
            local linked = (b.skill_key and my_keys[b.skill_key]) or (b.skill_instance_id and my_keys[b.skill_instance_id])
            if linked or not first.names[name] or book.enemy[name] ~= nil then note("enemy", b, v.stacks, now) end
        end
    else
        first.id = nil
    end
    if dirty and now - saved_at > SAVE_MS then
        saved_at = now
        dirty = false
        core.storage.set(KEY, book)
    end
end

function B.flush()
    if book and dirty then
        dirty = false
        core.storage.set(KEY, book)
    end
end

function B.entry(side, id)
    load()
    return book[side][id]
end

function B.live(side, id)
    return live[side][id]
end

local function sorted(side)
    load()
    local list = {}
    for id, row in pairs(book[side]) do list[#list + 1] = { id = id, row = row } end
    table.sort(list, function(a, b)
        local la, lb = live[side][a.id] ~= nil, live[side][b.id] ~= nil
        if la ~= lb then return la end
        return tostring(a.row.name):lower() < tostring(b.row.name):lower()
    end)
    return list
end

local function label_of(id, row)
    if row and row.name and row.name ~= id then return row.name .. "  (" .. id .. ")" end
    return id
end

function B.picker(kit, id, side, value, width)
    local list = sorted(side)
    local present = false
    for _, x in ipairs(list) do
        if x.id == value then present = true end
    end
    if value and value ~= "" and not present then list[#list + 1] = { id = value, row = nil } end
    local options, items, index = {}, {}, 0
    for i, x in ipairs(list) do
        options[i] = label_of(x.id, x.row)
        local l = live[side][x.id]
        if l then
            items[i] = { hint = "active x" .. l.stacks }
        elseif x.row and (x.row.max or 0) > 1 then
            items[i] = { hint = "max " .. x.row.max }
        end
        if x.id == value then index = i end
    end
    options[#options + 1] = OTHER
    local entry = value and value ~= "" and B.entry(side, value)
    if entry and entry.icon and entry.icon ~= "" then
        kit.image(entry.icon, { size = 24, rounding = 4 })
    else
        kit.icon(side == "me" and "user" or "skull", { size = 18 })
    end
    kit.same_line()
    local key = id .. side
    local out, changed = value, false
    if custom[key] then
        local c, v = kit.input(id .. "in", tostring(value or ""), { hint = "buff id", width = width - 40 })
        if c then out, changed = v, true end
        kit.same_line()
        if kit.button("List", { kind = "ghost", icon = "list" }) then custom[key] = nil end
    else
        local c, i = kit.dropdown(id .. "dd", options, index, { width = width, search = true, items = items, placeholder = "pick a buff" })
        if c then
            if i == #options then
                custom[key] = true
            elseif list[i] then
                out, changed = list[i].id, true
            end
        end
    end
    local l = value and live[side][value]
    if l then
        kit.same_line()
        kit.badge("x" .. l.stacks)
    end
    return changed, out
end

return B
