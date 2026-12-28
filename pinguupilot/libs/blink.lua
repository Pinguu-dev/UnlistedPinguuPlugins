local Blink = { FLAG = 0x0404 }

local RESERVATION = "blink_reservation"
local CHECK_MS, RANGE_MS = 1000, 10000
local DEFAULT_RANGE = 50

Blink.IDS = { blink = true, sand_blink = true, [RESERVATION] = true }

local state = { at = -math.huge, on = false, sand = false }
local range = { key = nil, at = -math.huge, value = DEFAULT_RANGE }

local function stat(me, name)
    local ok, v = pcall(me.get_stat, me, name)
    return ok and type(v) == "number" and v or 0
end

function Blink.replaces()
    local now = core.get_update_time()
    if now - state.at < CHECK_MS then return state.on end
    state.at, state.on, state.sand = now, false, false
    local me = core.object_manager.get_local_player()
    if not me then return false end
    state.sand = stat(me, "unique_blink_sand") > 0
    state.on = stat(me, "dodge_roll_is_replaced_by_blink") > 0
    if not state.on then
        local ok, has = pcall(me.has_buff, me, RESERVATION)
        state.on = ok and has == true
    end
    return state.on
end

local function ready(row)
    return row.can_use ~= false and ((row.uses_left or 0) > 0 or (row.cooldown_ms or 0) <= 0)
end

local function key_of(row)
    return row.skill_key or row.instance_id
end

local function pick()
    local best, score = nil, -1
    local first = state.sand and "sand_blink" or "blink"
    for _, row in ipairs(require("snapshot").skills() or {}) do
        if (row.id == "blink" or row.id == "sand_blink") and key_of(row) then
            local sc = (row.id == first and 2 or 0) + (ready(row) and 1 or 0)
            if sc > score then best, score = row, sc end
        end
    end
    return best
end

function Blink.range(key)
    local now = core.get_update_time()
    if range.key == key and now - range.at < RANGE_MS then return range.value end
    local v = tonumber(require("poe").read_stat(core.skill_book.get_skill_stats(key), "blink_travel_distance")) or 0
    range.key, range.at, range.value = key, now, v > 0 and v or DEFAULT_RANGE
    return range.value
end

function Blink.ready()
    if not Blink.replaces() then return nil end
    local row = pick()
    if not row or not ready(row) then return nil end
    local key = key_of(row)
    return { key = key, range = Blink.range(key) }
end

function Blink.land(from, toward, length)
    local dx, dy = toward.x - from.x, toward.y - from.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.5 then return nil end
    local to = { x = math.floor(from.x + dx / len * length + 0.5), y = math.floor(from.y + dy / len * length + 0.5) }
    local ok, ray = pcall(core.nav.raycast, { x = from.x, y = from.y }, to, { layer = "projectile" })
    if not ok or type(ray) ~= "table" then return nil end
    if ray.blocked then
        if not ray.hit then return nil end
        to = { x = ray.hit.x, y = ray.hit.y }
    end
    local okR, reach = pcall(core.nav.is_reachable, to)
    return okR and reach == true and to or nil
end

function Blink.item(item, handler)
    if item.id ~= RESERVATION or not handler.castsBlink then return item end
    pick()
    return setmetatable({}, {
        __index = function(_, k)
            if k == "id" then return state.sand and "sand_blink" or "blink" end
            return item[k]
        end,
        __newindex = item,
    })
end

return Blink
