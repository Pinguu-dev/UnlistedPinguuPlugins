local Move = require("bot.move")
local Store = require("bot.store")

local M = {
    id = "delirium",
    name = "Delirium",
    icon = "cloud-fog",
    scope = "map",
    text = "Walks through the Delirium mirror, talks to Madox, triggers the Delirium spawners while the fog is up and uses the Grand Mirror on the Atlas.",
    defaults = {
        enabled = true, max_distance = 0, spawners = true, skip_small = true, spawner_distance = 200,
        grand_mirror = true, prefer_cleansed = false, prefer_corrupted = false, biome_priority = false,
    },
    priorities = { { key = "delirium", label = "Delirium Mirror", default = 4.0 } },
}

local MADOX = { "Metadata/NPC/League/Affliction/ElderMadoxMapIntro", "Metadata/NPC/League/Affliction/ElderMadoxGigaMirror" }
local SPAWNER_PATH = "Metadata/Monsters/LeagueDelirium/"
local SMALL_SPAWNER = "Metadata/Monsters/LeagueDelirium/DoodadDaemons/DoodadDaemonShardPack"
local GIGA_MIRROR = "Metadata/MiscellaneousObjects/Delirium/DeliriumGigaMirror"
local MIRROR_TIMEOUT_MS = 10000
local SELECT_TRIES = 10

local st = { spawners_done = {}, madox = {} }

function M.on_area()
    st = { spawners_done = {}, madox = {} }
end

local function map_complete()
    local list = core.league.get_objectives({ which = "required" })
    return type(list) == "table" and #list == 0
end

local function is_spawner(e)
    local path = tostring(e:get_path() or "")
    if not path:find(SPAWNER_PATH, 1, true) then return false end
    if path:find("DoodadDaemon", 1, true) then return true end
    local ok, types = pcall(e.get_types, e)
    for _, t in ipairs(ok and types or {}) do
        if tostring(t):lower():find("spawner", 1, true) then return true end
    end
    return false
end

local function interacted(mirror)
    local ok, sm = pcall(mirror.get_state_machine, mirror)
    if ok and type(sm) == "table" and sm.interacted ~= nil then return sm.interacted ~= 0 end
    return false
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
    local s = core.league.delirium.get_state()
    if s and s.possible and s.mirror and not s.in_fog and (s.state == nil or s.state == "ready") and not interacted(s.mirror) then
        local p = s.mirror:get_position()
        local d = p and Move.dist(ctx.pos, p) or math.huge
        if p and (mc.max_distance <= 0 or d <= mc.max_distance) then
            out[#out + 1] = {
                key = "delirium_mirror", kind = "mirror", label = "Delirium mirror", cell = p,
                score = ctx.score(500, ctx.priority("delirium"), d),
            }
        end
    end
    if mc.spawners ~= false and s and (s.in_fog or s.state == "started") and not map_complete() then
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = SPAWNER_PATH, max_distance = mc.spawner_distance or 200 }) or {}) do
            local id = e:get_id()
            local path = tostring(e:get_path() or "")
            if id and not st.spawners_done[id] and not (mc.skip_small and path:find(SMALL_SPAWNER, 1, true)) and is_spawner(e) then
                local p = e:get_position()
                if p then
                    if Move.dist(ctx.pos, p) < 20 then
                        st.spawners_done[id] = true
                    else
                        out[#out + 1] = {
                            key = "delirium_spawner:" .. id, kind = "spawner", label = "Trigger a Delirium spawner", entity_id = id, cell = p,
                            score = ctx.score(100, ctx.priority("delirium"), Move.dist(ctx.pos, p)), data = { id = id },
                        }
                    end
                end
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
        local res, why = Move.to(ctx, task.cell, task.key, { near = 12 })
        if res == "arrived" then
            st.spawners_done[task.data.id] = true
            return "done", "spawner triggered"
        end
        if res == "fail" then
            st.spawners_done[task.data.id] = true
            return "fail", why
        end
        return "running", "walking to the spawner"
    end
    local s = core.league.delirium.get_state()
    if not s or s.in_fog or (s.state and s.state ~= "ready") or (s.mirror and interacted(s.mirror)) then return "done", "fog started" end
    local res, why = Move.to(ctx, task.cell, task.key, { near = 1.5 })
    if res == "fail" then return "fail", why end
    if res == "arrived" then
        task.state.arrived = task.state.arrived or ctx.now
        if ctx.now - task.state.arrived > 2000 and s.mirror then ctx.act.interact(ctx, s.mirror, task.key) end
    end
    return "running", "walking through the mirror"
end

function M.settings(mc, W)
    W.number(mc, "max_distance", "Mirrors within", { min = 0, max = 300, unit = "cells", detail = "0 = any distance" })
    W.toggle(mc, "spawners", "Wake monsters in the fog", "Walks over the mirror shards while the fog is up")
    core.ui.kit.reveal("delirium_spawners", mc.spawners == true, function()
        W.toggle(mc, "skip_small", "Skip small shards")
        W.number(mc, "spawner_distance", "Shards within", { min = 20, max = 400, unit = "cells" })
    end)
    W.toggle(mc, "grand_mirror", "Use the Grand Mirror", "Picks the Atlas node with the fewest jumps")
    W.toggle(mc, "prefer_cleansed", "Grand Mirror: prefer cleansed nodes")
    W.toggle(mc, "prefer_corrupted", "Grand Mirror: prefer corrupted nodes")
    W.toggle(mc, "biome_priority", "Grand Mirror: biome priority", "Limits the first passes to the enabled biomes. Fewer jumps still beat a higher biome in the list")
    if mc.biome_priority then
        if M.ensure_biomes(mc) then Store.touch() end
        local kit = core.ui.kit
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
