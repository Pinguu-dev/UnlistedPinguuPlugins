local W = require("bot.widgets")
local Parts = require("bot.parts")

local F = {}

local kit = require("kit")

local READ_MS = 125
local PICTURE_H = 104
local SPAM_WHEN = { "Always", "Any enemy is near", "Magic or better is near", "Rare or better is near", "Unique or boss is near" }
local MODE_TOGGLE, MODE_ALWAYS, MODE_OFF = 1, 2, 3
local LAYER_BACK, LAYER_LIQUID, LAYER_GLASS = 1, 2, 0
local RARITY = {
    normal = { 210, 212, 220, 255 }, magic = { 140, 150, 255, 255 }, rare = { 255, 240, 120, 255 }, unique = { 225, 130, 70, 255 },
}
local KINDS = {
    life = { title = "Life flask", on = "life_on", pct = "life_pct", spam = "life_spam", color = { 226, 74, 80, 255 }, column = 0 },
    mana = { title = "Mana flask", on = "mana_on", pct = "mana_pct", spam = "mana_spam", color = { 82, 138, 246, 255 }, column = 1 },
}
local RESET = { "grace", "life_on", "life_pct", "use_es", "mana_on", "mana_pct", "life_spam", "mana_spam", "spam_when", "spam_range", "spam_ms", "check_buff" }

local art = {}
local data = { at = -math.huge, flasks = {}, charms = {}, worn = {}, charms_next = false }

local function faded(c, a)
    return { c[1], c[2], c[3], a }
end

local function art_of(item)
    local key = item and item.visual_id
    if key == nil then return nil end
    if art[key] == nil then
        local row = core.data.get("ItemVisualIdentity:" .. tostring(key))
        art[key] = row and row.DDSFile or false
    end
    return art[key] or nil
end

local function title_of(item)
    if item.unique_name and item.unique_name ~= "" then return item.unique_name end
    return item.name or "Flask"
end

