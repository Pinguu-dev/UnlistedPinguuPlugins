local H = require("bot.hideouts")

local V = {}

local STEPS = { "Travel", "Beacon", "Maps", "Chest" }
local MAP_HEIGHT = 150
local MARGIN = 26
local TRAIL_RANGE = 8
local MIN_SPAN = 4

local panel = nil
local layout = {}
local reward = {}

local function alpha(c, a)
    return { c[1], c[2], c[3], a }
end

local function same(a, b)
    return a ~= nil and b ~= nil and a.x == b.x and a.y == b.y
end

local function fit(p, text, width, opts)
    if p:measure(text, opts) <= width then return text end
    while #text > 1 and p:measure(text .. "...", opts) > width do text = text:sub(1, -2) end
    return text .. "..."
end

local function wrap(p, text, width, lines, opts)
    local out, line = {}, ""
    for word in text:gmatch("%S+") do
        local longer = line == "" and word or line .. " " .. word
        if line == "" or #out == lines - 1 or p:measure(longer, opts) <= width then
            line = longer
        else
            out[#out + 1] = line
            line = word
        end
    end
    out[#out + 1] = line
    for i, l in ipairs(out) do out[i] = fit(p, l, width, opts) end
    return out
end

function V.headline(phase, in_map, inside, chest)
    local d = H.data()
    if chest == "loot" then return "Collecting the reward" end
    if chest == "open" then return "Opening the reward chest" end
    if chest == "waiting" then return "Waiting for the reward chest" end
    if inside then return phase == 2 and "Using the Precursor Beacon" or "Leaving the Player Hideout" end
    if in_map and d.now then
        local name = tostring(d.now.name)
        if d.map then return "Modified map: " .. name end
        if d.route and d.route.kind == "uncover" then return "Uncovering the Atlas: " .. name end
        return "On the way: " .. name
    end
    if phase == 2 then return "Entering the Player Hideout" end
    return "Preparing the next map"
end

local function draw_steps(p, theme, phase)
    local w = p:size()
    local done, total = H.progress()
    local cell = w / #STEPS
    for i = 1, #STEPS - 1 do
        p:line(cell * (i - 0.5) + 11, 10, cell * (i + 0.5) - 11, 10, { thickness = 2, color = i < phase and theme.success or alpha(theme.muted, 80) })
    end
    for i, name in ipairs(STEPS) do
        local x = cell * (i - 0.5)
        local color = i < phase and theme.success or i == phase and theme.accent or theme.muted
        p:circle(x, 10, 8, { color = alpha(color, i <= phase and 60 or 20), border = color, border_width = 2 })
        if i < phase then p:icon(x, 4, "check", { size = 12, color = color, align = "center" }) end
        if i == phase then p:circle(x, 10, 3.5, { color = color }) end
        if i == 3 and total > 0 and phase >= 3 then name = name .. " " .. done .. "/" .. total end
        p:text(x, 22, name, { size = 11, font = i == phase and "semibold" or "regular", color = i == phase and theme.text or theme.muted, align = "center" })
    end
end

local function draw_now(p, theme, headline, status)
    local w = p:size()
    p:text(0, 0, fit(p, headline, w, { size = 13, font = "semibold" }), { size = 13, font = "semibold", color = theme.text })
    for i, line in ipairs(wrap(p, status, w, 2, { size = 11 })) do
        p:text(0, 4 + i * 14, line, { size = 11, color = theme.text2 })
    end
end

local function build(w, h, phase, flip)
    local d = H.data()
    local path = d.route and d.route.path or {}
    local spots, seen = {}, {}
    local function add(n, kind)
        local key = n.x .. "," .. n.y
        if seen[key] then return end
        seen[key] = true
        spots[#spots + 1] = { x = n.x, y = n.y, name = n.name, kind = kind }
    end
    if d.now then add(d.now, "now") end
    if #path > 0 then add(path[#path], "target") end
    if phase >= 3 or (d.route and d.route.kind == "modified") then
        for _, n in ipairs(d.run or {}) do add(n, n.done and "done" or "modified") end
    end
    for _, n in ipairs(path) do add(n, "step") end
    for _, n in ipairs(d.trail or {}) do
        if d.now and math.abs(n.x - d.now.x) <= TRAIL_RANGE and math.abs(n.y - d.now.y) <= TRAIL_RANGE then add(n, "done") end
    end
    if #spots == 0 then return { spots = spots, path = {}, links = {} } end
    local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
    for _, s in ipairs(spots) do
        x0, x1 = math.min(x0, s.x), math.max(x1, s.x)
        y0, y1 = math.min(y0, s.y), math.max(y1, s.y)
    end
    local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    local scale = math.min((w - MARGIN * 2) / math.max(MIN_SPAN, x1 - x0), (h - MARGIN * 2) / math.max(MIN_SPAN, y1 - y0))
    local function at(n)
        local dy = (n.y - cy) * scale
        return { w / 2 + (n.x - cx) * scale, h / 2 + (flip and -dy or dy) }
    end
    local function inside(q)
        return q[1] >= 4 and q[1] <= w - 4 and q[2] >= 4 and q[2] <= h - 4
    end
    for _, s in ipairs(spots) do s.at = at(s) end
    local line = {}
    local reached = H.route_index()
    for i, n in ipairs(path) do
        if i >= math.max(1, reached) then line[#line + 1] = at(n) end
    end
    if reached == 0 and d.now and #line > 0 and math.abs(path[1].x - d.now.x) <= 3 and math.abs(path[1].y - d.now.y) <= 3 then
        table.insert(line, 1, at(d.now))
    end
    local links = {}
    for _, l in ipairs(H.around) do
        local a, b = at(l[1]), at(l[2])
        if inside(a) and inside(b) then links[#links + 1] = { a, b } end
    end
    return { spots = spots, path = line, links = links }
end

local function draw_map(p, theme, phase, flip)
    local w, h = p:size()
    if layout.version ~= H.version or layout.w ~= w or layout.h ~= h or layout.phase ~= phase or layout.flip ~= flip then
        layout = build(w, h, phase, flip)
        layout.version, layout.w, layout.h, layout.phase, layout.flip = H.version, w, h, phase, flip
    end
    p:rect(0, 0, w, h, { color = { 0, 0, 0, 70 }, rounding = 8 })
    if #layout.spots == 0 then
        p:text(w / 2, h / 2 - 7, "The route shows up with the next map", { size = 11, color = theme.muted, align = "center" })
        return
    end
    for _, l in ipairs(layout.links) do
        p:line(l[1][1], l[1][2], l[2][1], l[2][2], { thickness = 1, color = alpha(theme.muted, 60) })
    end
    if #layout.path > 1 then p:polyline(layout.path, { thickness = 3, color = theme.accent }) end
    local now, target = nil, nil
    for _, s in ipairs(layout.spots) do
        local x, y = s.at[1], s.at[2]
        if s.kind == "done" then
            p:circle(x, y, 5, { color = theme.success })
        elseif s.kind == "modified" then
            p:circle(x, y, 5, { color = alpha(theme.warning, 70), border = theme.warning, border_width = 2 })
        elseif s.kind == "step" then
            p:circle(x, y, 4, { color = theme.accent })
        elseif s.kind == "target" then
            target = s
            p:circle(x, y, 7, { color = alpha(theme.warning, 70), border = theme.warning, border_width = 2 })
            p:circle(x, y, 2.5, { color = theme.warning })
        else
            now = s
            local pulse = theme.reduce_motion and 0 or math.sin(p:time() * 4) * 2
            p:circle(x, y, 9 + pulse, { border = alpha(theme.text, 110), border_width = 1.5 })
            p:circle(x, y, 5, { color = theme.text })
        end
    end
    local function label(s, dy, color)
        if not s or not s.name then return end
        local text = fit(p, s.name, w - 8, { size = 11, font = "semibold" })
        local half = p:measure(text, { size = 11, font = "semibold" }) / 2
        p:text(math.max(half + 4, math.min(w - half - 4, s.at[1])), s.at[2] + dy, text, { size = 11, font = "semibold", color = color, align = "center", outline = { 0, 0, 0, 220 } })
    end
    local below = now ~= nil and target ~= nil and target.at[2] >= now.at[2]
    label(target, below and 7 or -20, theme.warning)
    label(now, below and -22 or 8, theme.text)
end

local function reward_text()
    local d = H.data()
    local text = d.map and d.map.reward or d.route and d.route.reward or d.visit and d.visit.reward
    if not text then return "-" end
    if reward.version ~= H.version or reward.name ~= text then
        local value = H.value(text)
        reward = { version = H.version, name = text, text = value and string.format("%s (~%d ex)", text, math.floor(value + 0.5)) or text }
    end
    return reward.text
end

function V.next_text(phase)
    local n, left = H.next_stop()
    if n then return tostring(n.name or "modified map") .. (left > 1 and (" (" .. left .. " maps to go)") or "") end
    if phase == 4 then return "Next Player Hideout" end
    if phase == 3 and H.data().map then return "Reward chest" end
    return "-"
end

function V.render(theme, bot, mc)
    local ph = bot.by_id.playerhideout
    local chest, inside = ph.chest_state(), ph.inside()
    local phase = H.phase(chest, inside)
    local headline = V.headline(phase, bot.phase == "map", inside, chest)
    local status = tostring(bot.status)
    panel = panel or core.hud.panel({ id = "copilot_hideout", title = "Player Hideouts", x = -24, y = 200, width = 260 })
    panel:canvas(38, function(p) draw_steps(p, theme, phase) end)
    panel:canvas(48, function(p) draw_now(p, theme, headline, status) end)
    panel:value("Reward", reward_text())
    panel:value("Next", V.next_text(phase))
    panel:canvas(MAP_HEIGHT, function(p) draw_map(p, theme, phase, mc.hideout_flip == true) end)
end

return V
