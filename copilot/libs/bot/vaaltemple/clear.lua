local Set = require("bot.vaaltemple.set")
local Data = require("bot.vaaltemple.data")
local Grid = require("bot.vaaltemple.grid")
local U = require("bot.vaaltemple.util")
local Hub = require("bot.vaaltemple.hub")

local Clear = {}

local STUCK_TIMEOUT = 20000
local WAIT_MEDALLION_MS = 5000
local SCAN_MS = 300
local REACH_MS = 3000

local ATZIRI_CONNECTION = { x = 9, y = 4 }
local ATZIRI_ARENA = { x = 10, y = 4 }
local ATZIRI_ROOM = { x = 8, y = 4 }

local ARCHITECT_PRESENTS = { "Metadata/Chests/LeagueIncursion/ArchitectPresent1", "Metadata/Chests/LeagueIncursion/ArchitectPresent2" }
local ARCHITECT_CONSOLE = "Metadata/NPC/League/Incursion/ArchitectConsole"
local ROOM_BLOCKER = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/RoomArenaBlocker"
local SOUL_CORE_INFUSER = "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchModifySoulCoreAlchemyLab"
local SAC_BENCH = "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchMutateUnique"
local BENCHES = {
    SAC_BENCH,
    "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchCorruptTablet",
    "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchDoubleCorruptGem",
    "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchExtractAllSocketables",
    "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchGemQualityLow",
    "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchGemQualityMid",
    "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchModifySoulCore",
    "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchWeaponOrArmourQualityHigh",
    "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchWeaponOrArmourQualityHighMultiple",
    "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchWeaponOrArmourQualityLow",
    "Metadata/MiscellaneousObjects/LeagueIncursionNew/IncursionBenchWeaponOrArmourQualityMid",
    "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/CorruptionDevice",
}
local VAULT_LEVERS = {
    { "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/Vault_Lever_Left", "Pulling left vault lever" },
    { "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/Vault_Lever_Right", "Pulling right vault lever" },
}
local VAULT_CHESTS = "Metadata/Chests/LeagueIncursion/Vault/"
local BUGGED_MOBS = { ["Metadata/Monsters/VaalHumanoids/VaalHumanoidStalker/VaalHumanoid06.ao"] = true }
local IGNORED_MOBS = {
    ["Metadata/Monsters/LeagueIncursionNew/Garrison/ShakariPinata.ao"] = true,
    ["Metadata/Monsters/Clone/StrLightningClone.ao"] = true, ["Metadata/Monsters/Clone/StrBLightningClone.ao"] = true,
    ["Metadata/Monsters/Clone/DexLightningClone.ao"] = true, ["Metadata/Monsters/Clone/DexBLightningClone.ao"] = true,
    ["Metadata/Monsters/Clone/IntLightningClone.ao"] = true, ["Metadata/Monsters/Clone/IntBLightningClone.ao"] = true,
    ["Metadata/Monsters/Clone/StrDexLightningClone.ao"] = true, ["Metadata/Monsters/Clone/StrDexBLightningClone.ao"] = true,
    ["Metadata/Monsters/Clone/StrIntLightningClone.ao"] = true, ["Metadata/Monsters/Clone/StrIntBLightningClone.ao"] = true,
    ["Metadata/Monsters/Clone/DexIntLightningClone.ao"] = true, ["Metadata/Monsters/Clone/DexIntBLightningClone.ao"] = true,
}
local MEDALLION_OBJECTS = {
    IncreaseMaxMedallions = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/Medallions/Medallion06",
    IncreaseMaxTokens = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/Medallions/Medallion05",
    AddTempleMod = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/Medallions/Medallion09",
    RerollHand = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/Medallions/Medallion08",
    ExtraRewardRoom = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/Medallions/Medallion07",
    BonusRoom = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/Medallions/Medallion04",
    LevelUpRoom = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/Medallions/Medallion03",
    RerollRewardRoom = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/Medallions/Medallion02",
    PreventDeletionOfRoom = "Metadata/Terrain/Gallows/Leagues/Incursion/Objects/Medallions/Medallion01",
}

local st = nil

function Clear.reset()
    st = {
        grid = nil, bugged = {}, ignored_benches = {}, benches = {}, logic = {}, checkpoint_rooms = Set(),
        checkpoint_at = -math.huge, scan_at = -math.huge, scan = nil, reach_at = -math.huge, reach = nil,
        last_pos = nil, last_move = nil, teleport = nil,
    }
end

Clear.reset()

local function same(a, b)
    return a and b and a.x == b.x and a.y == b.y
end

local function adjusted(pos)
    if not pos then return nil end
    if pos.x == -1 and pos.y == 4 then return { x = 0, y = 4 } end
    if same(pos, ATZIRI_CONNECTION) or same(pos, ATZIRI_ARENA) then return { x = ATZIRI_ROOM.x, y = ATZIRI_ROOM.y } end
    return pos
