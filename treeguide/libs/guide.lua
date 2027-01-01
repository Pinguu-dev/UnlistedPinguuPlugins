local Code = require("code")
local Compare = require("compare")
local Graph = require("graph")

local Guide = { mine = nil, result = nil, build = nil, focus = nil }

local READ_MS, PICK_MS, NOTE_MS, SETTLE_MS = 400, 150, 7000, 2500
local WORK_S = 0.0015
local SHOW_AT_LEAST = 3
local SETS = { "I", "II", "III" }

local store, save
local note, job = nil, nil
local read_at, pick_at, looked = -math.huge, -math.huge, nil
local pending, pending_key = {}, ""
local who = nil
local picks = { sum = nil, again = 0, attr = {}, mark = 0 }
local restored = false

local function call(fn, ...)
    local ok, v = pcall(fn, ...)
    return ok and v or nil
end

function Guide.setup(saved, write)
    store, save = saved, write
end

function Guide.store()
    return store
end

function Guide.save()
    save()
end

function Guide.say(kind, text)
    note = { kind = kind, text = text, till = core.get_update_time() + NOTE_MS }
end

function Guide.note()
    if note and core.get_update_time() > note.till then note = nil end
    return note
end

function Guide.roman(tag)
    return SETS[tag]
end

function Guide.spec()
    return Guide.build and Guide.build.specs[Guide.build.active]
end

local function restart()
    looked, job, read_at = nil, nil, -math.huge
end

function Guide.reset()
    who, Guide.mine, Guide.result, Guide.focus = nil, nil, nil, nil
    pending, pending_key = {}, ""
    picks = { sum = nil, again = 0, attr = {}, mark = 0 }
    restart()
end

function Guide.import(text)
    if not Graph.ready then return Guide.say("warning", "Still reading the tree from the game files. Try again in a moment.") end
    local build, no
    if Code.is_planner(text) then
        build, no = Code.planner(text)
    else
        local xml, why = Code.xml(text)
        if not xml then return Guide.say("error", why) end
        build, no = Code.read(xml)
    end
    if not build then return Guide.say("error", no) end
    Guide.build, Guide.result, Guide.focus = build, nil, nil
    store.build = Code.pack(build)
    save()
    restart()
    local spec = Guide.spec()
    if spec.unknown > 0 then Guide.say("warning", spec.unknown .. " points of this build do not exist in your game version.")
    else Guide.say("success", "Build loaded. Open your passive tree to see the marks.") end
end

function Guide.pick_spec(i)
    if not Guide.build or not Guide.build.specs[i] or i == Guide.build.active then return end
    Guide.build.active, store.build.active = i, i
    Guide.result, Guide.focus = nil, nil
    save()
    restart()
end

function Guide.forget()
    Guide.build, Guide.result, Guide.focus, store.build = nil, nil, nil, nil
    save()
    restart()
end

local function asc_of(set)
    for id in pairs(set) do
        local n = Graph.node[id]
        if n.asc then return n.asc end
    end
    return nil
end

local function read_pending()
    local p = call(core.passives.get_pending)
    local list, keys = {}, {}
    for i, c in ipairs(type(p) == "table" and type(p.changes) == "table" and p.changes or {}) do
        list[i] = { Graph.base(c.id), c.allocate == true }
        keys[i] = c.id .. (c.allocate and "+" or "-")
    end
    local key = table.concat(keys, ",")
    if key == pending_key then return false end
    pending, pending_key = list, key
    return true
end

local function read_picks(sum, now)
    if picks.sum == sum and (picks.again == 0 or now < picks.again) then return end
    picks.again = picks.sum ~= sum and now + SETTLE_MS or 0
    picks.sum = sum
    local snap = call(core.build.snapshot)
    picks.attr, picks.mark = {}, 0
    for id, pick in pairs(type(snap) == "table" and type(snap.attribute_overrides) == "table" and snap.attribute_overrides or {}) do
        id = tonumber(id)
        if id then
            picks.attr[id] = pick
            picks.mark += id * #pick * 3
        end
    end
