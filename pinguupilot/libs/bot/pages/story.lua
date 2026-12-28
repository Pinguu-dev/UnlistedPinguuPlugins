local Bot = require("bot.init")
local Store = require("bot.store")
local Parts = require("bot.parts")
local W = require("bot.widgets")
local D = require("draw")

local P = {}

local kit = require("kit")
local ROW = 24
local SHOWN = 14

local function start_card(theme, story, mc)
    kit.card("Campaign", function()
        kit.columns({ 1, 2 }, function(col)
            local done, total, step = story.progress(core.get_update_time())
            if col == 1 then
                kit.ring(total > 0 and done / total or 0, { size = 92, caption = done .. " of " .. total, color = theme.accent })
                return
            end
            kit.text("Act " .. story.act().act .. ": " .. (step and step.name or "finished"), { color = theme.text })
            local b = step and story.brief(core.get_update_time())
            if b then
                kit.pill(b.side and "Side quest" or "Main story", { color = b.side and theme.warning or theme.accent })
                if b.reward then kit.text("Reward: " .. b.reward, { muted = true }) end
                if b.way then kit.text(b.way, { muted = true }) end
                if b.next then kit.text("Then: " .. b.next .. (b.next_side and " (side quest)" or b.side and " (main story)" or ""), { muted = true }) end
            else
                kit.text(story.act().act < 5 and "Goes on with the next act." or "Act 6 is not built yet.", { muted = true })
            end
            kit.space(6)
            if Bot.story_on() then
                kit.text("Story is on. Press Start above.", { muted = true })
            elseif kit.button("Play the story", { kind = "primary", icon = W.icon("play") }) then
                Bot.apply_strategy("Story")
            end
        end)
    end)
end

local function choice_card(story, mc)
    kit.card("Extra bosses and rewards", function()
        local tiles = {}
        local options = story.act().options
        for i, o in ipairs(options) do
            tiles[i] = { title = o.label, text = o.reward, picture = o.reward:find("gem") and "gem" or o.reward:find("points") and "book" or "boss", icon = "star", on = mc[o.id] ~= false }
        end
        local clicked, toggled = Parts.tiles(tiles, { min = 230, height = 56 })
        local hit = toggled or clicked
        if hit then
            mc[options[hit].id] = mc[options[hit].id] == false
            Store.touch()
        end
    end)
end

local function pick_row(mc, key, list, label, detail, none)
    local ids, labels = {}, {}
    for i, c in ipairs(list) do ids[i], labels[i] = c.id, c.label end
    if none then ids[#ids + 1], labels[#labels + 1] = "none", "None" end
    kit.field(label, function()
        local ch, v = kit.segmented("story_" .. key, labels, table.find(ids, mc[key]) or #ids)
        if ch then
            mc[key] = ids[v]
            Store.touch()
        end
    end, { detail = detail })
end

local function rule_card(story, mc)
    kit.card("How it plays", function()
        local a = story.act()
        if a.charms then pick_row(mc, "charm", a.charms, "Charm against", "Reward for the King in the Mists", true) end
        if a.rings then pick_row(mc, "ring", a.rings, "Ring against", "Elemental Offering in the Buried Shrines") end
        for _, p in ipairs(a.picks or {}) do pick_row(mc, p.key, p.rows, p.label, p.detail) end
        W.number(mc, "fight_distance", "Fight from", { min = 0, max = 80, unit = "cells", detail = "0 = as far as your skills reach" })
        W.number(mc, "deaths", "Stop after dying", { min = 1, max = 50, unit = "times", detail = "In the same area" })
        W.toggle(mc, "empty_bag", "Go to town when the bag is full", "Sells and stashes as set on the Town page")
        kit.callout("info", "Skill gems, passive points and new gear are still up to you. The bot attacks with the skills on your skill bar.")
    end)
end

local function step_rows(story, mc)
    local out, current = {}, nil
    local _, index = story.current(core.get_update_time())
    for i, s in ipairs(story.act().steps) do
        if not (s.option and mc[s.option] == false) then
            out[#out + 1] = { name = s.name, side = s.option ~= nil, state = not index and "done" or i < index and "done" or i == index and "now" or "later" }
            if i == index then current = #out end
        end
    end
    return out, current or #out
end

local function list_card(theme, story, mc)
    kit.card("Steps", function()
        local rows, current = step_rows(story, mc)
        local first = math.max(1, math.min(current - 4, #rows - SHOWN + 1))
        local n = math.min(SHOWN, #rows)
        kit.canvas(nil, n * ROW, function(p)
            local w = p:size()
            for k = 1, n do
                local r, y = rows[first + k - 1], (k - 1) * ROW
                if r.state == "now" then p:rect(0, y, w, ROW - 2, { color = D.faded(theme.accent, 40), rounding = 6 }) end
                if r.state == "done" then
                    p:icon(8, y + 5, "check", { size = 12, color = theme.success })
                else
                    p:circle(14, y + 11, 5, { border = r.state == "now" and theme.accent or theme.muted, border_width = 1.5 })
                end
                local tag = r.side and p:measure("Side quest", { size = 11 }) + 14 or 0
                if r.side then p:text(w - 6, y + 4, "Side quest", { size = 11, color = r.state == "done" and theme.muted or theme.warning, align = "right" }) end
                p:text(30, y + 3, D.fit(p, r.name, w - 36 - tag, { size = 13 }), { size = 13, color = r.state == "now" and theme.text or r.state == "done" and theme.muted or theme.text2 })
            end
        end)
        kit.text((first + n - 1) .. " of " .. #rows .. " steps shown", { muted = true })
    end)
end

function P.draw(theme)
    local story = Bot.by_id.story
    local mc = Store.module("story")
    story.refresh(mc)
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            start_card(theme, story, mc)
            rule_card(story, mc)
        else
            list_card(theme, story, mc)
        end
    end)
    choice_card(story, mc)
end

return P
