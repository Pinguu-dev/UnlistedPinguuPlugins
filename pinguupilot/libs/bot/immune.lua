local Immune = {}

local KNOWN = { "Metadata/Monsters/VaalConstructs/Ball/VaalBowlingBallSpawned" }
local NEEDED = 2
local SUSPECT_S = 4
local UNHURT = 99.9

local kinds, strikes, hurt = {}, {}, {}
local by_id = {}

for _, path in ipairs(KNOWN) do kinds[path] = true end

function Immune.kind(e)
    local path = e and e:get_path()
    return path and (tostring(path):gsub("@%d+$", "")) or nil
end

function Immune.on_area()
    by_id = {}
end

function Immune.was_hurt(path)
    if not path or hurt[path] then return end
    hurt[path] = true
    strikes[path] = nil
    if kinds[path] then
        kinds[path] = nil
        core.log("Bot: " .. path .. " can be damaged after all, fighting it again")
    end
end

function Immune.unhurt(path)
    if not path or hurt[path] or kinds[path] then return end
    strikes[path] = (strikes[path] or 0) + 1
    if strikes[path] >= NEEDED then
        kinds[path] = true
        core.log("Bot: " .. path .. " never takes damage, skipping all of them")
    end
end

function Immune.wait(path, seconds)
    return path and strikes[path] and math.min(seconds, SUSPECT_S) or seconds
end

function Immune.has(id)
    if not id or next(kinds) == nil then return false end
    local path = by_id[id]
    if not path then
        path = Immune.kind(core.object_manager.get_entity(id))
        by_id[id] = path
    end
    return path ~= nil and kinds[path] == true
end

function Immune.skip(row)
    if not Immune.has(row.id) then return false end
    if row.health_percent and row.health_percent > 0 and row.health_percent < UNHURT then
        Immune.was_hurt(by_id[row.id])
        return false
    end
    return true
end

return Immune
