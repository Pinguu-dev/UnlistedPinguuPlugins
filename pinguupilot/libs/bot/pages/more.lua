local Bot = require("bot.init")
local Store = require("bot.store")
local Tasks = require("bot.tasks")
local Move = require("bot.move")
local W = require("bot.widgets")

local M = {}

local kit = core.ui.kit

local VIEWS = { "General", "What comes first", "For finding problems" }
local TASK_ROWS, EVENT_ROWS = 18, 25

local view = 1
local new_name = ""
local confirm = nil

local function profile_card()
    kit.card("Profiles", function()
        local names, current = Store.profile_names(), Store.profile_name()
        kit.text("A profile keeps all Map Bot settings, e.g. one for each character.", { muted = true })
        kit.field("In use", function()
            local ch, i = kit.dropdown("bot_profile", names, table.find(names, current) or 1)
            if ch then
                Store.select(names[i])
                confirm = nil
                Bot.configure_evade()
            end
        end)
        kit.field("New profile", function()
            local _, v = kit.input("bot_profile_name", new_name, { hint = "Name" })
            new_name = v
        end)
        if kit.button("Copy this one", { kind = "secondary", icon = "plus" }) and Store.create(new_name, true) then new_name = "" end
        kit.same_line()
        if kit.button("Start fresh", { kind = "secondary" }) and Store.create(new_name, false) then new_name = "" end
        if #names < 2 then return end
        kit.same_line()
        if confirm ~= current then
            if kit.button("Delete " .. current, { kind = "ghost", icon = "trash-2" }) then confirm = current end
        elseif kit.button("Really delete " .. current, { kind = "danger", icon = "trash-2" }) then
            Store.delete(current)
            confirm = nil
        end
    end)
end

local function break_card(c)
    kit.card("Breaks", function()
        local b = c.breaks
        W.toggle(b, "enabled", "Take breaks", "Waits in the hideout after a map")
        kit.reveal("breaks", b.enabled == true, function()
            W.number(b, "play_minutes", "Play for", { min = 10, max = 600, unit = "min" })
            W.number(b, "break_minutes", "Then rest for", { min = 1, max = 240, unit = "min" })
            W.number(b, "jitter", "Vary it by", { min = 0, max = 50, unit = "%" })
            local left = Bot.stats.next_break_in(core.get_update_time())
            if left and Bot.running then kit.kv("Next break in", W.fmt_time(left / 1000)) end
        end)
    end)
end

local function game_card(c)
    kit.card("Game", function()
        local m = c.movement
        W.toggle(m, "background", "Keep going in the background", "While you use another window")
        W.toggle(m, "auto_login", "Log in again after a disconnect", "Up to 3 tries. The game window must be in front")
        W.toggle(m, "mouse_fallback", "Use the mouse when needed", "Off = your mouse is never moved")
        W.cfg_key(m, "portal_key", "Portal key in the game", "Only used when the portal cannot be opened directly")
    end)
end

local function draw_priorities(c)
    kit.card("What comes first?", function()
        kit.text("The higher the number, the earlier the bot does it. What is close still comes before what is far away.", { muted = true })
        local rows = {}
        for _, m in ipairs(Bot.modules) do
            for _, p in ipairs(m.priorities or {}) do rows[#rows + 1] = p end
        end
        table.sort(rows, function(a, b) return a.label < b.label end)
        kit.grid(#rows, function(i)
            local p = rows[i]
            local ch, v = kit.slider(p.label, c.priorities[p.key] or p.default, 0, 10, { default = p.default })
            if ch then
                c.priorities[p.key] = math.floor(v * 10 + 0.5) / 10
                Store.touch()
            end
        end, { min = 380 })
        if kit.button("Back to standard", { kind = "ghost", icon = "refresh-cw" }) then
            for _, p in ipairs(rows) do c.priorities[p.key] = p.default end
            Store.touch()
        end
    end)
end

local function draw_debug()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("What it could do next", function()
                local rows, blocked = {}, 0
                for i = 1, math.min(TASK_ROWS, #Tasks.proposals) do
                    local t = Tasks.proposals[i]
                    rows[i] = { (Tasks.current and Tasks.current.key == t.key) and { t.label, "accent" } or t.label, t.module.id, string.format("%.1f", t.score) }
                end
                for _ in pairs(Tasks.blacklist) do blocked += 1 end
                kit.table("bot_tasks", { "Task", "Module", "Score" }, rows, { weights = { 4, 2, 1 } })
                kit.kv("Last result", tostring(Tasks.note or "-"))
                kit.kv("Movement", Move.status)
                kit.kv("Last game action", tostring(Move.last_action or "-"))
                kit.kv("Given up for now", blocked)
                local clear = Bot.by_id.clear
                if Bot.map and clear then
                    local floor, unexplored = clear.floor()
                    kit.kv("Floor", tostring(floor or "?") .. (unexplored and ", parts left to explore" or ", fully explored"))
                end
            end)
            return
        end
        kit.card("Log", function()
            for i = 1, math.min(EVENT_ROWS, #Bot.events) do
                local e = Bot.events[i]
                kit.text(os.date("%H:%M:%S", e.at) .. "  " .. e.text, { mono = true })
            end
        end)
    end)
end

function M.draw()
    local c = Store.cfg()
    local ch, v = kit.segmented("more_view", VIEWS, view)
    if ch then view = v end
    kit.space(4)
    if view == 1 then
        kit.columns({ 1, 1 }, function(col)
            if col == 1 then
                profile_card()
                break_card(c)
            else
                game_card(c)
            end
        end)
    elseif view == 2 then
        draw_priorities(c)
    else
        draw_debug()
    end
end

return M
