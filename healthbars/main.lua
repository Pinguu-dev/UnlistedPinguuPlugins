local cfg = {
    enabled = true,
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
    glow = true,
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
    normal  = { tint = { 206, 200, 188, 255 }, frame = 0,   scale = 0.80, rank = 1, label = "Normal" },
    magic   = { tint = { 98, 138, 206, 255 },  frame = 1.5, scale = 0.95, rank = 2, label = "Magic" },
    rare    = { tint = { 222, 188, 84, 255 },  frame = 2,   scale = 1.12, rank = 3, label = "Rare" },
    unique  = { tint = { 212, 110, 52, 255 },  frame = 3,   scale = 1.30, rank = 4, label = "Unique" },
}

local LIFE, LIFE_BACK = { 150, 36, 30, 250 }, { 34, 15, 13, 235 }
local LIFE_LO = { 214, 78, 78, 255 }
local LOST = { 206, 160, 116, 235 }
local ES_COLOR, ES_BACK = { 70, 110, 170, 250 }, { 17, 25, 38, 235 }
local ES_CHIP = { 146, 176, 220, 255 }
local WARD_COLOR, WARD_BACK = { 92, 84, 176, 250 }, { 23, 20, 42, 235 }
local WARD_CHIP = { 172, 166, 228, 255 }
local DARK, LINE = { 14, 12, 11, 235 }, { 104, 94, 80, 230 }
local CLEAR = { 0, 0, 0, 0 }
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
local IMPACT_COLOR = { 240, 58, 70, 255 }
local CAST_COLOR = { 214, 158, 84, 255 }
local WHITE = { 255, 255, 255, 255 }
local IMMUNE_FILL = { 92, 88, 82, 250 }
local IMMUNE = { "IMMUNE", { 226, 218, 202, 255 } }
local GROUP_NEAR, GROUP_FAR = 200, 250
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
local plates = {}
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
    if not cfg.buff_icons or not name then return nil end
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

