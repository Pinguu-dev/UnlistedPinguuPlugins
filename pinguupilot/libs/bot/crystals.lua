local Crystals = {}

local SCAN_MS = 250
local GONE_MS = 3000
local GONE_CELLS = 40
local PATH = "Metadata/MiscellaneousObjects/Monolith"
local MINI_PATH = "Metadata/MiscellaneousObjects/MiniMonolith"
local MINI_MATCH = 3
local MINI_GROUP = 65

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
        c = { id = id, names = {}, minis = {}, members = {} }
        known[id] = c
    end
    c.x, c.y, c.seen, c.entity = p.x, p.y, now, entity
    return c
end

function Crystals.update(now, pos)
    if now - scanned < SCAN_MS then return known end
    scanned = now
    local ok, list, why = pcall(core.league.essence.get_monoliths)
    if not ok then why, list = list, nil end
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
    local minis = {}
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Monolith", sleeping = true }) or {}) do
        local path = tostring(e:get_path() or "")
        if path == PATH then
            local c = touch(e, now)
            if c then c.fallback = true end
        elseif path == MINI_PATH then
            local p=e:get_position()
            if p then minis[#minis+1]={id=e:get_id(),x=p.x,y=p.y} end
        end
    end
    for id, c in pairs(known) do
        if c.seen == now then
            note(c, c.entity)
        elseif now - c.seen > GONE_MS and near(pos, c, GONE_CELLS) and not core.object_manager.get_entity(id) then
            c.released = true
        end
        check(c)
    end
    -- The SDK monolith row links only the rare. Its surrounding MiniMonolith
    -- objects identify the ordinary captives by their exact grid positions.
    -- Attribute each mini to the closest main crystal, including released
    -- crystals in the comparison so an already freed pack is never reassigned.
    for _, mini in ipairs(minis) do
        local owner, best=nil, MINI_GROUP*MINI_GROUP
        for _, c in pairs(known) do
            local d=(c.x-mini.x)^2+(c.y-mini.y)^2
            if d<=best then owner,best=c,d end
        end
        if owner and not owner.opened then
            owner.minis[mini.id]={x=mini.x,y=mini.y,seen=now}
        end
    end
    for _, c in pairs(known) do
        for id, mini in pairs(c.minis) do
            if now-mini.seen>2000 then c.minis[id]=nil end
        end
    end
    return known
end

function Crystals.get(id)
    return known[id]
end

function Crystals.clickable(c)
    if c.opened or not c.entity then return false end
    -- A successful SDK list is authoritative even if the name list is empty.
    -- When it fails (e.g. corrupted Essence data), use only the exact monolith
    -- entity and require an explicitly clickable object.
    if c.listed then return true end
    if not c.fallback then return false end
    local entity = core.object_manager.get_entity(c.id)
    local ok, clickable = pcall(function() return entity and entity:is_targetable() end)
    return ok and clickable == true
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
function Crystals.blocks(id, entity)
    if not id then return false end
    for _, c in pairs(known) do
        if c.id == id or (not c.opened and (c.monster == id or c.members[id])) then return true end
        if not c.opened and entity and Crystals.clickable(c) then
            local ok, held = pcall(function()
                local p = entity:get_position()
                if not p or not near(p,c,MINI_GROUP+MINI_MATCH)
                    or entity:get_kind()~="monster" or entity:cannot_be_damaged()~=true then return false end
                if not c.monster and near(p,c,MINI_MATCH) then return true end
                for _, mini in pairs(c.minis) do
                    if near(p,mini,MINI_MATCH) then return true end
                end
                return false
            end)
            if ok and held then c.members[id]=true; return true end
        end
    end
    return false
end

function Crystals.holds(id, p, attackable)
    for _, c in pairs(known) do
        if not c.opened then
            if c.monster==id or c.members[id] then return true end
            if not attackable and p then
                if not c.monster and near(p,c,MINI_MATCH) then return true end
                for _, mini in pairs(c.minis) do
                    if near(p,mini,MINI_MATCH) then if id then c.members[id]=true end; return true end
                end
            end
        end
    end
    return false
end

function Crystals.position_blocked(p)
    if not p then return false end
    for _,c in pairs(known) do
        if not c.opened and Crystals.clickable(c) then
            if near(p,c,MINI_MATCH) then return true end
            for _,mini in pairs(c.minis) do if near(p,mini,MINI_MATCH) then return true end end
        end
    end
    return false
end

-- The host's rarity/volatile/melee discs include sealed monsters. Filter
-- only their passive proximity shapes, not real attacks or ground effects.
function Crystals.danger(cell)
    local d, why = core.nav.get_danger(cell)
    if not d or not d.in_danger or d.complete ~= true or type(d.sources) ~= "table" or #d.sources == 0 then return d, why end
    local sources, high, removed = {}, false, false
    for _, s in ipairs(d.sources) do
        local captive = false
        if (s.kind == "monster" or s.kind == "melee") and s.id then
            local e = s.entity or core.object_manager.get_entity(s.id)
            local ok, held = pcall(function()
                return e and e:is_alive() == true and e:cannot_be_damaged() == true and Crystals.blocks(s.id,e)
            end)
            captive = ok and held == true
        end
        if captive then removed = true else
            sources[#sources+1] = s
            high = high or s.high == true
        end
    end
    if not removed then return d, why end
    local filtered = table.clone(d)
    filtered.sources, filtered.high, filtered.in_danger = sources, high, #sources > 0
    return filtered, why
end

function Crystals.nearby(pos, radius, usable)
    local best, bd=nil,radius*radius
    for _, c in pairs(known) do
        if Crystals.clickable(c) and (not usable or usable(c)) then
            local d=(c.x-pos.x)^2+(c.y-pos.y)^2
            if d<bd then best,bd=c,d end
        end
    end
    return best
end

return Crystals
