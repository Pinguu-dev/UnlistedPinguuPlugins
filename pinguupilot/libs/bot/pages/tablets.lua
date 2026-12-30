local Bot = require("bot.init")
local Nav = require("nav")
local D = require("draw")
local Store = require("bot.store")
local Atlas = require("bot.atlas")
local Pictures = require("bot.pictures")
local Ways = require("bot.waystones")
local W = require("bot.widgets")
local Parts = require("bot.parts")
local Choices = require("bot.choices")
local King = require("bot.king")
local Rite = require("bot.rite")
local Stock = require("bot.tabletstock")
local RowList = require("rowlist")
local okEF, EF = pcall(require, "bot.expfarmer")
if not okEF then EF = nil end

local P = {}

local kit = require("kit")
local faded = D.faded

local TYPES = { "Any", "Breach", "Ritual", "Delirium", "Expedition", "Abyss", "Overseer", "Irradiated", "Temple" }
local PICTURES = {
    breach = "tablet_breach", ritual = "tablet_ritual", delirium = "tablet_delirium", expedition = "tablet_expedition",
    abyss = "tablet_abyss", overseer = "tablet_boss", temple = "tablet_temple",
}
local MANUAL = "Manual Map Clearer"
local FAITH = "Freedom of Faith"
local MAX_SLOTS = 4
local ROW_H, NOTE_H, LABEL_W = 54, 42, 150
local PLAN_MS = 2000

local ALL, RITUAL, BREACH, ABYSS, KING, EXPEDITION = "all", "ritual", "breach", "abyss", "king", "expedition"
local RULE_OF = { [Atlas.RITUAL_FARMER] = RITUAL, [Atlas.BREACH_FARMER] = BREACH, [Atlas.ABYSS_FARMER] = ABYSS, [King.NAME] = KING }
if EF then RULE_OF[EF.NAME] = EXPEDITION end

local SETS = {
    { title = "On the way", role = "way", list = "exp_way_tablets", own = "exp_way_own", detail = "Maps on the way to a Grand Expedition" },
    { title = "Grand Expedition", role = "grand", list = "exp_grand_tablets", own = "exp_grand_own", detail = "Also counts for logbook areas" },
}

local chosen, last_goal = nil, nil
local open_slot, open_set = nil, 1
local plan = { at = -math.huge }

