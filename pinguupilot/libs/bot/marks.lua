local M = { revision = 0, notes = {} }

local KEY = "atlas_marks"
local MAX_TRIES = 2

M.RUN, M.PREFER, M.SKIP = "run", "prefer", "skip"

local list = nil

function M.key(x, y)
    return tostring(x) .. "," .. tostring(y)
end

function M.list()
    if list then return list end
    local saved = core.storage.get(KEY)
    list = type(saved) == "table" and type(saved.list) == "table" and saved.list or {}
    return list
end

function M.save()
    M.revision += 1
    core.storage.set(KEY, { list = M.list() })
end

function M.find(x, y)
    for i, m in ipairs(M.list()) do
        if m.x == x and m.y == y then return m, i end
    end
    return nil
end

function M.same(m, n)
    return m.area == nil or n.area == nil or m.area == n.area
end

function M.toggle(n, kind)
    local all = M.list()
    local m, i = M.find(n.x, n.y)
    local again = m ~= nil and m.kind == kind and M.same(m, n)
    if m then table.remove(all, i) end
    M.notes[M.key(n.x, n.y)] = nil
    if not again then
        all[#all + 1] = { x = n.x, y = n.y, area = n.area, name = n.area_name or n.area or "Map", kind = kind }
    end
    M.save()
    return not again
end

function M.remove(i)
    table.remove(M.list(), i)
    M.save()
end

function M.move(from, to)
    local all = M.list()
    table.insert(all, to, table.remove(all, from))
    M.save()
end

function M.clear()
    list = {}
    table.clear(M.notes)
    M.save()
end

function M.counts()
    local c = { run = 0, prefer = 0, skip = 0 }
    for _, m in ipairs(M.list()) do c[m.kind] = (c[m.kind] or 0) + 1 end
    return c
end

function M.finished(m, n)
    return m.kind ~= M.SKIP and M.same(m, n) and (n.state or {}).completed == true
end

function M.resolve(nodes)
    local out = { run = {}, prefer = {}, skip = {}, missing = {} }
    local all = M.list()
    if #all == 0 then return out end
    local at = {}
    for _, n in ipairs(nodes) do at[M.key(n.x, n.y)] = n end
    local changed = false
    for i = #all, 1, -1 do
        local m = all[i]
        local n = at[M.key(m.x, m.y)]
        local why = n and M.finished(m, n) and "is done" or m.kind == M.RUN and (m.tries or 0) >= MAX_TRIES and "was tried " .. MAX_TRIES .. " times" or nil
        if why then
            core.log("Bot: picked map " .. tostring(m.name) .. " " .. why .. ", taking it off the list")
            table.remove(all, i)
            changed = true
        end
    end
    if changed then M.save() end
    for _, m in ipairs(all) do
        local n = at[M.key(m.x, m.y)]
        if n and M.same(m, n) then
            if m.kind == M.RUN then
                out.run[#out.run + 1] = n
            else
                out[m.kind][n.id] = true
            end
        elseif not n and m.kind == M.RUN then
            out.missing[#out.missing + 1] = m
        end
    end
    return out
end

function M.tried(node)
    local m = M.find(node.x, node.y)
    if not m or m.kind ~= M.RUN or not M.same(m, node) then return end
    m.tries = (m.tries or 0) + 1
    M.save()
end

return M
