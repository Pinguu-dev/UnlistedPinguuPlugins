local Move = require("bot.move")

local M = {
    id = "wildwood",
    name = "Wildwood",
    icon = "trees",
    scope = "map",
    text = "Enters the Wildwood, opens Omen Altars, lights spirits, collects the best wisps, explores and leaves through the Azmeri portal. Searches the map for the Wildwood while its objective is open and never attacks tormented spirits.",
    defaults = { enabled = true, range = 200, explore = true, omen_altars = true, light_spirits = true, wisps = true, wisp_first = "Sacred", objectives = true },
    priorities = {
        { key = "wildwood_wisps", label = "Wildwood: Wisps", default = 1.0 },
        { key = "wildwood_spirits", label = "Wildwood: Light Spirits", default = 8.0 },
        { key = "wildwood_omens", label = "Wildwood: Omen Altars", default = 8.0 },
        { key = "wildwood_enter", label = "Wildwood: Entrance", default = 1.0 },
        { key = "wildwood_objective", label = "Wildwood: Objective search", default = 0.5 },
    },
}

local ENTRANCE_PATH = "Metadata/Terrain/Leagues/Azmeri/Objects/WildwoodEntrancePortal"
local OMEN_CHEST_PATH = "Metadata/Chests/LeagueAzmeri/OmenChest"
local OMEN_APPROACH = 50
local LIGHT_SPIRITS = {
    { path = "Metadata/MiscellaneousObjects/Azmeri/AzmeriLightBomb", label = "Light Bomb" },
    { path = "Metadata/MiscellaneousObjects/Azmeri/AzmeriFuelResupply", label = "Lighting Fuel" },
}
local LIGHT_APPROACH = 5
local WISP_BASE_PATH = "Metadata/MiscellaneousObjects/Azmeri/AzmeriResourceBase"
local WISP_AO_PREFIX = "Metadata/Effects/Spells/monsters_effects/League_Azmeri/resources/wisp_doodads/"
local WISP_TYPE_STEP = 4
local WISP_COLLECT = 20
local EXIT_PATH = "Metadata/MiscellaneousObjects/PortalToggleableNew"
local EXIT_AO = "Metadata/Effects/Spells/monsters_effects/League_Azmeri/portal_01/AzmeriPortal.ao"
local DEFAULT_ORDER = { "Sacred", "Wild", "Vivid", "Primal" }
local COMPLETED_TTL_S = 3600
local SPIRIT_PATH = "Metadata/Monsters/TormentedSpirits"
local OBJECTIVE_TAGS = { "azmeri", "wildwood", "wisp" }
local OBJECTIVE_POLL_MS = 2000

local WISP_KINDS = {}
for _, r in ipairs({
    { "Wild", "vodoo" }, { "Vivid", "warden" }, { "Primal", "primal" }, { "Sacred", "sacred" },
}) do
    for size, tag in ipairs({ "sml", "med", "big" }) do
        WISP_KINDS[(WISP_AO_PREFIX .. "wisp_" .. r[2] .. "_" .. tag .. ".ao"):lower()] = { type = r[1], size = size }
    end
end

local st = { ignored_wisps = {}, completed = {}, pending = nil, was_inside = false, spirits = {}, obj_at = -math.huge, obj_open = nil }

local function spirit_row(row)
    local id = row.id
    if id and st.spirits[id] ~= nil then return st.spirits[id] end
    local e = row.entity
    local hit = false
    if e then
        local okP, path = pcall(e.get_path, e)
        local okA, anim = pcall(e.get_animated_path, e)
        hit = (okP and tostring(path or ""):find(SPIRIT_PATH, 1, true) ~= nil) or (okA and tostring(anim or ""):find(SPIRIT_PATH, 1, true) ~= nil)
    end
    if id then st.spirits[id] = hit end
    return hit
end

local function hook(bot)
    if bot.__wildwood_spirit_hooked then return end
    bot.__wildwood_spirit_hooked = true
    local filter = bot.filter
    bot.filter = function(row)
        if row and spirit_row(row) then return false end
        return filter(row)
    end
end

local function azmeri_objective(o)
    local text = (tostring(o.id or "") .. " " .. tostring(o.text or "")):lower()
    for _, tag in ipairs(OBJECTIVE_TAGS) do
        if text:find(tag, 1, true) then return true end
    end
    return false
