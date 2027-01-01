local Coins = require("coins")
local Needs = require("needs")
local Paint = require("paint")
local Picker = require("picker")
local Plan = require("plan")
local Shopper = require("shopper")
local Skin = require("skin")
local fit = require("fit")

local kit = core.ui.kit
local alpha = Skin.alpha
local button, plate, pill, number = Paint.button, Paint.plate, Paint.pill, Paint.number

local HEIGHT, TOP, GAP = 724, 128, 12
local DOLL_W, PAD = 540, 16
local POP_MS, GLIDE = 900, 0.12
local ROW, LIST_TOP, PER_PAGE = 48, 58, 10
local ROWS_H = 176
local CARDS = 6

local FIRE, COLD, LIGHTNING, CHAOS = { 255, 116, 72, 255 }, { 92, 184, 255, 255 }, { 255, 224, 92, 255 }, { 206, 104, 236, 255 }
local RES = { fire = { "Fire", FIRE }, cold = { "Cold", COLD }, lightning = { "Lightning", LIGHTNING }, chaos = { "Chaos", CHAOS } }
local ATTR = { str = "Strength", dex = "Dexterity", int = "Intelligence" }
local PLACE = {
    weapon1 = { 0, 0, 112, 188 }, offhand1 = { 396, 0, 112, 188 }, weapon2 = { 120, 0, 68, 100 }, offhand2 = { 320, 0, 68, 100 }, helm = { 196, 0, 116, 100 }, body = { 196, 108, 116, 136 },
    belt = { 196, 252, 116, 54 }, amulet = { 320, 108, 68, 64 }, ring1 = { 120, 180, 68, 64 }, ring2 = { 320, 180, 68, 64 }, ring3 = { 120, 108, 68, 64 }, gloves = { 0, 196, 112, 110 }, boots = { 396, 196, 112, 110 },
    flask1 = { 64, 314, 68, 66 }, flask2 = { 142, 314, 68, 66 }, charm1 = { 220, 314, 68, 66 }, charm2 = { 298, 314, 68, 66 }, charm3 = { 376, 314, 68, 66 },
}
local FIXED = { "weapon1", "weapon2", "helm", "offhand2", "offhand1", "amulet", "body", "ring1", "ring2", "gloves", "belt", "boots", "flask1", "flask2", "charm1", "charm2", "charm3" }
local NOTE = { success = Skin.GOOD, error = Skin.BAD, warning = Skin.WARNING, info = Skin.MUTED }

local View = {}
local selected, offer_index, list_page, tab = nil, 1, 1, 1
local shown_total, last_frame, shown_res = 0, 0, {}

local function tone_of(c)
    if c.owned then return Skin.LIGHT, "You own this" end
    if c.step == "swap" then return Skin.WARNING, "Replacement" end
    if c.alike >= 0.92 then return Skin.GOOD, "Same stats" end
    if c.alike >= 0.75 then return Skin.CYAN, "Very close" end
    return Skin.WARNING, "Alternative"
end

local function percent(v)
    return string.format("%.0f %%", math.floor(v * 100 + 1e-6))
end

local function price_text(c)
    return c.owned and "owned" or Coins.text(c.chaos)
end

local function select_slot(key)
    selected, offer_index = key, 1
end

