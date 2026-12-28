local Move = require("bot.move")
local Store = require("bot.store")

local M = {
    id = "delirium",
    name = "Delirium",
    icon = "cloud-fog",
    scope = "map",
    text = "Walks through the Delirium mirror, talks to Madox, triggers the Delirium spawners while the fog is up and uses the Grand Mirror on the Atlas.",
    defaults = {
        enabled = true, max_distance = 0, spawners = true, skip_shards = false, spawner_distance = 200,
        grand_mirror = true, prefer_cleansed = false, prefer_corrupted = false, biome_priority = false,
    },
    priorities = { { key = "delirium", label = "Delirium Mirror", default = 4.0 } },
}

local MIRROR_SCORE = 5000
local SHARD_SCORE = 200
local SHARD_REACHED = 10
local SHARD_SCAN_MS = 500
local NOT_BY_WALKING = { "DoodadDaemonEyes", "DoodadDaemonSpikes", "DoodadDaemonPimple" }
local FOG_OBJECTS = "Metadata/MiscellaneousObjects/Delirium/"

local MADOX = { "Metadata/NPC/League/Affliction/ElderMadoxMapIntro", "Metadata/NPC/League/Affliction/ElderMadoxGigaMirror" }
local SPAWNER_PATH = "Metadata/Monsters/LeagueDelirium/"
local SMALL_SPAWNER = "Metadata/Monsters/LeagueDelirium/DoodadDaemons/DoodadDaemonShardPack"
local GIGA_MIRROR = "Metadata/MiscellaneousObjects/Delirium/DeliriumGigaMirror"
local MIRROR_PATH = "Metadata/Terrain/Gallows/Leagues/Delirium/Objects/DeliriumInitiator"
local MIRROR_TIMEOUT_MS = 10000
local MIRROR_SCAN_MS = 500
local MIRROR_GONE_CELLS = 15
local MIRROR_TOUCH_MS = 2000
local MIRROR_GIVE_UP_MS = 8000
local SELECT_TRIES = 10

local function fresh()
    return { spawners_done = {}, madox = {}, mirrors = {}, shards = {}, logged = {} }
end

local st = fresh()

function M.on_area()
    st = fresh()
end

local function leaving(ctx)
    if (tonumber(ctx.cfg.clearing.explore_pct) or 0) > 0 then return false end
    local ok, done = pcall(core.quests.is_flag_set, "MapComplete")
    return ok and done == true
end

local function is_spawner(e)
    local path = tostring(e:get_path() or "")
    if not path:find(SPAWNER_PATH, 1, true) then return false end
    for _, name in ipairs(NOT_BY_WALKING) do
        if path:find(name, 1, true) then return false end
    end
    if path:find("DoodadDaemon", 1, true) then return true end
    local ok, types = pcall(e.get_types, e)
    for _, t in ipairs(ok and types or {}) do
        if tostring(t):lower():find("spawner", 1, true) then return true end
    end
    return false
end

local function log_path(text, path)
    if st.logged[path] then return end
    st.logged[path] = true
    core.log("Bot: " .. text .. ": " .. path)
end

local function scan_shards(ctx, mc)
    if st.shards_at and ctx.now - st.shards_at < SHARD_SCAN_MS then return st.shards end
    st.shards_at = ctx.now
    st.shards = {}
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = SPAWNER_PATH, max_distance = mc.spawner_distance or 200, sleeping = true }) or {}) do
        local id = e:get_id()
        if id and not st.spawners_done[id] and is_spawner(e) then
            local path = tostring(e:get_path() or "")
            local p = e:get_position()
            local skip = mc.skip_shards == true and path:find(SMALL_SPAWNER, 1, true) ~= nil
            log_path(skip and "small Delirium mirror skipped" or "small Delirium mirror found", path)
            if p and not skip then st.shards[#st.shards + 1] = { id = id, cell = p } end
        end
    end
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = FOG_OBJECTS }) or {}) do
        log_path("other Delirium object", tostring(e:get_path() or ""))
    end
    return st.shards
end

local function interacted(mirror)
    local ok, sm = pcall(mirror.get_state_machine, mirror)
    if ok and type(sm) == "table" and sm.interacted ~= nil then return sm.interacted ~= 0 end
    return false
end

local function scan_mirrors(ctx)
    if st.scanned and ctx.now - st.scanned < MIRROR_SCAN_MS then return end
    st.scanned = ctx.now
    local seen = {}
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = MIRROR_PATH, sleeping = true }) or {}) do
        local id, p = e:get_id(), e:get_position()
        if id and p then
            seen[id] = true
            local m = st.mirrors[id]
            if not m then
                m = {}
                st.mirrors[id] = m
                core.log("Bot: Delirium mirror found at " .. math.floor(p.x) .. ", " .. math.floor(p.y))
            end
            m.cell = p
            m.used = m.used or interacted(e)
        end
    end
    for id, m in pairs(st.mirrors) do
        if not seen[id] and Move.dist(ctx.pos, m.cell) < MIRROR_GONE_CELLS then m.used = true end
    end
