local Art = require("art")
local Skin = require("skin")

local HEIGHT, GAP, COUNT = 84, 30, 4
local alpha = Skin.alpha

return function(fit)
    local Steps = {}

    function Steps.draw(list, active, running)
        local th = core.ui.theme()
        local picked = nil
        core.ui.kit.canvas(nil, HEIGHT, function(p)
            local w = (p:size() - GAP * (COUNT - 1)) / COUNT
            local time = th.reduce_motion and 0 or p:time()
            for i, s in ipairs(list) do
                local x = (i - 1) * (w + GAP)
                local on = active == i
                local over, clicked = p:hit(x, 0, w, HEIGHT)
                if clicked then picked = i end
                if i < COUNT then
                    local x0, x1 = x + w + 4, x + w + GAP - 4
                    p:line(x0, HEIGHT / 2, x1, HEIGHT / 2, { color = alpha(th.muted, 90), thickness = 2 })
                    if running and time > 0 then
                        local t = (time * 1.2 - i * 0.25) % 1
                        p:circle(x0 + (x1 - x0) * t, HEIGHT / 2, 3.5, { color = th.accent2 })
                    else
                        p:circle((x0 + x1) / 2, HEIGHT / 2, 3, { color = th.muted })
                    end
                end
                Skin.tile(p, x, 0, w, HEIGHT, on, over, 12)
                local color = on and th.accent or th.text2
                p:circle(x + 32, HEIGHT / 2, 26, { color = alpha(color, on and 90 or 22), edge = alpha(color, 0) })
                p:circle(x + 32, HEIGHT / 2, 18, { color = alpha(th.ink, 200), border = alpha(color, on and 230 or 90), border_width = 1.5 })
                p:icon(x + 24, HEIGHT / 2 - 8, s.icon, { size = 16, color = color })
                local tx, room = x + 62, w - 74
                p:text(tx, 12, s.label, { size = 11, font = "medium", color = on and th.accent or th.muted })
                p:text(tx, 29, fit(p, s.title, room, { size = 16, font = "semibold" }), { size = 16, font = "semibold", color = th.text })
                p:text(tx, 54, fit(p, s.text, room, { size = 12 }), { size = 12, color = s.warn and th.warning or th.muted })
                local images = s.images or {}
                for n, id in ipairs(images) do
                    local path = Art.base(id)
                    if path then p:image(x + w - 8 - (#images - n + 1) * 22, 6, path, { width = 21, height = 21 }) end
                end
            end
        end)
        return picked
    end

    return Steps
end
