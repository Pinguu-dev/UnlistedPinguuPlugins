local S = require("shop")
local Page = require("page")
local Coins = require("coins")
local Skin = require("skin")

local DEFAULTS = { undercut = 5, lower = true, drop = 10, every = 24, floor = 50 }
local VISIBLE_MS = 2000
local TOAST_W, TOAST_H = 300, 64

local cfg = core.storage.get("config") or {}
for k, v in pairs(DEFAULTS) do
    if cfg[k] == nil then cfg[k] = v end
end

local ledger = core.storage.get("ledger") or {}
local seen_at = -math.huge
local in_game = false

local function save()
    core.storage.set("config", cfg)
end

S.setup(cfg, ledger, function() core.storage.set("ledger", ledger) end, core.storage.get("shelf") or {}, function(shelf) core.storage.set("shelf", shelf) end)
Page.setup(cfg, save)

function on_tick(stage)
    in_game = stage == core.stage.IN_GAME
    if not in_game then return end
    local now = core.get_update_time()
    S.tick(now, now - seen_at < VISIBLE_MS)
end

function on_stash_changed(tab)
    S.stash_changed(tab.record)
end

function on_inventory_changed(inventory)
    if inventory == "main" then S.bag_changed() end
end

function on_area_change()
    S.area_changed()
end

local function draw_pinguu_overlay()
    if not in_game then return end
    local age = S.sale_age(core.get_update_time())
    if not age then return end
    local th = core.ui.theme()
    local p = core.render.painter()
    local w = p:size()
    local slide = math.min(1, age * 8, (1 - age) * 8)
    local x, y = w / 2 - TOAST_W / 2, 90 * slide - TOAST_H * (1 - slide)
    p:glow(x, y, TOAST_W, TOAST_H, { color = Skin.alpha(th.accent, 110 * slide), size = 16, rounding = 12 })
    p:glass(x, y, TOAST_W, TOAST_H, { rounding = 12, ink = 0.75 })
    p:circle(x + 34, y + TOAST_H / 2, 18, { color = Skin.alpha(th.accent, 60), border = th.accent, border_width = 2 })
    p:icon(x + 25, y + TOAST_H / 2 - 9, "coins", { size = 18, color = th.accent })
    p:text(x + 64, y + 12, "Sold!", { size = 13, font = "semibold", color = th.text2 })
    p:text(x + 64, y + 29, "+" .. Coins.sum(S.sale.chaos), { size = 20, font = "bold", color = th.text })
end

function on_workspace()
    seen_at = core.get_update_time()
    Page.draw()
end

-- SDK 36: use the foreground layer for this plugin only. Restore the default
-- even if drawing returns early or raises an error, so other plugins are unaffected.
function on_render()
    local set_depth = core.render.set_depth
    if type(set_depth) ~= "function" then
        draw_pinguu_overlay()
        return
    end
    set_depth("top")
    local ok, err = pcall(draw_pinguu_overlay)
    set_depth()
    if not ok then error(err, 0) end
end
