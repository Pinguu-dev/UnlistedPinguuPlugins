local Skin = require("skin")
local fit = require("fit")

local HEIGHT, GAP = 48, 12
local alpha = Skin.alpha
local LABEL, TITLE = { size = 11 }, { size = 14, font = "semibold" }

return function()
    local Bar = {}

    function Bar.draw(list, active, running)
        local picked = nil
        core.ui.kit.canvas(nil, HEIGHT, function(p)
            local w = (p:size() - GAP * (#list - 1)) / #list
            local time = Skin.theme().reduce_motion and 0 or p:time()
            for i, s in ipairs(list) do
                local x = (i - 1) * (w + GAP)
                local on = active == i
                local over, clicked = p:hit(x, 0, w, HEIGHT)
                if clicked then picked = i end
                Skin.tile(p, x, 0, w, HEIGHT, on, over, 10)
                if running and time > 0 then
                    local t = (time * 0.5 + i * 0.2) % 1
                    p:line(x + 12 + (w - 60) * t, HEIGHT - 1, x + 48 + (w - 60) * t, HEIGHT - 1, { color = alpha(Skin.MAIN, 200 * math.sin(t * math.pi)), thickness = 2 })
                end
                p:icon(x + 14, HEIGHT / 2 - 9, s.icon, { size = 18, color = s.warn and Skin.BAD or Skin.MAIN })
                p:text(x + 44, 8, s.label:upper(), { size = 10, font = "semibold", color = Skin.MUTED })
                p:text(x + 44, 22, fit(p, s.title, w * 0.56, TITLE), { size = 14, font = "semibold", color = s.warn and Skin.BAD or Skin.TEXT })
                local used = p:measure(fit(p, s.title, w * 0.56, TITLE), TITLE)
                local room = w - 44 - used - 40
                if room > 60 then p:text(x + w - 14, 24, fit(p, s.text, room, LABEL), { size = 11, align = "right", color = Skin.MUTED }) end
            end
        end)
        return picked
    end

    return Bar
end
