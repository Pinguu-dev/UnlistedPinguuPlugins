local Coins = require("coins")
local Pace = require("pace")
local Plan = require("plan")
local Shopper = require("shopper")
local View = require("view")

local kit = core.ui.kit
local VISIBLE_MS = 2000

local store = core.storage.get("plan") or {}
store.found, store.pins = store.found or {}, store.pins or {}
local pace = core.storage.get("pace") or {}
Pace.setup(pace, function() core.storage.set("pace", pace) end)
Plan.setup(store, function() core.storage.set("plan", store) end)

local in_game = false
local seen_at = -math.huge
local hud = core.hud.panel({ id = "progress", title = "Build Shopper", x = 24, y = 220, width = 280 })

function on_tick(stage)
    in_game = stage == core.stage.IN_GAME
    if not in_game then return end
    local now = core.get_update_time()
    if now - seen_at < VISIBLE_MS or Shopper.job then Plan.refresh() end
    Shopper.tick(now)
end

function on_inventory_changed()
    Plan.mark()
end

function on_stage_change(stage)
    if stage ~= core.stage.IN_GAME then Shopper.stop() end
    Plan.mark()
end

function on_unload()
    Shopper.stop()
end

function on_render()
    local job = Shopper.job
    if not in_game or not job or core.get_update_time() - seen_at < VISIBLE_MS then return end
    hud:meter("Searched", Shopper.progress(), { text = math.min(job.i, job.total) .. " / " .. job.total })
    if Plan.total > 0 then hud:value("Price so far", Coins.text(Plan.total)) end
end

function on_workspace()
    seen_at = core.get_update_time()
    kit.heading("Build Shopper", { icon = "shopping-cart" })
    View.draw(in_game)
end
