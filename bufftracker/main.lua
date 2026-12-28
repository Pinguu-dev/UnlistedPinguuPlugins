local ui = core.ui
local kit = core.ui.kit

local P_SHOW = "Display"
local P_FILTER = "Filter"
local PAGE_ROWS = 16
local HEAD_OFFSET = 70

local s = {
    show_self = ui.checkbox{ id = "show_self", label = "Show buffs above your character", panel = P_SHOW, default = true },
    show_enemies = ui.checkbox{ id = "show_enemies", label = "Show buffs above enemies", panel = P_SHOW, default = true },
    hovered_only = ui.checkbox{ id = "hovered_only", label = "Enemies: only the one under the mouse", panel = P_SHOW, default = false },
    range = ui.slider_int{ id = "range", label = "Enemy range (cells)", panel = P_SHOW, default = 60, min = 10, max = 150 },
    max_enemies = ui.slider_int{ id = "max_enemies", label = "Max enemies shown", panel = P_SHOW, default = 6, min = 1, max = 20 },
    max_lines = ui.slider_int{ id = "max_lines", label = "Max buffs per box", panel = P_SHOW, default = 8, min = 1, max = 30 },
    size = ui.slider_int{ id = "size", label = "Text size", panel = P_SHOW, default = 13, min = 9, max = 24 },

    include = ui.input_text{ id = "include", label = "Only show", panel = P_FILTER, default = "",
        tooltip = "Parts of buff names, separated by commas, e.g. frozen, shroud. Empty shows everything" },
    exclude = ui.input_text{ id = "exclude", label = "Hide", panel = P_FILTER, default = "",
        tooltip = "Parts of buff names to hide, separated by commas" },
    hide_permanent = ui.checkbox{ id = "hide_permanent", label = "Hide buffs without a duration (auras, passives)", panel = P_FILTER, default = false },
    internal = ui.checkbox{ id = "internal", label = "Show internal ids instead of display names", panel = P_FILTER, default = false },
}

local state = {
    me = nil,
    enemies = {},
    focus = nil,
    dump_note = nil,
}

local function read_buffs(e)
    local list, why = e:get_buffs()
    if not list then return {}, why end
    local out = {}
    for _, b in ipairs(list) do
        out[#out + 1] = {
            name = b.name or "?",
            display = b.display_name or b.definition_name,
            time_left = b.time_left or 0,
            time_max = b.time_max or 0,
            charges = b.charges or 0,
        }
    end
    table.sort(out, function(a, b) return (a.display or a.name) < (b.display or b.name) end)
    return out, nil
end

local function snapshot(e, id, fallback_name)
    local buffs, why = read_buffs(e)
    return { id = id or e:get_id(), name = e:get_name() or fallback_name, buffs = buffs, reason = why }
end

