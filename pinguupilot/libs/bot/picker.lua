local Store = require("bot.store")
local Move = require("bot.move")
local Loot = require("bot.modules.loot")

local P = { count = 0, status = "off", recent = {} }

local SCAN_MS = 150
local RETRY_MS = 600
local MAX_SENDS = 5
local GIVE_UP_MS = 15000
local WALKED_OFF = 4
local WALKED_OFF_MS = 3000
local CLOSE = 5
local DROP_MS = 2500
local DROP_RANGE = 25
local PICKED_MS = 3000
local RECENT_MAX = 5

local st = nil
local key_prev = false

local function fresh()
    return { at = -math.huge, tried = {}, skip = {}, known = {}, cursor_at = -math.huge }
end

st = fresh()

function P.on_area()
    st = fresh()
end

function P.poll_key(focused)
    local mc = Store.module("loot")
    local vk = mc.auto_key or 0
    local down = focused and vk ~= 0 and core.input.is_key_down(vk)
    if down and not key_prev then
        mc.auto_pick = mc.auto_pick ~= true
        Store.touch()
        core.log("Auto pickup " .. (mc.auto_pick and "on" or "off"))
    end
    key_prev = down
end

local function dropped_by_me(id, d, now)
    if st.known[id] == nil then st.known[id] = now - st.cursor_at < DROP_MS and d <= DROP_RANGE and "mine" or "ground" end
    return st.known[id] == "mine"
end

local function player_busy(me, interrupt)
    local a = me:get_action_state()
    if not a or a.stunned or a.dead then return true end
    if a.attacking and not interrupt then return true end
    return a.busy == true and tostring(a.action or ""):lower():find("roll", 1, true) ~= nil
end

local function check_picked(now)
    for id, t in pairs(st.tried) do
        local e = core.object_manager.get_entity(id)
        if not e or e:get_kind() ~= "item" then
            if now - t.sent_at < PICKED_MS then
                P.count += 1
                table.insert(P.recent, 1, { name = t.name, at = os.time() })
                P.recent[RECENT_MAX + 1] = nil
                core.log("Auto pickup: picked up " .. t.name)
            end
            st.tried[id] = nil
        end
    end
end

local function straight_way(from, to)
    local r = core.nav.raycast(from, to, { layer = "walk" })
    return r ~= nil and r.blocked == false
end

local function find_item(pos, mc, now)
    local best, bd, full = nil, math.huge, false
    local range = mc.auto_range or 18
    for _, e in ipairs(core.object_manager.get_entities({ kind = "item", max_distance = math.max(range, DROP_RANGE) }) or {}) do
        local id, p = e:get_id(), e:get_position()
        if id and p then
            local d = Move.dist(pos, p)
            local mine = dropped_by_me(id, d, now)
            if not mine and d <= range and d < bd and now >= (st.skip[id] or 0) then
                local v = Loot.pickable(e, id, mc)
                if v and not v.gold then
                    if not Loot.fits(v.item) then
                        full = true
                    elseif d <= CLOSE or straight_way(pos, p) then
                        best, bd = { entity = e, id = id, name = v.name, d = d }, d
                    end
                end
            end
        end
    end
    return best, full
end

local function send(item, now)
    local ctx, why = core.combat.get_context()
    if not ctx then return false, why end
    local r, refused = core.combat.interact(item.entity, ctx, { queued = true })
    if not r then return false, refused end
    Move.track(r.ticket, "pickup")
    if r.instance_id then core.combat.release_skill(r.instance_id, { queued = true }) end
    local t = st.tried[item.id]
    if not t then
        t = { sends = 0, from = item.d, name = item.name }
        st.tried[item.id] = t
    end
    t.sends += 1
    t.sent_at = now
    return true
end

function P.tick(now, focused)
    local mc = Store.module("loot")
    P.poll_key(focused)
    if not mc.auto_pick then
        P.status = "off"
        return
    end
    local me = core.object_manager.get_local_player()
    local area = core.object_manager.get_current_area()
    if not me or not me:is_valid() or not me:is_alive() or not area then return end
    if area:is_town() or area:is_hideout() then
        P.status = "waiting for a map"
        return
    end
    local cursor = core.cursor.get()
    if cursor and cursor.empty == false then st.cursor_at = now end
    if now - st.at < SCAN_MS or player_busy(me, mc.auto_attack) then return end
    st.at = now
    check_picked(now)
    local pos = me:get_position()
    if not pos then return end
    local item, full = find_item(pos, mc, now)
    if not item then
        P.status = full and "inventory full" or "on"
        return
    end
    if not focused then return end
    local t = st.tried[item.id]
    if t then
        if now - t.sent_at < RETRY_MS then return end
        if item.d > t.from + WALKED_OFF then
            st.skip[item.id] = now + WALKED_OFF_MS
            st.tried[item.id] = nil
            return
        end
        if t.sends >= MAX_SENDS then
            st.skip[item.id] = now + GIVE_UP_MS
            st.tried[item.id] = nil
            core.log("Auto pickup: cannot get " .. item.name .. ", trying again later")
            return
        end
    end
    local ok, why = send(item, now)
    P.status = ok and "picking up " .. item.name or "paused: " .. tostring(why)
end

return P
