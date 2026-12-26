local Labels = require("labels")

local CHECK, RETRY_MS, DORMANT_MS, SCAN_MS = 8, 250, 2000, 1000
local MOVE_MS, LOOKS = 200, 2
local NEAR, GONE_MS = 70, 1500
local KEEP = 4
local READS, READ_MS = 8, 500

local Hunt = { me = nil, rares = {}, order = {}, target = nil, count = 0 }

local waiting, scanned, scan_at, move_at = {}, false, -math.huge, -math.huge
local instance, memory, visits = nil, {}, {}
local turn = 0

local function gap(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

Hunt.gap = gap

local function place(rec, e)
    local pos = e:get_position()
    if not pos then return false end
    rec.x, rec.y = pos.x, pos.y
    local w = e:get_ground_position()
    if w then rec.wx, rec.wy, rec.wz = w.x, w.y, w.z end
    return rec.wx ~= nil
end

local function look(rec, e, now)
    rec.buffs = Labels.buffs(e:get_buff_details() or {}, rec.mods, now)
    local v = e:get_vitals()
    if v and v.life and v.life.max > 0 then rec.life = math.clamp(v.life.current / v.life.max, 0, 1) end
end

local function drop(id)
    Hunt.rares[id] = nil
    if Hunt.target == id then Hunt.target = nil end
end

local function consider(id, now)
    local e = core.object_manager.get_entity(id)
    if not e then return nil end
    local rarity = e:get_rarity()
    if not rarity then return now + RETRY_MS end
    if rarity ~= "rare" and rarity ~= "unique" then return nil end
    if e:is_alive() == false then return nil end
    if e:is_hostile() ~= true then return now + DORMANT_MS end
    local rec = { id = id, name = e:get_name() or "Rare monster", unique = rarity == "unique", mods = {}, buffs = {}, life = 1, live = true, reads = 0, read_at = 0 }
    if not place(rec, e) then return now + RETRY_MS end
    Hunt.rares[id] = rec
    return nil
end

function Hunt.added(e)
    if e:get_kind() ~= "monster" then return end
    local id = e:get_id()
    if id then waiting[id] = 0 end
end

function Hunt.removed(id)
    waiting[id] = nil
end

function Hunt.died(e)
    local id = e:get_id()
    if not id then return end
    waiting[id] = nil
    drop(id)
end

function Hunt.leave()
    if instance and next(Hunt.rares) then
        for _, rec in pairs(Hunt.rares) do rec.live, rec.missing, rec.buffs = false, nil, {} end
        memory[instance] = Hunt.rares
        local at = table.find(visits, instance)
        if at then table.remove(visits, at) end
        visits[#visits + 1] = instance
        if #visits > KEEP then memory[table.remove(visits, 1)] = nil end
    elseif instance then
        memory[instance] = nil
    end
    Hunt.me, Hunt.rares, Hunt.order, Hunt.target, Hunt.count = nil, {}, {}, nil, 0
    waiting, scanned, scan_at, move_at, instance = {}, false, -math.huge, -math.huge, nil
end

local function enter(area)
    local id = area:get_instance_id()
    if not id then return end
    instance = id
    for key, rec in pairs(memory[id] or {}) do
        if not Hunt.rares[key] then Hunt.rares[key] = rec end
    end
end

local function scan(now)
    if now - scan_at < SCAN_MS then return end
    scan_at = now
    local rows = core.object_manager.get_entity_rows({ kind = "monster", sleeping = true })
    if not rows then return end
    scanned = true
    for _, r in ipairs(rows) do
        if r.id then waiting[r.id] = 0 end
    end
end

local function check(now)
    local n = 0
    for id, at in pairs(waiting) do
        if now >= at then
            waiting[id] = consider(id, now)
            n += 1
            if n >= CHECK then return end
        end
    end
end

local function follow(now)
    for id, rec in pairs(Hunt.rares) do
        local e = core.object_manager.get_entity(id)
        if e then
            rec.live, rec.missing = true, nil
            if e:is_alive() == false then drop(id) else place(rec, e) end
        else
            rec.live = false
            if gap(rec, Hunt.me) < NEAR then
                rec.missing = rec.missing or now
                if now - rec.missing > GONE_MS then drop(id) end
            else
                rec.missing = nil
            end
        end
    end
end

local function arrange(uniques)
    local list = {}
    for _, rec in pairs(Hunt.rares) do
        if uniques or not rec.unique then
            rec.far = gap(rec, Hunt.me)
            list[#list + 1] = rec
        end
    end
    table.sort(list, function(a, b)
        if a.far == b.far then return a.id < b.id end
        return a.far < b.far
    end)
    Hunt.order, Hunt.count = list, #list
    local aim = Hunt.target and Hunt.rares[Hunt.target]
    if aim and aim.unique and not uniques then Hunt.target = nil end
end

local function read(now)
    for _, rec in ipairs(Hunt.order) do
        if #rec.mods == 0 and rec.live and rec.reads < READS and now >= rec.read_at then
            local e = core.object_manager.get_entity(rec.id)
            if e then
                rec.reads += 1
                rec.read_at = now + READ_MS
                rec.mods = Labels.mods(e:get_mods() or {})
                return
            end
        end
    end
end

local function inspect(now)
    read(now)
    local list = Hunt.order
    for _ = 1, math.min(LOOKS, #list) do
        turn = turn % #list + 1
        local rec = list[turn]
        local e = rec.live and core.object_manager.get_entity(rec.id)
        if e then look(rec, e, now) end
    end
end

function Hunt.aim()
    return Hunt.target and Hunt.rares[Hunt.target]
end

function Hunt.choose(id)
    Hunt.target = Hunt.target ~= id and id or nil
end

function Hunt.tick(area, now, uniques)
    local player = core.object_manager.get_local_player()
    local pos = player and player:get_position()
    if not pos then return end
    Hunt.me = { x = pos.x, y = pos.y }
    if not instance then enter(area) end
    if not scanned then scan(now) end
    check(now)
    if now - move_at >= MOVE_MS then
        move_at = now
        follow(now)
        arrange(uniques)
    end
    inspect(now)
end

return Hunt
