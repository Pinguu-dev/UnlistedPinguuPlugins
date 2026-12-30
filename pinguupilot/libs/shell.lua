local Nav = require("nav")
local Bot = require("bot.init")
local Store = require("bot.store")
local W = require("bot.widgets")
local D = require("draw")
local Search = require("settingsearch")
local Editor = require("bot.ruleeditor")

local S = {}

local kit = core.ui.kit
local faded = D.faded

local FILES = {
    home = "bot.pages.home", statistics = "bot.pages.statistics",
    skills = "bot.pages.skills", targets = "bot.pages.targets", safety = "bot.pages.safety", flasks = "flaskpage", orbwalker = "orbpage",
    goal = "bot.pages.goal", inmap = "bot.pages.inmap", waystones = "bot.pages.waystones", tablets = "bot.pages.tablets",
    content = "bot.pages.content", ritualshop = "bot.favourshop", loot = "bot.pages.loot",
    stash = "bot.pages.stash", trade = "bot.pages.trade", between = "bot.pages.between",
    story = "bot.pages.story", tree = "bot.pages.tree",
    controls = "bot.pages.controls", general = "bot.pages.general", profiles = "profilespage",
}
local GROUP_H, PAGE_H, GROUP_GAP = 40, 32, 6
local BUTTON_H, HEAD_H = 64, 52

local shown = nil

function S.page(id)
    return require(FILES[id])
end

local function run_button(theme)
    local clicked = false
    kit.canvas(nil, BUTTON_H, function(p)
        local w, h = p:size()
        local over, hit = p:hit(0, 0, w, h)
        clicked = hit
        local on = Bot.running
        if on then
            p:rect(0, 0, w, h, { color = faded(theme.success, over and 50 or 30), rounding = 12, border = faded(theme.success, 170), border_width = 1 })
        else
            p:rect(0, 0, w, h, { gradient = { theme.accent, theme.accent2 }, rounding = 12, border = over and theme.text or faded(theme.accent, 0), border_width = 1 })
        end
        local ink = on and theme.text or { 10, 14, 24, 255 }
        p:icon(18, h / 2 - 11, W.icon(on and "square" or "play") or "play", { size = 22, color = on and theme.success or ink })
        p:text(52, 13, on and "Stop the bot" or "Start the bot", { size = 15, font = "semibold", color = ink })
        p:text(52, 35, on and "It is running" or "Key: " .. W.key_name(Store.cfg().hotkey), { size = 12, color = on and theme.text2 or faded(ink, 190) })
    end)
    if clicked then Bot.toggle() end
    if Bot.running and kit.button(Bot.stop_after_map and "Stops after this map" or "Stop after this map", { kind = Bot.stop_after_map and "primary" or "ghost", icon = W.icon("clock") }) then
        Bot.stop_after_map = not Bot.stop_after_map
    end
end

local function menu_height()
    local h = 0
    for _, g in ipairs(Nav.GROUPS) do
        h += GROUP_H + GROUP_GAP
        if Nav.GROUP_OF[Nav.page] == g then h += #g.pages * PAGE_H + 6 end
    end
    return h
end

local function menu(theme)
    local target = nil
    kit.canvas(nil, menu_height(), function(p)
        local w = p:size()
        local y = 0
        for _, g in ipairs(Nav.GROUPS) do
            local open = Nav.GROUP_OF[Nav.page] == g
            local over, clicked = p:hit(0, y, w, GROUP_H)
            p:rect(0, y, w, GROUP_H, { color = open and faded(theme.muted, 34) or over and faded(theme.muted, 26) or { 0, 0, 0, 0 }, rounding = 10 })
            p:icon(14, y + 11, W.icon(g.icon) or "map", { size = 18, color = open and theme.accent or theme.text2 })
            p:text(44, y + 10, g.title, { size = 14, font = "semibold", color = (open or over) and theme.text or theme.text2 })
            p:icon(w - 26, y + 13, open and "chevron-down" or "chevron-right", { size = 14, color = theme.muted })
            if clicked and not open then target = g.pages[1].id end
            y += GROUP_H + GROUP_GAP
            if open then
                p:line(22, y, 22, y + #g.pages * PAGE_H - 4, { thickness = 1, color = faded(theme.muted, 70) })
                for _, page in ipairs(g.pages) do
                    local here = page.id == Nav.page
                    local on, hit = p:hit(30, y, w - 30, PAGE_H - 2)
                    if here or on then
                        p:rect(32, y, w - 32, PAGE_H - 2, { color = here and faded(theme.accent, 36) or faded(theme.muted, 26), rounding = 8 })
                    end
                    if here then p:rect(20, y + 5, 4, PAGE_H - 12, { color = theme.accent, rounding = 2 }) end
                    p:text(44, y + 7, page.title, { size = 13, font = here and "semibold" or "regular", color = here and theme.text or on and theme.text or theme.text2 })
                    if hit then target = page.id end
                    y += PAGE_H
                end
                y += 6
            end
        end
    end)
    if target then
        Editor.close()
        Nav.open(target)
        Search.clear()
    end
end

local function head(theme, page)
    kit.canvas(nil, HEAD_H, function(p)
        local w, h = p:size()
        p:rect(0, 4, 42, 42, { color = faded(theme.accent, 34), rounding = 11, border = faded(theme.accent, 90), border_width = 1 })
        p:icon(10, 14, W.icon(page.icon) or "map", { size = 22, color = theme.accent })
        p:text(56, 3, page.title, { size = 21, font = "bold", color = theme.text })
        p:text(56, 29, D.fit(p, page.text, w - 60, { size = 12.5 }), { size = 12.5, color = theme.muted })
    end)
end

local function follow_command()
    local wanted = Bot.ui_page
    if not wanted then return end
    Bot.ui_page = nil
    local by_number = tonumber(wanted) and Nav.LIST[tonumber(wanted)]
    Nav.open(by_number and by_number.id or tostring(wanted):lower())
end

function S.draw(ctx)
    local theme = core.ui.theme()
    follow_command()
    kit.columns({ 1, 5 }, function(col)
        if col == 1 then
            run_button(theme)
            kit.space(6)
            menu(theme)
            return
        end
        if #Bot.errors > 0 then kit.callout("error", table.concat(Bot.errors, "\n"), { title = "Parts of the bot that failed to load" }) end
        local searching, target = Search.draw(ctx)
        if target then Nav.open(target.page, target.part) end
        if searching then return end
        local page = Nav.BY_ID[Nav.page]
        head(theme, page)
        kit.space(4)
        core.imgui.push_id("page_" .. page.id)
        local ok, err = pcall(function()
            if Editor.active(page.id) then Editor.draw(theme) else S.page(page.id).draw(theme, ctx) end
        end)
        core.imgui.pop_id()
        if not ok then
            kit.callout("error", "This page could not be shown: " .. tostring(err))
            if shown ~= err then core.log_warning("Page " .. page.id .. ": " .. tostring(err)) end
            shown = err
        end
    end)
    Store.flush()
end

return S
