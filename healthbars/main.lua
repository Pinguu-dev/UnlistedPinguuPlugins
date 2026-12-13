local cfg = {
    enabled = true,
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
    show_percent = true,
    show_tags = true,
    show_debuffs = true,
    show_monster_buffs = true,
    mark_mine = true,
    show_cast = true,
    glass = true,
    glow = true,
    fade_far = true,
    scale_by_rarity = true,
    detail_budget = 24,
    max_buffs = 3,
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
local TRACK = { 14, 16, 20, 205 }
local INK = { 236, 238, 243, 255 }
local SHADOW = { 0, 0, 0, 190 }

local TAG_BADGES = {
    proximity_shield   = { "PROX", { 150, 190, 255, 255 } },
    cannot_be_damaged  = { "IMMUNE", { 255, 120, 120, 255 } },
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
    "cannot_be_damaged", "cannot_die", "proximity_shield", "explodes_on_death",
    "detonates_corpses", "volatile", "revives", "spawns_on_death", "empowers_on_death",
    "reflects_ailments", "reflects_curses", "elemental_equilibrium", "always_crit",
    "corrupted_blood", "drains_flasks", "limits_recovery", "aura", "shares_damage_with_pack",
    "ally_guard", "imprisons", "summons", "hexproof", "curse_immune", "cycling_resistance",
    "spell_resistant", "physical_damage_reduction", "blocks", "evasive", "regenerates_life",
    "extra_life", "fast", "stealth",
}

local info_cache = {}
local trails = {}
local CONFIG_VERSION = 5
local detail_budget = 0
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

local function monster_info(entity, id)
    local cached = info_cache[id]
    if cached then return cached end

    local info = { tags = {}, level = nil, boss = false, name = nil }
    local threat = entity:get_threat()
    if threat then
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
    info.name = entity:get_name()
    info_cache[id] = info
    return info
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

local function collect_buffs(entity)
    local debuffs, buffs = {}, {}
    local seen = {}

    local details = entity:get_buff_details()
    if type(details) == "table" then
        for _, b in ipairs(details) do
            local name = b.display_name
            if not b.invisible and type(name) == "string" and name ~= "" and not seen[name] then
                seen[name] = true
                local label = label_of(name, b.charges, b.show_count)
                if b.debuff then
                    if cfg.show_debuffs then
                        local rank, color = debuff_kind(name)
                        local mine = b.from_you == true
                        debuffs[#debuffs + 1] = { label, color, rank = mine and rank - 0.5 or rank, mine = mine }
                    end
                elseif cfg.show_monster_buffs then
                    buffs[#buffs + 1] = { label, BUFF_COLOR, rank = 0, mine = false }
                end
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
        t = { value = fraction, hold = 0, last = now }
        trails[id] = t
        return t.value
    end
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
    return t.value
end

local function draw_bar(p, entity, id, player_pos, res, now)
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
    if cfg.hide_full and fraction >= 1 and es_fraction <= 0 then return false end

    local rarity = entity:get_rarity() or "normal"
    if not rarity_wanted(rarity) then return false end

    local hx, hy, hz = head_point(entity)
    if not hx then return false end
    local sx, sy, on_screen = core.render.world_to_screen(hx, hy, hz)
    if not on_screen then return false end

    local style = RARITY[rarity] or RARITY.normal
    local info = monster_info(entity, id)

    local alpha = 1.0
    if cfg.fade_far and player_pos then
        local dx = hx - player_pos.x
        local dy = hy - player_pos.y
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
    local x = math.floor(sx - w * 0.5 + 0.5)
    local y = math.floor(sy - cfg.y_offset * res - h + 0.5)
    local r = h * 0.5
    local ts = cfg.text_size * res * (0.82 + 0.18 * style.scale)

    if cfg.show_name and info.name then
        local name = info.name
        local nw, nh = p:measure(name, { size = ts, font = "semibold" })
        local lvl_text = (cfg.show_level and info.level) and tostring(info.level) or nil
        local lvl_w = 0
        local gap = ts * 0.4
        if lvl_text then
            lvl_w = p:measure(lvl_text, { size = ts * 0.78, font = "bold" }) + ts * 0.75
        end
        local total = nw + (lvl_text and (lvl_w + gap) or 0)
        local ny = y - nh - ts * 0.35
        local nx = sx - total * 0.5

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

    if cfg.glow and style.rank >= 3 then
        p:glow(x, y, w, h, {
            color = with_alpha(style.tint, 0.45 * alpha),
            size = 10 * scale,
            rounding = r,
        })
    end

    p:rect(x - 2, y - 1, w + 4, h + 4, {
        color = { 0, 0, 0, 120 * alpha },
        rounding = r + 2,
    })

    if cfg.glass then
        p:glass(x - 1, y - 1, w + 2, h + 2, { rounding = r + 1, ink = 0.55 })
    end

    p:rect(x, y, w, h, {
        gradient = { with_alpha({ 8, 9, 12, 255 }, 0.92 * alpha), with_alpha({ 26, 28, 34, 255 }, 0.92 * alpha) },
        vertical = true,
        rounding = r,
    })

    local inner_x = x + 2
    local inner_y = y + 2
    local inner_w = w - 4
    local inner_h = h - 4
    local ir = inner_h * 0.5

    local trail = trail_of(id, fraction, now)
    if trail > fraction + 0.002 then
        p:rect(inner_x, inner_y, inner_w * trail, inner_h, {
            color = with_alpha({ 255, 236, 200, 255 }, 0.75 * alpha),
            rounding = ir,
        })
    end

    local fill = life_color(fraction)
    local fw = inner_w * fraction
    if fw >= 1 then
        p:rect(inner_x, inner_y, math.max(fw, inner_h), inner_h, {
            gradient = {
                with_alpha(lerp(fill, { 255, 255, 255, 255 }, 0.28), alpha),
                with_alpha(lerp(fill, { 0, 0, 0, 255 }, 0.30), alpha),
            },
            vertical = true,
            rounding = ir,
        })
        p:rect(inner_x + ir * 0.6, inner_y + 1, math.max(fw - ir * 1.2, 1), inner_h * 0.34, {
            color = { 255, 255, 255, 46 * alpha },
            rounding = inner_h * 0.17,
        })
    end

    if style.rank >= 3 and w > 60 then
        for i = 1, 9 do
            local tx = inner_x + inner_w * i / 10
            p:line(tx, inner_y + 1, tx, inner_y + inner_h - 1, {
                thickness = 1,
                color = { 0, 0, 0, 70 * alpha },
            })
        end
    end

    if es_fraction > 0 then
        local eh = math.max(2, math.floor(inner_h * 0.32))
        p:rect(inner_x, inner_y, inner_w * es_fraction, eh, {
            gradient = { with_alpha({ 170, 225, 255, 255 }, alpha), with_alpha(ES_COLOR, alpha) },
            rounding = eh * 0.5,
        })
    end

    p:rect(x, y, w, h, {
        color = { 0, 0, 0, 0 },
        rounding = r,
        border = with_alpha(style.tint, (style.rank >= 3 and 0.95 or 0.6) * alpha),
        border_width = style.rank >= 3 and 1.5 or 1,
    })

    local below = y + h + 5 * res

    if cfg.show_numbers or cfg.show_percent then
        local parts = {}
        if cfg.show_numbers then
            parts[#parts + 1] = short_number(current) .. " / " .. short_number(max_life)
        end
        if cfg.show_percent then
            parts[#parts + 1] = string.format("%d%%", math.floor(fraction * 100 + 0.5))
        end
        local text = table.concat(parts, "   ")
        local size = h * 0.74
        if size >= 11 then
            p:text(sx, y + (h - size) * 0.5 - 1, text, {
                size = size,
                font = "bold",
                color = with_alpha(INK, alpha),
                align = "center",
                outline = with_alpha({ 0, 0, 0, 230 }, alpha),
            })
        else
            p:text(sx, below, text, {
                size = ts * 0.8,
                font = "semibold",
                color = with_alpha(INK, alpha),
                align = "center",
                outline = with_alpha(SHADOW, alpha),
            })
            below = below + ts
        end
    end

    local chips = {}
    if cfg.show_cast and detail_budget > 0 then
        detail_budget = detail_budget - 1
        local action = entity:get_action_state()
        if action and action.attacking then
            chips[#chips + 1] = { "CASTING", { 255, 186, 92, 255 } }
        end
    end
    if es_fraction > 0 and cfg.show_numbers then
        chips[#chips + 1] = { "ES " .. short_number(es.current or 0), ES_COLOR }
    end
    if cfg.show_tags then
        for i = 1, math.min(#info.tags, 4) do
            local badge = TAG_BADGES[info.tags[i]]
            if badge then chips[#chips + 1] = badge end
        end
    end

    if #chips > 0 then
        local size = ts * 0.7
        local spacing = 4 * res
        local widths = {}
        local total = 0
        for i, c in ipairs(chips) do
            local bw = p:measure(c[1], { size = size, font = "semibold" }) + size * 0.9
            widths[i] = bw
            total = total + bw + spacing
        end
        local bx = sx - (total - spacing) * 0.5
        local bh = size + size * 0.55
        for i, c in ipairs(chips) do
            draw_badge(p, bx, below, c[1], c[2], size, alpha)
            bx = bx + widths[i] + spacing
        end
        below = below + bh + 4 * res
    end

    if (cfg.show_debuffs or cfg.show_monster_buffs) and detail_budget > 0 then
        detail_budget = detail_budget - 1
        local debuffs, buffs = collect_buffs(entity)
        local size = ts * 0.62
        local spacing = 3 * res
        local row_h = size + size * 0.55

        local function draw_row(list, row_alpha)
            if #list == 0 then return end
            local widths = {}
            local total = 0
            for i, c in ipairs(list) do
                local bw = p:measure(c[1], { size = size, font = "semibold" }) + size * 0.9
                widths[i] = bw
                total = total + bw + spacing
            end
            local bx = sx - (total - spacing) * 0.5
            for i, c in ipairs(list) do
                draw_badge(p, bx, below, c[1], c[2], size, alpha * row_alpha, c.mine and cfg.mark_mine)
                bx = bx + widths[i] + spacing
            end
            below = below + row_h + 3 * res
        end

        draw_row(debuffs, 1.0)
        draw_row(buffs, 0.85)
    end

    return true
end

local tracked = {}
local player_pos = nil

function on_tick(stage)
    if stage ~= core.stage.IN_GAME or not cfg.enabled then
        tracked = {}
        return
    end

    local me = core.object_manager.get_local_player()
    if not me or not me:is_valid() then
        tracked = {}
        return
    end
    player_pos = me:get_world_position()

    local monsters = core.object_manager.get_entities({
        kind = "monster",
        max_distance = cfg.max_distance,
    })
    if type(monsters) ~= "table" then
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
    for id in pairs(trails) do
        if not alive[id] then trails[id] = nil end
    end
end

function on_render()
    if not cfg.enabled then return end
    if #tracked == 0 then
        stats.drawn = 0
        return
    end

    local p = core.render.painter()
    if not p then return end

    detail_budget = cfg.detail_budget

    local _, screen_h = core.render.screen_size()
    local res = (screen_h or 1080) / 1080
    local now = core.get_update_time() or 0

    local drawn = 0
    for _, row in ipairs(tracked) do
        local m = row.entity
        if m:is_valid() and draw_bar(p, m, row.id, player_pos, res, now) then
            drawn = drawn + 1
        end
    end

    stats.drawn = drawn
end

function on_area_change()
    info_cache = {}
    tracked = {}
    trails = {}
end

function on_workspace()
    local kit = core.ui.kit

    kit.heading("Health Bars", {
        subtitle = "Glass bars over monsters with shield, danger tags and buffs",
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
                kit.field("Frosted glass", function()
                    local ch, v = kit.toggle("glass", cfg.glass)
                    if ch then cfg.glass = v; save() end
                end, { detail = "Blurs the game behind each bar" })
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
