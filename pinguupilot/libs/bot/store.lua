local Store = { changes = 0 }

local KEY = "bot"
local VERSION = 1

local defaults = {}
local data = nil
local dirty = false

local function copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = copy(x) end
    return out
end

local function fill(target, base)
    for k, v in pairs(base) do
        if target[k] == nil then
            target[k] = copy(v)
        elseif type(v) == "table" and type(target[k]) == "table" and #v == 0 then
            fill(target[k], v)
        end
    end
    return target
end

Store.copy = copy

function Store.register(path, values)
    local node = defaults
    for part in string.gmatch(path, "[^%.]+") do
        node[part] = node[part] or {}
        node = node[part]
    end
    fill(node, values)
    if data then
        for _, p in pairs(data.profiles) do fill(p, defaults) end
    end
end

function Store.load()
    local saved = core.storage.get(KEY)
    if type(saved) ~= "table" or saved.version ~= VERSION or type(saved.profiles) ~= "table" then
        saved = { version = VERSION, profile = "Default", profiles = {} }
    end
    data = saved
    if not data.profiles[data.profile] then
        data.profile = next(data.profiles) or "Default"
        data.profiles[data.profile] = data.profiles[data.profile] or {}
    end
    for _, p in pairs(data.profiles) do fill(p, defaults) end
end

function Store.cfg()
    if not data then Store.load() end
    return data.profiles[data.profile]
end

function Store.module(id)
    local c = Store.cfg()
    c.modules = c.modules or {}
    c.modules[id] = c.modules[id] or {}
    return c.modules[id]
end

function Store.touch()
    dirty = true
    Store.changes += 1
end

function Store.flush()
    if dirty and data then
        dirty = false
        core.storage.set(KEY, data)
    end
end

function Store.profile_name()
    if not data then Store.load() end
    return data.profile
end

function Store.profile_names()
    if not data then Store.load() end
    local names = {}
    for name in pairs(data.profiles) do names[#names + 1] = name end
    table.sort(names)
    return names
end

function Store.select(name)
    if data.profiles[name] then
        data.profile = name
        dirty = true
    end
end

function Store.profile(name)
    if not data then Store.load() end
    return data.profiles[name]
end

function Store.put(name, values)
    data.profiles[name] = fill(values, defaults)
    dirty = true
    return data.profiles[name]
end

function Store.copy_to(from, name)
    return Store.put(name, copy(data.profiles[from]))
end

function Store.fresh(name)
    return Store.put(name, {})
end

function Store.rename(from, name)
    if not data.profiles[from] or data.profiles[name] then return false end
    data.profiles[name], data.profiles[from] = data.profiles[from], nil
    if data.profile == from then data.profile = name end
    dirty = true
    return true
end

function Store.remove(name)
    if data.profile == name then return nil end
    local gone = data.profiles[name]
    data.profiles[name] = nil
    dirty = true
    return gone
end

function Store.reset(path)
    local src, dst = defaults, Store.cfg()
    local parts = {}
    for part in string.gmatch(path, "[^%.]+") do parts[#parts + 1] = part end
    for i = 1, #parts - 1 do
        src = src[parts[i]]
        dst = dst[parts[i]]
        if not src or not dst then return end
    end
    local last = parts[#parts]
    if src[last] ~= nil then
        dst[last] = copy(src[last])
        dirty = true
    end
end

return Store