local function read_charms()
    data.charms = {}
    for _, c in ipairs(core.charms.get() or {}) do
        local item = data.worn[c.slot + 1] or c.item
        if item and c.max_charges then data.charms[#data.charms + 1] = { live = c, item = item } end
    end
end

local function read_flasks()
    data.flasks, data.worn = {}, {}
    local me = core.object_manager.get_local_player()
    data.vitals = me and me:get_vitals() or nil
    local live = {}
    for _, f in ipairs(core.flasks.get() or {}) do live[f.slot] = f end
    for _, item in ipairs(core.inventory.get_items("flasks") or {}) do
        data.worn[item.x] = item
        for kind, k in pairs(KINDS) do
            if item.x == k.column then data.flasks[kind] = { item = item, live = live[k.column + 1] or {} } end
        end
    end
end

local function read()
    local now = core.get_update_time()
    if now - data.at < READ_MS then return end
    data.at = now
    if data.charms_next then read_charms() else read_flasks() end
    data.charms_next = not data.charms_next
end

local function pool_percent(pool)
    if not pool or not pool.max then return nil end
    local usable = pool.max - (pool.reserved or 0)
    if usable <= 0 then return nil end
    return math.max(0, math.min(1, pool.current / usable))
end

local function draw_picture(p, x, y, w, h, path, fill)
    for _, layer in ipairs({ LAYER_BACK, LAYER_LIQUID, LAYER_GLASS }) do
        local share = layer == LAYER_LIQUID and fill or 1
        if share > 0 then
            p:image(x, y + h * (1 - share), path, { width = w, height = h * share, uv = { layer / 3, 1 - share, (layer + 1) / 3, 1 } })
        end
    end
end

local function draw_flask(p, theme, kind, s)
    local k, f = KINDS[kind], data.flasks[kind]
    local width, h = p:size()
    local pw = h * 0.5
    p:rect(0, 0, pw + 12, h, { color = { 0, 0, 0, 60 }, rounding = 8, border = faded(theme.muted, 50), border_width = 1 })
    local x = pw + 28
    if not f then
        p:text(x, h * 0.5 - 8, "No " .. kind .. " flask equipped", { size = 13, color = theme.muted })
        return
    end
    local charges, max = f.live.charges or 0, f.live.max_charges or 0
    local per_use = f.live.per_use or 0
    local fill = max > 0 and math.min(1, charges / max) or 0
    local path = art_of(f.item)
    if path then draw_picture(p, 6, 4, (h - 8) * 0.5, h - 8, path, fill) end

    p:text(x, 2, title_of(f.item), { size = 15, font = "semibold", color = RARITY[f.item.rarity or "normal"] or RARITY.normal })
    local uses = per_use > 0 and math.floor(charges / per_use) or 0
    local text = f.live.active and "Working" or uses > 0 and (uses .. (uses == 1 and " use left" or " uses left")) or "Empty"
    p:text(x, 24, text, { size = 12, color = f.live.active and theme.success or uses > 0 and theme.text2 or theme.warning })

    local bw = width - x
    p:text(x + bw, 24, charges .. " / " .. max, { size = 12, font = "mono", color = theme.muted, align = "right" })
    p:rect(x, 42, bw, 6, { color = faded(theme.muted, 45), rounding = 3 })
    if fill > 0 then p:rect(x, 42, math.max(6, bw * fill), 6, { color = theme.accent, rounding = 3 }) end
    if per_use > 0 and max / per_use <= 12 then
        for i = 1, math.ceil(max / per_use) - 1 do
            local tx = x + bw * i * per_use / max
            p:line(tx, 42, tx, 48, { thickness = 2, color = { 0, 0, 0, 150 } })
        end
    end

    local es = kind == "life" and s.use_es:get()
    local pool = data.vitals and (es and data.vitals.energy_shield or data.vitals[kind])
    local now = pool_percent(pool)
    local label = es and "Energy shield" or kind == "life" and "Life" or "Mana"
    p:text(x, 60, label, { size = 12, color = theme.text2 })
    p:text(x + bw, 60, now and string.format("%d%%", math.floor(now * 100 + 0.5)) or "-", { size = 12, font = "mono", color = theme.muted, align = "right" })
    p:rect(x, 79, bw, 10, { color = faded(theme.muted, 45), rounding = 5 })
    if now and now > 0 then p:rect(x, 79, math.max(10, bw * now), 10, { color = es and theme.info or k.color, rounding = 5 }) end
    if s[k.on]:get() then
        local mx = x + bw * s[k.pct]:get() / 100
        p:line(mx, 75, mx, 93, { thickness = 2, color = theme.text })
    end
end

local toggle = W.setting_toggle

local function flask_card(theme, kind, s)
    local k = KINDS[kind]
    kit.card(k.title, function()
        kit.canvas(nil, PICTURE_H, function(p) draw_flask(p, theme, kind, s) end)
        kit.space(6)
        toggle(s[k.on], "Drink when low", "The white line in the bar marks the limit")
        kit.reveal(kind .. "_low", s[k.on]:get(), function()
            local ch, v = kit.slider("Drink below %", s[k.pct]:get(), 1, 99)
            if ch then s[k.pct]:set(math.floor(v + 0.5)) end
            if kind == "life" then toggle(s.use_es, "Watch energy shield", "Instead of life, for Eternal Youth") end
        end)
        toggle(s[k.spam], "Keep drinking in fights", "No matter how full you are")
    end)
end

local function active_text(s)
    local mode, key = s.flask_mode:get(), s.flask_key:get()
    if mode == MODE_ALWAYS then return "Always active" end
    if mode == MODE_OFF then return "Switched off" end
    if key == 0 then return "Not active, no key yet" end
    return (mode == MODE_TOGGLE and "Turned on and off with " or "Active while you hold ") .. W.key_name(key)
end

local function rules_card(theme, s, on)
    kit.card("For both flasks", function()
        Parts.link(active_text(s), "Change it on Keys and screen", "controls", nil, { icon = "keyboard", color = on and theme.success or nil })
        kit.space(4)
        toggle(s.check_buff, "Let the effect run out", "No new sip while the last one works")
        toggle(s.grace, "Wait after loading", "While a new area still protects you")
    end)
end

local function spam_card(s)
    kit.card("Keep drinking in fights", function()
        local when = s.spam_when:get()
        kit.field("When", function()
            local ch, i = kit.dropdown("spam_when", SPAM_WHEN, when + 1)
            if ch then s.spam_when:set(i - 1) end
        end)
        kit.reveal("spam_enemy", when > 0, function()
            kit.field("Enemy within", function()
                local ch, v = kit.number("spam_range", s.spam_range:get(), { min = 1, max = 200, unit = "cells" })
                if ch then s.spam_range:set(v) end
            end)
        end)
        kit.field("One sip every", function()
            local ch, v = kit.number("spam_ms", s.spam_ms:get(), { min = 0, max = 10000, step = 50, unit = "ms" })
            if ch then s.spam_ms:set(v) end
        end, { detail = "1000 ms = one second" })
    end)
end

local function charm_card(theme)
    kit.card("Charms", function()
        if #data.charms == 0 then
            kit.text("No charms equipped.", { muted = true })
            return
        end
        kit.grid(#data.charms, function(i)
            local c, item = data.charms[i].live, data.charms[i].item
            kit.canvas(nil, 44, function(p)
                local w, h = p:size()
                p:rect(0, 0, h, h, { color = { 0, 0, 0, 60 }, rounding = 8, border = faded(c.active and theme.success or theme.muted, c.active and 255 or 50), border_width = 1 })
                local path = art_of(item)
                if path then p:image(4, 4, path, { width = h - 8, height = h - 8 }) end
                p:text(h + 12, 3, title_of(item), { size = 13, font = "semibold", color = RARITY[item.rarity or "normal"] or RARITY.normal })
                local full = c.max_charges and c.max_charges > 0 and c.charges / c.max_charges or 0
                p:text(h + 12, 23, c.active and "Working" or c.charges .. " / " .. c.max_charges, { size = 12, color = c.active and theme.success or theme.muted })
                p:rect(h + 80, 29, math.max(0, w - h - 80), 5, { color = faded(theme.muted, 45), rounding = 2 })
                if full > 0 then p:rect(h + 80, 29, math.max(0, w - h - 80) * math.min(1, full), 5, { color = theme.accent, rounding = 2 }) end
            end)
        end, { min = 260 })
        kit.space(4)
        kit.text("The game uses charms by itself.", { muted = true })
    end)
end

function F.draw(theme, ctx)
    local s = ctx.s
    read()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            flask_card(theme, "life", s)
            rules_card(theme, s, ctx.flasks_on == true)
        else
            flask_card(theme, "mana", s)
            kit.reveal("spam", s.life_spam:get() or s.mana_spam:get(), function() spam_card(s) end)
            charm_card(theme)
        end
    end)
    if kit.button("Reset flask settings", { kind = "ghost", icon = W.icon("refresh-cw") }) then
        for _, key in ipairs(RESET) do s[key]:set(s[key]:default()) end
    end
end

return F