end

function M.propose(ctx, out)
    local mc = ctx.mcfg(M.id)
    for _, path in ipairs(MADOX) do
        for _, e in ipairs(core.object_manager.get_entities({ kind = "npc", path_contains = path, max_distance = 200 }) or {}) do
            local n = e:get_npc()
            local id = e:get_id()
            if id and n and n.has_quest and e:is_targetable() == true and (st.madox[id] or 0) < 4 then
                out[#out + 1] = {
                    key = "delirium_madox:" .. id, kind = "madox", label = "Talk to Madox", entity_id = id, cell = e:get_position(),
                    score = ctx.score(500, ctx.priority("delirium"), 0), repeatable = true,
                }
                return
            end
        end
    end
    scan_mirrors(ctx)
    for id, m in pairs(st.mirrors) do
        local d = Move.dist(ctx.pos, m.cell)
        if not m.used and (mc.max_distance <= 0 or d <= mc.max_distance) then
            out[#out + 1] = {
                key = "delirium_mirror:" .. id, kind = "mirror", label = "Delirium mirror", cell = m.cell, retry_path = true,
                score = ctx.score(MIRROR_SCORE, ctx.priority("delirium"), d), interrupt = true, data = { id = id },
            }
        end
    end
    local s = core.league.delirium.get_state()
    if mc.spawners ~= false and s and (s.in_fog or s.state == "started") and not leaving(ctx) then
        for _, shard in ipairs(scan_shards(ctx, mc)) do
            local d = Move.dist(ctx.pos, shard.cell)
            if d < SHARD_REACHED then
                st.spawners_done[shard.id] = true
            elseif not st.spawners_done[shard.id] then
                out[#out + 1] = {
                    key = "delirium_spawner:" .. shard.id, kind = "spawner", label = "Small Delirium mirror", entity_id = shard.id, cell = shard.cell,
                    score = ctx.score(SHARD_SCORE, ctx.priority("delirium"), d), data = { id = shard.id },
                }
            end
        end
    end
    if mc.grand_mirror ~= false then
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = GIGA_MIRROR, max_distance = 250 }) or {}) do
            local id = e:get_id()
            if id and e:is_targetable() == true and not ctx.bot.is_ignored(id) then
                out[#out + 1] = {
                    key = "delirium_giga:" .. id, kind = "giga", label = "Grand Mirror", entity_id = id, cell = e:get_position(),
                    score = ctx.score(500, ctx.priority("delirium"), 0), interrupt = true,
                }
            end
        end
    end
end

