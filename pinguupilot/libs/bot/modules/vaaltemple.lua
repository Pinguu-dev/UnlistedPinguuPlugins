local Data = require("bot.vaaltemple.data")
local Solver = require("bot.vaaltemple.solver")
local Sulo = require("bot.vaaltemple.sulo")
local U = require("bot.vaaltemple.util")
local Hub = require("bot.vaaltemple.hub")
local Clear = require("bot.vaaltemple.clear")

local M = {
    id = "vaaltemple",
    name = "Vaal Temple Builder",
    icon = "landmark",
    scope = "town",
    order = 8,
    default_on = false,
    text = "Between maps: travels to the Incursion hub when enough crystals are stored, follows the temple quest line, places room cards and medallions by your temple plan (or unplanned), locks and levels planned rooms, starts the temple, clears it room by room (mobs, chests, vault, benches, medallions, checkpoints), then closes it and stashes in the hub.",
    defaults = {
        enabled = false,
        min_crystals = 12,
        unplanned = false,
        plan_url = "",
        architect_moving = false,
        center_trash = false,
        center_trash_radius = 3,
        center_trash_margin = true,
        center_trash_only_non_path = false,
        locking_priority = "MostProtection",
        use_capacity_medallions = true,
        use_reroll_hand = true,
        min_cards_reroll = 3,
        dont_level_sac_chamber = false,
        block_synthflesh = false,
        building_mode = false,
        building_completion = 60,
        sixth_alternative = true,
        sixth_reroll = true,
        sixth_bonus = true,
        sixth_levelup = true,
        unstuck_respawn = false,
        ignore_benches = false,
        keep_sac_bench = true,
        avoid_atziri = true,
        panic_atziri = false,
        debug_log = false,
    },
}

local CRYSTAL_COST = 6
local plan_cache = { url = nil, grid = nil, err = nil }
local data_err = nil

local function ensure_data()
    if Data.loaded then return true end
    local ok, a, b = pcall(Data.load)
    if ok and a then
        data_err = nil
        return true
    end
    data_err = tostring(ok and b or a)
    return false
end

local function plan(mc)
    local url = tostring(mc.plan_url or "")
    if plan_cache.url ~= url then
        if not ensure_data() then return nil, "temple data not loaded: " .. tostring(data_err) end
        plan_cache.url = url
        plan_cache.grid, plan_cache.err = nil, nil
        if url ~= "" then
            local ok, g, err = pcall(Sulo.DeserializeFromUrl, url)
            if ok and g then
                plan_cache.grid = g
            else
                plan_cache.err = tostring(ok and err or g)
            end
        end
    end
    return plan_cache.grid, plan_cache.err
end

function M.on_area(area)
    local okI, id = pcall(function() return area and area:get_id() end)
    id = okI and tostring(id or "") or ""
    Hub.reset_area()
    Clear.reset()
    U.geometry_reset()
    U.invalidate()
    local okH, hideout = pcall(function() return area and area:is_hideout() end)
    if not (okH and hideout) then Hub.st.blocked = false end
    if U.HUBS[id] then
        Hub.st.ran_since_map = true
    elseif not U.TEMPLES[id] then
        Hub.st.done = false
        Hub.st.finishing = false
        Hub.st.fails = 0
        local okT, town = pcall(function() return area and area:is_town() end)
        if not (okH and hideout) and not (okT and town) then Hub.st.ran_since_map = false end
    end
end

local function hub_ready()
    if U.league_flag("EndgameIncursionHubAccessible") then
        if core.endgame.is_open() == true then
            local node = Hub.hub_node()
            if node and not (node.state and node.state.traversable) then return false, "the Incursion hub is not traversable" end
        end
        return true
    end
    if U.flag("IncursionHubVisited") then
        for _, a in ipairs(core.waypoints.get_unlocked() or {}) do
            if a == "IncursionHub" then return true end
        end
    end
    return false, "the Incursion hub is not accessible"
end

function M.need(ctx)
    local mc = ctx.mcfg(M.id)
    if Hub.st.blocked then return false, "the Incursion hub is blocked" end
    if Hub.st.ran_since_map then return false, "temple already ran since the last map" end
    local ok, why = hub_ready()
    if not ok then return false, why end
    if not U.can_run_temple(ctx.now, mc.min_crystals or 12) then return false, "not enough crystals" end
    return true
end

function M.run(ctx)
    if not ensure_data() then return "running", "loading temple data (" .. tostring(data_err) .. ")" end
    local st, note = Hub.travel(ctx)
    if st == "fail" then ctx.event("Vaal Temple: " .. tostring(note)) end
    return st, note
end

function M.takeover(ctx)
    local id = U.area_id(ctx)
    local in_temple = U.TEMPLES[id] == true
    if not in_temple and not U.HUBS[id] then return nil end
    if not ensure_data() then return "running", "loading temple data (" .. tostring(data_err) .. ")" end
    local mc = ctx.mcfg(M.id)
    Solver.cfg = mc
    local planned, perr = plan(mc)
    if perr and not mc.unplanned then ctx.log_once("vt_plan", "VaalTemple: plan error: " .. tostring(perr)) end
    local s = Hub.st
    if in_temple then
        ctx.bot.phase = "map"
        if s.finishing then
            local _, note = Hub.finish(ctx, mc)
            return "running", note
        end
        local res, note = Clear.tick(ctx, mc, planned)
        if res == "finish" then
            s.finishing = true
            ctx.event("Vaal Temple: " .. tostring(note) .. ", leaving")
        end
        return "running", note
    end
    ctx.bot.phase = "town"
    if s.finishing then
        local _, note = Hub.finish(ctx, mc)
        return "running", note
    end
    if s.done then return Hub.go_hideout(ctx) end
    if s.entering then return Hub.enter(ctx) end
    return Hub.build(ctx, mc, planned)
