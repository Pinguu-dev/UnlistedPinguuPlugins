local Move = require("bot.move")

local M = {
    id = "specials",
    name = "Map Mechanics",
    icon = "key-round",
    scope = "map",
    text = "Pulls boss levers, chain anchors, ballista buttons and tower switches, walks onto boss triggers and revisits boss arenas whose force field changed.",
    defaults = { enabled = true },
    priorities = { { key = "specials", label = "Map Mechanics", default = 1.5 } },
}

local SCAN_MS = 500
local RANGE = 150
local SEND_LIMIT = 6

local INTERACT = {
    { path = "MudBurrower/Objects/MapTriggerObject" },
    { path = "Act2/2_2/Objects/BossChainAnchor_" },
    { path = "Maps/Augury/Objects/DoorLever" },
    { path = "3_9/Objects/FlowingMetal_StartButton", state = "lever_pull" },
    { path = "VaalForgeMasterSluceLever", state = "lever_pulled" },
    { path = "Endgame/TowerCompletion", state = "active", done_value = 1 },
    { path = "Crypt/Objects/CryptSecretDoorSwitch" },
    { path = "PrisonBossDoorLever" },
    { path = "Objects/PrisonLever" },
    { path = "Castaway/PirateMarker" },
    { path = "UniqueLake/MirrorKalandra" },
    { path = "MiscellaneousObjects/AtlasPointDoodad" },
    { path = "UniqueReactor_02/Objects/BossPlatformLever" },
    { path = "DoryaniEndgameSarcophagus" },
    { path = "Arenas/Holodeck/HolodeckTransitionReturn" },
    { path = "UniqueReactor_02/Objects/SummonDoryani" },
    { path = "UniqueReactor_01/Objects/Lifts/LiftLower_Transition" },
    { path = "Endgame/AnomalyObject", after_complete = true },
}

local WALK = {
    { path = "Maps/PrecursorTower/Objects/EntranceDoor", blockage_closed = true },
    { path = "UniqueReactor_01/Objects/EntranceDoor", blockage_closed = true },
    { path = "Islands/Precursor/StairButton", tstate = 1 },
    { path = "ArenaRisingPlatform_", min_closest = 30 },
    { path = "VaalSunWorshipper/SunWorshipper", state = "first_aggro", state_value = 0 },
    { path = "Act1/1_15/Objects/StoneCircle", state = "smashed", state_value = 0 },
}

local FORCE_FIELD = "BossForceFieldDoor"
local BALLISTA = "PrisonerBossArenaBallistaButton"
local KNEEL_BOSSES = { "PrisonerMonsterBoss", "PrisonerBoss/PrisonerBoss" }

local function boss_kneeling()
    for _, pattern in ipairs(KNEEL_BOSSES) do
        for _, e in ipairs(core.object_manager.get_entities({ kind = "monster", path_contains = pattern, max_distance = 200 }) or {}) do
            if e:is_alive() then
                local ok, sm = pcall(e.get_state_machine, e)
                if ok and type(sm) == "table" and sm.kneeling == 1 then return true end
            end
        end
    end
    return false
end

local st = { at = -math.huge, list = {}, used = {}, sends = {}, fields = {} }

M.keep_on_resume = true

function M.on_area()
    st = { at = -math.huge, list = {}, used = {}, sends = {}, fields = {} }
    forge = { seen = false, wait_until = nil, triggered = false, limit = 6800 }
end

local function state_of(e, key)
    local ok, sm = pcall(e.get_state_machine, e)
    if ok and type(sm) == "table" then return sm[key] end
    return nil
end

local function map_complete()
    local list = core.league.get_objectives({ which = "required" })
    return type(list) == "table" and #list == 0
end

local function interact_ok(rule, e)
    if e:is_targetable() ~= true then return false end
    if rule.after_complete and not map_complete() then return false end
    if rule.state then
        local v = state_of(e, rule.state)
        if v ~= nil and v >= (rule.done_value or 2) then return false end
    end
    local okT, t = pcall(e.get_transitionable, e)
    if okT and type(t) == "table" and t.fully then return false end
    return true
end

