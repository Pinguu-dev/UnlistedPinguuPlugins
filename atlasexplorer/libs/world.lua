local World = {
    n = 0, x = {}, y = {}, name = {}, status = {}, tried = {}, biome = {}, kind = {}, points = {}, content = {}, reward = {}, owner = {}, links = {},
    at = {}, version = 0, finished = 0,
}

World.STATUS = { "Available", "In progress", "Failed", "Unattempted", "Attempted", "Locked", "Completed" }
World.OPEN, World.LOCKED, World.DONE = 3, 6, 7

local CODE = {}
for i, s in ipairs(World.STATUS) do CODE[s] = i end

local CHUNK, WORK_MS, SAVE_MS = 2500, 2, 60000
local FLAGS = { "corrupted", "nexus", "cleansed", "citadel", "unique", "tower", "simulacrum" }
local LABEL = { corrupted = "Corrupted", nexus = "Nexus", cleansed = "Cleansed", citadel = "Citadel", unique = "Unique", tower = "Tower", simulacrum = "Simulacrum" }
local job, dirty, saved_at, rows_points = nil, false, -math.huge, nil

local function key(x, y)
    return (x + 4096) * 8192 + y + 4096
end

function World.find(x, y)
    return World.at[key(x, y)]
end

function World.tag(i)
    return World.x[i] .. "," .. World.y[i]
end

function World.by_tag(tag)
    local x, y = tostring(tag):match("^(%-?%d+),(%-?%d+)$")
    return x and World.find(tonumber(x), tonumber(y)) or nil
end

local function add(x, y)
    local i = World.n + 1
    World.n = i
    World.at[key(x, y)] = i
    World.x[i], World.y[i], World.links[i], World.content[i] = x, y, {}, {}
    World.name[i], World.status[i], World.tried[i], World.points[i] = "Unknown", 4, false, 0
    return i
end

local function join(a, b)
    if a == b or table.find(World.links[a], b) then return false end
    table.insert(World.links[a], b)
    table.insert(World.links[b], a)
    return true
end

local function count()
    local n = 0
    for i = 1, World.n do
        if World.status[i] == World.DONE then n += 1 end
    end
    World.finished = n
end

