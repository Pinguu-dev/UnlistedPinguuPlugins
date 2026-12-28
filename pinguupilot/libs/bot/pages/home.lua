local Bot = require("bot.init")
local Store = require("bot.store")
local Favours = require("bot.favours")
local Tasks = require("bot.tasks")
local W = require("bot.widgets")
local Parts = require("bot.parts")

local H = {}

local kit = require("kit")

local STYLES = {
    AlchAndGo = { title = "Quick maps", picture = "waystone", text = "Goes for the boss, fights what is in the way and leaves." },
    FullClear = { title = "Clear everything", picture = "pack", text = "Explores almost the whole map. Slower, more loot." },
    BossRusher = { title = "Objectives only", picture = "boss", text = "Does just what the map asks for, then leaves." },
    ContentFarmer = { title = "League content", picture = "breach", text = "Turns on Breach, Ritual, Abyss and the rest and runs them all." },
    Story = { title = "Story", picture = "book", text = "Plays the campaign with a new character. Acts 1 to 5 so far." },
}
local BOSS = { unknown = "Not found yet", none = "This map has none", alive = "Alive", dead = "Dead" }
local EVENTS = 8

local function style_card()
    kit.card("How should it play?", function()
        local c = Store.cfg()
        local tiles = {}
        for i, st in ipairs(Bot.STRATEGIES) do
            local look = STYLES[st.name] or { title = st.name, text = st.text }
            tiles[i] = { title = look.title, text = look.text, picture = look.picture, icon = "map", selected = st.name == c.strategy }
        end
        local clicked = Parts.tiles(tiles, { min = 260 })
        if clicked and not tiles[clicked].selected then Bot.apply_strategy(Bot.STRATEGIES[clicked].name) end
    end)
end

local function fight_card(cl)
    kit.card("In the map", function()
        W.toggle(cl, "kill_bosses", "Kill the boss")
        W.toggle(cl, "kill_rares", "Kill every rare it sees")
        W.number(cl, "fight_distance", "Fight from", { min = 0, max = 80, unit = "cells", detail = "0 = as far as your skills reach" })
        W.toggle(cl, "circle", "Keep moving around the target", "Walks a circle between attacks. Needs a distance of 16 or more")
        W.toggle(cl, "kill_nearby", "Kill what is close")
        kit.reveal("nearby", cl.kill_nearby == true, function()
            W.number(cl, "nearby_distance", "Close means within", { min = 5, max = 150, unit = "cells" })
        end)
        W.toggle(cl, "objectives_only", "Skip extra content", "Breach, Ritual and so on only when the map asks for them")
        Parts.more("fight", "Fine tuning", function()
            W.number(cl, "mob_limit", "Monsters at once", { min = 0, max = 500, detail = "How many close monsters it goes for; 0 = no limit" })
            W.number(cl, "wake_radius", "Circle a sleeping boss at", { min = 8, max = 80, unit = "cells" })
        end)
    end)
end

local function leave_card(c, cl)
    kit.card("When does it leave?", function()
        W.toggle(cl, "require_completed", "After the map objectives")
        W.number(cl, "explore_pct", "After exploring", { min = 0, max = 100, unit = "%", detail = "0 = does not matter" })
        W.number(cl, "time_limit", "At the latest after", { min = 0, max = 60, unit = "min", detail = "0 = no limit" })
        W.number(cl, "max_deaths", "After dying", { min = 1, max = 10, unit = "times" })
        W.toggle(cl, "leave_when_full", "When the inventory is full")
        kit.reveal("full", cl.leave_when_full == true, function()
            W.toggle(cl, "town_when_full", "Stash and come back", "Off = the map is over")
        end)
        kit.separator()
        W.toggle(c.movement, "continuous", "Start by itself", "In the game and again 3 minutes after an error. Maps also run without a tablet when yours are used up. The start/stop key turns this off")
    end)
end

local function map_card(theme)
    kit.card("Current map", function()
        local m = Bot.map
        if not m then
            kit.empty("map", "Not in a map", "Press Start in your hideout or in a map.")
            return
        end
        local clear = Bot.by_id.clear
        kit.columns({ 1, 2 }, function(col)
            if col == 1 then
                kit.ring(clear and clear.explored() or 0, { size = 92, caption = "explored", color = theme.accent })
                return
            end
            kit.kv("Map", tostring(m.name))
            kit.kv("Time", W.fmt_time((core.get_update_time() - m.started) / 1000))
            if clear then
                local boss = clear.boss_state()
                kit.kv("Boss", BOSS[boss] or boss, { color = boss == "dead" and theme.success or nil })
            end
            kit.kv("Kills", m.kills .. "  (" .. m.rare_kills .. " rare)")
            kit.kv("Items picked up", m.loot)
            kit.kv("Doing now", Tasks.current and Tasks.current.label or "-")
        end)
    end)
end

local function event_card()
    kit.card("What happened", function()
        if #Bot.events == 0 then kit.text("Nothing yet.", { muted = true }) end
        for i = 1, math.min(EVENTS, #Bot.events) do
            local e = Bot.events[i]
            kit.text(os.date("%H:%M:%S", e.at) .. "   " .. e.text, { muted = i > 1 })
        end
    end)
end

local function overlay_card(o)
    kit.card("Overlay", function()
        W.toggle(o, "enabled", "Show it while the bot runs", "Move it on the Layout page")
        kit.reveal("overlay", o.enabled == true, function()
            W.segmented(o, "style", "Size", { "full", "small" })
        end)
        W.toggle(o, "way", "Show the way on the ground")
    end)
end

function H.draw(theme)
    local c = Store.cfg()
    style_card()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            map_card(theme)
            Favours.card(6)
            overlay_card(c.overlay)
            event_card()
        else
            fight_card(c.clearing)
            leave_card(c, c.clearing)
        end
    end)
end

return H
