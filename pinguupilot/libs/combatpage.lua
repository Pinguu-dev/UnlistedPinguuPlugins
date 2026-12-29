local D = require("draw")
local RowList = require("rowlist")

local C = {}

local kit = core.ui.kit
local faded, fit = D.faded, D.fit

local LIST_H = 46
local AGAINST = { "Only when I pick it", "Bosses", "Unique enemies", "Rare or better", "Magic or better", "Normal enemies" }
local SETS = { "I", "II" }
local RARITY = { "normal", "magic", "rare", "unique" }

local TILE_H = 44
local BANNER_H = 52

local open, confirm = nil, nil
local pick = { id = nil, query = "", all = false, count = 0, last = nil }
local icons = {}

local function icon_of(id)
    if icons[id] == nil then
        local row = core.data.get("ActiveSkills:" .. id)
        local path = row and row.Icon_DDSFile
        icons[id] = path and path ~= "" and path or false
    end
    return icons[id] or nil
end

local function num(v)
    return string.format("%g", tonumber(v) or 0)
end

local SAY = {
    ["My life <= %"] = function(v) return "my life is at most " .. num(v) .. "%" end,
    ["My life >= %"] = function(v) return "my life is at least " .. num(v) .. "%" end,
    ["My mana <= %"] = function(v) return "my mana is at most " .. num(v) .. "%" end,
    ["My mana >= %"] = function(v) return "my mana is at least " .. num(v) .. "%" end,
    ["My energy shield <= %"] = function(v) return "my energy shield is at most " .. num(v) .. "%" end,
    ["My energy shield >= %"] = function(v) return "my energy shield is at least " .. num(v) .. "%" end,
    ["I have buff"] = function(v) return "I have " .. v end,
    ["I don't have buff"] = function(v) return "I don't have " .. v end,
    ["Enemy has buff"] = function(v) return "enemy has " .. v end,
    ["Enemy doesn't have buff"] = function(v) return "enemy doesn't have " .. v end,
    ["Enemy rarity >="] = function(v)
        local r = RARITY[tonumber(v) or 1] or RARITY[1]
        return "enemy is " .. r .. (r ~= "unique" and " or better" or "")
    end,
    ["Enemy distance <="] = function(v) return "enemy is within " .. num(v) .. " cells" end,
    ["Enemy distance >="] = function(v) return "enemy is at least " .. num(v) .. " cells away" end,
    ["Enemy life <= %"] = function(v) return "enemy life is at most " .. num(v) .. "%" end,
    ["Target is hittable boss"] = function() return "target is a hittable boss" end,
    ["Enemies around enemy >="] = function(v) return num(v) .. "+ enemies around the target" end,
    ["Enemies around me >="] = function(v) return num(v) .. "+ enemies around me" end,
    ["I have buff with stacks >="] = function(v, n) return "I have at least " .. n .. "x " .. v end,
    ["I have buff with stacks <="] = function(v, n) return "I have at most " .. n .. "x " .. v end,
    ["Enemy has buff with stacks >="] = function(v, n) return "enemy has at least " .. n .. "x " .. v end,
    ["Enemy has buff with stacks <="] = function(v, n) return "enemy has at most " .. n .. "x " .. v end,
    ["Time since last use >= s"] = function(v) return "last cast is " .. num(v) .. "s ago or more" end,
    ["Time since last use <= s"] = function(v) return "last cast is " .. num(v) .. "s ago or less" end,
}

