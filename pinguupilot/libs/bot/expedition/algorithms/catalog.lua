local beamdp = require("bot.expedition.algorithms.beamdp")
local orienteering = require("bot.expedition.algorithms.orienteering")
local beamplus = require("bot.expedition.algorithms.beamplus")
local anchorlns = require("bot.expedition.algorithms.anchorlns")

local K = {}

K.DEFAULT = "anchor-lns"

local REGISTRY = {
    {
        id = "greedy-grid", displayName = "Greedy Grid", fullPlan = false,
        description = "Very fast; all algorithms perform similarly on simple remnants.",
    },
    {
        id = "beam-dp", displayName = "Beam Search", fullPlan = true, solver = beamdp,
        description = "Solid logbook plans with moderate compute cost.",
    },
    {
        id = "orienteering", displayName = "Orienteering", fullPlan = true, solver = orienteering,
        description = "Orienteering with dense-bucket scaling and beam backfill; stronger on clustered logbook layouts.",
    },
    {
        id = "beam-plus", displayName = "Beam Plus", fullPlan = true, solver = beamplus,
        description = "Beam diversity with a deterministic work cap; recovers geographic spread within a bounded planning time.",
    },
    {
        id = "anchor-lns", displayName = "Anchor LNS", fullPlan = true, solver = anchorlns,
        description = "Best logbook quality; bounded-portfolio ALNS with route and dense wins.",
    },
}

local by_id = {}
for _, e in ipairs(REGISTRY) do by_id[e.id] = e end

function K.ids()
    local list = {}
    for i, e in ipairs(REGISTRY) do list[i] = e.id end
    return list
end

function K.names()
    local list = {}
    for i, e in ipairs(REGISTRY) do list[i] = e.displayName end
    return list
end

function K.info(id)
    return by_id[id]
end

function K.name(id)
    local e = by_id[id]
    return e and e.displayName or id
end

function K.resolve(id)
    if by_id[id] then return id end
    return K.DEFAULT
end

function K.is_full(id)
    local e = by_id[id]
    return e ~= nil and e.fullPlan
end

function K.solver(id)
    local e = by_id[id]
    return e and e.solver or nil
end

return K
