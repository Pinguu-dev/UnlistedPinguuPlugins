local Data = require("bot.vaaltemple.data")
local Grid = require("bot.vaaltemple.grid")
local Solver = require("bot.vaaltemple.solver")
local U = require("bot.vaaltemple.util")

local Hub = {}

local CONSOLE = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/HubInteractible"
local TRANSITION = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/HubTransition"
local SUMMON = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/SummonAllyHub"
local DORYANI = "Metadata/NPC/Four_Act4/DoryaniTown"
local HUB_PASSIVE = "AtlasLeagueIncursionHub"
local ACTION_TIMEOUT_MS = 10000
local TRAVEL_TIMEOUT_MS = 15000
local MAX_ACTION_FAILS = 4

Hub.st = { actions = nil, index = 1, fails = 0, finishing = false, entering = false, stash_done = false, travel = {} }

function Hub.reset_area()
    local s = Hub.st
    s.actions, s.index, s.entering, s.travel = nil, 1, false, {}
    s.start_sent, s.close_sent, s.capacity, s.capacity_refused = nil, nil, nil, nil
    s.enter_at,s.open_seen,s.grid_seen,s.start_tries,s.no_open_at,s.console_at=nil,nil,nil,nil,nil,nil
end

local function stop(ctx, text)
    -- A bad plan or refused action must not stop all mapping. Never close
    -- or start an unconfirmed temple to work around a planning error.
    ctx.event("Vaal Temple: " .. text .. "; skipping this temple visit")
    local s=Hub.st
    s.done,s.ran_since_map=true,true
    s.actions,s.entering,s.start_sent=nil,false,nil
    ctx.move.stop_moving()
    return "running",text
end

local function nearest(ctx, list, pred)
    local best, bd = nil, math.huge
    for _, e in ipairs(list) do
        if pred == nil or pred(e) then
            local p = U.pos(e)
            local d = p and U.dist(ctx.pos, p) or math.huge
            if d < bd then best, bd = e, d end
        end
    end
    return best
end

function Hub.quest_line(ctx)
    local ok, qs = pcall(core.quests.get_state, "IncursionQuest2")
    if not ok or type(qs) ~= "table" or qs.complete == true then return false end
    local state = tonumber(qs.order) or -1
    if state == -1 or state >= 19 then
        local summon = nearest(ctx, U.entities(SUMMON), U.targetable)
        if summon then
            ctx.act.interact(ctx, summon, "vt_summon", { retry_ms = 1500 })
            return true, "summoning ally"
        end
        return true, "waiting for the NPC summon to appear"
    end
    if state >= 18 then
        local list = core.object_manager.get_entities({ ao_contains = DORYANI }) or {}
        local doryani = nearest(ctx, list, U.targetable)
        if doryani then
            ctx.act.interact(ctx, doryani, "vt_doryani", { retry_ms = 1500 })
            return true, "talking to Doryani"
        end
        return true, "waiting for Doryani to appear"
    end
    for _, npc in ipairs(core.object_manager.get_entities({ kind = "npc" }) or {}) do
        local okN, info = pcall(npc.get_npc, npc)
        if okN and type(info) == "table" and info.has_quest == true then
            ctx.act.interact(ctx, npc, "vt_quest_npc:" .. tostring(npc:get_id()), { retry_ms = 1500 })
            return true, "talking to quest NPC " .. tostring(info.name)
        end
    end
    return false
end

function Hub.open_console(ctx)
    if not U.window_open() then
        Hub.st.grid_seen=nil
        Hub.st.console_at=Hub.st.console_at or ctx.now
        if ctx.now-Hub.st.console_at>20000 then
            stop(ctx,"could not open the temple console within 20 seconds")
            return true,"skipping unavailable temple console"
        end
        local console = nearest(ctx, U.entities(CONSOLE))
        if console then
            local st, why = ctx.act.interact(ctx, console, "vt_console", { retry_ms = 1500 })
            if st == "fail" then return true, "could not reach the temple console (" .. tostring(why) .. ")" end
            return true, "opening the temple console"
        end
        return true, "looking for the temple console"
    end
    local t = U.temple(ctx.now)
    local ok, faults = Grid.IsLoaded(t)
    if not ok then
        Hub.st.grid_seen=nil
        Hub.st.console_at=Hub.st.console_at or ctx.now
        if ctx.now-Hub.st.console_at>20000 then
            stop(ctx,"temple grid did not load")
            return true,"skipping unreadable temple grid"
        end
        return true, "waiting for the temple grid to load: " .. table.concat(faults, ", ")
    end
    Hub.st.console_at=nil
    Hub.st.grid_seen=Hub.st.grid_seen or ctx.now
    if ctx.now-Hub.st.grid_seen<450 then return true,"confirming temple grid" end
    return false
