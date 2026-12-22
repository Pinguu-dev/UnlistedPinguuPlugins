local Stats = {}

local KEY = "bot_stats"
local KEEP = 200

local data = core.storage.get(KEY)
if type(data) ~= "table" or type(data.maps) ~= "table" then
    data = { maps = {}, total = { maps = 0, seconds = 0, kills = 0, loot = 0, value = 0, deaths = 0 } }
end

local brk = { next_at = nil, until_at = nil }

local function save()
    core.storage.set(KEY, data)
end

function Stats.data()
    return data
end

function Stats.reset()
    data = { maps = {}, total = { maps = 0, seconds = 0, kills = 0, loot = 0, value = 0, deaths = 0 } }
    save()
end

function Stats.add_map(m)
    local seconds = math.floor((core.get_update_time() - m.started) / 1000)
    if seconds >= 30 or m.exit_reason then
        data.last_left = { name = tostring(m.name), at = os.time() }
        save()
    end
    if seconds < 30 then return end
    local row = {
        name = tostring(m.name), seconds = seconds, kills = m.kills, rares = m.rare_kills, loot = m.loot,
        value = math.floor((m.value or 0) * 100) / 100, deaths = m.deaths, reason = m.exit_reason, at = os.time(),
    }
    table.insert(data.maps, 1, row)
    while #data.maps > KEEP do table.remove(data.maps) end
    local t = data.total
    t.maps = t.maps + 1
    t.seconds = t.seconds + seconds
    t.kills = t.kills + (m.kills or 0)
    t.loot = t.loot + (m.loot or 0)
    t.value = t.value + (m.value or 0)
    save()
end

function Stats.add_death()
    data.total.deaths = data.total.deaths + 1
    save()
end

local function next_break(cfg, now)
    local b = cfg.breaks
    local jitter = 1 + ((math.random() * 2 - 1) * (b.jitter or 0) / 100)
    return now + b.play_minutes * 60000 * jitter
end

function Stats.session_start(cfg, now)
    brk.next_at = next_break(cfg, now)
    brk.until_at = nil
end

function Stats.break_due(cfg, now)
    if not cfg.breaks.enabled or not brk.next_at or now < brk.next_at then return false end
    local b = cfg.breaks
    local jitter = 1 + ((math.random() * 2 - 1) * (b.jitter or 0) / 100)
    brk.until_at = now + b.break_minutes * 60000 * jitter
    return true
end

function Stats.break_left(now)
    if not brk.until_at then return 0 end
    return brk.until_at - now
end

function Stats.break_done(cfg, now)
    brk.until_at = nil
    brk.next_at = next_break(cfg, now)
end

function Stats.next_break_in(now)
    if not brk.next_at then return nil end
    return brk.next_at - now
end

function Stats.per_hour()
    local maps, seconds, value = 0, 0, 0
    for _, r in ipairs(data.maps) do
        if (r.seconds or 0) >= 30 then
            maps, seconds, value = maps + 1, seconds + r.seconds, value + (r.value or 0)
        end
    end
    if seconds <= 0 then return 0, 0 end
    local h = seconds / 3600
    return maps / h, value / h
end

return Stats
