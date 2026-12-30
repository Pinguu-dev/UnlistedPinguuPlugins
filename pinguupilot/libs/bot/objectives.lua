local O = {}

local REFRESH_MS = 1000

local MODULE_OF = {
    Checkpoints = "checkpoints",
    Breach = "breach",
    Breach2 = "breach",
    Expedition = "expedition",
    Expedition2 = "expedition",
    Delirium = "delirium",
    Ritual = "ritual",
    Abyss = "abyss",
    AbyssDepths = "abyss",
    Shrines = "shrines",
    Strongboxes = "strongbox",
    Essences = "essence",
    RogueExiles = "exiles",
    StoneCircles = "monoliths",
    Incursion = "vaal",
    Conquerors = "chests",
}

local FARMED = {
    ["Ritual Farmer"] = "ritual",
    [require("bot.king").NAME] = "ritual",
    ["Breach Farmer"] = "breach",
    ["Abyss Farmer"] = "abyss",
    ["Deliriousness Farmer"] = "delirium",
    ["Expedition Farmer"] = "expedition",
}

local SIDE = { breakables = true, remnants = true, wildwood = true }
for _, id in pairs(MODULE_OF) do SIDE[id] = true end

function O.update(ctx, map, atlas_strategy)
    if ctx.cfg.clearing.objectives_only ~= true or map.sub or not tostring(ctx.area:get_id() or ""):find("^Map") then
        map.only = nil
        return
    end
    if map.only_at and ctx.now - map.only_at < REFRESH_MS then return end
    map.only_at = ctx.now
    local ok, list = pcall(core.league.get_objectives, { which = "required" })
    if not ok or type(list) ~= "table" then return end
    local only = map.only or {}
    map.only = only
    if FARMED[atlas_strategy] then only[FARMED[atlas_strategy]] = true end
    for _, x in ipairs(list) do
        local id = MODULE_OF[x.id]
        if id and not only[id] and not x.completed then
            only[id] = true
            ctx.event("map objective: " .. tostring(x.id))
        end
    end
end

function O.allows(map, id, enabled)
    if not map or not map.only or not SIDE[id] then return enabled end
    return map.only[id] == true
end

return O