end

local function objective_open(ctx)
    if ctx.now - st.obj_at < OBJECTIVE_POLL_MS then return st.obj_open end
    st.obj_at = ctx.now
    st.obj_open = nil
    local ok, list = pcall(core.league.get_objectives, { which = "all" })
    if ok and type(list) == "table" then
        for _, o in ipairs(list) do
            if azmeri_objective(o) and o.available and not o.completed then
                st.obj_open = o
                break
            end
        end
    end
    return st.obj_open
end

local function states(e)
    local ok, s = pcall(e.get_state_machine, e)
    if ok and type(s) == "table" then return s end
    return {}
end

local function ao(e)
    local ok, p = pcall(e.get_animated_path, e)
    if ok and type(p) == "string" then return p end
    return nil
end

local function inside()
    local ok, s = pcall(core.league.azmeri.get_state)
    return ok and type(s) == "table" and s.in_wildwood == true
end

local function entrance_key(ctx, e)
    local p = e:get_position() or { x = 0, y = 0 }
    return tostring(ctx.area:get_id()) .. ":" .. tostring(e:get_id()) .. ":" .. math.floor(p.x / 10) .. ":" .. math.floor(p.y / 10)
end

local function prune(now_s)
    for k, at in pairs(st.completed) do
        if now_s - at > COMPLETED_TTL_S then st.completed[k] = nil end
    end
end

local function track(ctx)
    local now_in = inside()
    if st.was_inside and not now_in then
        if st.pending then st.completed[st.pending] = os.time() end
        st.pending = nil
        st.done_here = tostring(ctx.area:get_id())
        ctx.event("Wildwood done")
    end
    st.was_inside = now_in
    return now_in
end

function M.on_area(area)
    st.ignored_wisps = {}
    st.spirits = {}
    st.obj_at, st.obj_open = -math.huge, nil
    prune(os.time())
end

