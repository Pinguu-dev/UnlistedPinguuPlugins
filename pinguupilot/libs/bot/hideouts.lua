local H = {}

H.AREA = "PlayerAtlasHideout"
H.BEACON = "CorruptedPrecursorDevice"
H.CHEST = "Metadata/Chests/PlayerHideoutRewardChest"

local KEY = "hideout_hunt"
local VISIT_KEEP_S = 1800
local PORTAL_KEEP_S = 3600
local PRICE_KEEP_MS = 300000

local MAX_VISITS = 3
local TRAIL_MAX = 12
local AROUND_RANGE = 4
local AROUND_MAX = 90

local data = nil
local prices = {}
local awaiting = false

H.version = 0
H.around = {}

function H.data()
    if not data then
        local ok, saved = pcall(core.storage.get, KEY)
        data = ok and type(saved) == "table" and saved or {}
        data.cluster = data.cluster or {}
        data.used = data.used or {}
        data.fails = data.fails or {}
        data.skip = nil
    end
    return data
end

local function save()
    H.version += 1
    pcall(core.storage.set, KEY, H.data())
end

function H.home()
    return H.data().home
end

function H.set_home(area_id)
    if H.data().home == area_id then return end
    H.data().home = area_id
    save()
end

local function key_of(n)
    return "p" .. tostring(n.x) .. "_" .. tostring(n.y)
end

local function has_content(n, id)
    for _, c in ipairs(n.content or {}) do
        if c == id then return true end
    end
    return false
end

local function clean(text)
    if type(text) ~= "string" then return nil end
    local s = text:gsub("%z", ""):gsub("^%s+", ""):gsub("%s+$", "")
    return s ~= "" and s or nil
end

function H.owner(n)
    return clean((n.submitted_hideout or {}).owner)
end

function H.reward(n)
    return clean((n.submitted_hideout or {}).reward_text)
end

function H.is_hideout(n)
    return n.area == H.AREA or H.owner(n) ~= nil or has_content(n, "PlayerSubmittedHideout")
end

function H.is_modded(n)
    if H.is_hideout(n) then return false end
    local stats = n.stats or {}
    return has_content(n, "PlayerSubmittedHideoutMod") or (stats.map_player_hideout_mod or 0) > 0 or H.reward(n) ~= nil
end

function H.value(text)
    if not text then return nil end
    local now = core.get_update_time()
    local hit = prices[text]
    if hit and now - hit.at < PRICE_KEEP_MS then return hit.value end
    local amount, name = text:match("^(%d+)x%s+(.+)$")
    local ok, p = pcall(core.economy.get_price, name or text)
    local value = ok and type(p) == "table" and p.exalted and p.exalted * (tonumber(amount) or 1) or nil
    if value then prices[text] = { at = now, value = value } end
    return value
end

function H.skipped(n)
    local d, key = H.data(), key_of(n)
    return d.used[key] ~= nil or (d.fails[key] or 0) >= MAX_VISITS
end

function H.worth(n, mc)
    local value = H.value(H.reward(n))
    if value then return value >= (mc.hideout_min_ex or 0) end
    return mc.hideout_unknown ~= false
end

