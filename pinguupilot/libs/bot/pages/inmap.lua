local Bot = require("bot.init")
local Store = require("bot.store")
local King = require("bot.king")
local W = require("bot.widgets")
local Parts = require("bot.parts")
local kit = require("kit")

local P = {}

local STORY = "Story"

P.LOOKS = {
    AlchAndGo = { title = "Quick maps", picture = "waystone", text = "Kills the boss and what is in the way, then leaves." },
    FullClear = { title = "Clear everything", picture = "pack", text = "Explores almost the whole map. Slower, more loot." },
    BossRusher = { title = "Objectives only", picture = "boss", text = "Does just what the map asks for, then leaves." },
    ContentFarmer = { title = "League content", picture = "breach", text = "Runs every Breach, Ritual, Abyss and more." },
    [STORY] = { title = "Story", picture = "book", text = "No maps. Plays the campaign with a new character, Acts 1 to 6." },
}

local function style_tiles(names, opts)
    local current, tiles = Store.cfg().strategy, {}
    for i, name in ipairs(names) do
        local look = P.LOOKS[name]
        tiles[i] = { title = look.title, text = look.text, picture = look.picture, icon = "map", selected = name == current }
    end
    local clicked = Parts.tiles(tiles, opts)
    if clicked and not tiles[clicked].selected then Bot.apply_strategy(names[clicked]) end
end

local function style_card()
    kit.card("How should it play?", function()
        local names = {}
        for _, st in ipairs(Bot.STRATEGIES) do
            if st.name ~= STORY then names[#names + 1] = st.name end
        end
        style_tiles(names, { min = 230 })
        core.imgui.push_id("story_style")
        style_tiles({ STORY }, { min = 1000, height = 52 })
        core.imgui.pop_id()
        kit.text("A click sets the switches below for you. You can still change each of them.", { muted = true })
    end)
end

local function kill_card(cl, story)
    kit.card("What does it kill?", function()
        kit.reveal("boss", not story, function()
            local king = King.active() and King.settings().boss_first == true
            W.toggle(cl, "kill_bosses", "The boss", king and cl.kill_bosses == false and "Your goal still kills it first" or nil)
        end)
        W.toggle(cl, "kill_rares", "Every rare monster it sees")
        W.toggle(cl, "kill_nearby", "Everything close to it")
        kit.reveal("nearby", cl.kill_nearby == true, function()
            W.number(cl, "nearby_distance", "Close means within", { min = 5, max = 150, unit = "cells" })
        end)
        kit.reveal("fight_back", cl.kill_nearby ~= true and not story, function()
            W.toggle(cl, "fight_back", "What attacks it on the way", "Stops and fights when it is hit or surrounded")
        end)
        kit.reveal("extra", not story, function()
            W.toggle(cl, "objectives_only", "Skip extra content", "Breach and Ritual only if the map asks")
        end)
        Parts.more("kill", "Fine tuning", function()
            W.number(cl, "mob_limit", "Monsters at once", { min = 0, max = 500, detail = "Close ones it goes for, 0 = no limit" })
            kit.reveal("wake", not story, function()
                W.number(cl, "wake_radius", "Circle a sleeping boss at", { min = 8, max = 80, unit = "cells" })
            end)
        end)
    end)
end

local function leave_card(cl)
    kit.card("When does it leave?", function()
        W.toggle(cl, "require_completed", "Not before the map is completed")
        W.number(cl, "explore_pct", "Not before exploring", { min = 0, max = 100, unit = "%", detail = "0 = does not matter" })
        W.number(cl, "time_limit", "At the latest after", { min = 0, max = 60, unit = "min", detail = "0 = no limit" })
        W.number(cl, "max_deaths", "After dying", { min = 1, max = 10, unit = "times" })
        W.toggle(cl, "leave_when_full", "When the inventory is full")
        kit.reveal("full", cl.leave_when_full == true, function()
            W.toggle(cl, "town_when_full", "Stash and come back", "Off = leaves the map for good")
        end)
    end)
end

local function limit_text(cl)
    local minutes = tonumber(cl.time_limit) or 0
    if minutes == 0 then return "Not needed, you have no time limit" end
    return "Used when longer than your " .. minutes .. " min"
end

local EXTRA = {
    { goal = "Breach Farmer", title = "Breach", rows = function(cl, dm)
        W.number(dm, "breach_minutes", "Time for a Breach map", { min = 5, max = 60, unit = "min", detail = limit_text(cl) })
    end },
    { goal = "Abyss Farmer", title = "Abyss", rows = function(cl, dm)
        W.number(dm, "abyss_minutes", "Time for an Abyss map", { min = 5, max = 60, unit = "min", detail = limit_text(cl) })
    end },
    { goal = King.NAME, title = King.NAME, rows = function(cl)
        W.number(King.settings(), "minutes", "Time for a map on the path", { min = 5, max = 60, unit = "min", detail = limit_text(cl) })
    end },
    { goal = "Expedition Farmer", title = "Expedition", rows = function(_, dm)
        W.toggle(dm, "exp_use_time_limit", "Limit Expedition areas", "Logbooks and boss areas")
        kit.reveal("exp_time", dm.exp_use_time_limit == true, function()
            W.number(dm, "exp_time_limit", "Leave them after", { min = 1, max = 60, unit = "min" })
        end)
    end },
    { goal = "Manual Map Clearer", title = "I open the maps", rows = function(_, dm)
        W.toggle(dm, "manual_exit", "Leave when the map is done", "Off = waits until you leave yourself")
    end },
}

local function extra_card(cl)
    local dm = Store.module("device")
    local own = nil
    for _, e in ipairs(EXTRA) do
        if e.goal == dm.strategy then own = e end
    end
    kit.card(own and "Extra time for this goal" or "Extra time for some goals", function()
        if own then
            kit.section(own.title)
            own.rows(cl, dm)
        else
            kit.text("Breach, Abyss, Expedition and Head of the King can have their own time. Your goal needs none.", { muted = true })
        end
        Parts.more("extra_time", own and "Other goals" or "Show them", function()
            for _, e in ipairs(EXTRA) do
                if e ~= own then
                    kit.section(e.title)
                    e.rows(cl, dm)
                end
            end
        end)
    end)
end

function P.draw()
    local cl = Store.cfg().clearing
    local story = Bot.story_on() and not kit.running()
    style_card()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kill_card(cl, story)
            if not story then extra_card(cl) end
        elseif story then
            kit.card("The story has its own page", function()
                kit.text("Acts, choices and progress are set there.", { muted = true })
                Parts.link("Story", "Everything about the campaign", "story")
            end)
            kit.card("When the inventory is full", function()
                W.toggle(cl, "town_when_full", "Stash and come back", "Off = goes on with a full inventory")
            end)
        else
            leave_card(cl)
        end
    end)
end

return P