end

local function atziri_blocked(mc, raw)
    if not raw or mc.avoid_atziri == false then return false end
    return same(raw, ATZIRI_ARENA) or (mc.panic_atziri == true and same(raw, ATZIRI_CONNECTION))
end

local function current_room_raw(ctx)
    return U.room_pos(ctx.pos)
end

local function should_avoid_architect(mc, planned)
    if mc.unplanned then return true end
    if not planned then return true end
    local p = planned:find(function(t) return t.room.Id == "Architect" end)
    if p == nil then return true end
    local c = st.grid:find(function(t) return t.room.Id == "Architect" end)
    if c == nil then return true end
    return c.x == p.x and c.y == p.y
end

local function update_checkpoint_rooms(ctx, mc)
    if ctx.now - st.checkpoint_at < 1000 then return end
    st.checkpoint_at = ctx.now
    local rooms = Set()
    local idx = {}
    for _, cp in ipairs(core.checkpoints.get() or {}) do
        local raw = U.room_pos(cp)
        if raw and not atziri_blocked(mc, raw) then
            local pos = adjusted(raw)
            if Data.ValidCoords(pos.x, pos.y) then
                local i = Data.TileIndex(pos.x, pos.y)
                rooms:add(i)
                idx[i] = idx[i] or cp
            end
        end
    end
    st.checkpoint_rooms = rooms
    st.checkpoint_by_room = idx
end

local function load_grid(ctx)
    if st.grid then return false end
    local t = U.temple(ctx.now)
    local ok, faults = Grid.IsLoaded(t)
    if not ok then
        U.open_window(ctx)
        return true, "waiting for the temple grid to load: " .. table.concat(faults, ", ")
    end
    st.grid = Grid.FromGameState(t)
    U.close_window(ctx)
    return false
end

local function travel_checkpoint(ctx, cp, key)
    if ctx.act.every(key, 1000, ctx.now) then
        local r, why = core.checkpoints.travel(cp.index or cp)
        if not r then ctx.log_once("vt_cp_travel", "VaalTemple: checkpoint travel refused: " .. tostring(why)) end
    end
end

local function return_to_checkpoint(ctx, mc, avoid, label)
    local best, bd = nil, math.huge
    for _, cp in ipairs(core.checkpoints.get() or {}) do
        local raw = U.room_pos(cp)
        local room = adjusted(raw)
        if raw and not atziri_blocked(mc, raw) and not (avoid and avoid[Data.TileIndex(room.x, room.y)]) then
            local d = U.dist(ctx.pos, cp)
            if d < bd then best, bd = cp, d end
        end
    end
    if not best then return "running", label .. " (no checkpoint to go to)" end
    travel_checkpoint(ctx, best, "vt_return_cp")
    return "running", label
end

local function in_bounds(e, b1, b2)
    return U.inside(U.pos(e), b1, b2)
end