end

local function read_mine(now)
    local set, sum = {}, 0
    local function put(list, tag)
        for _, id in ipairs(type(list) == "table" and list or {}) do
            id = Graph.base(id)
            local n = Graph.node[id]
            if n and not n.start then
                set[id] = tag
                sum += id * (tag * 7 + 1)
            end
        end
    end
    local pts = call(core.weapon_sets.get_passive_points)
    if type(pts) == "table" and type(pts.shared) == "table" then
        put(pts.shared, 0)
        put(pts.set1, 1)
        put(pts.set2, 2)
        put(pts.set3, 3)
    else
        local all = call(core.passives.get_allocated)
        if type(all) ~= "table" then return nil end
        local ids = {}
        for i, n in ipairs(all) do ids[i] = n.graph_id end
        put(ids, 0)
    end
    read_picks(sum, now)
    local goal = Guide.spec()
    for _, c in ipairs(pending) do
        local n = Graph.node[c[1]]
        if n and not n.start then set[c[1]] = c[2] and (set[c[1]] or goal and goal.set[c[1]] or 0) or nil end
    end
    return set, picks.attr, sum + picks.mark
end

local function resume()
    local deadline = os.clock() + WORK_S
    job.deadline = deadline
    local ok, out = coroutine.resume(job.co)
    if not ok then
        job = nil
        core.log_error("Tree Guide: " .. tostring(out))
        Guide.say("error", "The comparison failed. The log has the details.")
    elseif coroutine.status(job.co) == "dead" then
        out.points = job.points
        out.left = math.max(0, job.points and job.points.left or 0)
        out.bright = math.max(SHOW_AT_LEAST, out.left + out.free_now)
        out.short = job.points and math.max(0, out.goal_cost - math.max(0, out.mine_cost - job.points.used) - job.points.total) or 0
        out.match = out.total > 0 and out.right / out.total or 0
        out.ids = {}
        local seen = {}
        local function want(id)
            if not seen[id] then
                seen[id] = true
                out.ids[#out.ids + 1] = id
            end
        end
        for id in pairs(out.status) do want(id) end
        for _, l in ipairs(out.lines or {}) do
            want(l.edge.a)
            want(l.edge.b)
        end
        Guide.result, job = out, nil
        if Guide.focus and not out.status[Guide.focus.id] then Guide.focus = nil end
    end
end

function Guide.tick(now, watching, tree_open)
    if not Graph.ready then return Graph.load(now) end
    if not restored then
        restored = true
        Guide.build = Code.unpack(store.build)
    end
    if not Guide.build or not watching then return end
    if job then return resume() end
    if tree_open and now - pick_at > PICK_MS then
        pick_at = now
        if read_pending() then read_at = -math.huge end
    elseif not tree_open and #pending > 0 then
        pending, pending_key, read_at = {}, "", -math.huge
    end
    if now - read_at < READ_MS then return end
    read_at = now
    who = who or call(core.passives.get_class)
    if type(who) ~= "table" then who = nil return end
    local set, attr, sum = read_mine(now)
    if not set then return end
    local points = call(core.passives.get_points)
    local key = sum .. "|" .. pending_key .. "|" .. (points and points.total .. "," .. points.left or "")
    if key == looked then return end
    looked = key
    local spec = Guide.spec()
    Guide.mine = { set = set, attr = attr, class = who.class, asc = asc_of(set) or who.ascendancy_name }
    local goal = { set = spec.set, attr = spec.attr, class = Guide.build.class, asc = asc_of(spec.set) }
    job = { points = points }
    local mine, mark = Guide.mine, job
    job.co = coroutine.create(function()
        return Compare.run(goal, mine, function()
            if os.clock() > mark.deadline then coroutine.yield() end
        end)
    end)
    resume()
end

return Guide
