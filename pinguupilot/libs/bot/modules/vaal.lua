local Move = require("bot.move")
local Tasks = require("bot.tasks")

local M = {
    id = "vaal",
    name = "Vaal Temple",
    icon = "pyramid",
    scope = "map",
    text = "Clears the Vaal Beacons in maps: fights the beacon monsters and mini bosses, walks onto the beacon when none are left, explores for beacons while the Incursion map objective is open and opens the Vaal chests.",
    defaults = { enabled = true, clear_beacons = true, explore_beacons = true, open_chests = true },
    priorities = {
        { key = "vaal", label = "Vaal Temple: Clear Vaal Beacons", default = 1.0 },
        { key = "vaal_explore", label = "Vaal Temple: Explore for Vaal Beacons", default = 0.2 },
        { key = "vaal_chests", label = "Vaal Temple: Open Vaal Chests", default = 1.0 },
    },
}

local BEACON_PATH = "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionPedestalEncounter"
local CHEST_PATH = "Metadata/Chests/LeagueIncursion/EncounterChest"
local WAYGATE_TILE = "Metadata/Terrain/Leagues/Incursion/Tiles/Features/Waygates/Waygate"
local BEACON_BUFF = "incursion_world_monster"
local BEACON_ICON = "IncursionArchitectUpgrade"
local CLEARED_SKIP = 69
local BEACON_FIGHT_RADIUS = 60
local MINI_BOSSES = {
    ["Metadata/Monsters/LeagueIncursionNew/MiniBosses/IncursionChainedBeastBoss/ChainedBeastBoss.ao"] = true,
    ["Metadata/Monsters/LeagueIncursionNew/MiniBosses/IncursionSunPriestBoss/VaalPriestBoss.ao"] = true,
    ["Metadata/Monsters/LeagueIncursionNew/MiniBosses/IncursionVaalColossusBoss/VaalColossusBoss.ao"] = true,
    ["Metadata/Monsters/LeagueIncursionNew/MiniBosses/IncursionVaalSentinelBoss/VaalSentinel.ao"] = true,
    ["Metadata/Monsters/LeagueIncursionNew/MiniBosses/SoulCoreQuadrillaBoss/SoulcoreQuadrilla.ao"] = true,
    ["Metadata/Monsters/LeagueIncursionNew/MiniBosses/SoulCoreFusedSkeletonBoss/SoulcoreFusedSkeleton.ao"] = true,
}
local REFRESH_MS = 400
local BASE = 100

local function fresh()
    return { tasks = {}, at = -math.huge, tiles = nil, frontier = nil, frontier_at = -math.huge, objective = nil, objective_at = -math.huge,
        seen_beacons={}, cleared_beacons={} }
end

local st = fresh()

function M.on_area()
    st = fresh()
end

