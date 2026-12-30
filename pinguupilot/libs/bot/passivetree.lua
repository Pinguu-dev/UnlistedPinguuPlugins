local Store = require("bot.store")

local T = { revision = 0 }

local FILE = "metadata/passiveskillgraph.psg"
local RETRY_MS = 3000
local SHORT_START = 12
local UNDO = 30
local NONE = { add = {}, drop = {} }

local NODE_PARTS, EDGE_PARTS = 8, 4
local graph = nil
local loading = nil
local tried_at = -math.huge
local plans = {}
local undo = {}

local function rows_of(query)
    local ok, rows = pcall(core.data.sql, query)
    return ok and type(rows) == "table" and rows or {}
end

local function load_nodes(g, part)
    for _, r in ipairs(rows_of("select n.PassiveSkillId as id, n.x as x, n.y as y, s.Name as name, s.Icon_DDSFile as icon, s.PassiveSkillGraphId as graph, s.IsAttribute as attribute, "
        .. "s.IsNotable as notable, s.IsKeystone as keystone, s.IsJewelSocket as jewel, s.Characters_count as start from game_passive_nodes n join gd_PassiveSkills s on s._row = n.PassiveSkillRow "
        .. "where n.file = '" .. FILE .. "' and s.Ascendancy is null and s.IsJustIcon = 0 and s.IsProxyPassive = 0 and s.IsMultipleChoiceOption = 0 and s.IsAnointmentOnly = 0 and s.IsFree = 0 and n.grp % " .. NODE_PARTS .. " = " .. part)) do
        if not g.node[r.id] then
            local n = {
                id = r.id, x = r.x, y = r.y, name = r.name, icon = r.icon, graph = r.graph, attribute = r.attribute == 1,
                notable = r.notable == 1, keystone = r.keystone == 1, jewel = r.jewel == 1, start = (r.start or 0) > 0,
            }
            g.node[r.id], g.near[r.id] = n, {}
            g.list[#g.list + 1] = n
        end
    end
end

local function load_edges(g, part)
    for _, r in ipairs(rows_of("select FromId as a, ToId as b from game_passive_edges where file = '" .. FILE .. "' and idx % " .. EDGE_PARTS .. " = " .. part)) do
        if r.a ~= r.b and g.node[r.a] and g.node[r.b] and not g.near[r.a][r.b] then
            g.near[r.a][r.b], g.near[r.b][r.a] = true, true
            g.edges[#g.edges + 1] = { g.node[r.a], g.node[r.b] }
        end
    end
end

local function load_locks(g)
    for _, r in ipairs(rows_of("select p.Id as node, k.Id as needs from gd_PassiveSkills__UnlockedBy x join gd_PassiveSkills p on p._row = x._row join gd_PassiveSkills k on k._row = x.value")) do
        if g.node[r.node] then
            g.locks[r.node] = g.locks[r.node] or {}
            table.insert(g.locks[r.node], r.needs)
        end
    end
end

function T.missing(g, id, have)
    local out = {}
    for _, needs in ipairs(g.locks[id] or {}) do
        if not have[needs] then out[#out + 1] = needs end
    end
    return out
end

local function load_classes(g)
    for _, r in ipairs(rows_of("select p.Id as node, c.Name as class from gd_PassiveSkills__Characters x join gd_PassiveSkills p on p._row = x._row join gd_Characters c on c._row = x.value")) do
        g.starts[r.class] = r.node
    end
    for _, r in ipairs(rows_of("select owner_name as class, skill_to_override_id as base, override_id as other, override_name as name from game_class_passive_overrides where scope = 'class'")) do
        g.alias[r.class] = g.alias[r.class] or { base = {}, name = {} }
        g.alias[r.class].base[r.other] = r.base
        g.alias[r.class].name[r.base] = r.name
    end
end

function T.same_start(a, b)
    return graph ~= nil and graph.starts[a] ~= nil and graph.starts[a] == graph.starts[b]
end

function T.ready()
    return graph ~= nil
end

function T.load()
    if graph then return graph end
    if not loading then
        local now = core.get_update_time()
        if now - tried_at < RETRY_MS then return nil end
        tried_at = now
        loading = { step = 0, g = { node = {}, near = {}, starts = {}, alias = {}, list = {}, edges = {}, locks = {} } }
    end
    local g, step = loading.g, loading.step
    loading.step += 1
    if step < NODE_PARTS then
        load_nodes(g, step)
    elseif step < NODE_PARTS + EDGE_PARTS then
        load_edges(g, step - NODE_PARTS)
    else
        load_classes(g)
        load_locks(g)
        loading = nil
        if #g.list > 0 then graph = g end
    end
    return graph
end

function T.name(g, class, node)
    local a = g.alias[class or ""]
    return a and a.name[node.id] or node.name
end

function T.owned(g, class, allocated)
    local out, by_graph = {}, g.by_graph
    if not by_graph then
        by_graph = {}
        for _, n in ipairs(g.list) do by_graph[n.graph] = n.id end
        g.by_graph = by_graph
    end
    local a = g.alias[class or ""]
    for _, n in ipairs(allocated or {}) do
        local id = a and a.base[n.id or ""] or by_graph[n.graph_id or -1] or n.id
        if id then out[id] = true end
    end
    return out
end

function T.path(g, from, goals, unlocked_only)
    local before, queue, head = {}, {}, 1
    for id in pairs(from) do
        if g.near[id] then queue[#queue + 1] = id end
    end
    table.sort(queue)
    for _, id in ipairs(queue) do before[id] = false end
    while queue[head] do
        local id = queue[head]
        head += 1
        if goals[id] and before[id] ~= false then
            local out = {}
            while before[id] do
                table.insert(out, 1, id)
                id = before[id]
            end
            return out
        end
        local next_ids = {}
        for other in pairs(g.near[id]) do
            if before[other] == nil and not g.node[other].start and not (unlocked_only and #T.missing(g, other, from) > 0) then next_ids[#next_ids + 1] = other end
        end
        table.sort(next_ids)
        for _, other in ipairs(next_ids) do
            before[other] = id
            queue[#queue + 1] = other
        end
    end
    return nil
end

local function reach(g, start, ids)
    local have, order, left = { [start] = true }, {}, {}
    for _, id in ipairs(ids) do
        if g.node[id] and not left[id] then left[id] = true end
    end
    local list, seen = {}, {}
    for _, id in ipairs(ids) do
        if left[id] and not seen[id] then
            seen[id] = true
            list[#list + 1] = id
        end
    end
    while true do
        local at = nil
        for k, id in ipairs(list) do
            for other in pairs(g.near[id]) do
                if have[other] then
                    at = k
                    break
                end
            end
            if at then break end
        end
        if not at then break end
        local id = table.remove(list, at)
        have[id] = true
        order[#order + 1] = id
    end
    return order, list
end

local function fitted(g, start, ids)
    local goals = {}
    for _, id in ipairs(ids) do
        if g.node[id] then goals[id] = true end
    end
    for other in pairs(g.near[start]) do
        if goals[other] then return ids, 0, 0 end
    end
    local bridge = T.path(g, { [start] = true }, goals)
    if not bridge then return ids, 0, 0 end
    local join = bridge[#bridge]
    local at = table.find(ids, join) or 1
    local rest = {}
    for k = at, #ids do rest[#rest + 1] = ids[k] end
    local cut = 0
    if at > 1 and at - 1 <= SHORT_START then
        local _, loose = reach(g, start, table.move(rest, 1, #rest, #bridge + 1, table.clone(bridge)))
        if #loose == 0 then cut = at - 1 end
    end
    local out = table.clone(bridge)
    for k, id in ipairs(ids) do
        if k > cut and id ~= join then out[#out + 1] = id end
    end
    return out, #bridge - 1, cut
end

local function key_of(guide, class)
    return guide.name .. "|" .. tostring(class)
end

local function store()
    local mc = Store.module("story")
    mc.guide_tree = mc.guide_tree or {}
    return mc.guide_tree
end

function T.edits(guide, class)
    local e = store()[key_of(guide, class)]
    return e or NONE
end

local function change(guide, class, fn)
    local key = key_of(guide, class)
    local e = T.edits(guide, class)
    undo[key] = undo[key] or {}
    table.insert(undo[key], Store.copy(e))
    if #undo[key] > UNDO then table.remove(undo[key], 1) end
    local new = Store.copy(e)
    fn(new)
    store()[key] = (#new.add > 0 or next(new.drop) ~= nil) and new or nil
    T.revision += 1
    Store.touch()
end

function T.changed(guide, class)
    return store()[key_of(guide, class)] ~= nil
end

function T.can_undo(guide, class)
    local u = undo[key_of(guide, class)]
    return u ~= nil and #u > 0
end

function T.undo(guide, class)
    local key = key_of(guide, class)
    local u = undo[key]
    local e = u and table.remove(u)
    if not e then return false end
    store()[key] = (#e.add > 0 or next(e.drop) ~= nil) and e or nil
    T.revision += 1
    Store.touch()
    return true
end

function T.reset(guide, class)
    if not T.changed(guide, class) then return end
    change(guide, class, function(e) e.add, e.drop = {}, {} end)
end

function T.plan(guide, k, class)
    local g = T.load()
    local stage = guide.stages[k]
    if not g or not stage then return nil end
    local start = g.starts[class or ""] or g.starts[guide.class or ""]
    if not start then return nil end
    local e = T.edits(guide, class)
    local p = plans[stage]
    if p and p.edits == e and p.revision == T.revision and p.start == start then return p end
    local base, extra, cut = fitted(g, start, stage.passives)
    local ids = {}
    for _, a in ipairs(e.add) do
        if a.first then ids[#ids + 1] = a.id end
    end
    local in_base = {}
    for _, id in ipairs(base) do
        in_base[id] = true
        if not e.drop[id] then ids[#ids + 1] = id end
    end
    for _, a in ipairs(e.add) do
        if not a.first then ids[#ids + 1] = a.id end
    end
    local order, loose = reach(g, start, ids)
    p = { order = order, loose = loose, start = start, place = {}, broken = {}, in_base = in_base, extra = extra, cut = cut, edits = e, revision = T.revision, graph = g }
    for n, id in ipairs(order) do p.place[id] = n end
    for _, id in ipairs(loose) do p.broken[id] = true end
    plans[stage] = p
    return p
end

local function connected(p)
    local from = { [p.start] = true }
    for _, id in ipairs(p.order) do from[id] = true end
    return from
end

function T.route(guide, k, class, id)
    local p = T.plan(guide, k, class)
    if not p or not p.graph.node[id] or p.graph.node[id].start then return nil end
    return T.path(p.graph, connected(p), { [id] = true })
end

local function add_all(e, p, ids, first)
    local there = {}
    for _, a in ipairs(e.add) do there[a.id] = true end
    for _, id in ipairs(ids) do
        if e.drop[id] then
            e.drop[id] = nil
        elseif not there[id] and not p.in_base[id] then
            e.add[#e.add + 1] = { id = id, first = first == true or nil }
        end
    end
end

function T.toggle(guide, k, class, id, first)
    local p = T.plan(guide, k, class)
    if not p or not p.graph.node[id] or p.graph.node[id].start then return nil end
    if p.place[id] or p.broken[id] then
        change(guide, class, function(e)
            for n = #e.add, 1, -1 do
                if e.add[n].id == id then table.remove(e.add, n) end
            end
            if p.in_base[id] then e.drop[id] = true end
        end)
        return -1
    end
    local way = T.route(guide, k, class, id)
    if not way then return nil end
    change(guide, class, function(e) add_all(e, p, way, first) end)
    return #way
end

function T.connect(guide, k, class, first)
    local p = T.plan(guide, k, class)
    if not p or #p.loose == 0 then return 0 end
    local from, open, ids = connected(p), table.clone(p.broken), {}
    while next(open) ~= nil do
        local way = T.path(p.graph, from, open)
        if not way then break end
        for _, id in ipairs(way) do
            if not p.broken[id] then ids[#ids + 1] = id end
            from[id], open[id] = true, nil
        end
    end
    if #ids == 0 then return 0 end
    change(guide, class, function(e) add_all(e, p, ids, first) end)
    return #ids
end

return T
