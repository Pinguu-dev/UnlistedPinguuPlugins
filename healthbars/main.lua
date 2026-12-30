local STYLES = { "Sharp", "Classic" }

local cfg = {
    enabled = true,
    style = "Sharp",
    slim_small = true,
    buff_icons = true,
    max_distance = 70,
    show_normal = true,
    show_magic = true,
    show_rare = true,
    show_unique = true,
    hide_full = false,
    bar_width = 150,
    bar_height = 21,
    y_offset = 12,
    text_size = 17,
    show_name = true,
    show_level = true,
    show_numbers = true,
    show_ward = true,
    show_immune = true,
    show_percent = true,
    show_tags = true,
    show_debuffs = true,
    show_monster_buffs = true,
    mark_mine = true,
    show_cast = true,
    glass = true,
    glow = true,
    body_glow = true,
    body_edge = true,
    body_glow_size = 24,
    fade_far = true,
    scale_by_rarity = true,
    detail_budget = 24,
    max_buffs = 3,
    show_meters = true,
    show_impact = true,
    show_buff_time = true,
    show_damage = true,
    boss_bar = true,
    boss_y = 150,
}

local RARITY = {
    normal  = { tint = { 196, 200, 208, 255 }, scale = 0.80, rank = 1, label = "Normal" },
    magic   = { tint = { 110, 160, 255, 255 }, scale = 0.95, rank = 2, label = "Magic" },
    rare    = { tint = { 240, 210, 100, 255 }, scale = 1.12, rank = 3, label = "Rare" },
    unique  = { tint = { 225, 140, 70, 255 },  scale = 1.30, rank = 4, label = "Unique" },
}

local LIFE_HI = { 104, 206, 122, 255 }
local LIFE_MID = { 226, 190, 86, 255 }
local LIFE_LO = { 214, 78, 78, 255 }
local ES_COLOR = { 128, 196, 255, 255 }
local WARD_COLOR = { 48, 122, 255, 255 }
local WARD_CHIP = { 120, 172, 255, 255 }
local TRACK = { 14, 16, 20, 205 }
local INK = { 236, 238, 243, 255 }
local SHADOW = { 0, 0, 0, 190 }

local TAG_BADGES = {
    proximity_shield   = { "PROX", { 150, 190, 255, 255 } },
    cannot_die         = { "NODIE", { 255, 120, 120, 255 } },
    explodes_on_death  = { "BOOM", { 255, 150, 70, 255 } },
    detonates_corpses  = { "DETON", { 255, 150, 70, 255 } },
    volatile           = { "VOLAT", { 255, 150, 70, 255 } },
    reflects_ailments  = { "REFL", { 230, 130, 230, 255 } },
    reflects_curses    = { "REFL", { 230, 130, 230, 255 } },
    hexproof           = { "HEXPF", { 190, 160, 240, 255 } },
    curse_immune       = { "NOCRS", { 190, 160, 240, 255 } },
    elemental_equilibrium = { "EE", { 255, 200, 120, 255 } },
    cycling_resistance = { "CYCRES", { 160, 220, 220, 255 } },
    spell_resistant    = { "SPLRES", { 160, 220, 220, 255 } },
    physical_damage_reduction = { "PDR", { 190, 190, 200, 255 } },
    aura               = { "AURA", { 255, 215, 140, 255 } },
    shares_damage_with_pack = { "SHARE", { 200, 180, 255, 255 } },
    ally_guard         = { "GUARD", { 200, 180, 255, 255 } },
    revives            = { "REVIVE", { 255, 180, 180, 255 } },
    spawns_on_death    = { "SPAWN", { 255, 170, 90, 255 } },
    empowers_on_death  = { "EMPOW", { 255, 170, 90, 255 } },
    regenerates_life   = { "REGEN", { 140, 230, 150, 255 } },
    extra_life         = { "+LIFE", { 140, 230, 150, 255 } },
    fast               = { "FAST", { 150, 230, 255, 255 } },
    evasive            = { "EVADE", { 180, 230, 200, 255 } },
    blocks             = { "BLOCK", { 200, 210, 230, 255 } },
    drains_flasks      = { "FLASK", { 255, 160, 200, 255 } },
    limits_recovery    = { "NOHEAL", { 255, 160, 200, 255 } },
    always_crit        = { "CRIT", { 255, 130, 130, 255 } },
    corrupted_blood    = { "CBLOOD", { 220, 90, 90, 255 } },
    stealth            = { "STLTH", { 170, 170, 190, 255 } },
    imprisons          = { "PRISON", { 170, 210, 255, 255 } },
    summons            = { "SUMMON", { 220, 190, 255, 255 } },
}

local TAG_ORDER = {
    "cannot_die", "proximity_shield", "explodes_on_death",
    "detonates_corpses", "volatile", "revives", "spawns_on_death", "empowers_on_death",
    "reflects_ailments", "reflects_curses", "elemental_equilibrium", "always_crit",
    "corrupted_blood", "drains_flasks", "limits_recovery", "aura", "shares_damage_with_pack",
    "ally_guard", "imprisons", "summons", "hexproof", "curse_immune", "cycling_resistance",
    "spell_resistant", "physical_damage_reduction", "blocks", "evasive", "regenerates_life",
    "extra_life", "fast", "stealth",
}

local FLASH_MS = 160
local FLASH_GAP_MS = 250
local FLASH_DROP = 0.015
local LOW_LIFE = 0.2
local SHARP_HI = { 58, 208, 112, 255 }
local SHARP_MID = { 255, 176, 46, 255 }
local SHARP_LO = { 240, 58, 70, 255 }
local CAST_COLOR = { 255, 186, 92, 255 }
local WHITE = { 255, 255, 255, 255 }
local IMMUNE_FILL = { 128, 136, 152, 255 }
local IMMUNE_STRIPE = { 62, 67, 78, 255 }
local IMMUNE_TEXT = "IMMUNE"
local IMMUNE_READ_MS = 150
local THREAT_READS = 3
local THREAT_RETRY_MS = 500
local BUFF_READS = 4
local BUFF_READ_MS = 120
local ICON_RETRY_MS = 1000
local RARITY_READ_MS = 500
local BOSS_READ_MS = 250
local MAX_BOSS_BARS = 2
local HIT_GAP_MS = 400
local HIT_BURST_MS = 1200
local HIT_SHOW_MS = 900
local HIT_STALE_MS = 500
local HIT_COLOR = { 255, 226, 150, 255 }
local METERS = {
    { "stun", { 190, 150, 255, 255 } },
    { "freeze", { 130, 220, 255, 255 } },
    { "electrocute", { 255, 232, 90, 255 } },
    { "pin", { 120, 220, 170, 255 } },
}

local immune_cache = {}
local info_cache = {}
local buff_cache = {}
local buff_icon = {}
local icon_retry = {}
local hits = {}
local bosses = {}
local bosses_at = -math.huge
local missing_icon = {}
local still = false
local trails = {}
local CONFIG_VERSION = 5
local stats = { drawn = 0, scanned = 0 }
local known_icons = nil

local function icon(name)
    if known_icons == nil then
        known_icons = {}
        local list = core.ui.icons()
        if type(list) == "table" then
            for _, n in ipairs(list) do known_icons[n] = true end
        end
    end
    if known_icons[name] then return name end
    return nil
end

local function save()
    core.storage.set("config", cfg)
    core.storage.set("config_version", CONFIG_VERSION)
end

local function load()
    if core.storage.get("config_version") ~= CONFIG_VERSION then return end
    local data = core.storage.get("config")
    if type(data) ~= "table" then return end
    for k, v in pairs(cfg) do
        local value = data[k]
        if type(value) == type(v) then cfg[k] = value end
    end
end

local function with_alpha(color, alpha)
    return { color[1], color[2], color[3], (color[4] or 255) * alpha }
end

local function lerp(a, b, t)
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    return {
        a[1] + (b[1] - a[1]) * t,
        a[2] + (b[2] - a[2]) * t,
        a[3] + (b[3] - a[3]) * t,
        (a[4] or 255) + ((b[4] or 255) - (a[4] or 255)) * t,
    }
end

local function life_color(fraction)
    if fraction > 0.5 then
        return lerp(LIFE_MID, LIFE_HI, (fraction - 0.5) * 2)
    end
    return lerp(LIFE_LO, LIFE_MID, fraction * 2)
end

local function short_number(n)
    if n >= 1000000 then return string.format("%.1fM", n / 1000000) end
    if n >= 1000 then return string.format("%.1fk", n / 1000) end
    return string.format("%d", n)
end

local function rarity_wanted(rarity)
    if rarity == "normal" then return cfg.show_normal end
    if rarity == "magic" then return cfg.show_magic end
    if rarity == "rare" then return cfg.show_rare end
    if rarity == "unique" then return cfg.show_unique end
    return true
end

