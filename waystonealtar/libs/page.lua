local Orbs = require("orbs")
local Art = require("art")
local new_stage = require("stage")
local boards = require("board")
local new_bar = require("bar")
local Skin = require("skin")
local fit = require("fit")

local kit = core.ui.kit
local NOTE_MS = 12000
local REGEX_MAX = 500
local CONFIRM_MS = 5000
local STAGE_HEIGHT = 560
local OPEN_MS = 180
local alpha = Skin.alpha

return function(Engine, Recipe, cfg, on_change, other, speed, save_speed)
    local Stage, Board, Bar = new_stage(Engine, Recipe), boards(Recipe), new_bar()
    local Page = {}
    local picked = nil
    local sure_at = nil
    local chance = false
    local matched, matched_of = false, nil
    local view, opened_at = 0, -math.huge

    local function open(n)
        view = view == n and 0 or n
        opened_at = core.get_update_time()
    end

    local function save()
        chance, matched = false, false
        on_change()
    end

    local function set(key, value)
        cfg[key] = value
        save()
    end

    local function goal_tiles()
        local th = Skin.theme()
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
        local th = Skin.theme()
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

    local function scoring()
        return Recipe.scores and cfg.score.on
    end

    local function points_box()
        if not Recipe.scores then return end
        local ch, on = kit.toggle("Rate with points", cfg.score.on)
        kit.tooltip("Adds up all bonuses instead of asking for a minimum of each. A normal finished waystone has about 100 points.")
        if ch and not Engine.run then
            cfg.score.on = on
            save()
        end
        if not cfg.score.on then return end
        number("Good from", "score_min", cfg.score.min, { min = 1, max = 400, step = 5, unit = "points" }, function(v)
            cfg.score.min = v
            save()
        end, "100 is an average one")
    end

    local function mod_wishes()
        local th = Skin.theme()
        points_box()
        kit.section(Recipe.counts_wishes and "Good mods" or "Must have")
        local n = 0
        for _, b in ipairs(Recipe.BONUSES) do
            local min = not scoring() and cfg.want_bonus[b.key]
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
        if kit.button("Done", { kind = "primary", icon = "check" }) then open(0) end
    end

    local function speed_box()
        kit.section("Speed")
        local ch, auto = kit.toggle("Automatic", speed.auto)
        kit.tooltip("Gets faster while every orb arrives and slows down when orbs have no effect or you get disconnected.")
        if ch and not Engine.run then
            speed.auto = auto
            save_speed()
        end
        if speed.auto then
            kit.text("Right now up to " .. math.floor(speed.learned + 0.5) .. " orbs per second.", { muted = true })
        else
            number("Orbs per second", "speed_rate", speed.rate, { min = 5, max = 60, step = 5 }, function(v)
                speed.rate = v
                save_speed()
            end, "At most, the server may be slower")
        end
    end

    local function limits()
        kit.columns({ 1, 1, 1 }, function(i)
            if i == 3 then
                speed_box()
            elseif i == 1 then
                kit.section("Second chances")
                if Recipe.careful then
                    local ch, careful = kit.toggle("Careful start", cfg.careful)
                    kit.tooltip("Starts magic and keeps going with Regal and Exalted when a good mod shows up. Otherwise Alchemy starts over.")
                    if ch and not Engine.run then set("careful", careful) end
                end
                local ch, on = kit.toggle("Chaos misses", cfg.chaos)
                kit.tooltip("Uses Chaos Orbs on waystones or tablets that miss your mods.")
                if ch and not Engine.run then set("chaos", on) end
                kit.reveal("chaos", cfg.chaos, function()
                    number("Chaos per " .. Recipe.one, "chaos_max", cfg.chaos_max, { min = 1, max = 50 }, function(n) set("chaos_max", n) end, "Each swaps one random mod")
                end)
                if Recipe.blind and cfg.goal == "corrupt" then
                    if cfg.chaos then
                        kit.text("Still a miss after that? It gets corrupted anyway.", { muted = true })
                    else
                        local ch, blind = kit.toggle("Corrupt first", cfg.blind)
                        kit.tooltip("Fills every waystone to 6 mods and corrupts it right away, even when your mods are missing. Only the result is checked.")
                        if ch and not Engine.run then set("blind", blind) end
                    end
                end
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
        local th = Skin.theme()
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
            local th = Skin.theme()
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

    local function press_start()
        local now = core.get_update_time()
        if cfg.goal == "corrupt" and not (sure_at and now - sure_at < CONFIRM_MS) then
            sure_at = now
        else
            sure_at = nil
            Engine.start()
        end
    end

    local function actions()
        if Engine.run or Engine.scan then return { { label = "Stop", kind = "danger", icon = "x", run = Engine.stop } } end
        if other.busy() then return {} end
        if not Engine.ready or not Engine.open then return { { label = "Load my " .. Recipe.many, kind = "primary", icon = "download", run = Engine.load } } end
        local n, to_sort = Engine.count.roll, Engine.count.sort
        local asking = sure_at and core.get_update_time() - sure_at < CONFIRM_MS
        local list = {}
        if n > 0 then
            list[1] = { label = asking and "Yes, corrupt them" or "Roll " .. n .. " " .. (n == 1 and Recipe.one or Recipe.many), kind = asking and "danger" or "primary", icon = asking and "circle-alert" or "sparkles", run = press_start }
        end
        if to_sort > 0 and not asking then list[#list + 1] = { label = "Move " .. to_sort, kind = n == 0 and "primary" or "secondary", icon = "package", run = Engine.sort } end
        list[#list + 1] = { label = "", kind = "secondary", icon = "refresh-cw", run = Engine.load }
        return list
    end

    local function status(w)
        local now = core.get_update_time()
        local run, scan, note = Engine.run, Engine.scan, Engine.note
        if run or scan then return (run or scan).text end
        if other.busy() then return "The other tab is still working." end
        if sure_at and now - sure_at < CONFIRM_MS then return "Corrupted " .. Recipe.many .. " can never be changed again.", "warning" end
        if note and now - note.at < NOTE_MS then return note.text, note.kind end
        local short = Engine.short_of()
        if short and Engine.count.roll > 0 then return "You may run out of " .. short.name .. ".", "warning" end
        if not w then return Engine.ready and "Nothing matches what you picked above." or Recipe.closed_text end
        return w.status == "roll" and "Next: " .. Orbs.ORB[w.orb].name or w.status == "aside" and "Set aside: " .. w.why or w.status == "done" and "Ready: " .. w.why or "Reading"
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
        local good, never = count_of(cfg.want_mods) + (scoring() and 0 or count_of(cfg.want_bonus)), count_of(cfg.banned)
        local parts = {}
        local points = scoring() and "From " .. cfg.score.min .. " points"
        if points and good > 0 then parts[1] = good .. " must have" end
        if never > 0 then parts[#parts + 1] = never .. " never" end
        if cfg.regex ~= "" then
            local broken = Recipe.regex_error(cfg) ~= nil
            parts[#parts + 1] = broken and "regex has an error" or "regex on"
            return { title = points or good > 0 and good .. " wanted" or "By regex", text = table.concat(parts, ", "), warn = broken }
        end
        if chance == false then chance = Recipe.chance(cfg) end
        if chance then parts[#parts + 1] = chance < 0.001 and "almost impossible" or "about " .. (chance < 0.1 and string.format("%.1f", chance * 100) or math.floor(chance * 100 + 0.5)) .. " % match" end
        return { title = points or good > 0 and good .. " wanted" or "Anything goes", text = #parts > 0 and table.concat(parts, ", ") or "Click to choose mods", warn = chance and chance < 0.001 }
    end

    local function sort_step()
        local s = cfg.sort
        if not s.on or not s.good and not s.bad then return { title = "Leave them there", text = "Click to sort into tabs" } end
        return { title = "Sort into tabs", text = (s.good and "Good: " .. s.good.name or "") .. (s.good and s.bad and ",  " or "") .. (s.bad and "Misses: " .. s.bad.name or "") }
    end

    local function steps()
        local goal = Recipe.goal(cfg.goal)
        local names, none = group_names()
        local mods, sorting = mods_step(), sort_step()
        local list = {
            { label = "Goal", icon = "target", title = goal.title, text = cfg.chaos and "with Chaos" or "" },
            { label = Recipe.group_title, icon = "layers", title = names, text = Engine.ready and #Engine.items .. " " .. Recipe.many or "Not loaded yet", warn = none },
            { label = "Mods", icon = "filter", title = mods.title, text = mods.text, warn = mods.warn },
            { label = "When finished", icon = "package", title = sorting.title, text = sorting.text },
        }
        local hit = Bar.draw(list, view, Engine.run ~= nil)
        if hit then open(hit) end
    end

    local function dismiss()
        Engine.last = nil
    end

    local function stage(w, compact)
        local text, tone = status(w)
        local v = {
            item = w, cfg = cfg, compact = compact, text = text, tone = tone, open = open, dismiss = dismiss, actions = actions(), pace = Engine.speed_now(), last = not Engine.run and not Engine.scan and Engine.last or nil,
            gates = { good = gate("good", "Good", "done"), bad = gate("bad", "Misses", "aside") },
        }
        kit.canvas(nil, STAGE_HEIGHT, function(p) Stage.draw(p, v) end)
    end

    local function queue_card(current)
        local c = Engine.count
        kit.card(Recipe.many:gsub("^%l", string.upper), function()
            if #Engine.items == 0 then
                kit.empty("map", Engine.ready and "None of these" or "Not loaded yet")
                return
            end
            kit.text(c.roll .. " to roll,  " .. c.done .. " ready,  " .. c.aside .. " set aside", { muted = true })
            local th = Skin.theme()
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
                elseif Engine.run and Engine.run.open[w.key] then
                    detail, icon, color = "Rolling", "sparkles", th.accent
                elseif #w.mods == 0 then
                    detail = w.identified and "Plain" or "Unidentified"
                end
                if w.points and w.status ~= "aside" and #w.mods > 0 then detail = w.points .. " points,  " .. detail end
                return { title = w.title, detail = detail, icon = icon, icon_color = color }
            end, { selected = selected, fill = true, rows = 10 })
            if hit then picked = Engine.items[hit].key end
            back()
        end)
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
        if view == 0 then return stage(current, false) end
        local t = Skin.theme().reduce_motion and 1 or math.min(1, (core.get_update_time() - opened_at) / OPEN_MS)
        local share = 40 + 22 * (1 - (1 - t) ^ 3)
        kit.columns({ 100 - share, share }, function(i)
            if i == 1 then
                stage(current, true)
            elseif view == 1 then
                goal_card()
            elseif view == 2 then
                groups_card()
            elseif view == 4 then
                sort_card()
            else
                queue_card(current)
            end
        end)
    end

    return Page
end
