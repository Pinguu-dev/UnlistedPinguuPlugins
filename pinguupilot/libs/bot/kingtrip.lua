local King = require("bot.king")
local Rite = require("bot.rite")
local Move = require("bot.move")
local Act = require("bot.act")

local T = { finished = false }

local AREA = King.AREA
local HUB_KEY = "AtlasLeagueRitualHub"
local STAND = { x = 483, y = 281 }
local LABEL_RANGE = 30
local LABEL_WAIT_MS, WALK_MS, AGAIN_MS = 10000, 60000, 3000
local PORTAL_MS, COMMAND_MS = 10000, 25000
local MAX_FAILS = 2

local fails = 0
local here = {}
local hub = nil

function T.on()
    return King.auto() and core.endgame.pick_selection_node ~= nil and core.world_labels.press ~= nil
end

function T.at(area)
    return area ~= nil and area:get_id() == AREA
end

function T.reset()
    here = {}
end

function T.start()
    T.want, T.finished, fails, here = nil, false, 0, {}
end

function T.stop()
    if Rite.auto then Rite.stop("Stopped") end
end

function T.begin()
    T.want = true
end

function T.portal(e)
    local ok, target = pcall(e.get_target_area, e)
    if ok and target == AREA then return true end
    return tostring(e:get_name() or ""):lower():find("caer tarth", 1, true) ~= nil
end

local function find_head(ctx, D, tabs)
    local r, note = D.ensure_tabs(ctx, tabs, "king")
    if r then return nil, r, note end
    for _, s in ipairs((D.loaded_rows(tabs))) do
        if s.row.id == King.HEAD then return s end
    end
    return nil
end

local function open_tabs(D)
    return D.all_tab_names(function(t) return not t.remove_only end)
end

local function likely_tabs(D)
    return D.all_tab_names(function(t)
        local kind = tostring(t.type or ""):lower()
        return not t.remove_only and (kind:find("fragment", 1, true) ~= nil or kind:find("ritual", 1, true) ~= nil)
    end)
end

function T.fetch(ctx, D)
    if not Rite.asked() then
        T.finished = true
        return "fail", "Choose at least one bonus for the path of the Head of the King"
    end
    if Rite.heads() > 0 then return nil end
    local open, note = D.open_stash(ctx)
    if not open then return "running", note end
    local all = open_tabs(D)
    if #all == 0 then return "running", "reading the stash tabs" end
    local chosen = D.list_of(King.settings().rite_tabs)
    for _, tabs in ipairs(#chosen > 0 and { chosen } or { likely_tabs(D), all }) do
        local s, r, why = find_head(ctx, D, tabs)
        if r then return r, why end
        if s then
            if not ctx.act.has_room(s.row.w, s.row.h) then return "fail", "no room in the bag for a Head of the King" end
            if ctx.act.every("king_head_withdraw", 900, ctx.now) then
                local res, refused = D.withdraw_from(s.row, s.tab)
                if not res then ctx.log_once("king head", "Bot: taking the Head of the King: " .. tostring(refused)) end
            end
            return "running", "taking a Head of the King from " .. D.tab_label(s.tab)
        end
    end
    T.finished = true
    return "fail", "No Head of the King left in your bag or " .. (#chosen > 0 and "stash tab " .. King.settings().rite_tabs or "stash")
end

function T.choose()
    if core.endgame.is_open() ~= true then return nil, nil, 0, "the Atlas is not open yet" end
    local nodes = core.endgame.get_nodes() or {}
    for i, n in ipairs(nodes) do
        if n.area == AREA then return n, i, #nodes, "attaching the next head" end
    end
    if not hub then
        for _, n in ipairs(core.endgame.get_static_nodes() or {}) do
            if n.passive_key == HUB_KEY and n.x then hub = { x = n.x, y = n.y } end
        end
    end
    core.endgame.load_tiles(hub)
    return nil, nil, #nodes, "looking for Caer Tarth on the Atlas"
end

local function failed(ctx, why)
    fails += 1
    ctx.event("Head of the King: " .. why .. " (try " .. fails .. "/" .. MAX_FAILS .. ")")
    if fails >= MAX_FAILS then
        T.finished = true
        ctx.bot.stop("Head of the King: " .. why, true)
    end
    here = { again = ctx.now + AGAIN_MS }
    return "trying the head again"
end

local function attach(ctx)
    if here.started then
        here.started = nil
        if Rite.result then
            fails, T.want = 0, nil
            here = { leave = ctx.now }
            ctx.event("Head of the King: " .. tostring(Rite.note))
            return "the path is set"
        end
        return failed(ctx, tostring(Rite.note))
    end
    here.since = here.since or ctx.now
    local e = Rite.statue()
    local p = e and e:get_position()
    if p and Move.dist(ctx.pos, p) <= LABEL_RANGE or not e and Move.dist(ctx.pos, STAND) <= LABEL_RANGE then
        here.near = here.near or ctx.now
        if e then
            Move.reset()
            here.started = Rite.start(true)
            if not here.started then return failed(ctx, tostring(Rite.note)) end
            return Rite.note
        end
        if ctx.now - here.near > LABEL_WAIT_MS then return failed(ctx, "the statue does not offer to attach the head") end
        return "waiting for the statue"
    end
    here.near = nil
    local st, why = Move.to(ctx, p or STAND, "king_statue", { near = 12 })
    if st == "fail" or ctx.now - here.since > WALK_MS then return failed(ctx, "no way to the statue (" .. tostring(why or st) .. ")") end
    return "walking to the statue"
end

local function leave(ctx)
    here.leave = here.leave or ctx.now
    local waited = ctx.now - here.leave
    if waited < COMMAND_MS then
        local best, bd = nil, math.huge
        for _, e in ipairs(Act.portals(250)) do
            local p = e:is_targetable() ~= false and Act.player_portal(tostring(e:get_path() or "")) and Act.position(e)
            local d = p and Move.dist(ctx.pos, p) or math.huge
            if d < bd then best, bd = e, d end
        end
        if best then
            Act.interact(ctx, best, "king_home", { retry_ms = 1500, force = true })
            return "going back to the hideout"
        end
        if waited > PORTAL_MS then Act.open_portal(ctx.now, ctx.cfg.movement.portal_key) end
        return "waiting for a portal home"
    end
    if Act.every("king_leave", 4000, ctx.now) then
        local ok, why = core.chat.command("hideout", nil, { direct = true })
        if not ok then ctx.log_once("king_leave", "Bot: /hideout refused: " .. tostring(why)) end
    end
    return "going back to the hideout"
end

function T.tick(ctx)
    if here.leave then return leave(ctx) end
    if here.again and ctx.now < here.again then return "trying the head again" end
    if here.started then return attach(ctx) end
    if Rite.heads() == 0 then return leave(ctx) end
    local over = T.want or King.over(ctx.now)
    if over == "wait" then return "reading the path of the Head of the King" end
    if over then return attach(ctx) end
    return leave(ctx)
end

return T