end

function M.settings(mc, W)
    local kit = require("kit")
    kit.callout("warning", "Beta: if you have a temple already built and do not want to lose it, do not run temples with this module.")
    W.number(mc, "min_crystals", "At least", { min = CRYSTAL_COST, max = 60, step = CRYSTAL_COST, unit = "crystals", detail = "Minimum crystals required to start a temple session between maps. Once in the hub, leftover crystals are still used until fewer than 6 remain." })
    W.toggle(mc, "unplanned", "Unplanned", "Runs the temple without a planned grid. This will not give an optimal layout and it will mess up a temple you already have.")
    W.text(mc, "plan_url", "Temple plan URL", "Paste a link from the temple builder at " .. Sulo.Url)
    local grid, err = plan(mc)
    if not mc.unplanned then
        if err then
            kit.callout("error", "Plan: " .. tostring(err))
        elseif grid then
            local rooms = 0
            for i = 0, Data.GRID_WIDTH * Data.GRID_HEIGHT - 1 do
                if grid.tiles[i].room.Id ~= "Nothing" then rooms += 1 end
            end
            local msgs = {}
            Solver.ValidatePlan(mc, grid, nil, function(e, m) msgs[#msgs + 1] = { e, m } end)
            for _, m in ipairs(msgs) do kit.callout(m[1] and "error" or "warning", m[2]) end
            if #msgs == 0 then kit.callout("success", "Plan loaded: " .. rooms .. " rooms.") end
        else
            kit.callout("info", "No plan yet. Paste a temple builder URL or turn on Unplanned.")
        end
        W.toggle(mc, "architect_moving", "Architect Moving", "Path to the Architect so it can be moved to the planned position")
        W.toggle(mc, "center_trash", "Center Trash", "Place trash rooms in the center of the temple as bait for destabilisation")
        if mc.center_trash then
            W.number(mc, "center_trash_radius", "Center Trash radius", { min = 1, max = 5, detail = "At 5 trash rooms may go anywhere, at 1 only on the center tile" })
            W.toggle(mc, "center_trash_margin", "Center Trash extra snake margin", "Prevent center trash that would interfere with the next 5 snake placements")
            W.toggle(mc, "center_trash_only_non_path", "Center Trash only non-path", "Only place non-path rooms as center trash")
        end
        W.choice(mc, "locking_priority", "Locking priority", { "MostProtection", "SnakeOrder" }, "MostProtection locks the rooms that protect the most rooms. SnakeOrder locks along the longest snake first.")
    end
    W.toggle(mc, "use_capacity_medallions", "Use capacity medallions", "Use the medallions that raise crystal (Xopec's) and medallion (Azcapa's) capacity")
    W.toggle(mc, "use_reroll_hand", "Use Reroll Hand medallion", "Reroll the hand after placing the planned rooms")
    if mc.use_reroll_hand then
        W.number(mc, "min_cards_reroll", "Reroll when at least", { min = 1, max = 6, unit = "cards" })
    end
    W.toggle(mc, "dont_level_sac_chamber", "Don't level Sacrificial Chamber", "Keep the Sacrificial Chamber at a lower level for sacrificing rooms by hand")
    W.toggle(mc, "block_synthflesh", "Block Synthflesh Lab placement", "Never place Synthflesh Lab rooms")
    W.toggle(mc, "building_mode", "Building mode", "Leave the temple early after getting enough locks, to start the next temple sooner. It leaves and closes the temple at once and may leave loot behind.")
    if mc.building_mode then
        W.number(mc, "building_completion", "Until rooms placed", { min = 1, max = 81, unit = "/ 81", detail = "Planned rooms placed, counting the entrance and the Architect but not empty tiles" })
    end
    W.toggle(mc, "sixth_alternative", "6th medallion alternative", "Allow a Reroll Hand, Bonus Room or Level Up medallion to be kept as the 6th medallion instead of a lock")
    if mc.sixth_alternative then
        W.toggle(mc, "sixth_reroll", "Reroll Hand", nil)
        W.toggle(mc, "sixth_bonus", "Bonus Room", nil)
        W.toggle(mc, "sixth_levelup", "Level Up Room", nil)
    end
    W.toggle(mc, "unstuck_respawn", "Unstuck to checkpoint", "Travel to a checkpoint when standing in the same spot for 20 s")
    W.toggle(mc, "ignore_benches", "Ignore crafting benches", "Do not take currency from the temple crafting benches")
    if mc.ignore_benches then
        W.toggle(mc, "keep_sac_bench", "Except Sacrificial Chamber", "Still use the Morphology Mechanism bench in the Sacrificial Chamber for the Vaal Cultivation Orb")
    end
    W.toggle(mc, "avoid_atziri", "Avoid Atziri", "Stay out of Atziri's arena while clearing the temple")
    if mc.avoid_atziri then W.toggle(mc, "panic_atziri", "Panic mode", "Also stay out of the room leading to Atziri") end
    W.toggle(mc, "debug_log", "Debug log", "Write every solver step to the log")
end

return M