local function landing(p, w, in_game)
    plate(p, 0, 0, w, HEIGHT, Skin.MAIN, 130)
    local cx = w / 2
    p:circle(cx, 190, 170, { color = alpha(Skin.MAIN, 60), edge = alpha(Skin.MAIN, 0) })
    p:icon(cx - 40, 146, "shopping-cart", { size = 80, color = Skin.LIGHT })
    p:text(cx, 278, "Buy a whole build", { size = 34, font = "bold", align = "center", color = Skin.WHITE })
    p:text(cx, 326, "Copy a Path of Building code, then press the button.", { size = 15, align = "center", color = Skin.MUTED })
    if button(p, cx - 170, 366, 340, 60, in_game and "Paste code" or "Load your character first", Skin.MAIN, in_game, "download") then Plan.import(core.imgui.get_clipboard_text()) end
    local note = Plan.current_note()
    if note then p:text(cx, 440, note.text, { size = 14, font = "semibold", align = "center", color = NOTE[note.kind] }) end
    local steps = {
        { "search", "Finds every piece", "Gear, jewels, flasks and charms" }, { "shield-check", "Keeps your resistances", "Fire, cold, lightning and chaos" }, { "coins", "Watches the price", "You choose cheap or close" },
    }
    local sw = math.min(300, (w - 120) / 3)
    for i, s in ipairs(steps) do
        local x = cx + (i - 2) * (sw + 20) - sw / 2
        p:rect(x, 500, sw, 130, { color = alpha(Skin.PLATE, 90), rounding = 14, border = alpha(Skin.SECOND, 90), border_width = 1 })
        p:icon(x + sw / 2 - 14, 520, s[1], { size = 28, color = Skin.LIGHT })
        p:text(x + sw / 2, 562, s[2], { size = 16, font = "semibold", align = "center", color = Skin.TEXT })
        p:text(x + sw / 2, 590, s[3], { size = 13, align = "center", color = Skin.MUTED })
    end
    p:text(cx, 660, "It never buys anything by itself.", { size = 13, align = "center", color = Skin.LIGHT })
end

