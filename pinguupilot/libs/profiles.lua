local Store = require("bot.store")

local P = { MAX = 20 }

local KEY = "profile_sets"
local OLD_KEY = "character_rotations"
local PILOT_KEYS = { "rotations", "combos", "active_rotation", "mapbot_rotation", "mapbot_boss_rotation", "travel_rotation" }
local CAPTURE_MS = 5000
local TRASH_MAX = 5

local copy = Store.copy
local data, host = nil, nil
local dirty, capture_at = false, -math.huge

local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do
        if not same(v, b[k]) then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end

local function save()
    dirty = false
    if core.storage.set(KEY, data) == false then core.log_warning("Profiles: could not be saved") end
end

local function live()
    local pilot, values = {}, {}
    for _, k in ipairs(PILOT_KEYS) do pilot[k] = copy(host.config[k]) end
    for k, el in pairs(host.elements) do values[k] = el:get() end
    return { pilot = pilot, values = values }
end

local function capture()
    local name, now_set = Store.profile_name(), live()
    if same(data.sets[name], now_set) then return end
    data.sets[name] = now_set
    dirty = true
end

local function highest_uid(v)
    local top = 0
    if type(v) ~= "table" then return top end
    if type(v.uid) == "number" then top = v.uid end
    for _, x in pairs(v) do top = math.max(top, highest_uid(x)) end
    return top
end

local function apply(set)
    for _, k in ipairs(PILOT_KEYS) do host.config[k] = copy(set.pilot[k]) end
    host.config.next_uid = math.max(host.config.next_uid or 1, highest_uid(set.pilot) + 1)
    for k, el in pairs(host.elements) do
        local v = set.values[k]
        if v == nil then v = el:default() end
        if v ~= nil and v ~= el:get() then el:set(v) end
    end
end

local function has(name)
    return Store.profile(name) ~= nil
end

local function free_name(base)
    if not has(base) then return base end
    local n = 2
    while has(base .. " " .. n) do n += 1 end
    return base .. " " .. n
end

local function clean(name)
    return (tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function check_new(name)
    if name == "" then return "Type a name first" end
    if has(name) then return "There already is a profile called " .. name end
    if #Store.profile_names() >= P.MAX then return "No more than " .. P.MAX .. " profiles" end
    return nil
end

function P.names() return Store.profile_names() end
function P.current() return Store.profile_name() end
function P.settings() return data end
function P.touch() dirty = true end
function P.free_name(base) return free_name(base) end

function P.select(name, why)
    if name == Store.profile_name() or not has(name) then return false end
    capture()
    data.sets[name] = data.sets[name] or live()
    Store.select(name)
    apply(data.sets[name])
    save()
    Store.flush()
    host.changed()
    core.log("Profiles: now using " .. name .. (why and " (" .. why .. ")" or ""))
    return true
end

function P.duplicate(from, name, stay)
    name = clean(name)
    local why = check_new(name) or not has(from) and "That profile is gone"
    if why then return false, why end
    capture()
    Store.copy_to(from, name)
    data.sets[name] = copy(data.sets[from] or live())
    save()
    Store.flush()
    if not stay then P.select(name) end
    return true
end

function P.fresh(name)
    name = clean(name)
    local why = check_new(name)
    if why then return false, why end
    local uid, values = host.config.next_uid or 1, {}
    host.config.next_uid = uid + 1
    for k, el in pairs(host.elements) do values[k] = el:default() end
    host.migrate(Store.fresh(name))
    data.sets[name] = { pilot = { rotations = { { uid = uid, name = "Default", skills = {}, auto = 0 } }, combos = {}, active_rotation = uid }, values = values }
    P.select(name)
    return true
end

function P.rename(from, name)
    name = clean(name)
    if name == from then return true end
    if name == "" then return false, "Type a name first" end
    if has(name) then return false, "There already is a profile called " .. name end
    if not Store.rename(from, name) then return false, "That profile is gone" end
    data.sets[name], data.sets[from] = data.sets[from], nil
    for who, p in pairs(data.characters) do
        if p == from then data.characters[who] = name end
    end
    save()
    Store.flush()
    return true
end

function P.delete(name)
    local names = Store.profile_names()
    if #names < 2 or not has(name) then return false, "The last profile stays" end
    if name == Store.profile_name() then P.select(names[1] == name and names[2] or names[1]) end
    local who = {}
    for c, p in pairs(data.characters) do
        if p == name then who[#who + 1] = c end
    end
    for _, c in ipairs(who) do data.characters[c] = nil end
    table.insert(data.trash, 1, { name = name, at = os.time(), bot = Store.remove(name), set = data.sets[name], characters = who })
    while #data.trash > TRASH_MAX do table.remove(data.trash) end
    data.sets[name] = nil
    save()
    Store.flush()
    return true
end

function P.restore(index)
    local t = data.trash[index]
    if not t then return false, "It is gone" end
    if #Store.profile_names() >= P.MAX then return false, "No more than " .. P.MAX .. " profiles" end
    local name = free_name(t.name)
    Store.put(name, t.bot)
    data.sets[name] = t.set
    for _, c in ipairs(t.characters or {}) do data.characters[c] = data.characters[c] or name end
    table.remove(data.trash, index)
    save()
    Store.flush()
    return true, name
end

function P.link(who, name)
    data.characters[who] = name
    save()
    if name and who == P.character and data.auto then P.select(name, who) end
end

function P.on_character(who)
    if type(who) ~= "string" or who == "" then return end
    P.character = who
    if data.last_character == who then return end
    data.last_character = who
    dirty = true
    if not data.auto then return end
    local mine = data.characters[who]
    if mine and has(mine) then
        P.select(mine, who)
        return
    end
    data.characters[who] = nil
    local current, taken = Store.profile_name(), false
    for _, p in pairs(data.characters) do taken = taken or p == current end
    if not taken then
        data.characters[who] = current
    elseif data.own_new then
        local name = free_name(who)
        if P.duplicate(current, name) then
            data.characters[who] = name
            core.log("Profiles: " .. who .. " gets its own copy of " .. current)
        end
    end
    save()
end

function P.tick(now)
    if now - capture_at >= CAPTURE_MS then
        capture_at = now
        capture()
    end
    if dirty then save() end
end

function P.flush()
    capture()
    if dirty then save() end
end

function P.attach(h)
    host = h
    local saved = core.storage.get(KEY)
    if type(saved) == "table" and type(saved.sets) == "table" then
        data = saved
        data.characters, data.trash = data.characters or {}, data.trash or {}
        return
    end
    data = { version = 1, sets = {}, characters = {}, trash = {}, auto = true, own_new = true, last_character = h.config.character }
    capture()
    if h.config.character then data.characters[h.config.character] = Store.profile_name() end
    local old = core.storage.get(OLD_KEY)
    for who, rot in pairs(type(old) == "table" and old or {}) do
        if who ~= h.config.character and type(rot) == "table" and type(rot.rotations) == "table" and rot.rotations[1] then
            local name = free_name(who)
            if P.duplicate(Store.profile_name(), name, true) then
                data.sets[name].pilot = { rotations = copy(rot.rotations), combos = copy(rot.combos or {}), active_rotation = rot.active_rotation }
                data.characters[who] = name
            end
        end
    end
    save()
    core.log("Profiles: your settings are now in the profile " .. Store.profile_name())
end

return P
