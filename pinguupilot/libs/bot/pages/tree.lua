local Tree = require("bot.passivetree")
local Leveling = require("bot.leveling")
local Store = require("bot.store")
local Parts = require("bot.parts")
local D = require("draw")
local W = require("bot.widgets")

local P = {}

local kit = require("kit")
local HEIGHT = 700
local PICK = 13
local CLICK_SLIP = 6
local FAR, NEAR = 0.02, 0.45
local NAMES_AT, NUMBERS_AT, ART_AT = 0.075, 0.13, 0.06
local OWNED_MS = 1000
local MOST = 600
local START_SCALE = 0.17
local LEGEND_ROW = 24

local view = { x = nil, y = nil, scale = nil, moved = 0 }
local stage = nil
local first = true
local query = ""
local owned = { at = -math.huge, set = {} }
local screen = { key = nil, nodes = {}, lines = {}, thinned = false }
local tip = { key = nil }

local function clean(text)
    return (tostring(text):gsub("%[([^%]|]*)|([^%]]*)%]", "%2"):gsub("[%[%]]", ""))
end

local function class_of()
    local ok, c = pcall(core.passives.get_class)
    return ok and type(c) == "table" and c.class or nil
end

local function read_owned(g, class, now)
    if now - owned.at < OWNED_MS then return owned.set end
    owned.at = now
    local ok, list = pcall(core.passives.get_allocated)
    owned.set = ok and type(list) == "table" and Tree.owned(g, class, list) or {}
    owned.count = ok and type(list) == "table" and #list or 0
    return owned.set
end

local function fit(p, w, h, ids)
    local g = p.graph
    local s = g.node[p.start]
    local x0, x1, y0, y1 = s.x, s.x, s.y, s.y
    for _, id in ipairs(ids) do
        local n = g.node[id]
        x0, x1, y0, y1 = math.min(x0, n.x), math.max(x1, n.x), math.min(y0, n.y), math.max(y1, n.y)
    end
    view.x, view.y = (x0 + x1) / 2, (y0 + y1) / 2
    view.scale = math.clamp(math.min((w - 60) / math.max(1, x1 - x0), (h - 60) / math.max(1, y1 - y0)), FAR, NEAR)
end

local function clip(x1, y1, x2, y2, w, h)
    local t0, t1 = 0, 1
    local dx, dy = x2 - x1, y2 - y1
    for _, c in ipairs({ { -dx, x1 }, { dx, w - x1 }, { -dy, y1 }, { dy, h - y1 } }) do
        local a, q = c[1], c[2]
        if a == 0 then
            if q < 0 then return nil end
        else
            local r = q / a
            if a < 0 then
                if r > t1 then return nil end
                t0 = math.max(t0, r)
            else
                if r < t0 then return nil end
                t1 = math.min(t1, r)
            end
        end
    end
    return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

local function radius(n, s)
    if n.start then return math.max(7, 90 * s) end
    if n.keystone then return math.max(5, 75 * s) end
    if n.notable or n.jewel then return math.max(3.5, 55 * s) end
    return math.max(1.6, 32 * s)
end

