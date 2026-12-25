local Readied = {}
Readied.__index = Readied

local SPARE_MS = 800

function Readied.new(api)
    return setmetatable({ api = api, hold = nil }, Readied)
end

function Readied:find(uid)
    for _, item in ipairs(self.api.skills()) do
        if item.uid == uid then return item end
    end
    return nil
end

function Readied:holder_of(item)
    if not item.during or item.during == item.uid then return nil end
    local holder = self:find(item.during)
    return holder and holder.enabled and holder or nil
end

function Readied:is_holder(uid)
    for _, item in ipairs(self.api.skills()) do
        if item.enabled and item.during == uid and item.uid ~= uid then return true end
    end
    return false
end

function Readied:started(item, key)
    if not item or not key or not self:is_holder(item.uid) or not self:find(item.uid) then return false end
    self.hold = { uid = item.uid, key = key, on = true, since = self.api.now() }
    return true
end

function Readied:drop()
    local h = self.hold
    self.hold = nil
    if h then self.api.release(h.key) end
end

function Readied:holding()
    return self.hold ~= nil and self.hold.on == true
end

function Readied:tick(target, busy)
    local h = self.hold
    if not h then return false end
    local holder = self:find(h.uid)
    if not holder or not holder.enabled or not target then
        self:drop()
        return false
    end
    if self.api.stance() then
        for _, item in ipairs(self.api.skills()) do
            if item.enabled and item.during == h.uid and self.api.use(item, target) then
                return true, (item.name or item.id) .. " while holding " .. (holder.name or holder.id)
            end
        end
        self:drop()
        return false
    end
    if busy and self.api.current(holder) then
        if not h.on then h.on, h.since = true, self.api.now() end
        if self.api.now() - h.since <= self.api.duration(holder) + SPARE_MS then return true, "Holding " .. (holder.name or holder.id) end
        self:drop()
        return false
    end
    h.on = false
    if busy then return false end
    self:drop()
    return false
end

return Readied