local function dist(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

local function pos_of(e)
    local ok, p = pcall(e.get_position, e)
    return ok and p or nil
end

local function alive(e)
    local ok, v = pcall(e.is_alive, e)
    return ok and v == true
end

local function targetable(e)
    local ok, v = pcall(e.is_targetable, e)
    return ok and v == true
end

local function is_spirit(e)
    local ok, p = pcall(e.get_path, e)
    return ok and tostring(p or ""):find("TormentedSpirits", 1, true) ~= nil
end

local function activated(e)
    local ok, s = pcall(e.get_state_machine, e)
    return ok and type(s) == "table" and s.activated or nil
end

local function objective_open(ctx)
    if ctx.now - st.objective_at < 2000 then return st.objective end
    st.objective_at = ctx.now
    local open = false
    local ok, list = pcall(core.league.get_objectives, { which = "all" })
    for _, o in ipairs(ok and type(list) == "table" and list or {}) do
        if o.id == "Incursion" then
            open = o.available == true and o.completed ~= true
            break
        end
    end
    st.objective = open
    return open
end

local function waygate_tiles(ctx)
    if st.tiles then return st.tiles end
    local ok, rows = pcall(ctx.area.get_tiles, ctx.area, { match = WAYGATE_TILE })
    local out = {}
    for _, t in ipairs(ok and type(rows) == "table" and rows or {}) do
        if tostring(t.path or ""):find(WAYGATE_TILE, 1, true) and t.cell then out[#out + 1] = { x = t.cell.x, y = t.cell.y, key = t.tx .. ":" .. t.ty } end
    end
    st.tiles = out
    return out
end

local function frontier(ctx)
    if ctx.now - st.frontier_at > 1500 then
        st.frontier_at = ctx.now
        local ok, f = pcall(core.nav.find_frontier, "minimap", { from = { x = ctx.pos.x, y = ctx.pos.y }, links = true })
        st.frontier = ok and type(f) == "table" and f.cell and f or nil
    end
    return st.frontier
end

local function beacon_monsters(ctx, beacon)
    local out = {}
    for _, e in ipairs(core.object_manager.get_entities({ kind = "monster" }) or {}) do
        if alive(e) and targetable(e) and not is_spirit(e)
            and e:is_hostile()==true and e:cannot_be_damaged()~=true then
            local id = e:get_id()
            local hit = false
            local okB, has = pcall(e.has_buff, e, BEACON_BUFF)
            if okB and has == true then
                hit = true
            else
                local okA, ao = pcall(e.get_animated_path, e)
                if okA and ao and MINI_BOSSES[ao] then hit = true end
            end
            if not hit and beacon then
                local path = tostring(e:get_path() or "")
                local bp = pos_of(e)
                local okH, hostile = pcall(e.is_hostile, e)
                local okT, targ = pcall(e.is_targetable, e)
                local okD, cbd = pcall(e.cannot_be_damaged, e)
                if bp and okH and hostile == true and okT and targ == true and not (okD and cbd == true)
                    and ((path:find("LeagueIncursionNew/Corruption", 1, true) and dist(bp, beacon) <= 150) or dist(bp, beacon) <= BEACON_FIGHT_RADIUS) then
                    hit = true
                end
            end
            local p = hit and pos_of(e)
            if p and beacon and dist(p,beacon)>150 then p=nil end
            if p and id and not ctx.bot.is_ignored(id) then out[#out + 1] = { id = id, pos = p } end
        end
    end
    return out
end

local function refresh(ctx)
    local mc = ctx.mcfg(M.id)
    local out = {}
    local prio = ctx.priority("vaal")
    if mc.clear_beacons ~= false then
        local cleared, known = {}, {}
        for _,p in pairs(st.seen_beacons) do known[#known+1]=p end
        for _,p in pairs(st.cleared_beacons) do cleared[#cleared+1]=p end
        local function near_cleared(p)
            for _, c in ipairs(cleared) do
                if dist(p, c) <= CLEARED_SKIP then return true end
            end
            return false
        end
        local function near_known(p,radius)
            for _,c in ipairs(known) do if dist(p,c)<=radius then return true end end
            return false
        end
        local handled = false
        for _, b in ipairs(core.object_manager.get_entities({ path_contains = BEACON_PATH }) or {}) do
            local p = pos_of(b)
            if p then
                st.seen_beacons[b:get_id()]=p
                known[#known+1]=p
                if activated(b) == 3 then
                    st.cleared_beacons[b:get_id()]=p
                    cleared[#cleared + 1] = p
                else
                    local group="vaal_beacon:"..tostring(b:get_id())
                    local mobs = beacon_monsters(ctx, p)
                    for _, m in ipairs(mobs) do
                        out[#out + 1] = {
                            key = "vaal_mob:" .. m.id, kind = "fight", label = "Fighting Vaal Beacon monster", entity_id = m.id, cell = m.pos,
                            score = ctx.score(BASE, prio), recovery_key=group,
                        }
                    end
                    if #mobs == 0 then
                        out[#out + 1] = {
                            key = "vaal_beacon:" .. tostring(b:get_id()), kind = "beacon", label = "Clearing Vaal Beacon", entity_id = b:get_id(),
                            cell = p, repeatable = true, score = ctx.score(BASE, prio), recovery_key=group,
                        }
                    end
                    if not Tasks.is_deferred(group,ctx.now) then handled = true end
                end
            end
        end
        if not handled and mc.explore_beacons ~= false and objective_open(ctx) then
            local done = false
            local okI, icons = pcall(core.map.get_icons, { icons = { BEACON_ICON } })
            for _, i in ipairs(okI and type(icons) == "table" and icons or {}) do
                local p = { x = i.x, y = i.y }
                local key = "vaal_icon:" .. i.x .. "," .. i.y
                if not near_known(p,10) and not near_cleared(p) and not ctx.tasks.blacklist[key] and not ctx.tasks.done[key] and not Tasks.is_deferred(key,ctx.now) then
                    out[#out + 1] = {
                        key = key, kind = "goto", label = "Clearing Vaal Beacon (Minimap Icon)", cell = p,
                        data = { near = 10 }, score = ctx.score(BASE, prio),
                    }
                    done = true
                    break
                end
            end
            if not done then
                for _, t in ipairs(waygate_tiles(ctx)) do
                    local key = "vaal_tile:" .. t.key
                    if not near_known(t,CLEARED_SKIP) and not near_cleared(t) and not ctx.tasks.blacklist[key] and not ctx.tasks.done[key] and not Tasks.is_deferred(key,ctx.now) then
                        out[#out + 1] = {
                            key = key, kind = "goto", label = "Finding Vaal Beacon", cell = { x = t.x, y = t.y },
                            data = { near = 23 }, score = ctx.score(BASE, ctx.priority("vaal_explore")),
                        }
                        done = true
                        break
                    end
                end
            end
            if not done then
                local f = frontier(ctx)
                if f and not near_known(f.cell,20) and not ctx.tasks.blacklist["vaal_explore:" .. tostring(f.id)] and not Tasks.is_deferred("vaal_explore:"..tostring(f.id),ctx.now) then
                    out[#out + 1] = {
                        key = "vaal_explore:" .. tostring(f.id), kind = "goto", label = "Exploring for Vaal Beacon", cell = f.cell,
                        data = { near = 23 }, score = ctx.score(BASE, ctx.priority("vaal_explore")),
                    }
                end
            end
        end
    end
    if mc.open_chests ~= false then
        for _, c in ipairs(core.object_manager.get_entities({ path_contains = CHEST_PATH }) or {}) do
            local p = pos_of(c)
            if p and targetable(c) then
                out[#out + 1] = {
                    key = "vaal_chest:" .. tostring(c:get_id()), kind = "chest", label = "Opening Vaal Chest", entity_id = c:get_id(),
                    cell = p, score = ctx.score(BASE, ctx.priority("vaal_chests")),
                }
            end
        end
    end
    st.tasks = out
end

function M.propose(ctx, out)
    if ctx.now - st.at >= REFRESH_MS then
        st.at = ctx.now
        local ok, err = pcall(refresh, ctx)
        if not ok then
            ctx.log_once("vaal refresh", "Bot: vaal refresh failed: " .. tostring(err))
            st.tasks = {}
        end
    end
    for _, t in ipairs(st.tasks) do
        local c = {}
        for k, v in pairs(t) do c[k] = v end
        out[#out + 1] = c
    end
end

function M.run(task, ctx)
    if task.kind == "goto" then
        local res, why = Move.to(ctx, task.cell, task.key, { near = task.data and task.data.near or 10 })
        if res == "fail" then return "fail", why end
        if res == "arrived" then return "done", "reached" end
        return "running", task.label
    end
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "done", "gone" end
    if task.kind == "fight" then
        if not alive(e) then return "done", "killed" end
        local p = pos_of(e)
        if not p then return "done", "gone" end
        local res, why = Move.to(ctx, p, task.key, { near = math.max(4, ctx.pilot.reach() * 0.6), circle = true })
        if res == "fail" then
            ctx.bot.ignore(task.entity_id)
            return "fail", why
        end
        return "running", task.label
    end
    if task.kind == "beacon" then
        if activated(e) == 3 then return "done", "beacon cleared" end
        local p = pos_of(e)
        if not p then return "done", "gone" end
        local state=task.state
        if dist(ctx.pos,p)>6 then
            local res, why = Move.to(ctx, p, task.key, { near = 4, no_sprint=true })
            if res == "fail" then return "defer", why end
            if res == "arrived" and dist(ctx.pos,p)>6 then return "defer","closest walkable point cannot reach beacon" end
            if res~="arrived" then return "running",task.label end
        end
        if not state.arrived_at then
            state.arrived_at=ctx.now
            Move.stop_moving()
        end
        local okS, ss=pcall(e.get_state_machine,e)
        if okS and type(ss)=="table" then
            local sig=table.concat({tostring(ss.activated),tostring(ss.progress),tostring(ss.alive_mons),tostring(ss.alive_bosses)},":")
            if state.beacon_sig~=sig then state.beacon_sig=sig;state.arrived_at=ctx.now end
        end
        local mobs=beacon_monsters(ctx,p)
        if #mobs>0 then return "done","beacon monsters present; returning to combat" end
        local okI, it=pcall(e.get_interaction,e)
        if targetable(e) and okI and type(it)=="table" and it.available==true and it.enabled==true then
            local res, why=ctx.act.interact(ctx,e,task.key,{retry_ms=700})
            if res=="fail" then return "defer",why end
        end
        -- Arrival is not completion. Unavailable/untargetable beacons must
        -- yield without keeping the player trapped at their coordinates.
        if ctx.now-state.arrived_at>=5000 then return "defer","beacon state did not confirm activation" end
        return "running", "waiting for beacon activation"
    end
    if task.kind == "chest" then
        if not targetable(e) then return "done", "opened" end
        local res, why = ctx.act.interact(ctx, e, task.key, { retry_ms = 1200 })
        if res == "fail" then return "fail", why end
        return "running", task.label
    end
    return "done", "unknown task"
end

function M.settings(mc, W)
    W.toggle(mc, "clear_beacons", "Clear Vaal Beacons", "Clear the Vaal Beacons found in maps")
    W.toggle(mc, "explore_beacons", "Explore for Vaal Beacons", "If no Vaal Beacon was found yet, explore the map until one is found")
    W.toggle(mc, "open_chests", "Open Vaal Chests", "Open the Vaal chests after clearing a Vaal Beacon")
end

return M
