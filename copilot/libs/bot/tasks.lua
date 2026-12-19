local Tasks = {}

local SWITCH_MARGIN = 1.3
local FAILS_TO_BLACKLIST = 2

Tasks.current = nil
Tasks.proposals = {}
Tasks.done = {}
Tasks.failed = {}
Tasks.blacklist = {}
Tasks.no_way = {}
Tasks.note = nil

function Tasks.reset()
    Tasks.current = nil
    Tasks.proposals = {}
    Tasks.done = {}
    Tasks.failed = {}
    Tasks.blacklist = {}
    Tasks.no_way = {}
    Tasks.note = nil
end

function Tasks.score(base, priority, distance)
    return base * (priority or 1) / (1 + (distance or 0) / 40)
end

function Tasks.is_done(key)
    return Tasks.done[key] == true
end

function Tasks.block(key)
    if key then Tasks.blacklist[key] = true end
end

local function usable(task)
    return task and task.key and not Tasks.done[task.key] and not Tasks.blacklist[task.key] and (task.score or 0) > 0
end

function Tasks.collect(modules, ctx)
    local list = {}
    for _, m in ipairs(modules) do
        if m.propose and ctx.enabled(m) then
            local out = {}
            local ok, err = pcall(m.propose, ctx, out)
            if not ok then
                ctx.log_once("propose " .. m.id, "Bot: " .. m.id .. " failed: " .. tostring(err))
            else
                for _, t in ipairs(out) do
                    t.module = m
                    if usable(t) then list[#list + 1] = t end
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.score > b.score end)
    Tasks.proposals = list
    return list
end

local function find(list, key)
    for _, t in ipairs(list) do
        if t.key == key then return t end
    end
    return nil
end

function Tasks.choose(list)
    local cur = Tasks.current
    local best = list[1]
    if cur then
        local fresh = find(list, cur.key)
        if not fresh then
            Tasks.current = best
            return best
        end
        for k, v in pairs(fresh) do
            if k ~= "state" then cur[k] = v end
        end
        if best and best.key ~= cur.key and (best.interrupt and not cur.interrupt or best.score > cur.score * SWITCH_MARGIN) then
            Tasks.current = best
            return best
        end
        return cur
    end
    Tasks.current = best
    return best
end

function Tasks.finish(task, status, note)
    if not task then return end
    if status == "done" then
        if not task.repeatable then Tasks.done[task.key] = true end
        if task.module and task.module.id == "doors" then
            for key in pairs(Tasks.no_way) do
                Tasks.blacklist[key] = nil
                Tasks.failed[key] = nil
            end
            Tasks.no_way = {}
        end
    elseif status == "fail" then
        if tostring(note):find("no_way", 1, true) then Tasks.no_way[task.key] = true end
        local n = (Tasks.failed[task.key] or 0) + 1
        Tasks.failed[task.key] = n
        local limit = task.max_fails or FAILS_TO_BLACKLIST
        if n >= limit or task.once then Tasks.blacklist[task.key] = true end
        if Tasks.on_fail then pcall(Tasks.on_fail, task, note, n >= limit or task.once) end
    end
    Tasks.note = note and (task.label .. ": " .. note) or nil
    if Tasks.current == task then Tasks.current = nil end
end

function Tasks.run(task, ctx)
    if not task then return nil end
    task.state = task.state or {}
    local ok, status, note = pcall(task.module.run, task, ctx)
    if not ok then
        ctx.log_once("run " .. task.module.id, "Bot: " .. task.module.id .. " error: " .. tostring(status))
        Tasks.finish(task, "fail", "error")
        return "fail"
    end
    if status == "done" or status == "fail" then Tasks.finish(task, status, note) end
    return status, note
end

return Tasks
