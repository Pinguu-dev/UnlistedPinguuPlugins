local Orbs = require("orbs")
local Art = require("art")
local altars = require("altar")
local boards = require("board")

local kit = core.ui.kit
local NOTE_MS = 12000
local REGEX_MAX = 500
local CONFIRM_MS = 5000
local ALTAR_HEIGHT = 400
local GOLD = { 201, 164, 92, 255 }

local function alpha(c, a)
    return { c[1], c[2], c[3], a }
end

return function(Engine, Recipe, cfg, on_change, other)
    local Altar, Board = altars(Engine, Recipe), boards(Recipe)
    local Page = {}
    local picked = nil
    local sure_at = nil
    local chance = false
    local matched, matched_of = false, nil
    local view = 1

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
        local h, gap = 58, 8
        kit.canvas(nil, #Recipe.GOALS * (h + gap) - gap, function(p)
            local w = p:size()
            for i, g in ipairs(Recipe.GOALS) do
                local y = (i - 1) * (h + gap)
                local on = cfg.goal == g.key
                local over, clicked = p:hit(0, y, w, h)
                p:rect(0, y, w, h, { color = on and alpha(GOLD, 46) or alpha(th.raised, over and 255 or 150), rounding = 8, border = on and GOLD or alpha(th.muted, over and 140 or 50), border_width = on and 2 or 1 })
                p:text(14, y + 10, g.title, { size = 14, font = "semibold", color = th.text })
                p:text(14, y + 32, g.text, { size = 12, color = th.muted })
                for n, key in ipairs(g.orbs) do
                    local path = Art.base(Orbs.ORB[key].id)
                    if path then p:image(w - 12 - (#g.orbs - n + 1) * 26, y + 7, path, { width = 24, height = 24 }) end
                end
                if clicked and not on and not Engine.run then set("goal", g.key) end
            end
        end)
    end

    local function group_tiles()
        local th = core.ui.theme()
        local groups, cols = Recipe.groups(), Recipe.group_columns
        local small = cols > 4
        local h, gap = small and 39 or 32, 5
        local chosen = cfg[Recipe.group_key]
        kit.canvas(nil, math.ceil(#groups / cols) * (h + gap) - gap, function(p)
            local cw = (p:size() - gap * (cols - 1)) / cols
            for i, g in ipairs(groups) do
                local x, y = ((i - 1) % cols) * (cw + gap), (i - 1) // cols * (h + gap)
                local n = Engine.groups[g.key] or 0
                local on = chosen[g.key] == true
                local over, clicked = p:hit(x, y, cw, h)
                p:rect(x, y, cw, h, { color = on and alpha(GOLD, 60) or alpha(th.raised, over and 255 or 130), rounding = 6, border = on and GOLD or alpha(th.muted, over and 140 or 45), border_width = 1 })
                local color, count = on and th.text or th.muted, on and GOLD or th.muted
                if small then
                    p:text(x + cw / 2, y + 5, g.label, { size = 14, font = "semibold", align = "center", color = color })
                    if n > 0 then p:text(x + cw / 2, y + 23, "x" .. n, { size = 10, align = "center", color = count }) end
                else
                    p:text(x + 10, y + 8, g.label, { size = 13, font = "semibold", color = color })
                    if n > 0 then p:text(x + cw - 10, y + 9, "x" .. n, { size = 11, align = "right", color = count }) end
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
        if n == 0 then kit.text("Nothing special", { muted = true }) end
        kit.space(6)
        kit.section(Recipe.banned_title)
        if chips_of("banned", "banned", th.error) == 0 then kit.text("Nothing banned", { muted = true }) end
        kit.space(6)
        if kit.button(view == 2 and "Back to the altar" or "Choose mods", { kind = view == 2 and "primary" or "secondary", icon = view == 2 and "check" or "filter" }) then view = 3 - view end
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

    local function fine_tuning()
        local ch, v = kit.toggle("Fine-tune", cfg.fine)
        if ch then set("fine", v) end
        kit.reveal("fine", cfg.fine, function()
            if Recipe.careful then
                local c2, careful = kit.toggle("Careful start", cfg.careful)
                kit.tooltip("Starts magic and keeps going with Regal and Exalted when a good mod shows up. Otherwise Alchemy starts over.")
                if c2 and not Engine.run then set("careful", careful) end
            end
            local c, on = kit.toggle("Fix misses with Chaos Orbs", cfg.chaos)
            if c and not Engine.run then set("chaos", on) end
            if cfg.chaos then
                number("Chaos per " .. Recipe.one, "chaos_max", cfg.chaos_max, { min = 1, max = 50 }, function(n) set("chaos_max", n) end, "Each swaps one random mod")
            end
            for _, key in ipairs(Recipe.limits) do
                number(Orbs.ORB[key].short .. " limit", "cap_" .. key, cfg.caps[key] or 0, { min = 0, max = 10000, step = 10 }, function(n)
                    cfg.caps[key] = n
                    save()
                end, "Per run, 0 is no limit")
            end
        end)
    end

    local function wishes_card()
        kit.card("What do you want?", function()
            goal_tiles()
            kit.space(10)
            kit.section(Recipe.group_title)
            group_tiles()
            kit.space(6)
            mod_wishes()
            kit.space(6)
            regex_box()
            chance_line()
            kit.space(6)
            fine_tuning()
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
                kit.meter((run.done + run.aside) / math.max(1, run.total), { color = GOLD })
            end
        elseif other.busy() then
            kit.text("The other tab is still working.", { muted = true })
        elseif Engine.ready and Engine.open then
            start_button()
        elseif kit.button("Load my " .. Recipe.many, { kind = "primary", icon = "download" }) then
            Engine.load()
        end
    end

    local function altar_card(w)
        kit.card("", function()
            kit.canvas(nil, ALTAR_HEIGHT, function(p) Altar.draw(p, w, cfg) end)
            local note = Engine.note
            kit.space(6)
            if note and core.get_update_time() - note.at < NOTE_MS and not Engine.run then
                kit.callout(note.kind, note.text)
            elseif w then
                local text = w.status == "roll" and "Next: " .. Orbs.ORB[w.orb].name or w.status == "aside" and "Set aside: " .. w.why or w.status == "done" and "Ready: " .. w.why or "Reading"
                kit.text(text, { muted = true })
            else
                kit.text(Engine.ready and "Nothing matches what you picked on the left." or Recipe.closed_text, { muted = true })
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

    function Page.draw()
        local run = Engine.run
        local current = run and run.current and Engine.find(run.current) or not run and picked and Engine.find(picked) or nil
        if run and current then picked = current.key end
        current = current or picked and Engine.find(picked) or Engine.items[1]
        kit.columns({ 27, 46, 27 }, function(i)
            if i == 1 then
                wishes_card()
            elseif i == 2 then
                if view == 2 then
                    kit.card("Choose mods", function() Board.draw(cfg, save, Engine.run ~= nil) end)
                else
                    altar_card(current)
                end
            else
                orbs_card()
                queue_card(current)
            end
        end)
    end

    return Page
end