local function layout(p, w, h)
    local s = view.scale
    local key = table.concat({ view.x, view.y, s, w, h, Tree.revision, tostring(p.start), stage, owned.count or 0 }, "|")
    if screen.key == key then return end
    screen.key, screen.nodes, screen.lines = key, {}, {}
    local plain_nodes, plain_lines = {}, {}
    local g, ox, oy = p.graph, w / 2 - view.x * s, h / 2 - view.y * s
    local at = {}
    for _, n in ipairs(g.list) do
        local x, y = ox + n.x * s, oy + n.y * s
        at[n] = { x, y }
        local r = radius(n, s)
        if x > r + 1 and x < w - r - 1 and y > r + 1 and y < h - r - 1 then
            local big = n.start or n.notable or n.keystone or n.jewel or p.place[n.id] or p.broken[n.id] or owned.set[n.id]
            local list = big and screen.nodes or plain_nodes
            list[#list + 1] = { n = n, x = x, y = y, r = r }
        end
    end
    local function part(id) return id == p.start or p.place[id] ~= nil end
    for _, e in ipairs(g.edges) do
        local a, b = at[e[1]], at[e[2]]
        local inside = a[1] > 0 and a[1] < w and a[2] > 0 and a[2] < h or b[1] > 0 and b[1] < w and b[2] > 0 and b[2] < h
        if inside then
            local x1, y1, x2, y2 = clip(a[1], a[2], b[1], b[2], w, h)
            if x1 then
                local ida, idb = e[1].id, e[2].id
                local planned, have = part(ida) and part(idb), (owned.set[ida] or ida == p.start) and (owned.set[idb] or idb == p.start)
                local list = (planned or have) and screen.lines or plain_lines
                list[#list + 1] = { x1, y1, x2, y2, planned, have }
            end
        end
    end
    screen.thinned = #plain_nodes > MOST or #plain_lines > MOST
    if not screen.thinned then
        table.move(plain_nodes, 1, #plain_nodes, #screen.nodes + 1, screen.nodes)
        table.move(screen.lines, 1, #screen.lines, #plain_lines + 1, plain_lines)
        screen.lines = plain_lines
    end
end

local function steer(p, w, h, hovered)
    local mx, my = p:mouse()
    local down = core.input.is_key_down(0x01) == true
    local wheel = hovered and core.imgui.get_mouse_wheel() or 0
    local ok, scroll = pcall(core.imgui.get_scroll_y)
    if ok and scroll then
        if wheel ~= 0 and view.page then pcall(core.imgui.set_scroll_y, view.page) else view.page = scroll end
    end
    if wheel ~= 0 and mx then
        local gx, gy = view.x + (mx - w / 2) / view.scale, view.y + (my - h / 2) / view.scale
        view.scale = math.clamp(view.scale * (1 + 0.15 * wheel), FAR, NEAR)
        view.x, view.y = gx - (mx - w / 2) / view.scale, gy - (my - h / 2) / view.scale
    end
    if hovered and down and mx then
        if view.drag then
            local dx, dy = mx - view.drag[1], my - view.drag[2]
            view.x, view.y = view.x - dx / view.scale, view.y - dy / view.scale
            view.moved += math.abs(dx) + math.abs(dy)
        end
        view.drag = { mx, my }
    elseif not down then
        view.drag = nil
    end
    return mx, my, down
end

local function tooltip(p, w, h, theme, guide, plan, class, hit)
    local n = hit.n
    local key = n.id .. "|" .. Tree.revision .. "|" .. tostring(stage) .. "|" .. tostring(class)
    if tip.key ~= key then
        local lines = {}
        local ok, info = pcall(core.passives.get_node, n.graph)
        if n.attribute then lines[1] = { "+5 Strength, Dexterity or Intelligence" } end
        for _, s in ipairs(ok and type(info) == "table" and info.stats or {}) do
            if not n.attribute then lines[#lines + 1] = { clean(s) } end
        end
        if n.start then
            lines[#lines + 1] = { "Your start", "accent" }
        elseif plan.broken[n.id] then
            lines[#lines + 1] = { "In your plan, but not connected. Click to remove it", "error" }
        elseif plan.place[n.id] then
            lines[#lines + 1] = { (owned.set[n.id] and "You have it" or "Point " .. plan.place[n.id] .. " in your plan") .. ". Click to remove it", "accent" }
        else
            local way = Tree.route(guide, stage, class, n.id)
            lines[#lines + 1] = way and { "Click to add it, " .. #way .. (#way == 1 and " point" or " points"), "success" } or { "No way to it", "error" }
        end
        tip.key, tip.title, tip.lines = key, Tree.name(plan.graph, class, n), lines
    end
    local bw = p:measure(tip.title, { size = 13, font = "semibold" })
    for _, l in ipairs(tip.lines) do bw = math.max(bw, (p:measure(l[1], { size = 12 }))) end
    bw = math.min(bw + 20, w - 8)
    local bh = 32 + #tip.lines * 17
    local x, y = math.clamp(hit.x + 16, 4, math.max(4, w - bw - 4)), math.clamp(hit.y + 16, 4, math.max(4, h - bh - 4))
    p:rect(x, y, bw, bh, { color = { 14, 16, 24, 245 }, rounding = 8, border = D.faded(theme.accent, 150), border_width = 1 })
    p:text(x + 10, y + 7, D.fit(p, tip.title, bw - 20, { size = 13, font = "semibold" }), { size = 13, font = "semibold", color = theme.text })
    for i, l in ipairs(tip.lines) do
        p:text(x + 10, y + 10 + i * 17, D.fit(p, l[1], bw - 20, { size = 12 }), { size = 12, color = l[2] and theme[l[2]] or theme.text2 })
    end
end

local function paint(p, theme, guide, plan, class)
    local w, h = p:size()
    if not view.x or view.fit then
        fit(plan, w, h, view.fit == "start" and { plan.order[1], plan.order[2], plan.order[3], plan.order[4], plan.order[5], plan.order[6], plan.order[7], plan.order[8] } or plan.order)
        if view.fit == "start" then view.scale = math.min(view.scale, START_SCALE) end
        view.fit = nil
    end
    local hovered, clicked = p:hit(0, 0, w, h)
    local mx, my, down = steer(p, w, h, hovered)
    layout(plan, w, h)
    local s = view.scale
    p:rect(0, 0, w, h, { color = { 8, 10, 16, 235 }, rounding = 10 })
    for _, l in ipairs(screen.lines) do
        if l[6] then
            p:line(l[1], l[2], l[3], l[4], { thickness = 3, color = theme.success })
        elseif l[5] then
            p:line(l[1], l[2], l[3], l[4], { thickness = 3, color = theme.accent })
        else
            p:line(l[1], l[2], l[3], l[4], { thickness = 1, color = D.faded(theme.muted, 60) })
        end
    end
    local best, near = nil, math.huge
    local q = query:lower()
    for _, d in ipairs(screen.nodes) do
        local n = d.n
        local have, place = owned.set[n.id], plan.place[n.id]
        local color = n.id == plan.start and theme.text or have and theme.success or place and theme.accent or plan.broken[n.id] and theme.error or nil
        if s >= ART_AT and (n.notable or n.keystone) and type(n.icon) == "string" and n.icon:find("%.dds$") then
            p:image(d.x - d.r, d.y - d.r, n.icon, { size = d.r * 2, tint = color and { 255, 255, 255, 255 } or { 255, 255, 255, 110 } })
            p:circle(d.x, d.y, d.r, { color = { 0, 0, 0, 0 }, border = color or D.faded(theme.muted, 140), border_width = color and 2.5 or 1 })
        elseif color then
            p:circle(d.x, d.y, d.r, { color = color })
        else
            p:circle(d.x, d.y, d.r, { color = D.faded(theme.muted, n.start and 60 or 120) })
        end
        if #q > 1 and Tree.name(plan.graph, class, n):lower():find(q, 1, true) and d.x > 12 and d.x < w - 12 and d.y > 12 and d.y < h - 12 then
            p:circle(d.x, d.y, math.min(d.r + 5, 11), { color = { 0, 0, 0, 0 }, border = theme.warning, border_width = 2 })
        end
        if s >= NUMBERS_AT and place and not n.notable and not n.keystone then
            p:text(d.x, d.y - 6, tostring(place), { size = 10, color = { 8, 10, 16, 255 }, align = "center" })
        end
        if s >= NAMES_AT and color and (n.notable or n.keystone) and d.y + d.r + 16 < h then
            p:text(d.x, d.y + d.r + 2, Tree.name(plan.graph, class, n), { size = 11, color = theme.text, align = "center", outline = { 0, 0, 0, 220 } })
        end
        if hovered and mx then
            local far = (mx - d.x) ^ 2 + (my - d.y) ^ 2
            if far < near and far < math.max(PICK, d.r) ^ 2 then best, near = d, far end
        end
    end
    if clicked and best and view.moved < CLICK_SLIP then Tree.toggle(guide, stage, class, best.n.id, first) end
    if not down then view.moved = 0 end
    if best then
        plan = Tree.plan(guide, stage, class) or plan
        tooltip(p, w, h, theme, guide, plan, class, best)
    end
    if screen.thinned then p:text(12, h - 24, "Zoom in to see the small passives", { size = 12, color = theme.muted }) end
end

local function bar()
    if kit.button("Whole plan", { kind = "ghost", icon = W.icon("maximize-2") }) then view.fit = "plan" end
    kit.same_line()
    if kit.button("My start", { kind = "ghost", icon = W.icon("crosshair") }) then view.fit = "start" end
    kit.same_line()
    if kit.button("Zoom in", { kind = "ghost", icon = W.icon("plus") }) and view.scale then view.scale = math.min(NEAR, view.scale * 1.4) end
    kit.same_line()
    if kit.button("Zoom out", { kind = "ghost", icon = W.icon("minus") }) and view.scale then view.scale = math.max(FAR, view.scale / 1.4) end
end

local function follow_note(theme)
    local mc = Store.module("story")
    if mc.guide == true and mc.guide_passives ~= false then return end
    Parts.link("Not in use yet", "Turn on the leveling guide", "story", nil, { icon = "alert-triangle", color = theme.warning })
end

local function plan_card(theme, guide, plan, class)
    kit.card("Your plan", function()
        follow_note(theme)
        if #guide.stages > 1 then
            local names = {}
            for i, s in ipairs(guide.stages) do names[i] = "Level " .. s.from .. " to " .. s.to end
            local ch, k = kit.dropdown("tree_stage", names, stage, { width = kit.width() })
            if ch then
                stage = k
                plan = Tree.plan(guide, stage, class) or plan
            end
        end
        local have, all = 0, #plan.order
        for _, id in ipairs(plan.order) do
            if owned.set[id] then have += 1 end
        end
        kit.kv("Points you have", have .. " of " .. all)
        kit.meter(all > 0 and have / all or 0)
        if #plan.loose > 0 then
            kit.callout("warning", #plan.loose .. " points are not connected. The bot skips them.")
            if kit.button("Connect them", { kind = "primary", icon = W.icon("plus") }) then Tree.connect(guide, stage, class, first) end
        end
        if plan.cut > 0 or plan.extra > 0 then
            kit.text("Start changed for your " .. tostring(class) .. ": " .. plan.extra .. " points added, " .. plan.cut .. " left out.", { muted = true })
        end
    end)
    return plan
end

local function change_card(guide, class)
    kit.card("Change it", function()
        kit.text("Click a passive to add it, click it again to remove it.", { muted = true })
        kit.text("When should new points be taken?")
        local ch, i = kit.segmented("tree_first", { "First", "Last" }, first and 1 or 2)
        if ch then first = i == 1 end
        if Tree.can_undo(guide, class) and kit.button("Undo", { kind = "secondary", icon = W.icon("undo-2") }) then Tree.undo(guide, class) end
        if Tree.changed(guide, class) and kit.button("Back to the guide", { kind = "ghost", icon = W.icon("trash-2") }) then Tree.reset(guide, class) end
    end)
end

local function find_card(theme)
    kit.card("Find a passive", function()
        local ch, v = kit.input("tree_find", query, { hint = "e.g. Attack Speed" })
        if ch then query = v end
        kit.space(4)
        local legend = { { theme.success, "You have it" }, { theme.accent, "In your plan" }, { theme.error, "Not connected" }, { theme.warning, "Found by your search" } }
        kit.canvas(nil, #legend * LEGEND_ROW, function(p)
            local w = p:size()
            for i, row in ipairs(legend) do
                local y = (i - 1) * LEGEND_ROW
                p:circle(8, y + 11, 5, i == #legend and { color = { 0, 0, 0, 0 }, border = row[1], border_width = 2 } or { color = row[1] })
                p:text(24, y + 3, D.fit(p, row[2], w - 24, { size = 12 }), { size = 12, color = theme.text2 })
            end
        end)
    end)
end

function P.draw(theme)
    local guide = Leveling.guide()
    local class = class_of() or guide.class
    local me = core.object_manager.get_local_player()
    local level = me and me:get_level() or 1
    if not stage or not guide.stages[stage] or view.guide ~= guide then
        local _, k = Leveling.stage(guide, level)
        stage, view.guide, view.fit = k, guide, "start"
    end
    local plan = Tree.plan(guide, stage, class)
    if not plan then
        kit.card(guide.name, function()
            kit.space(60)
            kit.empty("network", "No tree yet", "Log in with a character, then it shows up here.")
            kit.space(60)
        end)
        return
    end
    read_owned(plan.graph, class, core.get_update_time())
    kit.columns({ 1, 3 }, function(col)
        if col == 1 then
            plan = plan_card(theme, guide, plan, class)
            change_card(guide, class)
            find_card(theme)
            return
        end
        kit.card(guide.name, function()
            bar()
            kit.canvas(nil, HEIGHT, function(p) paint(p, theme, guide, Tree.plan(guide, stage, class) or plan, class) end, { fill = true })
            kit.text("Drag to move, scroll to zoom.", { muted = true })
        end)
    end)
end

return P