local function header(p, w, time, job, in_game)
    local b = Plan.build
    local heat = job and 0.5 + 0.5 * math.sin(time * 4) or 0
    plate(p, 0, 0, w, TOP - GAP, Skin.MAIN, 120 + 100 * heat)
    p:rect(16, 2, 300, TOP - GAP - 4, { gradient = { alpha(Skin.MAIN, 60 + 30 * heat), alpha(Skin.MAIN, 0) } })
    p:text(24, 14, fit(p, (b.ascendancy or b.class):upper() .. ", LEVEL " .. b.level, 290, { size = 12, font = "semibold" }), { size = 12, font = "semibold", color = Skin.LIGHT })
    local searched = #Plan.slots - (Plan.todo or #Plan.slots)
    if searched == 0 then
        p:text(24, 38, "???", { size = 40, font = "bold", color = alpha(Skin.WHITE, 120) })
        p:text(24, 90, #Plan.slots .. " pieces to find", { size = 13, color = Skin.MUTED })
    else
        local n, unit = Coins.split(shown_total)
        p:text(24, 30, n, { size = 46, font = "bold", color = Skin.WHITE, shadow = true })
        p:text(24 + p:measure(n, { size = 46, font = "bold" }) + 8, 50, unit, { size = 22, font = "semibold", color = Skin.MAIN })
        local parts = { percent(Plan.alike) .. " like the build" }
        if Plan.owned > 0 then parts[#parts + 1] = Plan.owned .. " owned" end
        if Plan.missing > 0 then parts[#parts + 1] = Plan.missing .. " not found" end
        p:text(24, 90, table.concat(parts, ", "), { size = 13, color = Plan.missing > 0 and Skin.WARNING or Skin.MUTED })
    end
    local right = w - 24
    local x, tw = 330, math.min(190, (right - 250 - 24 - 330 - 20) / 3)
    for i, m in ipairs(Picker.MODES) do
        local tx = x + (i - 1) * (tw + 10)
        local over, clicked = p:hit(tx, 18, tw, 78)
        local on = Plan.mode() == i
        Skin.tile(p, tx, 18, tw, 78, on, over, 12)
        p:text(tx + tw / 2, 32, m.label, { size = 18, font = "bold", align = "center", color = on and Skin.WHITE or Skin.TEXT })
        p:text(tx + tw / 2, 62, fit(p, m.hint, tw - 12, { size = 12 }), { size = 12, align = "center", color = on and Skin.LIGHT or Skin.MUTED })
        if clicked and not on then Plan.set_mode(i) end
    end
    if job then
        if button(p, right - 250, 16, 250, 42, "Stop", Skin.BAD, true, "circle-x") then return Shopper.stop() end
        p:rect(right - 250, 70, 250, 6, { color = alpha(Skin.PLATE, 200), rounding = 3 })
        p:rect(right - 250, 70, math.max(6, 250 * Shopper.progress()), 6, { gradient = { Skin.SECOND, Skin.MAIN }, rounding = 3 })
        p:text(right, 84, fit(p, job.text, 250, { size = 12 }), { size = 12, align = "right", color = Skin.MUTED })
        return
    end
    local label = Plan.todo == 0 and "Search again" or searched == 0 and "Find everything" or "Find " .. Plan.todo .. " more"
    if button(p, right - 250, 14, 250, 48, label, Skin.MAIN, in_game, "search") then Plan.search() end
    if button(p, right - 250, 70, 250, 32, "Load another code", Skin.EDGE, in_game, "download") then
        select_slot(nil)
        Plan.import(core.imgui.get_clipboard_text())
    end
end

local function cell(p, s, x, y, w, h, time, now, job)
    if not s then
        p:rect(x, y, w, h, { color = alpha(Skin.DARK, 120), rounding = 10, border = alpha(Skin.EDGE, 35), border_width = 1 })
        return
    end
    local c = Plan.chosen[s.key]
    local color = Paint.rarity(c and c.rarity or s.rarity)
    local tone = c and tone_of(c) or Skin.MUTED
    local over, clicked = p:hit(x, y, w, h)
    local current = job and Shopper.current()
    local running, chosen = current ~= nil and current.sig == s.sig, selected == s.key
    if chosen or running then p:glow(x, y, w, h, { color = alpha(chosen and Skin.WHITE or Skin.MAIN, chosen and 90 or 120 + 60 * math.sin(time * 6)), size = 14, rounding = 10 }) end
    p:rect(x, y, w, h, { gradient = { alpha(Paint.deep(color), over and 255 or 220), alpha(Skin.NIGHT, 240) }, vertical = true, rounding = 10, border = chosen and Skin.WHITE or alpha(color, over and 230 or 120), border_width = chosen and 2 or 1.2 })
    local tagged = c ~= nil or s.searched
    local iw, ih = Paint.inside(c or s.row, w - 10, h - (tagged and 28 or 12))
    local lift = over and 1.05 or 1
    iw, ih = iw * lift, ih * lift
    Paint.picture(p, c and c.visual_id, s.row.id, x + (w - iw) / 2, y + (h - (tagged and 18 or 0) - ih) / 2, iw, ih, not c and not running and alpha(Skin.WHITE, 120) or nil)
    if tagged then
        local size = w < 90 and 11 or 13
        p:rect(x + 3, y + h - 21, w - 6, 18, { color = alpha(Skin.NIGHT, 225), rounding = 6 })
        p:rect(x + 8, y + h - 4, w - 16, 2, { color = alpha(tone, 220), rounding = 1 })
        p:text(x + w / 2, y + h - 20, fit(p, c and price_text(c) or "not found", w - 8, { size = size, font = "semibold" }), { size = size, font = "semibold", align = "center", color = c and Skin.WHITE or Skin.BAD })
    end
    if running then
        local at = y + 4 + (h - 8) * (0.5 + 0.5 * math.sin(time * 3))
        p:rect(x + 3, at - 9, w - 6, 18, { gradient = { alpha(Skin.MAIN, 0), alpha(Skin.MAIN, 90) }, vertical = true })
        p:line(x + 3, at + 9, x + w - 3, at + 9, { color = Skin.LIGHT, thickness = 2 })
    end
    local pop = Plan.popped[s.key]
    if pop and now - pop < POP_MS then
        local t = (now - pop) / POP_MS
        local grow = 26 * t
        p:rect(x - grow, y - grow, w + grow * 2, h + grow * 2, { rounding = 10 + grow, border = alpha(tone, 230 * (1 - t)), border_width = 3 * (1 - t) + 0.5, color = alpha(tone, 50 * (1 - t)) })
    end
    if clicked then select_slot(not chosen and s.key or nil) end
end

local function short_of(have)
    for _, a in ipairs(Needs.ATTR) do
        for _, s in ipairs(Plan.slots) do
            local c = Plan.chosen[s.key]
            local need = c and c.need[a] or 0
            if need > math.max(have[a], s.need[a]) then return a, math.ceil(need - have[a]), s.label end
        end
    end
end

local function resistances(p, y, dt, still, job)
    p:text(PAD, y, "Your resistances with this gear", { size = 14, font = "semibold", color = Skin.TEXT })
    local have, aim = Plan.have, Plan.aim
    if not have then return end
    local open = 0
    local gap = 10
    local w = (DOLL_W - PAD * 2 - gap * 3) / 4
    for i, e in ipairs(Needs.RES) do
        local v, goal = have[e], aim.goal[e]
        local seen = shown_res[e] or v
        seen = still and v or seen + (v - seen) * (1 - math.exp(-dt / GLIDE))
        shown_res[e] = seen
        local x, color, ok = PAD + (i - 1) * (w + gap), RES[e][2], v >= goal
        if not ok then open += 1 end
        local ry = y + 24
        p:rect(x, ry, w, 62, { color = alpha(color, 22), rounding = 10, border = alpha(ok and color or Skin.BAD, ok and 110 or 230), border_width = ok and 1 or 1.6 })
        p:text(x + 10, ry + 7, RES[e][1], { size = 12, font = "semibold", color = color })
        local text = string.format("%.0f", seen)
        p:text(x + 10, ry + 22, text .. "%", { size = 22, font = "bold", color = ok and Skin.WHITE or Skin.BAD })
        p:text(x + w - 10, ry + 29, ok and (v > goal and string.format("+%.0f", v - goal) or "full") or string.format("%.0f short", goal - v), { size = 12, font = "semibold", align = "right", color = ok and Skin.GOOD or Skin.BAD })
        p:rect(x + 10, ry + 51, w - 20, 4, { color = alpha(Skin.PLATE, 220), rounding = 2 })
        local part = math.clamp(seen / math.max(1, goal), 0, 1)
        if part > 0.02 then p:rect(x + 10, ry + 51, (w - 20) * part, 4, { color = color, rounding = 2 }) end
    end
    local attr, by, where = short_of(have)
    local text, color
    if attr then
        text, color = ATTR[attr] .. " is " .. by .. " short for: " .. where, Skin.WARNING
    elseif open > 0 then
        text, color = (Plan.todo > 0 or job) and "Still searching" or "Nothing better on sale, use runes for the rest", Plan.todo > 0 and Skin.MUTED or Skin.WARNING
    else
        text, color = "All where they should be", Skin.GOOD
    end
    p:text(DOLL_W - PAD, y + 1, text, { size = 12, font = "semibold", align = "right", color = color })
end

local function doll(p, y0, time, now, job, dt, still)
    plate(p, 0, y0, DOLL_W, HEIGHT - y0, Skin.MAIN, 90)
    p:circle(DOLL_W / 2, y0 + 168, 160, { color = alpha(Skin.SECOND, 40), edge = alpha(Skin.SECOND, 0) })
    local by_key, jewels = {}, {}
    for _, s in ipairs(Plan.slots) do
        by_key[s.key] = s
        if s.key:find("^jewel") then jewels[#jewels + 1] = s end
    end
    for _, key in ipairs(FIXED) do
        local r = PLACE[key]
        cell(p, by_key[key], PAD + r[1], y0 + PAD + r[2], r[3], r[4], time, now, job)
    end
    if by_key.ring3 then
        local r = PLACE.ring3
        cell(p, by_key.ring3, PAD + r[1], y0 + PAD + r[2], r[3], r[4], time, now, job)
    end
    local inner = DOLL_W - PAD * 2
    local size = math.min(68, (inner - (#jewels - 1) * 8) / math.max(1, #jewels))
    local x = PAD + (inner - #jewels * size - (#jewels - 1) * 8) / 2
    for i, s in ipairs(jewels) do cell(p, s, x + (i - 1) * (size + 8), y0 + PAD + 388, size, 66, time, now, job) end
    if #jewels == 0 then p:text(DOLL_W / 2, y0 + PAD + 412, "This build has no jewels", { size = 12, align = "center", color = alpha(Skin.MUTED, 150) }) end
    resistances(p, y0 + PAD + 474, dt, still, job)
end

local function pages(p, right, y, count)
    local n = math.max(1, math.ceil(count / PER_PAGE))
    list_page = math.clamp(list_page, 1, n)
    if n == 1 then return end
    for i = n, 1, -1 do
        local x = right - (n - i + 1) * 34 + 6
        local over, clicked = p:hit(x, y, 28, 28)
        Skin.tile(p, x, y, 28, 28, i == list_page, over, 8)
        p:text(x + 14, y + 5, tostring(i), { size = 14, font = "semibold", align = "center", color = i == list_page and Skin.WHITE or Skin.MUTED })
        if clicked then list_page = i end
    end
end

local function item_rows(p, x, y, w)
    for i = 1, PER_PAGE do
        local s = Plan.slots[(list_page - 1) * PER_PAGE + i]
        if not s then break end
        local c = Plan.chosen[s.key]
        local ry = y + (i - 1) * (ROW + 5)
        local over, clicked = p:hit(x + 12, ry, w - 24, ROW)
        local color = Paint.rarity(c and c.rarity or s.rarity)
        local tone, label = Skin.MUTED, s.searched and "Nobody sells it" or "Not searched yet"
        if c then tone, label = tone_of(c) end
        p:rect(x + 12, ry, w - 24, ROW, { color = alpha(Skin.PLATE, over and 150 or 60), rounding = 9 })
        if c then p:rect(x + 12, ry, (w - 24) * c.alike, ROW, { gradient = { alpha(tone, over and 55 or 36), alpha(tone, 4) } }) end
        local iw, ih = Paint.inside(c or s.row, 40, 40)
        Paint.picture(p, c and c.visual_id, s.row.id, x + 40 - iw / 2, ry + ROW / 2 - ih / 2, iw, ih)
        p:text(x + 74, ry + 6, fit(p, c and c.name or s.name, w - 320, { size = 15, font = "semibold" }), { size = 15, font = "semibold", color = color })
        p:text(x + 74, ry + 27, fit(p, c and c.name ~= s.name and s.label .. ", instead of " .. s.name or s.label, w - 320, { size = 12 }), { size = 12, color = Skin.MUTED })
        p:text(x + w - 28, ry + 5, c and price_text(c) or "", { size = 17, font = "bold", align = "right", color = Skin.WHITE })
        p:text(x + w - 28, ry + 27, c and label .. ", " .. percent(c.alike) or label, { size = 12, align = "right", color = s.searched and not c and Skin.BAD or tone })
        if clicked then select_slot(s.key) end
    end
end

local KIND = { support = "Support gem", skill = "Skill gem", rune = "Rune" }

local function gem_rows(p, x, y, w)
    local gems = Plan.build.gems
    for i = 1, PER_PAGE do
        local g = gems[(list_page - 1) * PER_PAGE + i]
        if not g then break end
        local ry = y + (i - 1) * (ROW + 5)
        p:rect(x + 12, ry, w - 24, ROW, { color = alpha(Skin.PLATE, 60), rounding = 9 })
        p:icon(x + 30, ry + 14, g.kind == "rune" and "puzzle" or "gem", { size = 20, color = g.owned and Skin.GOOD or Skin.CYAN })
        p:text(x + 74, ry + 6, fit(p, g.name .. (g.count > 1 and " x" .. g.count or ""), w - 320, { size = 15, font = "semibold" }), { size = 15, font = "semibold", color = Skin.TEXT })
        p:text(x + 74, ry + 27, g.kind == "skill" and "Skill gem, level " .. g.level or KIND[g.kind], { size = 12, color = Skin.MUTED })
        local price = g.owned and "owned" or g.chaos and Coins.text(g.chaos * (g.kind == "rune" and g.count or 1)) or "no price"
        p:text(x + w - 28, ry + 5, price, { size = 17, font = "bold", align = "right", color = g.owned and Skin.GOOD or g.chaos and Skin.WHITE or Skin.MUTED })
        if not g.owned then p:text(x + w - 28, ry + 27, g.chaos and "price list" or g.kind == "rune" and "look on the exchange" or "cut it from an uncut gem", { size = 12, align = "right", color = Skin.MUTED }) end
    end
end

local function overview(p, x, y, w, h)
    plate(p, x, y, w, h, Skin.SECOND, 90)
    local tabs = { "Shopping list", "Gems and runes" }
    local tx = x + 14
    for i, name in ipairs(tabs) do
        local tw = p:measure(name, { size = 15, font = "semibold" }) + 28
        local over, clicked = p:hit(tx, y + 12, tw, 34)
        if tab == i or over then p:rect(tx, y + 12, tw, 34, { color = alpha(Skin.MAIN, tab == i and 60 or 25), rounding = 9, border = alpha(Skin.MAIN, tab == i and 200 or 0), border_width = 1.2 }) end
        p:text(tx + 14, y + 19, name, { size = 15, font = "semibold", color = tab == i and Skin.WHITE or Skin.MUTED })
        if clicked and tab ~= i then tab, list_page = i, 1 end
        tx += tw + 8
    end
    local note = Plan.current_note()
    if note then
        p:text(tx + 8, y + 21, fit(p, note.text, x + w - tx - 120, { size = 12, font = "semibold" }), { size = 12, font = "semibold", color = NOTE[note.kind] })
    elseif tab == 2 and (Plan.gem_total or 0) > 0 then
        p:text(tx + 8, y + 21, "Together " .. Coins.text(Plan.gem_total) .. ", not part of the sum above", { size = 12, color = Skin.MUTED })
    end
    local gems = Plan.build.gems
    pages(p, x + w - 14, y + 15, tab == 1 and #Plan.slots or #gems)
    if tab == 1 then item_rows(p, x, y + LIST_TOP, w) else gem_rows(p, x, y + LIST_TOP, w) end
    if tab == 2 and #gems == 0 then p:text(x + w / 2, y + 220, "This build lists no gems or runes", { size = 15, align = "center", color = Skin.MUTED }) end
end

local function offer_cards(p, s, x, y, w)
    local gap = 8
    local cw = (w - gap * (CARDS - 1)) / CARDS
    local active = Plan.chosen[s.key]
    for i = 1, math.min(CARDS, #s.best) do
        local c = s.best[i]
        local cx = x + (i - 1) * (cw + gap)
        local over, clicked = p:hit(cx, y, cw, 74)
        Skin.tile(p, cx, y, cw, 74, i == offer_index, over, 10)
        p:text(cx + cw / 2, y + 7, percent(c.alike), { size = 19, font = "bold", align = "center", color = (tone_of(c)) })
        p:text(cx + cw / 2, y + 31, price_text(c), { size = 13, font = "semibold", align = "center", color = Skin.WHITE })
        p:text(cx + cw / 2, y + 51, fit(p, c == active and "in the plan" or c.base, cw - 10, { size = 11 }), { size = 11, align = "center", color = c == active and Skin.LIGHT or Skin.MUTED })
        if clicked then offer_index = i end
    end
end

local function comparison(p, x, y, w, c)
    p:text(x, y, "THE BUILD WANTS", { size = 11, font = "semibold", color = Skin.MUTED })
    p:text(x + w, y, "THIS ONE HAS", { size = 11, font = "semibold", align = "right", color = Skin.MUTED })
    local step = math.min(28, ROWS_H / math.max(1, #c.rows))
    for i, r in ipairs(c.rows) do
        local ry = y + 20 + (i - 1) * step
        local color = not r.found and Skin.BAD or r.score >= 0.995 and Skin.GOOD or r.score >= 0.75 and Skin.CYAN or Skin.WARNING
        p:rect(x, ry, w, step - 4, { color = alpha(Skin.PLATE, 90), rounding = 6 })
        if r.score > 0 then p:rect(x, ry, w * r.score, step - 4, { gradient = { alpha(color, 15), alpha(color, 85) } }) end
        local ty = ry + (step - 4) / 2 - 9
        p:text(x + 10, ty, fit(p, r.text, w - 100, { size = 13 }), { size = 13, color = r.found and Skin.TEXT or Skin.MUTED })
        p:text(x + w - 10, ty, r.found and (r.theirs and number(r.theirs) or "same") or "missing", { size = 14, font = "semibold", align = "right", color = color })
    end
    local ey = y + 24 + #c.rows * step
    if #c.extra > 0 then p:text(x, ey, fit(p, "It also has: " .. table.concat(c.extra, ", "), w, { size = 12 }), { size = 12, color = Skin.MUTED }) end
end

local function resist_change(p, s, c, x, y)
    p:text(x, y, "Resistances against the build:", { size = 13, color = Skin.MUTED })
    x += p:measure("Resistances against the build:", { size = 13 }) + 12
    local any = false
    for _, e in ipairs(Needs.RES) do
        local d = (c.gain[e] - s.gain[e]) * s.times
        if d ~= 0 then
            any = true
            local text = string.format("%s %+.0f", RES[e][1], d)
            p:circle(x + 4, y + 9, 4, { color = RES[e][2] })
            p:text(x + 14, y, text, { size = 13, font = "semibold", color = d > 0 and Skin.GOOD or Skin.BAD })
            x += p:measure(text, { size = 13, font = "semibold" }) + 30
        end
    end
    if not any then p:text(x, y, "no change", { size = 13, font = "semibold", color = Skin.TEXT }) end
end

local function detail(p, x, y, w, h, s, job, in_game)
    local best = s.best or {}
    offer_index = math.clamp(offer_index, 1, math.max(1, math.min(CARDS, #best)))
    local c = best[offer_index]
    local color = Paint.rarity(c and c.rarity or s.rarity)
    plate(p, x, y, w, h, color, 130)
    p:circle(x + 58, y + 54, 52, { color = alpha(color, 45), edge = alpha(color, 0) })
    local iw, ih = Paint.inside(c or s.row, 76, 76)
    Paint.picture(p, c and c.visual_id, s.row.id, x + 58 - iw / 2, y + 52 - ih / 2, iw, ih)
    local right, ix, inner = x + w - 20, x + 20, w - 40
    p:text(x + 112, y + 16, fit(p, c and c.name or s.name, w - 330, { size = 21, font = "bold" }), { size = 21, font = "bold", color = color })
    p:text(x + 112, y + 46, fit(p, "The build wants " .. s.name .. (s.name ~= s.base and ", " .. s.base or ""), w - 330, { size = 13 }), { size = 13, color = Skin.MUTED })
    if c then
        local tone, label = tone_of(c)
        p:text(x + 112, y + 66, fit(p, c.owned and "Already in your bag or on your character" or "Sold by " .. c.seller .. " for " .. number(c.amount) .. " " .. c.currency .. (c.corrupted and ", corrupted" or ""), w - 330, { size = 13 }), { size = 13, color = Skin.LIGHT })
        p:text(right, y + 12, price_text(c), { size = 28, font = "bold", align = "right", color = Skin.WHITE })
        pill(p, right, y + 54, label, tone)
        offer_cards(p, s, ix, y + 100, inner)
        comparison(p, ix, y + 186, inner, c)
        resist_change(p, s, c, ix, y + h - 142)
    else
        local cx = x + w / 2
        p:icon(cx - 28, y + 170, s.searched and "circle-x" or "search", { size = 56, color = alpha(Skin.LIGHT, 150) })
        p:text(cx, y + 244, s.searched and "Nobody sells anything close" or "Not searched yet", { size = 20, font = "semibold", align = "center", color = Skin.TEXT })
    end
    local note = Plan.current_note()
    if note then p:text(ix, y + h - 116, fit(p, note.text, inner, { size = 12, font = "semibold" }), { size = 12, font = "semibold", color = NOTE[note.kind] }) end
    local free = job == nil and in_game
    local buy = c ~= nil and not c.owned and free
    local by, bw = y + h - 94, (inner - 12) / 2
    local pinned = Plan.pinned(s)
    local active = Plan.chosen[s.key]
    if c and c ~= active then
        if button(p, ix, by, bw, 38, "Use this one", Skin.GOOD, true, "check") then
            Plan.pin(s, c.id)
            offer_index = 1
        end
    elseif button(p, ix, by, bw, 38, "Choose for me", Skin.GOOD, pinned ~= nil, "wand-sparkles") then
        Plan.pin(s, nil)
        offer_index = 1
    end
    if button(p, ix + bw + 12, by, bw, 38, "Go to seller", Skin.MAIN, buy, "map-pin") then Plan.visit(s, c, true) end
    by += 46
    local tw = (inner - 24) / 3
    if button(p, ix, by, tw, 34, "Back", Skin.EDGE, true, "chevron-left") then select_slot(nil) end
    if button(p, ix + tw + 12, by, tw, 34, "Search again", Skin.EDGE, free, "refresh-cw") then Plan.search(s) end
    if button(p, ix + (tw + 12) * 2, by, tw, 34, "Show in market", Skin.SECOND, buy, "store") then Plan.visit(s, c, false) end
end

function View.draw(in_game)
    local th = Skin.theme()
    local now = core.get_update_time()
    local job = Shopper.job
    local dt = math.min(0.1, (now - last_frame) / 1000)
    last_frame = now
    if th.reduce_motion or shown_total == 0 or math.abs(shown_total - Plan.total) < Plan.total * 0.001 then shown_total = Plan.total else shown_total += (Plan.total - shown_total) * (1 - math.exp(-dt / GLIDE)) end
    local b = Plan.build
    if b and #b.sets > 1 then
        local names = {}
        for i, s in ipairs(b.sets) do names[i] = s.title end
        local changed, i = kit.dropdown("Item set", names, b.set)
        if changed and not job then
            select_slot(nil)
            Plan.choose_set(i)
        end
    end
    kit.canvas(nil, HEIGHT, function(p)
        local w = p:size()
        if not Plan.build then return landing(p, w, in_game) end
        local time = th.reduce_motion and 0 or p:time()
        header(p, w, time, job, in_game)
        if not Plan.build then return end
        doll(p, TOP, time, th.reduce_motion and math.huge or now, job, dt, th.reduce_motion)
        local slot = nil
        for _, s in ipairs(Plan.slots) do
            if s.key == selected then slot = s end
        end
        local x = DOLL_W + GAP
        if slot then detail(p, x, TOP, w - x, HEIGHT - TOP, slot, job, in_game) else overview(p, x, TOP, w - x, HEIGHT - TOP) end
    end)
end

function View.select(key, page)
    select_slot(key)
    tab = page or 1
end

return View
