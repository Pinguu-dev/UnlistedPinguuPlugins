local Bot = require("bot.init")
local Store = require("bot.store")
local Parts = require("bot.parts")

local C = {}

local kit = require("kit")

local LOOKS = {
    abyss = { picture = "abyss", text = "Pits, troves and depths", long = "Closes the Abyss pits, opens the troves and can go down into the Abyssal Depths and to the Abyss bosses." },
    breach = { picture = "breach", text = "Opens and clears breaches", long = "Opens breaches and kills what comes out, from the middle to the edge. Then it opens the chests. Also does Hive Fortresses." },
    delirium = { picture = "delirium", text = "Mirror and fog", long = "Walks through the mirror and wakes the monsters in the fog. Can use the Grand Mirror on the Atlas." },
    essence = { picture = "essence", text = "Frees trapped monsters" },
    exiles = { picture = "exiles", text = "Exiles and spirits" },
    expedition = { title = "Expedition", picture = "expedition", text = "Explosives and runes", long = "Runs whole Expeditions: finds the markers, prepares the rune remnants, plans and places the explosives, kills what comes out and takes the rewards. Also runs logbooks." },
    monoliths = { title = "Stone Circles", picture = "monoliths", text = "Activates Runed Monoliths" },
    playerhideout = { picture = "playerhideout", text = "Beacon and reward", long = "Uses the beacon in a Player Hideout, runs the maps it changes and opens the reward chest in the last one." },
    remnants = { title = "Remnants", picture = "experience", icon = "droplet", text = "Life, mana and infusions" },
    ritual = { picture = "ritual", text = "Altars and favours", long = "Does every altar and then spends the tribute: first what you want most, then what your loot rules like." },
    shrines = { picture = "shrines", text = "Takes the buffs" },
    strongbox = { picture = "strongbox", text = "Rolls and opens them", long = "Opens strongboxes and kills the guards. Can improve them with currency first and skips dangerous ones." },
    vaal = { title = "Vaal Beacons", picture = "vaal", text = "Beacons and chests", long = "Kills everything at the Vaal Beacons in a map and opens the Vaal chests." },
    wildwood = { picture = "wildwood", text = "Wisps and Omen Altars", long = "Goes into the Wildwood, collects the best wisps, opens Omen Altars and leaves again." },
    breakables = { icon = "hammer", text = "Barrels, urns, crates" },
    checkpoints = { icon = "map-pin", text = "Activates them" },
    chests = { picture = "chest", text = "Opens normal chests" },
    doors = { icon = "key", text = "Doors, levers and gates" },
    revive = { icon = "heart-pulse", text = "Helps dead party members" },
    specials = { title = "Boss mechanics", icon = "puzzle", text = "Levers and switches", long = "Pulls the levers and switches some bosses need, and knows the special steps of Citadels, towers and Simulacrum." },
    transitions = { title = "Stairs", icon = "move", text = "Learns where they lead", long = "Takes stairs and crossings once, so the bot knows where they lead. Later it only uses them when they are on its way." },
    waypoints = { icon = "compass", text = "In the campaign" },
    hideout = { title = "Hideout NPCs", icon = "message-circle", text = "Quests, buys waystones" },
    omens = { picture = "omen", text = "Keeps them switched on" },
    questitems = { title = "Skill books", picture = "book", text = "Reads Atlas books" },
    vaaltemple = { title = "Temple Builder", picture = "vaaltemple", text = "Vaal temple (beta)" },
    well = { title = "Well", icon = "droplets", text = "Refills your flasks" },
}
local GROUPS = {
    { name = "League content", ids = { "abyss", "breach", "delirium", "essence", "exiles", "expedition", "playerhideout", "remnants", "ritual", "shrines", "monoliths", "strongbox", "vaal", "wildwood" } },
    { name = "In every map", ids = { "specials", "breakables", "chests", "checkpoints", "doors", "revive", "transitions", "waypoints" } },
    { name = "Between maps", ids = { "hideout", "omens", "questitems", "vaaltemple", "well" } },
}
local ELSEWHERE = { flasks = true, loot = true, clear = true, device = true, stash = true, vendor = true, exchange = true, merchant = true, guildrestock = true, reforge = true }

C.LOOKS = LOOKS

local selected = "breach"
local groups = nil

local function build_groups()
    local known, other = {}, {}
    groups = {}
    for _, g in ipairs(GROUPS) do
        local list = {}
        for _, id in ipairs(g.ids) do
            known[id] = true
            if Bot.by_id[id] then list[#list + 1] = Bot.by_id[id] end
        end
        groups[#groups + 1] = { name = g.name, list = list }
    end
    for _, m in ipairs(Bot.modules) do
        if not known[m.id] and not ELSEWHERE[m.id] then other[#other + 1] = m end
    end
    if #other > 0 then groups[#groups + 1] = { name = "Other", list = other } end
end

local function draw_group(g)
    local tiles, on_count = {}, 0
    for i, m in ipairs(g.list) do
        local look, on = LOOKS[m.id] or {}, Bot.enabled(m)
        if on then on_count += 1 end
        tiles[i] = { title = look.title or m.name, text = look.text, picture = look.picture, icon = look.icon or m.icon, on = on, selected = m.id == selected }
    end
    kit.card(g.name .. "  (" .. on_count .. " of " .. #g.list .. " on)", function()
        local clicked, toggled = Parts.tiles(tiles, { min = 220, height = 54 })
        if clicked then selected = g.list[clicked].id end
        if toggled then
            Parts.set_module(g.list[toggled], not tiles[toggled].on)
            selected = g.list[toggled].id
        end
    end)
end

function C.areas()
    if not groups then build_groups() end
    local out = {}
    for _, g in ipairs(groups) do
        for _, m in ipairs(g.list) do
            local look = LOOKS[m.id] or {}
            out[#out + 1] = { name = look.title or m.name, draw = function() Parts.module(m, look) end, open = function() selected = m.id end }
        end
    end
    return out
end

function C.draw()
    if not groups then build_groups() end
    if Store.cfg().clearing.objectives_only then
        kit.callout("info", "Extra content is skipped right now: league content only runs when the map asks for it, whatever is on here. You change that on Home with \"Skip extra content\".")
    end
    kit.columns({ 5, 3 }, function(col)
        if col == 1 then
            for _, g in ipairs(groups) do draw_group(g) end
            return
        end
        local m = Bot.by_id[selected]
        if m then Parts.module(m, LOOKS[selected] or {}) end
    end)
end

return C
