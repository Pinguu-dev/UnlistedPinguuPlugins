local Find = require("bot.uifind")

local Accept = {}

local CLICK_MS = 1000
local ABSENT_MS = 5000
local MISSED_LOG_MS = 60000
local MAX_TEXT = 80

local search = nil
local found = nil
local clicked_at = -math.huge
local absent_until = -math.huge
local missed_at = -math.huge
local label = nil
local reported = {}

local function wanted()
    if not label then
        local ok, row = pcall(core.data.get, "ClientStrings:AcceptQuest")
        label = ok and type(row) == "table" and type(row.Text) == "string" and row.Text ~= "" and row.Text or "Accept Quest"
    end
    return label
end

local function is_button(text)
    return #text < MAX_TEXT and text:lower():find(wanted():lower(), 1, true) ~= nil
end

local function look(now)
    search = search or Find.new(is_button, { first = true })
    if not search:step() then return nil, false end
    local done = search
    search = nil
    if done.hits[1] then return done.hits[1].path, false end
    if now - missed_at >= MISSED_LOG_MS then
        missed_at = now
        core.log("Bot: story: no " .. wanted() .. " button, " .. done:report())
    end
    return nil, true
end

local function shown()
    local el = found and Find.read(found)
    local ok = el and el.on_screen == true and type(el.text) == "string" and is_button(el.text) and type(el.rect) == "table" and (el.rect.w or 0) > 0
    return ok and el or nil
end

local function report(text)
    if reported[text] then return end
    reported[text] = true
    core.log("Bot: story: " .. text)
end

function Accept.choice(d)
    for _, c in ipairs(d.choices or {}) do
        if tostring(c.text):lower() == wanted():lower() and c.enabled ~= false then return c end
    end
    return nil
end

function Accept.press(now, may_search)
    local el = shown()
    if not el then
        if not may_search or now < absent_until then return "absent" end
        local path, done = look(now)
        if done then
            absent_until = now + ABSENT_MS
            return "absent"
        end
        if not path then return "searching" end
        found = path
        report("found the " .. wanted() .. " button at " .. table.concat(path, "/"))
        el = shown()
        if not el then return "searching" end
    end
    if now - clicked_at < CLICK_MS then return "clicked" end
    clicked_at = now
    if core.npc.pick("AcceptQuest") then
        core.log("Bot: story: accepted the quest without the mouse")
        return "clicked"
    end
    local r = el.rect
    local ok, why = core.input.click("left", math.floor(r.x + r.w / 2), math.floor(r.y + r.h / 2))
    if not ok then
        report(wanted() .. " not clicked: " .. tostring(why))
        return "blocked", why
    end
    core.log("Bot: story: clicked " .. wanted())
    return "clicked"
end

function Accept.reset()
    search, absent_until = nil, -math.huge
end

return Accept