end

local function find_card(t, card)
    for _, c in ipairs(t.cards or {}) do
        local flags = c.connections and Data.flags_of(c.connections) or bit32.band(c.doors or 0, Data.ALL)
        if c.room == card.room.Id and flags == card.flags then return { slot = c.slot } end
    end
    for _, h in ipairs(t.hand or {}) do
        if h.room == card.room.Id then return { hand = h.id } end
    end
    return nil
end

local function placeable(t, x, y)
    if type(t.placeable) ~= "table" then return nil end
    for _, p in ipairs(t.placeable) do
        if p.x == x and p.y == y then return true end
    end
    return false
end

local function run_placement(ctx, a, t)
    local s = a.state
    local existing=U.tile_room(t,a.x,a.y)
    if existing then
        if s.sent then return "done","placed "..a.card.room.Id.." ("..tostring(existing)..")" end
        return "fail","planned tile already occupied; recalculating"
    end
    if s.sent then
        if ctx.now - s.sent > ACTION_TIMEOUT_MS then return "fail", "room was not placed" end
        return "running", "waiting for " .. a.card.room.Id .. " to be placed"
    end
    local card = find_card(t, a.card)
    if not card then return "error", string.format("could not find a card for %s", a.card.room.Id) end
    if card.slot then
        if t.armed_slot ~= card.slot then
            if ctx.act.every("vt_arm", 400, ctx.now) then
                local r, why = core.incursion.arm_card(card.slot)
                if not r then return "running", "arming " .. a.card.room.Id .. " (" .. tostring(why) .. ")" end
                U.invalidate()
            end
            return "running", "arming " .. a.card.room.Id
        end
        if placeable(t, a.x, a.y) == false then
            return "error", string.format("cannot place %s at (%d, %d): the tile is not marked", a.card.room.Id, a.x, a.y)
        end
        local r, why = core.incursion.place_room(card.slot, a.x, a.y)
        if not r then
            if why == "not_placeable" or why == "bad_tile" then
                return "error", string.format("cannot place %s at (%d, %d) (%s)", a.card.room.Id, a.x, a.y, tostring(why))
            end
            return "running", "placing " .. a.card.room.Id .. " (" .. tostring(why) .. ")"
        end
    else
        local r, why = core.incursion.use_medallion(card.hand, { x = a.x, y = a.y })
        if not r then
            if why == "not_held" then return "error", "the bonus room medallion is gone" end
            return "running", "placing bonus room " .. a.card.room.Id .. " (" .. tostring(why) .. ")"
        end
    end
    core.log(string.format("VaalTemple: placing %s at (%d, %d): %s", a.card.room.Id, a.x, a.y, tostring(a.reason)))
    s.sent = ctx.now
    U.invalidate()
    return "running", "placing " .. a.card.room.Id
end

local function run_instant(ctx, a, t)
    local s = a.state
    if s.sent then
        if U.hand_count(t) ~= s.count then return "done", "used " .. a.medallion.medallion.Id end
        if ctx.now - s.sent > ACTION_TIMEOUT_MS then return "fail", "medallion was not used" end
        return "running", "waiting for " .. a.medallion.medallion.Id .. " to be used"
    end
    local h = U.find_hand(t, a.medallion.medallion.Id)
    if not h then return "error", "could not find medallion " .. a.medallion.medallion.Id end
    s.count = U.hand_count(t)
    local r, why = core.incursion.use_medallion(h.id)
    if not r then return "running", "using " .. a.medallion.medallion.Id .. " (" .. tostring(why) .. ")" end
    core.log("VaalTemple: using medallion " .. a.medallion.medallion.Id)
    s.sent = ctx.now
    U.invalidate()
    return "running", "using " .. a.medallion.medallion.Id
