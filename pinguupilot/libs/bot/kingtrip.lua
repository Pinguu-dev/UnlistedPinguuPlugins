local King = require("bot.king")
local Rite = require("bot.rite")
local Scan = require("bot.ritescan")
local Move = require("bot.move")
local Act = require("bot.act")

local T = { finished = false }

local AREA = King.AREA
local HUB_KEY = "AtlasLeagueRitualHub"
local STAND = { x = 483, y = 281 }
local LABEL_RANGE, STAND_RANGE = 30, 6
local LABEL_WAIT_MS, WALK_MS, AGAIN_MS = 10000, 60000, 3000
local PORTAL_MS, COMMAND_MS, LEAVE_MS, BAG_MS = 10000, 25000, 180000, 3000
local MAX_FAILS = 2
local NONE_MS = 3000
local NEVER = { map = true, unique = true, gem = true, currency = true, essence = true, delirium = true }

local fails = 0
local here = {}
local hub = nil
local none = nil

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
    King.rest(0)
    T.want, T.finished, fails, here, none = nil, false, 0, {}, nil
end

function T.stop()
    if Rite.auto then Rite.stop("Stopped") end
    if Scan.auto then Scan.cancel() end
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

local function records(filter)
    local out = {}
    for _, t in ipairs(core.stash.get_tabs() or {}) do
        if not t.is_folder and t.record ~= nil and t.supported ~= false and filter(t) then out[#out + 1] = { record = t.record } end
    end
    return out
end

local function can_hold(t)
    return not NEVER[tostring(t.type):lower()]
end

local function likely(t)
    local kind = tostring(t.type or ""):lower()
    return kind:find("fragment", 1, true) ~= nil or kind:find("ritual", 1, true) ~= nil
end

function T.fetch(ctx, D)
    if not Rite.asked() then
        T.finished = true
        return "fail", "Choose at least one bonus for the path of the Head of the King"
    end
    if Rite.heads() > 0 then return nil end
    local open, note = D.open_stash(ctx)
    if not open then return "running", note end
    local all = records(can_hold)
    if #all == 0 then return "running", "reading the stash tabs" end
    local wanted = {}
    for _, name in ipairs(D.list_of(King.settings().rite_tabs)) do wanted[tostring(name):lower()] = true end
    local chosen = records(function(t) return wanted[tostring(t.name):lower()] == true end)
    if #chosen == 0 and next(wanted) then ctx.log_once("king tabs", "Bot: stash tab " .. King.settings().rite_tabs .. " is not there, looking for a Head of the King in every tab") end
    for _, tabs in ipairs(#chosen > 0 and { chosen } or { records(likely), all }) do
        local s, r, why = find_head(ctx, D, tabs)
        if r then return r, why end
        if s then
            none = nil
            if not ctx.act.has_room(s.row.w, s.row.h) then return "fail", "no room in the bag for a Head of the King" end
            if ctx.act.every("king_head_withdraw", 900, ctx.now) then
                local res, refused = D.withdraw_from(s.row, s.tab)
                if not res then ctx.log_once("king head", "Bot: taking the Head of the King: " .. tostring(refused)) end
            end
            return "running", "taking a Head of the King from " .. D.tab_label(s.tab)
        end
    end
    none = none or ctx.now
    if ctx.now - none < NONE_MS then return "running", "looking for a Head of the King once more" end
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
    local r, why = core.endgame.load_tiles(hub)
    if not r and Act.every("king_tiles_log", 5000, core.get_update_time()) then core.log("Bot: loading Caer Tarth on the Atlas refused: " .. tostring(why)) end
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

local function poor(ctx, best)
    local s = King.settings()
    local found = best and string.format("the best path is only worth about %.2f Divine, you want %.2f", best.value, s.rite_min_value) or "no path was found"
    T.want, fails = nil, 0
    if s.rite_low == King.LOW_STOP then
        T.finished = true
        ctx.bot.stop("Head of the King: " .. found .. ", the head is kept", true)
        return found
    end
    King.rest(math.max(1, tonumber(s.rite_low_maps) or 5))
    ctx.event("Head of the King: " .. found .. ", running " .. select(2, King.resting()) .. " Ritual maps before looking again")
    here = { leave = ctx.now }
    return found
end

local function take_best(ctx)
    local s = King.settings()
    local r = here.list[here.at]
    if not r or r.value < (tonumber(s.rite_min_value) or 0) and s.rite_low ~= King.LOW_BEST then return poor(ctx, r or here.list[1]) end
    here.started = Rite.take(r, true)
    if not here.started then return failed(ctx, tostring(Rite.note)) end
    return Rite.note
end

local function compare(ctx)
    if not here.scan then
        here.scan = Scan.start(true)
        if not here.scan then return failed(ctx, tostring(Scan.note)) end
        return Scan.note
    end
    if Scan.active then return Scan.note end
    here.scan = nil
    if not Scan.done then return failed(ctx, tostring(Scan.note)) end
    here.list, here.at = table.clone(Scan.results), 1
    return take_best(ctx)
end

local function attach(ctx)
    if here.scan then return compare(ctx) end
    if here.started then
        here.started = nil
        if Rite.result then
            fails, T.want = 0, nil
            here = { leave = ctx.now }
            ctx.event("Head of the King: " .. tostring(Rite.note))
            return "the path is set"
        end
        if Rite.changed and here.list and here.at < #here.list then
            here.at += 1
            return take_best(ctx)
        end
        return failed(ctx, tostring(Rite.note))
    end
    if Rite.active then return Rite.note end
    here.since = here.since or ctx.now
    local e = Rite.statue()
    local p = e and e:get_position()
    if p and Move.dist(ctx.pos, p) <= LABEL_RANGE or not e and Move.dist(ctx.pos, STAND) <= STAND_RANGE then
        here.near = here.near or ctx.now
        if e then
            Move.reset()
            if King.by_value() then return compare(ctx) end
            here.started = Rite.start(true)
            if not here.started then return failed(ctx, tostring(Rite.note)) end
            return Rite.note
        end
        if ctx.now - here.near > LABEL_WAIT_MS then return failed(ctx, "the statue does not offer to attach the head") end
        return "waiting for the statue"
    end
    here.near = nil
    local st, why = Move.to(ctx, p or STAND, "king_statue", { near = p and 12 or 4 })
    if st == "fail" or ctx.now - here.since > WALK_MS then return failed(ctx, "no way to the statue (" .. tostring(why or st) .. ")") end
    return "walking to the statue"
end

local function leave(ctx)
    here.leave = here.leave or ctx.now
    local waited = ctx.now - here.leave
    if waited > LEAVE_MS then
        ctx.bot.stop("Head of the King: no way out of Caer Tarth")
        return "no way out of Caer Tarth"
    end
    local best, bd = nil, math.huge
    for _, e in ipairs(Act.portals(250)) do
        local p = e:is_targetable() ~= false and Act.player_portal(tostring(e:get_path() or "")) and Act.position(e)
        local d = p and Move.dist(ctx.pos, p) or math.huge
        if d < bd then best, bd = e, d end
    end
    if waited > COMMAND_MS and Act.every("king_leave", 20000, ctx.now) then
        local ok, why = core.chat.command("hideout", nil, { direct = true })
        if not ok then ctx.log_once("king_leave", "Bot: /hideout refused: " .. tostring(why)) end
    end
    if best then
        Act.interact(ctx, best, "king_home", { retry_ms = 1500, force = true })
        return "going back to the hideout"
    end
    if waited > PORTAL_MS then Act.open_portal(ctx.now, ctx.cfg.movement.portal_key) end
    return "waiting for a portal home"
end

function T.tick(ctx)
    if here.leave then return leave(ctx) end
    if here.again and ctx.now < here.again then return "trying the head again" end
    if here.started or here.scan then return attach(ctx) end
    if Rite.heads() == 0 then
        here.none = here.none or ctx.now
        if ctx.now - here.none < BAG_MS then return "looking for a head in the bag" end
        return leave(ctx)
    end
    here.none = nil
    local over = T.want or King.over(ctx.now)
    if over == "wait" then return "reading the path of the Head of the King" end
    if over and not King.resting() then return attach(ctx) end
    return leave(ctx)
end

return T
