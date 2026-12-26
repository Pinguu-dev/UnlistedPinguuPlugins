local Hunt = require("hunt")
local Route = require("route")
local Skin = require("skin")

local alpha = Skin.alpha
local RARE = { 255, 214, 92, 255 }
local STEPS = 22
local BEAM = 130

local Trace = {}

function Trace.draw()
    local aim = Hunt.aim()
    if not aim then return end
    local wp = core.render.world()
    if not wp then return end
    local still = core.ui.theme().reduce_motion
    if #Route.points > 1 then
        local line, leg = {}, Route.points[Route.at].leg
        for i = Route.at, math.min(#Route.points, Route.at + STEPS) do
            local q = Route.points[i]
            if q.leg ~= leg then break end
            line[#line + 1] = { x = q.wx, y = q.wy }
        end
        if #line > 1 then
            wp:path(line, { width = 7, glow = 20, gradient = { alpha(RARE, 210), alpha(RARE, 90) }, flow = still and 0 or 260, flow_length = 90, fade_ends = 60 })
        end
    end
    if aim.live and aim.far < BEAM then
        wp:ring(aim.wx, aim.wy, 65, { width = 5, glow = 18, color = alpha(RARE, 220) })
        wp:beam(aim.wx, aim.wy, 420, { color = alpha(RARE, 120), width = 16 })
    end
end

return Trace