local function read_enemies()
    local out, seen = {}, {}
    local hovered = core.object_manager.get_hovered_entity()
    local hovered_id = nil
    if hovered and hovered:get_kind() == "monster" then
        hovered_id = hovered:get_id()
    end
    if hovered_id then
        out[1] = snapshot(hovered, hovered_id, "Enemy")
        seen[hovered_id] = true
    end
    if not s.hovered_only:get() then
        local rows = core.combat.get_threats{ range = s.range:get(), limit = s.max_enemies:get() }
        for _, row in ipairs(rows or {}) do
            if row.entity and not seen[row.id] and #out < s.max_enemies:get() then
                out[#out + 1] = snapshot(row.entity, row.id, row.variety_name or "Enemy")
                seen[row.id] = true
            end
        end
    end
    return out, hovered_id
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then
        state.me = nil
        state.enemies = {}
        return
    end
    local me = core.object_manager.get_local_player()
    if me and me:is_valid() then
        state.me = snapshot(me, nil, "You")
    else
        state.me = nil
    end
    local enemies, hovered_id = read_enemies()
    state.enemies = enemies
    if hovered_id then
        state.focus = enemies[1]
    elseif state.focus then
        local kept = nil
        for _, e in ipairs(enemies) do
            if e.id == state.focus.id then kept = e end
        end
        state.focus = kept or enemies[1]
    else
        state.focus = enemies[1]
    end
end

function on_area_change()
    state.me = nil
    state.enemies = {}
    state.focus = nil
end

local function split(text)
    local out = {}
    for part in text:lower():gmatch("[^,]+") do
        local token = part:match("^%s*(.-)%s*$")
        if token ~= "" then out[#out + 1] = token end
    end
    return out
end

local function hits(b, tokens)
    local name = b.name:lower()
    local display = (b.display or ""):lower()
    for _, t in ipairs(tokens) do
        if name:find(t, 1, true) or display:find(t, 1, true) then return true end
    end
    return false
end

local function current_filter()
    return {
        include = split(s.include:get()),
        exclude = split(s.exclude:get()),
        hide_permanent = s.hide_permanent:get(),
        internal = s.internal:get(),
    }
end

local function passes(b, f)
    if f.hide_permanent and b.time_max <= 0 then return false end
    if #f.include > 0 and not hits(b, f.include) then return false end
    if #f.exclude > 0 and hits(b, f.exclude) then return false end
    return true
end

local function label(b, internal)
    local text = internal and b.name or (b.display or b.name)
    if b.time_max > 0 then text = text .. string.format("  %.1fs", b.time_left) end
    if b.charges > 1 then text = text .. "  x" .. b.charges end
    return text
end

local function lines_for(who, f)
    local lines, hidden = {}, 0
    local limit = s.max_lines:get()
    for _, b in ipairs(who.buffs) do
        if passes(b, f) then
            if #lines < limit then
                lines[#lines + 1] = label(b, f.internal)
            else
                hidden += 1
            end
        end
    end
    if hidden > 0 then lines[#lines + 1] = "+" .. hidden .. " more" end
    return lines
end

local function draw_box(p, sx, sy, title, lines, own, theme)
    local size = s.size:get()
    local pad = 6
    local line_h = size + 4
    local w = p:measure(title, { size = size, font = "semibold" })
    for _, l in ipairs(lines) do
        local lw = p:measure(l, { size = size })
        if lw > w then w = lw end
    end
    w += pad * 2
    local h = pad * 2 + line_h * (#lines + 1)
    local x = sx - w / 2
    local y = sy - HEAD_OFFSET - h
    local edge = own and theme.accent or { 255, 96, 96, 220 }
    p:glass(x, y, w, h, { rounding = 8, ink = 0.6 })
    p:rect(x, y, w, h, { color = { 0, 0, 0, 0 }, border = edge, border_width = 1, rounding = 8 })
    p:text(x + pad, y + pad, title, { size = size, font = "semibold", color = edge, shadow = true })
    for i, l in ipairs(lines) do
        p:text(x + pad, y + pad + line_h * i, l, { size = size, color = theme.text, shadow = true })
    end
end

local function draw_over(p, e, who, own, f, theme)
    if not e then return end
    local lines = lines_for(who, f)
    if #lines == 0 then return end
    local pos = e:get_world_position()
    if not pos then return end
    local sx, sy, on_screen = core.render.world_to_screen(pos.x, pos.y, pos.z)
    if not on_screen then return end
    draw_box(p, sx, sy, who.name, lines, own, theme)
end

local function draw_pinguu_overlay()
    if core.get_stage() ~= core.stage.IN_GAME then return end
    local p = core.render.painter()
    local theme = core.ui.theme()
    local f = current_filter()
    if s.show_enemies:get() then
        for _, who in ipairs(state.enemies) do
            draw_over(p, core.object_manager.get_entity(who.id), who, false, f, theme)
        end
    end
    if s.show_self:get() and state.me then
        draw_over(p, core.object_manager.get_local_player(), state.me, true, f, theme)
    end
end

local search = ""

local function write_dump()
    local out = {}
    local function add(who, title)
        out[#out + 1] = "== " .. title .. ": " .. tostring(who.name) .. (who.reason and (" (" .. who.reason .. ")") or "")
        for _, b in ipairs(who.buffs) do
            out[#out + 1] = string.format("%s | %s | %.1f / %.1f s | x%d", b.name, tostring(b.display), b.time_left, b.time_max, b.charges)
        end
    end
    if state.me then add(state.me, "You") end
    for _, who in ipairs(state.enemies) do add(who, "Enemy") end
    local path, why = core.storage.export_file("buff_dump.txt", table.concat(out, string.char(10)))
    state.dump_note = path and ("Saved to " .. path) or ("Could not save: " .. tostring(why))
end

local function draw_table(id, who, empty_text)
    if not who then
        kit.empty("search", "Nothing to show", empty_text)
        return
    end
    if who.reason then
        kit.callout("warning", "Could not read buffs: " .. tostring(who.reason))
        return
    end
    local tokens = split(search)
    local rows, more = {}, 0
    for _, b in ipairs(who.buffs) do
        if #tokens == 0 or hits(b, tokens) then
            if #rows < PAGE_ROWS then
                local time = b.time_max > 0 and string.format("%.1f s", b.time_left) or "-"
                rows[#rows + 1] = { b.display or "-", b.name, time, b.charges > 1 and b.charges or "" }
            else
                more += 1
            end
        end
    end
    if #rows == 0 then
        kit.empty("search", "No buffs", #tokens > 0 and "Nothing matches your search" or "No buffs right now")
        return
    end
    kit.table(id, { "Name", "Internal id", "Time", "Stacks" }, rows, { weights = { 3, 4, 2, 1 } })
    if more > 0 then kit.text("+" .. more .. " more, narrow the search to see them", { muted = true }) end
end

function on_workspace()
    local _, value = kit.input("search", search, { hint = "Search buffs by name or internal id", reserve = 170 })
    search = value
    kit.same_line()
    if kit.button("Save dump file", { icon = "download" }) then write_dump() end
    if state.dump_note then kit.text(state.dump_note, { muted = true }) end
    kit.columns({ 1, 1 }, function(i)
        if i == 1 then
            kit.card("On you", function() draw_table("me", state.me, "Enter the game to see your buffs") end)
        else
            local title = state.focus and ("On " .. tostring(state.focus.name)) or "On enemy"
            kit.card(title, function() draw_table("enemy", state.focus, "Hover an enemy or stand near one") end)
        end
    end)
end

-- SDK 36: use the foreground layer for this plugin only. Restore the default
-- even if drawing returns early or raises an error, so other plugins are unaffected.
function on_render()
    local set_depth = core.render.set_depth
    if type(set_depth) ~= "function" then
        draw_pinguu_overlay()
        return
    end
    set_depth("top")
    local ok, err = pcall(draw_pinguu_overlay)
    set_depth()
    if not ok then error(err, 0) end
end
