local Match = require("match")
local Pob = require("pob")

local Needs = { RES = { "fire", "cold", "lightning", "chaos" }, ATTR = { "str", "dex", "int" } }
Needs.ALL = { "fire", "cold", "lightning", "chaos", "str", "dex", "int" }

local STAT = { fire = "FireResist", cold = "ColdResist", lightning = "LightningResist", chaos = "ChaosResist", str = "Str", dex = "Dex", int = "Int" }
local WORD = { str = "strength", dex = "dexterity", int = "intelligence" }
local CAP = 75
local PENALTY = -60

function Needs.gains(row)
    local g = { fire = 0, cold = 0, lightning = 0, chaos = 0, str = 0, dex = 0, int = 0 }
    for _, m in ipairs(row.mods or {}) do
        if not m.enchant then
            for _, line in ipairs(type(m.text) == "table" and m.text or {}) do
                local key = Match.skeleton(line)
                local v = tonumber(line:match("[%+%-]?%d+%.?%d*"))
                if v and key:find("^#%% to .*resistances?$") and not key:find("maximum", 1, true) then
                    local all = key:find("all elemental", 1, true)
                    for _, e in ipairs(Needs.RES) do
                        if key:find(e, 1, true) or all and e ~= "chaos" then g[e] += v end
                    end
                elseif v and key:find("^# to [%a ]+$") then
                    local all = key:find("all attributes", 1, true)
                    for _, a in ipairs(Needs.ATTR) do
                        if all or key:find(WORD[a], 1, true) then g[a] += v end
                    end
                end
            end
        end
    end
    return g
end

function Needs.requirement(row)
    if row.need then return row.need end
    local b = row.name and Pob.base(row.name)
    return { str = b and tonumber(b.str) or 0, dex = b and tonumber(b.dex) or 0, int = b and tonumber(b.int) or 0 }
end

function Needs.goal(build)
    local start, goal, known = {}, {}, true
    for _, e in ipairs(Needs.RES) do
        local shown, over = build.stats[STAT[e]], build.stats[STAT[e] .. "OverCap"] or 0
        if not shown then
            known = false
            shown = e == "chaos" and 0 or PENALTY
            for _, s in ipairs(build.slots) do shown += s.gain[e] end
        end
        start[e] = shown + over
        goal[e] = e == "chaos" and math.clamp(start[e], 0, CAP) or over > 0 and shown or math.max(CAP, shown)
        if e == "chaos" and over > 0 then goal[e] = shown end
    end
    for _, a in ipairs(Needs.ATTR) do start[a] = build.stats[STAT[a]] or 1e6 end
    return { start = start, goal = goal, known = known }
end

return Needs
