local CombatPage = require("combatpage")
local Parts = require("bot.parts")
local Nav = require("nav")
local W = require("bot.widgets")

local P = {}

local kit = require("kit")

local VIEWS = { { id = "rotation", title = "Rotation" }, { id = "combos", title = "Combos" } }

local view = "rotation"

local function combo_switch(ctx)
    W.setting_toggle(ctx.s.use_combos, "Use combos", "Checked before the rotation")
end

local function combos(ctx)
    kit.card("Combos", function()
        kit.text("A combo casts its skills in a fixed order. Every step waits until its conditions fit.", { muted = true })
        combo_switch(ctx)
        kit.reveal("combos", ctx.s.use_combos:get() == true, function()
            kit.space(8)
            ctx.combos()
        end)
    end)
end

local function problems(ctx)
    if ctx.blocked then
        kit.callout("warning", "The game refuses it right now: " .. ctx.blocked .. ". Skills with a backup key are pressed instead.", { title = "Skills cannot be cast directly" })
    end
    if ctx.errors and #ctx.errors > 0 then
        kit.callout("error", table.concat(ctx.errors, "\n"), { title = "Some skills could not be loaded" })
    end
end

function P.draw(theme, ctx)
    problems(ctx)
    CombatPage.status(theme, ctx)
    view = Parts.views("skills", VIEWS, Nav.part("skills") or view)
    if view == "combos" then combos(ctx) else CombatPage.rotation(ctx) end
end

function P.areas()
    return {
        { name = "Rotation", part = "rotation", draw = function(_, ctx)
            kit.card("Skills", function() CombatPage.casting(ctx) end)
        end },
        { name = "Combos", part = "combos", draw = function(_, ctx)
            kit.card("Combos", function() combo_switch(ctx) end)
        end },
    }
end

return P
