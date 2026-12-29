local Bot = require("bot.init")
local Store = require("bot.store")
local Parts = require("bot.parts")
local W = require("bot.widgets")
local D = require("draw")
local Leveling = require("bot.leveling")

local P = {}

local kit = require("kit")
local ROW = 24
local SHOWN = 14
local GEAR_WORDS = { worn = "On", bag = "In your bag", stash = "In your stash", missing = "Not found", empty = "Empty, two-handed weapon", later = "Later" }
local GEM_WORDS = { placed = "In", bag = "In your bag", stash = "In your stash", missing = "Not found", later = "Later", ["no socket"] = "Needs a free socket" }
local import_note = nil
local VIEWS = { "Story", "Passive tree" }
local view = 1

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
                kit.text(story.act().act < 6 and "Goes on with the next act." or "The campaign is finished.", { muted = true })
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
        W.toggle(mc, "empty_bag", "Go to town when the bag is full", "Sells and stashes what you no longer need, as set on the Town page. Also tidies up when it is in town anyway.")
        W.toggle(mc, "refill", "Refill flasks in town", "Uses the well before going on")
        W.toggle(Store.module("flasks"), "enabled", "Buy better flasks", "Life and mana flasks from the merchant, as soon as your level allows a stronger one")
        if not mc.guide then
            kit.callout("info", "Skill gems, passive points and new gear are up to you. Turn on the leveling guide and the bot does that too.")
        end
    end)
end

local function guide_card(mc)
    kit.card("Leveling guide", function()
        W.toggle(mc, "guide", "Follow a guide", "Passives, gear, skill gems and support gems")
        kit.reveal("guide_on", mc.guide == true, function()
            local names = Leveling.names()
            kit.field("Guide", function()
                local ch, i = kit.dropdown("guide_name", names, table.find(names, Leveling.guide().name) or 1)
                if ch then
                    mc.guide_name = names[i]
                    Leveling.reread()
                    Store.touch()
                end
            end)
            W.toggle(mc, "guide_passives", "Spend passive points", "Change the plan under Passive tree at the top")
            kit.reveal("guide_attr", mc.guide_passives == true, function()
                W.choice(mc, "guide_attribute", "Attribute points", Leveling.ATTRIBUTE_CHOICES, "Automatic = what your next gear needs")
            end)
            W.toggle(mc, "guide_gear", "Put on the gear", "As soon as your level and attributes allow it")
            W.toggle(mc, "guide_gems", "Do the skill gems", "Cuts, sockets and levels skill and support gems")
            kit.reveal("guide_orbs", mc.guide_gems == true, function()
                W.toggle(mc, "guide_orbs", "Use Jeweller's Orbs", "Opens the 3rd and 4th support socket when a support is ready for it")
            end)
            W.toggle(mc, "guide_stash", "Take things from my stash", "Gear, gems and uncut gems")
            kit.reveal("guide_stash", mc.guide_stash == true, function()
                W.tabs(mc, "guide_tabs", "Stash tabs", "Empty = all tabs", "All tabs")
                W.toggle(mc, "guide_fetch", "Go to town for new gear", "When a level unlocks something in the stash")
            end)
            if kit.button("Add a guide from the clipboard", { kind = "ghost", icon = "plus" }) then
                local text, why = core.imgui.get_clipboard_text()
                local guide, note = nil, why
                if text then guide, note = Leveling.import(text) end
                import_note = guide and (guide.name .. ": " .. note .. " added") or tostring(note)
            end
            local guide = Leveling.guide()
            if Leveling.is_imported(guide) then
                kit.same_line()
                if kit.button("Delete this guide", { kind = "ghost", icon = "trash-2" }) then Leveling.remove(guide) end
            end
            kit.text(import_note or "Open a .build file, copy everything, then press the button. Files of the same guide are joined.", { muted = true })
            if Bot.pilot.ensure_level_rotations and kit.button("Create its rotations", { kind = "ghost", icon = "swords" }) then
                local made = Bot.pilot.ensure_level_rotations(guide, true)
                import_note = made > 0 and made .. " rotations added, see Combat > Rotation" or "Its rotations are already there, see Combat > Rotation"
            end
        end)
    end)
