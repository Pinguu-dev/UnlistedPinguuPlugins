local Hunt = require("hunt")
local Route = require("route")
local Chart = require("chart")
local Card = require("card")
local Skin = require("skin")

local alpha = Skin.alpha
local WIDTH, LEFT, GAP = 214, 16, 7
local LOOK = 4
local TILT = 0.786
local SLIDE_MS, FADE_MS = 90, 220
local FLOOR = 0.74
local ALT = 0x12

local Side = {}
local seats, hovered, drawn_at = {}, nil, 0

function Side.reset()
    seats, hovered = {}, nil
end

local function heading(rec)
    local to = rec
    if Hunt.target == rec.id and #Route.points > 1 then to = Route.points[math.min(#Route.points, Route.at + LOOK)] end
    local dx, dy = to.x - Hunt.me.x, to.y - Hunt.me.y
    if dx == 0 and dy == 0 then return nil end
    return math.atan2(-(dx + dy) * TILT, dx - dy)
end

local function picks(most)
    local list = {}
    local aim = Hunt.aim()
    if aim then list[1] = aim end
    for _, rec in ipairs(Hunt.order) do
        if #list >= most then break end
        if rec ~= aim then list[#list + 1] = rec end
    end
    return list
end

local function settle(rec, y, dt, still)
    local s = seats[rec.id]
    if not s then
        s = { y = y, fade = 0 }
        seats[rec.id] = s
    end
    s.y = still and y or s.y + (y - s.y) * (1 - math.exp(-dt / SLIDE_MS))
    s.fade = still and 1 or math.min(1, s.fade + dt / FADE_MS)
    return s
end

function Side.draw(cfg)
    if Hunt.count == 0 or Chart.blocked() or Chart.large then
        Side.reset()
        return
    end
    if core.render.set_depth then core.render.set_depth("top") end
    local p, th, now = core.render.painter(), core.ui.theme(), core.get_update_time()
    local _, h = p:size()
    local k = math.clamp(h / 1080, 0.75, 2)
    local dt = math.clamp(now - drawn_at, 0, 100)
    drawn_at = now
    local x, top = LEFT * k, h * cfg.top / 100
    local y, floor = top, h * FLOOR
    local list, shown = {}, {}
    for _, rec in ipairs(picks(cfg.most)) do
        local box = Card.measure(p, rec, k, now, WIDTH * k)
        if y + box.h > floor and #list > 0 then break end
        local s = settle(rec, y, dt, th.reduce_motion)
        list[#list + 1] = { rec = rec, box = box, px = x, py = s.y, fade = s.fade, aim = Hunt.target == rec.id, hot = hovered == rec.id, angle = heading(rec), color = Card.color(rec) }
        shown[rec.id] = true
        y += box.h + GAP * k
    end
    for id in pairs(seats) do
        if not shown[id] then seats[id] = nil end
    end
    for i = #list, 1, -1 do
        local m = list[i]
        p:rect(x - 7 * k, m.py + 5 * k, 3 * k, m.box.h - 10 * k, { color = alpha(m.color, (m.aim and 255 or 130) * m.fade), rounding = 2 })
        Card.draw(p, m, k, th)
    end
    local more = Hunt.count - #list
    if more > 0 then p:text(x + 2 * k, y, "and " .. more .. " more on the map", { size = 12 * k, color = alpha(th.text2, 210), shadow = true }) end
    local over = nil
    if not cfg.alt or core.input.is_key_down(ALT) then
        for _, m in ipairs(list) do
            local hit, on = Card.press(m.rec.id, "s", m.px, m.py, m.box.w, m.box.h)
            if on then over = m.rec.id end
            if hit then Hunt.choose(m.rec.id) end
        end
    end
    hovered = over
end

return Side
