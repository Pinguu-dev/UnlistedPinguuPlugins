local Bot = require("bot.init")
local Store = require("bot.store")
local Move = require("bot.move")
local W = require("bot.widgets")
local Parts = require("bot.parts")

local S = {}

local kit = core.ui.kit

local RARITIES = { "white", "magic", "rare", "unique" }
local NAMES = { white = "normal", magic = "magic", rare = "rare", unique = "unique" }

local function dodge_card(e)
    kit.card("Dodge danger", function()
        W.toggle(e, "enabled", "Step out of danger", "The bot moves away before it gets hit")
        kit.reveal("evade", e.enabled == true, function()
            kit.section("What it dodges")
            kit.grid(2, function(i)
                if i == 1 then
                    W.toggle(e, "ground", "Ground effects")
                    W.toggle(e, "projectiles", "Projectiles")
                    W.toggle(e, "attacks", "Slams, cones, novas and beams")
                    W.toggle(e, "melee", "Melee attacks")
                else
                    W.toggle(e, "boss_patterns", "Boss attacks")
                    W.toggle(e, "volatile", "Volatile monsters")
                    W.toggle(e, "effect_patterns", "Exploding orbs")
                    W.toggle(e, "on_death", "Death explosions")
                    W.toggle(e, "delayed", "Delayed blasts")
                end
            end, { min = 240 })
            W.toggle(e, "strike", "Attack between dodges", "Stops for one attack when it only dodges")
            kit.reveal("strike", e.strike ~= false, function()
                W.number(e, "strike_every", "At the latest after", { min = 0.5, max = 8, decimals = 1, step = 0.5, unit = "s" })
            end)
            if not Bot.dangers.live then kit.text("Slams, cones, novas and beams: " .. Bot.dangers.why, { muted = true }) end
            Parts.more("attacks", "Whose attacks", function()
                for _, r in ipairs(RARITIES) do W.toggle(e, "attack_" .. r, "From " .. NAMES[r] .. " monsters") end
                W.number(e, "react", "Step away before the hit", { min = 0.3, max = 2.5, decimals = 1, step = 0.1, unit = "s", detail = "Earlier for big areas" })
            end)
            Parts.more("evade", "Special fights and fine tuning", function()
                W.toggle(e, "void_fog", "Amanamu's void fog")
                kit.reveal("void_fog", e.void_fog == true, function()
                    W.number(e, "void_fog_radius", "Stay away", { min = 10, max = 100, unit = "cells" })
                    W.toggle(e, "void_fog_high", "Also roll out of it")
                    W.toggle(e, "ignore_fog_targets", "Leave monsters in it alone")
                end)
                W.toggle(e, "sanctum_patterns", "Sanctum traps")
                W.toggle(e, "ultimatum_patterns", "Ultimatum mechanics")
                W.toggle(e, "predict", "Guess where monsters walk")
                W.toggle(e, "stay_in_range", "Stay close enough to attack", "Unless the danger is high")
            end)
        end)
    end)
end

local function distance_card(e)
    kit.card("Keep your distance", function()
        kit.text("The bot stays away from these monsters. Good for ranged builds.", { muted = true })
        for _, r in ipairs(RARITIES) do
            W.toggle(e, r, "From " .. NAMES[r] .. " monsters")
            kit.reveal("keep_" .. r, e[r] == true, function()
                if e["distance_" .. r] == nil then e["distance_" .. r] = e.distance or 25 end
                if e["melee_" .. r] == nil then e["melee_" .. r] = e.melee ~= false end
                W.number(e, "distance_" .. r, "How far", { min = 0, max = 80, unit = "cells" })
                W.toggle(e, "melee_" .. r, "Dodge their melee attacks")
            end)
        end
    end)
end

local function roll_card(e)
    kit.card("Dodge roll and sprint", function()
        W.toggle(e, "dodge", "Roll out of danger")
        kit.reveal("dodge", e.dodge == true, function()
            W.toggle(e, "dodge_high_only", "Only when it is really dangerous")
            W.toggle(e, "dodge_boss_only", "Only against bosses")
            W.toggle(e, "dodge_low_near_boss", "Near bosses for small danger too")
        end)
        W.toggle(e, "roll_travel", "Roll to walk faster", "Whenever the way ahead is clear")
        W.toggle(e, "roll_stuck", "Roll when stuck", "Only during attempted map movement, not while casting or standing still")
        kit.reveal("roll_stuck", e.roll_stuck == true, function()
            W.number(e, "roll_stuck_after", "No movement for", { min = 1, max = 30, unit = "s" })
        end)
        W.toggle(e, "sprint_travel", "Sprint when no enemy is near")
        kit.reveal("sprint", e.sprint_travel == true, function()
            W.number(e, "sprint_range", "Stop when one is within", { min = 30, max = 200, unit = "cells" })
        end)
        W.toggle(e, "rush_interactions", "Activate encounters immediately", "Open available Essences, Ritual altars, chests and other map interactables without first clearing nearby monsters. Dodging and actual encounter locks still apply.")
        kit.reveal("interaction_clear_radius", e.rush_interactions == false, function()
            W.number(e, "interaction_clear_radius", "Essence and chest safe zone", { min = 10, max = 120, unit = "cells", detail = "Clear living hostiles around you and the container before opening" })
        end)
    end)
end

local function ignore_card(ig)
    kit.card("Give up on monsters", function()
        kit.text("Some monsters cannot be hurt or reached. The bot leaves them alone after a while.", { muted = true })
        W.number(ig, "timer", "After", { min = 2, max = 60, unit = "s", detail = "Without hurting it" })
        W.toggle(ig, "white", "Normal monsters")
        W.toggle(ig, "magic", "Magic monsters")
        W.toggle(ig, "rare", "Rare monsters")
        W.toggle(ig, "unique", "Unique monsters")
        Parts.more("ignore", "Fine tuning", function()
            W.number(ig, "threshold", "Damage that does not count", { min = 0, max = 50, decimals = 1, step = 0.5, unit = "%" })
        end)
    end)
end

function S.draw()
    local c = Store.cfg()
    local before = Store.changes
    if Move.native_why then kit.callout("warning", "The game refuses direct movement right now: " .. Move.native_why) end
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            dodge_card(c.evade)
            distance_card(c.evade)
        else
            roll_card(c.evade)
            ignore_card(c.ignore)
        end
    end)
    if Store.changes ~= before then Bot.configure_evade() end
end

return S