-- From the outside in: a dark line, the rarity, a lighter line.
local function frame_parts(x, y, w, h, thick, tint, line, alpha)
    local parts = {}
    local function rect(out, fill, border, width)
        parts[#parts + 1] = { "rect", x = x - out, y = y - out, w = w + 2 * out, h = h + 2 * out, fill = fill, border = border, border_width = width }
    end
    rect(thick + 2, with_alpha(DARK, alpha))
    if thick > 0 then rect(1.5 + thick / 2, nil, with_alpha(tint, alpha), thick) end
    rect(1, nil, with_alpha(line or thick > 0 and lerp(tint, WHITE, 0.33) or LINE, alpha * (thick > 0 and 0.8 or 1)), 1)
    return parts
end

local function draw_frame(p, ...)
    for _, r in ipairs(frame_parts(...)) do
        p:rect(r.x, r.y, r.w, r.h, { color = r.fill or CLEAR, border = r.border, border_width = r.border_width })
    end
end

local function frame_width(style, res)
    return style.frame > 0 and math.max(1, math.floor(style.frame * res + 0.5)) or 0
end

local function draw_bar(p, x, y, w, h, share, color, back, alpha, trail)
    p:rect(x, y, w, h, { color = with_alpha(back, alpha) })
    if trail and trail > share + 0.002 then p:rect(x, y, w * trail, h, { color = with_alpha(LOST, alpha) }) end
    if share > 0 then p:rect(x, y, math.max(w * share, 1), h, { color = with_alpha(color, alpha) }) end
end

local function draw_badge(p, x, y, text, color, size, alpha, strong)
    local tw = p:measure(text, { size = size, font = "semibold" })
    local w = tw + size * 0.9
    local h = size + size * 0.55
    p:rect(x, y, w, h, {
        color = with_alpha(strong and lerp(DARK, color, 0.45) or DARK, alpha),
        rounding = 2,
        border = with_alpha(strong and WHITE or LINE, (strong and 0.7 or 1) * alpha),
        border_width = 1,
    })
    p:text(x + w * 0.5, y + (h - size) * 0.5 - 1, text, {
        size = size,
        font = "semibold",
        color = with_alpha(strong and WHITE or color, alpha),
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
            color = with_alpha(DARK, alpha),
            rounding = 2,
            border = with_alpha(LINE, alpha),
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

local function draw_numbers(p, s, below)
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

local function is_major(s)
    return s.style.rank >= 3 or s.info.boss
end

local function is_slim(s)
    return cfg.slim_small and s.style.rank < 3 and not s.info.boss
end

local function is_plain(s)
    return is_slim(s) and s.style.rank == 1
end

local function tags_of(s)
    local tags = {}
    if s.immune then tags[1] = IMMUNE end
    if cfg.show_tags and not is_plain(s) then
        for i = 1, math.min(#s.info.tags, 4) do tags[#tags + 1] = TAG_BADGES[s.info.tags[i]] end
    end
    return tags
end

-- A pack tells once what its monsters have in common; a rare, a unique and a boss always name their own traits.
local function share_tags(bars)
    local told, kept = {}, {}
    for _, s in ipairs(bars) do
        s.tags = {}
        for _, tag in ipairs(tags_of(s)) do
            local word = tag[1]
            local key, places = s.id .. word, told[word] or {}
            local reach, free = plates[key] and GROUP_NEAR or GROUP_FAR, true
            for _, at in ipairs(places) do
                if (s.hx - at.hx) ^ 2 + (s.hy - at.hy) ^ 2 < reach * reach then free = false end
            end
            if not kept[key] and (free or is_major(s) and tag ~= IMMUNE) then
                told[word], places[#places + 1], kept[key] = places, s, true
                s.tags[#s.tags + 1] = tag
            end
        end
    end
    plates = kept
end

local function draw_chips(p, s, below)
    local words = {}
    for _, tag in ipairs(s.tags) do words[#words + 1] = tag end
    if cfg.show_numbers and not is_plain(s) then
        if s.ward_fraction > 0 then words[#words + 1] = { "WARD " .. short_number(s.ward), WARD_CHIP } end
        if s.es_fraction > 0 then words[#words + 1] = { "ES " .. short_number(s.es), ES_CHIP } end
    end
    if #words == 0 then return below end

    local size = s.ts * 0.7
    local gap, h = size * 0.9, size * 1.55
    local widths, w = {}, gap * #words
    for i, c in ipairs(words) do
        widths[i] = p:measure(c[1], { size = size, font = "semibold" })
        w = w + widths[i]
    end
    local x = s.sx - w * 0.5
    p:rect(x, below, w, h, { color = with_alpha(DARK, s.alpha), rounding = 2, border = with_alpha(LINE, s.alpha), border_width = 1 })
    x = x + gap * 0.5
    for i, c in ipairs(words) do
        p:text(x, below + (h - size) * 0.5 - 1, c[1], { size = size, font = "semibold", color = with_alpha(lerp(c[2], LINE, 0.15), s.alpha) })
        x = x + widths[i] + gap
        if i < #words then p:circle(x - gap * 0.5, below + h * 0.5, math.max(1, s.res), { color = with_alpha(LINE, s.alpha) }) end
    end
    return below + h + 4 * s.res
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
    local x, w, h = s.x, s.w, math.max(3, math.floor(s.h * 0.2))
    for _, m in ipairs(cached.meters) do
        if m.primed then p:glow(x, below + 2, w, h, { color = with_alpha(m.color, 0.6 * s.alpha), size = 6 * s.scale }) end
        draw_frame(p, x, below + 2, w, h, 0, nil, m.primed and WHITE or nil, s.alpha)
        draw_bar(p, x, below + 2, w, h, m.fraction, lerp(m.color, DARK, 0.2), DARK, s.alpha)
        below = below + h + 4 + 3 * s.res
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
    p:text(s.x + s.w + 12 * s.res, s.y + (s.h - size) * 0.5 - 1, "-" .. short_number(math.floor(hit.amount)), {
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

-- Life with the shield and the ward as strips above it, all in one frame. Returns where the frame ends.
local function draw_body(p, s, x, y, w, h, now)
    local style, alpha = s.style, s.alpha
    local trail, flash = trail_of(s.id, s.fraction, now)
    local strip = math.max(3, math.floor(h * 0.3))
    local es_y = s.es_fraction > 0 and y - strip - 1 or y
    local top = s.ward_fraction > 0 and es_y - strip - 1 or es_y
    local thick = frame_width(style, s.res)
    local out = thick + 2

    if cfg.glow and style.rank >= 3 then
        p:glow(x - out, top - out, w + 2 * out, y + h - top + 2 * out, { color = with_alpha(style.tint, (0.16 + flash * 0.25) * alpha), size = 8 * s.scale, rounding = 2 })
    end
    if s.fraction < LOW_LIFE and not s.immune and not is_slim(s) then
        local beat = still and 0.6 or 0.5 + 0.5 * math.sin(now / 1000 * 7)
        p:glow(x - out, top - out, w + 2 * out, y + h - top + 2 * out, { color = with_alpha(LIFE_LO, beat * 0.5 * alpha), size = 10 * s.scale, rounding = 2 })
    end

    draw_frame(p, x, top, w, y + h - top, thick, style.tint, nil, alpha)
    if s.ward_fraction > 0 then draw_bar(p, x, top, w, strip, s.ward_fraction, WARD_COLOR, WARD_BACK, alpha) end
    if s.es_fraction > 0 then draw_bar(p, x, es_y, w, strip, s.es_fraction, ES_COLOR, ES_BACK, alpha) end
    draw_bar(p, x, y, w, h, s.fraction, lerp(s.immune and IMMUNE_FILL or LIFE, WHITE, flash * 0.35), LIFE_BACK, alpha, trail)
    s.top = top - out
    return y + h + out
end

local function slim_size(w, h, magic)
    return math.floor(w * (magic and 0.72 or 0.62) + 0.5), math.max(4, math.floor(h * (magic and 0.4 or 0.32) + 0.5))
end

local function draw_slim(p, s, now)
    local w, h = slim_size(s.w, s.h, s.style.rank == 2)
    local x, y = math.floor(s.sx - w * 0.5 + 0.5), s.y + s.h - h
    draw_chips(p, s, draw_body(p, s, x, y, w, h, now) + 3 * s.res)
end

local function draw_monster(p, s, now)
    if is_slim(s) then return draw_slim(p, s, now) end
    if (s.info.boss or s.style.rank == 4) and not s.fixed then
        s.w = math.floor(s.w * 1.35 + 0.5)
        s.x = math.floor(s.sx - s.w * 0.5 + 0.5)
        s.ts = s.ts * 1.12
    end
    local x, y, w, h, alpha = s.x, s.y, s.w, s.h, s.alpha
    local bottom = draw_body(p, s, x, y, w, h, now)
    for i = 1, 3 do
        p:rect(math.floor(x + w * i / 4), y, 1, h, { color = { 0, 0, 0, 90 * alpha } })
    end
    draw_name(p, s)

    draw_damage(p, s, now)
    local below = draw_numbers(p, s, draw_meters(p, s, bottom + 3 * s.res))
    local cast, skill, impact, impact_s
    if s.detailed then cast, skill, impact, impact_s = read_cast(s.entity, cfg.show_impact and is_major(s)) end
    if cast then
        local cw, ch = w * 0.6, math.max(3, 4 * s.res)
        local cx = s.sx - cw * 0.5
        below = below + 2
        draw_frame(p, cx, below, cw, ch, 0, nil, nil, alpha)
        draw_bar(p, cx, below, cw, ch, cast, lerp(CAST_COLOR, LIFE_LO, cast), DARK, alpha)
        if impact then
            local mx = cx + cw * impact
            p:rect(mx - 2.5, below - 4, 5, ch + 8, { color = { 8, 9, 12, 230 * alpha }, rounding = 1 })
            p:rect(mx - 1.5, below - 3, 3, ch + 6, { color = with_alpha(IMPACT_COLOR, alpha), rounding = 1 })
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
local scene = { layer = nil, looks = nil, broken = false, items = {}, count = 0 }

local function fade_step(x, y)
    if not cfg.fade_far or not player_pos then return SCENE_FADES end
    local far = cfg.max_distance * 10.87
    local dist = math.sqrt((x - player_pos.x) ^ 2 + (y - player_pos.y) ^ 2)
    local alpha = math.max(0.35, math.min(1, 1 - math.max(0, dist / far - 0.6) * 1.5))
    return math.floor((alpha - 0.35) / 0.65 * SCENE_FADES + 0.5)
end

local function scene_looks()
    local _, screen_h = core.render.screen_size()
    local res = (screen_h or 1080) / 1080
    local wanted = table.concat({ res, cfg.bar_width, cfg.bar_height, cfg.y_offset, tostring(cfg.scale_by_rarity) }, ",")
    if scene.looks == wanted then return nil end
    for _, rarity in ipairs({ "normal", "magic" }) do
        local style, magic = RARITY[rarity], rarity == "magic"
        local scale = (cfg.scale_by_rarity and style.scale or 1) * res
        local w, h = slim_size(math.floor(cfg.bar_width * scale + 0.5), math.floor(cfg.bar_height * scale + 0.5), magic)
        local x, y = -math.floor(w * 0.5 + 0.5), -math.floor(cfg.y_offset * res + 0.5) - h
        for step = 0, SCENE_FADES do
            local alpha = 0.35 + 0.65 * step / SCENE_FADES
            local parts = frame_parts(x, y, w, h, frame_width(style, res), style.tint, nil, alpha)
            parts[#parts + 1] = { "bar", x = x, y = y, w = w, h = h, share = { source = "life" }, track = with_alpha(LIFE_BACK, alpha), fill = with_alpha(LOST, alpha), ease = 0.6 }
            parts[#parts + 1] = { "bar", x = x, y = y, w = w, h = h, share = { source = "life" }, track = CLEAR, fill = with_alpha(LIFE, alpha) }
            local ok, why = core.scene.look(rarity .. step, parts)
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
    if not cfg.slim_small or cfg.hide_full then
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

function on_tick(stage)
    if stage ~= core.stage.IN_GAME or not cfg.enabled then
        scene_clear()
        tracked = {}
        bosses = {}
        return
    end
    read_bosses(core.get_update_time() or 0)

    local me = core.object_manager.get_local_player()
    if not me or not me:is_valid() then
        scene_clear()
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

    share_tags(bars)
    for _, s in ipairs(top) do s.tags = tags_of(s) end
    for i = #bars, 1, -1 do draw_monster(p, bars[i], now) end
    for _, s in ipairs(top) do draw_monster(p, s, now) end

    stats.drawn = #bars + (next(by_scene) and scene.count or 0)
end

function on_area_change()
    scene_clear()
    info_cache = {}
    immune_cache = {}
    buff_cache = {}
    hits = {}
    bosses = {}
    bosses_at = -math.huge
    tracked = {}
    trails = {}
    plates = {}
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
                kit.reveal("impact", cfg.show_cast, function()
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
                end, { detail = "Grey bar and a small sign while a monster cannot be damaged" })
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
                kit.field("Slim bars for normal and magic", function()
                    local ch, v = kit.toggle("slim", cfg.slim_small)
                    if ch then cfg.slim_small = v; save() end
                end, { detail = "Without name, numbers and buffs" })
                kit.field("Buff icons", function()
                    local ch, v = kit.toggle("bicons", cfg.buff_icons)
                    if ch then cfg.buff_icons = v; save() end
                end, { detail = "The game's own icons instead of text" })
                kit.field("Glow on rare and unique", function()
                    local ch, v = kit.toggle("glow", cfg.glow)
                    if ch then cfg.glow = v; save() end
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
                kit.text("A small sign names the most dangerous traits of a monster, at most four in this order. " ..
                    "A pack shows each one once.", { muted = true })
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
