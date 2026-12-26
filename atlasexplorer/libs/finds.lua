local World = require("world")
local Words = require("words")

local Finds = { count = {}, list = {}, match = {}, fav = {} }

local LEAGUE = { "Breach", "BreachCity", "Expedition", "Delirium", "Ritual", "Abyss", "AbyssOverrun", "AbyssFissure", "Incursion" }
local HEAD = Words.ICON .. "AtlasIconContent"

local function has(i, ...)
    for _, c in ipairs(World.content[i]) do
        for k = 1, select("#", ...) do
            if c == select(k, ...) then return true end
        end
    end
    return false
end

local league = {}
for _, id in ipairs(LEAGUE) do league[id] = true end

Finds.GROUPS = {
    { id = "points", name = "Atlas points", icon = "star", color = { 255, 205, 110, 255 }, test = function(i) return World.points[i] > 0 end },
    { id = "citadel", name = "Citadels", image = Words.ICON .. "AtlasIconCitadelTower.dds", shift = { 0.052, 0.05 }, color = { 255, 120, 96, 255 }, test = function(i) return has(i, "Citadel") end },
    { id = "unique", name = "Unique maps", image = HEAD .. "UniqueMap.dds", color = { 232, 148, 70, 255 }, test = function(i) return has(i, "Unique") end },
    { id = "nexus", name = "Corruption", image = HEAD .. "Corruption.dds", color = { 236, 72, 110, 255 }, test = function(i) return has(i, "Corrupted", "Nexus") and not has(i, "Cleansed") end },
    { id = "boss", name = "Strong bosses", image = HEAD .. "MapBoss.dds", color = { 214, 132, 255, 255 }, test = function(i) return has(i, "PowerfulMapBoss") end },
    { id = "league", name = "Leagues", image = HEAD .. "Breach.dds", color = { 160, 130, 255, 255 }, test = function(i)
        for _, c in ipairs(World.content[i]) do
            if league[c] then return true end
        end
        return false
    end },
    { id = "tower", name = "Towers", icon = "layers", color = { 96, 214, 236, 255 }, test = function(i) return has(i, "Tower") or World.kind[i] == "Tower" end },
    { id = "reward", name = "Player rewards", image = HEAD .. "Hideout.dds", color = { 110, 232, 150, 255 }, test = function(i) return World.reward[i] ~= nil end },
    { id = "fav", name = "Favourites", icon = "heart", color = { 255, 140, 180, 255 }, test = function(i) return Finds.fav[World.tag(i)] == true end },
}
Finds.BY = {}
for _, g in ipairs(Finds.GROUPS) do Finds.BY[g.id] = g end

function Finds.badge(i)
    for _, c in ipairs(World.content[i]) do
        if league[c] and Words.content(c).icon then return Words.content(c).icon end
    end
    return Finds.BY.league.image
end

local hay, hay_version = {}, -1
local counted = -1

function Finds.recount()
    if counted == World.version then return end
    counted = World.version
    for _, g in ipairs(Finds.GROUPS) do
        local n = 0
        for i = 1, World.n do
            if World.status[i] ~= World.DONE and g.test(i) then n += 1 end
        end
        Finds.count[g.id] = n
    end
end

function Finds.touch()
    counted = -1
end

local function text_of(i)
    if hay_version ~= World.version then hay, hay_version = {}, World.version end
    if not hay[i] then
        local t = { World.name[i], World.owner[i] or "", World.reward[i] or "", World.biome[i] or "", World.kind[i] or "", World.STATUS[World.status[i]] }
        for _, c in ipairs(World.content[i]) do t[#t + 1] = Words.content(c).name end
        hay[i] = table.concat(t, "\n"):lower()
    end
    return hay[i]
end

function Finds.search(query, group, sort, dist)
    local words = {}
    for w in query:lower():gmatch("%S+") do words[#words + 1] = w end
    local g, out, match = Finds.BY[group], {}, {}
    if #words > 0 or g then
        for i = 1, World.n do
            local ok = (#words > 0 or World.status[i] ~= World.DONE) and (not g or g.test(i))
            if ok then
                local text = #words > 0 and text_of(i) or ""
                for _, w in ipairs(words) do
                    if not text:find(w, 1, true) then
                        ok = false
                        break
                    end
                end
            end
            if ok then
                out[#out + 1] = i
                match[i] = true
            end
        end
    end
    local value = {}
    if sort == "value" then
        for _, i in ipairs(out) do value[i] = Words.value(i) end
    end
    table.sort(out, function(a, b)
        local da, db = World.status[a] == World.DONE, World.status[b] == World.DONE
        if da ~= db then return db end
        if sort == "value" and value[a] ~= value[b] then return value[a] > value[b] end
        if sort == "name" and World.name[a] ~= World.name[b] then return World.name[a] < World.name[b] end
        local ca, cb = dist[a] or math.huge, dist[b] or math.huge
        if ca ~= cb then return ca < cb end
        return a < b
    end)
    Finds.list, Finds.match = out, match
    return out
end

return Finds
