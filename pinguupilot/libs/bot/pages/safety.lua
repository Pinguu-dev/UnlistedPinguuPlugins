local Bot = require("bot.init")
local Store = require("bot.store")
local Move = require("bot.move")
local W = require("bot.widgets")
local Parts = require("bot.parts")

local S = {}

local kit = require("kit")

local RARITIES = {
    { id = "white", label = "Normal monsters" }, { id = "magic", label = "Magic monsters" },
    { id = "rare", label = "Rare monsters" }, { id = "unique", label = "Unique monsters and bosses" },
}
local COLUMNS = { "Dodge attacks", "Dodge melee", "Keep away", "How far" }

local function dodge_switches(e)
    kit.section("Attacks")
    Parts.switches({
        { t = e, key = "projectiles", label = "Projectiles", icon = "send" },
        { t = e, key = "attacks", label = "Slams and beams", icon = "zap", detail = "Slams, cones, novas and beams" },
        { t = e, key = "melee", label = "Melee attacks", icon = "sword" },
        { t = e, key = "boss_patterns", label = "Boss attacks", icon = "crown" },
    })
    kit.section("Ground and explosions")
    Parts.switches({
        { t = e, key = "ground", label = "Ground effects", icon = "flame" },
        { t = e, key = "siphon", label = "Mana draining rings", icon = "droplet", detail = "Around some rare monsters" },
        { t = e, key = "delayed", label = "Delayed blasts", icon = "clock" },
        { t = e, key = "on_death", label = "Death explosions", icon = "skull" },
        { t = e, key = "effect_patterns", label = "Exploding orbs", icon = "circle-dot" },
        { t = e, key = "volatile", label = "Volatile monsters", icon = "bomb" },
        { t = e, key = "void_fog", label = "Amanamu's fog", icon = "cloud" },
    })
    kit.section("Trials")
    Parts.switches({
        { t = e, key = "sanctum_patterns", label = "Sanctum traps", icon = "landmark" },
        { t = e, key = "ultimatum_patterns", label = "Ultimatum", icon = "swords" },
    })
end

local function dodge_card(e)
    kit.card("What is dodged?", function()
        W.toggle(e, "enabled", "Step out of danger", "The bot moves away before it gets hit")
        kit.reveal("evade", e.enabled == true, function()
            dodge_switches(e)
            if Bot.running and not Bot.dangers.live then kit.text("Slams and beams are not seen right now: " .. Bot.dangers.why, { muted = true }) end
            Parts.more("evade", "Fine tuning", function()
                W.number(e, "react", "Step away before the hit", { min = 0.3, max = 2.5, decimals = 1, step = 0.1, unit = "s", detail = "Earlier for big areas" })
                W.toggle(e, "hard_hits", "Always dodge what hits hard", "Even if it is switched off above")
                W.toggle(e, "predict", "Guess where monsters walk")
                kit.reveal("void_fog", e.void_fog == true, function()
                    kit.section("Amanamu's fog")
                    W.number(e, "void_fog_radius", "Stay away", { min = 10, max = 100, unit = "cells" })
                    W.toggle(e, "void_fog_high", "Also roll out of it")
                    W.toggle(e, "ignore_fog_targets", "Leave monsters in it alone")
                end)
            end)
        end)
    end)
end

local function roll_card(e)
    kit.card("Dodge roll", function()
        W.toggle(e, "dodge", "Roll out of danger", "When walking is too slow")
        kit.reveal("dodge", e.dodge == true, function()
            W.toggle(e, "dodge_boss_only", "Only against bosses")
            W.toggle(e, "dodge_high_only", "Only when it is really dangerous")
            kit.reveal("dodge_high", e.dodge_high_only == true, function()
                W.toggle(e, "dodge_low_near_boss", "Near bosses for small danger too")
            end)
        end)
    end)
end

local function attack_card(e)
    kit.card("Keep attacking", function()
        W.toggle(e, "strike", "Attack between dodges", "Accepts a small hit when it could not attack for that long")
        kit.reveal("strike", e.strike ~= false, function()
            W.number(e, "strike_every", "At the latest after", { min = 0.5, max = 8, decimals = 1, step = 0.5, unit = "s" })
        end)
        W.toggle(e, "stay_in_range", "Stay close enough to attack", "Unless the danger is high")
    end)
end

local function travel_card(e)
    kit.card("Get around faster", function()
        W.toggle(e, "shroud_travel", "Travel with Shroud", "Dashes along the way whenever Shroud is ready, walks in between")
        W.toggle(e, "checkpoint_travel", "Travel by checkpoint", "Jumps between checkpoints you have unlocked in this map when that saves time")
        W.toggle(e, "sprint_travel", "Sprint when no enemy is near")
        kit.reveal("sprint", e.sprint_travel == true, function()
            W.number(e, "sprint_range", "Stop when one is within", { min = 30, max = 200, unit = "cells" })
        end)
    end)
end

local function monster_card(e)
    kit.card("Which monsters are dangerous for you?", function()
        kit.text("Keep away holds a distance all the time. Good for ranged builds.", { muted = true })
        local rows = {}
        for i, r in ipairs(RARITIES) do
            local far, melee = "distance_" .. r.id, "melee_" .. r.id
            if e[far] == nil then e[far] = e.distance or 25 end
            if e[melee] == nil and e.melee ~= false then e[melee] = true end
            rows[i] = {
                label = r.label, { t = e, key = "attack_" .. r.id }, { t = e, key = melee }, { t = e, key = r.id },
                { t = e, key = far, unit = "cells", min = 0, max = 80 },
            }
        end
        Parts.matrix("careful", COLUMNS, rows)
        if e.melee == false and Bot.dangers.live then kit.text("Dodge melee only works while \"Melee attacks\" is on above.", { muted = true }) end
    end)
end

function S.draw()
    local e = Store.cfg().evade
    local before = Store.changes
    if Move.native_why then kit.callout("warning", "The game refuses direct movement right now: " .. Move.native_why) end
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            dodge_card(e)
        else
            roll_card(e)
            kit.reveal("attack", e.enabled == true, function() attack_card(e) end)
            travel_card(e)
        end
    end)
    kit.reveal("careful", e.enabled == true, function() monster_card(e) end)
    if Store.changes ~= before then Bot.configure_evade() end
end

return S
