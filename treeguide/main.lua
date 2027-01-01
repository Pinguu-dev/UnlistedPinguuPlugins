local Graph = require("graph")
local Guide = require("guide")
local Overlay = require("overlay")
local View = require("view")

local kit = core.ui.kit
local VISIBLE_MS = 2000
local DEFAULT_KEY = 0x73

local store = core.storage.get("guide") or {}
if store.on == nil then store.on = true end
Guide.setup(store, function() core.storage.set("guide", store) end)

local key = core.ui.keybind({ id = "overlay_key", label = "Marks on the passive tree on or off", panel = "Hotkeys", default = DEFAULT_KEY })
local bound = { vk = 0 }
local in_game = false
local seen_at = -math.huge

local function pressed()
    if in_game and core.game_ui.is_open("chat") ~= true then Overlay.toggle() end
end

local function bind()
    local vk = tonumber(key:get()) or 0
    if vk == bound.vk then return end
    if bound.handle then core.input.remove_key_callback(bound.handle) end
    bound = { vk = vk, handle = vk ~= 0 and core.input.on_key_press(vk, pressed) or nil }
end

function on_tick(stage)
    in_game = stage == core.stage.IN_GAME
    bind()
    local now = core.get_update_time()
    local tree_open = now - Overlay.open_at < VISIBLE_MS
    Guide.tick(now, in_game and (tree_open or now - seen_at < VISIBLE_MS), tree_open)
end

function on_stage_change(stage)
    if stage == core.stage.LOGIN or stage == core.stage.CHARACTER_SELECT then Guide.reset() end
end

function on_render()
    if in_game and Graph.ready then Overlay.draw(core.get_update_time()) end
end

function on_workspace()
    seen_at = core.get_update_time()
    kit.heading("Tree Guide", { icon = "compass" })
    View.draw(in_game)
end
