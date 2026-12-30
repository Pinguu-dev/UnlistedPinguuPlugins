local Bot = require("bot.init")
local Store = require("bot.store")
local W = require("bot.widgets")
local Parts = require("bot.parts")

local P = {}

local kit = require("kit")

local FIRST = {
    { title = "The rarest", text = "Unique monsters first, normal ones last.", icon = "crown" },
    { title = "The closest to me", text = "Clears what stands next to you.", icon = "user" },
    { title = "The closest to my mouse", text = "You aim, the skills follow.", icon = "mouse-pointer" },
}
local PACKS = { "Only when the rarity is equal", "Can beat a higher rarity" }

local function number(el, label, min, max, unit, detail)
    kit.field(label, function()
        local ch, v = kit.number(el:id(), el:get(), { min = min, max = max, unit = unit })
        if ch then el:set(v) end
    end, { detail = detail })
end

local function first_card(s)
    kit.card("Who is attacked first?", function()
        local tiles = {}
        for i, t in ipairs(FIRST) do
            tiles[i] = { title = t.title, text = t.text, icon = t.icon, selected = s.target_mode:get() == i - 1 }
        end
        local clicked = Parts.tiles(tiles, { min = 240 })
        if clicked then s.target_mode:set(clicked - 1) end
    end)
end

local function choice_card(s)
    kit.card("Which monsters count?", function()
        number(s.range, "Look for monsters within", 5, 150, "cells")
        W.setting_toggle(s.los, "Only what I can see", "Nothing behind walls")
        W.setting_toggle(s.attackable, "Skip what cannot be hurt")
        W.setting_toggle(s.sticky, "Stay on the target", "Until it dies or gets out of reach")
        W.setting_toggle(s.hideout, "Also fight in the hideout")
    end)
end

local function pack_card(s)
    kit.card("Big packs", function()
        W.setting_toggle(s.pack, "Prefer big packs", "Good for skills that hit an area")
        kit.reveal("pack_options", s.pack:get() == true, function()
            number(s.pack_radius, "Pack size", 5, 50, "cells", "This close together is one pack")
            kit.field("A big pack", function()
                local ch, i = kit.dropdown(s.pack_mode:id(), PACKS, s.pack_mode:get() + 1)
                if ch then s.pack_mode:set(i - 1) end
            end)
            kit.reveal("pack_beats", s.pack_mode:get() == 1, function()
                number(s.pack_beats, "Extra monsters needed", 2, 30, nil, "To count more than one step of rarity")
            end)
        end)
    end)
end

local function distance_card(cl)
    kit.card("How far away does the bot stand?", function()
        W.number(cl, "fight_distance", "Fight from", { min = 0, max = 80, unit = "cells", detail = "0 = fits your skills" })
        kit.reveal("fight_auto", (tonumber(cl.fight_distance) or 0) == 0, function()
            W.number(cl, "fight_max", "But not farther than", { min = 10, max = 90, unit = "cells", detail = "Goes closer by itself when nothing gets hurt" })
        end)
        W.toggle(cl, "circle", "Keep moving around the target", "Needs a distance of 16 or more")
        if Bot.story_on() then
            kit.space(8)
            Parts.link("The Story has its own distance", "It is used while the bot plays the campaign", "story")
        end
    end)
end

local function ignore_card(ig)
    kit.card("Give up on monsters", function()
        kit.text("Some monsters cannot be hurt. The bot leaves them alone after a while.", { muted = true })
        W.number(ig, "timer", "Give up after", { min = 2, max = 60, unit = "s", detail = "Without hurting it" })
        kit.space(8)
        Parts.switches({
            { t = ig, key = "white", label = "Normal monsters" },
            { t = ig, key = "magic", label = "Magic monsters" },
            { t = ig, key = "rare", label = "Rare monsters" },
            { t = ig, key = "unique", label = "Unique monsters" },
        })
        Parts.more("ignore", "Fine tuning", function()
            W.number(ig, "threshold", "Damage that does not count", { min = 0, max = 50, decimals = 1, step = 0.5, unit = "%" })
        end)
    end)
end

function P.draw(_, ctx)
    local c, s = Store.cfg(), ctx.s
    first_card(s)
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            choice_card(s)
            pack_card(s)
        else
            distance_card(c.clearing)
            ignore_card(c.ignore)
        end
    end)
end

return P
