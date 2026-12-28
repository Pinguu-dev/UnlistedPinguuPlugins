local Bot = require("bot.init")
local Store = require("bot.store")
local Picker = require("bot.picker")
local Editor = require("bot.ruleeditor")
local W = require("bot.widgets")

local L = {}

local kit = require("kit")

local view = 1

local function picker_state(theme)
    if Bot.running then return "The bot is looting", theme.muted end
    if Picker.status == "off" then return "Off", theme.muted end
    if Picker.status == "on" then return "Ready", theme.success end
    local bad = Picker.status == "inventory full" or Picker.status:find("^paused") ~= nil
    return Picker.status:sub(1, 1):upper() .. Picker.status:sub(2), bad and theme.warning or theme.success
end

local function player_card(mc, theme)
    kit.card("While you play", function()
        W.toggle(mc, "auto_pick", "Auto pickup", "Picks up for you while the bot is off")
        kit.reveal("auto_pickup", mc.auto_pick == true, function()
            W.number(mc, "auto_range", "Reach", { min = 5, max = 60, unit = "cells", detail = "How far your character walks for an item" })
            W.toggle(mc, "auto_attack", "Interrupt my attacks", "Off = picks up in the gap after an attack")
        end)
        W.cfg_key(mc, "auto_key", "On/off key")
        kit.separator()
        local text, color = picker_state(theme)
        kit.kv("Status", text, { color = color })
        kit.kv("Picked up", Picker.count)
        for _, r in ipairs(Picker.recent) do kit.kv(os.date("%H:%M:%S", r.at), r.name) end
    end)
end

local function bot_card(mc)
    kit.card("While the bot runs", function()
        W.toggle(mc, "enabled", "Pick up loot")
        kit.reveal("bot_loot", mc.enabled == true, function()
            W.number(mc, "radius", "Search within", { min = 0, max = 500, unit = "cells", detail = "0 = everything the game has loaded" })
            W.toggle(mc, "gold_pickup", "Pick up gold")
            kit.reveal("bot_gold", mc.gold_pickup == true, function()
                W.number(mc, "gold", "Gold piles from", { min = 0, max = 100000, step = 50 })
            end)
            W.toggle(mc, "overlay", "Mark wanted items on the ground")
        end)
    end)
end

local function rules_card(mc)
    kit.card("What to pick up", function()
        kit.grid(3, function(i)
            if i == 1 then
                W.toggle(mc, "apply_filter", "Follow my loot filter", "Skips what your in-game filter hides")
            elseif i == 2 then
                W.toggle(mc, "uniques_all", "All uniques", "Without a rule")
            else
                W.number(mc, "min_value", "Worth at least", { min = 0, max = 1000, decimals = 2, step = 0.05, unit = "div", detail = "Without a rule; 0 = off" })
            end
        end, { min = 300 })
        kit.separator()
        local ch, i = kit.segmented("loot_view", { "Pick up (" .. #mc.rules .. ")", "Never pick up (" .. #mc.ignore .. ")" }, view)
        if ch then view = i end
        kit.text(view == 1 and "An item is picked up when it fits one of these rules." or "These rules always win: what fits here stays on the ground.", { muted = true })
        if view == 1 then
            Editor.list("loot_rules", mc.rules)
        else
            Editor.list("loot_ignore", mc.ignore)
        end
    end)
end

function L.draw(theme)
    local mc = Store.module("loot")
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then player_card(mc, theme) else bot_card(mc) end
    end)
    rules_card(mc)
end

return L