local function info_of(id)
    local info = info_cache[id]
    if not info then
        info = { tags = {}, boss = false, threat_at = -math.huge, name_at = -math.huge, rarity_at = -math.huge }
        info_cache[id] = info
    end
    return info
end

local function read_name(entity, info, now)
    if info.name or now < info.name_at then return end
    info.name = entity:get_name()
    info.name_at = now + THREAT_RETRY_MS
end

local function read_threat(entity, info, now)
    info.threat_at = now + THREAT_RETRY_MS
    local threat = entity:get_threat()
    if threat then
        info.known = true
        info.level = threat.level
        info.boss = threat.boss == true
        if type(threat.has) == "table" then
            for _, tag in ipairs(TAG_ORDER) do
                if threat.has[tag] then
                    info.tags[#info.tags + 1] = tag
                end
            end
        end
    end
end

local BUFF_KINDS = {
    { 1, { 255, 140, 70, 255 }, { "ignit", "burn" } },
    { 1, { 255, 222, 90, 255 }, { "shock", "electrocut" } },
    { 1, { 130, 200, 255, 255 }, { "chill", "frozen", "freez" } },
    { 1, { 140, 220, 110, 255 }, { "poison" } },
    { 1, { 235, 80, 80, 255 }, { "bleed", "corrupted blood" } },
    { 1, { 180, 180, 195, 255 }, { "blind", "maim", "hinder", "intimidat" } },
    { 2, { 200, 150, 255, 255 }, {
        "flammability", "frostbite", "conductivity", "vulnerability", "enfeeble",
        "temporal chains", "despair", "elemental weakness", "punishment", "curse", "mark",
    } },
}

local DEBUFF_OTHER = { 3, { 235, 125, 125, 255 } }
local BUFF_COLOR = { 226, 198, 138, 255 }

local function debuff_kind(name)
    local lower = name:lower()
    for _, kind in ipairs(BUFF_KINDS) do
        for _, key in ipairs(kind[3]) do
            if lower:find(key, 1, true) then return kind[1], kind[2] end
        end
    end
    return DEBUFF_OTHER[1], DEBUFF_OTHER[2]
end

local function label_of(name, charges, show_count)
    if show_count ~= false and charges and charges > 1 and charges <= 99 then
        return name .. " " .. charges
    end
    return name
end

local function trim(list)
    while #list > cfg.max_buffs do
        table.remove(list)
    end
    return list
end

local function icon_of(entity, name, now)
    if not cfg.buff_icons or cfg.style ~= "Sharp" or not name then return nil end
    if buff_icon[name] == nil and now >= (icon_retry[name] or -math.huge) then
        icon_retry[name] = now + ICON_RETRY_MS
        for _, b in ipairs(entity:get_buffs() or {}) do
            local path = b.buff_visual_dds
            buff_icon[b.name] = type(path) == "string" and path ~= "" and path or false
        end
    end
    local path = buff_icon[name]
    if path and not missing_icon[path] then return path end
    return nil
end

local function set_timer(entry, b, now)
    local left, max = b.time_left, b.time_max
    if not left or not max or max <= 0 or max > 3600 or left <= 0 then return end
    local ends = now + left * 1000
    if not entry.ends or ends > entry.ends then entry.ends, entry.span = ends, max * 1000 end
end

local function time_share(c, now)
    if not cfg.show_buff_time or not c.ends then return nil end
    return math.max(0, math.min(1, (c.ends - now) / c.span))
end

local function read_meters(entity)
    local stun = entity:get_stun()
    if not stun then return nil end
    local list = {}
    for _, meter in ipairs(METERS) do
        local data = meter[1] == "stun" and stun or stun[meter[1]]
        if data and (data.max or 0) > 0 and (data.current or 0) > 0 then
            list[#list + 1] = { color = meter[2], fraction = math.min(data.current / data.max, 1), primed = data.primed == true }
        end
    end
    return list
end

local function collect_buffs(entity, now)
    local debuffs, buffs = {}, {}
    local seen = {}

    local details = entity:get_buff_details()
    if type(details) == "table" then
        for _, b in ipairs(details) do
            local name = b.display_name
            if not b.invisible and type(name) == "string" and name ~= "" and seen[name] then
                set_timer(seen[name], b, now)
            elseif not b.invisible and type(name) == "string" and name ~= "" then
                local label = label_of(name, b.charges, b.show_count)
                local entry = {}
                if b.debuff then
                    if cfg.show_debuffs then
                        local rank, color = debuff_kind(name)
                        local mine = b.from_you == true
                        entry = { label, color, rank = mine and rank - 0.5 or rank, mine = mine, icon = icon_of(entity, b.name, now), count = b.show_count ~= false and b.charges or nil }
                        debuffs[#debuffs + 1] = entry
                    end
                elseif cfg.show_monster_buffs then
                    entry = { label, BUFF_COLOR, rank = 0, mine = false, icon = icon_of(entity, b.name, now), count = b.show_count ~= false and b.charges or nil }
                    buffs[#buffs + 1] = entry
                end
                seen[name] = entry
                set_timer(entry, b, now)
            end
        end
    else
        local plain = entity:get_buffs()
        if type(plain) == "table" and cfg.show_monster_buffs then
            for _, b in ipairs(plain) do
                local name = b.display_name
                if not b.removed and type(name) == "string" and name ~= ""
                    and not name:find("_", 1, true) and not seen[name] then
                    seen[name] = true
                    buffs[#buffs + 1] = { label_of(name, b.charges, nil), BUFF_COLOR, rank = 0, mine = false }
                end
            end
        end
    end

    table.sort(debuffs, function(x, y) return x.rank < y.rank end)
    return trim(debuffs), trim(buffs)
end

local function draw_badge(p, x, y, text, color, size, alpha, strong)
    local tw = p:measure(text, { size = size, font = "semibold" })
    local w = tw + size * 0.9
    local h = size + size * 0.55
    local fill = strong and 0.62 or 0.16
    p:rect(x, y, w, h, {
        color = { color[1] * fill, color[2] * fill, color[3] * fill, 230 * alpha },
        rounding = h * 0.5,
        border = with_alpha(strong and { 255, 255, 255, 255 } or color, (strong and 0.7 or 0.8) * alpha),
        border_width = 1,
    })
    p:text(x + w * 0.5, y + (h - size) * 0.5 - 1, text, {
        size = size,
        font = "semibold",
        color = strong and with_alpha({ 255, 255, 255, 255 }, alpha) or with_alpha(color, alpha),
        align = "center",
    })
    return w, h
end

local function head_point(entity)
    local mid = entity:get_world_position()
    if not mid then return nil end
    local ground = entity:get_ground_position()
    local top_z
    if ground and ground.z and ground.z > mid.z then
        top_z = mid.z - (ground.z - mid.z) * 1.08
    else
        top_z = mid.z - 140
    end
    return mid.x, mid.y, top_z
end

local function trail_of(id, fraction, now)
    local t = trails[id]
    if not t then
        t = { value = fraction, hold = 0, last = now, seen = fraction, flash_at = -math.huge }
        trails[id] = t
        return t.value, 0
    end
    if t.seen - fraction >= FLASH_DROP and now - t.flash_at > FLASH_GAP_MS then t.flash_at = now end
    t.seen = fraction
    if fraction >= t.value then
        t.value = fraction
        t.hold = 0
    else
        if t.hold == 0 then t.hold = now + 380 end
        if now > t.hold then
            local dt = (now - (t.last or now)) / 1000
            t.value = math.max(fraction, t.value - dt * 0.9)
        end
    end
    t.last = now
    return t.value, math.max(0, 1 - (now - t.flash_at) / FLASH_MS)
end

local function draw_name(p, s)
    local name = s.info.name
    if not cfg.show_name or not name then return end
    local ts, style, alpha = s.ts, s.style, s.alpha
    local nw, nh = p:measure(name, { size = ts, font = "semibold" })
    local lvl_text = (cfg.show_level and s.info.level) and tostring(s.info.level) or nil
    local lvl_w = 0
    local gap = ts * 0.4
    if lvl_text then
        lvl_w = p:measure(lvl_text, { size = ts * 0.78, font = "bold" }) + ts * 0.75
    end
    local total = nw + (lvl_text and (lvl_w + gap) or 0)
    local ny = s.top - nh - ts * 0.35
    local nx = s.sx - total * 0.5

    if lvl_text then
        local lh = ts * 1.05
        local ly = ny + (nh - lh) * 0.5
        p:rect(nx, ly, lvl_w, lh, {
            color = { style.tint[1] * 0.2, style.tint[2] * 0.2, style.tint[3] * 0.2, 230 * alpha },
            rounding = lh * 0.3,
            border = with_alpha(style.tint, 0.9 * alpha),
            border_width = 1,
        })
        p:text(nx + lvl_w * 0.5, ly + (lh - ts * 0.78) * 0.5 - 1, lvl_text, {
            size = ts * 0.78,
            font = "bold",
            color = with_alpha(style.tint, alpha),
            align = "center",
        })
        nx = nx + lvl_w + gap
    end

    p:text(nx, ny, name, {
        size = ts,
        font = "semibold",
        color = with_alpha(style.tint, alpha),
        outline = with_alpha(SHADOW, alpha),
    })
end

local function is_immune(entity, id, now)
    if not cfg.show_immune then return false end
    local c = immune_cache[id]
    if not c then
        c = { at = -math.huge }
        immune_cache[id] = c
    end
    if now - c.at >= IMMUNE_READ_MS then
        c.at = now
        c.value = entity:cannot_be_damaged() == true
    end
    return c.value
end

local function draw_immune_text(p, s, y, size)
    local mark = icon("shield")
    local tw = p:measure(IMMUNE_TEXT, { size = size, font = "bold" })
    local gap = mark and size * 1.25 or 0
    local x = s.sx - (tw + gap) * 0.5
    if mark then p:icon(x, y + size * 0.08, mark, { size = size, color = with_alpha(WHITE, s.alpha) }) end
    p:text(x + gap, y, IMMUNE_TEXT, { size = size, font = "bold", color = with_alpha(WHITE, s.alpha), outline = with_alpha({ 0, 0, 0, 255 }, s.alpha) })
end

local function draw_numbers(p, s, below)
    if s.immune then
        local size = s.h * 0.82
        if size >= 11 then
            draw_immune_text(p, s, s.y + (s.h - size) * 0.5 - 1, size)
            return below
        end
        draw_immune_text(p, s, below, s.ts)
        return below + s.ts * 1.25
    end
    if not cfg.show_numbers and not cfg.show_percent then return below end
    local parts = {}
    if cfg.show_numbers then
        parts[#parts + 1] = short_number(s.current) .. " / " .. short_number(s.max_life)
    end
    if cfg.show_percent then
        parts[#parts + 1] = string.format("%d%%", math.floor(s.fraction * 100 + 0.5))
    end
    local text = table.concat(parts, "   ")
    local size = s.h * 0.74
    if size >= 11 then
        p:text(s.sx, s.y + (s.h - size) * 0.5 - 1, text, {
            size = size,
            font = "bold",
            color = with_alpha(INK, s.alpha),
            align = "center",
            outline = with_alpha({ 0, 0, 0, 230 }, s.alpha),
        })
        return below
    end
    p:text(s.sx, below, text, {
        size = s.ts * 0.8,
        font = "semibold",
        color = with_alpha(INK, s.alpha),
        align = "center",
        outline = with_alpha(SHADOW, s.alpha),
    })
    return below + s.ts
end

local function draw_chips(p, s, below, casting)
    local chips = {}
    if casting then chips[#chips + 1] = { "CASTING", CAST_COLOR } end
    if s.ward_fraction > 0 and cfg.show_numbers then
        chips[#chips + 1] = { "WARD " .. short_number(s.ward), WARD_CHIP }
    end
    if s.es_fraction > 0 and cfg.show_numbers then
        chips[#chips + 1] = { "ES " .. short_number(s.es), ES_COLOR }
    end
    if cfg.show_tags then
        for i = 1, math.min(#s.info.tags, 4) do
            local badge = TAG_BADGES[s.info.tags[i]]
            if badge then chips[#chips + 1] = badge end
        end
    end
    if #chips == 0 then return below end

    local size = s.ts * 0.7
    local spacing = 4 * s.res
    local widths = {}
    local total = 0
    for i, c in ipairs(chips) do
        local bw = p:measure(c[1], { size = size, font = "semibold" }) + size * 0.9
        widths[i] = bw
        total = total + bw + spacing
    end
    local bx = s.sx - (total - spacing) * 0.5
    for i, c in ipairs(chips) do
        draw_badge(p, bx, below, c[1], c[2], size, s.alpha)
        bx = bx + widths[i] + spacing
    end
    return below + size + size * 0.55 + 4 * s.res
end

local function is_major(s)
    return s.style.rank >= 3 or s.info.boss
end

local function draw_icon(p, x, y, size, c, alpha, share)
    local r = size * 0.5
    local mine = c.mine and cfg.mark_mine
    if mine then
        p:glow(x, y, size, size, { color = with_alpha(c[2], 0.6 * alpha), size = size * 0.35, rounding = r })
    end
    p:circle(x + r, y + r, r, { color = { 10, 11, 15, 220 * alpha } })
    local ok, why = p:image(x + size * 0.1, y + size * 0.1, c.icon, { size = size * 0.8, tint = { 255, 255, 255, 255 * alpha } })
    if not ok and why ~= "loading" then missing_icon[c.icon] = true end
    if share then
        p:ring(x + r, y + r, r, share, { thickness = mine and 3 or 2.5, color = with_alpha(mine and WHITE or c[2], alpha), track = { 0, 0, 0, 200 * alpha } })
    else
        p:circle(x + r, y + r, r, { color = { 0, 0, 0, 0 }, border = with_alpha(mine and WHITE or c[2], alpha), border_width = mine and 2 or 1.5 })
    end
    if c.count and c.count > 1 and c.count <= 99 then
        p:text(x + size, y + size * 0.5, tostring(c.count), {
            size = size * 0.5, font = "bold", color = with_alpha(WHITE, alpha), align = "center", outline = with_alpha({ 0, 0, 0, 230 }, alpha),
        })
    end
end

local function draw_buffs(p, s, below, now)
    local cached = s.detailed and buff_cache[s.id]
    if not cached or not cached.debuffs then return end
    local debuffs, buffs = cached.debuffs, cached.buffs
    local size = s.ts * 0.62
    local text_h = size + size * 0.55

    local function draw_row(list, row_alpha)
        if #list == 0 then return end
        local widths = {}
        local total, row_h, spacing = 0, text_h, 3 * s.res
        for i, c in ipairs(list) do
            if c.icon then
                widths[i] = s.ts * 1.3
                row_h = s.ts * 1.3
                spacing = 6 * s.res
            else
                widths[i] = p:measure(c[1], { size = size, font = "semibold" }) + size * 0.9
            end
            total = total + widths[i]
        end
        total = total + spacing * (#list - 1)
        local bx = s.sx - total * 0.5
        for i, c in ipairs(list) do
            local share = is_major(s) and time_share(c, now) or nil
            if c.icon then
                draw_icon(p, bx, below, widths[i], c, s.alpha * row_alpha, share)
            else
                local by = below + (row_h - text_h) * 0.5
                draw_badge(p, bx, by, c[1], c[2], size, s.alpha * row_alpha, c.mine and cfg.mark_mine)
                if share then
                    local inset = text_h * 0.5
                    p:rect(bx + inset, by + text_h - 2, (widths[i] - text_h) * share, 2, { color = with_alpha(WHITE, 0.9 * s.alpha * row_alpha), rounding = 1 })
                end
            end
            bx = bx + widths[i] + spacing
        end
        below = below + row_h + 3 * s.res
    end

    draw_row(debuffs, 1.0)
    draw_row(buffs, 0.85)
end

local function clip(points, axis, limit)
    local out = {}
    for i, a in ipairs(points) do
        local b = points[i % #points + 1]
        local a_in, b_in = a[axis] <= limit, b[axis] <= limit
        if a_in then out[#out + 1] = a end
        if a_in ~= b_in then
            local t = (limit - a[axis]) / (b[axis] - a[axis])
            out[#out + 1] = { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t }
        end
    end
    return out
end

local function slant_shape(x, y, w, h, fraction)
    local k = h * 0.55
    local run = (w - k) * fraction
    return { { x + k, y }, { x + k + run, y }, { x + run, y + h }, { x, y + h } }
end

local function gem_shape(x, y, w, h, fraction)
    local k = h * 0.6
    local points = { { x, y + h * 0.5 }, { x + k, y }, { x + w - k, y }, { x + w, y + h * 0.5 }, { x + w - k, y + h }, { x + k, y + h } }
    if fraction < 1 then return clip(points, 1, x + w * fraction) end
    return points
end

local function fill_shape(p, points, color)
    if #points >= 3 then p:polyline(points, { closed = true, thickness = 1, color = color, fill = color }) end
end

local function next_impact(entity, fraction)
    local pattern = entity:get_damage_pattern()
    local impact = nil
    for _, frame in ipairs(pattern and pattern.key_frames or {}) do
        local at = frame.fraction
        if at and at > fraction and at <= 1 and (not impact or at < impact) then impact = at end
    end
    return impact
end

local function draw_meters(p, s, below)
    local cached = cfg.show_meters and s.detailed and is_major(s) and buff_cache[s.id]
    if not cached or not cached.meters then return below end
    local h = math.max(4, math.floor(s.h * 0.24))
    local x, w = s.x + s.h * 0.6, s.w - s.h * 1.2
    for _, m in ipairs(cached.meters) do
        if m.primed then
            p:glow(x, below, w, h, { color = with_alpha(m.color, 0.8 * s.alpha), size = 8 * s.scale, rounding = h * 0.5 })
        end
        if cfg.style == "Classic" then
            p:rect(x, below, w, h, { color = { 12, 13, 17, 235 * s.alpha }, rounding = h * 0.5 })
            p:rect(x, below, math.max(w * m.fraction, 1), h, { color = with_alpha(m.color, s.alpha), rounding = h * 0.5 })
        else
            fill_shape(p, slant_shape(x, below, w, h, 1), { 12, 13, 17, 235 * s.alpha })
            fill_shape(p, slant_shape(x, below, w, h, m.fraction), with_alpha(m.color, s.alpha))
        end
        if m.primed then
            p:polyline(slant_shape(x, below, w, h, 1), { closed = true, thickness = 1.5, color = with_alpha(WHITE, s.alpha) })
        end
        below = below + h + 3 * s.res
    end
    return below
end

local function track_hits(s, now)
    local pool = s.current + s.es + s.ward
    local hit = hits[s.id]
    if not hit then
        hit = { amount = 0, start = -math.huge, at = -math.huge }
        hits[s.id] = hit
    elseif now - hit.seen <= HIT_STALE_MS and pool < hit.pool then
        if now - hit.at > HIT_GAP_MS or now - hit.start > HIT_BURST_MS then
            hit.amount, hit.start = 0, now
        end
        hit.amount = hit.amount + hit.pool - pool
        hit.at = now
    end
    hit.pool, hit.seen = pool, now
    return hit
end

local function draw_damage(p, s, now)
    if not cfg.show_damage or not is_major(s) then return end
    local hit = track_hits(s, now)
    local age = (now - hit.at) / HIT_SHOW_MS
    if hit.amount < 1 or age >= 1 then return end
    local size = s.ts * 0.95
    p:text(s.x + s.w + 8 * s.res, s.y + (s.h - size) * 0.5 - 1, "-" .. short_number(math.floor(hit.amount)), {
        size = size, font = "bold", color = with_alpha(HIT_COLOR, s.alpha * math.min(1, (1 - age) * 2)),
        outline = with_alpha(SHADOW, s.alpha * math.min(1, (1 - age) * 2)),
    })
end

local function read_cast(entity, with_impact)
    if not cfg.show_cast then return nil end
    local action = entity:get_action_state()
    if not action or not action.attacking then return nil end
    local progress = entity:get_action_progress()
    if not progress or not progress.active or not progress.fraction then return nil end
    local skill = progress.skill or action.skill
    local fraction = math.max(0, math.min(1, progress.fraction))
    local impact = with_impact and next_impact(entity, fraction) or nil
    local impact_s = impact and (progress.remaining_s or 0) * (impact - fraction) / (1 - fraction) or nil
    return fraction, skill and skill.display_name, impact, impact_s
end

local function stripes(p, x, y, w, h, alpha)
    local step = math.max(8, h * 0.9)
    local sx = x + h * 0.6
    while sx + step * 0.5 <= x + w - h * 0.6 do
        fill_shape(p, { { sx + h * 0.4, y }, { sx + h * 0.4 + step * 0.4, y }, { sx + step * 0.4 - h * 0.1, y + h }, { sx - h * 0.1, y + h } }, with_alpha(IMMUNE_STRIPE, alpha))
        sx = sx + step
    end
end

local function life_fill(s, flash)
    if s.immune then return IMMUNE_FILL end
    local f = s.fraction
    local color = f > 0.5 and lerp(SHARP_MID, SHARP_HI, (f - 0.5) * 5) or lerp(SHARP_LO, SHARP_MID, (f - LOW_LIFE) / (0.5 - LOW_LIFE))
    return lerp(color, WHITE, flash * 0.75)
end

local function is_slim(s)
    return cfg.style ~= "Classic" and cfg.slim_small and s.style.rank < 3 and not s.info.boss
end

local function draw_slim(p, s, now)
    local magic = s.style.rank == 2
    local w = math.floor(s.w * (magic and 0.72 or 0.62) + 0.5)
    local h = math.max(3, math.floor(s.h * (magic and 0.34 or 0.24) + 0.5))
    local x, y = math.floor(s.sx - w * 0.5 + 0.5), s.y + s.h - h
    local trail, flash = trail_of(s.id, s.fraction, now)
    local alpha = s.alpha
    p:rect(x - 1, y - 1, w + 2, h + 2, {
        color = { 8, 9, 12, 200 * alpha }, rounding = h * 0.5 + 1,
        border = s.immune and with_alpha(WHITE, 0.9 * alpha) or magic and with_alpha(s.style.tint, 0.85 * alpha) or nil,
        border_width = (magic or s.immune) and 1 or nil,
    })
    if trail > s.fraction + 0.002 then
        p:rect(x, y, w * trail, h, { color = with_alpha({ 255, 236, 200, 255 }, 0.8 * alpha), rounding = h * 0.5 })
    end
    p:rect(x, y, math.max(w * s.fraction, 1), h, { color = with_alpha(life_fill(s, flash), alpha), rounding = h * 0.5 })
    local strip_y = y - 4 * s.res
    if s.es_fraction > 0 then
        p:rect(x, strip_y, w * s.es_fraction, math.max(2, 2 * s.res), { color = with_alpha(ES_COLOR, alpha), rounding = 1 })
        strip_y = strip_y - 4 * s.res
    end
    if s.ward_fraction > 0 then
        local wh = math.max(3, 3 * s.res)
        p:rect(x - 1, strip_y - 2, w + 2, wh + 2, { color = { 8, 9, 12, 200 * alpha }, rounding = 1 })
        p:rect(x, strip_y - 1, w * s.ward_fraction, wh, { color = with_alpha(WARD_COLOR, alpha), rounding = 1 })
        strip_y = strip_y - wh - 1
    end
    if s.immune then
        local size = s.ts * 0.85
        draw_immune_text(p, s, strip_y - size, size)
    end
    if magic then draw_chips(p, s, y + h + 4 * s.res) end
end

local function draw_sharp(p, s, now)
    if is_slim(s) then return draw_slim(p, s, now) end
    local boss = s.info.boss or s.style.rank == 4
    local shape = boss and gem_shape or slant_shape
    if boss and not s.fixed then
        s.w = math.floor(s.w * 1.35 + 0.5)
        s.x = math.floor(s.sx - s.w * 0.5 + 0.5)
        s.ts = s.ts * 1.12
    end
    local x, y, w, h, alpha, tint = s.x, s.y, s.w, s.h, s.alpha, s.style.tint
    local trail, flash = trail_of(s.id, s.fraction, now)

    if s.es_fraction > 0 then
        local eh = math.max(3, math.floor(h * 0.2))
        local ey, ex, ew = y - eh - 2 * s.res, x + h * 0.6, w - h * 1.2
        p:rect(ex, ey, ew, eh, { color = { 8, 9, 12, 190 * alpha }, rounding = 1 })
        fill_shape(p, slant_shape(ex, ey, ew, eh, s.es_fraction), with_alpha(ES_COLOR, alpha))
        s.top = ey
    end
    if s.ward_fraction > 0 then
        local wh = math.max(5, math.floor(h * 0.38))
        local wy, wx, ww = s.top - wh - 2 * s.res, x + h * 0.6, w - h * 1.2
        fill_shape(p, slant_shape(wx, wy, ww, wh, 1), { 12, 13, 17, 235 * alpha })
        local points = slant_shape(wx, wy, ww, wh, s.ward_fraction)
        fill_shape(p, points, with_alpha(WARD_COLOR, alpha))
        fill_shape(p, clip(points, 2, wy + wh * 0.4), with_alpha(lerp(WARD_COLOR, WHITE, 0.4), alpha))
        s.top = wy
    end
    draw_name(p, s)

    if cfg.glow and s.style.rank >= 3 then
        p:glow(x + h * 0.3, y, w - h * 0.6, h, { color = with_alpha(tint, (0.35 + flash * 0.4) * alpha), size = 10 * s.scale, rounding = h * 0.3 })
    end
    if s.fraction < LOW_LIFE and not s.immune then
        local beat = still and 0.6 or 0.5 + 0.5 * math.sin(now / 1000 * 7)
        p:glow(x + h * 0.3, y, w - h * 0.6, h, { color = with_alpha(LIFE_LO, beat * 0.8 * alpha), size = 14 * s.scale, rounding = h * 0.3 })
    end

    fill_shape(p, shape(x, y, w, h, 1), { 12, 13, 17, 235 * alpha })
    local ix, iy, iw, ih = x + 3, y + 2, w - 6, h - 4
    if trail > s.fraction + 0.002 then
        fill_shape(p, shape(ix, iy, iw, ih, trail), with_alpha({ 255, 236, 200, 255 }, 0.8 * alpha))
    end
    if iw * s.fraction >= 2 then
        local fill = life_fill(s, flash)
        local points = shape(ix, iy, iw, ih, s.fraction)
        fill_shape(p, points, with_alpha(lerp(fill, { 0, 0, 0, 255 }, 0.18), alpha))
        fill_shape(p, clip(points, 2, iy + ih * 0.45), with_alpha(lerp(fill, WHITE, 0.2), alpha))
    end
    if s.immune then stripes(p, ix, iy, iw, ih, alpha) end
    for i = 1, 3 do
        local tx = ix + iw * i / 4
        p:line(tx + (boss and 0 or ih * 0.27), iy, tx - (boss and 0 or ih * 0.27), iy + ih, { thickness = boss and 2 or 1, color = { 0, 0, 0, 130 * alpha } })
    end
    p:polyline(shape(x, y, w, h, 1), {
        closed = true, thickness = s.immune and 2.5 or boss and 2 or 1.5, color = with_alpha(s.immune and WHITE or lerp(tint, WHITE, flash * 0.6), 0.95 * alpha),
    })

    draw_damage(p, s, now)
    local below = draw_numbers(p, s, draw_meters(p, s, y + h + 5 * s.res))
    local cast, skill, impact, impact_s
    if s.detailed then cast, skill, impact, impact_s = read_cast(s.entity, cfg.show_impact and is_major(s)) end
    if cast then
        local cw, ch = w * 0.6, math.max(3, 4 * s.res)
        local cx = s.sx - cw * 0.5
        p:rect(cx - 1, below - 1, cw + 2, ch + 2, { color = { 8, 9, 12, 210 * alpha }, rounding = ch * 0.5 + 1 })
        p:rect(cx, below, math.max(cw * cast, 1), ch, { color = with_alpha(lerp(CAST_COLOR, LIFE_LO, cast), alpha), rounding = ch * 0.5 })
        if impact then
            local mx = cx + cw * impact
            p:rect(mx - 2.5, below - 4, 5, ch + 8, { color = { 8, 9, 12, 230 * alpha }, rounding = 1 })
            p:rect(mx - 1.5, below - 3, 3, ch + 6, { color = with_alpha(SHARP_LO, alpha), rounding = 1 })
        end
        below = below + ch + 4 * s.res
        local label = type(skill) == "string" and skill or ""
        if impact_s then label = label .. (label ~= "" and " " or "") .. string.format("%.1fs", impact_s) end
        if label ~= "" then
            p:text(s.sx, below, label, { size = s.ts * 0.7, font = "semibold", color = with_alpha(CAST_COLOR, alpha), align = "center", outline = with_alpha(SHADOW, alpha) })
            below = below + s.ts * 0.95
        end
    end
    draw_buffs(p, s, draw_chips(p, s, below), now)
end

local function draw_classic(p, s, now)
    local x, y, w, h, r, alpha, style = s.x, s.y, s.w, s.h, s.h * 0.5, s.alpha, s.style
    if s.ward_fraction > 0 then
        local wh = math.max(4, math.floor(h * 0.36))
        local wy = y - wh - 3 * s.res
        p:rect(x + r, wy, w - h, wh, { color = { 8, 9, 12, 220 * alpha }, rounding = wh * 0.5 })
        p:rect(x + r, wy, math.max((w - h) * s.ward_fraction, 1), wh, {
            gradient = { with_alpha(lerp(WARD_COLOR, WHITE, 0.35), alpha), with_alpha(WARD_COLOR, alpha) }, vertical = true, rounding = wh * 0.5,
        })
        s.top = wy
    end
    draw_name(p, s)

    if cfg.glow and style.rank >= 3 then
        p:glow(x, y, w, h, { color = with_alpha(style.tint, 0.45 * alpha), size = 10 * s.scale, rounding = r })
    end

    p:rect(x - 2, y - 1, w + 4, h + 4, { color = { 0, 0, 0, 120 * alpha }, rounding = r + 2 })

    if cfg.glass then
        p:glass(x - 1, y - 1, w + 2, h + 2, { rounding = r + 1, ink = 0.55 })
    end

    p:rect(x, y, w, h, {
        gradient = { with_alpha({ 8, 9, 12, 255 }, 0.92 * alpha), with_alpha({ 26, 28, 34, 255 }, 0.92 * alpha) },
        vertical = true,
        rounding = r,
    })

    local inner_x, inner_y, inner_w, inner_h = x + 2, y + 2, w - 4, h - 4
    local ir = inner_h * 0.5

    local trail = trail_of(s.id, s.fraction, now)
    if trail > s.fraction + 0.002 then
        p:rect(inner_x, inner_y, inner_w * trail, inner_h, { color = with_alpha({ 255, 236, 200, 255 }, 0.75 * alpha), rounding = ir })
    end

    local fill = s.immune and IMMUNE_FILL or life_color(s.fraction)
    local fw = inner_w * s.fraction
    if fw >= 1 then
        p:rect(inner_x, inner_y, math.max(fw, inner_h), inner_h, {
            gradient = { with_alpha(lerp(fill, WHITE, 0.28), alpha), with_alpha(lerp(fill, { 0, 0, 0, 255 }, 0.30), alpha) },
            vertical = true,
            rounding = ir,
        })
        p:rect(inner_x + ir * 0.6, inner_y + 1, math.max(fw - ir * 1.2, 1), inner_h * 0.34, {
            color = { 255, 255, 255, 46 * alpha },
            rounding = inner_h * 0.17,
        })
    end

    if s.immune then
        stripes(p, inner_x, inner_y, inner_w, inner_h, alpha)
    elseif style.rank >= 3 and w > 60 then
        for i = 1, 9 do
            local tx = inner_x + inner_w * i / 10
            p:line(tx, inner_y + 1, tx, inner_y + inner_h - 1, { thickness = 1, color = { 0, 0, 0, 70 * alpha } })
        end
    end

    if s.es_fraction > 0 then
        local eh = math.max(2, math.floor(inner_h * 0.32))
        p:rect(inner_x, inner_y, inner_w * s.es_fraction, eh, {
            gradient = { with_alpha({ 170, 225, 255, 255 }, alpha), with_alpha(ES_COLOR, alpha) },
            rounding = eh * 0.5,
        })
    end

    p:rect(x, y, w, h, {
        color = { 0, 0, 0, 0 },
        rounding = r,
        border = with_alpha(s.immune and WHITE or style.tint, (s.immune and 1 or style.rank >= 3 and 0.95 or 0.6) * alpha),
        border_width = s.immune and 2 or style.rank >= 3 and 1.5 or 1,
    })

    draw_damage(p, s, now)
    local below = draw_numbers(p, s, draw_meters(p, s, y + h + 5 * s.res))
    local casting = false
    if cfg.show_cast and s.detailed then
        local action = s.entity:get_action_state()
        casting = action ~= nil and action.attacking == true
    end
    draw_buffs(p, s, draw_chips(p, s, below, casting), now)
end

local function locate(entity, id, now)
    local info = info_of(id)
    if not info.rarity or now >= info.rarity_at then
        info.rarity = entity:get_rarity() or info.rarity
        info.rarity_at = now + RARITY_READ_MS
    end
    local rarity = info.rarity or "normal"
    if not rarity_wanted(rarity) then return nil end

    local hx, hy, hz = head_point(entity)
    if not hx then return nil end
    local sx, sy, on_screen = core.render.world_to_screen(hx, hy, hz)
    if not on_screen then return nil end

    local style = RARITY[rarity] or RARITY.normal
    return {
        entity = entity, id = id, info = info, style = style, hx = hx, hy = hy, sx = sx, sy = sy,
        order = info.boss and 5 or style.rank,
    }
end

local function measure_bar(s, player_pos, res, now)
    local entity, info, style = s.entity, s.info, s.style
    local vitals = entity:get_vitals()
    if not vitals or not vitals.life then return false end

    local life = vitals.life
    local max_life = life.max or 0
    if max_life <= 0 then return false end

    local current = life.current or 0
    local fraction = current / max_life
    if fraction <= 0 then return false end
    if fraction > 1 then fraction = 1 end

    local es = vitals.energy_shield
    local es_fraction = 0
    if es and (es.max or 0) > 0 then
        es_fraction = math.min((es.current or 0) / es.max, 1)
    end
    local ward = cfg.show_ward and vitals.ward or nil
    local ward_fraction = 0
    if ward and (ward.max or 0) > 0 then
        ward_fraction = math.min((ward.current or 0) / ward.max, 1)
    end
    local immune = is_immune(entity, s.id, now)
    if cfg.hide_full and fraction >= 1 and es_fraction <= 0 and ward_fraction <= 0 and not immune then return false end

    local alpha = 1.0
    if cfg.fade_far and player_pos then
        local dx = s.hx - player_pos.x
        local dy = s.hy - player_pos.y
        local dist = math.sqrt(dx * dx + dy * dy)
        local far = cfg.max_distance * 10.87
        if far > 0 then
            alpha = 1.0 - math.max(0, (dist / far) - 0.6) * 1.5
            if alpha < 0.35 then alpha = 0.35 end
            if alpha > 1 then alpha = 1 end
        end
    end

    local scale = (cfg.scale_by_rarity and style.scale or 1.0) * res
    if info.boss then scale = scale * 1.2 end

    local w = math.floor(cfg.bar_width * scale + 0.5)
    local h = math.floor(cfg.bar_height * scale + 0.5)
    s.alpha, s.scale, s.res = alpha, scale, res
    s.x = math.floor(s.sx - w * 0.5 + 0.5)
    s.y = math.floor(s.sy - cfg.y_offset * res - h + 0.5)
    s.w, s.h, s.top = w, h, s.y
    s.ts = cfg.text_size * res * (0.82 + 0.18 * style.scale)
    s.current, s.max_life, s.fraction = current, max_life, fraction
    s.es, s.es_fraction = es and es.current or 0, es_fraction
    s.ward, s.ward_fraction = ward and ward.current or 0, ward_fraction
    s.immune = immune
    return true
end

local function more_important(a, b)
    if a.order ~= b.order then return a.order > b.order end
    return a.id < b.id
end

local function longest_unread(a, b)
    if a.cache.at ~= b.cache.at then return a.cache.at < b.cache.at end
    return a.index < b.index
end

local function refresh_details(bars, now)
    local want_buffs = cfg.show_debuffs or cfg.show_monster_buffs
    if not want_buffs and not cfg.show_meters then
        buff_cache = {}
        return
    end
    local due = {}
    for index, s in ipairs(bars) do
        if s.detailed then
            local cache = buff_cache[s.id]
            if not cache then
                cache = { at = -math.huge }
                buff_cache[s.id] = cache
            end
            if now - cache.at >= BUFF_READ_MS then
                due[#due + 1] = { entity = s.entity, cache = cache, index = index, major = is_major(s) }
            end
        end
    end
    table.sort(due, longest_unread)
    for i = 1, math.min(#due, BUFF_READS) do
        local cache = due[i].cache
        cache.at = now
        cache.debuffs, cache.buffs, cache.meters = nil, nil, nil
        if want_buffs then cache.debuffs, cache.buffs = collect_buffs(due[i].entity, now) end
        if cfg.show_meters and due[i].major then cache.meters = read_meters(due[i].entity) end
    end
end

local function read_bosses(now)
    if not cfg.boss_bar then
        bosses = {}
        return
    end
    if now - bosses_at < BOSS_READ_MS then return end
    bosses_at = now
    bosses = {}
    local panel = core.game_ui.get_boss_bar()
    if not panel or not panel.visible then return end
    for _, bar in ipairs(panel.bars) do
        local id = bar.shown and bar.entity and bar.entity:get_id()
        if id and #bosses < MAX_BOSS_BARS then bosses[#bosses + 1] = { entity = bar.entity, id = id } end
    end
end

local function boss_bars(screen_w, res, now)
    local list = {}
    for _, row in ipairs(bosses) do
        if row.entity:is_valid() then
            local info = info_of(row.id)
            if not info.known and now >= info.threat_at then read_threat(row.entity, info, now) end
            read_name(row.entity, info, now)
            local s = { entity = row.entity, id = row.id, info = info, style = RARITY.unique, sx = screen_w * 0.5, sy = 0, fixed = true, detailed = true }
            if measure_bar(s, nil, res, now) then
                s.scale = 1.3 * res
                s.w, s.h = math.floor(520 * res + 0.5), math.floor(26 * res + 0.5)
                s.x = math.floor(s.sx - s.w * 0.5 + 0.5)
                s.y = math.floor((cfg.boss_y + #list * 130) * res + 0.5)
                s.top = s.y
                s.ts = 20 * res
                list[#list + 1] = s
            end
        end
    end
    return list
end

local tracked = {}
local player_pos = nil

local SCENE_READ_MS = 250
local SCENE_FADES = 5
local LIFE_STEPS = 14
local scene = { layer = nil, looks = nil, broken = false, items = {}, count = 0 }

local function fade_step(x, y)
    if not cfg.fade_far or not player_pos then return SCENE_FADES end
    local far = cfg.max_distance * 10.87
    local dist = math.sqrt((x - player_pos.x) ^ 2 + (y - player_pos.y) ^ 2)
    local alpha = math.max(0.35, math.min(1, 1 - math.max(0, dist / far - 0.6) * 1.5))
    return math.floor((alpha - 0.35) / 0.65 * SCENE_FADES + 0.5)
end

local function life_steps(alpha)
    local steps = { { LOW_LIFE, with_alpha(life_fill({ fraction = LOW_LIFE }, 0), alpha) } }
    local width = 0.5 / LIFE_STEPS
    for i = 1, LIFE_STEPS do
        local top = LOW_LIFE + i * width
        steps[#steps + 1] = { top, with_alpha(life_fill({ fraction = top - width * 0.5 }, 0), alpha) }
    end
    steps[#steps + 1] = { 1, with_alpha(SHARP_HI, alpha) }
    return steps
end

local function scene_looks()
    local _, screen_h = core.render.screen_size()
    local res = (screen_h or 1080) / 1080
    local wanted = table.concat({ res, cfg.bar_width, cfg.bar_height, cfg.y_offset, tostring(cfg.scale_by_rarity) }, ",")
    if scene.looks == wanted then return nil end
    for _, rarity in ipairs({ "normal", "magic" }) do
        local style, magic = RARITY[rarity], rarity == "magic"
        local scale = (cfg.scale_by_rarity and style.scale or 1) * res
        local w = math.floor(math.floor(cfg.bar_width * scale + 0.5) * (magic and 0.72 or 0.62) + 0.5)
        local h = math.max(3, math.floor(math.floor(cfg.bar_height * scale + 0.5) * (magic and 0.34 or 0.24) + 0.5))
        local x, y = -math.floor(w * 0.5 + 0.5), -math.floor(cfg.y_offset * res + 0.5) - h
        for step = 0, SCENE_FADES do
            local alpha = 0.35 + 0.65 * step / SCENE_FADES
            local ok, why = core.scene.look(rarity .. step, {
                { "rect", x = x - 1, y = y - 1, w = w + 2, h = h + 2, fill = { 8, 9, 12, 200 * alpha }, rounding = h * 0.5 + 1, border = magic and with_alpha(style.tint, 0.85 * alpha) or nil, border_width = magic and 1 or nil },
                { "bar", x = x, y = y, w = w, h = h, share = { source = "life" }, track = { 0, 0, 0, 0 }, fill = with_alpha({ 255, 236, 200, 255 }, 0.8 * alpha), rounding = h * 0.5, ease = 0.6 },
                { "bar", x = x, y = y, w = w, h = h, share = { source = "life" }, track = { 0, 0, 0, 0 }, steps = life_steps(alpha), rounding = h * 0.5 },
            })
            if not ok then return why end
        end
    end
    scene.looks = wanted
    return nil
end

local function scene_item(row, now)
    local info = info_cache[row.id]
    if not info or not info.known or info.boss then return nil end
    if now >= (info.scene_at or -math.huge) then
        info.scene_at = now + SCENE_READ_MS
        info.scene_look = nil
        info.rarity = row.entity:get_rarity() or info.rarity
        local vitals = row.entity:get_vitals()
        local ground = row.entity:get_ground_position()
        local x, y, top_z = head_point(row.entity)
        if not vitals or not vitals.life or (vitals.life.max or 0) <= 0 or not x or not ground then return nil end
        local es, ward = vitals.energy_shield, vitals.ward
        if es and (es.max or 0) > 0 or ward and (ward.max or 0) > 0 then return nil end
        info.scene_look = fade_step(x, y)
        info.scene_lift = math.floor(ground.z - top_z + 0.5)
    end
    local style = RARITY[info.rarity]
    if not info.scene_look or not style or style.rank > 2 or not rarity_wanted(info.rarity) then return nil end
    if style.rank == 2 and cfg.show_tags and #info.tags > 0 then return nil end
    if is_immune(row.entity, row.id, now) then return nil end
    local look = info.rarity .. info.scene_look
    local item = info.scene_item
    if not item or item.look ~= look or item.at.lift ~= info.scene_lift then
        item = { at = { entity = row.entity, point = "ground", lift = info.scene_lift }, look = look, when = { alive = true } }
        info.scene_item = item
    end
    return item
end

local function scene_clear()
    if scene.count > 0 then scene.layer:clear() end
    scene.items, scene.count = {}, 0
end

local function scene_fill(list, now)
    local why = scene_looks()
    if why then return why end
    if not scene.layer then
        scene.layer, why = core.scene.layer("slim", { depth = "world" })
        if not scene.layer then return why end
    end
    local items, count = {}, 0
    for _, row in ipairs(list) do
        local item = scene_item(row, now)
        if item then
            items[row.id] = item
            count = count + 1
        end
    end
    local did
    did, why = scene.layer:sync(items)
    if not did then return why end
    for _, id in ipairs(did.stale) do
        if items[id] then
            items[id] = nil
            info_cache[id].scene_item = nil
            count = count - 1
        end
    end
    scene.items, scene.count = items, count
    return nil
end

local function scene_sync(list, now)
    if scene.broken or not core.scene then return end
    if cfg.style == "Classic" or not cfg.slim_small or cfg.hide_full then
        scene_clear()
        return
    end
    local ok, why = pcall(scene_fill, list, now)
    if ok and not why then return end
    scene.broken = true
    if scene.layer then scene.layer:clear() end
    scene.items, scene.count = {}, 0
    core.log_warning("Health Bars: the slim bars are drawn the old way, " .. tostring(why))
end

local BODY_COLOR = { rare = { 255, 205, 80, 255 }, unique = { 255, 120, 40, 255 } }
local BODY_READ_MS = 1000
local body = { layer = nil, looks = nil, broken = false, seen = {}, count = 0 }

local function body_clear()
    if body.count > 0 then body.layer:clear() end
    body.seen, body.count = {}, 0
end

local function body_looks()
    local wanted = cfg.body_glow_size .. "," .. tostring(cfg.body_edge)
    if body.looks == wanted then return nil end
    for rarity, color in pairs(BODY_COLOR) do
        local size = math.min(80, cfg.body_glow_size * (rarity == "unique" and 1.33 or 1))
        local parts = { { "glow", unit = "world", size = size, color = color } }
        if cfg.body_edge then parts[2] = { "outline", width = 2.5, color = color } end
        local ok, why = core.scene.look("body_" .. rarity, parts)
        if not ok then return why end
    end
    body.looks = wanted
    return nil
end

local function body_item(row, now)
    local known = body.seen[row.id]
    if not known or now >= known.at then
        local rarity = row.entity:get_rarity()
        if not known or known.rarity ~= rarity then
            known = { rarity = rarity }
            if BODY_COLOR[rarity] then known.item = { at = { entity = row.entity }, look = "body_" .. rarity, when = { alive = true } } end
        end
        known.at = now + BODY_READ_MS
    end
    return known
end

local function body_fill(list, now)
    local why = body_looks()
    if why then return why end
    if not body.layer then
        body.layer, why = core.scene.layer("body_glow", { depth = "world" })
        if not body.layer then return why end
    end
    local seen, items, count = {}, {}, 0
    for _, row in ipairs(list) do
        local known = body_item(row, now)
        seen[row.id] = known
        if known.item then
            items[row.id] = known.item
            count = count + 1
        end
    end
    body.seen = seen
    if count == 0 and body.count == 0 then return nil end
    local did
    did, why = body.layer:sync(items)
    if not did then return why end
    for _, id in ipairs(did.stale) do seen[id] = nil end
    body.count = count
    return nil
end

local function body_sync(list, now)
    if body.broken then return end
    if not cfg.body_glow then
        body_clear()
        return
    end
    local ok, why = pcall(body_fill, list, now)
    if ok and not why then return end
    body.broken = true
    body_clear()
    core.log_warning("Health Bars: monsters do not glow, " .. tostring(why))
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME or not cfg.enabled then
        scene_clear()
        body_clear()
        tracked = {}
        bosses = {}
        return
    end
    read_bosses(core.get_update_time() or 0)

    local me = core.object_manager.get_local_player()
    if not me or not me:is_valid() then
        scene_clear()
        body_clear()
        tracked = {}
        return
    end
    player_pos = me:get_world_position()

    local monsters = core.object_manager.get_entities({
        kind = "monster",
        max_distance = cfg.max_distance,
    })
    if type(monsters) ~= "table" then
        scene_clear()
        body_clear()
        tracked = {}
        return
    end

    local list = {}
    for _, m in ipairs(monsters) do
        if m:is_alive() and m:is_hostile() and m:is_targetable() then
            local id = m:get_id()
            if id then
                list[#list + 1] = { entity = m, id = id }
            end
        end
    end

    tracked = list
    stats.scanned = #monsters

    local alive = {}
    for _, row in ipairs(list) do alive[row.id] = true end
    for _, row in ipairs(bosses) do alive[row.id] = true end
    for id in pairs(trails) do
        if not alive[id] then trails[id] = nil end
    end
    for id in pairs(immune_cache) do
        if not alive[id] then immune_cache[id] = nil end
    end
    for id in pairs(buff_cache) do
        if not alive[id] then buff_cache[id] = nil end
    end
    for id in pairs(hits) do
        if not alive[id] then hits[id] = nil end
    end
    scene_sync(list, core.get_update_time() or 0)
    body_sync(list, core.get_update_time() or 0)
end

function on_render()
    if not cfg.enabled then return end
    if #tracked == 0 and #bosses == 0 then
        stats.drawn = 0
        return
    end

    if core.render.set_depth then core.render.set_depth("world") end
    local p = core.render.painter()
    if not p then return end

    local screen_w, screen_h = core.render.screen_size()
    local res = (screen_h or 1080) / 1080
    local now = core.get_update_time() or 0
    still = core.ui.theme().reduce_motion == true

    local visible = {}
    local by_scene = scene.count > 0 and core.scene.is_active() == true and scene.items or {}
    for _, row in ipairs(tracked) do
        local s = not by_scene[row.id] and row.entity:is_valid() and locate(row.entity, row.id, now)
        if s then visible[#visible + 1] = s end
    end
    table.sort(visible, more_important)

    local bars = {}
    local threat_reads, details = THREAT_READS, cfg.detail_budget
    for _, s in ipairs(visible) do
        local info = s.info
        if not info.known and threat_reads > 0 and now >= info.threat_at then
            threat_reads = threat_reads - 1
            read_threat(s.entity, info, now)
        end
        if measure_bar(s, player_pos, res, now) then
            if not is_slim(s) then
                read_name(s.entity, info, now)
                if details > 0 then
                    details = details - 1
                    s.detailed = true
                end
            end
            bars[#bars + 1] = s
        end
    end
    local top = boss_bars(screen_w or 1920, res, now)
    local all = {}
    for _, s in ipairs(top) do all[#all + 1] = s end
    for _, s in ipairs(bars) do all[#all + 1] = s end
    refresh_details(all, now)

    local draw = cfg.style == "Classic" and draw_classic or draw_sharp
    for i = #bars, 1, -1 do draw(p, bars[i], now) end
    for _, s in ipairs(top) do draw(p, s, now) end

    stats.drawn = #bars + (next(by_scene) and scene.count or 0)
end

function on_area_change()
    scene_clear()
    body_clear()
    info_cache = {}
    immune_cache = {}
    buff_cache = {}
    hits = {}
    bosses = {}
    bosses_at = -math.huge
    tracked = {}
    trails = {}
end

function on_workspace()
    local kit = core.ui.kit

    kit.heading("Health Bars", {
        subtitle = "Bars over monsters with shield, attacks, danger tags and buffs",
        icon = icon("heart-pulse") or icon("activity"),
    })

    kit.grid(3, function(i)
        if i == 1 then
            kit.stat("Bars drawn", stats.drawn, { unit = "this frame" })
        elseif i == 2 then
            kit.stat("Monsters near", stats.scanned, { unit = "within " .. cfg.max_distance })
        else
            kit.stat("State", cfg.enabled and "on" or "off")
        end
    end, { min = 200 })

    kit.space(8)

    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("General", function()
                kit.field("Draw bars", function()
                    local ch, v = kit.toggle("enabled", cfg.enabled)
                    if ch then cfg.enabled = v; save() end
                end)
                kit.field("Range", function()
                    local ch, v = kit.number("dist", cfg.max_distance, { min = 10, max = 140, unit = "cells" })
                    if ch then cfg.max_distance = v; save() end
                end, { changed = cfg.max_distance ~= 70 })
                kit.field("Hide full health", function()
                    local ch, v = kit.toggle("hidefull", cfg.hide_full)
                    if ch then cfg.hide_full = v; save() end
                end, { detail = "Only show a bar once the monster is hurt" })
                kit.field("Fade with distance", function()
                    local ch, v = kit.toggle("fade", cfg.fade_far)
                    if ch then cfg.fade_far = v; save() end
                end)
            end)

            kit.card("Which monsters", function()
                kit.field("Normal", function()
                    local ch, v = kit.toggle("rnormal", cfg.show_normal)
                    if ch then cfg.show_normal = v; save() end
                end)
                kit.field("Magic", function()
                    local ch, v = kit.toggle("rmagic", cfg.show_magic)
                    if ch then cfg.show_magic = v; save() end
                end)
                kit.field("Rare", function()
                    local ch, v = kit.toggle("rrare", cfg.show_rare)
                    if ch then cfg.show_rare = v; save() end
                end)
                kit.field("Unique", function()
                    local ch, v = kit.toggle("runique", cfg.show_unique)
                    if ch then cfg.show_unique = v; save() end
                end)
            end)

            kit.card("Shape", function()
                kit.field("Width", function()
                    local ch, v = kit.number("bw", cfg.bar_width, { min = 24, max = 320, unit = "px" })
                    if ch then cfg.bar_width = v; save() end
                end, { changed = cfg.bar_width ~= 150 })
                kit.field("Height", function()
                    local ch, v = kit.number("bh", cfg.bar_height, { min = 3, max = 36, unit = "px" })
                    if ch then cfg.bar_height = v; save() end
                end, { changed = cfg.bar_height ~= 21 })
                kit.field("Height above monster", function()
                    local ch, v = kit.number("yo", cfg.y_offset, { min = 0, max = 220, unit = "px" })
                    if ch then cfg.y_offset = v; save() end
                end, { changed = cfg.y_offset ~= 12 })
                kit.field("Text size", function()
                    local ch, v = kit.number("ts", cfg.text_size, { min = 7, max = 34, unit = "px" })
                    if ch then cfg.text_size = v; save() end
                end, { changed = cfg.text_size ~= 17 })
                kit.field("Bigger for rare and unique", function()
                    local ch, v = kit.toggle("scale", cfg.scale_by_rarity)
                    if ch then cfg.scale_by_rarity = v; save() end
                end)
            end)

            kit.card("Rares, uniques and bosses", function()
                kit.field("Build-up bars", function()
                    local ch, v = kit.toggle("smeters", cfg.show_meters)
                    if ch then cfg.show_meters = v; save() end
                end, { detail = "Stun violet, freeze blue, electrocute yellow, pin green; glows when primed" })
                kit.field("Damage numbers", function()
                    local ch, v = kit.toggle("sdamage", cfg.show_damage)
                    if ch then cfg.show_damage = v; save() end
                end, { detail = "What the last hits took, next to the bar" })
                kit.reveal("bufftime", cfg.show_debuffs or cfg.show_monster_buffs, function()
                    kit.field("Buff timers", function()
                        local ch, v = kit.toggle("sbufftime", cfg.show_buff_time)
                        if ch then cfg.show_buff_time = v; save() end
                    end, { detail = "A ring around each icon runs down" })
                end)
                kit.reveal("impact", cfg.show_cast and cfg.style ~= "Classic", function()
                    kit.field("Hit timing", function()
                        local ch, v = kit.toggle("simpact", cfg.show_impact)
                        if ch then cfg.show_impact = v; save() end
                    end, { detail = "Red mark where a melee attack lands, with the time left" })
                end)
                kit.field("Boss bar", function()
                    local ch, v = kit.toggle("bossbar", cfg.boss_bar)
                    if ch then cfg.boss_bar = v; save() end
                end, { detail = "Large bar at the top of the screen" })
                kit.reveal("bosspos", cfg.boss_bar, function()
                    kit.field("Boss bar position", function()
                        local ch, v = kit.number("bossy", cfg.boss_y, { min = 30, max = 900, unit = "px" })
                        if ch then cfg.boss_y = v; save() end
                    end, { detail = "Distance from the top", changed = cfg.boss_y ~= 150 })
                end)
            end)
        else
            kit.card("What the bar shows", function()
                kit.field("Name", function()
                    local ch, v = kit.toggle("sname", cfg.show_name)
                    if ch then cfg.show_name = v; save() end
                end)
                kit.field("Level", function()
                    local ch, v = kit.toggle("slevel", cfg.show_level)
                    if ch then cfg.show_level = v; save() end
                end, { detail = "Next to the name" })
                kit.field("Health numbers", function()
                    local ch, v = kit.toggle("snum", cfg.show_numbers)
                    if ch then cfg.show_numbers = v; save() end
                end)
                kit.field("Immune", function()
                    local ch, v = kit.toggle("simmune", cfg.show_immune)
                    if ch then cfg.show_immune = v; save() end
                end, { detail = "Grey striped bar while a monster cannot be damaged" })
                kit.field("Runic Ward", function()
                    local ch, v = kit.toggle("sward", cfg.show_ward)
                    if ch then cfg.show_ward = v; save() end
                end, { detail = "The blue barrier that takes the damage first" })
                kit.field("Percent", function()
                    local ch, v = kit.toggle("spct", cfg.show_percent)
                    if ch then cfg.show_percent = v; save() end
                end)
                kit.field("Danger tags", function()
                    local ch, v = kit.toggle("stags", cfg.show_tags)
                    if ch then cfg.show_tags = v; save() end
                end, { detail = "Immunities and on-death effects" })
                kit.field("Debuffs", function()
                    local ch, v = kit.toggle("sdebuffs", cfg.show_debuffs)
                    if ch then cfg.show_debuffs = v; save() end
                end, { detail = "Ailments and curses on the monster" })
                kit.reveal("mine", cfg.show_debuffs, function()
                    kit.field("Highlight mine", function()
                        local ch, v = kit.toggle("mark", cfg.mark_mine)
                        if ch then cfg.mark_mine = v; save() end
                    end, { detail = "Fills the chips of debuffs you applied" })
                end)
                kit.field("Monster buffs", function()
                    local ch, v = kit.toggle("smbuffs", cfg.show_monster_buffs)
                    if ch then cfg.show_monster_buffs = v; save() end
                end, { detail = "What the monster grants itself, in a second row" })
                kit.reveal("buffcount", cfg.show_debuffs or cfg.show_monster_buffs, function()
                    kit.field("Most per row", function()
                        local ch, v = kit.number("maxbuffs", cfg.max_buffs, { min = 1, max = 6 })
                        if ch then cfg.max_buffs = v; save() end
                    end, { changed = cfg.max_buffs ~= 3 })
                end)
                kit.field("Casting", function()
                    local ch, v = kit.toggle("scast", cfg.show_cast)
                    if ch then cfg.show_cast = v; save() end
                end)
            end)

            kit.card("Look", function()
                kit.field("Style", function()
                    local ch, i = kit.dropdown("style", STYLES, cfg.style == "Classic" and 2 or 1)
                    if ch then cfg.style = STYLES[i]; save() end
                end, { detail = "Sharp has slanted bars, hit flashes and an attack bar" })
                kit.reveal("sharp", cfg.style ~= "Classic", function()
                    kit.field("Slim bars for normal and magic", function()
                        local ch, v = kit.toggle("slim", cfg.slim_small)
                        if ch then cfg.slim_small = v; save() end
                    end, { detail = "Without name, numbers and buffs" })
                    kit.field("Buff icons", function()
                        local ch, v = kit.toggle("bicons", cfg.buff_icons)
                        if ch then cfg.buff_icons = v; save() end
                    end, { detail = "The game's own icons instead of text" })
                end)
                kit.reveal("classic", cfg.style == "Classic", function()
                    kit.field("Frosted glass", function()
                        local ch, v = kit.toggle("glass", cfg.glass)
                        if ch then cfg.glass = v; save() end
                    end, { detail = "Blurs the game behind each bar" })
                end)
                kit.field("Glowing bars", function()
                    local ch, v = kit.toggle("glow", cfg.glow)
                    if ch then cfg.glow = v; save() end
                end, { detail = "On rare and unique monsters" })
                kit.field("Glowing monsters", function()
                    local ch, v = kit.toggle("body_glow", cfg.body_glow)
                    if ch then cfg.body_glow = v; save() end
                end, { detail = "Rares shine gold, uniques orange" })
                kit.reveal("body_glow_more", cfg.body_glow, function()
                    kit.field("Sharp edge", function()
                        local ch, v = kit.toggle("body_edge", cfg.body_edge)
                        if ch then cfg.body_edge = v; save() end
                    end, { detail = "A line around the monster" })
                    kit.field("Glow size", function()
                        local ch, v = kit.number("body_glow_size", cfg.body_glow_size, { min = 4, max = 60 })
                        if ch then cfg.body_glow_size = v; save() end
                    end)
                end)
                kit.field("Detail reads per frame", function()
                    local ch, v = kit.number("detail", cfg.detail_budget, { min = 0, max = 80 })
                    if ch then cfg.detail_budget = v; save() end
                end, {
                    detail = "Caps how many monsters get buffs and casting read each frame",
                    changed = cfg.detail_budget ~= 24,
                })
            end)

            kit.card("Danger tags", function()
                kit.text("A badge appears for the most dangerous traits a monster carries, " ..
                    "at most four per bar in this order:", { muted = true })
                kit.space(4)
                local labels = {}
                for i = 1, 12 do
                    local badge = TAG_BADGES[TAG_ORDER[i]]
                    if badge then labels[#labels + 1] = badge[1] end
                end
                kit.chips("tagpreview", labels, { removable = false })
            end)
        end
    end)
end

load()