end

local function run_tile_medallion(ctx, a, t)
    local s = a.state
    if s.sent then
        if U.tile_sig(t, a.x, a.y) ~= s.sig and U.hand_count(t) ~= s.count then return "done", "used " .. a.medallion.medallion.Id end
        if ctx.now - s.sent > ACTION_TIMEOUT_MS then return "fail", "medallion was not used" end
        return "running", "waiting for " .. a.medallion.medallion.Id .. " to be used"
    end
    local h = U.find_hand(t, a.medallion.medallion.Id)
    if not h then return "error", "could not find medallion " .. a.medallion.medallion.Id end
    s.sig, s.count = U.tile_sig(t, a.x, a.y), U.hand_count(t)
    local r, why = core.incursion.use_medallion(h.id, { x = a.x, y = a.y })
    if not r then
        if why == "not_placeable" or why == "bad_tile" then
            return "error", string.format("cannot use %s at (%d, %d) (%s)", a.medallion.medallion.Id, a.x, a.y, tostring(why))
        end
        return "running", "using " .. a.medallion.medallion.Id .. " (" .. tostring(why) .. ")"
    end
    core.log(string.format("VaalTemple: using %s on (%d, %d): %s", a.medallion.medallion.Id, a.x, a.y, tostring(a.reason)))
    s.sent = ctx.now
    U.invalidate()
    return "running", "using " .. a.medallion.medallion.Id
end

function Hub.run_action(ctx, a)
    a.state = a.state or {}
    a.state.started=a.state.started or ctx.now
    if ctx.now-a.state.started>20000 then return "fail","temple action timed out" end
    local t = U.temple(ctx.now)
    if type(t) ~= "table" then return "running", "reading the temple" end
    if not U.window_open() then
        U.open_window(ctx)
        return "running", "opening the temple window"
    end
    if a.type == "Placement" then return run_placement(ctx, a, t) end
    if a.type == "InstantMedallion" then return run_instant(ctx, a, t) end
    if a.type == "TileMedallion" then return run_tile_medallion(ctx, a, t) end
    return "done"
end

function Hub.use_instant_medallions(ctx, mc)
    local s = Hub.st
    local t = U.temple(ctx.now)
    if type(t) ~= "table" then return false end
    if s.capacity then
        if U.hand_count(t) ~= s.capacity.count or ctx.now - s.capacity.at > ACTION_TIMEOUT_MS then
            s.capacity = nil
            if U.is_temple(ctx) then U.close_window(ctx) end
        end
        return true
    end
    if mc.use_capacity_medallions == false then return false end
    for _, h in ipairs(t.hand or {}) do
        if (h.medallion == "IncreaseMaxTokens" or h.medallion == "IncreaseMaxMedallions") and not (s.capacity_refused or {})[h.id] then
            if not U.window_open() then
                U.open_window(ctx)
                return true
            end
            if ctx.act.every("vt_capacity", 500, ctx.now) then
                local r, why = core.incursion.use_medallion(h.id)
                if r then
                    core.log("VaalTemple: using capacity medallion " .. h.medallion)
                    s.capacity = { count = U.hand_count(t), at = ctx.now }
                    U.invalidate()
                else
                    ctx.log_once("vt_capacity", "VaalTemple: capacity medallion refused: " .. tostring(why))
                    s.capacity_refused = s.capacity_refused or {}
                    s.capacity_refused[h.id] = true
                    U.close_window(ctx)
                    return false
                end
            end
            return true
        end
    end
    return false
end

local function open_entrance(ctx)
    return nearest(ctx,U.entities(TRANSITION),U.targetable)
end

function Hub.enter(ctx)
    if U.is_temple(ctx) then return "done" end
    local s=Hub.st
    local tr=open_entrance(ctx)
    s.enter_at=s.enter_at or ctx.now
    if not tr then
        -- Do not walk to the sealed transition. A stale button flag can
        -- otherwise strand the bot there instead of building at the console.
        ctx.move.stop_moving()
        s.entering,s.enter_at,s.open_seen=false,nil,nil
        s.grid_seen=nil
        U.invalidate()
        return "running","entrance not open; rechecking temple console"
    end
    if ctx.now-s.enter_at>25000 then return stop(ctx,"could not enter the confirmed temple entrance") end
    if U.window_open() then U.close_window(ctx); return "running","closing planning console before entering" end
    local st,why=ctx.act.interact(ctx,tr,"vt_enter",{retry_ms=1500,force=true})
    if st=="fail" then return "running","could not reach the temple entrance ("..tostring(why)..")" end
    return "running","entering the temple"
