local Engine = require("engine")
local Surface = require("surface")
local Look = require("look")
local Pen = require("pen")
local SortPage = require("sortpage")
local StowPage = require("stowpage")
local GroupPage = require("grouppage")

local Window = { shown = false }

local alpha = Pen.alpha
local RAIL, WIDE, TALL = 72, 1240, 924
local NOTE_MS, GROW_MS = 9000, 220
local PAGES = { { "Sort tabs", "layers", SortPage }, { "My groups", "boxes", GroupPage }, { "Stash away", "download", StowPage } }

local page = 1
local opened_at, drawn_at = 0, 0

function Window.setup(cfg, save)
    SortPage.setup(cfg, save)
    StowPage.setup(cfg, save)
    GroupPage.setup(cfg, save)
end

function Window.close()
    Window.shown = false
    Look.close_menu()
    Surface.reset()
    SortPage.reset()
    GroupPage.reset()
end

function Window.toggle()
    if Window.shown then return Window.close() end
    Window.shown, opened_at = true, core.get_update_time()
end

local function rail(pen, th)
    pen:icon(24, 19, "package", 24, th.accent)
    for i, t in ipairs(PAGES) do
        local y = 80 + (i - 1) * 56
        local over, click = pen:hit(12, y, 48, 48)
        local on = page == i
        if on or over then pen:rect(14, y + 2, 44, 44, { color = { 255, 255, 255, on and 15 or 7 }, rounding = 9 }) end
        if on then pen:rect(0, y + 12, 3, 24, { gradient = { th.accent2, th.accent }, vertical = true }) end
        pen:icon(26, y + 14, t[2], 20, on and th.accent or over and th.text or th.muted)
        if over then
            local w = pen:width(t[1], 13, "medium") + 22
            Window.hint = { 68, y + 8, w, t[1] }
        end
        if click and page ~= i then
            page = i
            Look.close_menu()
        end
    end
end

local function hint(pen, th)
    local t = Window.hint
    Window.hint = nil
    if not t then return end
    pen:rect(t[1], t[2], t[3], 32, { color = { 20, 24, 31, 252 }, rounding = 8, border = { 255, 255, 255, 36 }, border_width = 1 })
    pen:text(t[1] + 11, t[2] + 8, t[4], 13, th.text, nil, "medium")
end

local function header(pen, th, now)
    pen:text(24, 21, "Unlisted", 17, th.text, nil, "semibold")
    Look.shade(pen, 24 + pen:width("Unlisted", 17, "semibold"), 21, ".Stasher", 17, "semibold")
    local note = Engine.note
    if note and now - note.at < NOTE_MS then
        local tone = note.kind == "error" and th.error or note.kind == "success" and th.success or note.kind == "warning" and th.warning or th.text2
        local text = pen:fit(note.text, 780, 13)
        pen:text(WIDE - 66, 23, text, 13, th.text2, "right")
        pen:circle(WIDE - 78 - pen:width(text, 13), 31.5, 3, { color = tone })
    end
    local over, click = pen:hit(WIDE - 52, 14, 36, 36)
    pen:icon(WIDE - 44, 22, "x", 20, over and th.text or th.muted)
    if click then Window.close() end
end

local function closed(pen, th)
    local job = Engine.job
    Look.heading(pen, PAGES[page][1])
    pen:text(28, 132, job and job.text or "Your stash is closed. I can walk to it and open it for you.", 13.5, th.text2)
    if Look.progress(pen) then return end
    if Look.button(pen, 1212, 80, "Open my stash", "package", "primary") then Engine.start_open() end
end

function Window.render(now)
    if not Window.shown then return end
    local p = core.render.painter()
    if not p then return end
    local th = core.ui.theme()
    Pen.theme = th
    Look.frame()
    local w, h = p:size()
    local k = math.min(h / 1000, w / (RAIL + WIDE + 40))
    local dt = math.clamp(now - drawn_at, 0, 100)
    drawn_at = now
    local grow = th.reduce_motion and 1 or math.clamp((now - opened_at) / GROW_MS, 0, 1)
    grow = 1 - (1 - grow) ^ 3
    local x, y = (w - (RAIL + WIDE) * k) / 2, (h - TALL * k) / 2 + (1 - grow) * 28 * k
    Surface.begin(x, y, (RAIL + WIDE) * k, TALL * k, now)
    local frame = Pen.new(p, k, x, y)
    frame:glow(0, 0, RAIL + WIDE, TALL, { 0, 0, 0, 170 * grow }, 30, 14)
    p:glass(x, y, (RAIL + WIDE) * k, TALL * k, { rounding = 14 * k, ink = 0.88 })
    frame:rect(0, 0, RAIL + WIDE, TALL, { color = { 9, 12, 16, 120 }, rounding = 14, border = { 255, 255, 255, 28 }, border_width = 1 })
    frame:line(RAIL, 0, RAIL, TALL, 1, { 255, 255, 255, 20 })
    frame:line(RAIL, 62, RAIL + WIDE, 62, 1, { 255, 255, 255, 20 })
    rail(frame, th)
    local pen = Pen.new(p, k, x + RAIL * k, y)
    header(pen, th, now)
    if not Window.shown then return end
    if page ~= 3 and not Engine.open then
        closed(pen, th)
    else
        PAGES[page][3].draw(pen, th, dt, WIDE, TALL)
    end
    Look.flush(TALL)
    hint(frame, th)
end

return Window
