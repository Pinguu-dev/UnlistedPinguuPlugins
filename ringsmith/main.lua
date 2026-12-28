local Market = require("market")
local Recipe = require("recipe")
local Smith = require("smith")
local Shop = require("shop")
local Base = require("base")
local Trader = require("trader")
local Surface = require("surface")
local Pen = require("pen")
local View = require("view")

local kit = core.ui.kit
local alpha = Pen.alpha
local DEFAULT_KEY = 0x79
local GROW_MS, LOOP_MS, LOOK_MS = 200, 500, 1000

local cfg = core.storage.get("config") or {}
for k, v in pairs({ regen = 6, echoes = true, loop = false, limit = 50, pill = true, base = "exact", method = "chaos" }) do
    if cfg[k] == nil then cfg[k] = v end
end
cfg.trade = { auto = true, max_each = 0, budget = 0 }

local function save_config()
    core.storage.set("config", { regen = cfg.regen, echoes = cfg.echoes, loop = cfg.loop, limit = cfg.limit, pill = cfg.pill, base = cfg.base, method = cfg.method, x = cfg.x, y = cfg.y })
end

local function set(id, value)
    cfg[id] = value
    save_config()
end

Smith.setup(core.storage.get("craft") or {}, function() core.storage.set("craft", Smith.export()) end)
local bought = core.storage.get("bases") or {}
Trader.setup(cfg.trade, bought, function() core.storage.set("bases", bought) end)
core.set_setting("buying", 0)

local key = core.ui.keybind({ id = "open_key", label = "Open Ringsmith", panel = "Hotkeys", default = DEFAULT_KEY })
local bound = { vk = 0 }
local in_game, shown, safe, bag_open = false, false, false, false
local opened_at, looked_at, plan = 0, -math.huge, nil
local drag = nil

local function close()
    shown, drag = false, nil
    Surface.reset()
end

local function open()
    shown, opened_at = true, core.get_update_time()
    Market.touch()
    Smith.touch()
end

local function pressed()
    if not in_game or core.game_ui.is_open("chat") == true then return end
    if shown then close() else open() end
end

local function bind()
    local vk = tonumber(key:get()) or 0
    if vk == bound.vk then return end
    if bound.down then core.input.remove_key_callback(bound.down) end
    bound = { vk = vk }
    if vk ~= 0 then bound.down = core.input.on_key_press(vk, pressed) end
end

local function loop(now)
    local l = View.looping
    if not l or Smith.run or Shop.run then return end
    local last = Smith.last
    if not last or now - last.at < LOOP_MS then return end
    View.looping = nil
    if last.good or last.halt or not cfg.loop or not plan or plan.id ~= "chaos" then return end
    if plan.warn then return end
    if #View.lacking(plan) > 0 then return Smith.say("warning", "Out of materials for another roll.") end
    local cost = (Market.value(Recipe.ID.chaos, 1) or 0) + (Market.value(Recipe.ID.erasure, 1) or 0)
    local cap = cfg.limit * (Market.value(Recipe.ID.divine, 1) or 0)
    if cost <= 0 or Smith.spent - l.from + cost > cap then return Smith.say("warning", "Your limit of " .. cfg.limit .. " div is reached.") end
    View.looping = l
    Smith.start(plan)
end

function on_tick(stage)
    bind()
    in_game = stage == core.stage.IN_GAME
    if not in_game then return end
    local now = core.get_update_time()
    local working = Smith.run or Shop.run or Trader.run or Base.search
    if now - looked_at >= LOOK_MS then
        looked_at = now
        local area = core.object_manager.get_current_area()
        safe = area ~= nil and (area:is_town() or area:is_hideout())
    end
    if not shown and not working then
        bag_open = safe and cfg.pill and core.game_ui.is_open("inventory") == true
        if not bag_open then return end
    end
    Market.tick(now)
    Smith.tick(now, cfg)
    if shown or working then
        Shop.tick(now)
        Base.tick(now)
    end
    plan = Smith.ring and Recipe.plan(Smith.ring, cfg, Smith.flags) or nil
    loop(now)
end

