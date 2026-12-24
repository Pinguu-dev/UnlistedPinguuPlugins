local Bot = require("bot.init")
local W = require("bot.widgets")

local S = {}

local kit = core.ui.kit

local CHART_MAPS = 40
local TABLE_MAPS = 15
local GOOD = "map done"

local confirm = false
local chart = { maps = nil, values = {} }

local function values(data)
    if chart.maps ~= data.total.maps then
        chart.maps, chart.values = data.total.maps, {}
        for i = math.min(CHART_MAPS, #data.maps), 1, -1 do chart.values[#chart.values + 1] = data.maps[i].value or 0 end
    end
    return chart.values
end

local function reset_button()
    if not confirm then
        if kit.button("Reset statistics", { kind = "ghost", icon = "trash-2" }) then confirm = true end
        return
    end
    if kit.button("Really reset", { kind = "danger", icon = "trash-2" }) then
        Bot.stats.reset()
        confirm = false
    end
    kit.same_line()
    if kit.button("Keep them", { kind = "ghost" }) then confirm = false end
end

function S.draw()
    local data = Bot.stats.data()
    local t = data.total
    local maps, value = Bot.stats.per_hour()
    local tiles = {
        { "Maps", t.maps, "map", string.format("%.1f per hour", maps) },
        { "Loot worth", string.format("%.1f", t.value), "gem", string.format("div, %.2f per hour", value) },
        { "Time", W.fmt_time(t.seconds), "clock" },
        { "Kills", t.kills, "swords" },
        { "Items picked up", t.loot, "package" },
        { "Deaths", t.deaths, "skull" },
    }
    kit.grid(#tiles, function(i)
        kit.stat(tiles[i][1], tiles[i][2], { icon = W.icon(tiles[i][3]), unit = tiles[i][4] })
    end, { min = 200 })
    if #data.maps == 0 then
        kit.card("Your maps", function() kit.empty("map", "No maps yet", "Finished maps show up here.") end)
    else
        kit.card("Loot of the last " .. math.min(CHART_MAPS, #data.maps) .. " maps, in Divine Orbs", function()
            kit.chart(values(data), { kind = "bars", height = 110, min = 0 })
        end)
        kit.card("Last maps", function()
            local rows = {}
            for i = 1, math.min(TABLE_MAPS, #data.maps) do
                local m = data.maps[i]
                rows[i] = { m.name, W.fmt_time(m.seconds), m.kills, m.loot, string.format("%.2f", m.value or 0), m.deaths, { tostring(m.reason), m.reason == GOOD and "good" or "warning" } }
            end
            kit.table("bot_maps", { "Map", "Time", "Kills", "Items", "Div", "Deaths", "Left because" }, rows, { weights = { 3, 1, 1, 1, 1, 1, 2 } })
        end)
    end
    reset_button()
end

return S