local function hops(nodes)
    local by_id, dist, queue = {}, {}, {}
    for _, n in ipairs(nodes) do by_id[n.id] = n end
    for _, n in ipairs(nodes) do
        if n.state and n.state.traversable then
            dist[n.id] = 0
            queue[#queue + 1] = n.id
        end
    end
    local head = 1
    while head <= #queue do
        local id = queue[head]
        head = head + 1
        local n = by_id[id]
        for _, c in ipairs((n and n.connections) or {}) do
            if dist[c] == nil then
                dist[c] = dist[id] + 1
                queue[#queue + 1] = c
            end
        end
    end
    return dist, by_id
end

local biome_names = nil

function M.biome_names()
    if biome_names and #biome_names > 0 then return biome_names end
    local seen, out = {}, {}
    local ok, rows = pcall(core.data.sql, "select Name from gd_EndgameMapBiomes")
    if ok and type(rows) == "table" then
        for _, r in ipairs(rows) do
            local name = r.Name
            if type(name) == "string" and name ~= "" and not seen[name] then
                seen[name] = true
                out[#out + 1] = name
            end
        end
    end
    if #out == 0 then
        local okN, nodes = pcall(core.endgame.get_nodes)
        for _, n in ipairs((okN and type(nodes) == "table" and nodes) or {}) do
            local name = n.biome or n.biome_id
            if type(name) == "string" and name ~= "" and not seen[name] then
                seen[name] = true
                out[#out + 1] = name
            end
        end
    end
    table.sort(out)
    biome_names = out
    return out
end

function M.ensure_biomes(mc)
    mc.mirror_biomes = mc.mirror_biomes or {}
    local known = {}
    for _, e in ipairs(mc.mirror_biomes) do known[e.name] = true end
    local added = false
    for _, name in ipairs(M.biome_names()) do
        if not known[name] then
            mc.mirror_biomes[#mc.mirror_biomes + 1] = { name = name, enabled = false }
            added = true
        end
    end
    return added
end

local function biome_ranks(mc)
    if not mc.biome_priority then return nil end
    local ranks, any = {}, false
    for i, e in ipairs(mc.mirror_biomes or {}) do
        if e.enabled then
            ranks[tostring(e.name):lower()] = i
            any = true
        end
    end
    return any and ranks or nil
end

local function rank_of(ranks, n)
    if not ranks or not n then return nil end
    return ranks[tostring(n.biome or ""):lower()] or ranks[tostring(n.biome_id or ""):lower()]
end

local function closer(h, rank, i, bh, br, bi, use_rank)
    if h ~= bh then return h < bh end
    if use_rank and rank ~= br then return rank < br end
    return i < bi
end

local function best_in_pass(pins, resolve, skipped, dist, cleansed, corrupted, ranks)
    local best, bh, br, bi = nil, math.huge, math.huge, math.huge
    local use_rank = ranks ~= nil
    for i, pin in ipairs(pins) do
        local n = resolve(pin)
        local key = tostring(pin.x) .. "," .. tostring(pin.y)
        if not skipped[key] and not (n and n.state and n.state.in_fog) then
            local h = n and dist[n.id]
            local rank = rank_of(ranks, n)
            local s = (n and n.state) or {}
            if h ~= nil and (not cleansed or s.cleansed) and (not corrupted or s.corrupted) and (not use_rank or rank ~= nil) and closer(h, rank or math.huge, i, bh, br, bi, use_rank) then
                best, bh, br, bi = pin, h, rank or math.huge, i
            end
        end
    end
    return best
end

local function pick_node(sel, mc, skipped)
    local nodes = core.endgame.get_nodes() or {}
    local dist, by_id = hops(nodes)
    local by_xy = {}
    for _, n in ipairs(nodes) do by_xy[tostring(n.x) .. "," .. tostring(n.y)] = n end
    local function resolve(pin)
        return (pin.id and by_id[pin.id]) or by_xy[tostring(pin.x) .. "," .. tostring(pin.y)]
    end
    local pins = sel.possible or {}
    local ranks = biome_ranks(mc)
    if ranks then
        if mc.prefer_cleansed then
            local p = best_in_pass(pins, resolve, skipped, dist, true, false, ranks)
            if p then return p end
        end
        if mc.prefer_corrupted then
            local p = best_in_pass(pins, resolve, skipped, dist, false, true, ranks)
            if p then return p end
        end
        local p = best_in_pass(pins, resolve, skipped, dist, false, false, ranks)
        if p then return p end
    end
    if mc.prefer_cleansed then
        local p = best_in_pass(pins, resolve, skipped, dist, true, false, nil)
        if p then return p end
    end
    if mc.prefer_corrupted then
        local p = best_in_pass(pins, resolve, skipped, dist, false, true, nil)
        if p then return p end
    end
    local p = best_in_pass(pins, resolve, skipped, dist, false, false, nil)
    if p then return p end
    for _, pin in ipairs(pins) do
        local n = resolve(pin)
        if not skipped[tostring(pin.x) .. "," .. tostring(pin.y)] and not (n and n.state and n.state.in_fog) then return pin end
    end
    return nil
end

local function close_atlas()
    for _, panel in ipairs({ "endgame_atlas", "atlas", "world_map" }) do
        if core.game_ui.is_open(panel) == true then pcall(core.game_ui.close, panel) end
    end
end

local function giga(task, ctx, e)
    local mc = ctx.mcfg(M.id)
    local s = task.state
    s.skipped = s.skipped or {}
    local sel = core.endgame.get_selection()
    if sel and sel.mode == "delirium" then
        if #(sel.possible or {}) == 0 then
            close_atlas()
            ctx.bot.ignore(e:get_id())
            return "done", "Grand Mirror used"
        end
        local pin = pick_node(sel, mc, s.skipped)
        if not pin then
            close_atlas()
            ctx.bot.ignore(e:get_id())
            return "done", "no node to pick"
        end
        local key = tostring(pin.x) .. "," .. tostring(pin.y)
        if s.pin ~= key then s.pin, s.tries = key, 0 end
        if ctx.act.every("giga_select", 300, ctx.now) then
            s.tries = s.tries + 1
            if s.tries > SELECT_TRIES then
                s.skipped[key] = true
                s.first = ctx.now
            else
                local r, why = core.endgame.select_pin(pin.x, pin.y)
                if not r then core.log("Bot: grand mirror pick refused: " .. tostring(why)) end
            end
        end
        return "running", "picking a node for the Grand Mirror"
    end
    if sel and sel.mode ~= nil and sel.mode ~= "delirium" then close_atlas() end
    if s.first and ctx.now - s.first > MIRROR_TIMEOUT_MS then
        close_atlas()
        ctx.bot.ignore(e:get_id())
        return "fail", "the Grand Mirror did not open"
    end
    local res, why = ctx.act.interact(ctx, e, task.key, { retry_ms = 1500 })
    if res == "sent" then s.first = s.first or ctx.now end
    if res == "fail" then
        ctx.bot.ignore(e:get_id())
        return "fail", why
    end
    return "running", "using the Grand Mirror"
end

function M.run(task, ctx)
    if task.kind == "madox" then
        local e = core.object_manager.get_entity(task.entity_id)
        if not e then return "done", "gone" end
        local d = core.npc.get_dialog()
        if d then
            for _, c in ipairs(d.choices or {}) do
                if c.kind == "Continue" and ctx.act.every("madox_continue", 500, ctx.now) then
                    core.npc.pick("Continue")
                    return "running", "talking to Madox"
                end
            end
        end
        local n = e:get_npc()
        if n and not n.has_quest then
            ctx.act.close_panels(ctx.now)
            return "done", "talked to Madox"
        end
        local res = ctx.act.interact(ctx, e, task.key, { retry_ms = 1500 })
        if res == "sent" then st.madox[task.entity_id] = (st.madox[task.entity_id] or 0) + 1 end
        return "running", "talking to Madox"
    end
    if task.kind == "giga" then
        local e = core.object_manager.get_entity(task.entity_id)
        if not e or e:is_targetable() ~= true then
            close_atlas()
            return "done", "Grand Mirror gone"
        end
        return giga(task, ctx, e)
    end
    if task.kind == "spawner" then
        local res, why = Move.to(ctx, task.cell, task.key, { near = SHARD_REACHED - 4 })
        if res == "arrived" then
            st.spawners_done[task.data.id] = true
            return "done", "walked through"
        end
        if res == "fail" then
            st.spawners_done[task.data.id] = true
            return "fail", why
        end
        return "running", "walking to it"
    end
    scan_mirrors(ctx)
    local m = st.mirrors[task.data.id]
    if not m or m.used then return "done", "fog started" end
    local res, why = Move.to(ctx, m.cell, task.key, { near = 1.5 })
    if res == "fail" then return "fail", why end
    if res == "arrived" then
        task.state.arrived = task.state.arrived or ctx.now
        local waited = ctx.now - task.state.arrived
        if waited > MIRROR_GIVE_UP_MS then
            m.used = true
            return "fail", "the mirror did not react"
        end
        local e = waited > MIRROR_TOUCH_MS and core.object_manager.get_entity(task.data.id)
        if e then ctx.act.interact(ctx, e, task.key) end
    end
    return "running", "walking through the mirror"
end

function M.settings(mc, W)
    W.number(mc, "max_distance", "Mirrors within", { min = 0, max = 300, unit = "cells", detail = "0 = any distance" })
    W.toggle(mc, "spawners", "Small mirrors in the fog", "Walks through them, more monsters appear")
    require("kit").reveal("delirium_spawners", mc.spawners == true, function()
        W.toggle(mc, "skip_shards", "Skip the smallest ones")
        W.number(mc, "spawner_distance", "Small mirrors within", { min = 20, max = 400, unit = "cells" })
    end)
    W.toggle(mc, "grand_mirror", "Use the Grand Mirror", "Picks the Atlas node with the fewest jumps")
    W.toggle(mc, "prefer_cleansed", "Grand Mirror: prefer cleansed nodes")
    W.toggle(mc, "prefer_corrupted", "Grand Mirror: prefer corrupted nodes")
    W.toggle(mc, "biome_priority", "Grand Mirror: biome priority", "Limits the first passes to the enabled biomes. Fewer jumps still beat a higher biome in the list")
    if mc.biome_priority then
        if M.ensure_biomes(mc) then Store.touch() end
        local kit = require("kit")
        local list = mc.mirror_biomes
        local swap, offset = nil, 0
        local up, down = W.icon("arrow-up"), W.icon("arrow-down")
        for i, e in ipairs(list) do
            core.imgui.push_id("mirror_biome" .. i)
            kit.field(i .. ". " .. tostring(e.name), function()
                local ch, v = kit.switch("##on", e.enabled == true)
                if ch then
                    e.enabled = v
                    Store.touch()
                end
                if i > 1 then
                    kit.same_line()
                    core.imgui.push_id("up")
                    if kit.button(up and "" or "Up", { kind = "ghost", icon = up }) then swap, offset = i, -1 end
                    core.imgui.pop_id()
                end
                if i < #list then
                    kit.same_line()
                    core.imgui.push_id("down")
                    if kit.button(down and "" or "Down", { kind = "ghost", icon = down }) then swap, offset = i, 1 end
                    core.imgui.pop_id()
                end
            end)
            core.imgui.pop_id()
        end
        if swap then
            local other = swap + offset
            list[swap], list[other] = list[other], list[swap]
            Store.touch()
        end
    end
end

return M
