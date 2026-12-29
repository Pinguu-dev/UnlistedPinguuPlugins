local H = require("bot.hideouts")
local Atlas = require("bot.atlas")
local Store = require("bot.store")

local M = {
    id = "playerhideout",
    name = "Player Hideouts",
    icon = "house",
    scope = "map",
    text = "In a Player Hideout it activates the Corrupted Precursor Beacon and picks the maps to modify. In the last modified map it waits for the reward chest, opens it and picks up everything it drops.",
    defaults = { enabled = true },
}

local HOME_FLAG = "ThisIsMyHideout"
local VISIT_LIMIT_MS = 180000
local SEND_LIMIT = 12
local SAME_MAP_LIMIT = 2
local BEACON_RANGE = 28
local PICK_WAIT_MS = 4000
local CHEST_SCAN_MS = 500
local CHEST_WAIT_LAST_MS = 20000
local CHEST_WAIT_MS = 6000
local CHEST_SEEN_MS = 60000
local LOOT_WAIT_MS = 4000
local CHEST_TRIES = 8
local WAYPOINT = "Metadata/MiscellaneousObjects/Waypoint"
local EXIT_RANGE = 400
local EXIT_TRIES = 4
local EXIT_RETRY_MS = 3000

local function fresh()
    return { sends = 0, chest_at = -math.huge, bad = {}, tries = {}, travels = 0 }
end

local st = fresh()

function M.on_area()
    st = fresh()
end

local function find_beacon(ctx)
    local best, bd = nil, math.huge
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = H.BEACON }) or {}) do
        local p = ctx.act.position(e)
        local d = p and ctx.move.dist(ctx.pos, p) or math.huge
        if d < bd then best, bd = e, d end
    end
    return best, bd
end

local function visiting(ctx)
    if st.since then return true end
    if ctx.area:get_id() == H.AREA then return true end
    if not ctx.area:is_hideout() or st.home then return false end
    local ok, home = pcall(core.quests.is_flag_set, HOME_FLAG)
    if ok and home == true then
        st.home = true
        H.set_home(ctx.area:get_id())
        return false
    end
    if not H.pending_visit() then return false end
    return (ok and home == false) or find_beacon(ctx) ~= nil
end

local function atlas_open()
    return core.endgame.is_open() == true
end

function M.selecting()
    return st.since ~= nil and atlas_open()
end

function M.inside()
    return st.since ~= nil
end

function M.chest_state()
    if st.opened_at then return "loot" end
    if st.chest then return "open" end
    local map = H.data().map
    return st.hold_since and map and map.last and "waiting" or nil
end

local function finish(ctx, text)
    st.done = true
    H.finish_visit(st.picked ~= nil)
    ctx.event(text)
end

local function nearest_exit(ctx, filter, accept)
    filter.max_distance = EXIT_RANGE
    local best, bd = nil, math.huge
    for _, e in ipairs(filter.kind == "portal" and ctx.act.portals(EXIT_RANGE) or core.object_manager.get_entities(filter) or {}) do
        local id = e:get_id()
        if id and not st.bad[id] and e:is_targetable() ~= false and (not accept or accept(e)) then
            local p = ctx.act.position(e)
            local d = p and ctx.move.dist(ctx.pos, p) or math.huge
            if d < bd then best, bd = e, d end
        end
    end
    return best
end

local function return_portal(ctx)
    local me = ctx.me:get_name()
    return nearest_exit(ctx, { kind = "portal" }, function(e)
        local path = tostring(e:get_path() or "")
        if not ctx.act.player_portal(path) then return false end
        local owner = e:get_portal_owner()
        return owner == nil or owner == "" or owner == me
    end)
end

local function use_exit(ctx, e, name)
    local id = e:get_id()
    local tries = st.tries[id] or 0
    if tries >= EXIT_TRIES then
        if ctx.now - st.exit_sent_at >= EXIT_RETRY_MS then
            st.bad[id] = true
            ctx.event("the " .. name .. " does not take me out of the Player Hideout")
        end
        return
    end
    local res, why = ctx.act.interact(ctx, e, "hideout_exit:" .. id, { force = true, retry_ms = EXIT_RETRY_MS })
    if res == "sent" then
        st.tries[id] = tries + 1
        st.exit_sent_at = ctx.now
    elseif res == "fail" then
        st.bad[id] = true
        ctx.event("cannot reach the " .. name .. " (" .. tostring(why) .. ")")
    end
end

