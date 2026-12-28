local Bot = require("bot.init")
local Store = require("bot.store")
local Tasks = require("bot.tasks")
local Move = require("bot.move")
local W = require("bot.widgets")
local Overlay = require("bot.overlay")
local Lock = require("bot.baglock")
local Picker = require("bot.markpicker")
local D = require("draw")

local UI = {}

local kit = core.ui.kit

local HEADER_H = 58
local PAGES = {
    { "Home", require("bot.pages.home") },
    { "Story", require("bot.pages.story") },
    { "Maps", require("bot.pages.maps") },
    { "Content", require("bot.pages.content") },
    { "Loot", require("bot.pages.loot") },
    { "Town", require("bot.pages.town") },
    { "Safety", require("bot.pages.safety") },
    { "Statistics", require("bot.pages.statistics") },
    { "More", require("bot.pages.more") },
}
local TABS = {}
for i, page in ipairs(PAGES) do TABS[i] = page[1] end

local tab = 1
local picker_error = nil

local function draw_state(p, theme)
    local w, h = p:size()
    local color = Bot.running and theme.success or theme.muted
    p:rect(0, 0, w, h, { color = Bot.running and D.faded(theme.success, 22) or { 0, 0, 0, 50 }, rounding = 12, border = D.faded(color, Bot.running and 150 or 50), border_width = 1 })
    p:circle(24, h / 2, 6, { color = color })
    local maps, value = Bot.stats.per_hour()
    local right = w - 18
    p:text(right, 10, string.format("%.1f maps per hour", maps), { size = 13, font = "semibold", color = theme.text2, align = "right" })
    p:text(right, 30, string.format("%.2f div per hour", value), { size = 12, color = theme.muted, align = "right" })
    local status = tostring(Bot.status):gsub("^%l", string.upper)
    p:text(44, 8, Bot.running and "The bot is running" or "The bot is off", { size = 16, font = "semibold", color = theme.text })
    p:text(44, 31, D.fit(p, status, w - 220, { size = 12 }), { size = 12, color = theme.text2 })
end

local function header(theme)
    local c = Store.cfg()
    kit.canvas(nil, HEADER_H, function(p) draw_state(p, theme) end)
    kit.space(4)
    if kit.button(Bot.running and "Stop" or "Start", { kind = Bot.running and "danger" or "primary", icon = W.icon(Bot.running and "square" or "play") }) then
        Bot.toggle()
    end
    kit.same_line()
    if kit.button(Bot.stop_after_map and "Stops after this map" or "Stop after this map", { kind = Bot.stop_after_map and "primary" or "secondary", icon = W.icon("clock") }) then
        Bot.stop_after_map = not Bot.stop_after_map
    end
    kit.same_line()
    W.key_button("hotkey", c.hotkey, function(vk)
        c.hotkey = vk
        Store.touch()
    end, { prefix = "Start/stop key: ", kind = "ghost", icon = W.icon("keyboard") })
    if #Bot.errors > 0 then kit.callout("error", table.concat(Bot.errors, "\n"), { title = "Parts of the bot that failed to load" }) end
end

function UI.workspace()
    local theme = core.ui.theme()
    header(theme)
    kit.space(6)
    if Bot.ui_page then
        tab = math.max(1, math.min(#PAGES, tonumber(Bot.ui_page) or table.find(TABS, Bot.ui_page) or tab))
        Bot.ui_page = nil
    end
    local _, t = kit.tabs("bot_tabs", TABS, tab)
    tab = t
    kit.space(4)
    PAGES[tab][2].draw(theme)
    Store.flush()
end

local overlay_error = nil

function UI.render(theme)
    local exped = Bot.by_id.expedition
    if exped and exped.overlay then
        local ok, err = pcall(exped.overlay, theme)
        if not ok and exped.overlay_error ~= tostring(err) then
            exped.overlay_error = tostring(err)
            core.log_warning("Bot: expedition overlay: " .. tostring(err))
        end
    end
    local ok, err = pcall(Overlay.render, theme)
    if not ok and overlay_error ~= tostring(err) then
        overlay_error = tostring(err)
        core.log_warning("Bot: overlay: " .. overlay_error)
    end
    local okP, errP = pcall(Picker.render, theme)
    if not okP and picker_error ~= tostring(errP) then
        picker_error = tostring(errP)
        core.log_warning("Bot: picking maps: " .. picker_error)
    end
    local depth = core.render.set_depth
    if depth then depth("top") end
    Lock.render(theme)
    if depth then depth("world") end
    if not Bot.running then return end
    local cur = Tasks.current
    local way = Store.cfg().overlay.way
    local loot = Bot.by_id.loot
    local drops = loot and Store.module("loot").overlay and loot.visible() or {}
    if #drops == 0 and not (way and (Move.path and #Move.path > 1 or cur and cur.cell)) then return end
    local wp = core.render.world()
    if not wp then return end
    if way and Move.path and #Move.path > 1 then
        local me = core.object_manager.get_local_player()
        local pos = me and me:get_position()
        if pos then
            local first = Move.nearest_index(pos, Move.path)
            local near = {}
            for i = first, math.min(#Move.path, first + 80), 2 do near[#near + 1] = Move.path[i] end
            if #near > 1 then
                wp:path(near, { grid = true, width = 6, glow = 8, gradient = { { 255, 255, 255, 170 }, theme.accent }, flow = 300, flow_length = 90, fade_ends = 0.25 })
            end
        end
    end
    if way and cur and cur.cell then
        local w = core.nav.grid_to_world(cur.cell.x, cur.cell.y)
        if w then
            wp:ring(w.x, w.y, 60, { width = 5, glow = 14, color = theme.accent })
            wp:text(w.x, w.y, Overlay.task_title(cur.label), { size = 14, font = "semibold", color = theme.accent, lift = 160 })
        end
    end
    for _, f in ipairs(drops) do
        local w = core.nav.grid_to_world(f.x, f.y)
        if w then wp:ring(w.x, w.y, 25, { width = 3, glow = 6, color = { 255, 210, 90, 200 } }) end
    end
end

return UI
