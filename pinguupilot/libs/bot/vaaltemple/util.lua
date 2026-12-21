local Data = require("bot.vaaltemple.data")

local U = {}

U.HUBS = { IncursionHubEndgame = true, IncursionHub = true }
U.TEMPLES = { IncursionTemple = true, IncursionTemplePresent = true }

local cache = { at = nil, t = nil, why = nil }

function U.temple(now)
    if cache.at == now then return cache.t, cache.why end
    local ok, t, why = pcall(core.incursion.get_temple)
    if not ok then t, why = nil, tostring(t) end
    cache = { at = now, t = t, why = why }
    return t, why
end

function U.invalidate()
    cache.at = nil
end

function U.area_id(ctx)
    local ok, id = pcall(ctx.area.get_id, ctx.area)
    return ok and tostring(id or "") or ""
end

function U.is_hub(ctx)
    return U.HUBS[U.area_id(ctx)] == true
end

function U.is_temple(ctx)
    return U.TEMPLES[U.area_id(ctx)] == true
end

function U.window_open()
    local ok, v = pcall(core.incursion.is_open)
    return ok and v == true
end

function U.open_window(ctx)
    if U.window_open() then return true end
    if ctx.act.every("vt_window", 1000, ctx.now) then
        local ok, why = core.game_ui.open("incursion", { direct = true })
        if not ok then ctx.log_once("vt_window", "VaalTemple: temple window refused: " .. tostring(why)) end
    end
    return false
end

function U.close_window(ctx)
    if U.window_open() then ctx.act.close_panels(ctx.now) end
end

function U.entities(path, kind)
    local f = { path_contains = path }
    if kind then f.kind = kind end
    return core.object_manager.get_entities(f) or {}
end

function U.pos(e)
    local ok, p = pcall(e.get_position, e)
    return ok and p or nil
end

function U.targetable(e)
    local ok, v = pcall(e.is_targetable, e)
    return ok and v == true
end

function U.alive(e)
    local ok, v = pcall(e.is_alive, e)
    return ok and v == true
end

function U.hostile(e)
    local ok, v = pcall(e.is_hostile, e)
    return ok and v == true
end

function U.state_value(e, name)
    local ok, s = pcall(e.get_state_machine, e)
    if ok and type(s) == "table" then return tonumber(s[name]) end
    return nil
end

function U.closest_ever(e)
    local ok, d = pcall(e.get_closest_distance, e)
    return ok and tonumber(d) or math.huge
end

function U.dist(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

function U.tile_at(t, x, y)
    for _, tile in ipairs(t and t.tiles or {}) do
        if tile.x == x and tile.y == y then return tile end
    end
    return nil
end

function U.tile_room(t, x, y)
    local tile = U.tile_at(t, x, y)
    if not tile then return nil end
    local id = tile.room or (tile.room_row and Data.RoomsByIndex and Data.RoomsByIndex[tile.room_row] and Data.RoomsByIndex[tile.room_row].Id)
    if id == "Nothing" then return nil end
    return id
end

function U.tile_sig(t, x, y)
    local tile = U.tile_at(t, x, y)
    if not tile then return "none" end
    return table.concat({
        tostring(tile.flags), tostring(tile.destabilisation_prevented), tostring(tile.medallion_upgrade), tostring(tile.level),
    }, "|")
end

function U.hand_count(t)
    return Data.medallion_count(t)
end

function U.find_hand(t, medallion_id, room_id)
    for _, h in ipairs(t and t.hand or {}) do
        if h.medallion == medallion_id and (room_id == nil or (h.room or "Nothing") == room_id) then return h end
    end
    return nil
end

local geo = { area = nil, base = nil }

local function center(r)
    return { x = (r.min.x + r.max.x) / 2, y = (r.min.y + r.max.y) / 2 }
end

function U.room_bounds(x, y)
    local ok, r = pcall(core.incursion.get_room, { tile = { x = x, y = y } })
    if ok and type(r) == "table" and r.min and r.max then
        return { x = math.min(r.min.x, r.max.x), y = math.min(r.min.y, r.max.y) }, { x = math.max(r.min.x, r.max.x), y = math.max(r.min.y, r.max.y) }
    end
    local g = U.geometry()
    if not g then return nil end
    local c = { x = g.o.x + g.ex.x * x + g.ey.x * y, y = g.o.y + g.ex.y * x + g.ey.y * y }
    local hx = (math.abs(g.ex.x) + math.abs(g.ey.x)) / 2
    local hy = (math.abs(g.ex.y) + math.abs(g.ey.y)) / 2
    return { x = c.x - hx, y = c.y - hy }, { x = c.x + hx, y = c.y + hy }
end

function U.geometry_reset()
    geo = { area = nil, base = nil }
end

function U.geometry(area_key)
    if area_key and geo.area ~= area_key then geo = { area = area_key, base = nil } end
    if geo.base then return geo.base end
    local function c(x, y)
        local ok, r = pcall(core.incursion.get_room, { tile = { x = x, y = y } })
        if ok and type(r) == "table" and r.min and r.max then return center(r) end
        return nil
    end
    local o, ax, ay = c(0, 0), c(Data.GRID_WIDTH - 1, 0), c(0, Data.GRID_HEIGHT - 1)
    if not (o and ax and ay) then return nil end
    local n = Data.GRID_WIDTH - 1
    geo.base = {
        o = o,
        ex = { x = (ax.x - o.x) / n, y = (ax.y - o.y) / n },
        ey = { x = (ay.x - o.x) / n, y = (ay.y - o.y) / n },
    }
    return geo.base
end

function U.room_pos(cell)
    if not cell then return nil end
    local ok, r = pcall(core.incursion.get_room, { at = { x = math.floor(cell.x), y = math.floor(cell.y) } })
    if ok and type(r) == "table" and r.tile then return { x = r.tile.x, y = r.tile.y } end
    local g = U.geometry()
    if not g then return nil end
    local dx, dy = cell.x - g.o.x, cell.y - g.o.y
    local det = g.ex.x * g.ey.y - g.ey.x * g.ex.y
    if math.abs(det) < 1e-6 then return nil end
    local a = (dx * g.ey.y - g.ey.x * dy) / det
    local b = (g.ex.x * dy - dx * g.ex.y) / det
    return { x = math.floor(a + 0.5), y = math.floor(b + 0.5) }
end

function U.inside(p, b1, b2)
    return p and b1 and b2 and p.x >= b1.x and p.x <= b2.x and p.y >= b1.y and p.y <= b2.y
end

function U.flag(name)
    local ok, v = pcall(core.quests.is_flag_set, name)
    if not ok or type(v) ~= "boolean" then return nil end
    return v
end

function U.league_flag(name)
    local ok, v = pcall(core.quests.is_league_flag_set, name)
    return ok and v == true
end

function U.can_run_temple(now, min_crystals)
    local t = U.temple(now)
    if type(t) ~= "table" then return false end
    return t.temple_ready == true or (tonumber(t.crystals) or 0) >= (min_crystals or 6)
end

return U