local function leave_by_waypoint(ctx)
    local home = H.home()
    if not home or st.travels >= EXIT_TRIES then return nil end
    local w = core.waypoints.nodes()
    if w and w.panel_open and w.travel then
        if ctx.act.every("hideout_travel", EXIT_RETRY_MS, ctx.now) then
            st.travels += 1
            local ok, why = core.waypoints.travel(home)
            if not ok then ctx.log_once("hideout travel " .. tostring(why), "Bot: waypoint travel to " .. home .. " refused: " .. tostring(why)) end
        end
        return "travelling to my hideout with the waypoint"
    end
    local waypoint = nearest_exit(ctx, { path_contains = WAYPOINT })
    if not waypoint then return nil end
    if atlas_open() then
        ctx.act.close_panels(ctx.now)
        return "closing the Atlas"
    end
    use_exit(ctx, waypoint, "waypoint")
    return "walking to the waypoint"
end

local function leave(ctx)
    local portal = return_portal(ctx)
    if portal or not st.entry_done then
        if atlas_open() then
            ctx.act.close_panels(ctx.now)
            return "running", "closing the Atlas"
        end
        if portal then
            use_exit(ctx, portal, "return portal")
            return "running", "leaving through the return portal"
        end
        local res = ctx.move.to(ctx, st.entry, "hideout_entry", { near = 6 })
        if res == "arrived" or res == "fail" then st.entry_done = true end
        return "running", "walking back to the return portal"
    end
    local note = leave_by_waypoint(ctx)
    if note then return "running", note end
    ctx.log_once("hideout stuck", "Bot: no portal and no waypoint takes me out of this Player Hideout")
    return "running", "no way out found, please leave by hand"
end