local function tidy(list)
    local out = {}
    for _, c in pairs(type(list) == "table" and list or {}) do
        c = tostring(c)
        if c == "Boss" then c = "PowerfulMapBoss" end
        if not table.find(out, c) then out[#out + 1] = c end
    end
    return out
end

local function import(old)
    for _, r in pairs(old) do
        if type(r) == "table" and r.x and r.y then
            local i = World.find(r.x, r.y) or add(r.x, r.y)
            World.name[i], World.status[i], World.tried[i] = r.n or "Unknown", CODE[r.s] or 4, r.at == true
            World.biome[i], World.kind[i], World.points[i] = r.b, r.t, r.p or 0
            World.content[i], World.reward[i], World.owner[i] = tidy(r.c), r.r, r.o
        end
    end
    for _, r in pairs(old) do
        local a = type(r) == "table" and r.x and World.find(r.x, r.y)
        for _, tag in pairs(a and type(r.l) == "table" and r.l or {}) do
            local b = World.by_tag(tag)
            if b then join(a, b) end
        end
    end
end

local function pack()
    local words, seen, extra, parts = {}, {}, {}, {}
    local function word(s)
        if not s then return 0 end
        if not seen[s] then
            words[#words + 1] = s
            seen[s] = #words
        end
        return seen[s]
    end
    for from = 1, World.n, CHUNK do
        local lines = {}
        for i = from, math.min(World.n, from + CHUNK - 1) do
            local content, links = {}, {}
            for k, c in ipairs(World.content[i]) do content[k] = word(c) end
            for _, j in ipairs(World.links[i]) do
                if j > i then links[#links + 1] = (World.x[j] - World.x[i]) .. ":" .. (World.y[j] - World.y[i]) end
            end
            lines[#lines + 1] = table.concat({
                World.x[i], World.y[i], word(World.name[i]), World.status[i], World.tried[i] and 1 or 0, word(World.biome[i]), word(World.kind[i]), World.points[i],
                table.concat(content, "."), table.concat(links, "."),
            }, ",")
            if World.reward[i] or World.owner[i] then extra[World.tag(i)] = { r = World.reward[i], o = World.owner[i] } end
        end
        parts[#parts + 1] = table.concat(lines, "\n")
    end
    return { words = words, extra = extra, parts = #parts }, parts
end

local function unpack_all(head, parts)
    local words, later = head.words, {}
    for _, text in ipairs(parts) do
        for line in text:gmatch("[^\n]+") do
            local f = string.split(line, ",")
            local i = add(tonumber(f[1]), tonumber(f[2]))
            World.name[i], World.status[i], World.tried[i] = words[tonumber(f[3])] or "Unknown", tonumber(f[4]), f[5] == "1"
            World.biome[i], World.kind[i], World.points[i] = words[tonumber(f[6])], words[tonumber(f[7])], tonumber(f[8])
            for c in f[9]:gmatch("%d+") do table.insert(World.content[i], words[tonumber(c)]) end
            if f[10] ~= "" then later[i] = f[10] end
        end
    end
    for i, text in pairs(later) do
        for dx, dy in text:gmatch("(%-?%d+):(%-?%d+)") do
            local j = World.find(World.x[i] + tonumber(dx), World.y[i] + tonumber(dy))
            if j then join(i, j) end
        end
    end
    for tag, e in pairs(head.extra or {}) do
        local i = World.by_tag(tag)
        if i then World.reward[i], World.owner[i] = e.r, e.o end
    end
end

function World.save(force)
    local now = core.get_update_time()
    if not dirty or not force and now - saved_at < SAVE_MS then return end
    saved_at = now
    local head, parts = pack()
    for i, text in ipairs(parts) do
        if core.storage.set("part" .. i, text) == false then return end
    end
    if core.storage.set("head", head) ~= false then dirty = false end
end

function World.load()
    local head = core.storage.get("head")
    if type(head) == "table" and head.words then
        local parts = {}
        for i = 1, head.parts do parts[i] = core.storage.get("part" .. i) or "" end
        unpack_all(head, parts)
    else
        local old = core.storage.get("cache")
        if type(old) == "table" then
            import(old)
            dirty = World.n > 0
            World.save(true)
            if not dirty then core.storage.set("cache", nil) end
        end
    end
    count()
    World.version += 1
end

local function state_of(s)
    if s.in_progress then return 2 end
    if s.completed then return 7 end
    if s.failed then return 3 end
    if s.traversable then return 1 end
    if s.attempted then return 5 end
    if s.unlock_met == false then return 6 end
    return 4
end

local function points_of(row)
    if not rows_points then
        rows_points = {}
        for _, r in ipairs(core.endgame.get_static_nodes() or {}) do
            if r.atlas_row and (r.points or 0) > 0 then rows_points[r.atlas_row] = r.points end
        end
    end
    return row and rows_points[row] or 0
end

function World.scan()
    if job then return end
    local list = core.endgame.get_nodes()
    if type(list) ~= "table" or #list == 0 then return end
    local ids = {}
    for _, n in ipairs(list) do
        if n.id and n.x and n.y then ids[n.id] = n end
    end
    job = { list = list, ids = ids, i = 0, changed = false }
end

local function take(n, ids)
    if not n.x or not n.y then return false end
    local i, fresh = World.find(n.x, n.y), false
    if not i then
        i, fresh = add(n.x, n.y), true
    end
    local s = n.state or {}
    local content = tidy(n.content)
    if s.powerful_boss and not table.find(content, "PowerfulMapBoss") then content[#content + 1] = "PowerfulMapBoss" end
    for _, f in ipairs(FLAGS) do
        if s[f] and not table.find(content, LABEL[f]) then content[#content + 1] = LABEL[f] end
    end
    local status, tried, points = state_of(s), s.attempted == true, points_of(n.atlas_row)
    local home = n.submitted_hideout or {}
    local reward = home.reward_text and home.reward_text ~= "" and tostring(home.reward_text) or nil
    local owner = home.owner and home.owner ~= "" and tostring(home.owner) or nil
    local name = n.area_name or n.area
    local changed = fresh or World.status[i] ~= status or World.tried[i] ~= tried or World.points[i] ~= points or World.reward[i] ~= reward or World.owner[i] ~= owner
        or name and World.name[i] ~= name or table.concat(World.content[i], ",") ~= table.concat(content, ",")
    if changed then
        World.status[i], World.tried[i], World.points[i], World.reward[i], World.owner[i], World.content[i] = status, tried, points, reward, owner, content
        if name then World.name[i] = tostring(name) end
        World.biome[i] = n.biome and tostring(n.biome) or World.biome[i]
        World.kind[i] = n.map_type and tostring(n.map_type) or World.kind[i]
    end
    for _, id in ipairs(n.connections or {}) do
        local m = ids[id]
        local j = m and World.find(m.x, m.y)
        if j and join(i, j) then changed = true end
    end
    return changed
end

function World.work()
    if not job then return false end
    local stop = os.clock() + WORK_MS / 1000
    repeat
        for _ = 1, 20 do
            job.i += 1
            local n = job.list[job.i]
            if not n then
                local changed = job.changed
                job = nil
                if changed then
                    dirty = true
                    count()
                    World.version += 1
                end
                return changed
            end
            if take(n, job.ids) then job.changed = true end
        end
    until os.clock() >= stop
    return false
end

return World