local function add(list, o)
    list[#list + 1] = o
end

local function provide_mob_prerequisites(ctx, list, b1, b2)
    local requested = false
    for _, inf in ipairs(U.entities(SOUL_CORE_INFUSER)) do
        if U.targetable(inf) and in_bounds(inf, b1, b2) then
            requested = true
            add(list, { label = "Using Soul Core Infuser", kind = "bench", entity = inf, cell = U.pos(inf) })
        end
    end
    return requested
end

local function provide_room_mobs(ctx, list, b1, b2)
    local requested, bugged = false, false
    for _, mob in ipairs(core.object_manager.get_entities({ kind = "monster" }) or {}) do
        local p = U.pos(mob)
        if p and U.inside(p, b1, b2) and U.alive(mob) and U.hostile(mob) then
            local okA, ao = pcall(mob.get_animated_path, mob)
            ao = okA and ao or ""
            if BUGGED_MOBS[ao] and U.closest_ever(mob) < 10 and not U.targetable(mob) then
                bugged = true
            elseif IGNORED_MOBS[ao] and U.closest_ever(mob) < 10 then
            elseif not ctx.bot.is_ignored(mob:get_id()) then
                requested = true
                add(list, { label = "Killing room mobs", kind = "fight", entity = mob, cell = p })
            end
        end
    end
    if bugged and not requested then
        local t = U.temple(ctx.now)
        local cur = t and t.current
        if cur then
            local i = Data.TileIndex(cur.x, cur.y)
            if not st.bugged[i] then
                core.log(string.format("VaalTemple: marking bugged room (%d, %d)", cur.x, cur.y))
                st.bugged[i] = true
            end
        end
    end
end

local function provide_rares(ctx, list)
    for _, mob in ipairs(core.object_manager.get_entities({ kind = "monster" }) or {}) do
        if U.alive(mob) and U.hostile(mob) then
            local okR, rarity = pcall(mob.get_rarity, mob)
            if okR and (rarity == "rare" or rarity == "unique") and not ctx.bot.is_ignored(mob:get_id()) then
                local okA, ao = pcall(mob.get_animated_path, mob)
                if not (okA and IGNORED_MOBS[ao or ""] and U.closest_ever(mob) < 10) then
                    add(list, { label = rarity == "rare" and "Killing rare mobs" or "Killing unique mobs", kind = "fight", entity = mob, cell = U.pos(mob) })
                end
            end
        end
    end
end

local function provide_checkpoints(ctx, list)
    for _, cp in ipairs(core.object_manager.get_entities({ has_type = "checkpoint" }) or {}) do
        local p = U.pos(cp)
        if p then
            local state = U.state_value(cp, "checkpoint_state") or 0
            if state == 0 then
                local raw = U.room_pos(p)
                if not same(raw, ATZIRI_CONNECTION) or U.closest_ever(cp) > 10 then
                    add(list, { label = "Triggering checkpoint", kind = "goto", cell = p, near = 4, entity = cp })
                end
            elseif U.targetable(cp) then
                local pos = adjusted(U.room_pos(p))
                if pos and not st.checkpoint_rooms:contains(Data.TileIndex(pos.x, pos.y)) then
                    add(list, { label = "Activating checkpoint", kind = "checkpoint", entity = cp, cell = p })
                end
            end
        end
    end
end

local function provide_armoury(ctx, list, b1, b2)
    for _, chest in ipairs(core.object_manager.get_entities({ kind = "chest" }) or {}) do
        if U.targetable(chest) and in_bounds(chest, b1, b2) then
            add(list, { label = "Opening armoury chest", kind = "interact", entity = chest, cell = U.pos(chest) })
        end
    end
end

local function provide_vault(ctx, list)
    for _, lever in ipairs(VAULT_LEVERS) do
        for _, e in ipairs(U.entities(lever[1])) do
            if U.targetable(e) then add(list, { label = lever[2], kind = "interact", entity = e, cell = U.pos(e) }) end
        end
    end
    for _, chest in ipairs(U.entities(VAULT_CHESTS, "chest")) do
        if U.targetable(chest) then add(list, { label = "Opening vault chest", kind = "interact", entity = chest, cell = U.pos(chest) }) end
    end
end

local function presents()
    local out = {}
    for _, path in ipairs(ARCHITECT_PRESENTS) do
        for _, chest in ipairs(U.entities(path)) do
            if U.targetable(chest) then out[#out + 1] = chest end
        end
    end
    return out
end

local function provide_presents(ctx, list)
    for _, chest in ipairs(presents()) do
        add(list, { label = "Opening architect present", kind = "interact", entity = chest, cell = U.pos(chest) })
    end
end

local function architect_tile(t, p)
    local pos = adjusted(U.room_pos(p))
    if not pos or not Data.ValidCoords(pos.x, pos.y) then return false end
    return U.tile_room(t, pos.x, pos.y) == "Architect"
end

local function provide_architect_boss(ctx, list)
    if #presents() > 0 then return end
    for _, a in ipairs(U.entities(ARCHITECT_CONSOLE)) do
        if U.targetable(a) then return end
    end
    local t = U.temple(ctx.now)
    local requested = false
    for _, mob in ipairs(core.object_manager.get_entities({ kind = "monster" }) or {}) do
        local okR, rarity = pcall(mob.get_rarity, mob)
        local p = U.pos(mob)
        if p and U.alive(mob) and okR and rarity == "unique" and architect_tile(t, p) then
            requested = true
            if U.hostile(mob) then
                add(list, { label = "Fighting architect", kind = "fight", entity = mob, cell = p })
            else
                add(list, { label = "Triggering architect", kind = "goto", cell = p, near = 4 })
            end
        end
    end
    if requested then return end
    for _, npc in ipairs(core.object_manager.get_entities({ kind = "npc" }) or {}) do
        local okP, path = pcall(npc.get_path, npc)
        local p = U.pos(npc)
        if p and (not okP or path ~= ARCHITECT_CONSOLE) and U.targetable(npc) and architect_tile(t, p) then
            requested = true
            add(list, { label = "Triggering architect", kind = "goto", cell = p, near = 4 })
        end
    end
    if requested then return end
    for _, b in ipairs(U.entities(ROOM_BLOCKER)) do
        local okB, bl = pcall(b.get_blockage, b)
        local p = U.pos(b)
        if p and okB and type(bl) == "table" and bl.enabled == true and architect_tile(t, p) then
            add(list, { label = "Triggering architect", kind = "goto", cell = p, near = 10 })
        end
    end
end

local PRIORITY = {
    function(m) return m.medallion.Id == "IncreaseMaxTokens" or m.medallion.Id == "IncreaseMaxMedallions" end,
    function(m, current, mc)
        if m.medallion.Id ~= "PreventDeletionOfRoom" then return false end
        if mc.sixth_alternative == false then return true end
        local count = current:filter(function(x) return x.medallion.Id == "PreventDeletionOfRoom" end):size()
        if current:contains(m) then count -= 1 end
        return count <= 5
    end,
    function(m, _, mc) return mc.sixth_reroll ~= false and m.medallion.Id == "RerollHand" end,
    function(m, _, mc) return mc.sixth_bonus ~= false and m.medallion.Id == "BonusRoom" end,
    function(m, _, mc) return mc.sixth_levelup ~= false and m.medallion.Id == "LevelUpRoom" end,
    function(m) return m.medallion.Id == "PreventDeletionOfRoom" end,
    function(m) return m.medallion.Id == "RerollHand" end,
    function(m) return m.medallion.Id == "BonusRoom" end,
    function(m) return m.medallion.Id == "LevelUpRoom" end,
    function(m) return m.medallion.Id == "AddTempleMod" end,
    function(m) return m.medallion.Id == "ExtraRewardRoom" or m.medallion.Id == "RerollRewardRoom" end,
}

local function priority_of(m, current, mc)
    for i, f in ipairs(PRIORITY) do
        if f(m, current, mc) then return i end
    end
    return math.huge
end

local function better(a, b, current, mc)
    return priority_of(a, current, mc) < priority_of(b, current, mc)
end

local function provide_medallions(ctx, mc, list)
    local t = U.temple(ctx.now)
    local current = Data.ReadGameState_Medallions(t)
    local worst
    for m in current:iter() do
        if worst == nil or better(worst, m, current, mc) then worst = m end
    end
    local maxed = U.flag("HaveMaxMedallions")
    for id, path in pairs(MEDALLION_OBJECTS) do
        for _, e in ipairs(U.entities(path)) do
            if U.targetable(e) then
                if maxed then
                    if worst ~= nil then
                        local m = { medallion = Data.medallion(id), room = Data.Rooms.Nothing }
                        if better(m, worst, current, mc) then
                            add(list, { label = "Deleting medallion for new one", kind = "delete_medallion", medallion = worst, cell = U.pos(e), entity = e })
                        end
                    end
                else
                    add(list, { label = "Taking medallion", kind = "take_medallion", entity = e, cell = U.pos(e) })
                end
            end
        end
    end
end

local function provide_benches(ctx, mc, list)
    local function bench_ok(b)
        return U.targetable(b) and not st.ignored_benches[b:get_id()]
    end
    if mc.ignore_benches then
        if mc.keep_sac_bench ~= false then
            for _, b in ipairs(U.entities(SAC_BENCH)) do
                if bench_ok(b) then add(list, { label = "Taking Sacrificial Chamber crafting bench currency", kind = "bench", entity = b, cell = U.pos(b) }) end
            end
        end
        return
    end
    for _, path in ipairs(BENCHES) do
        for _, b in ipairs(U.entities(path)) do
            if bench_ok(b) then add(list, { label = "Taking crafting bench currency", kind = "bench", entity = b, cell = U.pos(b) }) end
        end
    end
end

local function reachable_rooms(ctx)
    if st.reach and ctx.now - st.reach_at < REACH_MS then return st.reach end
    st.reach_at = ctx.now
    local layout = core.incursion.get_layout()
    local out = Set()
    for i = 0, Data.GRID_WIDTH * Data.GRID_HEIGHT - 1 do
        local tile = st.grid.tiles[i]
        local within = true
        if type(layout) == "table" and layout.tile_min and layout.tile_max then
            within = tile.x >= layout.tile_min.x and tile.x <= layout.tile_max.x and tile.y >= layout.tile_min.y and tile.y <= layout.tile_max.y
        end
        if within then
            local b1, b2 = U.room_bounds(tile.x, tile.y)
            if b1 then
                local c = { x = math.floor((b1.x + b2.x) / 2), y = math.floor((b1.y + b2.y) / 2) }
                local w = core.nav.find_walkable_cell(c.x, c.y, 115, { reachable = true })
                if w and core.nav.is_reachable({ x = w.x, y = w.y }, 0) == true then out:add(tile) end
            end
        end
    end
    st.reach = out
    return out
end

local function collect(ctx, mc, planned)
    local t = U.temple(ctx.now)
    local raw = current_room_raw(ctx)
    local cur = adjusted(raw) or { x = -100, y = -100 }
    local b1, b2 = U.room_bounds(cur.x, cur.y)
    local list = {}
    local requestMobs = not provide_mob_prerequisites(ctx, list, b1, b2)
    local ct = t and t.current and U.tile_at(t, t.current.x, t.current.y)
    local ct_room = ct and (ct.room and Data.Rooms[ct.room])
    if ct and ct.uncompleted == true and not (ct_room and ct_room.IsPath) then
        if requestMobs then provide_room_mobs(ctx, list, b1, b2) end
        provide_armoury(ctx, list, b1, b2)
    else
        provide_checkpoints(ctx, list)
    end
    if requestMobs then provide_rares(ctx, list) end
    provide_vault(ctx, list)
    provide_presents(ctx, list)
    if mc.architect_moving and not should_avoid_architect(mc, planned) then provide_architect_boss(ctx, list) end
    provide_medallions(ctx, mc, list)
    provide_benches(ctx, mc, list)
    local reach = reachable_rooms(ctx)
    local here, rooms = {}, Set()
    for _, o in ipairs(list) do
        if o.cell then
            local r = U.room_pos(o.cell)
            if not atziri_blocked(mc, r) then
                local room = adjusted(r)
                if same(room, cur) then
                    here[#here + 1] = o
                elseif room and Data.ValidCoords(room.x, room.y) then
                    local tile = st.grid:get(room.x, room.y)
                    if not reach:contains(tile) or core.nav.is_reachable({ x = math.floor(o.cell.x), y = math.floor(o.cell.y) }, 0) == true then
                        rooms:add(tile)
                    end
                end
            end
        end
    end
    return here, rooms
end

local function bench_logic(ctx, o)
    local e = o.entity
    local id = e:get_id()
    local s = st.benches[id] or {}
    st.benches[id] = s
    local b = core.incursion.get_bench()
    if type(b) == "table" and b.open then
        if b.can_take then
            if ctx.act.every("vt_bench_take", 1000, ctx.now) then
                local r = core.incursion.take_bench()
                if r then s.taken = true end
            end
            return "running", "taking crafting bench currency"
        end
        ctx.act.close_panels(ctx.now)
        if not s.taken then
            core.log("VaalTemple: cannot take currency from the crafting bench, ignoring it")
            st.ignored_benches[id] = true
            return "done"
        end
    end
    if s.taken then
        if U.state_value(e, "single_use_consumed") == 1 then return "done" end
        local p = U.pos(e)
        if p then ctx.move.to(ctx, p, "vt_bench_wait:" .. id, { near = 6 }) end
        return "running", "waiting for the crafting bench to be used"
    end
    if not U.targetable(e) then return "done" end
    ctx.act.interact(ctx, e, "vt_bench:" .. id, { retry_ms = 1500 })
    return "running", "using crafting bench for currency"
end

local function take_medallion_logic(ctx, o)
    local e = o.entity
    local id = e:get_id()
    local s = st.logic["take:" .. id]
    if not s then
        s = { count = U.hand_count(U.temple(ctx.now)) }
        st.logic["take:" .. id] = s
    end
    local fresh = core.object_manager.get_entity(id)
    if not fresh then return "done" end
    if not U.targetable(fresh) then
        s.wait = s.wait or ctx.now
        if U.hand_count(U.temple(ctx.now)) ~= s.count or ctx.now - s.wait > WAIT_MEDALLION_MS then
            st.logic["take:" .. id] = nil
            return "done"
        end
        return "running", "waiting for medallion update"
    end
    local p = U.pos(fresh)
    if p and core.nav.is_reachable({ x = math.floor(p.x), y = math.floor(p.y) }, 10) == false then return "done" end
    ctx.act.interact(ctx, fresh, "vt_medallion:" .. id, { retry_ms = 1500 })
    return "running", "taking medallion"
end

local function delete_medallion_logic(ctx, o)
    local key = "delete:" .. tostring(o.medallion.hand_id)
    local s = st.logic[key]
    local t = U.temple(ctx.now)
    if not s then
        s = { count = U.hand_count(t) }
        st.logic[key] = s
    end
    if not U.window_open() then
        U.open_window(ctx)
        return "running", "opening the temple window"
    end
    if s.sent then
        if U.hand_count(t) ~= s.count or ctx.now - s.sent > WAIT_MEDALLION_MS then
            st.logic[key] = nil
            U.close_window(ctx)
            return "done"
        end
        return "running", "waiting for medallion update"
    end
    local h = U.find_hand(t, o.medallion.medallion.Id, o.medallion.room and o.medallion.room.Id or "Nothing")
        or U.find_hand(t, o.medallion.medallion.Id)
    if not h then
        st.logic[key] = nil
        return "done"
    end
    local r, why = core.incursion.delete_medallion(h.id)
    if not r then return "running", "deleting medallion (" .. tostring(why) .. ")" end
    s.sent = ctx.now
    U.invalidate()
    return "running", "deleting medallion " .. tostring(h.medallion)
end

local function checkpoint_logic(ctx, o)
    if core.checkpoints.is_panel_open() == true then
        ctx.act.close_panels(ctx.now)
        return "done"
    end
    local p = U.pos(o.entity)
    if p and core.nav.is_reachable({ x = math.floor(p.x), y = math.floor(p.y) }, 0) == false then return "done" end
    ctx.act.interact(ctx, o.entity, "vt_cp:" .. tostring(o.entity:get_id()), { retry_ms = 1500 })
    return "running", "activating checkpoint"
end

local function run_objective(ctx, o)
    if o.kind == "fight" then
        local p = U.pos(o.entity)
        if not p or not U.alive(o.entity) then return "running", o.label end
        local res, why = ctx.move.to(ctx, p, "vt_fight:" .. tostring(o.entity:get_id()), { near = math.max(4, ctx.pilot.reach() * 0.6) })
        if res == "fail" then ctx.bot.ignore(o.entity:get_id()) end
        return "running", o.label
    end
    if o.kind == "goto" then
        ctx.move.to(ctx, o.cell, "vt_goto:" .. math.floor(o.cell.x) .. "," .. math.floor(o.cell.y), { near = o.near or 4 })
        return "running", o.label
    end
    if o.kind == "interact" then
        ctx.act.interact(ctx, o.entity, "vt_interact:" .. tostring(o.entity:get_id()), { retry_ms = 1200 })
        return "running", o.label
    end
    if o.kind == "bench" then return bench_logic(ctx, o) end
    if o.kind == "take_medallion" then return take_medallion_logic(ctx, o) end
    if o.kind == "delete_medallion" then return delete_medallion_logic(ctx, o) end
    if o.kind == "checkpoint" then return checkpoint_logic(ctx, o) end
    return "running", o.label
end

local function connected_list(tile)
    local out = {}
    for _, _, c in st.grid:connected(tile) do out[#out + 1] = c end
    return out
end

local function find_room_path(start, finish, avoid_architect)
    local prev = {}
    local queue, head = { start }, 1
    local seen = { [start] = true }
    while true do
        local tile = queue[head]
        if tile == nil then break end
        head += 1
        if tile.x == finish.x and tile.y == finish.y then
            local path, cur, guard = {}, tile, 0
            while cur.x ~= start.x or cur.y ~= start.y do
                guard += 1
                if guard > 200 then return nil end
                table.insert(path, 1, cur)
                cur = prev[cur]
            end
            return path
        end
        if tile.room.Id == "Architect" and avoid_architect then
        elseif st.bugged[Data.TileIndex(tile.x, tile.y)] then
        else
            for _, c in ipairs(connected_list(tile)) do
                if not seen[c] then
                    seen[c] = true
                    prev[c] = tile
                    queue[#queue + 1] = c
                end
            end
            if st.checkpoint_rooms:contains(Data.TileIndex(tile.x, tile.y)) then
                for index in st.checkpoint_rooms:iter() do
                    local x, y = Data.TileCoords(index)
                    local t = st.grid:get(x, y)
                    if t ~= tile and not seen[t] then
                        seen[t] = true
                        prev[t] = tile
                        queue[#queue + 1] = t
                    end
                end
            end
        end
    end
    return nil
end

local function distance_map(start)
    local map = { [start] = 0 }
    st.grid:flood(start, nil, function(tile)
        if st.bugged[Data.TileIndex(tile.x, tile.y)] then return false end
        for _, c in ipairs(connected_list(tile)) do
            if map[c] == nil then map[c] = map[tile] + 1 end
        end
        return true
    end)
    return map
end

local function islands_of(desired)
    local islands, visited = {}, Set()
    for tile in desired:iter() do
        if not visited:contains(tile) then
            local island = st.grid:flood(tile, nil, function(t) return desired:contains(t) end)
            islands[#islands + 1] = island
            visited = visited + island
        end
    end
    return islands
end

local function teleport_to_tile(ctx, tile)
    local cp = st.checkpoint_by_room and st.checkpoint_by_room[Data.TileIndex(tile.x, tile.y)]
    if not cp then return "running", "no checkpoint in the next room" end
    st.teleporting = { x = tile.x, y = tile.y }
    if core.checkpoints.is_panel_open() == true then
        travel_checkpoint(ctx, cp, "vt_teleport")
        return "running", "teleporting to checkpoint"
    end
    local closest = nil
    local cd = math.huge
    for _, e in ipairs(core.object_manager.get_entities({ has_type = "checkpoint" }) or {}) do
        local p = U.pos(e)
        local d = p and U.dist(ctx.pos, p) or math.huge
        if d < cd then closest, cd = e, d end
    end
    if not closest then return "running", "could not find a checkpoint to teleport from" end
    ctx.act.interact(ctx, closest, "vt_cp_teleport:" .. tostring(closest:get_id()), { retry_ms = 1500 })
    return "running", "using checkpoint to teleport"
end

local function go_to_next_room(ctx, mc, planned, objective_rooms)
    local t = U.temple(ctx.now)
    local cur_pos = adjusted(current_room_raw(ctx))
    if not cur_pos or not Data.ValidCoords(cur_pos.x, cur_pos.y) then return false end
    local current = st.grid:get(cur_pos.x, cur_pos.y)
    local uncompleted = Set()
    for _, tile in ipairs(t and t.tiles or {}) do
        if tile.uncompleted == true and Data.ValidCoords(tile.x, tile.y) then uncompleted:add(st.grid:get(tile.x, tile.y)) end
    end
    local architect = st.grid:find(function(x) return x.room.Id == "Architect" end)
    local blocked = st.grid:all():filter(function(x) return st.bugged[Data.TileIndex(x.x, x.y)] == true end)
    local avoid_arch = should_avoid_architect(mc, planned)
    if architect and (avoid_arch or not uncompleted:without(architect):empty()) then blocked:add(architect) end
    local desired = uncompleted + objective_rooms - blocked
    local islands = islands_of(desired)
    local dmap = distance_map(current)
    local reachable = st.grid:flood(current, blocked, function() return true end)
    local function closer(a, b)
        if b == nil then return true end
        local da, db = dmap[a] or math.huge, dmap[b] or math.huge
        if da ~= db then return da < db end
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end
    local bestIsland, bestEdge
    for _, island in ipairs(islands) do
        local edge
        for tile in island:iter() do
            if reachable:contains(tile) and dmap[tile] ~= nil and (edge == nil or not closer(tile, edge)) then edge = tile end
        end
        if edge ~= nil and closer(edge, bestEdge) then bestIsland, bestEdge = island, edge end
    end
    local result
    if bestIsland ~= nil then
        local closest
        for tile in bestIsland:iter() do
            if closer(tile, closest) then closest = tile end
        end
        result = closest
    end
    if result == nil then
        if not desired:empty() then return true, "desired rooms left, but no way to them" end
        return false
    end
    local nextRoom = result
    if result ~= current then
        local path = find_room_path(current, result, avoid_arch)
        if path == nil then return true, "failed to find a path to the next room" end
        nextRoom = path[1] or result
        local flag = Data.GetDirection(current, nextRoom)
        if flag == nil or bit32.band(current.flags, flag) == 0 then
            local _, n = teleport_to_tile(ctx, nextRoom)
            return true, "teleporting to the next room: " .. tostring(n)
        end
    end
    st.teleporting = nil
    local cb1 = U.room_bounds(current.x, current.y)
    local nb1, nb2 = U.room_bounds(nextRoom.x, nextRoom.y)
    if not cb1 or not nb1 then return true, "reading the room layout" end
    local connection = { x = math.floor((cb1.x + nb2.x) / 2 + 0.5), y = math.floor((cb1.y + nb2.y) / 2 + 0.5) }
    local label = string.format("moving to %s (%d, %d)", result.room.Id, result.x, result.y)
    if U.dist(connection, ctx.pos) > 10 then
        if core.nav.is_reachable(connection, 0) ~= true then
            local w = core.nav.find_walkable_cell(connection.x, connection.y, 23, { reachable = true })
            if w then connection = { x = w.x, y = w.y } end
        end
        ctx.move.to(ctx, connection, "vt_conn:" .. connection.x .. "," .. connection.y, { near = 6 })
        return true, label .. " via the room connection"
    end
    local loc = { x = math.floor((nb1.x + nb2.x) / 2 + 0.5), y = math.floor((nb1.y + nb2.y) / 2 + 0.5) }
    if core.nav.is_reachable(loc, 0) ~= true then
        local w = core.nav.find_walkable_cell(loc.x, loc.y, 115, { reachable = true })
        if w then loc = { x = w.x, y = w.y } end
    end
    ctx.move.to(ctx, loc, "vt_room:" .. nextRoom.x .. "," .. nextRoom.y, { near = 6 })
    return true, label
end

function Clear.plan_completion(grid, planned)
    if not planned then return 0, 0 end
    local wanted = planned:all():filter(function(t) return t.room.Id ~= "Nothing" end)
    local placed = grid:flood(grid:entrance(), nil, function(tile)
        local p = planned:get(tile.x, tile.y)
        return Data.base_of(p.room.Id):contains(tile.room.Id)
    end)
    return placed:size(), wanted:size()
end

local function building_mode_done(ctx, mc, planned)
    if not mc.building_mode or not st.grid or not planned then return false end
    local placed, wanted = Clear.plan_completion(st.grid, planned)
    if placed >= (mc.building_completion or 60) or wanted <= placed then return false end
    local locks, alternatives = 0, 0
    for _, h in ipairs((U.temple(ctx.now) or {}).hand or {}) do
        local id = h.medallion
        if id == "PreventDeletionOfRoom" then
            locks += 1
        elseif mc.sixth_reroll ~= false and id == "RerollHand" then
            alternatives += 1
        elseif mc.sixth_bonus ~= false and id == "BonusRoom" then
            alternatives += 1
        elseif mc.sixth_levelup ~= false and id == "LevelUpRoom" then
            alternatives += 1
        end
    end
    if locks >= 6 then return true end
    if mc.sixth_alternative ~= false and locks >= 5 and alternatives >= 1 then return true end
    return false
end

local function in_bugged_room(ctx)
    local t = U.temple(ctx.now)
    local raw = current_room_raw(ctx)
    if not raw or not Data.ValidCoords(raw.x, raw.y) then return false end
    local i = Data.TileIndex(raw.x, raw.y)
    if not st.bugged[i] then return false end
    local tile = U.tile_at(t, raw.x, raw.y)
    local room = tile and tile.room and Data.Rooms[tile.room]
    if not (tile and tile.uncompleted == true) or (room and room.IsPath) then
        core.log(string.format("VaalTemple: clearing completed bugged room (%d, %d)", raw.x, raw.y))
        st.bugged[i] = nil
        return false
    end
    return true
end

function Clear.status(planned)
    if not st.grid then return nil end
    local placed, wanted = Clear.plan_completion(st.grid, planned)
    return placed, wanted
end

function Clear.tick(ctx, mc, planned)
    if st.teleporting then
        local here = adjusted(current_room_raw(ctx))
        if same(here, st.teleporting) then st.teleporting = nil end
    end
    if core.checkpoints.is_panel_open() == true and not st.teleporting then ctx.act.close_panels(ctx.now) end
    local busy, note = load_grid(ctx)
    if busy then return "running", note end
    U.geometry(U.area_id(ctx))
    update_checkpoint_rooms(ctx, mc)
    if Hub.use_instant_medallions(ctx, mc) then return "running", "using capacity medallions" end
    if should_avoid_architect(mc, planned) and #presents() == 0 then
        local t = U.temple(ctx.now)
        local cur = t and t.current and U.tile_room(t, t.current.x, t.current.y)
        if cur == "Architect" then
            local avoid = {}
            if t.current then avoid[Data.TileIndex(t.current.x, t.current.y)] = true end
            return return_to_checkpoint(ctx, mc, avoid, "returning to a checkpoint to avoid the Architect room")
        end
    end
    local raw = current_room_raw(ctx)
    if atziri_blocked(mc, raw) then
        return return_to_checkpoint(ctx, mc, { [Data.TileIndex(ATZIRI_ROOM.x, ATZIRI_ROOM.y)] = true }, "avoiding Atziri, returning to a checkpoint")
    end
    if not st.last_pos or U.dist(st.last_pos, ctx.pos) > 1 or ctx.pilot.casting() then
        st.last_pos = { x = ctx.pos.x, y = ctx.pos.y }
        st.last_move = ctx.now
    end
    if mc.unstuck_respawn and st.last_move and ctx.now - st.last_move > STUCK_TIMEOUT then
        st.last_move = ctx.now
        return return_to_checkpoint(ctx, mc, nil, "stuck for too long, returning to a checkpoint")
    end
    if ctx.now - st.scan_at >= SCAN_MS or not st.scan then
        st.scan_at = ctx.now
        local here, rooms = collect(ctx, mc, planned)
        st.scan = { here = here, rooms = rooms }
    end
    local best, bd = nil, math.huge
    for _, o in ipairs(st.scan.here) do
        local d = o.cell and U.dist(ctx.pos, o.cell) or math.huge
        if d < bd then best, bd = o, d end
    end
    if best then
        local res, n = run_objective(ctx, best)
        if res == "done" then st.scan = nil end
        return "running", n or best.label
    end
    if in_bugged_room(ctx) then
        local avoid = {}
        if raw then avoid[Data.TileIndex(raw.x, raw.y)] = true end
        return return_to_checkpoint(ctx, mc, avoid, "in a bugged room, returning to a checkpoint")
    end
    if building_mode_done(ctx, mc, planned) then
        core.log("VaalTemple: building mode done, finishing")
        return "finish", "building mode done"
    end
    local going, gn = go_to_next_room(ctx, mc, planned, st.scan.rooms)
    if going then return "running", gn end
    return "finish", "temple cleared"
end

return Clear
