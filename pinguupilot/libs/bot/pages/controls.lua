local Store = require("bot.store")
local W = require("bot.widgets")
local Parts = require("bot.parts")

local P = {}

local kit = require("kit")

local MODES = { "Hold", "Toggle", "Always on", "Off" }
local KEYLESS_MODE = 2
local SIZES = { "full", "small" }

local settings = nil
local combat = setmetatable({}, {
    __index = function(_, key) return settings[key]:get() end,
    __newindex = function(_, key, value) settings[key]:set(value) end,
})

local function mode_key(key, mode, label, detail)
    kit.field(label, function()
        local ch, i = kit.dropdown(mode:id(), MODES, mode:get() + 1, { width = 120 })
        if ch then mode:set(i - 1) end
        if mode:get() < KEYLESS_MODE then
            kit.same_line()
            W.setting_key(key)
        end
    end, { detail = detail, wide = true })
end

local function setting_key(el, label, detail)
    kit.field(label, function() W.setting_key(el) end, { detail = detail, wide = true })
end

local function bot_key(t, key, label, detail)
    local function set(vk)
        t[key] = vk
        Store.touch()
    end
    kit.field(label, function()
        W.key_button(key, t[key] or 0, set)
        if (t[key] or 0) == 0 then return end
        kit.same_line()
        core.imgui.push_id("clear_" .. key)
        if kit.button("", { kind = "ghost", icon = "x" }) then set(0) end
        kit.tooltip("Remove the key")
        core.imgui.pop_id()
    end, { detail = detail, wide = true })
end

local function number(el, label, min, max)
    kit.field(label, function()
        local ch, v = kit.number(el:id(), el:get(), { min = min, max = max, unit = "px" })
        if ch then el:set(v) end
    end)
end

local function keys_card(s, c)
    kit.card("Your keys", function()
        kit.text("Click a button, then press the key or mouse button you want.", { muted = true })
        kit.columns({ 1, 1 }, function(col)
            if col == 1 then
                kit.section("Fighting")
                mode_key(s.combat_key, s.combat_mode, "Combat", "Casts your skills")
                mode_key(s.travel_key, s.travel_mode, "Travel", "Movement skills to the mouse")
                mode_key(s.flask_key, s.flask_mode, "Flasks", "Drinks when you need it")
                setting_key(s.orb_key, "Orbwalker", "Hold to walk to the mouse")
                setting_key(s.rotation_key, "Next rotation", "Switches to your next skill list")
                return
            end
            kit.section("Bot and items")
            bot_key(c, "hotkey", "Start and stop the bot")
            bot_key(Store.module("loot"), "auto_key", "Auto pickup on and off", "Picks up loot while you play")
            bot_key(Store.module("stash"), "lock_key", "Lock an item", "The one under your mouse is kept")
            kit.section("Set in the game")
            W.cfg_key(c.movement, "portal_key", "Open a portal", "The same key as in the game options")
        end)
    end)
end

local function marks_card(c)
    kit.card("Marks in the game", function()
        Parts.switches({
            { t = combat, key = "target_circle", label = "Circle under my target", icon = "crosshair" },
            { t = combat, key = "range_circle", label = "My attack range", icon = "radar", detail = "While Combat is on" },
            { t = c.overlay, key = "way", label = "The way the bot walks", icon = "map-pin" },
            { t = c.overlay, key = "dangers", label = "Attacks it sees", icon = "zap", detail = "With the time until they hit" },
            { t = c.overlay, key = "dodge", label = "Where it dodges to", icon = "move", detail = "Green walks, blue rolls" },
            { t = c.overlay, key = "compass", label = "Safe directions", icon = "compass", detail = "Dots around you, red gets hit" },
            { t = Store.module("loot"), key = "overlay", label = "Items the bot wants", icon = "gem" },
            { t = Store.module("expedition"), key = "show_plan", label = "Plan for the explosives", icon = "zap" },
            { t = Store.module("stash"), key = "lock_icons", label = "Locks in the inventory", icon = "lock" },
        }, { min = 300 })
    end)
end

local function bot_panel_card(c)
    local o, dm = c.overlay, Store.module("device")
    kit.card("Bot panel", function()
        Parts.intro("map_node", "map", "Shows what the bot does, the current map and the loot. Move it on the Layout page of Unlisted.")
        W.toggle(o, "enabled", "Show it while the bot runs")
        kit.reveal("bot_panel", o.enabled == true, function()
            kit.field("Size", function()
                local ch, i = kit.segmented("size##style", { "Everything", "Short" }, table.find(SIZES, o.style) or 1)
                if ch then
                    o.style = SIZES[i]
                    Store.touch()
                end
            end)
            W.toggle(dm, "hideout_overlay", "Route to Player Hideouts", "For that goal, not in the short panel")
            kit.reveal("hideout_flip", dm.hideout_overlay == true, function()
                W.toggle(dm, "hideout_flip", "Flip the route", "When it is upside down on the Atlas")
            end)
        end)
    end)
end

local function fight_panel_card(s)
    kit.card("Fight panels", function()
        Parts.intro("boss", "swords", "Two small panels for your own fights: what is on right now and which skill comes next.")
        W.setting_toggle(s.hud, "Status panel", "Combat, flasks and your target")
        W.setting_toggle(s.overlay, "Skill panel", "Your rotation with its cooldowns")
        kit.reveal("skill_panel", s.overlay:get() == true, function()
            W.setting_toggle(s.overlay_combat, "Only while Combat is on")
            Parts.more("skill_panel", "Place and size", function()
                number(s.overlay_x, "From the left", 0, 3840)
                number(s.overlay_y, "From the top", 0, 2160)
                number(s.overlay_width, "Width", 220, 520)
            end)
        end)
    end)
end

function P.draw(_, ctx)
    settings = ctx.s
    local c = Store.cfg()
    keys_card(ctx.s, c)
    marks_card(c)
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then bot_panel_card(c) else fight_panel_card(ctx.s) end
    end)
end

return P
