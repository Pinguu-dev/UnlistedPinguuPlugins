local Crystals = {}

local SCAN_MS = 400
local GONE_MS = 3000
local GONE_CELLS = 40
local PACK_CELLS = 60
local PATH = "MiscellaneousObjects/"

local known = {}
local scanned = -math.huge
local last_error = nil

function Crystals.reset()
    known = {}
    scanned = -math.huge
    last_error = nil
end

local function near(a, b, cells)
    return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 <= cells * cells
end

local function note(c, entity)
    local text = "released " .. tostring(c.released) .. ", clickable " .. tostring(entity:is_targetable()) .. ", listed " .. tostring(c.listed) .. ", monster " .. tostring(c.monster)
    if c.text == text or (c.logged or 0) >= 12 then return end
    c.text = text
    c.logged = (c.logged or 0) + 1
    core.log("Bot: essence " .. tostring(c.id) .. " at " .. math.floor(c.x) .. "," .. math.floor(c.y) .. ": " .. text)
end

local function check(c)
    if c.released then c.opened = true end
    c.fight = false
    local m = c.monster and core.object_manager.get_entity(c.monster)
    if not m then return end
    local immune = m:cannot_be_damaged()
    -- A trapped monster can report damageable before the monolith is opened.
    -- Trust explicit release state, not the monster's transient flags.
    if not c.opened and c.release_known ~= true and c.clicked_at and immune == false then
        local monolith = core.object_manager.get_entity(c.id)
        if not monolith or monolith:is_targetable() == false then c.opened = true end
    end
    c.fight = c.opened == true and immune == false and m:is_alive() ~= false and m:is_hostile() == true
    if c.fight then c.monster_at = m:get_position() or c.monster_at end
end

local function touch(entity, now)
    local id, p = entity:get_id(), entity:get_position()
    if not id or not p then return nil end
    local c = known[id]
    if not c then
        c = { id = id, names = {} }
        known[id] = c
    end
    c.x, c.y, c.seen, c.entity = p.x, p.y, now, entity
    return c
end

function Crystals.update(now, pos)
    if now - scanned < SCAN_MS then return known end
    scanned = now
    local list, why = core.league.essence.get_monoliths()
    if type(list) ~= "table" and why ~= last_error then
        last_error = why
        core.log("Bot: essences not readable: " .. tostring(why))
    end
    for _, c in pairs(known) do c.listed = false end
    for _, m in ipairs(type(list) == "table" and list or {}) do
        local c = m.entity and touch(m.entity, now)
        if c then
            c.listed = true
            if type(m.released) == "boolean" then c.release_known = true end
            c.released = c.released or m.released == true
            c.corrupted = m.corrupted
            c.monster = m.monster and m.monster:get_id() or c.monster
            if #(m.essences or {}) > 0 then
                c.names = {}
                for i, es in ipairs(m.essences) do c.names[i] = tostring(es.name) end
            end
        end
    end
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Monolith", sleeping = true }) or {}) do
        local path = tostring(e:get_path() or "")
        if path:find(PATH, 1, true) and not path:find("MiniMonolith", 1, true) then touch(e, now) end
    end
    for id, c in pairs(known) do
        if c.seen == now then
            note(c, c.entity)
        elseif now - c.seen > GONE_MS and near(pos, c, GONE_CELLS) and not core.object_manager.get_entity(id) then
            c.released = true
        end
        check(c)
    end
    return known
end

function Crystals.get(id)
    return known[id]
end

function Crystals.clicked(id, now)
    local c = known[id]
    if not c then return end
    c.clicks = (c.clicks or 0) + 1
    c.clicked_at = c.clicked_at or now
end

function Crystals.freed()
    local out = {}
    for _, c in pairs(known) do
        if c.fight and c.monster_at then out[#out + 1] = { id = c.monster, cell = c.monster_at } end
    end
    return out
end

-- Exact IDs only: never suppress unrelated enemies near an Essence.
function Crystals.blocks(id)
    if not id then return false end
    for _, c in pairs(known) do
        if c.id == id or (not c.opened and c.monster == id) then return true end
    end
    return false
end

function Crystals.holds(id, p, attackable)
    for _, c in pairs(known) do
        if not c.opened and (c.monster == id or (not attackable and near(p, c, PACK_CELLS))) then return true end
    end
    return false
end

return Crystals
