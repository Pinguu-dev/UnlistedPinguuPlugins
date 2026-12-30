local King = require("bot.king")
local Rite = require("bot.rite")
local Items = require("bot.items")
local D = require("draw")

local V = { note = nil }

local PIN_MS, PIN_STEP_MS = 60000, 250
local LOOK_MS, OPEN_MS, OPEN_TRIES, GLIDE_MS = 200, 2000, 4, 600
local POINT = 16
local MAX_TEXT = 60
local INK = { 10, 14, 22, 255 }
local PURPLE = { 196, 140, 255, 255 }

local path = { nodes = nil, rows = {}, pins = {}, read_at = -math.huge }
local open, open_at = false, -math.huge
local goal = nil

local function number(x, y)
    return (x + 32768) * 65536 + y + 32768
end

local function short(line)
    for _, w in ipairs(Rite.WANTED) do
        if Rite.matches(w, line) then return w.label end
    end
    local text = Rite.plain(line):gsub("^Foretold %a+: ", "")
    return #text > MAX_TEXT and text:sub(1, MAX_TEXT - 3) .. "..." or text
end

local function rows_of(nodes)
    if path.nodes == nodes then return path.rows end
    local rows, pins = {}, {}
    for i, n in ipairs(nodes) do
        local bonus, tags = {}, {}
        for _, m in ipairs(n.mods or {}) do
            for _, line in ipairs(Items.mod_lines(m)) do
                bonus[#bonus + 1] = Rite.plain(line)
                tags[#tags + 1] = short(line)
            end
        end
        for line in tostring(n.text or ""):gmatch("[^\n]+") do tags[#tags + 1] = short(line) end
        local key = number(n.x, n.y)
        pins[key] = path.pins[key] or { at = -math.huge }
        pins[key].name = pins[key].name or n.name
        rows[i] = { x = n.x, y = n.y, key = key, pin = pins[key], bonus = table.concat(bonus, ", "), tags = tags }
    end
    path.nodes, path.rows, path.pins = nodes, rows, pins
    return rows
end

local function read_pin(rows, now)
    if now - path.read_at < PIN_STEP_MS then return end
    for _, r in ipairs(rows) do
        if now - r.pin.at >= PIN_MS then
            path.read_at, r.pin.at = now, now
            for _, n in ipairs(core.endgame.get_nodes({ near = { x = r.x, y = r.y }, radius = 1 }) or {}) do
                if n.x == r.x and n.y == r.y then
                    r.pin.name = n.name or n.area_name
                    r.pin.state = n.state.completed and "Done" or n.state.failed and "Failed" or n.state.in_progress and "Running" or "Open"
                end
            end
            return
        end
    end
end

function V.rows(now)
    local nodes = King.line(now)
    if #nodes == 0 then nodes = Rite.route or nodes else Rite.route = nil end
    local rows = rows_of(nodes)
    if not Rite.route then read_pin(rows, now) end
    return rows
end

function V.show()
    goal = { tries = 0, at = -math.huge }
    V.note = nil
end

local function middle(rows)
    local x, y = 0, 0
    for _, r in ipairs(rows) do x, y = x + r.x, y + r.y end
    return { x = math.round(x / #rows), y = math.round(y / #rows) }
end

function V.tick(now)
    if Rite.placed then
        Rite.placed = nil
        V.show()
    end
    if not goal or now - goal.at < LOOK_MS then return end
    goal.at = now
    if core.get_stage() ~= core.stage.IN_GAME then return end
    if core.endgame.is_open() == true then
        goal.seen = goal.seen or now
        if now - goal.seen < GLIDE_MS then return end
        local rows = V.rows(now)
        if #rows > 0 then
            local ok, why = core.endgame.center_camera(middle(rows))
            if not ok then core.log("Rite: the Atlas does not move to the path: " .. tostring(why)) end
        end
        goal = nil
        return
    end
    goal.seen = nil
    if goal.sent and now - goal.sent < OPEN_MS then return end
    if goal.tries >= OPEN_TRIES then
        goal = nil
        V.note = "The Atlas does not open here. Open it yourself, the path is marked there."
        core.log("Rite: " .. V.note)
        return
    end
    goal.tries, goal.sent = goal.tries + 1, now
    local ok, why = core.game_ui.open("atlas", { direct = true })
    if not ok then core.log("Rite: opening the Atlas: " .. tostring(why)) end
end

local function label(p, x, y, k, theme, title, tags, color)
    local a, b = { size = 14 * k, font = "semibold", color = theme.text, align = "center" }, { size = 13 * k, color = color, align = "center" }
    local w = p:measure(title, a)
    for _, t in ipairs(tags) do w = math.max(w, (p:measure(t, b))) end
    w += 20 * k
    p:rect(x - w / 2, y, w, (26 + 18 * #tags) * k, { color = D.faded(INK, 225), rounding = 7 * k, border = color, border_width = 1 })
    p:text(x, y + 4 * k, title, a)
    for i, t in ipairs(tags) do p:text(x, y + (5 + 18 * i) * k, t, b) end
end

function V.render(theme)
    Rite.draw()
    local now = core.get_update_time()
    if now - open_at >= LOOK_MS then open_at, open = now, core.endgame.is_open() == true end
    if not open then
        if not goal and not Rite.active then Rite.route = nil end
        return
    end
    local rows = V.rows(now)
    if #rows == 0 then return end
    local buf, count = core.endgame.get_node_points({ packed = true })
    if type(buf) ~= "buffer" then return end
    local at = {}
    for i, r in ipairs(rows) do at[r.key] = i end
    local points = {}
    for i = 0, count - 1 do
        local o = i * POINT
        local row = at[number(buffer.readi32(buf, o), buffer.readi32(buf, o + 4))]
        if row then points[row] = { buffer.readf32(buf, o + 8), buffer.readf32(buf, o + 12) } end
    end
    if core.render.set_depth then core.render.set_depth("auto") end
    local p = core.render.painter()
    if p then
        local _, h = p:size()
        local k = math.max(0.75, h / 1080)
        for i = 2, #rows do
            local a, b = points[i - 1], points[i]
            if a and b then p:line(a[1], a[2], b[1], b[2], { thickness = 4 * k, color = D.faded(PURPLE, 170) }) end
        end
        for i, r in ipairs(rows) do
            local c = points[i]
            if c then
                local done = r.pin.state == "Done"
                local color = done and theme.success or r.pin.state == "Failed" and theme.error or PURPLE
                p:circle(c[1], c[2], 34 * k, { color = D.faded(color, 90), edge = D.faded(color, 0) })
                p:circle(c[1], c[2], 16 * k, { color = color, border = INK, border_width = 2 * k })
                p:text(c[1], c[2] - 10 * k, tostring(i), { size = 17 * k, font = "bold", align = "center", color = INK })
                label(p, c[1], c[2] + 22 * k, k, theme, (r.pin.name or "Map " .. i) .. (done and ", done" or ""), done and {} or r.tags, color)
            end
        end
    end
    if core.render.set_depth then core.render.set_depth() end
end

return V
