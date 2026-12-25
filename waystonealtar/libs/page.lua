local Orbs = require("orbs")
local Art = require("art")
local altars = require("altar")
local boards = require("board")
local new_steps = require("steps")
local Skin = require("skin")
local fit = require("fit")

local kit = core.ui.kit
local NOTE_MS = 12000
local REGEX_MAX = 500
local CONFIRM_MS = 5000
local ALTAR_HEIGHT = 420
local alpha = Skin.alpha

return function(Engine, Recipe, cfg, on_change, other)
    local Altar, Board, Steps = altars(Engine, Recipe), boards(Recipe), new_steps(fit)
    local Page = {}
    local picked = nil
    local sure_at = nil
    local chance = false
    local matched, matched_of = false, nil
    local view = 0

    local function save()
        chance, matched = false, false
        on_change()
    end

    local function set(key, value)
        cfg[key] = value
        save()
    end

    local function goal_tiles()
        local th = core.ui.theme()
        local h, gap, size = 150, 12, 54
        kit.canvas(nil, h, function(p)
            local w = (p:size() - gap * (#Recipe.GOALS - 1)) / #Recipe.GOALS
            local time = th.reduce_motion and 0 or p:time()
            for i, g in ipairs(Recipe.GOALS) do
                local x = (i - 1) * (w + gap)
                local on = cfg.goal == g.key
                local over, clicked = p:hit(x, 0, w, h)
                Skin.tile(p, x, 0, w, h, on, over, 12)
                if on then p:circle(x + w / 2, 50, 62, { color = alpha(th.accent, 50), edge = alpha(th.accent, 0) }) end
                local start = x + w / 2 - (#g.orbs * size + (#g.orbs - 1) * 8) / 2
                for n, key in ipairs(g.orbs) do
                    local path = Art.base(Orbs.ORB[key].id)
                    local bob = on and math.sin(time * 1.8 + n) * 3 or 0
                    if path then p:image(start + (n - 1) * (size + 8), 22 + bob, path, { width = size, height = size }) end
                end
                p:text(x + w / 2, 92, fit(p, g.title, w - 20, { size = 17, font = "semibold" }), { size = 17, font = "semibold", align = "center", color = th.text })
                p:text(x + w / 2, 118, fit(p, g.text, w - 20, { size = 12 }), { size = 12, align = "center", color = th.muted })
                if clicked and not on and not Engine.run then set("goal", g.key) end
            end
        end)
    end

    local function group_tiles()
        local th = core.ui.theme()
        local groups, cols = Recipe.groups(), Recipe.group_columns
        local h, gap = 104, 10
        local chosen = cfg[Recipe.group_key]
        kit.canvas(nil, math.ceil(#groups / cols) * (h + gap) - gap, function(p)
            local cw = (p:size() - gap * (cols - 1)) / cols
            for i, g in ipairs(groups) do
                local x, y = ((i - 1) % cols) * (cw + gap), (i - 1) // cols * (h + gap)
                local n = Engine.groups[g.key] or 0
                local on = chosen[g.key] == true
                local over, clicked = p:hit(x, y, cw, h)
                Skin.tile(p, x, y, cw, h, on, over, 10)
                if on then p:circle(x + cw / 2, y + 40, 44, { color = alpha(th.accent, 50), edge = alpha(th.accent, 0) }) end
                local path = Art.base(g.base)
                if path then p:image(x + cw / 2 - 28, y + 10, path, { width = 56, height = 56, tint = { 255, 255, 255, on and 255 or over and 200 or 110 } }) end
                p:text(x + cw / 2, y + 74, fit(p, g.label, cw - 10, { size = 15, font = "semibold" }), { size = 15, font = "semibold", align = "center", color = on and th.text or th.muted })
                if n > 0 then
                    local label = "x" .. n
                    local lw = p:measure(label, { size = 11, font = "semibold" }) + 12
                    p:rect(x + cw - lw - 6, y + 6, lw, 18, { color = on and th.accent or alpha(th.muted, 60), rounding = 9 })
                    p:text(x + cw - lw / 2 - 6, y + 8, label, { size = 11, font = "semibold", align = "center", color = on and th.ink or th.text })
                end
                if clicked and not Engine.run then
                    chosen[g.key] = not on or nil
                    save()
                end
            end
        end)
    end

    local function number(label, id, value, opts, apply, detail)
        kit.field(label, function()
            local ch, v = kit.number(id, value, opts)
            if ch and not Engine.run then apply(v) end
        end, detail and { detail = detail } or nil)
    end

    local function chips_of(id, table_key, color)
        local labels, stems = {}, {}
        for _, m in ipairs(Recipe.MODS) do
            if cfg[table_key][m[1]] then labels[#labels + 1], stems[#stems + 1] = m[2], m[1] end
        end
        local gone = kit.chips(id, labels, { color = color, removable = Engine.run == nil })
        if gone and not Engine.run then
            cfg[table_key][stems[gone]] = nil
            save()
        end
        return #labels
    end

    local function mod_wishes()
        local th = core.ui.theme()
        kit.section(Recipe.counts_wishes and "Good mods" or "Must have")
        local n = 0
        for _, b in ipairs(Recipe.BONUSES) do
            local min = cfg.want_bonus[b.key]
            if min then
                n += 1
                number(b.short .. " at least", "want_" .. b.key, min, { min = 1, max = 300, step = 5, unit = "%" }, function(v)
                    cfg.want_bonus[b.key] = v
                    save()
                end)
            end
        end
        local mods = chips_of("wanted", "want_mods", th.success)
        n += mods
        if Recipe.counts_wishes and mods > 0 then
            number("At least", "want_count", cfg.want_count, { min = 1, max = Recipe.side * 2, unit = "of them" }, function(v) set("want_count", v) end)
        end
        if n == 0 then kit.text("Tick what you want in the list.", { muted = true }) end
        kit.space(6)
        kit.section(Recipe.banned_title)
        if chips_of("banned", "banned", th.error) == 0 then kit.text("Cross out what you never want.", { muted = true }) end
    end

    local function regex_box()
        kit.section("Regex")
        local ch, text = kit.input("regex", cfg.regex, { hint = Recipe.regex_hint, reserve = 44 })
        if ch and not Engine.run then set("regex", text) end
        kit.tooltip("Works like the search in the stash. Every part in quotes has to match a line. ^ is the start and $ the end of a line, | means or, ! means not.")
        kit.same_line()
        if cfg.regex ~= "" then
            if kit.button("", { kind = "ghost", icon = "x" }) and not Engine.run then set("regex", "") end
            kit.tooltip("Remove the regex")
        else
            if kit.button("", { kind = "ghost", icon = "copy" }) and not Engine.run then
                local clip = core.imgui.get_clipboard_text()
                clip = type(clip) == "string" and clip:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "") or ""
                if clip == "" or #clip > REGEX_MAX then
                    Engine.note = { kind = "warning", text = clip == "" and "The clipboard is empty. Copy your regex first." or "The clipboard text is too long for a regex.", at = core.get_update_time() }
                else
                    set("regex", clip)
                end
            end
            kit.tooltip("Paste from the clipboard")
        end
        if cfg.regex == "" then return end
        local problem = Recipe.regex_error(cfg)
        if problem then
            kit.callout("error", problem)
            return
        end
        if matched == false then
            matched = 0
            for _, w in ipairs(Engine.items) do
                if Recipe.matches(w, cfg) then matched += 1 end
            end
            matched_of = Engine.items
        end
        if Engine.items ~= matched_of then matched = false end
        if Engine.ready then kit.text((matched or 0) .. " of " .. #Engine.items .. " match right now.", { muted = true }) end
    end

    local function chance_line()
        if cfg.regex ~= "" then return end
        if chance == false then chance = Recipe.chance(cfg) end
        if not chance then return end
        kit.space(4)
        if chance < 0.001 then
            kit.text("Almost no " .. Recipe.one .. " can match all of this.", { color = core.ui.theme().warning })
        else
            local percent = chance < 0.1 and string.format("%.1f", chance * 100) or string.format("%d", math.floor(chance * 100 + 0.5))
            kit.text("About " .. percent .. " % of plain " .. Recipe.many .. " will match" .. (cfg.chaos and ", more with Chaos." or "."), { muted = true })
        end
    end

    local function back()
        kit.space(10)
        if kit.button("Back to the altar", { kind = "primary", icon = "check" }) then view = 0 end
    end

    local function limits()
        kit.columns({ 1, 1 }, function(i)
            if i == 1 then
                kit.section("Second chances")
                if Recipe.careful then
                    local ch, careful = kit.toggle("Careful start", cfg.careful)
                    kit.tooltip("Starts magic and keeps going with Regal and Exalted when a good mod shows up. Otherwise Alchemy starts over.")
                    if ch and not Engine.run then set("careful", careful) end
                end
                local ch, on = kit.toggle("Fix misses with Chaos Orbs", cfg.chaos)
                if ch and not Engine.run then set("chaos", on) end
                kit.reveal("chaos", cfg.chaos, function()
                    number("Chaos per " .. Recipe.one, "chaos_max", cfg.chaos_max, { min = 1, max = 50 }, function(n) set("chaos_max", n) end, "Each swaps one random mod")
                end)
            else
                kit.section("Limits per run")
                for _, key in ipairs(Recipe.limits) do
                    number(Orbs.ORB[key].short, "cap_" .. key, cfg.caps[key] or 0, { min = 0, max = 10000, step = 10 }, function(n)
                        cfg.caps[key] = n
                        save()
                    end, (cfg.caps[key] or 0) == 0 and "No limit" or nil)
                end
            end
        end)
    end

    local function goal_card()
        kit.card("What do you want?", function()
            goal_tiles()
            kit.space(12)
            limits()
            back()
        end)
    end

    local function groups_card()
        kit.card("Which " .. Recipe.many .. "?", function()
            group_tiles()
            kit.space(8)
            local fill, clear = kit.button("Pick all", { kind = "ghost", icon = "check" }), nil
            kit.same_line()
            clear = kit.button("Pick none", { kind = "ghost", icon = "x" })
            if (fill or clear) and not Engine.run then
                for _, g in ipairs(Recipe.groups()) do cfg[Recipe.group_key][g.key] = fill or nil end
                save()
            end
            back()
        end)
    end

    local function mods_card()
        kit.card("Your mods", function()
            mod_wishes()
            kit.space(6)
            regex_box()
            chance_line()
            back()
        end)
    end

    local function sort_target(key, label, color, icon)
        local th = core.ui.theme()
        local names = { "Leave them there" }
        for _, t in ipairs(Engine.tabs) do names[#names + 1] = t.name end
        local choice = cfg.sort[key]
        local i = choice and Engine.tab_index(choice)
        kit.canvas(nil, 150, function(p)
            local w, h = p:size()
            local time = th.reduce_motion and 0 or p:time()
            local x, y = w / 2, 58
            p:rect(0, 0, w, h, { gradient = { alpha(color, 34), alpha(th.raised, 150) }, vertical = true, rounding = 12, border = alpha(color, choice and 190 or 60), border_width = 1 })
            p:circle(x, y, 70, { color = alpha(color, choice and 90 or 30), edge = alpha(color, 0) })
            p:circle(x, y, 34, { color = th.ink, border = alpha(color, choice and 240 or 110), border_width = 2 })
            for n = 0, 2 do
                local a = time * (choice and 1.6 or 0.3) + n * math.pi * 2 / 3
                p:arc(x, y, 41, a, a + 1.1, { thickness = 2, color = alpha(color, choice and 190 or 70) })
            end
            p:icon(x - 13, y - 13, icon, { size = 26, color = color })
            p:text(x, 110, label, { size = 16, font = "semibold", align = "center", color = th.text })
            p:text(x, 131, fit(p, choice and "go to " .. choice.name or "stay where they are", w - 20, { size = 12 }), { size = 12, align = "center", color = th.muted })
        end)
        kit.space(6)
        local ch, n = kit.dropdown("sort_" .. key, names, choice and (i and i + 1 or 0) or 1, { search = false, placeholder = choice and choice.name or nil, width = kit.width() })
        if ch and not Engine.run then
            local t = Engine.tabs[n - 1]
            cfg.sort[key] = t and { record = t.record, name = t.name } or false
            save()
        end
        if choice and #Engine.tabs > 0 and not i then kit.text("This tab is gone. Pick another one.", { color = th.warning }) end
    end

    local function sort_card()
        kit.card("When finished", function()
            local th = core.ui.theme()
            local ch, on = kit.toggle("Move every " .. Recipe.one .. " to a tab", cfg.sort.on)
            kit.tooltip("Happens right after rolling. Rolled ones already in these tabs are never touched again.")
            if ch and not Engine.run then
                cfg.sort.on = on
                save()
            end
            kit.space(8)
            kit.reveal("sorting", cfg.sort.on, function()
                kit.columns({ 1, 1 }, function(i)
                    if i == 1 then sort_target("bad", "Misses", th.error, "x") else sort_target("good", "Good ones", th.success, "check") end
                end)
                if #Engine.tabs == 0 then kit.text("Open your stash once so your tabs show up here.", { muted = true }) end
            end)
            back()
        end)
    end

    local function start_button()
        local n = Engine.count.roll
        local label = n == 0 and "Nothing to roll" or "Roll " .. n .. " " .. (n == 1 and Recipe.one or Recipe.many)
        local now = core.get_update_time()
        local asking = sure_at and now - sure_at < CONFIRM_MS
        if asking then label = "Yes, corrupt them" end
        if kit.button(label, { kind = n == 0 and "secondary" or asking and "danger" or "primary", icon = asking and "circle-alert" or "sparkles" }) and n > 0 then
            if cfg.goal == "corrupt" and not asking then
                sure_at = now
            else
                sure_at = nil
                Engine.start()
            end
        end
        local to_sort = Engine.count.sort
        if to_sort > 0 and not asking then
            kit.same_line()
            if kit.button("Move " .. to_sort, { kind = n == 0 and "primary" or "secondary", icon = "download" }) then Engine.sort() end
            kit.tooltip("Moves the " .. Recipe.many .. " that are already rolled to your tabs, without using orbs")
        end
        kit.same_line()
        if kit.button("", { kind = "ghost", icon = "refresh-cw" }) then Engine.load() end
        kit.tooltip("Read the stash again")
        kit.same_line()
        local short = Engine.short_of()
        if asking then
            kit.text("Corrupted " .. Recipe.many .. " can never be changed again.", { color = core.ui.theme().warning })
        elseif short and n > 0 then
            kit.text("You may run out of " .. short.name .. ".", { color = core.ui.theme().warning })
        end
    end

    local function controls()
        local run, scan = Engine.run, Engine.scan
        if run or scan then
            if kit.button("Stop", { kind = "danger", icon = "x" }) then Engine.stop() end
            kit.same_line()
            kit.text((run or scan).text, { muted = true })
            if run then
                kit.space(4)
                kit.meter((run.done + run.aside) / math.max(1, run.total))
            end
        elseif other.busy() then
            kit.text("The other tab is still working.", { muted = true })
        elseif Engine.ready and Engine.open then
            start_button()
        elseif kit.button("Load my " .. Recipe.many, { kind = "primary", icon = "download" }) then
            Engine.load()
        end
    end

    local function gate(key, label, status)
        local choice = cfg.sort.on and cfg.sort[key]
        return { label = label, count = Engine.count[status] + Engine.moved[status], tab = choice and choice.name or nil }
    end

    local function group_names()
        local names, first, last = {}, nil, nil
        local groups = Recipe.groups()
        for i, g in ipairs(groups) do
            if cfg[Recipe.group_key][g.key] then
                names[#names + 1] = g.label
                first, last = first or i, i
            end
        end
        if #names == 0 then return "Nothing picked", true end
        if #names == #groups then return "All " .. Recipe.group_title:lower() end
        if Recipe.group_ranges and #names > 2 and last - first + 1 == #names then return groups[first].label .. " to " .. groups[last].label end
        if #names > 3 then return #names .. " " .. Recipe.group_title:lower() end
        return table.concat(names, ", ")
    end

    local function count_of(t)
        local n = 0
        for _ in pairs(t) do n += 1 end
        return n
    end

    local function mods_step()
        local good, never = count_of(cfg.want_mods) + count_of(cfg.want_bonus), count_of(cfg.banned)
        local parts = {}
        if never > 0 then parts[#parts + 1] = never .. " never" end
        if cfg.regex ~= "" then
            local broken = Recipe.regex_error(cfg) ~= nil
            parts[#parts + 1] = broken and "regex has an error" or "regex on"
            return { title = good > 0 and good .. " wanted" or "By regex", text = table.concat(parts, ", "), warn = broken }
        end
        if chance == false then chance = Recipe.chance(cfg) end
        if chance then parts[#parts + 1] = chance < 0.001 and "almost impossible" or "about " .. (chance < 0.1 and string.format("%.1f", chance * 100) or math.floor(chance * 100 + 0.5)) .. " % match" end
        return { title = good > 0 and good .. " wanted" or "Anything goes", text = #parts > 0 and table.concat(parts, ", ") or "Click to choose mods", warn = chance and chance < 0.001 }
    end

    local function sort_step()
        local s = cfg.sort
        if not s.on or not s.good and not s.bad then return { title = "Leave them there", text = "Click to sort into tabs" } end
        return { title = "Sort into tabs", text = (s.good and "Good: " .. s.good.name or "") .. (s.good and s.bad and ",  " or "") .. (s.bad and "Misses: " .. s.bad.name or "") }
    end

    local function steps()
        local goal = Recipe.goal(cfg.goal)
        local images = {}
        for _, key in ipairs(goal.orbs) do images[#images + 1] = Orbs.ORB[key].id end
        if cfg.chaos then images[#images + 1] = Orbs.ORB.chaos.id end
        local names, none = group_names()
        local mods, sorting = mods_step(), sort_step()
        local list = {
            { label = "Goal", icon = "target", title = goal.title, text = goal.text, images = images },
            { label = Recipe.group_title, icon = "layers", title = names, text = Engine.ready and #Engine.items .. " " .. Recipe.many or "Not loaded yet", warn = none },
            { label = "Mods", icon = "filter", title = mods.title, text = mods.text, warn = mods.warn },
            { label = "When finished", icon = "package", title = sorting.title, text = sorting.text },
        }
        local hit = Steps.draw(list, view, Engine.run ~= nil)
        if hit then view = view == hit and 0 or hit end
    end

    local function altar_card(w)
        kit.card("", function()
            local gates = { good = gate("good", "Good", "done"), bad = gate("bad", "Misses", "aside") }
            kit.canvas(nil, ALTAR_HEIGHT, function(p) Altar.draw(p, w, cfg, gates) end)
            local note = Engine.note
            kit.space(6)
            if note and core.get_update_time() - note.at < NOTE_MS and not Engine.run then
                kit.callout(note.kind, note.text)
            elseif w then
                local text = w.status == "roll" and "Next: " .. Orbs.ORB[w.orb].name or w.status == "aside" and "Set aside: " .. w.why or w.status == "done" and "Ready: " .. w.why or "Reading"
                kit.text(text, { muted = true })
            else
                kit.text(Engine.ready and "Nothing matches what you picked above." or Recipe.closed_text, { muted = true })
            end
            kit.space(6)
            controls()
        end)
    end

    local function orbs_card()
        kit.card("Orbs", function()
            local th = core.ui.theme()
            local spending = Engine.run ~= nil or next(Engine.spent) ~= nil
            local shown = {}
            for _, o in ipairs(Orbs.LIST) do
                if (Engine.need[o.key] or 0) > 0 or (Engine.spent[o.key] or 0) > 0 or (Engine.stock[o.key] or 0) > 0 and o.key ~= "wisdom" then shown[#shown + 1] = o end
            end
            if #shown == 0 then
                kit.empty("coins", "No orbs read yet")
                return
            end
            kit.canvas(nil, #shown * 34, function(p)
                local w = p:size()
                for i, o in ipairs(shown) do
                    local y = (i - 1) * 34
                    local have, need = Engine.stock[o.key] or 0, Engine.need[o.key] or 0
                    local path = Art.base(o.id)
                    if path then p:image(0, y + 2, path, { width = 28, height = 28 }) end
                    p:text(38, y + 8, o.short, { size = 13, font = "medium", color = th.text })
                    local right = have .. " owned"
                    if spending and (Engine.spent[o.key] or 0) > 0 then right = Engine.spent[o.key] .. " used, " .. have .. " left" elseif need > 0 then right = "up to " .. need .. " of " .. have end
                    p:text(w, y + 8, right, { size = 13, align = "right", color = need > have and th.warning or th.text2 })
                end
            end)
        end)
    end

    local function queue_card(current)
        local c = Engine.count
        kit.card(Recipe.many:gsub("^%l", string.upper), function()
            if #Engine.items == 0 then
                kit.empty("map", Engine.ready and "None of these" or "Not loaded yet")
                return
            end
            kit.text(c.roll .. " to roll,  " .. c.done .. " ready,  " .. c.aside .. " set aside", { muted = true })
            local th = core.ui.theme()
            local selected = nil
            for i, w in ipairs(Engine.items) do
                if current and w.key == current.key then selected = i end
            end
            local hit = kit.list("queue", #Engine.items, function(i)
                local w = Engine.items[i]
                local detail, icon, color = #w.mods .. " mods", "clock", th.muted
                if w.status == "done" then
                    detail, icon, color = w.why, "circle-check", th.success
                elseif w.status == "aside" then
                    detail, icon, color = w.why, "circle-alert", th.warning
                elseif Engine.run and Engine.run.current == w.key then
                    detail, icon, color = "Rolling", "sparkles", th.accent
                elseif #w.mods == 0 then
                    detail = w.identified and "Plain" or "Unidentified"
                end
                return { title = w.title, detail = detail, icon = icon, icon_color = color }
            end, { selected = selected, fill = true, rows = 8 })
            if hit then picked = Engine.items[hit].key end
        end)
    end

    local function side_cards(current)
        orbs_card()
        queue_card(current)
    end

    function Page.draw()
        local run = Engine.run
        local current = run and run.current and Engine.find(run.current) or not run and picked and Engine.find(picked) or nil
        if run and current then picked = current.key end
        if run and run.move then current = run.move.item end
        current = current or picked and Engine.find(picked) or Engine.items[1]
        steps()
        kit.space(10)
        if view == 3 then
            kit.columns({ 73, 27 }, function(i)
                if i == 1 then
                    kit.card("Choose mods", function() Board.draw(cfg, save, Engine.run ~= nil) end)
                else
                    mods_card()
                end
            end)
            return
        end
        kit.columns({ 73, 27 }, function(i)
            if i == 2 then
                side_cards(current)
            elseif view == 1 then
                goal_card()
            elseif view == 2 then
                groups_card()
            elseif view == 4 then
                sort_card()
            else
                altar_card(current)
            end
        end)
    end

    return Page
end