end

local function plan_errors(mc, planned, grid)
    local errors = {}
    Solver.ValidatePlan(mc, planned, grid, function(err, msg)
        if err then errors[#errors + 1] = msg end
    end)
    return errors
end

local function count_medallions(medallions, id)
    return medallions:filter(function(m) return m.medallion.Id == id end):size()
end

local function plan_next(ctx, mc, planned, t)
    local grid, cards, medallions = Solver.ReadGameState(t)
    local errors = plan_errors(mc, planned, grid)
    if #errors > 0 then return nil, table.concat(errors, " ") end
    Solver.cfg = mc
    local okS, actions = pcall(Solver.Solve, grid, planned, cards, medallions)
    if not okS then return nil, "solver error: " .. tostring(actions) end
    if #actions > 0 then return actions end
    if not mc.unplanned then
        local okL, locks = pcall(Solver.LockPlanned, grid, planned)
        if not okL then return nil, "lock planner error: " .. tostring(locks) end
        local lockCount = count_medallions(medallions, "PreventDeletionOfRoom")
        for i, tile in ipairs(locks) do
            if i > lockCount then break end
            if bit32.band(tile.flags, Data.DESTABILISATION_PREVENTED) == 0 then
                return { Data.TileMedallion(tile, Data.SampleMedallion("PreventDeletionOfRoom", nil), "LockPlanned") }
            end
        end
        if count_medallions(medallions, "LevelUpRoom") > 0 then
            local okU, upgrades = pcall(Solver.UpgradeRooms, grid, planned)
            if okU and upgrades[1] then
                return { Data.TileMedallion(upgrades[1], Data.SampleMedallion("LevelUpRoom", nil), "UpgradeRooms") }
            end
        end
    end
    return {}
end

function Hub.build(ctx, mc, planned)
    local s = Hub.st
    local q, qn = Hub.quest_line(ctx)
    if q then return "running", qn end
    local tr=open_entrance(ctx)
    if tr then
        s.open_seen=s.open_seen or ctx.now
        if ctx.now-s.open_seen>=350 then
            s.entering,s.enter_at=true,ctx.now
            core.log("VaalTemple: targetable temple entrance confirmed, entering")
            return "running","confirmed temple entrance open, entering"
        end
        return "running","confirming open temple entrance"
    end
    s.open_seen=nil
    if s.start_sent then
        if ctx.now-s.start_sent<=ACTION_TIMEOUT_MS then return "running","waiting for confirmed temple entrance" end
        s.start_sent=nil
        if (s.start_tries or 0)>=2 then return stop(ctx,"temple did not open after two attempts") end
        s.grid_seen=nil
        U.invalidate()
        return "running","entrance did not open, rechecking the console"
    end
    local busy, note = Hub.open_console(ctx)
    if busy then return "running", note end
    local t = U.temple(ctx.now)
    if type(t)~="table" then return "running","reading temple state" end
    -- A missing hand is not evidence that the hand is empty.
    if type(t.cards)~="table" or type(t.hand)~="table" then
        s.hand_unread_at=s.hand_unread_at or ctx.now
        if ctx.now-s.hand_unread_at>15000 then return stop(ctx,"could not read held cards and medallions") end
        return "running","waiting for room card and medallion data"
    end
    s.hand_unread_at=nil
    if t.can_close and ctx.act.every("vt_false_open",5000,ctx.now) then
        core.log("VaalTemple: close control reported but entrance sealed; staying in planner")
    end
    if s.actions == nil and not s.start_sent and not U.can_run_temple(ctx.now, 6) then
        s.done = true
        return "running", "not enough crystals for a temple"
    end
    if s.actions == nil then
        local actions, why = plan_next(ctx, mc, planned, t)
        if actions == nil then return stop(ctx, why) end
        s.actions, s.index = actions, 1
        core.log(string.format("VaalTemple: planner selected %d actions (room cards %d, medallions %d, crystals %s)", #actions,#(t.cards or {}),#(t.hand or {}),tostring(t.crystals)))
    end
    local a = s.actions[s.index]
    if a then
        local st, n = Hub.run_action(ctx, a)
        if st == "done" then
            s.index += 1
            s.fails = 0
            if s.index > #s.actions then s.actions = nil end
            U.invalidate()
        elseif st == "fail" then
            s.fails += 1
            s.actions = nil
            if s.fails >= MAX_ACTION_FAILS then return stop(ctx, tostring(n) .. " (" .. s.fails .. " tries)") end
        elseif st == "error" then
            return stop(ctx, tostring(n) .. ". Please report this with your current temple.")
        end
        return "running", n
    end
    s.actions = nil
    if t.can_open~=true then
        s.no_open_at=s.no_open_at or ctx.now
        if ctx.now-s.no_open_at>15000 then return stop(ctx,"temple start control unavailable") end
        return "running","waiting for available start control"
    end
    s.no_open_at=nil
    if not ctx.act.every("vt_start_temple",1200,ctx.now) then return "running","waiting to start temple" end
    s.start_tries=(s.start_tries or 0)+1
    local r, why = core.incursion.run_temple()
    if not r then
        if s.start_tries>=2 then return stop(ctx,"temple start refused: "..tostring(why)) end
        return "running", "starting the temple (" .. tostring(why) .. ")"
    end
    core.log("VaalTemple: planner has no remaining valid actions, starting the temple")
    s.start_sent = ctx.now
    U.invalidate()
    return "running", "starting the temple"
end

function Hub.finish(ctx, mc)
    local s = Hub.st
    if U.is_temple(ctx) then
        local portal = ctx.act.own_portal(ctx.me, 60)
        if portal then
            ctx.act.interact(ctx, portal, "vt_exit_portal", { retry_ms = 1500, force = true })
            return "running", "leaving the temple"
        end
        ctx.act.open_portal(ctx.now, ctx.cfg.movement and ctx.cfg.movement.portal_key)
        return "running", "opening a portal"
    end
    local busy, note = Hub.open_console(ctx)
    if busy then return "running", note end
    local t = U.temple(ctx.now)
    if t.can_close then
        if s.close_sent and ctx.now - s.close_sent < ACTION_TIMEOUT_MS then return "running", "closing the temple" end
        local r, why = core.incursion.close_temple()
        if r then
            core.log("VaalTemple: closing the temple")
            s.close_sent = ctx.now
            U.invalidate()
        end
        return "running", "closing the temple" .. (r and "" or (" (" .. tostring(why) .. ")"))
    end
    s.close_sent = nil
    if not s.stash_done then
        local stash = ctx.bot.by_id and ctx.bot.by_id.stash
        if stash and ctx.enabled(stash) and stash.need and stash.run then
            local okN, need = pcall(stash.need, ctx)
            if okN and need then
                U.close_window(ctx)
                local okR, st, n = pcall(stash.run, ctx)
                if okR and st ~= "done" and st ~= "fail" then return "running", "stashing in the hub" .. (n and (": " .. n) or "") end
            end
        end
        s.stash_done = true
    end
    s.finishing = false
    s.stash_done = false
    if U.can_run_temple(ctx.now, 6) then
        core.log("VaalTemple: more crystals left, starting another temple")
        return "running", "starting another temple"
    end
    core.log("VaalTemple: temple closed")
    s.done = true
    return "done", "temple closed"
end

function Hub.go_hideout(ctx)
    U.close_window(ctx)
    if ctx.act.every("vt_hideout", 3000, ctx.now) then
        local ok, why = core.chat.command("hideout", nil, { direct = true })
        if not ok then ctx.log_once("vt_hideout", "VaalTemple: /hideout refused: " .. tostring(why)) end
    end
    return "running", "going to the hideout"
end

local function hub_location()
    local ok, loc = pcall(core.endgame.get_starting_locations, HUB_PASSIVE)
    if ok and type(loc) == "table" then return loc end
    return nil
end

function Hub.hub_node()
    local loc = hub_location()
    if not loc then return nil, nil end
    local ok, nodes = pcall(core.endgame.get_nodes, { near = { x = loc.x, y = loc.y }, radius = 1 })
    for _, n in ipairs(ok and type(nodes) == "table" and nodes or {}) do
        if n.x == loc.x and n.y == loc.y then return n, loc end
    end
    return nil, loc
end

local function portals(ctx)
    local dev = core.endgame.get_map_device()
    local dev_id = dev and dev:get_id()
    local out = {}
    for _, e in ipairs(core.object_manager.get_entities({ kind = "portal", max_distance = 120 }) or {}) do
        if e:get_id() ~= dev_id then out[#out + 1] = e end
    end
    return out
end

function Hub.travel(ctx)
    local tr = Hub.st.travel
    if not ctx.area:is_hideout() or U.flag("ThisIsMyHideout") == false then
        if ctx.act.every("vt_to_hideout", 3000, ctx.now) then core.chat.command("hideout", nil, { direct = true }) end
        return "running", "going to the hideout first"
    end
    if tr.activated_at then
        if not tr.old then tr.old = {} end
        for _, p in ipairs(portals(ctx)) do
            if not tr.old[p:get_id()] then
                ctx.act.interact(ctx, p, "vt_hub_portal", { retry_ms = 1500, force = true })
                return "running", "entering the Incursion hub portal"
            end
        end
        if ctx.now - tr.activated_at > TRAVEL_TIMEOUT_MS then
            Hub.st.travel = {}
            return "running", "the hub did not open, retrying"
        end
        if core.endgame.is_open() == true then ctx.act.close_panels(ctx.now) end
        return "running", "waiting for the Incursion hub"
    end
    if core.endgame.is_open() ~= true then
        local dev = core.endgame.get_map_device()
        if not dev then return "fail", "no map device in this area" end
        ctx.act.interact(ctx, dev, "vt_map_device", { retry_ms = 1500 })
        return "running", "opening the map device"
    end
    local node, loc = Hub.hub_node()
    if not loc then return "fail", "the Incursion hub location is not known" end
    if not node then
        if ctx.act.every("vt_load_tiles", 1000, ctx.now) then pcall(core.endgame.load_tiles, { x = loc.x, y = loc.y }) end
        return "running", string.format("loading the Atlas for the Incursion hub at (%d, %d)", loc.x, loc.y)
    end
    if not (node.state and node.state.traversable) then
        core.log("VaalTemple: the Incursion hub is not traversable, skipping the temple run")
        Hub.st.blocked = true
        return "done", "the Incursion hub is not traversable"
    end
    if not ctx.act.every("vt_activate", 1000, ctx.now) then return "running", "travelling to the Incursion hub" end
    tr.old = {}
    for _, p in ipairs(portals(ctx)) do tr.old[p:get_id()] = true end
    local r, why = core.endgame.activate_node(node.id)
    if r then
        tr.activated_at = ctx.now
        core.log("VaalTemple: activating the Incursion hub node")
        return "running", "activating the Incursion hub"
    end
    if why == "waypoint_area" then
        local area = node.area or "IncursionHubEndgame"
        local okW, wwhy = core.waypoints.travel(area)
        if okW then
            tr.activated_at = ctx.now
            return "running", "travelling to the Incursion hub"
        end
        tr.note = "waypoint travel refused: " .. tostring(wwhy)
        return "running", tr.note
    end
    if why == "no_device_node" or why == "not_device_node" then
        local sx, sy = nil, nil
        for _, pt in ipairs(core.endgame.get_node_points() or {}) do
            if pt.x == node.x and pt.y == node.y then sx, sy = pt.sx, pt.sy end
        end
        local sw, sh = core.render.screen_size()
        if sx and sx > 40 and sy > 40 and sx < (sw or 9999) - 40 and sy < (sh or 9999) - 140 and tr.centered then
            local ok, cwhy = core.input.click("left", sx, sy)
            if not ok then return "running", "selecting the hub pin (" .. tostring(cwhy) .. ")" end
        else
            core.endgame.center_camera(node.id)
            tr.centered = true
        end
        return "running", "selecting the Incursion hub on the Atlas"
    end
    return "running", "activating the Incursion hub (" .. tostring(why) .. ")"
end

return Hub