local function walk_ok(rule, e)
    if rule.blockage_closed then
        local ok, b = pcall(e.get_blockage, e)
        if not ok or type(b) ~= "table" or not b.enabled then return false end
    end
    if rule.tstate then
        local ok, t = pcall(e.get_transitionable, e)
        if not ok or type(t) ~= "table" or t.state ~= rule.tstate then return false end
    end
    if rule.min_closest then
        local ok, d = pcall(e.get_closest_distance, e)
        if ok and type(d) == "number" and d < rule.min_closest then return false end
    end
    if rule.state then
        local v = state_of(e, rule.state)
        if v == nil or v ~= rule.state_value then return false end
    end
    return true
end

local function field_closed(e)
    local okB, b = pcall(e.get_blockage, e)
    if okB and type(b) == "table" then return b.enabled == true end
    local okT, t = pcall(e.get_transitionable, e)
    if okT and type(t) == "table" then return t.state ~= 2 end
    return nil
end

local function first(path, opts)
    opts = opts or {}
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = path, kind = opts.kind, max_distance = opts.range or 200 }) or {}) do
        if not opts.alive or e:is_alive() then return e end
    end
    return nil
end

local function state_num(e, key)
    local v = state_of(e, key)
    return tonumber(v) or 0
end

local function reachable(p, r)
    local ok, v = pcall(core.nav.is_reachable, { x = p.x, y = p.y }, r or 0, { links = true })
    return not (ok and v == false)
end

local function walkable_near(x, y, r)
    return core.nav.find_walkable_cell(x, y, r or 20, { reachable = true, links = true })
end

