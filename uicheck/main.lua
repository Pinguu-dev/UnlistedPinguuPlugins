local imgui = core.imgui

local PANELS = { "inventory", "stash", "guild_stash", "npc_dialog", "purchase", "sell", "trade", "world_map", "atlas",
    "resurrect", "passive_tree", "character", "social", "chat", "mtx_combine", "mtx_recycle", "mtx_reclaim", "relic_storage",
    "relic_altar", "reward", "challenges", "ultimatum", "ultimatum_rewards", "spirit_panel", "skill_panel", "skill_gem_craft",
    "support_gem_craft", "spirit_gem_craft", "salvage_bench", "gold_respec", "reforging_bench", "crafting_bench",
    "gamble_vendor", "disenchant", "endgame_atlas", "instilling", "incursion", "abyss_well", "checkpoints", "brequel_tree",
    "exchange", "merchant_shop", "sanctum", "sanctum_selection", "instance_chooser", "favours", "expedition",
    "expedition_remnant", "temple_bench" }

local show = core.ui.checkbox{ id = "show", label = "Show the window list over the game", panel = "UI Check", default = true }
local only_open = core.ui.checkbox{ id = "only_open", label = "Only list windows that read open or fail", panel = "UI Check", default = false }

local state = { rows = {}, context = "?", alive = "?", stage = "?" }

function on_tick(stage)
    state.stage = tostring(stage)
    local rows = {}
    for _, name in ipairs(PANELS) do
        local ok, value, why = pcall(core.game_ui.is_open, name)
        local status
        if not ok then
            status = "error: " .. tostring(value)
        elseif value == true then
            status = "OPEN"
        elseif value == false then
            status = "closed"
        else
            status = "unreadable: " .. tostring(why)
        end
        rows[#rows + 1] = { name = name, status = status }
    end
    table.sort(rows, function(a, b)
        local ra = a.status == "OPEN" and 0 or (a.status == "closed" and 2 or 1)
        local rb = b.status == "OPEN" and 0 or (b.status == "closed" and 2 or 1)
        if ra ~= rb then return ra < rb end
        return a.name < b.name
    end)
    state.rows = rows
    local ctx, why = core.combat.get_context({ unattended = true })
    state.context = ctx and "ok" or tostring(why)
    local me = core.object_manager.get_local_player()
    state.alive = me and tostring(me:is_alive()) or "no player"
end

local GREEN = { 90, 220, 130, 255 }
local RED = { 255, 90, 90, 255 }
local YELLOW = { 255, 200, 80, 255 }
local GREY = { 150, 150, 160, 255 }

function on_render()
    if not show:get() then return end
    imgui.set_next_window_pos(40, 120, "first_use")
    imgui.set_next_window_size(420, 620, "first_use")
    imgui.set_next_window_bg_alpha(0.85)
    if imgui.begin_window("UI Check") then
        imgui.text("Stage: " .. state.stage .. "   Alive: " .. state.alive)
        imgui.text_colored(state.context == "ok" and GREEN or RED, "get_context: " .. state.context)
        imgui.separator()
        for _, row in ipairs(state.rows) do
            if not only_open:get() or row.status ~= "closed" then
                local color = row.status == "OPEN" and RED or (row.status == "closed" and GREY or YELLOW)
                imgui.text_colored(color, string.format("%-20s %s", row.name, row.status))
            end
        end
    end
    imgui.end_window()
end
