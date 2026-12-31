local R = {}

local level = { at = -math.huge, value = nil }

local function story_on()
    local ok, Bot = pcall(require, "bot.init")
    return ok and type(Bot) == "table" and Bot.story_on ~= nil and Bot.story_on() == true
end

function R.level()
    local now = core.get_update_time()
    if now - level.at > 1000 then
        level.at = now
        local me = core.object_manager.get_local_player()
        level.value = me and me:get_level() or nil
    end
    return level.value
end

function R.fits(rot, lv)
    return rot.level_from ~= nil and lv ~= nil and lv >= rot.level_from and lv <= (rot.level_to or 100)
end

local owned = { at = -math.huge, ids = {} }

local function has_main(rot)
    local main = nil
    for _, s in ipairs(rot.skills) do
        if #(s.conditions or {}) == 0 then main = s.id end
    end
    if not main then return true end
    local now = core.get_update_time()
    if now - owned.at > 2000 then
        owned.at = now
        local ok, list = pcall(function() return require("snapshot").skills() end)
        if ok and type(list) == "table" and #list > 0 then
            owned.ids = {}
            for _, row in ipairs(list) do
                if row.id then owned.ids[row.id] = true end
            end
        end
    end
    return next(owned.ids) == nil or owned.ids[main] == true
end

local function until_ready(rotations, rot, lv)
    if not rot or not rot.guide or has_main(rot) then return rot end
    local best = nil
    for _, r in ipairs(rotations) do
        if r.guide and r.level_from and r.level_from < rot.level_from and r.level_from <= lv and has_main(r) and (not best or r.level_from > best.level_from) then best = r end
    end
    return best or rot
end

function R.pick(rotations, row, matches)
    local any = false
    for _, r in ipairs(rotations) do
        if r.level_from then any = true end
    end
    if not any or not story_on() then return nil end
    local lv, base = R.level(), nil
    for _, r in ipairs(rotations) do
        if R.fits(r, lv) then
            if matches and matches(r, row) then return r end
            if (r.auto or 0) == 0 then base = base or r end
        end
    end
    return until_ready(rotations, base, lv)
end

function R.ensure(config, guide, new_uid, again)
    local made = 0
    for _, stage in ipairs(guide.stages) do
        local tag = (guide.rotations or guide.name) .. ":" .. stage.from
        local there = false
        for _, r in ipairs(config.rotations) do
            if r.guide == tag then there = true end
        end
        config.guide_done = config.guide_done or {}
        if not there and (again or not config.guide_done[tag]) and #(stage.rotation or {}) > 0 then
            config.guide_done[tag] = true
            local rot = { uid = new_uid(), name = "Leveling " .. stage.from .. " - " .. stage.to, auto = 0, skills = {}, level_from = stage.from, level_to = stage.to, guide = tag }
            local by = {}
            for _, s in ipairs(stage.rotation) do
                local conditions = {}
                for i, c in ipairs(s.conditions or {}) do conditions[i] = table.clone(c) end
                local item = { uid = new_uid(), id = s.id, name = s.name, set = s.set, enabled = true, target = 1, key = 1, count = 1, settings = {}, conditions = conditions }
                by[s.id] = item.uid
                item.during = s.during and by[s.during] or nil
                rot.skills[#rot.skills + 1] = item
            end
            config.rotations[#config.rotations + 1] = rot
            made += 1
        end
    end
    return made
end

return R