local function select_maps(ctx, sel)
    if st.sent_at and ctx.now - st.sent_at < PICK_WAIT_MS then return "running", "waiting for the modified maps" end
    if st.sends >= SEND_LIMIT then
        finish(ctx, "the beacon did not take a map, skipping this Player Hideout")
        return "running", "the beacon did not take a map"
    end
    st.offers = st.offers or {}
    local possible, near = {}, {}
    local visit = H.data().visit
    for _, p in ipairs(sel.possible or {}) do
        if (st.offers[p.x .. "," .. p.y] or 0) < SAME_MAP_LIMIT then
            possible[#possible + 1] = p
            if visit and ctx.move.dist(p, visit) <= BEACON_RANGE then near[#near + 1] = p end
        end
    end
    if #near > 0 then possible = near end
    local pick, n = Atlas.pick_cluster(Store.module("device"), possible, core.endgame.get_nodes() or {}, 16)
    if not pick then return "running", "waiting for the maps the beacon offers" end
    local spot = pick.x .. "," .. pick.y
    st.offers[spot] = (st.offers[spot] or 0) + 1
    st.sends += 1
    st.sent_at = ctx.now
    local r, why
    if pick.id then
        r, why = core.endgame.pick_selection_node(pick.id)
    else
        r, why = core.endgame.select_pin(pick.x, pick.y)
    end
    local name = tostring(n and (n.area_name or n.area) or (pick.x .. ", " .. pick.y))
    local s = n and n.state or {}
    core.log(string.format("Bot: beacon pick %d: %s at %s, %d offered, %d selected, remaining %s, state %s, attempted %s, sent %s", st.sends, name, spot, #(sel.possible or {}),
        #(sel.selected or {}), tostring(sel.remaining), tostring(s.pin_state), tostring(s.attempted), tostring(r and r.sent)))
    if r then
        st.picked = name
    else
        core.log("Bot: beacon pick of " .. name .. " refused: " .. tostring(why))
    end
    return "running", "modifying " .. name .. " and the maps around it"
end

local function search_beacon(ctx)
    if ctx.act.every("hideout_frontier", 1500, ctx.now) then
        local ok, f = pcall(core.nav.find_frontier, "minimap", { from = { x = ctx.pos.x, y = ctx.pos.y }, links = true })
        st.frontier = ok and type(f) == "table" and f.cell or nil
    end
    if st.frontier then ctx.move.to(ctx, st.frontier, "hideout_frontier", { near = 6 }) end
    return "running", "searching the Corrupted Precursor Beacon"
end

function M.takeover(ctx)
    if not visiting(ctx) then return nil end
    st.since = st.since or ctx.now
    st.entry = st.entry or { x = ctx.pos.x, y = ctx.pos.y }
    if not st.done and ctx.now - st.since > VISIT_LIMIT_MS then
        finish(ctx, "could not use the beacon in time, skipping this Player Hideout")
    end
    if st.done then return leave(ctx) end
    local ask = (st.used_at or st.sends > 0) and core.game_ui.get_confirmation() or nil
    if ask and ask.yes then
        ctx.log_once("beacon question " .. tostring(ask.text), "Bot: beacon question: " .. tostring(ask.text))
        if ctx.act.every("hideout_confirm", 1000, ctx.now) then core.game_ui.answer_confirmation(true, { direct = true }) end
        return "running", "confirming the beacon"
    end
    local okS, sel = pcall(core.endgame.get_selection)
    if okS and type(sel) == "table" and sel.mode == "archon" then return select_maps(ctx, sel) end
    if st.picked then
        finish(ctx, "beacon used on " .. st.picked)
        return leave(ctx)
    end
    if atlas_open() then
        st.atlas_since = st.atlas_since or ctx.now
        if ctx.now - st.atlas_since > PICK_WAIT_MS then
            st.atlas_since = nil
            ctx.act.close_panels(ctx.now)
        end
        return "running", "waiting for the map selection"
    end
    st.atlas_since = nil
    local beacon, distance = find_beacon(ctx)
    if not beacon then return search_beacon(ctx) end
    if beacon:is_targetable() == false and distance < 40 then
        st.dead_since = st.dead_since or ctx.now
        if ctx.now - st.dead_since > 5000 then finish(ctx, "the beacon is already used up") end
        return "running", "waiting for the beacon"
    end
    st.dead_since = nil
    local res, why = ctx.act.interact(ctx, beacon, "hideout_beacon", { retry_ms = 3000, force = true })
    if res == "sent" then st.used_at = ctx.now end
    return "running", "activating the beacon (" .. tostring(why or res) .. ")"
end

local function opened(e)
    if e:is_opened() == true then return true end
    local c = e:get_chest()
    return c ~= nil and c.opened == true
end

local function mark_opened(ctx)
    if st.opened_at then return end
    st.opened_at = ctx.now
    H.chest_opened()
    ctx.event("opened the Player Hideout reward chest")
end

function M.propose(ctx, out)
    if st.opened_at then return end
    if ctx.now - st.chest_at >= CHEST_SCAN_MS then
        st.chest_at = ctx.now
        st.chest = nil
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = H.CHEST, sleeping = true }) or {}) do
            local p = ctx.act.position(e)
            if st.zone and opened(e) then
                mark_opened(ctx)
                return
            end
            if p and not opened(e) then
                st.chest = { id = e:get_id(), x = p.x, y = p.y }
                if not st.seen_at then core.log(string.format("Bot: Player Hideout reward chest at %d,%d, %d cells away", p.x, p.y, ctx.move.dist(ctx.pos, p))) end
                st.seen_at = st.seen_at or ctx.now
            end
        end
    end
    local c = st.chest
    if not c then return end
    out[#out + 1] = {
        key = "hideout_chest:" .. c.id, kind = "hideout_chest", label = "Open the Player Hideout reward chest", entity_id = c.id,
        cell = { x = c.x, y = c.y }, collect = true, interrupt = true,
        score = ctx.score(100000, 1, ctx.move.dist(ctx.pos, c)),
    }
end

function M.run(task, ctx)
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "fail", "gone" end
    if opened(e) then
        mark_opened(ctx)
        return "done", "opened"
    end
    if (task.state.sends or 0) >= CHEST_TRIES then return "fail", "the chest does not open" end
    if not st.zone and ctx.move.dist(ctx.pos, task.cell) < 30 then
        st.zone = true
        ctx.bot.by_id.loot.reward_zone(task.cell)
    end
    local res, why = ctx.act.interact(ctx, e, task.key, { force = true })
    if res == "sent" then task.state.sends = (task.state.sends or 0) + 1 end
    if res == "fail" then return "fail", why end
    return "running", res
end

local function log_surroundings(ctx, m, text)
    local parts = {}
    for _, word in ipairs({ "Hideout", "Reward", "Archon" }) do
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = word, sleeping = true }) or {}) do
            local p = ctx.act.position(e)
            if #parts < 12 then parts[#parts + 1] = tostring(e:get_path()) .. (p and string.format(" (%d cells)", ctx.move.dist(ctx.pos, p)) or "") end
        end
    end
    core.log("Bot: modified map " .. m.area .. " " .. text .. ", last=" .. tostring(m.last) .. ", reward=" .. tostring(m.reward) .. ", objects: " .. (#parts > 0 and table.concat(parts, ", ") or "none"))
end

function M.hold_exit(ctx, reason)
    if reason ~= "map done" then return false end
    if st.opened_at then return ctx.now - st.opened_at < LOOT_WAIT_MS end
    if st.chest then return ctx.now - st.seen_at < CHEST_SEEN_MS end
    local m = H.current_map(ctx.area:get_id())
    if not m then return false end
    if not st.hold_since then
        st.hold_since = ctx.now
        log_surroundings(ctx, m, "complete")
    end
    if ctx.now - st.hold_since < (m.last and CHEST_WAIT_LAST_MS or CHEST_WAIT_MS) then return true end
    if not st.hold_over then
        st.hold_over = true
        log_surroundings(ctx, m, "left without a chest")
    end
    return false
end

return M
