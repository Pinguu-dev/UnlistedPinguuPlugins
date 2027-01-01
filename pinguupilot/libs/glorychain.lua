local Chain = {}
Chain.__index = Chain

local ROLE = { infernal_cry = "cry", shock_and_awe = "shock", sandblast = "disk" }
local SHOCK_BUFF, DISK_BUFF = "fulgurating_strikes", "sand_vortex"
local CRY_RANGE = 25
local CRY_WAIT_MS = 4000
local CRY_TRIES = 3
local SHOCK_LEFT = 2
local GIVE_UP_MS = 12000
local SETTLE_MS = 400

function Chain.new(env)
    return setmetatable({ env = env, run = nil, tries = 0 }, Chain)
end

function Chain:members()
    local m = {}
    for _, item in ipairs(self.env.skills()) do
        local role = item.enabled and ROLE[item.id]
        if role and not m[role] then
            local inst = self.env.instance(item)
            if inst and inst:getSkillObject() then m[role] = { item = item, inst = inst } end
        end
    end
    if not m.disk or not (m.cry or m.shock) then return nil end
    if m.disk.inst.settings.setupFirst == false then return nil end
    return m
end

function Chain:glory(member)
    local have, need = self.env.glory(member.inst)
    return have >= need, string.format("%s %d/%d", member.item.name or member.item.id, have, need)
end

function Chain:cry_ready(m, tw)
    if not m.cry then return true end
    if not self.env.enemy_within(self.env.cry_range and self.env.cry_range(m.cry.inst) or CRY_RANGE) then return false, "waits for enemies close by" end
    local walk = self.env.walk_left and self.env.walk_left(m.cry.inst) or 0
    if walk > 0 then return false, string.format("walk %d more cells", math.ceil(walk)) end
    return m.cry.inst:baseCanUse(tw)
end

function Chain:left(buff)
    return self.env.buff_left(buff) or 0
end

function Chain:owns(item)
    return self.current ~= nil and ROLE[item.id] ~= nil
end

function Chain:disk_up()
    return self:left(DISK_BUFF) > 0
end

function Chain:wait_reason(m, tw)
    local renew = tonumber(m.disk.inst.settings.renewBelow) or 3
    local left = self:left(DISK_BUFF)
    if self.env.held and self.env.held() then return "Eviscerate is running" end
    if left > renew then return string.format("Sandblast is up for %.0f s", math.min(left, 999)) end
    local disk_full, disk_text = self:glory(m.disk)
    local shock_full, shock_text = true, nil
    if m.shock and self:left(SHOCK_BUFF) < SHOCK_LEFT then shock_full, shock_text = self:glory(m.shock) end
    if not disk_full or not shock_full then
        self.full_at = nil
        return "Glory: " .. (not disk_full and disk_text or shock_text)
    end
    if not self.env.enemy_within(CRY_RANGE * 2) then return "waits for enemies close by" end
    for _, role in ipairs({ "shock", "disk" }) do
        local member = m[role]
        if member and not (role == "shock" and self:left(SHOCK_BUFF) >= SHOCK_LEFT) then
            local ok, why = member.inst:baseCanUse(tw)
            if not ok then return (member.item.name or member.item.id) .. ": " .. tostring(why) end
        end
    end
    self.full_at = self.full_at or self.env.now()
    local ok, why = self:cry_ready(m, tw)
    if not ok and self.env.now() - self.full_at < CRY_WAIT_MS then return m.cry.item.name .. ": " .. tostring(why) end
    self.no_cry = not ok
    return nil
end

function Chain:set_reasons(m, text)
    for _, member in pairs(m) do member.inst.lastReason = text end
end

function Chain:stop(why)
    if self.run and why then self.env.note("Glory chain stopped: " .. why) end
    self.run = nil
end

function Chain:started(id)
    local r = self.run
    if not r or not ROLE[id] then return end
    r.started[ROLE[id]] = self.env.now()
    self.tries = 0
end

function Chain:due(tw)
    if self.run then return true end
    local m = self:members()
    self.current = m
    return m ~= nil and self:wait_reason(m, tw) == nil
end

function Chain:next_role(m)
    local r, now = self.run, self.env.now()
    if m.cry and not r.started.cry and not r.no_cry then return "cry" end
    if m.shock and self:left(SHOCK_BUFF) <= 0 then
        local at = r.started.shock
        if not at then return "shock" end
        if now - at < SETTLE_MS then return nil end
        if self:glory(m.shock) then return "shock" end
        if now - at < SETTLE_MS * 3 then return nil end
    end
    local at = r.started.disk
    if not at then return "disk" end
    if self:left(DISK_BUFF) > r.disk_left + 0.5 then return "done" end
    if now - at < SETTLE_MS then return nil end
    return self:glory(m.disk) and "disk" or "done"
end

function Chain:tick(tw)
    local m = self:members()
    self.current = m
    if not m then
        self:stop("the skills changed")
        return false
    end
    if not self.run then
        local why = self:wait_reason(m, tw)
        self:set_reasons(m, why or "ready")
        if why then return false end
        self.run = { at = self.env.now(), started = {}, disk_left = self:left(DISK_BUFF), no_cry = self.no_cry }
        self.tries, self.full_at = 0, nil
        if self.no_cry and m.cry then self.env.note("Glory chain without Infernal Cry, it cannot be used right now") end
    end
    if self.env.now() - self.run.at > GIVE_UP_MS then
        self:stop("took too long")
        return false
    end
    local role = self:next_role(m)
    if role == "done" then
        self.env.note(string.format("Glory chain done: Sandblast is up for %.0f s", self:left(DISK_BUFF)))
        self.run = nil
        return false
    end
    if role == nil then return true, "Glory chain: waiting for the buff" end
    if role == "cry" and (self.tries >= CRY_TRIES or not self:cry_ready(m, tw)) then
        self.run.no_cry, self.tries = true, 0
        role = self:next_role(m)
        if role == nil or role == "done" then return true, "Glory chain" end
    end
    local member = m[role]
    local name = member.item.name or member.item.id
    self:set_reasons(m, "queued")
    local ok, why = member.inst:baseCanUse(tw)
    if ok and not self.env.may(member.inst) then ok, why = false, "no time before the next hit" end
    member.inst.lastReason = ok and "ready" or tostring(why)
    if not ok then return true, "Glory chain: " .. name .. " waits (" .. tostring(why) .. ")" end
    self.tries += 1
    local second = self.tries % 2 == 0
    if role == "shock" then
        if tw and not second then member.inst:use(tw) else member.inst:useAt(self.env.here()) end
    elseif tw and role == "cry" and second then
        member.inst:use(tw)
    else
        member.inst:useOnSelf()
    end
    return true, "Glory chain: " .. name
end

return Chain
