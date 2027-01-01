local Readied = {}
Readied.__index = Readied

local SPARE_MS = 800
local MISSES = 2
local PLAIN_CASTS = 6

function Readied.new(api)
    return setmetatable({ api = api, hold = nil, misses = 0, plain = 0 }, Readied)
end

function Readied:find(uid)
    for _, item in ipairs(self.api.skills()) do
        if item.uid == uid then return item end
    end
    return nil
end

function Readied:holder_of(item)
    if not item.during or item.during == item.uid or self.misses >= MISSES then return nil end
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
    if self.misses >= MISSES then
        self.plain += 1
        if self.plain < PLAIN_CASTS then return false end
        self.misses, self.plain = MISSES - 1, 0
    end
    self.hold = { uid = item.uid, key = key, on = true, since = self.api.now() }
    return true
end

function Readied:drop(why)
    local h = self.hold
    self.hold = nil
    if not h then return end
    self.api.release(h.key)
    if h.hit or not why then return end
    self.misses += 1
    if self.misses == MISSES then self.api.note(why) end
end

function Readied:follow(h)
    for _, item in ipairs(self.api.skills()) do
        if item.enabled and item.during == h.uid and item.uid ~= h.uid and self.api.current(item) then
            h.hit, self.misses, self.plain = true, 0, 0
            return
        end
    end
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
    if busy then self:follow(h) end
    if self.api.stance() then
        local why = nil
        for _, item in ipairs(self.api.skills()) do
            if item.enabled and item.during == h.uid then
                local used, reason = self.api.use(item, target)
                if used then return true, (item.name or item.id) .. " while holding " .. (holder.name or holder.id) end
                why = (item.name or item.id) .. ": " .. tostring(reason)
            end
        end
        self:drop(why or "no skill to follow")
        return false
    end
    if busy and self.api.current(holder) then
        if not h.on then h.on, h.since = true, self.api.now() end
        if self.api.now() - h.since <= self.api.duration(holder) + SPARE_MS then return true, "Holding " .. (holder.name or holder.id) end
        self:drop("the stance never came")
        return false
    end
    h.on = false
    if busy then return false end
    self:drop("it was interrupted")
    return false
end

return Readied
