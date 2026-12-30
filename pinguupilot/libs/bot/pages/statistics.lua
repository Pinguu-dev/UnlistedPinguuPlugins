local Bot = require("bot.init")
local W = require("bot.widgets")

local S = {}

local kit = require("kit")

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

local function duration(seconds)
    local minutes = math.floor((seconds or 0) / 60)
    if minutes < 60 then return minutes, "min" end
    return minutes // 60, string.format("h %d min", minutes % 60)
end

local function reason(text)
    return (tostring(text or "-"):gsub("^%l", string.upper))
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
    local hours, rest = duration(t.seconds)
    local tiles = {
        { "Maps", t.maps, "map" },
        { "Maps per hour", string.format("%.1f", maps), "gauge" },
        { "Loot worth", string.format("%.1f", t.value), "gem", "div" },
        { "Loot per hour", string.format("%.1f", value), "trending-up", "div" },
        { "Time in maps", hours, "clock", rest },
        { "Kills", t.kills, "swords" },
        { "Items picked up", t.loot, "package" },
        { "Deaths", t.deaths, "skull" },
    }
    kit.grid(#tiles, function(i)
        kit.stat(tiles[i][1], tiles[i][2], { icon = W.icon(tiles[i][3]), unit = tiles[i][4] })
    end, { min = 220 })
    if #data.maps == 0 then
        kit.card("Your maps", function() kit.empty("map", "No maps yet", "Finished maps show up here.") end)
    else
        local shown = math.min(CHART_MAPS, #data.maps)
        kit.card(shown == 1 and "Loot of your last map, in Divine Orbs" or "Loot of your last " .. shown .. " maps, in Divine Orbs", function()
            kit.chart(values(data), { kind = "bars", height = 110, min = 0 })
        end)
        kit.card("Last maps", function()
            local rows = {}
            for i = 1, math.min(TABLE_MAPS, #data.maps) do
                local m = data.maps[i]
                rows[i] = { m.name, W.fmt_time(m.seconds), m.kills, m.loot, string.format("%.2f", m.value or 0), m.deaths, { reason(m.reason), m.reason == GOOD and "good" or "warning" } }
            end
            kit.table("bot_maps", { "Map", "Time", "Kills", "Items", "Div", "Deaths", "Left because" }, rows, { weights = { 3, 1, 1, 1, 1, 1, 2 } })
        end)
    end
    reset_button()
end

return S
