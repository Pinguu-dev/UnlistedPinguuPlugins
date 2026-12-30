local Bot = require("bot.init")
local Store = require("bot.store")
local Picker = require("bot.picker")
local Editor = require("bot.ruleeditor")
local Parts = require("bot.parts")
local W = require("bot.widgets")

local L = {}

local kit = require("kit")

local VIEWS = {
    { id = "rules", title = "Pick up", text = "An item is picked up when it fits one of these rules.", list = "loot_rules" },
    { id = "ignore", title = "Never pick up", text = "These rules always win. What fits here stays on the ground.", list = "loot_ignore" },
}

local view = 1

local function picker_state(theme)
    if Bot.running then return "The bot is looting", theme.muted end
    if Picker.status == "off" then return "Off", theme.muted end
    if Picker.status == "on" then return "Ready", theme.success end
    local bad = Picker.status == "inventory full" or Picker.status:find("^paused") ~= nil
    return Picker.status:sub(1, 1):upper() .. Picker.status:sub(2), bad and theme.warning or theme.success
end

local function player_card(mc, theme)
    kit.card("While you play yourself", function()
        W.toggle(mc, "auto_pick", "Pick up for me")
        kit.reveal("auto_pickup", mc.auto_pick == true, function()
            W.number(mc, "auto_range", "Reach", { min = 5, max = 60, unit = "cells", detail = "How far you walk for an item" })
            W.toggle(mc, "auto_attack", "Interrupt my attacks", "Off = waits for a gap")
        end)
        local text, color = picker_state(theme)
        kit.kv("Status", text, { color = color })
        kit.kv("Picked up", Picker.count)
        for _, r in ipairs(Picker.recent) do kit.kv(os.date("%H:%M:%S", r.at), r.name) end
        kit.space(4)
        Parts.link("On/off key and item marks", "Under Keys and screen", "controls")
    end)
end

local function bot_card(mc)
    kit.card("While the bot runs", function()
        W.toggle(mc, "enabled", "Pick up loot")
        kit.reveal("bot_loot", mc.enabled == true, function()
            W.toggle(mc, "gold_pickup", "Pick up gold")
            kit.reveal("bot_gold", mc.gold_pickup == true, function()
                W.number(mc, "gold", "Gold piles from", { min = 0, max = 100000, step = 50, unit = "gold" })
            end)
            W.number(mc, "radius", "Search within", { min = 0, max = 500, unit = "cells", detail = "0 = as far as it can see" })
        end)
    end)
end

local function general_card(mc)
    kit.card("What is worth picking up?", function()
        W.toggle(mc, "apply_filter", "Follow my loot filter", "Leaves what your in-game filter hides")
        W.toggle(mc, "uniques_all", "All unique items", "Even without a rule")
        W.number(mc, "min_value", "Everything worth at least", { min = 0, max = 1000, decimals = 2, step = 0.05, unit = "div", detail = "Even without a rule, 0 = off" })
    end)
end

local function rules_card(mc)
    kit.card("Your rules", function()
        local names = {}
        for i, v in ipairs(VIEWS) do names[i] = v.title .. " (" .. #mc[v.id] .. ")" end
        local ch, i = kit.segmented("loot_view", names, view)
        if ch then view = i end
        local v = VIEWS[view]
        kit.text(v.text, { muted = true })
        Editor.list(v.list, mc[v.id])
    end)
end

function L.draw(theme)
    local mc = Store.module("loot")
    kit.columns({ 3, 2 }, function(col)
        if col == 1 then
            general_card(mc)
            rules_card(mc)
        else
            bot_card(mc)
            player_card(mc, theme)
        end
    end)
end

return L