local function names_of(text)
    local out = {}
    for name in tostring(text or ""):gmatch("[^,]+") do
        name = name:gsub("^%s+", ""):gsub("%s+$", "")
        if name ~= "" then out[#out + 1] = name end
    end
    return out
end

local function picture_of(t)
    if t.take == "unique" then
        local first = names_of(t.unique)[1]
        local found = first and Stock.find(first)
        return found and found.art or "tablet"
    end
    return PICTURES[tostring(t.type or ""):lower()] or "tablet"
end

local function mods_text(t)
    local with, without, wish = Choices.describe("tablet", t.contains), Choices.describe("tablet", t.blacklist), Choices.describe("tablet", t.wish)
    local parts = {}
    if with then parts[1] = "with " .. with end
    if wish then parts[#parts + 1] = "best with " .. wish end
    if without then parts[#parts + 1] = "without " .. without end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

local function kind_text(t)
    if t.take == "unique" then
        local names = names_of(t.unique)
        return #names > 0 and table.concat(names, " or ") or "No unique tablet chosen yet"
    end
    return t.type and t.type ~= "" and t.type ~= "Any" and t.type .. " tablet" or "Any tablet"
end

local function slot_text(t)
    local parts = { kind_text(t) }
    if t.take ~= "unique" then parts[2] = mods_text(t) end
    if t.optional == false then parts[#parts + 1] = "no map without it" end
    return table.concat(parts, ",  ")
end

local function filled(list)
    local n = 0
    for _, t in ipairs(list or {}) do
        if Ways.tablet_slot(t).enabled then n += 1 end
    end
    return n
end

local function filled_text(list)
    local n = filled(list)
    return n == 0 and "All slots are empty" or n .. " of " .. MAX_SLOTS .. (n == 1 and " slots is set" or " slots are set")
end

local function base_slots(dm, role)
    return Bot.by_id.device.slots(Bot.by_id.device.tablet_list(dm, role))
end

local function goal_base(dm, key)
    return Bot.by_id.device.own_slots(dm, key) or base_slots(dm)
end

local function cells(slots, wish)
    local out = {}
    for _, s in ipairs(slots) do
        if s.enabled and #out < MAX_SLOTS then
            local cell
            if s.from then
                cell = { title = kind_text(s.from), text = s.unique and "when you have one" or mods_text(s.from), picture = picture_of(s.from) }
            elseif s.contains == FAITH then
                cell = { title = FAITH, text = "when you have one", picture = "tablet_ritual" }
            else
                cell = { title = s.type .. " tablet", text = wish, picture = PICTURES[s.type:lower()] }
            end
            if s.optional == false then cell.text = "no map without it" end
            cell.text = cell.text or "any mods"
            out[#out + 1] = cell
        end
    end
    return out
end

local BUILD = {}

BUILD[ALL] = function(dm)
    if dm.strategy == MANUAL then return "You open the maps yourself, so the bot puts no tablets in.", {} end
    local why = "Your goal has no tablet rule of its own, so the rule \"All maps\" counts."
    if dm.strategy == Atlas.HIDEOUT_HUNTER then why = why .. " Player Hideouts themselves take no tablets." end
    return why, { { "Every map", cells(base_slots(dm)) } }
end

BUILD[RITUAL] = function(dm)
    if dm.ritual_tablets == false then return "Your goal is Ritual, but its own tablets are off. So the rule \"All maps\" counts.", { { "Every map", cells(base_slots(dm)) } } end
    local why = dm.ritual_tablet_own == true and "Your goal is Ritual and you chose its tablets yourself."
        or "Your goal is Ritual. A map without a Ritual gets a Ritual tablet, \"All maps\" fills the slots that are left."
    return why, {
        { "Normal maps", cells(Bot.by_id.device.ritual_slots(dm, goal_base(dm, "ritual_tablet"), "tablet")) },
        { "Ritual maps", cells(Bot.by_id.device.ritual_slots(dm, goal_base(dm, "ritual_tablet"), "ritual")) },
    }
end

BUILD[BREACH] = function(dm)
    if dm.breach_tablets == false then return "Your goal is Breach, but its own tablets are off. So the rule \"All maps\" counts.", { { "Every map", cells(base_slots(dm)) } } end
    local device, wish = Bot.by_id.device, "best for " .. tostring(dm.breach_tablet_for)
    local rows = { { dm.breach_hives == true and "Normal maps" or "Every map", cells(device.breach_slots(dm, goal_base(dm, "breach_tablet"), "breach"), wish) } }
    if dm.breach_hives == true then rows[2] = { "Hives", cells(device.breach_slots(dm, goal_base(dm, "breach_tablet"), "hive"), wish) } end
    return dm.breach_tablet_own == true and "Your goal is Breach and you chose its tablets yourself." or "Your goal is Breach. Its tablets go in first, \"All maps\" fills the slots that are left.", rows
end

BUILD[ABYSS] = function(dm)
    if dm.abyss_tablets == false then return "Your goal is Abyss, but its own tablets are off. So the rule \"All maps\" counts.", { { "Every map", cells(base_slots(dm)) } } end
    local slots = Bot.by_id.device.abyss_slots(dm, goal_base(dm, "abyss_tablet"))
    return dm.abyss_tablet_own == true and "Your goal is Abyss and you chose its tablets yourself." or "Your goal is Abyss. Its tablets go in first, \"All maps\" fills the slots that are left.", { { "Every map", cells(slots, "best for " .. tostring(dm.abyss_tablet_for)) } }
end

BUILD[KING] = function()
    local how = King.settings().tablet_own == true and "You chose its tablets yourself" or "It only uses its own tablets"
    return "Your goal is " .. King.NAME .. ". " .. how .. ", \"All maps\" rests. Maps on the way to a Ritual get none.", {
        { "Path and Ritual maps", cells(Bot.by_id.device.king_slots("rite"), "best Ritual mods") },
    }
end

BUILD[EXPEDITION] = function(dm)
    local rows, own = {}, 0
    for i, set in ipairs(SETS) do
        rows[i] = { set.title, cells(base_slots(dm, set.role)) }
        if dm[set.own] == true then own += 1 end
    end
    return "Your goal is Expedition. " .. (own == 2 and "Both kinds of maps have their own tablets." or own == 1 and "One kind of map has its own tablets, the other uses \"All maps\"." or "It has no tablets of its own yet, so the rule \"All maps\" counts."), rows
end

local function current_plan(dm, active)
    local now = core.get_update_time()
    if plan.dm ~= dm or plan.goal ~= dm.strategy or plan.changes ~= Store.changes or now - plan.at > PLAN_MS then
        plan = { dm = dm, goal = dm.strategy, changes = Store.changes, at = now }
        plan.why, plan.rows = BUILD[active](dm)
    end
    return plan
end

local function plan_row(theme, row)
    kit.canvas(nil, ROW_H, function(p)
        local w, h = p:size()
        p:text(0, h / 2 - 9, D.fit(p, row[1], LABEL_W - 10, { size = 13, font = "semibold" }), { size = 13, font = "semibold", color = theme.text })
        local gap = 8
        local each = (w - LABEL_W - gap * (MAX_SLOTS - 1)) / MAX_SLOTS
        for i = 1, MAX_SLOTS do
            local x, cell = LABEL_W + (i - 1) * (each + gap), row[2][i]
            p:rect(x, 0, each, h, { color = cell and faded(theme.accent, 24) or { 0, 0, 0, 40 }, rounding = 10, border = cell and faded(theme.accent, 110) or faded(theme.muted, 40), border_width = 1 })
            if cell then
                Pictures.draw(p, x + 9, 9, 36, cell.picture, "layers", theme.accent)
                p:text(x + 54, 10, D.fit(p, cell.title, each - 60, { size = 13, font = "semibold" }), { size = 13, font = "semibold", color = theme.text })
                p:text(x + 54, 29, D.fit(p, cell.text, each - 60, { size = 11 }), { size = 11, color = theme.muted })
            else
                p:text(x + each / 2, h / 2 - 8, "Stays empty", { size = 12, color = theme.muted, align = "center" })
            end
        end
    end)
end

local function stash_link(dm)
    local tabs, theme = dm.tablet_tabs or "", core.ui.theme()
    if tabs ~= "" then
        Parts.link("Taken from stash tab: " .. tabs, "Your inventory is used first. Choose the tabs on the Stash page", "stash")
    elseif dm.strategy == King.NAME then
        Parts.link("Taken from the stash tabs your loot goes to", "Choose fixed tablet tabs on the Stash page", "stash")
    else
        Parts.link("Only tablets from your inventory are used", "Choose a stash tab with tablets on the Stash page", "stash", nil, { icon = "alert-triangle", color = theme.warning })
    end
end

local function now_card(dm, theme, active)
    kit.card("What goes into the map device now?", function()
        local current = current_plan(dm, active)
        kit.text((Bot.story_on() and "Your play style is Story, this counts once you run maps. " or "") .. current.why)
        for _, row in ipairs(current.rows) do plan_row(theme, row) end
        if #current.rows > 0 then stash_link(dm) end
    end)
end

local function goal_text(on, own, count, kind)
    if not on then return "Off, uses All maps" end
    if own then return "Your own choice, " .. filled(own) .. " of " .. MAX_SLOTS .. " slots" end
    return "Up to " .. count .. " " .. kind .. (count == 1 and " tablet" or " tablets")
end

local RULES = {
    { id = ALL, title = "All maps", picture = "tablet", text = function(dm) return filled_text(dm.tablets) end },
    { id = RITUAL, title = "Ritual", picture = "tablet_ritual", text = function(dm) return goal_text(dm.ritual_tablets ~= false, dm.ritual_tablet_own and dm.ritual_tablet_slots, 1, "Ritual") end },
    { id = BREACH, title = "Breach", picture = "tablet_breach", text = function(dm) return goal_text(dm.breach_tablets ~= false, dm.breach_tablet_own and dm.breach_tablet_slots, dm.breach_tablet_count or 3, "Breach") end },
    { id = ABYSS, title = "Abyss", picture = "tablet_abyss", text = function(dm) return goal_text(dm.abyss_tablets ~= false, dm.abyss_tablet_own and dm.abyss_tablet_slots, dm.abyss_tablet_count or 3, "Abyss") end },
    { id = KING, title = King.NAME, picture = "ritual", text = function()
        local s = King.settings()
        if s.tablet_own == true then return "Your own choice, " .. filled(s.tablet_slots) .. " of " .. MAX_SLOTS .. " slots" end
        return s.faith == true and "Freedom of Faith and Ritual tablets" or "Ritual tablets"
    end },
}
if EF then
    RULES[#RULES + 1] = { id = EXPEDITION, title = "Expedition", picture = "tablet_expedition", text = function(dm)
        local way, grand = dm.exp_way_own == true, dm.exp_grand_own == true
        return way and grand and "Own tablets everywhere" or way and "Own tablets on the way" or grand and "Own tablets for Grand Expeditions" or "Uses All maps"
    end }
end

local OWN_SWITCH = { [RITUAL] = "ritual_tablets", [BREACH] = "breach_tablets", [ABYSS] = "abyss_tablets" }
local OWN_CHOICE = { [RITUAL] = "ritual_tablet_own", [BREACH] = "breach_tablet_own", [ABYSS] = "abyss_tablet_own" }

local function use_text(dm, active, id)
    if dm.strategy == MANUAL or Bot.story_on() then return nil end
    local switch = OWN_SWITCH[active]
    local own = active == KING or switch and dm[switch] ~= false or active == EXPEDITION and (dm.exp_way_own == true or dm.exp_grand_own == true)
    if id == active then return (own or id == ALL) and "In use now: " or "Your goal: " end
    if id ~= ALL or active == KING or active == EXPEDITION and dm.exp_way_own == true and dm.exp_grand_own == true then return nil end
    if own and OWN_CHOICE[active] and dm[OWN_CHOICE[active]] == true then return nil end
    return own and "Also in use: " or "In use now: "
end

local function rule_card(dm, theme, active)
    kit.card("Which rule do you want to change?", function()
        local tiles = {}
        for i, r in ipairs(RULES) do
            local use = use_text(dm, active, r.id)
            tiles[i] = { title = r.title, picture = r.picture, icon = "layers", text = (use or "") .. r.text(dm), text_color = use and theme.success, selected = r.id == chosen }
        end
        local clicked = Parts.tiles(tiles, { min = 300, height = 60 })
        if clicked then chosen, open_slot = RULES[clicked].id, nil end
    end)
end

local function pick(t, key, label, values, names, detail)
    kit.field(label, function()
        local index = table.find(values, t[key]) or 1
        local ch, i = kit.dropdown(label .. "##" .. key, names, index)
        if ch then
            t[key] = values[i]
            Store.touch()
        end
    end, { detail = detail })
end

local function must_note(must)
    if must and Store.cfg().movement.continuous == true then
        kit.text("\"Start by itself\" is on, so maps still run when your tablets are used up.", { muted = true })
    end
end

local function add_tabs(dm, tabs)
    local names, known = names_of(dm.tablet_tabs), {}
    for _, n in ipairs(names) do known[n:lower()] = true end
    for _, n in ipairs(tabs) do
        if not known[n:lower()] then names[#names + 1] = n end
    end
    dm.tablet_tabs = table.concat(names, ", ")
end

local function toggle_unique(dm, t, names, u, on)
    if on then
        for k, n in ipairs(names) do
            if n:lower() == u.name:lower() then
                table.remove(names, k)
                break
            end
        end
    else
        names[#names + 1] = u.name
        add_tabs(dm, u.tabs)
    end
    t.unique = table.concat(names, ", ")
    Store.touch()
end

local function pick_unique(dm, t)
    local names, picked, rows = names_of(t.unique), {}, {}
    for _, n in ipairs(names) do
        picked[n:lower()] = true
        if not Stock.find(n) then rows[#rows + 1] = { name = n, count = 0, tabs = {} } end
    end
    for _, u in ipairs(Stock.list()) do rows[#rows + 1] = u end
    if #rows == 0 then
        kit.text("Load your stash, then click the tablet you want.", { muted = true })
    else
        kit.text("Click what you want. With several it takes the first one it finds.", { muted = true })
    end
    for i, u in ipairs(rows) do
        local on = picked[u.name:lower()] == true
        local where = #u.tabs > 0 and table.concat(u.tabs, ", ") or "Inventory"
        local detail = u.count == 0 and "None found" or u.count .. "x   " .. where
        if kit.item("unique_" .. i, u.name, { image = u.art, icon = not u.art and W.icon("layers") or nil, detail = detail, selected = on }) then
            toggle_unique(dm, t, names, u, on)
        end
        if on and u.text and u.text ~= "" then kit.text(Rite.plain(u.text), { muted = true }) end
    end
    if Stock.loading() then
        kit.text(Stock.progress(), { muted = true })
    elseif kit.button(#Stock.list() > 0 and "Load my stash again" or "Load my stash", { kind = "secondary", icon = W.icon("refresh-cw") }) then
        Stock.load(core.get_update_time())
    end
    if Stock.note then kit.text(Stock.note, { muted = true }) end
end

local function type_field(t)
    local current = t.type and t.type ~= "" and t.type or "Any"
    local known = TYPES
    if not table.find(known, current) then
        known = table.clone(TYPES)
        known[#known + 1] = current
    end
    W.choice(t, "type", "Kind", known)
end

local COPIED = { "type", "contains", "wish", "blacklist", "optional", "roll", "regal" }

local function copy_button(list, t)
    if #list < 2 or not kit.button("Use this for every normal slot", { kind = "ghost", icon = W.icon("copy") }) then return end
    for _, other in ipairs(list) do
        if other ~= t and other.take ~= "unique" then
            for _, key in ipairs(COPIED) do other[key] = t[key] end
        end
    end
    Store.touch()
end

local function slot_body(dm, list, t)
    local theme = core.ui.theme()
    kit.field("Take", function()
        local ch, i = kit.segmented("take", { "Normal tablets", "Unique tablet" }, t.take == "unique" and 2 or 1)
        if ch then
            t.take = i == 2 and "unique" or nil
            Store.touch()
        end
    end)
    local unique = t.take == "unique"
    if unique then
        pick_unique(dm, t)
    else
        type_field(t)
        local only = t.type and t.type ~= "" and t.type ~= "Any" and t.type or nil
        Choices.pick(t, "wish", "Nice to have", "tablet", { placeholder = "Nothing special", only = only, detail = "These go first, the first mod counts most" })
        Choices.pick(t, "contains", "Must have", "tablet", { placeholder = "Anything", color = theme.success, only = only, detail = "Without all of these it stays in the stash" })
        Choices.pick(t, "blacklist", "Must not have", "tablet", { placeholder = "None", color = theme.error, only = only })
    end
    W.toggle(t, "optional", "Run the map without it", "When there is none left")
    must_note(t.optional == false)
    if unique then return end
    W.toggle(t, "roll", "Improve it with currency")
    kit.reveal("tablet_regal", t.roll ~= false, function()
        pick(t, "regal", "Use Regal Orbs", { "off", "match", "complete" }, { "Never", "When it already fits", "When one mod is missing" })
    end)
    copy_button(list, t)
end

local function slot_list(dm, key, owner)
    local list = (owner or dm)[key]
    kit.text("Switch a slot on, then click it to choose the tablet.", { muted = true })
    local rows = {}
    for i, t in ipairs(list) do
        rows[i] = {
            key = key .. i, title = "Slot " .. i, sub = t.enabled and slot_text(t) or "Stays empty", enabled = t.enabled == true,
            picture = picture_of(t), icon = "layers", fixed = true,
        }
    end
    local event = RowList.draw(key, rows, { open = open_slot, body = function(i) slot_body(dm, list, list[i]) end })
    if event then
        local changed
        open_slot, changed = RowList.apply(event, list, open_slot)
        if event.kind == "toggle" and event.value then open_slot = rows[event.index].key end
        if changed then Store.touch() end
    end
end

local function shared_link(dm, title)
    kit.space(4)
    Parts.link(title, filled_text(dm.tablets) .. ", click to change", "tablets", ALL, { icon = "layers" })
end

local function who_picks(dm, owner, key, use, automatic, note)
    local flag, slots = key .. "_own", key .. "_slots"
    local names = { "Automatic", "I choose" }
    if use then table.insert(names, 1, "Use All maps") end
    local first = #names - 1
    local mode = use and dm[use] == false and 1 or owner[flag] == true and first + 1 or first
    kit.field("Who picks the tablets?", function()
        local ch, i = kit.segmented(flag, names, mode)
        if not ch then return end
        mode, open_slot = i, nil
        if use then dm[use] = i > 1 end
        if i >= first then owner[flag] = i > first end
        Store.touch()
    end, { wide = true })
    kit.space(4)
    local all = kit.running()
    if all or mode == first then automatic() end
    if all or mode > first then
        slot_list(dm, slots, owner)
        if note then kit.text(note, { muted = true }) end
    end
    return mode - first
end

local function all_editor(dm)
    kit.card("Tablets for all maps", function() slot_list(dm, "tablets") end)
end

local function rest_from_all(dm, mode)
    if mode < 0 then shared_link(dm, "All slots come from All maps") elseif mode == 0 then shared_link(dm, "The other slots come from All maps") end
end

local function ritual_editor(dm)
    kit.card("Tablets for Ritual", function()
        local mode = who_picks(dm, dm, "ritual_tablet", "ritual_tablets", function()
            kit.text("Puts one Ritual tablet into maps that have no Ritual.", { muted = true })
            W.toggle(dm, "ritual_tablet_roll", "Improve it with currency")
        end)
        kit.reveal("ritual_natural", mode >= 0, function() W.toggle(dm, "ritual_tablet_natural", "Ritual tablets on Ritual maps too", "Off = saves them for the other maps") end)
        rest_from_all(dm, mode)
    end)
end

local function counted_editor(dm, key, kind, gains, extra)
    kit.card("Tablets for " .. kind, function()
        local mode = who_picks(dm, dm, key, key .. "s", function()
            W.number(dm, key .. "_count", "At most", { min = 1, max = MAX_SLOTS, unit = "tablets" })
            W.choice(dm, key .. "_for", "Best for", gains, "Tablets with these mods go first")
            W.toggle(dm, key .. "_must", "Never without a tablet", "Off = also runs maps when they are used up")
            must_note(dm[key .. "_must"] == true)
            W.toggle(dm, key .. "_roll", "Improve them with currency")
        end)
        if extra then extra(mode >= 0) end
        rest_from_all(dm, mode)
    end)
end

local function breach_editor(dm)
    counted_editor(dm, "breach_tablet", "Breach", Bot.by_id.device.BREACH_GAINS, function(on)
        kit.reveal("breach_hives", on and dm.breach_hives == true, function() W.toggle(dm, "breach_tablet_hive", "Also in Hives") end)
    end)
end

local function abyss_editor(dm)
    counted_editor(dm, "abyss_tablet", "Abyss", Bot.by_id.device.ABYSS_GAINS)
end

local function king_editor(dm)
    local s = King.settings()
    kit.card("Tablets for " .. King.NAME, function()
        who_picks(dm, s, "tablet", nil, function()
            W.toggle(s, "faith", "Use Freedom of Faith", "A unique tablet with unlimited rerolls")
            W.toggle(s, "tablet_must", "Never without a Ritual tablet", "Off = also runs the path when they are used up")
            must_note(s.tablet_must == true)
            kit.space(4)
            kit.text("The other slots take your Ritual tablets with the best mods. A map without its own Ritual always needs one.", { muted = true })
        end, "A map without its own Ritual always needs a Ritual tablet, whatever you choose.")
    end)
end

local function expedition_set(dm, set)
    W.toggle(dm, set.own, "Own tablets here", set.detail)
    kit.reveal(set.own, dm[set.own] == true, function()
        kit.space(4)
        slot_list(dm, set.list)
    end)
    if dm[set.own] ~= true then shared_link(dm, "Uses the tablets from All maps") end
end

local function expedition_editor(dm)
    kit.card("Tablets for Expedition", function()
        if kit.running() then
            for _, set in ipairs(SETS) do
                kit.section(set.title)
                expedition_set(dm, set)
            end
            return
        end
        local ch, i = kit.segmented("tablet_set", { SETS[1].title, SETS[2].title }, open_set)
        if ch then open_set, open_slot = i, nil end
        expedition_set(dm, SETS[open_set])
    end)
end

local EDITORS = { [ALL] = all_editor, [RITUAL] = ritual_editor, [BREACH] = breach_editor, [ABYSS] = abyss_editor, [KING] = king_editor, [EXPEDITION] = expedition_editor }

local function note(theme, icon, title, text, on)
    kit.canvas(nil, NOTE_H, function(p)
        local w = p:size()
        p:icon(2, 11, W.icon(icon) or "layers", { size = 18, color = on and theme.accent or theme.muted })
        p:text(34, 2, D.fit(p, title, w - 36, { size = 13, font = "semibold" }), { size = 13, font = "semibold", color = on and theme.accent or theme.text })
        p:text(34, 21, D.fit(p, text, w - 36, { size = 12 }), { size = 12, color = theme.muted })
    end)
end

local function help_card(theme, active)
    kit.card("Which rule counts?", function()
        note(theme, "map", "Any goal without its own rule", "Uses All maps.", active == ALL)
        note(theme, "layers", "Ritual, Breach and Abyss", "Their own first. Automatic fills up from All maps.", active == RITUAL or active == BREACH or active == ABYSS)
        note(theme, "crown", King.NAME, "Only its own tablets. All maps rests.", active == KING)
        note(theme, "compass", "Expedition", "All maps, until you give it its own.", active == EXPEDITION)
        kit.text("More mods on the waystone open more slots.", { muted = true })
    end)
end

local function craft_card(dm)
    kit.card("When a tablet is improved", function()
        pick(dm, "tablet_exalt", "Use Exalted Orbs", { "off", "matching", "potential" }, { "Never", "When it already fits", "When it could still fit" }, "Only for slots you let it improve")
    end)
end

function P.areas()
    local out = {}
    for i, r in ipairs(RULES) do
        out[i] = { name = "Tablets: " .. r.title, part = r.id, draw = function()
            local dm = Store.module("device")
            EDITORS[r.id](dm)
            if r.id == ALL then craft_card(dm) end
        end }
    end
    return out
end

function P.draw(theme)
    local dm = Store.module("device")
    local active = RULE_OF[dm.strategy] or ALL
    if last_goal ~= dm.strategy then last_goal, chosen, open_slot = dm.strategy, active, nil end
    local wanted = Nav.part("tablets")
    if wanted and EDITORS[wanted] then chosen, open_slot = wanted, nil end
    Stock.step(core.get_update_time())
    now_card(dm, theme, active)
    rule_card(dm, theme, active)
    kit.columns({ 3, 2 }, function(col)
        if col == 1 then
            EDITORS[chosen](dm)
            return
        end
        help_card(theme, active)
        craft_card(dm)
    end)
end

return P