local function pill(p, k, w, th, now)
    local x, y = w / 2 - 95 * k, 44 * k
    local pen = Pen.new(p, k, x, y)
    local click, over = Surface.pane("pill", x, y, 190 * k, 38 * k)
    pen:glow(0, 0, 190, 38, alpha(th.accent, over and 110 or 60), 12, 19)
    pen:rect(0, 0, 190, 38, { color = { 14, 19, 32, 250 }, rounding = 19, border = alpha(th.accent, over and 255 or 170), border_width = 1.4 })
    pen:icon(20, 10, "gem", 18, th.accent)
    pen:text(106, 10, "Open Ringsmith", 14, th.text, "center", "semibold")
    if click then open() end
end

local function place(w, h, k)
    local pw, ph = View.WIDE * k, View.TALL * k
    local x = cfg.x and cfg.x * w or (w - pw) / 2
    local y = cfg.y and cfg.y * h or (h - ph) / 2
    return math.clamp(x, 0, math.max(0, w - pw)), math.clamp(y, 0, math.max(0, h - ph))
end

local function dragging(x, y, k, w, h)
    if not Surface.down then
        if drag and drag.moved then save_config() end
        drag = nil
        return
    end
    if drag == nil then
        local on = Surface.mx >= x and Surface.mx < x + 300 * k and Surface.my >= y and Surface.my < y + 54 * k
        drag = on and { dx = Surface.mx - x, dy = Surface.my - y } or false
    elseif drag then
        cfg.x, cfg.y, drag.moved = (Surface.mx - drag.dx) / w, (Surface.my - drag.dy) / h, true
    end
end

local function draw_pinguu_overlay()
    if not in_game then return end
    if not shown and not (bag_open and #Smith.rings > 0) then return end
    local p, now, th = core.render.painter(), core.get_update_time(), core.ui.theme()
    Pen.theme = th
    local w, h = p:size()
    if not shown then
        pill(p, h / 1080, w, th, now)
        return
    end
    local k = h / 1080 * 0.96
    local x, y = place(w, h, k)
    Surface.begin(x, y, View.WIDE * k, View.TALL * k, now)
    dragging(x, y, k, w, h)
    local grow = th.reduce_motion and 1 or math.clamp((now - opened_at) / GROW_MS, 0, 1)
    y += (1 - grow) ^ 3 * 22 * k
    local pen = Pen.new(p, k, x, y)
    pen:glow(0, 0, View.WIDE, View.TALL, { 0, 0, 0, 200 * grow }, 30, 24)
    pen:rect(0, 0, View.WIDE, View.TALL, { gradient = { { 13, 18, 31, 255 }, { 7, 10, 18, 255 } }, vertical = true, rounding = 24, border = alpha(th.accent, 90), border_width = 1.3 })
    if not Market.ready then
        pen:text(View.WIDE / 2, View.TALL / 2, "Reading prices", 17, th.text2, "center", "medium")
        return
    end
    View.draw(pen, plan, cfg, th, now, set, close)
end

function on_inventory_changed()
    Smith.touch()
    Market.touch()
end

function on_stash_changed()
    Market.touch()
end

function on_area_change()
    looked_at = -math.huge
    View.looping = nil
    Smith.leave()
    Shop.leave()
    Trader.area_changed()
end

function on_unload()
    core.set_setting("buying", 0)
end

local function toggle(label, id)
    local changed, value = kit.toggle(label, cfg[id])
    if changed then set(id, value) end
end

function on_workspace()
    kit.heading("Ringsmith", { icon = "gem" })
    kit.columns({ 2, 1 }, function(i)
        if i == 1 then
            kit.card("What happened so far", function()
                local list = Smith.log
                if #list == 0 then
                    kit.empty("gem", "No crafts yet", "Press the hotkey in game, or open your inventory with a Mnemonic Ring in it.")
                    return
                end
                kit.list("log", #list, function(n)
                    return { title = list[n].text, detail = os.date("%d.%m. %H:%M", list[n].at), icon = list[n].kind == "success" and "check" or "gem" }
                end, { fill = true })
            end)
        else
            kit.card("Settings", function()
                toggle("Button when a Mnemonic Ring is in your inventory", "pill")
                toggle("Use Omen of Abyssal Echoes", "echoes")
                toggle("Repeat the reroll until it hits", "loop")
                kit.field("Limit for one repeat run", function()
                    local changed, value = kit.number("limit", cfg.limit, { min = 5, max = 1000, step = 5, unit = "div" })
                    if changed then set("limit", value) end
                end)
            end)
        end
    end)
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