function C.say(conditions)
    local parts = {}
    for _, cond in ipairs(conditions or {}) do
        local say = SAY[cond.label]
        if say and cond.value ~= nil and cond.value ~= "" then parts[#parts + 1] = say(cond.value, num(cond.count or 1)) end
    end
    if #parts == 0 then return "Whenever it is ready" end
    return "When " .. table.concat(parts, "  and  ")
end

function C.header(ctx)
    local theme = core.ui.theme()
    kit.canvas(nil, 40, function(p)
        local w, h = p:size()
        p:rect(0, 0, w, h, { color = { 0, 0, 0, 50 }, rounding = 10, border = faded(theme.muted, 45), border_width = 1 })
        local x = 18
        for _, key in ipairs(ctx.keys) do
            local color = key.on and theme.success or theme.muted
            p:circle(x, h / 2, 4, { color = color })
            p:text(x + 12, h / 2 - 9, key.name, { size = 13, font = "semibold", color = key.on and theme.text or theme.text2 })
            local tw = p:measure(key.name, { size = 13, font = "semibold" })
            local state = key.on and "on" or "off"
            p:text(x + 20 + tw, h / 2 - 9, state, { size = 13, color = color })
            x += 20 + tw + p:measure(state, { size = 13 }) + 28
        end
        p:text(w - 16, h / 2 - 8, fit(p, ctx.status, math.max(0, w - x - 20), { size = 12 }), { size = 12, color = theme.muted, align = "right" })
    end)
end

local function against_text(ctx, r)
    if r.mapbot_only then return "Mapbot only" end
    if r.travel_only then return "Manual travel only" end
    local auto = r.auto or 0
    local default = r.uid == ctx.config.active_rotation
    if auto > 0 then return AGAINST[auto + 1] .. (default and " and everything else" or "") end
    return default and "Everything else" or AGAINST[1]
end

local function rotation_list(ctx, theme, cur)
    kit.card("Rotations", function()
        for _, r in ipairs(ctx.config.rotations) do
            kit.canvas(nil, LIST_H, function(p)
                local w, h = p:size()
                local over, clicked = p:hit(0, 0, w, h)
                local selected = r == cur
                p:rect(0, 0, w, h, { color = selected and faded(theme.accent, 32) or over and faded(theme.muted, 30) or { 0, 0, 0, 40 }, rounding = 8,
                    border = selected and faded(theme.accent, 150) or faded(theme.muted, 40), border_width = 1 })
                local running = ctx.combat_on and ctx.running == r
                local tag = running and "running" or #r.skills == 1 and "1 skill" or #r.skills .. " skills"
                local tw = p:measure(tag, { size = 12 })
                local room = w - tw - 36
                p:text(12, 5, fit(p, r.name or "Rotation", room, { size = 14, font = "semibold" }), { size = 14, font = "semibold", color = theme.text })
                p:text(12, 25, fit(p, against_text(ctx, r), room, { size = 12 }), { size = 12, color = theme.muted })
                p:text(w - 12, h / 2 - 8, tag, { size = 12, color = running and theme.success or theme.muted, align = "right" })
                if clicked then
                    ctx.select(r.uid)
                    open, confirm, pick.id = nil, nil, nil
                end
            end)
        end
        if kit.button("New rotation", { kind = "ghost", icon = "plus" }) then
            ctx.add_rotation()
            open, confirm = nil, nil
        end
    end)
end

local function rotation_settings(ctx, cur)
    local config = ctx.config
    kit.card("Settings of " .. (cur.name or "Rotation"), function()
        kit.field("Name", function()
            local c, v = kit.input("rot_name" .. cur.uid, cur.name or "")
            if c then
                cur.name = v
                ctx.touch()
            end
        end)
        if not cur.mapbot_only and not cur.travel_only then
        kit.field("Use against", function()
            local c, v = kit.dropdown("rot_auto" .. cur.uid, AGAINST, (cur.auto or 0) + 1)
            if c then
                cur.auto = v - 1
                ctx.touch()
            end
        end)
        kit.field("Everything else", function()
            local active = cur.uid == config.active_rotation
            local c, v = kit.switch("rot_active" .. cur.uid, active, { disabled = active, tooltip = active and "Turn this on in another rotation to change it" or "Use it when no other rotation fits the enemy" })
            if c and v then
                config.active_rotation = cur.uid
                ctx.touch()
            end
        end)
        end
        if cur.auto == 1 and not cur.sand_sequence then
            kit.field("Impale boss sequence", function()
                local c, v = kit.switch("boss_impale" .. cur.uid, cur.boss_impale_sequence == true)
                if c then cur.boss_impale_sequence = v; ctx.touch() end
            end, { detail = "Boss-only; uses the selected skills in fixed Impale / burst phases instead of their normal priority conditions" })
            if cur.boss_impale_sequence then
                kit.field("Burst at boss life %", function()
                    local c, v = kit.number("boss_hp" .. cur.uid, cur.boss_hp_goal or 95, { min = 1, max = 100 })
                    if c then cur.boss_hp_goal = v; ctx.touch() end
                end)
                kit.field("Blade Vortex stacks for burst", function()
                    local c, v = kit.number("boss_blades" .. cur.uid, cur.boss_blade_goal or 40, { min = 1, max = 100 })
                    if c then cur.boss_blade_goal = v; ctx.touch() end
                end)
            end
        end
        kit.field("Weapon set", function()
            local c, v = kit.segmented("rot_set" .. cur.uid, { "Keep", "I", "II" }, (tonumber(cur.set) or 0) + 1)
            if c then
                cur.set = v - 1
                ctx.touch()
            end
        end)
        if #config.rotations < 2 then return end
        kit.space(4)
        if confirm ~= cur.uid then
            if kit.button("Delete rotation", { kind = "ghost", icon = "trash-2" }) then confirm = cur.uid end
            return
        end
        if kit.button("Really delete", { kind = "danger", icon = "trash-2" }) then
            ctx.remove_rotation(cur)
            open, confirm = nil, nil
        end
        kit.same_line()
        if kit.button("Keep it", { kind = "ghost" }) then confirm = nil end
    end)
end

local function skill_rows(ctx, theme, cur)
    local live = ctx.combat_on and ctx.running == cur
    local rows = {}
    for i, item in ipairs(cur.skills) do
        local on = item.enabled ~= false
        local reason = live and on and ctx.reason(item) or nil
        local extra = {}
        if item.set then extra[1] = "Set " .. SETS[item.set] end
        if (item.count or 1) > 1 then extra[#extra + 1] = item.count .. "x in a row" end
        rows[i] = {
            key = tostring(item.uid), title = item.name or item.id, extra = table.concat(extra, "   "), sub = C.say(item.conditions),
            enabled = on, picture = icon_of(item.id), icon = "sparkles", ready = reason == "ready",
            state = reason, state_color = reason == "ready" and theme.success or theme.warning,
        }
    end
    return rows
end

local function draw_tile(theme, choice, used, clash)
    local clicked = false
    kit.canvas(nil, TILE_H, function(p)
        local w, h = p:size()
        local over, hit = p:hit(0, 0, w, h)
        clicked = hit
        p:rect(0, 0, w, h, { color = over and faded(theme.accent, 40) or { 0, 0, 0, 40 }, rounding = 8,
            border = over and faded(theme.accent, 170) or faded(theme.muted, 40), border_width = 1 })
        local path = icon_of(choice.id)
        if path then
            p:image(6, 6, path, { size = h - 12 })
        else
            p:icon(12, h / 2 - 10, "sparkles", { size = 20, color = theme.muted })
        end
        local room = w - h - 34
        local font = { size = 13, font = "semibold" }
        local sub = clash and choice.id or used and "Already added" or nil
        p:text(h + 4, sub and 5 or h / 2 - 9, fit(p, choice.name, room, font), { size = 13, font = "semibold", color = theme.text })
        if sub then p:text(h + 4, 23, fit(p, sub, room, { size = 11 }), { size = 11, color = theme.muted }) end
        if used or over then
            p:icon(w - 24, h / 2 - 8, over and "plus" or "check", { size = 16, color = over and theme.accent or theme.success })
        end
    end)
    return clicked
end

local function draw_tiles(theme, list, used, names)
    local chosen = nil
    kit.grid(#list, function(i)
        local choice = list[i]
        if draw_tile(theme, choice, used[choice.id], names[choice.name] > 1) then chosen = choice end
    end, { min = 190, gap = 8 })
    return chosen
end

local function start_picking(id)
    pick.id, pick.query, pick.all, pick.count, pick.last = id, "", false, 0, nil
end

local function picking(id, items)
    return pick.id == id or #items == 0
end

local function draw_banner(theme, id, target)
    local mine = pick.id == id
    kit.canvas(nil, BANNER_H, function(p)
        local w, h = p:size()
        p:rect(0, 0, w, h, { gradient = { faded(theme.accent, 70), faded(theme.accent2, 40) }, rounding = 10 })
        p:rect(0, 0, w, h, { color = { 0, 0, 0, 0 }, rounding = 10, border = theme.accent, border_width = 1 })
        p:circle(28, h / 2, 14, { color = theme.accent })
        p:icon(19, h / 2 - 9, "plus", { size = 18, color = { 10, 14, 24, 255 } })
        local right = w - 16
        if mine and pick.last then
            local font = { size = 13, font = "semibold" }
            local text = fit(p, pick.last .. " added" .. (pick.count > 1 and "  (" .. pick.count .. " in total)" or ""), w * 0.45, font)
            p:text(right, h / 2 - 9, text, { size = 13, font = "semibold", color = theme.success, align = "right" })
            right -= p:measure(text, font) + 24
            p:icon(right, h / 2 - 8, "check", { size = 16, color = theme.success })
            right -= 12
        end
        local font = { size = 15, font = "semibold" }
        p:text(54, 7, fit(p, "Adding to " .. target, right - 54, font), { size = 15, font = "semibold", color = theme.text })
        p:text(54, 29, fit(p, "Click a skill to add it", right - 54, { size = 12 }), { size = 12, color = theme.text2 })
    end)
    kit.space(6)
end

function C.picker(id, label, target, catalog, items, detect)
    local theme = core.ui.theme()
    if not picking(id, items) then
        if kit.button(label, { kind = "primary", icon = "plus" }) then start_picking(id) end
        return nil
    end
    draw_banner(theme, id, target)
    local used, names, on_bar, other = {}, {}, {}, {}
    for _, item in ipairs(items) do used[item.id] = true end
    for _, c in ipairs(catalog.choices) do names[c.name] = (names[c.name] or 0) + 1 end
    local query = pick.query:lower()
    for _, c in ipairs(catalog.choices) do
        if query == "" or c.name:lower():find(query, 1, true) or c.id:lower():find(query, 1, true) then
            local list = catalog.bar[c.id] and on_bar or other
            list[#list + 1] = c
        end
    end

    local _, text, entered = kit.input("pick" .. id, pick.query, { hint = "Search all " .. #catalog.choices .. " skills", width = 280 })
    pick.query = text
    kit.same_line()
    if kit.button("", { kind = "ghost", icon = "refresh-cw" }) then detect() end
    kit.tooltip("Read my skills again")
    if #items > 0 then
        kit.same_line()
        if kit.button("Done", { kind = "primary", icon = "check" }) then
            pick.id = nil
            return nil
        end
    end

    local chosen = entered and query ~= "" and (on_bar[1] or other[1]) or nil
    if #on_bar > 0 then
        kit.text("On your skill bar", { muted = true })
        chosen = draw_tiles(theme, on_bar, used, names) or chosen
    end
    if #other > 0 then
        if query == "" and #on_bar > 0 and not pick.all then
            if kit.button("Show " .. #other .. " more", { kind = "ghost", icon = "chevron-down" }) then pick.all = true end
        else
            kit.text(#on_bar > 0 and "Other skills" or "Skills", { muted = true })
            chosen = draw_tiles(theme, other, used, names) or chosen
        end
    end
    if #on_bar + #other == 0 then kit.text(query == "" and "No skills found yet." or "No skill is called that.", { muted = true }) end
    if chosen then
        if pick.id ~= id then start_picking(id) end
        pick.query, pick.last = "", chosen.name
        pick.count += 1
    end
    return chosen
end

local function skill_card(ctx, theme, cur)
    local id, name = "rotation" .. cur.uid, cur.name or "Rotation"
    local function add()
        local choice = C.picker(id, "Add skill", name, ctx.catalog, cur.skills, ctx.detect)
        if choice then ctx.add_skill(cur, choice) end
    end
    local adding = picking(id, cur.skills)
    if adding then kit.card("Add skills", add) end
    if #cur.skills == 0 then return end
    kit.card("Skills of " .. name, function()
        if not adding then add() end
        kit.text(ctx.order, { muted = true })
        local event = RowList.draw("skills", skill_rows(ctx, theme, cur), { open = open, body = function(i)
            ctx.options("s" .. cur.skills[i].uid, cur.skills[i])
        end })
        if not event then return end
        local changed, removed
        open, changed, removed = RowList.apply(event, cur.skills, open)
        if removed then ctx.forget(removed) end
        if changed then ctx.touch() end
    end)
end

function C.rotation(ctx)
    local theme = core.ui.theme()
    local cur = ctx.edited()
    kit.columns({ 1, 2 }, function(col)
        if col == 1 then
            rotation_list(ctx, theme, cur)
            rotation_settings(ctx, cur)
        else
            skill_card(ctx, theme, cur)
        end
    end)
end

return C
