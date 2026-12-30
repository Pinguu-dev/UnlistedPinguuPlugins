local Bot = require("bot.init")
local Parts = require("bot.parts")
local Nav = require("nav")
local kit = require("kit")

local P = {}

local JOBS = {
    { id = "well", title = "Healing well", icon = "droplets", text = "Fills your flasks again", long = "Walks to the well in town or in your hideout and fills up what you choose." },
    { id = "hideout", title = "Hideout people", icon = "message-circle", text = "Talks and buys waystones", long = "Clicks through conversations, picks up quests and can buy waystones for gold." },
    { id = "omens", title = "Omens", picture = "omen", icon = "sparkles", text = "Always carries your omens", long = "Keeps the omens you choose in your bag and switched on. New ones come from your stash." },
    { id = "questitems", title = "Skill books", picture = "book", icon = "book-open", text = "Reads books you found", long = "Reads the Atlas books in your bag. Each one gives you passive points." },
    { id = "reforge", title = "Reforging", picture = "waystone", icon = "hammer", text = "Turns 3 spare ones into 1", long = "Takes three spare waystones or tablets of the same kind and makes a new one at the Reforging Bench in your hideout." },
    { id = "guildrestock", title = "Guild stash", picture = "wisdom", icon = "boxes", text = "Refills you from your guild", long = "Takes items out of the guild stash until you have as many as you want." },
    { id = "vaaltemple", title = "Vaal temple (beta)", picture = "vaaltemple", icon = "landmark", text = "Builds and runs the temple", long = "Travels to the temple when you have enough crystals, places the rooms, runs it and comes back." },
}
local BY_ID = {}
for _, job in ipairs(JOBS) do BY_ID[job.id] = job end

local selected = nil

local function details(job)
    Parts.module(Bot.by_id[job.id], job)
end

local function first_used()
    for _, job in ipairs(JOBS) do
        if Bot.enabled(Bot.by_id[job.id]) then return job.id end
    end
    return JOBS[1].id
end

function P.areas()
    local out = {}
    for i, job in ipairs(JOBS) do
        out[i] = { name = job.title, part = job.id, draw = function() details(job) end }
    end
    return out
end

function P.draw()
    local wanted = Nav.part("between")
    if BY_ID[wanted] then selected = wanted end
    selected = selected or first_used()
    local tiles = {}
    for i, job in ipairs(JOBS) do
        tiles[i] = { title = job.title, text = job.text, picture = job.picture, icon = job.icon, selected = job.id == selected, on = Bot.enabled(Bot.by_id[job.id]) }
    end
    kit.columns({ 1, 1 }, function(col)
        if col == 2 then
            details(BY_ID[selected])
            return
        end
        kit.card("What else should happen before the next map?", function()
            local clicked, toggled = Parts.tiles(tiles, { min = 220 })
            if toggled then Parts.set_module(Bot.by_id[JOBS[toggled].id], not tiles[toggled].on) end
            local hit = clicked or toggled
            if hit then selected = JOBS[hit].id end
        end)
        kit.card("Set up on their own pages", function()
            Parts.link("Empty the bag", "Which stash tab your loot goes to", "stash")
            Parts.link("Sell and trade", "Vendor, Merchant's Tab and Currency Exchange", "trade")
        end)
    end)
end

return P
