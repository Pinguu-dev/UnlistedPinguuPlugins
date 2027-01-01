local Appraiser = require("appraiser")
local Book = require("book")
local Coins = require("coins")
local Pace = require("pace")
local View = require("view")

local kit = core.ui.kit
local VISIBLE_MS = 2000
local RECHECK_MS = 5000

local store = core.storage.get("book") or {}
store.prices = store.prices or {}
store.history = store.history or {}
Book.setup(store, function() core.storage.set("book", store) end)

local pace = core.storage.get("pace") or {}
Pace.setup(pace, function() core.storage.set("pace", pace) end)

local in_game = false
local seen_at, read_at = -math.huge, -math.huge
local hud = core.hud.panel({ id = "progress", title = "Build Value", x = 24, y = 220, width = 260 })

function on_tick(stage)
    in_game = stage == core.stage.IN_GAME
    if not in_game then return end
    local now = core.get_update_time()
    if now - seen_at < VISIBLE_MS and not Appraiser.job then
        if now - read_at > RECHECK_MS then
            read_at = now
            Book.mark()
        end
        Book.refresh()
    end
    Appraiser.tick(now)
end

function on_inventory_changed(inventory)
    if inventory ~= "main" then Book.mark() end
end

function on_stage_change(stage)
    if stage ~= core.stage.IN_GAME then Appraiser.stop() end
    if stage == core.stage.LOGIN or stage == core.stage.CHARACTER_SELECT then
        Book.items = {}
        Book.mark()
        Book.recount()
    end
end

function on_unload()
    Appraiser.stop()
end

function on_render()
    local job = Appraiser.job
    if not in_game or not job or core.get_update_time() - seen_at < VISIBLE_MS then return end
    hud:meter("Checked", job.done / job.total, { text = job.done .. " / " .. job.total })
    if Book.total > 0 then hud:value("So far", Coins.text(Book.total)) end
end

function on_workspace()
    seen_at = core.get_update_time()
    kit.heading("Build Value", { icon = "gem" })
    if not in_game or #Book.items == 0 then
        return kit.empty("gem", in_game and "Reading what you wear" or "Not in the game yet", in_game and Book.error and "The game does not show your equipment right now." or "Load your character and I show what it is worth.")
    end
    View.draw()
end
