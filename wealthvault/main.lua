local V = require("vault")
local Page = require("page")

local VISIBLE_MS = 2000

local seen_at = -math.huge

V.setup({
    list = function(league) return (core.storage.get("history") or {})[league] or {} end,
    store = function(league, list)
        local all = core.storage.get("history") or {}
        all[league] = list
        core.storage.set("history", all)
    end,
})

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    local now = core.get_update_time()
    V.tick(now, now - seen_at < VISIBLE_MS)
end

function on_stash_changed(tab)
    V.stash_changed(tab.record)
end

function on_inventory_changed(inventory)
    if inventory == "main" then V.bag_changed() end
end

function on_workspace()
    seen_at = core.get_update_time()
    Page.draw()
end
