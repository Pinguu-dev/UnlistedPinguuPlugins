local Set = {}
local MT = {}
MT.__index = Set

local function new(items)
    local set = setmetatable({ items = {} }, MT)
    if items ~= nil then
        if type(items) == "function" then
            set = items(set) or set
        elseif getmetatable(items) == MT then
            for item in pairs(items.items) do set.items[item] = true end
        else
            for _, item in pairs(items) do
                if item ~= nil then set.items[item] = true end
            end
        end
    end
    return set
end

setmetatable(Set, { __call = function(_, items) return new(items) end })

function Set.IsSet(object)
    return getmetatable(object) == MT
end

function Set:size()
    local n = 0
    for _ in pairs(self.items) do n += 1 end
    return n
end

MT.__len = function(self) return self:size() end
MT.__add = function(a, b) return a:union(b) end
MT.__sub = function(a, b) return a:difference(b) end

function Set:clone()
    local c = new(nil)
    for item in pairs(self.items) do c.items[item] = true end
    return c
end

function Set:add(item)
    if item ~= nil then self.items[item] = true end
    return self
end

function Set:with(item)
    local c = self:clone()
    c:add(item)
    return c
end

function Set:remove(item)
    if item ~= nil then self.items[item] = nil end
    return self
end

function Set:without(item)
    local c = self:clone()
    c:remove(item)
    return c
end

function Set:contains(item)
    if item == nil then return false end
    return self.items[item] ~= nil
end

function Set:empty()
    return next(self.items) == nil
end

function Set:iter()
    return next, self.items, nil
end

function Set:values()
    local out = {}
    for item in pairs(self.items) do out[#out + 1] = item end
    return out
end

function Set:filter(predicate)
    local r = new(nil)
    for item in pairs(self.items) do
        if predicate(item) then r.items[item] = true end
    end
    return r
end

function Set:any(predicate)
    for item in pairs(self.items) do
        if predicate(item) then return true end
    end
    return false
end

function Set:all(predicate)
    for item in pairs(self.items) do
        if not predicate(item) then return false end
    end
    return true
end

function Set:union(other)
    local r = self:clone()
    for item in pairs(other.items) do r.items[item] = true end
    return r
end

function Set:intersect(other)
    local r = new(nil)
    for item in pairs(self.items) do
        if other.items[item] ~= nil then r.items[item] = true end
    end
    return r
end

function Set:difference(other)
    local r = self:clone()
    for item in pairs(other.items) do r.items[item] = nil end
    return r
end

return Set