local function add(out, ctx, t)
    t.cell = t.cell and { x = t.cell.x, y = t.cell.y }
    out[#out + 1] = t
end

local function propose_entrance(ctx, out, mc)
    local found = false
    for _, e in ipairs(core.object_manager.get_entities({ path_prefix = ENTRANCE_PATH, max_distance = mc.range }) or {}) do
        local id, p = e:get_id(), e:get_position()
        local key = id and p and entrance_key(ctx, e)
        if key and not st.completed[key] then
            found = true
            local s = states(e)
            local enabled = s.enabled or 0
            if enabled == 1 and e:is_targetable() == true and s.open == 1 then
                add(out, ctx, {
                    key = "wildwood_enter:" .. id, kind = "wildwood_enter", label = "Enter the Wildwood", entity_id = id, cell = p,
                    data = { gate = key }, score = ctx.score(150, ctx.priority("wildwood_enter"), Move.dist(ctx.pos, p)),
                })
            elseif enabled == 0 then
                add(out, ctx, {
                    key = "wildwood_wait:" .. id, kind = "wildwood_wait", label = "Wait for the Wildwood portal", entity_id = id, cell = p,
                    data = { gate = key }, repeatable = true, score = ctx.score(120, ctx.priority("wildwood_enter"), Move.dist(ctx.pos, p)),
                })
            end
        end
    end
    return found
end

local function propose_objective(ctx, out, mc)
    if not mc.objectives or st.done_here == tostring(ctx.area:get_id()) then return end
    local o = objective_open(ctx)
    if not o then return end
    local cur=ctx.tasks.current
    local id=cur and tostring(cur.key):match("^wildwood_objective:(.+)$")
    local ok, f
    if id and cur.cell and not ctx.tasks.blacklist[cur.key] and not ctx.tasks.is_deferred(cur.key,ctx.now) then
        ok,f=true,{id=id,cell=cur.cell}
    else
        ok,f=pcall(core.nav.find_frontier, "minimap", { from = { x = ctx.pos.x, y = ctx.pos.y }, links = true })
    end
    if ok and type(f) == "table" and f.cell then
        add(out, ctx, {
            key = "wildwood_objective:" .. tostring(f.id), kind = "wildwood_explore", label = "Searching for the Wildwood (" .. tostring(o.text or o.id) .. ")",
            cell = f.cell, collect = true, repeatable = true, score = ctx.score(100, ctx.priority("wildwood_objective"), Move.dist(ctx.pos, f.cell)),
        })
    end
end

local function propose_exit(ctx, out, mc)
    for _, e in ipairs(core.object_manager.get_entities({ path_prefix = EXIT_PATH, max_distance = mc.range }) or {}) do
        local id, p = e:get_id(), e:get_position()
        if id and p and e:is_targetable() == true and (ao(e) or ""):lower() == EXIT_AO:lower() then
            ctx.log_once("wildwood_exit", "Bot: Wildwood exit portal is up")
            add(out, ctx, {
                key = "wildwood_leave:" .. id, kind = "wildwood_leave", label = "Leave the Wildwood", entity_id = id, cell = p,
                interrupt = true, collect = true, score = ctx.score(1000, 1, Move.dist(ctx.pos, p)),
            })
            return true
        end
    end
    return false
end

local function propose_omens(ctx, out, mc)
    if not mc.omen_altars then return end
    for _, e in ipairs(core.object_manager.get_entities({ path_prefix = OMEN_CHEST_PATH, max_distance = mc.range }) or {}) do
        local id, p = e:get_id(), e:get_position()
        if id and p and e:is_targetable() == true and (states(e).locked or 0) == 0 then
            add(out, ctx, {
                key = "wildwood_omen:" .. id, kind = "wildwood_omen", label = "Open Omen Altar", entity_id = id, cell = p, collect = true,
                score = ctx.score(100, ctx.priority("wildwood_omens"), Move.dist(ctx.pos, p)),
            })
        end
    end
end

local function propose_light(ctx, out, mc)
    if not mc.light_spirits then return end
    for _, ls in ipairs(LIGHT_SPIRITS) do
        for _, e in ipairs(core.object_manager.get_entities({ path_prefix = ls.path, max_distance = mc.range }) or {}) do
            local id, p = e:get_id(), e:get_position()
            if id and p and Move.dist(ctx.pos, p) > LIGHT_APPROACH then
                add(out, ctx, {
                    key = "wildwood_light:" .. id, kind = "wildwood_light", label = "Moving to " .. ls.label, entity_id = id, cell = p, collect = true,
                    score = ctx.score(100, ctx.priority("wildwood_spirits"), Move.dist(ctx.pos, p)),
                })
            end
        end
    end
end

local function wisp_weights(mc)
    local order = { mc.wisp_first or "Sacred" }
    for _, t in ipairs(DEFAULT_ORDER) do
        if t ~= order[1] then order[#order + 1] = t end
    end
    local w, weight = {}, 1
    for i = #order, 1, -1 do
        w[order[i]] = weight
        weight = weight * WISP_TYPE_STEP
    end
    return w
end

local function propose_wisps(ctx, out, mc)
    if not mc.wisps then return end
    local weights = wisp_weights(mc)
    local best, best_kind, best_d, best_score = nil, nil, 0, 0
    for _, e in ipairs(core.object_manager.get_entities({ path_prefix = WISP_BASE_PATH, max_distance = mc.range }) or {}) do
        local kind = WISP_KINDS[(ao(e) or ""):lower()]
        local id, p = e:get_id(), e:get_position()
        if kind and id and p and not st.ignored_wisps[id] then
            local d = Move.dist(ctx.pos, p)
            local score = (weights[kind.type] or 1) * kind.size / math.max(d, 1)
            if best == nil or best_score < score then best, best_kind, best_d, best_score = e, kind, d, score end
            if d <= WISP_COLLECT then st.ignored_wisps[id] = true end
        end
    end
    if best and best_d > WISP_COLLECT then
        local id, p = best:get_id(), best:get_position()
        add(out, ctx, {
            key = "wildwood_wisp:" .. id, kind = "wildwood_wisp", label = "Moving to " .. best_kind.type .. " Wisp", entity_id = id, cell = p, collect = true,
            score = ctx.score(100, ctx.priority("wildwood_wisps"), best_d),
        })
    end
end

local function propose_explore(ctx, out)
    local ok, f = pcall(core.nav.find_frontier, "minimap", { from = { x = ctx.pos.x, y = ctx.pos.y }, links = true })
    if ok and type(f) == "table" and f.cell then
        add(out, ctx, {
            key = "wildwood_explore:" .. tostring(f.id), kind = "wildwood_explore", label = "Exploring Wildwood", cell = f.cell,
            collect = true, repeatable = true, score = 30,
        })
    end
end

function M.propose(ctx, out)
    local mc = ctx.mcfg(M.id)
    hook(ctx.bot)
    local now_in = track(ctx)
    if not mc.explore then return end
    if not now_in then
        if not propose_entrance(ctx, out, mc) then propose_objective(ctx, out, mc) end
        return
    end
    if propose_exit(ctx, out, mc) then return end
    propose_omens(ctx, out, mc)
    propose_light(ctx, out, mc)
    propose_wisps(ctx, out, mc)
    propose_explore(ctx, out)
end

function M.run(task, ctx)
    local k = task.kind
    if k == "wildwood_explore" then
        local res, why = Move.to(ctx, task.cell, task.key, { near = 10 })
        if res == "fail" then return "fail", why end
        if res == "arrived" then return "done", "explored" end
        return "running", "exploring"
    end
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "done", "gone" end
    local p = e:get_position()
    if not p then return "done", "gone" end
    if k == "wildwood_wisp" then
        if Move.dist(ctx.pos, p) <= WISP_COLLECT then
            st.ignored_wisps[task.entity_id] = true
            return "done", "taking the wisp"
        end
        local res, why = Move.to(ctx, p, task.key, { near = WISP_COLLECT - 2 })
        if res == "fail" then
            st.ignored_wisps[task.entity_id] = true
            return "fail", why
        end
        return "running", "walking to the wisp"
    end
    if k == "wildwood_light" then
        local res, why = Move.to(ctx, p, task.key, { near = LIGHT_APPROACH - 1 })
        if res == "fail" then return "fail", why end
        if res == "arrived" then return "done", "lit" end
        return "running", "walking into the spirit"
    end
    if k == "wildwood_omen" then
        if e:is_targetable() ~= true or e:is_opened() == true then return "done", "opened" end
        if Move.dist(ctx.pos, p) > OMEN_APPROACH then
            local res, why = Move.to(ctx, p, task.key .. ":approach", { near = OMEN_APPROACH - 2 })
            if res == "fail" then return "fail", why end
            return "running", "moving to the Omen Altar"
        end
        local res, why = ctx.act.interact(ctx, e, task.key)
        if res == "fail" then return "fail", why end
        return "running", "opening (" .. tostring(res) .. ")"
    end
    if k == "wildwood_wait" then
        if (states(e).enabled or 0) ~= 0 then return "done", "portal changed" end
        local res, why = Move.to(ctx, p, task.key, { near = 12 })
        if res == "fail" then return "fail", why end
        return "running", res == "arrived" and "waiting for the portal" or "walking to the portal"
    end
    if k == "wildwood_enter" or k == "wildwood_leave" then
        if k == "wildwood_enter" then
            st.pending = task.data and task.data.gate
            if inside() then return "done", "entered" end
        end
        if e:is_targetable() ~= true then return "done", "portal closed" end
        local res, why = ctx.act.interact(ctx, e, task.key)
        if res == "fail" then return "fail", why end
        if res == "sent" then
            task.state.sends = (task.state.sends or 0) + 1
            if task.state.sends > 8 then return "fail", "portal does not react" end
        end
        return "running", (k == "wildwood_enter" and "entering (" or "leaving (") .. tostring(res) .. ")"
    end
    return "done"
end

function M.settings(mc, W)
    W.toggle(mc, "explore", "Explore Wildwood", "Enters the Wildwood portal and runs it until the exit opens")
    W.toggle(mc, "omen_altars", "Omen Altars", "Looks for Omen Altars to open")
    W.toggle(mc, "light_spirits", "Light Spirits", "Walks into light explosion spirits and lighting fuel spirits")
    W.toggle(mc, "wisps", "Wisps", "Higher types and bigger wisps are preferred, a much closer wisp can still win")
    W.choice(mc, "wisp_first", "Preferred wisp type", DEFAULT_ORDER)
    W.toggle(mc, "objectives", "Objectives", "Explores the map for the Wildwood entrance while an Azmeri map objective is open")
    W.number(mc, "range", "Search range", { min = 20, max = 400, unit = "cells" })
end

return M