local function live(out, key, p, label, near, extra)
    if not p then return end
    local t = { id = key, x = p.x, y = p.y, kind = "walk", label = label, live = true, near = near or 6 }
    for k, v in pairs(extra or {}) do t[k] = v end
    out[#out + 1] = t
end

local function animated(needle)
    for _, e in ipairs(core.object_manager.get_entities({ ao_contains = needle, max_distance = 200 }) or {}) do
        return e
    end
    return nil
end

local function anim_name(e)
    local ok, an = pcall(e.get_animation, e)
    return ok and type(an) == "table" and an.name or nil
end

local forge = { seen = false, wait_until = nil, triggered = false, limit = 6800 }

function M.hold_still(ctx)
    local okB, has = pcall(ctx.me.has_buff, ctx.me, "voodoo_king_punishment_moving")
    if not okB or has ~= true then return false end
    local d = core.nav.get_danger(ctx.pos)
    return not (d and d.high)
end

local function map_scripts(ctx, out)
    if tostring(ctx.area:get_id() or ""):find("RitualLeagueBoss", 1, true) and math.floor(ctx.pos.x / 23) >= 22 then
        local portal = first("Metadata/MiscellaneousObjects/PortalToggleableReverseVoodooKing", { range = 400 })
        local pp = portal and portal:get_position()
        if pp and reachable(pp, 3) then
            out[#out + 1] = { id = portal:get_id(), x = pp.x, y = pp.y, kind = "interact", label = "Take the maze portal", urgent = true }
        else
            live(out, "crux_portal", { x = 908, y = 540 }, "Walk to the maze portal", 8, { urgent = true })
        end
    end
    local doryani = first("Doryani/TrueDoryani", { kind = "monster", alive = true, range = 100 })
    if doryani and state_num(doryani, "first_aggro") == 0 then
        live(out, "doryani_start", doryani:get_position(), "Walk to Doryani to start the fight", 8, { urgent = true })
    end

    local fog = animated("Baron/fog_border")
    local fog_anim = fog and anim_name(fog)
    if fog_anim == "fadein" or fog_anim == "idle" then live(out, "fog_center", fog:get_position(), "Move to the fog center", 6, { urgent = true }) end

    local clone = animated("Characters/Str/StrFour")
    if clone and anim_name(clone) == "idle_unarmed_01" then
        live(out, "strfour", clone:get_position(), "Walk to the clone", 4, { urgent = true })
    end

    local balbala = first("Balbala", { kind = "monster", alive = true })
    if balbala then
        local okH, h = pcall(balbala.get_health_percent, balbala)
        if okH and type(h) == "number" and h < 100 then
            live(out, "balbala", balbala:get_position(), "Fight Balbala", math.max(6, ctx.pilot.reach() * 0.6), { urgent = true })
        end
    end

    local siren = first("SirenMonster/SirenBossMap", { kind = "monster", alive = true })
    if siren then live(out, "syvora", siren:get_position(), "Fight Syvora", 40) end

    local viper = first("ViperNapuatzi", { kind = "monster", alive = true, range = 100 })
    if viper and viper:is_targetable() ~= true then
        local p = viper:get_position()
        local okF, f = pcall(viper.get_facing, viper)
        if p and okF and type(f) == "table" then
            live(out, "viper_start", walkable_near(p.x + f.x * 50, p.y + f.y * 50, 20), "Walk in front of Viper Napuatzi", 6, { urgent = true })
        end
    end

    local shark = first("GreatWhiteOne", { kind = "monster", alive = true })
    if shark and shark:has_buff("hidden_monster") == true then
        local mid = first("SharkBossArenaMiddle", { range = 300 })
        local p = mid and mid:get_position()
        local okF, f = false, nil
        if mid then okF, f = pcall(mid.get_facing, mid) end
        if p and okF and type(f) == "table" then
            local to = { x = p.x + f.x * 200, y = p.y + f.y * 200 }
            local okR, r = pcall(core.nav.raycast, { x = p.x, y = p.y }, to, { layer = "walk" })
            local hit = okR and type(r) == "table" and (r.last_free or r.hit) or to
            live(out, "shark_start", walkable_near(hit.x, hit.y, 20), "Walk to the shark trigger", 6, { urgent = true })
        end
    end

    local levers, pulled = 0, 0
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Maps/Augury/Objects/DoorLever", max_distance = 400 }) or {}) do
        levers = levers + 1
        if e:is_targetable() ~= true then pulled = pulled + 1 end
    end
    if levers > 0 and pulled >= 3 then
        local door = first("Maps/Augury/Objects/ArenaDoor", { range = 400 })
        local dp = door and door:get_position()
        local okT, t = false, nil
        if door then okT, t = pcall(door.get_transitionable, door) end
        if dp and not (okT and type(t) == "table" and t.state == 2) then
            out[#out + 1] = { id = "augury_door", x = dp.x, y = dp.y, kind = "walk", label = "Walk to the Augury door", near = 10 }
        end
    end

    local okS, stab = pcall(core.league.breach.get_stabiliser)
    if okS and type(stab) == "table" and stab.status and stab.status ~= "not_started" and stab.status ~= "started" then
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = "AreaTransition_Animate", max_distance = 300 }) or {}) do
            local okA, at = pcall(e.get_area_transition, e)
            local label = okA and type(at) == "table" and tostring(at.label or "") or ""
            if label:find("Stairs", 1, true) or tostring(e:get_name() or ""):find("Stairs", 1, true) then
                local p = e:get_position()
                if p then out[#out + 1] = { id = e:get_id(), x = p.x, y = p.y, kind = "interact", label = "Escape the Hive Fortress", urgent = true } end
                break
            end
        end
    end

    for _, path in ipairs({ "UniqueReactor_01/Objects/PrecursorBeaconSouth", "UniqueReactor_02/Objects/PrecursorBeaconEast", "UniqueReactor_03/Objects/PrecursorBeaconNorth" }) do
        local b = first(path, { range = 300 })
        local p = b and b:get_position()
        if p and reachable(p, 6) then
            if b:is_targetable() == true then
                out[#out + 1] = { id = b:get_id(), x = p.x, y = p.y, kind = "interact", label = "Use the precursor beacon" }
            elseif Move.dist(ctx.pos, p) > 10 then
                out[#out + 1] = { id = "beacon" .. b:get_id(), x = p.x, y = p.y, kind = "walk", label = "Walk to the precursor beacon", near = 10 }
            end
        end
    end
    local lift = nil
    for _, path in ipairs({ "UniqueReactor_01/Objects/Lifts/BossLift", "UniqueReactor_02/Objects/BossLift", "UniqueReactor_03/Objects/BossLift" }) do
        lift = lift or first(path, { range = 400 })
    end
    if lift then
        local lp = lift:get_position()
        if lp and not map_complete() and reachable(lp, 6) then
            live(out, "gateway_lift", walkable_near(lp.x, lp.y, 15) or lp, "Ride the Gateway boss lift", 4, { fallback = true })
        elseif lp and state_num(lift, "levers") == 4 and not reachable(lp, 6) then
            local lever = first("UniqueReactor_02/Objects/BossPlatformLever", { range = 400 })
            if lever then live(out, "gateway_watch", lever:get_position(), "Watch the boss lift from the lever", 10, { fallback = true }) end
        end
    end

    local proxy = first("TitanBoss/Objects/BossLootProxy", { range = 400 })
    if proxy then
        local pp = proxy:get_position()
        local titan = first("TitanBoss/TitanBoss", { kind = "monster", alive = true, range = 400 })
        if titan and state_num(titan, "dead") ~= 1 then
            forge.seen = true
            local okD, delay = pcall(titan.get_stat, titan, "monster_delay_item_drops_millis")
            if okD and type(delay) == "number" and delay > 0 then forge.limit = delay + 2000 end
        elseif forge.seen and not forge.wait_until then
            forge.wait_until = ctx.now + forge.limit
        end
        if forge.wait_until and ctx.now < forge.wait_until and pp then
            live(out, "forge_loot", walkable_near(pp.x, pp.y, 15) or pp, "Wait for the Titan loot", 10, { urgent = true })
        end
        local mid = first("TitanBoss/MiddleTarget", { range = 400 })
        local mp = mid and mid:get_position()
        if not forge.triggered and pp and mp then
            local dx, dy = mp.x - pp.x, mp.y - pp.y
            local len = math.sqrt(dx * dx + dy * dy)
            if len > 0 then
                local tl = { x = pp.x + dx / len * 40, y = pp.y + dy / len * 40 }
                local d = Move.dist(ctx.pos, tl)
                if d < 10 then
                    forge.triggered = true
                elseif d < 150 and reachable(tl, 0) then
                    live(out, "forge_start", tl, "Start the Titan fight", 6, { urgent = true })
                end
            end
        end
    end
end

local function scan(ctx)
    local out = {}
    local okM, errM = pcall(map_scripts, ctx, out)
    if not okM then ctx.log_once("map scripts", "Bot: map script error: " .. tostring(errM)) end
    if boss_kneeling() then
        local best, bd = nil, math.huge
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = BALLISTA, max_distance = 200 }) or {}) do
            local p = e:get_position()
            local d = p and Move.dist(ctx.pos, p) or math.huge
            if e:is_targetable() ~= false and d < bd then best, bd = e, d end
        end
        local p = best and best:get_position()
        if p then
            out[#out + 1] = { id = best:get_id(), x = p.x, y = p.y, kind = "interact", label = "Fire the ballista (boss is kneeling)", ballista = true }
        end
    else
        for id in pairs(st.sends) do
            if type(id) == "number" and st.ballista_ids and st.ballista_ids[id] then
                st.sends[id] = nil
                st.used[id] = nil
            end
        end
    end
    for _, e in ipairs(core.object_manager.get_entities({ max_distance = RANGE }) or {}) do
        local id = e:get_id()
        local path = tostring(e:get_path() or "")
        local p = e:get_position()
        if id and p and not st.used[id] then
            if path:find(FORCE_FIELD, 1, true) then
                local closed = field_closed(e)
                local f = st.fields[id]
                if not f then
                    st.fields[id] = { closed = closed, x = p.x, y = p.y }
                elseif closed ~= nil and f.closed ~= nil and closed ~= f.closed then
                    f.closed = closed
                    f.revisit = true
                    st.used["field" .. id] = nil
                end
            else
                for _, rule in ipairs(INTERACT) do
                    if path:find(rule.path, 1, true) and interact_ok(rule, e) then
                        out[#out + 1] = { id = id, x = p.x, y = p.y, kind = "interact", label = "Use " .. tostring(e:get_name() or rule.path) }
                        break
                    end
                end
                for _, rule in ipairs(WALK) do
                    if path:find(rule.path, 1, true) and walk_ok(rule, e) then
                        out[#out + 1] = { id = id, x = p.x, y = p.y, kind = "walk", label = "Trigger " .. tostring(e:get_name() or rule.path) }
                        break
                    end
                end
            end
        end
    end
    local okB, bar = pcall(core.game_ui.get_boss_bar)
    local boss_fight = okB and type(bar) == "table" and bar.visible == true and #(bar.bars or {}) > 0
    for id, f in pairs(st.fields) do
        if f.revisit and not boss_fight then
            if Move.dist(ctx.pos, f) < 25 then
                f.revisit = false
            else
                local best, bd = nil, math.huge
                for a = 0, 330, 30 do
                    local r = math.rad(a)
                    local c = core.nav.find_walkable_cell(f.x + math.cos(r) * 20, f.y + math.sin(r) * 20, 6, { reachable = true })
                    if c then
                        local d = Move.dist(ctx.pos, c)
                        if d < bd then best, bd = c, d end
                    end
                end
                if best then out[#out + 1] = { id = "field" .. id, x = best.x, y = best.y, kind = "walk", label = "Check the boss arena", field = id } end
            end
        end
    end
    return out
end

function M.propose(ctx, out)
    if ctx.now - st.at >= SCAN_MS then
        st.at = ctx.now
        local ok, list = pcall(scan, ctx)
        st.list = ok and list or {}
        st.list_has_ballista = nil
        for _, t in ipairs(st.list) do
            if t.ballista then st.list_has_ballista = true end
        end
        if not ok then ctx.log_once("scan specials", "Bot: specials scan failed: " .. tostring(list)) end
    end
    if ctx.now - st.at >= 150 and st.list_has_ballista ~= nil then
        st.at = -math.huge
    end
    for _, t in ipairs(st.list) do
        if t.ballista then
            st.ballista_ids = st.ballista_ids or {}
            st.ballista_ids[t.id] = true
        end
        if not st.used[t.id] then
            out[#out + 1] = {
                key = "special:" .. tostring(t.id), kind = t.kind, label = t.label, entity_id = type(t.id) == "number" and t.id or nil,
                cell = { x = t.x, y = t.y }, data = t,
                score = (t.ballista and 1000000) or (t.urgent and 50000) or (t.fallback and 1) or 150 * ctx.priority("specials"),
                interrupt = t.ballista or t.urgent or nil,
                repeatable = t.ballista or t.live or nil,
            }
        end
    end
end

function M.run(task, ctx)
    local t = task.data
    if t.live then
        local still = false
        for _, x in ipairs(st.list) do
            if x.id == t.id then
                still = true
                task.cell = { x = x.x, y = x.y }
            end
        end
        if not still then return "done", "no longer needed" end
        local res, why = Move.to(ctx, task.cell, task.key, { near = t.near or 6, urgent = t.urgent })
        if res == "fail" then return "fail", why end
        return "running", t.label
    end
    if t.kind == "walk" then
        local res, why = Move.to(ctx, task.cell, task.key, { near = t.near or 6 })
        if res == "arrived" then
            if t.field and st.fields[t.field] then st.fields[t.field].revisit = false end
            st.used[t.id] = true
            return "done", "reached"
        end
        if res == "fail" then
            st.used[t.id] = true
            return "fail", why
        end
        return "running", "walking to the trigger"
    end
    if t.ballista and not boss_kneeling() then return "done", "the boss stood up" end
    local e = core.object_manager.get_entity(t.id)
    if not e or e:is_targetable() ~= true then
        st.used[t.id] = true
        return "done", "used"
    end
    local res, why = ctx.act.interact(ctx, e, task.key, { force = true, retry_ms = 900 })
    if res == "fail" then
        st.used[t.id] = true
        return "fail", why
    end
    if res == "sent" then
        st.sends[t.id] = (st.sends[t.id] or 0) + 1
        if st.sends[t.id] >= SEND_LIMIT then
            st.used[t.id] = true
            return "done", "no reaction"
        end
    end
    return "running", res
end

return M
