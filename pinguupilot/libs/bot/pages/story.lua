local Bot = require("bot.init")
local Store = require("bot.store")
local Parts = require("bot.parts")
local W = require("bot.widgets")
local D = require("draw")
local Leveling = require("bot.leveling")

local P = {}

local kit = require("kit")
local ROW, SHOWN, BEFORE = 26, 12, 3
local LAST_ACT = 6
local MOST_LETTERS = 24
local GEAR_WORDS = { worn = "On", bag = "In your bag", stash = "In your stash", missing = "Not found", empty = "Empty, two-handed weapon", later = "Later" }
local GEM_WORDS = { placed = "In", bag = "In your bag", stash = "In your stash", missing = "Not found", later = "Later", ["no socket"] = "Needs a free socket" }
local import_note = nil

local function start_card(theme)
    local on = Bot.story_on()
    local playing = on and Bot.running
    kit.card("Play the campaign", function()
        kit.canvas(nil, 62, function(p)
            local w, h = p:size()
            local color = on and theme.success or theme.muted
            p:rect(0, 0, w, h, { color = D.faded(color, 26), rounding = 12, border = D.faded(color, 110), border_width = 1 })
            p:icon(18, h / 2 - 14, W.icon(playing and "play" or on and "check" or "map") or "map", { size = 28, color = on and theme.success or theme.text2 })
            local title = playing and "The campaign is running" or on and "The campaign is on" or "The bot plays maps right now"
            local text = playing and "It goes on from quest to quest by itself." or on and "Press Start the bot at the top left to begin or go on." or "The campaign levels a new character, Act 1 to " .. LAST_ACT .. "."
            p:text(62, 11, D.fit(p, title, w - 76, { size = 15, font = "semibold" }), { size = 15, font = "semibold", color = theme.text })
            p:text(62, 34, D.fit(p, text, w - 76, { size = 12 }), { size = 12, color = theme.text2 })
        end)
        if on then
            Parts.link("Go back to maps", "Pick any other play style there", "inmap", nil, { icon = "map" })
        elseif kit.button("Play the campaign", { kind = "primary", icon = W.icon("play") }) then
            Bot.apply_strategy("Story")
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

local function draw_steps(p, theme, rows, current)
    local w, h = p:size()
    local n = math.min(#rows, math.floor(h / ROW) - 1)
    local first = math.max(1, math.min(current - BEFORE, #rows - n + 1))
    for k = 1, n do
        local r, y = rows[first + k - 1], (k - 1) * ROW
        if r.state == "now" then p:rect(0, y, w, ROW - 2, { color = D.faded(theme.accent, 40), rounding = 7 }) end
        if r.state == "done" then
            p:icon(8, y + 6, "check", { size = 12, color = theme.success })
        else
            p:circle(14, y + 12, 5, { border = r.state == "now" and theme.accent or theme.muted, border_width = 1.5 })
        end
        local tag = r.side and p:measure("Side quest", { size = 11 }) + 14 or 0
        if r.side then p:text(w - 8, y + 5, "Side quest", { size = 11, color = r.state == "done" and theme.muted or theme.warning, align = "right" }) end
        p:text(30, y + 4, D.fit(p, r.name, w - 38 - tag, { size = 13 }), { size = 13, color = r.state == "now" and theme.text or r.state == "done" and theme.muted or theme.text2 })
    end
    local left = #rows - (first + n - 1)
    if left > 0 then p:text(30, n * ROW + 5, "and " .. left .. " more", { size = 12, color = theme.muted }) end
end

local function progress_card(theme, story, mc)
    local now = core.get_update_time()
    local act = story.act().act
    kit.card("Act " .. act .. " step by step", function()
        local done, total, step = story.progress(now)
        kit.columns({ 1, 3 }, function(col)
            if col == 1 then
                kit.ring(total > 0 and done / total or 0, { size = 92, caption = done .. " of " .. total, color = theme.accent })
                return
            end
            kit.text(step and step.name or "Act " .. act .. " is finished", { color = theme.text })
            local b = step and story.brief(now)
            if not b then
                kit.text(act < LAST_ACT and "Goes on with the next act." or "The campaign is finished.", { muted = true })
                return
            end
            if b.reward then kit.text("Reward: " .. b.reward, { color = theme.warning }) end
            if b.way then kit.text(b.way, { muted = true }) end
            if b.next then kit.text("Then: " .. b.next, { muted = true }) end
        end)
        local rows, current = step_rows(story, mc)
        kit.canvas(nil, (math.min(SHOWN, #rows) + 1) * ROW, function(p) draw_steps(p, theme, rows, current) end, { fill = true })
    end)
end

local function play_card(mc)
    kit.card("How it plays", function()
        W.toggle(mc, "empty_bag", "Go to town with a full bag", "Sells and stashes what you do not need")
        W.toggle(mc, "refill", "Refill flasks in town", "Uses the well before going on")
        W.toggle(Store.module("flasks"), "enabled", "Buy better flasks", "When your level allows stronger ones")
        Parts.more("story_play", "Fine tuning", function()
            W.number(mc, "fight_distance", "Fight from", { min = 0, max = 80, unit = "cells", detail = "0 = as far as your skills reach" })
            W.number(mc, "deaths", "Stop after dying", { min = 1, max = 50, unit = "times", detail = "In the same area" })
        end)
    end)
end

local function reward_picks(act)
    local out = {}
    if act.charms then out[#out + 1] = { key = "charm", rows = act.charms, label = "Charm against", detail = "Reward for the King in the Mists", none = true } end
    if act.rings then out[#out + 1] = { key = "ring", rows = act.rings, label = "Ring against", detail = "Reward for the Elemental Offering" } end
    for _, p in ipairs(act.picks or {}) do out[#out + 1] = p end
    return out
end

local function long_picks(picks)
    for _, pick in ipairs(picks) do
        local letters = 0
        for _, row in ipairs(pick.rows) do letters += #row.label end
        if letters > MOST_LETTERS then return true end
    end
    return false
end

local function pick_row(mc, pick, widget)
    local ids, labels = {}, {}
    for i, c in ipairs(pick.rows) do ids[i], labels[i] = c.id, c.label end
    if pick.none then ids[#ids + 1], labels[#labels + 1] = "none", "None" end
    kit.field(pick.label, function()
        local ch, v = widget("story_" .. pick.key, labels, table.find(ids, mc[pick.key]) or #ids)
        if ch then
            mc[pick.key] = ids[v]
            Store.touch()
        end
    end, { detail = pick.detail })
end

local function quest_tiles(mc, options)
    local tiles = {}
    for i, o in ipairs(options) do
        tiles[i] = {
            title = o.label, text = o.reward, picture = o.reward:find("gem") and "gem" or (o.reward:find("points") or o.reward:find("Book")) and "book" or "boss",
            icon = "star", on = mc[o.id] ~= false,
        }
    end
    local clicked, toggled = Parts.tiles(tiles, { min = 230, height = 58 })
    local hit = toggled or clicked
    if hit then
        mc[options[hit].id] = mc[options[hit].id] == false
        Store.touch()
    end
end

local function quest_card(story, mc)
    local act = story.act()
    kit.card("Side quests and rewards in Act " .. act.act, function()
        local on = 0
        for _, o in ipairs(act.options) do
            if mc[o.id] ~= false then on += 1 end
        end
        local picks = reward_picks(act)
        if #picks > 0 then
            local widget = long_picks(picks) and kit.dropdown or kit.segmented
            kit.grid(#picks, function(i) pick_row(mc, picks[i], widget) end, { min = 440 })
            kit.space(4)
        end
        kit.text("The bot does " .. on .. " of " .. #act.options .. " side quests. Each one costs a little time and gives a reward.", { muted = true })
        Parts.more("story_quests", "Choose the side quests", function() quest_tiles(mc, act.options) end)
    end)
end

local function guide_import(guide)
    if kit.button("Add a guide from the clipboard", { kind = "secondary", icon = W.icon("plus") }) then
        local text, why = core.imgui.get_clipboard_text()
        local added, note = nil, why
        if text then added, note = Leveling.import(text) end
        import_note = added and (added.name .. ": " .. note .. " added") or tostring(note)
    end
    if Leveling.is_imported(guide) then
        kit.same_line()
        if kit.button("Delete this guide", { kind = "ghost", icon = W.icon("trash-2") }) then Leveling.remove(guide) end
    end
    kit.text(import_note or "Open a .build file, copy everything, then press the button. Files of the same guide are joined.", { muted = true })
    if Bot.pilot.ensure_level_rotations and kit.button("Create its skill rotations", { kind = "ghost", icon = W.icon("swords") }) then
        local made = Bot.pilot.ensure_level_rotations(guide, true)
        import_note = made > 0 and made .. " rotations added, see Fight > Skills" or "Its rotations are already there, see Fight > Skills"
    end
end

local function guide_details(mc)
    kit.reveal("guide_attr", mc.guide_passives == true, function()
        W.choice(mc, "guide_attribute", "Attribute points", Leveling.ATTRIBUTE_CHOICES, "Automatic = what your next gear needs")
    end)
    kit.reveal("guide_orbs", mc.guide_gems == true, function()
        W.toggle(mc, "guide_orbs", "Use Jeweller's Orbs", "Opens more sockets for support gems")
    end)
    kit.reveal("guide_stash", mc.guide_stash == true, function()
        W.toggle(mc, "guide_fetch", "Go to town for new gear", "When a level unlocks something you own")
        Parts.link("Stash tabs for the guide", "Where it looks for gear and gems", "stash")
    end)
end

local function guide_card(mc)
    kit.card("Who levels your character?", function()
        W.toggle(mc, "guide", "Follow a leveling guide", mc.guide and "The bot does what you allow below" or "Off = you do passives, gems and gear")
        kit.reveal("guide_on", mc.guide == true, function()
            local names = Leveling.names()
            local guide = Leveling.guide()
            kit.field("Guide", function()
                local ch, i = kit.dropdown("guide_name", names, table.find(names, guide.name) or 1)
                if ch then
                    mc.guide_name = names[i]
                    Leveling.reread()
                    Store.touch()
                end
            end)
            kit.space(6)
            Parts.switches({
                { t = mc, key = "guide_passives", label = "Spend passives", icon = "git-branch" },
                { t = mc, key = "guide_gems", label = "Do skill gems", icon = "gem" },
                { t = mc, key = "guide_gear", label = "Put on gear", icon = "shield" },
                { t = mc, key = "guide_stash", label = "Use my stash", icon = "package" },
            })
            Parts.link("Passive tree", "See and change where the points go", "tree")
            Parts.more("guide_fine", "Fine tuning", function() guide_details(mc) end)
            Parts.more("guide_add", "Add or change guides", function() guide_import(guide) end)
        end)
    end)
end

local function gem_rows(v)
    for _, g in ipairs(v.gems or {}) do
        local inside, total = 0, #g.supports
        for _, s in ipairs(g.supports) do
            if s.state == "placed" then inside += 1 end
        end
        local text = g.state == "placed" and "Level " .. tostring(g.level) .. ", " .. inside .. " of " .. total .. " supports" or g.state == "later" and "From level " .. g.from or GEM_WORDS[g.state]
        kit.kv(g.name, g.upgrade and text .. ", next: level " .. g.upgrade or text)
        if g.why then kit.text(g.why, { muted = true }) end
    end
end

local function gear_text(slot)
    local name = slot.state == "worn" and slot.worn or slot.want
    if name then return name .. " (" .. (GEAR_WORDS[slot.state] or slot.state):lower() .. ")" end
    if slot.state == "empty" then return GEAR_WORDS.empty end
    if slot.state == "locked" then return "Your belt has no slot for it" end
    return slot.next and slot.next .. " from level " .. slot.next_level or "Nothing in the guide"
end

local function gear_rows(v)
    for _, slot in ipairs(v.gear or {}) do
        local text = gear_text(slot)
        kit.kv(slot.name, slot.state ~= "worn" and slot.worn and text .. ", you wear " .. slot.worn or text)
        if slot.why then kit.text(slot.why, { muted = true }) end
    end
    kit.text(v.read_at and "Stash last read " .. os.date("%d.%m. %H:%M", v.read_at) or "The bot reads your stash at the next visit in town.", { muted = true })
    if kit.button("Read the stash again", { kind = "ghost", icon = W.icon("refresh-cw") }) then Leveling.reread() end
end

local function gear_label(v)
    local waiting = 0
    for _, slot in ipairs(v.gear or {}) do
        if slot.why then waiting += 1 end
    end
    if waiting == 0 then return "Show the gear" end
    return "Show the gear, " .. waiting .. (waiting == 1 and " piece has to wait" or " pieces have to wait")
end

local function slot_name(id)
    for _, s in ipairs(Leveling.SLOTS) do
        if s.id == id then return s.name end
    end
    return id
end

local function allowed_gear(mc)
    for _, g in ipairs(Leveling.guide().gear) do
        local key = g.slot .. ":" .. g.name
        kit.field(g.name, function()
            local ch, on = kit.switch("gear_" .. key, not mc.guide_skip[key])
            if ch then
                mc.guide_skip[key] = not on or nil
                Store.touch()
            end
        end, { detail = slot_name(g.slot) .. ", from level " .. g.from })
    end
end

local function guide_progress(theme, mc)
    local v = Leveling.view(core.get_update_time())
    kit.card("How far the guide is", function()
        if v.level then
            kit.text("You are level " .. v.level .. ". This part is for level " .. v.stage.from .. " to " .. v.stage.to .. ".", { color = theme.text })
            if v.class_note then kit.text(v.class_note .. ".", { muted = true }) end
            if v.passives then kit.kv("Passives", v.passives.done .. " of " .. v.passives.total .. ((v.left or 0) > 0 and ", " .. v.left .. " to spend" or "")) end
            if v.passives and (v.passives.loose or 0) > 0 then
                Parts.link(v.passives.loose .. " passives are not connected", "Open the passive tree to fix it", "tree", nil, { icon = "alert-triangle", color = theme.warning })
            end
            gem_rows(v)
            Parts.more("guide_gear", gear_label(v), function() gear_rows(v) end)
        else
            kit.text("Log in with a character to see its passives, gems and gear.", { muted = true })
        end
        Parts.more("guide_allowed", "Choose which gear it may use", function() allowed_gear(mc) end)
    end)
end

function P.draw(theme)
    local story = Bot.by_id.story
    local mc = Store.module("story")
    story.refresh(mc)
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            start_card(theme)
            guide_card(mc)
            play_card(mc)
        else
            progress_card(theme, story, mc)
            kit.reveal("guide_progress", mc.guide == true, function() guide_progress(theme, mc) end)
        end
    end)
    quest_card(story, mc)
end

return P
