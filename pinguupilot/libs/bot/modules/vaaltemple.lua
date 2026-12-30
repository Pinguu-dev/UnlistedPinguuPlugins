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

local LOCK_ORDERS = { "MostProtection", "SnakeOrder" }

local function plan_state(mc, kit)
    if (mc.plan_url or "") == "" then
        kit.callout("info", "Build a plan on " .. Sulo.Url .. " and paste its link here.")
        return
    end
    local grid, err = plan(mc)
    if not grid then
        kit.callout("error", "This plan could not be read: " .. tostring(err))
        return
    end
    local rooms = 0
    for i = 0, Data.GRID_WIDTH * Data.GRID_HEIGHT - 1 do
        if grid.tiles[i].room.Id ~= "Nothing" then rooms += 1 end
    end
    local fine = true
    Solver.ValidatePlan(mc, grid, nil, function(bad, text)
        fine = false
        kit.callout(bad and "error" or "warning", text)
    end)
    if fine then kit.callout("success", "Your plan is ready: " .. rooms .. " rooms.") end
end

local function building(mc, W, kit)
    kit.section("Rooms")
    kit.reveal("temple_planned", mc.unplanned ~= true, function()
        kit.field("Protect first", function()
            local ch, i = kit.dropdown("Protect first##locking_priority", { "Rooms that protect the most", "The longest path" }, table.find(LOCK_ORDERS, mc.locking_priority) or 1)
            if ch then
                mc.locking_priority = LOCK_ORDERS[i]
                require("bot.store").touch()
            end
        end)
        W.toggle(mc, "architect_moving", "Move the Architect", "To his place in your plan")
        W.toggle(mc, "center_trash", "Spare rooms in the middle", "They are lost first, not your good ones")
        kit.reveal("temple_trash", mc.center_trash == true, function()
            W.number(mc, "center_trash_radius", "How far from the middle", { min = 1, max = 5, detail = "1 = only the middle, 5 = anywhere" })
            W.toggle(mc, "center_trash_margin", "Keep room for the path", "For the next 5 rooms of your plan")
            W.toggle(mc, "center_trash_only_non_path", "Only rooms that are no path")
        end)
    end)
    W.toggle(mc, "dont_level_sac_chamber", "Sacrificial Chamber stays low", "So you can sacrifice rooms by hand")
    W.toggle(mc, "block_synthflesh", "Never place a Synthflesh Lab")
end

local function medallions(mc, W, kit)
    kit.section("Medallions")
    W.toggle(mc, "use_capacity_medallions", "Use medallions for space", "You can hold more crystals")
    W.toggle(mc, "use_reroll_hand", "Use medallions for new cards", "After your planned rooms are placed")
    kit.reveal("temple_reroll", mc.use_reroll_hand == true, function()
        W.number(mc, "min_cards_reroll", "Only with at least", { min = 1, max = 6, unit = "cards" })
    end)
    W.toggle(mc, "sixth_alternative", "Keep a special 6th medallion", "Instead of one that locks a room")
    kit.reveal("temple_sixth", mc.sixth_alternative == true, function()
        W.toggle(mc, "sixth_reroll", "One for new cards")
        W.toggle(mc, "sixth_bonus", "One for a bonus room")
        W.toggle(mc, "sixth_levelup", "One for a better room")
    end)
end

local function running(mc, W, kit)
    kit.section("Inside the temple")
    W.toggle(mc, "avoid_atziri", "Stay away from Atziri")
    kit.reveal("temple_atziri", mc.avoid_atziri == true, function()
        W.toggle(mc, "panic_atziri", "Also skip the room before her")
    end)
    W.toggle(mc, "building_mode", "Leave early", "For the next temple. Loot may be left behind")
    kit.reveal("temple_early", mc.building_mode == true, function()
        W.number(mc, "building_completion", "Until this many rooms", { min = 1, max = 81, unit = "of 81", detail = "Planned rooms that are placed" })
    end)
    W.toggle(mc, "ignore_benches", "Skip the crafting benches")
    kit.reveal("temple_benches", mc.ignore_benches == true, function()
        W.toggle(mc, "keep_sac_bench", "But use the Sacrificial Chamber")
    end)
    W.toggle(mc, "unstuck_respawn", "Go to a checkpoint when stuck", "After 20 seconds in the same place")
    W.toggle(mc, "debug_log", "Write every step to the log")
end

function M.settings(mc, W)
    local kit = require("kit")
    local Parts = require("bot.parts")
    kit.callout("warning", "Still being tested. It can ruin a temple you have already built.")
    W.number(mc, "min_crystals", "Start with at least", { min = CRYSTAL_COST, max = 60, step = CRYSTAL_COST, unit = "crystals" })
    W.toggle(mc, "unplanned", "Build without a plan", "Works, but the temple gets worse")
    kit.reveal("temple_plan", mc.unplanned ~= true, function()
        W.text(mc, "plan_url", "Link to your plan")
        kit.space(6)
        plan_state(mc, kit)
    end)
    Parts.more("temple_build", "Rooms", function() building(mc, W, kit) end)
    Parts.more("temple_medals", "Medallions", function() medallions(mc, W, kit) end)
    Parts.more("temple_run", "Inside the temple", function() running(mc, W, kit) end)
end

return M
