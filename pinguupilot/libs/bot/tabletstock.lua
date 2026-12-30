local Items = require("bot.items")
local Ways = require("bot.waystones")

local S = { note = nil }

local KEY = "bot_unique_tablets"
local LOAD_MS, ASK_MS, AT_ONCE = 5000, 1000, 4

local list, by_name = nil, {}
local job = nil

local function index()
    table.sort(list, function(a, b) return a.name < b.name end)
    table.clear(by_name)
    for _, u in ipairs(list) do by_name[u.name:lower()] = u end
end

function S.list()
    if not list then
        local saved = core.storage.get(KEY)
        list = type(saved) == "table" and saved or {}
        index()
    end
    return list
end

function S.find(name)
    S.list()
    return by_name[tostring(name):lower()]
end

function S.loading()
    return job ~= nil
end

local function add(found, row, tab)
    if tostring(row.class or "") ~= Ways.TABLET_CLASS or row.rarity ~= "unique" or not row.unique_name then return end
    local key = row.unique_name:lower()
    local u = found[key]
    if not u then
        u = { name = row.unique_name, base = Items.base_name(row) or row.name, art = Items.icon(row), text = Items.mods_text(row), count = 0, tabs = {} }
        found[key] = u
    end
    u.count += 1
    if tab and not table.find(u.tabs, tab) then u.tabs[#u.tabs + 1] = tab end
end

function S.load(now)
    if job then return end
    S.note = nil
    local states, why = core.stash.get_tab_state()
    if type(states) ~= "table" or #states == 0 then
        S.note = "The stash is not known yet. Open your stash once, then load it again."
        core.log("Tablets: no stash tabs: " .. tostring(why))
        return
    end
    local names, open = {}, {}
    for _, t in ipairs(states) do names[t.record] = t.name end
    for _, t in ipairs(states) do
        if t.loaded or (t.count or 0) > 0 or not t.received then
            open[#open + 1] = { record = t.record, name = t.parent and names[t.parent] or t.name }
        end
    end
    job = { open = open, total = #open, found = {}, failed = 0 }
    for _, row in ipairs(core.inventory.get_items("main", { details = true }) or {}) do add(job.found, row) end
end

local function read(t)
    local rows = core.stash.get_item_rows({ record = t.record })
    for _, r in ipairs(rows or {}) do
        if tostring(r.class or "") == Ways.TABLET_CLASS then
            for _, row in ipairs(core.stash.get_items({ record = t.record }, { details = true }) or {}) do add(job.found, row, t.name) end
            return
        end
    end
end

local function finish()
    if job.failed > 0 and job.failed == job.total then
        S.note = "The stash did not load. Open your stash and try again."
        job = nil
        return
    end
    list = {}
    for _, u in pairs(job.found) do list[#list + 1] = u end
    index()
    core.storage.set(KEY, list)
    if job.failed > 0 then S.note = job.failed .. " of " .. job.total .. " tabs did not load. Open your stash and load it again if one is missing." end
    core.log("Tablets: " .. #list .. " unique tablets in " .. job.total - job.failed .. " stash tabs")
    job = nil
end

function S.step(now)
    if not job then return end
    local i, read_one = 1, false
    while i <= math.min(AT_ONCE, #job.open) do
        local t = job.open[i]
        local state = core.stash.get_tab_state({ record = t.record })
        if state and state.loaded then
            if read_one then return end
            read_one = true
            read(t)
            table.remove(job.open, i)
        else
            t.since = t.since or now
            if now - t.since > LOAD_MS or t.refused then
                job.failed += 1
                table.remove(job.open, i)
            else
                if not t.asked or now - t.asked >= ASK_MS then
                    t.asked = now
                    local r, why = core.stash.load_tab({ record = t.record })
                    if not r and why ~= "pending" and why ~= "already_loaded" then
                        t.refused = true
                        if why == "not_loadable" then job.failed, job.total = job.failed - 1, job.total - 1 end
                    end
                end
                i += 1
            end
        end
    end
    if #job.open == 0 then finish() end
end

function S.progress()
    return job and "Reading stash tab " .. math.min(job.total - #job.open + 1, job.total) .. " of " .. job.total or nil
end

return S
