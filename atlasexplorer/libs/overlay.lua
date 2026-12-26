local World = require("world")
local Finds = require("finds")
local Pen = require("pen")

local alpha = Pen.alpha
local Overlay = { beacon = nil }
local ROW, SLACK, BEACON_MS = 16, 60, 6000
local INK = { 8, 12, 21, 255 }

local where = {}

function Overlay.draw(p, k, now, o)
    if Overlay.beacon and now > Overlay.beacon.till then Overlay.beacon = nil end
    local group = Finds.BY[o.group]
    local marks = o.marks and group ~= nil
    if not marks and not o.track and not Overlay.beacon and o.oriented then return nil end
    local buf, count = core.endgame.get_node_points({ packed = true })
    if type(buf) ~= "buffer" then return nil end
    local th = core.ui.theme()
    local w, h = p:size()
    local pulse = th.reduce_motion and 0.5 or (p:time() * 0.8) % 1
    table.clear(where)
    local lo, hi = nil, nil
    for i = 0, count - 1 do
        local at = i * ROW
        local x, y = buffer.readi32(buf, at), buffer.readi32(buf, at + 4)
        local px, py = buffer.readf32(buf, at + 8), buffer.readf32(buf, at + 12)
        local n = World.find(x, y)
        if n then
            where[n] = { px, py }
            if not lo or y < lo[1] then lo = { y, py } end
            if not hi or y > hi[1] then hi = { y, py } end
            if marks and Finds.match[n] and World.status[n] ~= World.DONE and px > -SLACK and px < w + SLACK and py > -SLACK and py < h + SLACK then
                p:circle(px, py, 30 * k, { color = alpha(group.color, 70), edge = alpha(group.color, 0) })
                p:circle(px, py, 19 * k, { border = alpha(group.color, 230), border_width = 2.4 * k })
            end
        end
    end
    if o.track then
        for _, leg in ipairs(o.track.legs) do
            for q = 2, #leg.path do
                local a, b = where[leg.path[q - 1]], where[leg.path[q]]
                if a and b then
                    p:line(a[1], a[2], b[1], b[2], { thickness = 10 * k, color = alpha(o.gold, 55) })
                    p:line(a[1], a[2], b[1], b[2], { thickness = 3 * k, color = alpha(o.gold, 240) })
                end
            end
        end
        for i in pairs(o.track.on) do
            local a, stop = where[i], o.track.stop[i]
            if a and stop then
                p:circle(a[1], a[2], (20 + 16 * pulse) * k, { border = alpha(o.gold, 230 * (1 - pulse)), border_width = 3 * k })
                p:circle(a[1] + 18 * k, a[2] - 18 * k, 11 * k, { color = o.gold })
                p:text(a[1] + 18 * k, a[2] - 26 * k, tostring(stop), { size = 13 * k, font = "bold", align = "center", color = INK })
            elseif a then
                p:circle(a[1], a[2], 6 * k, { color = o.gold })
            end
        end
    end
    local b = Overlay.beacon and where[Overlay.beacon.i]
    if b then
        local left = math.clamp((Overlay.beacon.till - now) / 1200, 0, 1)
        for q = 0, 2 do
            local t = (pulse + q / 3) % 1
            p:circle(b[1], b[2], (16 + 70 * t) * k, { border = alpha(th.accent, 235 * (1 - t) * left), border_width = 3 * k })
        end
    end
    if lo and hi and hi[1] - lo[1] >= 4 and math.abs(hi[2] - lo[2]) > 4 then return hi[2] > lo[2] and 1 or -1 end
    return nil
end

function Overlay.mark(i, now)
    Overlay.beacon = { i = i, till = now + BEACON_MS }
end

return Overlay