end

local function progress_card(theme, mc)
    local v = Leveling.view(core.get_update_time())
    if not v.level then return end
    kit.card("Guide progress", function()
        if v.class_note then kit.text(v.class_note .. ".", { muted = true }) end
        kit.text("Level " .. v.level .. ", using the part for level " .. v.stage.from .. " to " .. v.stage.to, { color = theme.text })
        if v.passives then kit.kv("Passives", v.passives.done .. " of " .. v.passives.total .. ((v.left or 0) > 0 and ", " .. v.left .. " to spend" or "")) end
        if v.passives and (v.passives.loose or 0) > 0 then kit.text(v.passives.loose .. " passives of your plan are not connected, see Passive tree", { color = theme.warning }) end
        for _, g in ipairs(v.gems or {}) do
            local inside, total = 0, #g.supports
            for _, s in ipairs(g.supports) do
                if s.state == "placed" then inside += 1 end
            end
            local text = g.state == "placed" and "Level " .. tostring(g.level) .. ", " .. inside .. " of " .. total .. " supports" or g.state == "later" and "From level " .. g.from or GEM_WORDS[g.state]
            kit.kv(g.name, g.upgrade and text .. ", next: level " .. g.upgrade or text)
            if g.why then kit.text(g.why, { muted = true }) end
        end
    end)
    kit.card("Guide gear", function()
        for _, slot in ipairs(v.gear or {}) do
            local name = slot.state == "worn" and slot.worn or slot.want
            local text = name and name .. "  -  " .. (GEAR_WORDS[slot.state] or slot.state) or slot.state == "empty" and GEAR_WORDS.empty or slot.state == "locked" and "Your belt has no slot for it" or slot.next and slot.next .. "  -  from level " .. slot.next_level or "Nothing in the guide"
            kit.kv(slot.name, slot.state ~= "worn" and slot.worn and text .. "  (you wear " .. slot.worn .. ")" or text)
            if slot.why then kit.text(slot.why, { muted = true }) end
        end
        kit.text(v.read_at and "Stash last read " .. os.date("%d.%m. %H:%M", v.read_at) or "The bot reads your stash at the next visit in town.", { muted = true })
        if kit.button("Read the stash again", { kind = "ghost", icon = "refresh-cw" }) then Leveling.reread() end
    end)
    kit.card("Which gear may it use?", function()
        local guide = Leveling.guide()
        for _, g in ipairs(guide.gear) do
            local key = g.slot .. ":" .. g.name
            local where = g.slot
            for _, s in ipairs(Leveling.SLOTS) do
                if s.id == g.slot then where = s.name end
            end
            kit.field(g.name, function()
                local ch, on = kit.switch("gear_" .. key, not mc.guide_skip[key])
                if ch then
                    mc.guide_skip[key] = not on or nil
                    Store.touch()
                end
            end, { detail = where .. ", from level " .. g.from })
        end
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

local function story_view(theme)
    local story = Bot.by_id.story
    local mc = Store.module("story")
    story.refresh(mc)
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            start_card(theme, story, mc)
            guide_card(mc)
            rule_card(story, mc)
        else
            list_card(theme, story, mc)
            if mc.guide then progress_card(theme, mc) end
        end
    end)
    choice_card(story, mc)
end

local function tree_view(theme)
    require("bot.pages.tree").draw(theme)
end

function P.areas()
    return {
        { draw = story_view, open = function() view = 1 end },
        { name = VIEWS[2], draw = tree_view, open = function() view = 2 end },
    }
end

function P.draw(theme)
    local ch, i = kit.segmented("story_view", VIEWS, view)
    if ch then view = i end
    if view == 2 then return tree_view(theme) end
    story_view(theme)
end

return P