local function track_run(d, nodes)
    local known, changed = {}, false
    d.run = d.run or {}
    for _, r in ipairs(d.run) do known[key_of(r)] = r end
    for _, n in ipairs(nodes) do
        local r = known[key_of(n)]
        local done = (n.state or {}).completed == true
        if r then
            if (r.done == true) ~= done then
                r.done = done or nil
                changed = true
            end
        elseif not done and H.is_modded(n) then
            d.run[#d.run + 1] = { x = n.x, y = n.y, name = n.area_name or n.area }
            changed = true
        end
    end
    return changed
end

function H.progress()
    local run = H.data().run or {}
    local done = 0
    for _, r in ipairs(run) do
        if r.done then done += 1 end
    end
    return done, #run
end

function H.set_route(kind, path, nodes)
    local d = H.data()
    local goal = path[#path]
    local keys, steps = { kind }, {}
    local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
    for i, n in ipairs(path) do
        steps[i] = { x = n.x, y = n.y, name = n.area_name or n.area }
        keys[#keys + 1] = key_of(n)
        x0, x1, y0, y1 = math.min(x0, n.x), math.max(x1, n.x), math.min(y0, n.y), math.max(y1, n.y)
    end
    local sig = table.concat(keys, ",")
    if d.route and d.route.sig == sig and #H.around > 0 then return end
    local near = {}
    for _, n in ipairs(nodes) do
        if n.x >= x0 - AROUND_RANGE and n.x <= x1 + AROUND_RANGE and n.y >= y0 - AROUND_RANGE and n.y <= y1 + AROUND_RANGE then near[n.id] = n end
    end
    H.around = {}
    for id, n in pairs(near) do
        for _, c in ipairs(n.connections or {}) do
            local m = near[c]
            if m and id < c and #H.around < AROUND_MAX then H.around[#H.around + 1] = { { x = n.x, y = n.y }, { x = m.x, y = m.y } } end
        end
    end
    d.route = { kind = kind, sig = sig, path = steps, reward = H.reward(goal) }
    save()
end

function H.route_index()
    local d = H.data()
    if not d.now or not d.route then return 0 end
    for i, n in ipairs(d.route.path) do
        if n.x == d.now.x and n.y == d.now.y then return i end
    end
    return 0
end

function H.next_stop()
    local d = H.data()
    if not d.route then return nil, 0 end
    local at = H.route_index()
    local n = d.route.path[at + 1]
    if n then return n, #d.route.path - at end
    for _, r in ipairs(d.run or {}) do
        if not r.done and not (d.now and r.x == d.now.x and r.y == d.now.y) then return r, 1 end
    end
    return nil, 0
end

function H.phase(chest, inside)
    local d = H.data()
    if chest then return 4 end
    if inside then return d.visit and d.visit.done and awaiting and 3 or 2 end
    if H.pending_visit() then return 2 end
    if awaiting or d.map then return 3 end
    if #d.cluster > 0 and (d.route or {}).kind ~= "hideout" then return 3 end
    return 1
end

function H.sync(nodes)
    local d = H.data()
    local loaded, cluster, missing, rewards = {}, {}, {}, {}
    for _, c in ipairs(d.cluster) do rewards[key_of(c)] = c.reward end
    for _, n in ipairs(nodes) do
        local key = key_of(n)
        loaded[key] = true
        if not (n.state or {}).completed and H.is_modded(n) then
            local reward = H.reward(n)
            if not reward and rewards[key] then core.log("Bot: the Atlas dropped the reward " .. rewards[key] .. " of the modified map " .. tostring(n.area_name) .. " at " .. key) end
            cluster[#cluster + 1] = { x = n.x, y = n.y, reward = reward }
        end
    end
    for _, c in ipairs(d.cluster) do
        if not loaded[key_of(c)] then
            cluster[#cluster + 1] = c
            missing[#missing + 1] = c
        end
    end
    local function signature(list)
        local keys = {}
        for i, c in ipairs(list) do keys[i] = key_of(c) end
        table.sort(keys)
        return table.concat(keys, ",")
    end
    local changed = track_run(d, nodes) or signature(cluster) ~= signature(d.cluster)
    awaiting = false
    d.cluster = cluster
    if changed then save() end
    return missing
end

function H.entering(node)
    local d = H.data()
    if d.now and (d.now.x ~= node.x or d.now.y ~= node.y) then
        d.trail = d.trail or {}
        d.trail[#d.trail + 1] = d.now
        if #d.trail > TRAIL_MAX then table.remove(d.trail, 1) end
    end
    d.now = { x = node.x, y = node.y, name = node.name }
    if node.player_hideout then
        local open = {}
        for _, r in ipairs(d.run or {}) do
            if not r.done then open[#open + 1] = r end
        end
        d.run = open
        d.visit = { at = os.time(), x = node.x, y = node.y, reward = node.reward }
        d.map = nil
    elseif node.hideout_mod then
        local others = 0
        for _, c in ipairs(d.cluster) do
            if c.x ~= node.x or c.y ~= node.y then others += 1 end
        end
        d.map = { area = node.area, reward = node.reward, last = others == 0 }
    else
        d.map = nil
    end
    save()
end

function H.pending_visit()
    local v = H.data().visit
    return v ~= nil and not v.done and os.time() - v.at < VISIT_KEEP_S
end

function H.finish_visit(used)
    awaiting = used == true
    local d = H.data()
    local v = d.visit
    if not v or v.used then return end
    v.done, v.done_at, v.used = true, os.time(), used == true
    local key = key_of(v)
    if used then d.used[key] = os.time() else d.fails[key] = (d.fails[key] or 0) + 1 end
    save()
end

function H.finished_portal(e, name, last_map_at)
    local v = H.data().visit
    if not v or not v.done or not H.skipped(v) or os.time() - v.done_at > PORTAL_KEEP_S then return false end
    local ok, target = pcall(e.get_target_area, e)
    local okI, id = pcall(function() return ok and target and target:get_id() end)
    if okI and id == H.AREA then return true end
    local low = name:lower()
    if low:find("player hideout", 1, true) then return true end
    return low:find("map portal", 1, true) ~= nil and v.done_at > (last_map_at or 0)
end

function H.current_map(area_id)
    local m = H.data().map
    return m and m.area == area_id and m or nil
end

function H.chest_opened()
    local d = H.data()
    d.map = nil
    d.chests = (d.chests or 0) + 1
    save()
end

return H
