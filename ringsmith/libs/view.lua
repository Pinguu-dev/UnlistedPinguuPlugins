local Recipe = require("recipe")
local Smith = require("smith")
local Market = require("market")
local Shop = require("shop")
local Exchange = require("exchange")
local Base = require("base")
local Trader = require("trader")
local Surface = require("surface")
local Pen = require("pen")
local Art = require("art")

local View = { armed = 0, scroll = 0, looping = nil }

local alpha = Pen.alpha
local WIDE, TALL = 600, 930
local ARMED_MS, NOTE_MS, TAKEN_MS = 3500, 12000, 4000
local GOLD = { 255, 205, 110, 255 }
local INK = { 8, 12, 20, 255 }
local GOAL = {
    prefixes = { { "cost", "23 to 26% spell cost efficiency" }, { "mana", "+165 to 179 maximum mana" }, { "pct", "4 to 6% maximum mana" } },
    suffixes = { { "wind", "+1 to Wind Skills" }, { "regen", "60 to 69% mana regeneration" }, { "cooldown", "8 to 12% cooldown recovery" } },
}

View.WIDE, View.TALL = WIDE, TALL

local function paragraph(pen, x, y, text, limit, size, color, most, font)
    local line, n = "", 0
    for word in text:gmatch("%S+") do
        local try = line == "" and word or line .. " " .. word
        if line ~= "" and pen:width(try, size, font) > limit then
            n += 1
            if n == most then
                pen:text(x, y + (n - 1) * size * 1.38, pen:fit(line .. " " .. word .. " …", limit, size, font), size, color, nil, font)
                return n
            end
            pen:text(x, y + (n - 1) * size * 1.38, line, size, color, nil, font)
            line = word
        else
            line = try
        end
    end
    n += 1
    pen:text(x, y + (n - 1) * size * 1.38, pen:fit(line, limit, size, font), size, color, nil, font)
    return n
end

local function card(pen, x, y, w, h, th)
    pen:rect(x, y, w, h, { gradient = { alpha(th.raised, 150), alpha(th.raised, 70) }, vertical = true, rounding = 16, border = alpha(th.muted, 42), border_width = 1 })
end

local function lacking(plan)
    local out, worth = {}, 0
    for _, n in ipairs(Recipe.needs(plan)) do
        local miss = n.n - Market.have(n.id)
        if miss > 0 then
            out[#out + 1] = { id = n.id, n = miss }
            worth += Market.value(n.id, miss) or 0
        end
    end
    return out, worth
end

local function rest(ring, cfg, flags)
    local all, miss, worth = Recipe.rest(ring, cfg, flags), {}, 0
    for _, n in ipairs(all) do
        local d = n.n - Market.have(n.id)
        if d > 0 then
            miss[#miss + 1] = { id = n.id, n = d }
            worth += Market.value(n.id, d) or 0
        end
    end
    return all, miss, worth
end

View.lacking = lacking

local function well_action(plan, now)
    local w = Smith.well
    local mods = w and w.revealed and w.mods
    if Smith.taken and (not mods or #mods == 0 or now - Smith.taken < TAKEN_MS) then return { text = "Take the ring back", off = true, sub = "I go on as soon as it is in your inventory" } end
    if mods and #mods > 0 then
        for _, m in ipairs(mods) do
            if m.mod == Recipe.COOLDOWN then return { text = "Take Cooldown Recovery", go = function() Smith.choose(m.index, "Cooldown Recovery", now) end } end
        end
        if (w.rerolls or 0) > 0 then return { text = "Reroll the choices once", go = function() Smith.reroll(now) end, sub = "Omen of Abyssal Echoes" } end
        return { text = "Pick one of the three below", off = true, sub = "Omen of Light can remove it again afterwards" }
    end
    if plan and #plan.omens > 0 and not Smith.active[plan.omens[1]] and not Smith.away then
        local miss, worth = lacking(plan)
        if #miss > 0 then return { text = "Get live prices", go = function() Shop.start(miss) end, sub = "Missing: about " .. Market.money(worth) } end
        return { text = "Activate Omen of Abyssal Echoes", go = function() Smith.start(plan) end, sub = "Before the reveal, so you can reroll once" }
    end
    if not w then return { text = Smith.away and "Take the ring back" or "Open the Well of Souls", off = true, sub = Smith.away and "I go on as soon as it is in your inventory" or "Put the ring in, then I reveal it from here" } end
    return { text = "Reveal", go = function() Smith.reveal(now) end }
end

function View.action(plan, cfg, now)
    if Trader.run then return { text = Trader.run.text or "Buying the base", busy = true, stop = Base.stop } end
    if Base.search then return { text = Base.search.text, busy = true, stop = Base.stop } end
    local s = Shop.run
    if s then
        if s.phase == "ready" then
            return { text = "Buy " .. s.found .. (s.found == 1 and " item for " or " items for ") .. Market.money(s.total), go = function() Shop.confirm(now) end, stop = Shop.cancel, sub = Market.number(s.fee) .. " gold in fees. Nothing is bought until you click.", buy = true }
        end
        return { text = s.text, busy = true, stop = Shop.cancel }
    end
    if Smith.run then return { text = Smith.run.text, busy = true, stop = function() View.looping = nil Smith.stop() end } end
    if not Smith.stocked then return { text = "Read my stash first", go = Smith.stock, sub = "So I never offer you something you already own" } end
    if Smith.away or plan and plan.id == "reveal" then return well_action(plan, now) end
    if not plan or plan.base then return { text = "Find a base", go = function() Base.start(cfg.base == "cheap") end, sub = "Searches the trade market. You pick, nothing is bought on its own." } end
    if plan.block then return { text = "Nothing to do", off = true } end
    local miss, worth = lacking(plan)
    if #miss > 0 then
        return { text = "Get live prices for " .. #miss .. (#miss == 1 and " item" or " items"), go = function() Shop.start(miss) end, sub = "Usually about " .. Market.money(worth) .. ". I ask again before buying." }
    end
    local armed = plan.warn and now - View.armed < ARMED_MS
    return {
        text = armed and "Click again to do it anyway" or plan.button, warn = plan.warn ~= nil, sub = plan.warn,
        go = function()
            if plan.warn and not armed then
                View.armed = now
                return
            end
            View.armed = 0
            if plan.id == "chaos" and cfg.loop then View.looping = { from = Smith.spent } end
            Smith.start(plan)
        end,
    }
end

local function header(pen, th, close)
    pen:icon(22, 18, "gem", 24, th.accent)
    pen:text(56, 15, "Ringsmith", 21, th.text, nil, "bold")
    if Smith.spent > 0 then pen:text(WIDE - 62, 21, "Used so far " .. Market.money(Smith.spent), 12.5, GOLD, "right", "medium") end
    if pen:chip(WIDE - 50, 15, 32, 28, "", { icon = "x", size = 13 }) then close() end
end

local function arrange(list, goals)
    local out, rest_mods = {}, {}
    for _, m in ipairs(list) do
        local put = false
        for i, g in ipairs(goals) do
            if m.role == g[1] and not out[i] then out[i], put = m, true break end
        end
        if not put then rest_mods[#rest_mods + 1] = m end
    end
    for i = 1, 3 do
        if not out[i] and #rest_mods > 0 then out[i] = table.remove(rest_mods, 1) end
    end
    return out
end

local function slot(pen, x, y, mod, goal, left, th, plan, cfg)
    local w, h = 196, 50
    local good = mod and mod.role == goal[1] and (mod.role ~= "regen" or mod.tier >= cfg.regen)
    local target = mod and plan and plan.mark == mod
    local tone = not mod and th.muted or good and th.success or th.warning
    pen:line(left and x + w or x, y + h / 2, left and 232 or 368, 180, 1.2, alpha(tone, mod and 90 or 35))
    if target then pen:glow(x, y, w, h, alpha(th.warning, 90), 12, 13) end
    pen:rect(x, y, w, h, { color = mod and alpha(Pen.mix(th.raised, tone, 0.12), 235) or alpha(th.raised, 60), rounding = 13, border = alpha(tone, target and 255 or mod and 130 or 55), border_width = target and 2 or 1.1 })
    pen:rect(left and x + w - 4 or x, y + 12, 4, h - 24, { color = alpha(tone, mod and 230 or 60), rounding = 2 })
    local tx = left and x + 12 or x + 14
    local shown = mod and mod.text or goal[2]
    local lines = pen:wrap(shown, w - 28, 12.5, mod and "medium" or nil)
    local top = lines[2] and y + 9 or y + 17
    for i = 1, 2 do
        if lines[i] then pen:text(tx, top + (i - 1) * 16, lines[i], 12.5, mod and th.text or alpha(th.muted, 170), nil, mod and "medium" or nil) end
    end
    local roll = good and Recipe.roll(mod)
    if roll then
        pen:rect(x + 14, y + h - 6, w - 28, 2, { color = alpha(th.muted, 50), rounding = 1 })
        pen:rect(x + 14, y + h - 6, math.max(2, (w - 28) * roll), 2, { color = alpha(tone, 220), rounding = 1 })
    end
end

local function hero(pen, ring, plan, cfg, th, now)
    local pulse = th.reduce_motion and 0 or math.sin(now / 900)
    pen:circle(300, 180, 118, { color = alpha(th.accent, 30 + 8 * pulse), edge = alpha(th.accent, 0) })
    local p, s = arrange(ring and ring.prefixes or {}, GOAL.prefixes), arrange(ring and ring.suffixes or {}, GOAL.suffixes)
    pen:text(24, 62, "Prefixes", 12, th.text2, nil, "medium")
    pen:text(WIDE - 24, 62, "Suffixes", 12, th.text2, "right", "medium")
    for i = 1, 3 do
        slot(pen, 20, 84 + (i - 1) * 64, p[i], GOAL.prefixes[i], true, th, plan, cfg)
        slot(pen, WIDE - 216, 84 + (i - 1) * 64, s[i], GOAL.suffixes[i], false, th, plan, cfg)
    end
    local step = plan and math.min(plan.step, 7) or 1
    pen:circle(300, 180, 68, { color = { 9, 13, 23, 255 }, border = alpha(th.muted, 60), border_width = 1 })
    for i = 1, 6 do
        local a = math.rad(-90 + (i - 1) * 60 + 4)
        local done = ring and i < step
        pen:arc(300, 180, 68, a, a + math.rad(52), 4, done and th.success or ring and i == step and alpha(th.accent, 170 + 80 * pulse) or alpha(th.muted, 60))
    end
    local path = Art.base(Recipe.BASE)
    if path then pen:image(300 - 46, 180 - 46, path, 92, ring and 255 or 70) end
    if ring then
        pen:text(300, 256, "Item level " .. ring.ilvl, 12, th.text2, "center", "medium")
        pen:text(300, 272, Recipe.tuned(ring, Smith.flags) and "20% mana quality" or ring.quality > 0 and ring.quality .. "% mana quality" or "No mana quality", 12, Recipe.tuned(ring, Smith.flags) and th.success or th.text2, "center", "medium")
        if #Smith.rings > 1 and not Smith.run then
            if pen:chip(232, 66, 28, 24, "", { icon = "chevron-left", size = 12 }) then Smith.cycle(-1) end
            pen:text(300, 70, Smith.index .. " of " .. #Smith.rings, 12, th.text2, "center", "medium")
            if pen:chip(340, 66, 28, 24, "", { icon = "chevron-right", size = 12 }) then Smith.cycle(1) end
        end
    end
end

local function stepper(pen, plan, th)
    local step = plan and plan.step or 1
    pen:line(60, 312, 540, 312, 2, alpha(th.muted, 50))
    if step > 1 then pen:line(60, 312, 60 + 96 * (math.min(step, 6) - 1), 312, 2, alpha(th.success, 200)) end
    for i, label in ipairs(Recipe.STEPS) do
        local x, done, here = 60 + (i - 1) * 96, i < step, i == step
        pen:circle(x, 312, 11, { color = done and th.success or here and th.accent or { 20, 27, 42, 255 }, border = alpha(done and th.success or here and th.accent or th.muted, here and 255 or 110), border_width = 1.4 })
        if done then pen:icon(x - 7, 305, "check", 14, INK) else pen:text(x, 304.5, tostring(i), 12, here and INK or th.text2, "center", "bold") end
        pen:text(x, 329, label, 11.5, here and th.text or done and th.text2 or th.muted, "center", here and "semibold" or nil)
    end
end

local function material(pen, x, y, w, id, need, th, line)
    local have = Market.have(id)
    local enough = have >= need
    pen:rect(x, y, w, 50, { color = alpha(th.raised, 190), rounding = 12, border = alpha(enough and th.success or th.warning, enough and 60 or 130), border_width = 1 })
    local path = Art.base(id)
    if path then pen:image(x + 6, y + 8, path, 34) end
    local lines = pen:wrap(Recipe.NAME[id] or id, w - 52, 11.5, "medium")
    pen:text(x + 45, y + 5, lines[1], 11.5, th.text, nil, "medium")
    if lines[2] then pen:text(x + 45, y + 19, lines[2], 11.5, th.text, nil, "medium") end
    pen:text(x + 45, y + 33, line or enough and "Have " .. Market.number(have) or have .. " of " .. need, 11, line and GOLD or enough and th.success or th.warning, nil, "medium")
    if not line then pen:text(x + w - 8, y + 33, Market.money(Market.value(id, need)), 11, alpha(GOLD, 200), "right") end
end

local function step_card(pen, plan, cfg, th, set)
    card(pen, 20, 356, 560, 212, th)
    local hunting = not Smith.away and (not plan or plan.base)
    if hunting then
        if pen:chip(38, 525, 258, 30, "Both prefixes ready", { on = cfg.base == "exact", size = 12 }) then set("base", "exact") end
        if pen:chip(304, 525, 258, 30, "Cheap base, mana later", { on = cfg.base == "cheap", size = 12 }) then set("base", "cheap") end
        paragraph(pen, 38, 480, cfg.base == "cheap" and "Only the spell cost prefix, the rest free. Much cheaper per vial, but +mana is rolled later and can miss." or "Spell cost and +165 mana are already on it. Rare and expensive, and four of five vials miss on average if all results are equally likely.", 520, 12.5, th.text2, 2)
    end
    if not plan then
        pen:text(38, 370, Smith.away and "The ring is in the Well of Souls" or "Get a Mnemonic Ring", 17, th.text, nil, "bold")
        paragraph(pen, 38, 397, Smith.away and "Reveal, reroll and choose from here. Then put the ring back into your inventory." or "Put yours into your inventory, rare and item level 79 or higher, with two suffixes. Or let me search for one.", 520, 13, th.text2, 4)
        return
    end
    pen:text(38, 370, plan.title, 17, th.text, nil, "bold")
    local n = paragraph(pen, 38, 396, plan.text, 520, 13, th.text2, 3)
    local y = 400 + n * 18
    if plan.id == "nocost" and pen:chip(38, 440, 258, 30, "Go on without spell cost", { size = 12 }) then Smith.accept() end
    if plan.removes and #plan.removes > 0 then
        local names = {}
        for i, m in ipairs(plan.removes) do names[i] = m.text end
        pen:text(38, y, pen:fit("Can go: " .. table.concat(names, " or "), 520, 13, "medium"), 13, th.warning, nil, "medium")
    end
    local need = Recipe.needs(plan)
    for i, m in ipairs(need) do
        if i <= 3 then material(pen, 34 + (i - 1) * 179, 464, 174, m.id, m.n, th) end
    end
    if plan.step == 4 and not hunting then
        if pen:chip(34, 525, 78, 30, "T1 only", { on = cfg.regen == 6, size = 12 }) then set("regen", 6) end
        if pen:chip(118, 525, 88, 30, "50% is ok", { on = cfg.regen == 5, size = 12 }) then set("regen", 5) end
        if pen:chip(222, 525, 160, 30, "Annul, then exalt", { on = cfg.method == "annul", size = 12 }) then set("method", cfg.method == "annul" and "chaos" or "annul") end
        if plan.id == "chaos" and pen:chip(398, 525, 168, 30, "Repeat up to " .. cfg.limit .. " div", { on = cfg.loop, size = 12, icon = "refresh-cw" }) then set("loop", not cfg.loop) end
    elseif plan.id == "done" then
        pen:text(38, 480, "You used " .. Market.money(Smith.spent) .. " of materials, base not included.", 13, GOLD, nil, "medium")
    elseif plan.id == "bone" or plan.id == "reveal" then
        if pen:chip(38, 525, 270, 30, "Reroll with Omen of Abyssal Echoes", { on = cfg.echoes, size = 12 }) then set("echoes", not cfg.echoes) end
    elseif plan.step == 2 and Smith.vials > 0 then
        pen:text(38, 534, "Vials so far: " .. Smith.vials .. ", +1 Wind: " .. Smith.winds, 12.5, th.text2, nil, "medium")
    end
end

local function main_button(pen, act, th, now)
    local y, h = 580, 54
    local w = act.stop and 440 or 560
    local live = act.go and not act.off and not act.busy
    local over, click = pen:hit(20, y, w, h)
    if live then
        local a, b = th.accent2, th.accent
        if act.warn then a, b = th.warning, th.warning end
        if act.buy then a, b = GOLD, GOLD end
        pen:glow(20, y, w, h, alpha(b, over and 130 or 70), 16, 17)
        pen:rect(20, y, w, h, { gradient = { a, b }, rounding = 17 })
        if over then pen:rect(20, y, w, h, { color = { 255, 255, 255, 26 }, rounding = 17 }) end
        pen:text(20 + w / 2, y + 16, pen:fit(act.text, w - 30, 17, "bold"), 17, INK, "center", "bold")
    else
        pen:rect(20, y, w, h, { color = alpha(th.raised, 170), rounding = 17, border = alpha(act.busy and th.accent or th.muted, act.busy and 150 or 60), border_width = 1.2 })
        if act.busy and not th.reduce_motion then
            local t = (now % 1400) / 1400
            pen:rect(34 + (w - 130) * t, y + h - 6, 100, 2.5, { color = alpha(th.accent, 200), rounding = 1 })
        end
        pen:text(20 + w / 2, y + 17, pen:fit(act.text, w - 30, 15.5, "semibold"), 15.5, act.busy and th.text or th.text2, "center", "semibold")
    end
    if act.stop and pen:chip(20 + w + 8, y, 112, h, act.busy and "Stop" or "Cancel", { size = 14 }) then
        act.stop()
        return
    end
    local note = nil
    for _, n in ipairs({ Smith.note or false, Shop.note or false, Base.note or false, Trader.note or false }) do
        if n and now - n.at < NOTE_MS and (not note or n.at > note.at) then note = n end
    end
    if note then
        local tone = note.kind == "error" and th.error or note.kind == "warning" and th.warning or note.kind == "success" and th.success or th.text2
        pen:text(300, 643, pen:fit(note.text, 556, 13, "medium"), 13, tone, "center", "medium")
    elseif act.sub then
        pen:text(300, 643, pen:fit(act.sub, 556, 13), 13, act.warn and th.warning or th.text2, "center")
    end
    if live and click then act.go() end
end

local function choices(pen, mods, th, now)
    pen:text(38, 682, "The Well offers", 15, th.text, nil, "semibold")
    for i, m in ipairs(mods) do
        if i <= 3 then
            local y = 712 + (i - 1) * 64
            local hit = m.mod == Recipe.COOLDOWN
            local text = type(m.text) == "table" and m.text[1] or m.text or m.mod
            text = tostring(text):gsub("%[([^%]|]*)|?([^%]]*)%]", function(a, b) return b ~= "" and b or a end)
            local over, click = pen:hit(34, y, 532, 56)
            local tone = hit and th.success or th.muted
            if hit then pen:glow(34, y, 532, 56, alpha(th.success, 90), 14, 14) end
            pen:rect(34, y, 532, 56, { color = alpha(hit and Pen.mix(th.raised, th.success, 0.2) or th.raised, over and 255 or 190), rounding = 14, border = alpha(tone, hit and 255 or over and 180 or 70), border_width = hit and 1.8 or 1 })
            pen:text(54, y + 18, pen:fit(text, 400, 14.5, "medium"), 14.5, th.text, nil, "medium")
            pen:text(550, y + 19, hit and "This one" or "Take", 13, hit and th.success or th.text2, "right", "semibold")
            if click then Smith.choose(m.index, text, now) end
        end
    end
end

local function offers(pen, cfg, th)
    local list = Base.offers
    pen:text(38, 682, #list == 0 and "Bases" or #list .. (#list == 1 and " matching base" or " matching bases"), 15, th.text, nil, "semibold")
    if #list == 0 then
        paragraph(pen, 38, 712, Base.search and "Reading the listings." or Base.searched and "Nothing on the market matches every rule right now. Try again later." or "The search checks the item level, the prefixes with their real tier, two suffixes, and that nothing is fractured, crafted, desecrated or corrupted.", 520, 13, th.text2, 4)
        return
    end
    View.scroll = math.clamp(View.scroll - pen:scroll(20, 670, 560, 240), 0, math.max(0, #list - 4))
    for i = 1, 4 do
        local o = list[i + View.scroll]
        if o then
            local y = 708 + (i - 1) * 49
            local over, click = pen:hit(34, y, 532, 44)
            pen:rect(34, y, 532, 44, { color = alpha(th.raised, over and 255 or 170), rounding = 12, border = alpha(over and th.accent or th.muted, over and 200 or 50), border_width = 1 })
            pen:text(50, y + 13, o.implicit .. "%", 15, o.implicit >= 6 and th.success or th.text, nil, "bold")
            pen:text(90, y + 7, (o.ring.mana and "+" .. tostring(o.ring.mana.value) .. " mana, " or "Mana slot free, ") .. tostring(o.ring.cost.value) .. "% cost, level " .. o.ring.ilvl, 12.5, th.text, nil, "medium")
            pen:text(90, y + 24, pen:fit(o.ring.suffixes[1].text .. ", " .. o.ring.suffixes[2].text, 330, 11.5), 11.5, th.text2)
            pen:text(552, y + 13, o.listing.price.text, 13.5, GOLD, "right", "semibold")
            if click then View.offer = o end
        end
    end
    if #list > 4 then
        pen:rect(572, 708, 3, 191, { color = alpha(th.muted, 40), rounding = 2 })
        pen:rect(572, 708 + 191 * View.scroll / #list, 3, 191 * 4 / #list, { color = alpha(th.accent, 180), rounding = 2 })
    end
end

local function offer_ask(pen, cfg, th)
    local o = View.offer
    pen:text(38, 682, "Buy this base?", 15, th.text, nil, "semibold")
    pen:text(38, 712, (o.ring.mana and "+" .. tostring(o.ring.mana.value) .. " mana, " or "Mana slot free, ") .. tostring(o.ring.cost.value) .. "% cost efficiency, " .. o.implicit .. "% implicit", 14, th.text, nil, "medium")
    pen:text(38, 734, pen:fit(o.ring.suffixes[1].text .. ", " .. o.ring.suffixes[2].text, 520, 13), 13, th.text2)
    pen:text(38, 762, o.listing.price.text, 24, GOLD, nil, "bold")
    paragraph(pen, 38, 798, "I travel to " .. o.listing.seller .. ", check the ring and the price again, and buy it. If anything differs, I buy nothing.", 520, 13, th.text2, 2)
    if pen:chip(34, 850, 360, 44, "Travel and buy", { on = true, icon = "coins", size = 15 }) then
        View.offer = nil
        Base.buy(o, cfg.trade)
    elseif pen:chip(404, 850, 162, 44, "Back", { size = 14 }) then
        View.offer = nil
    end
end

local STATUS = { wait = "Waiting", none = "Not for sale", done = "Bought", failed = "Not bought" }

local function shopping(pen, ring, cfg, th)
    local s = Shop.run
    if s then
        pen:text(38, 682, s.phase == "ready" and "Your shopping list" or s.phase == "buy" and "Buying" or "Checking the exchange", 15, th.text, nil, "semibold")
        for i, it in ipairs(s.items) do
            if i <= 9 then
                local line = it.status == "quoted" and it.q.pay .. " " .. (Market.SHORT[it.coin] or "") .. (it.dear and ", pricey" or "") or STATUS[it.status]
                material(pen, 34 + ((i - 1) % 3) * 179, 710 + ((i - 1) // 3) * 56, 174, it.id, it.n, th, it.n .. " x: " .. line)
            end
        end
        return
    end
    local all, miss, worth = rest(ring, cfg, Smith.flags)
    pen:text(38, 682, "Everything for the rest", 15, th.text, nil, "semibold")
    pen:text(562, 684, not Smith.stocked and "Stash not read yet" or #miss == 0 and "Complete" or "Missing about " .. Market.money(worth), 13, #miss == 0 and th.success or GOLD, "right", "medium")
    for i, m in ipairs(all) do
        if i <= 9 then material(pen, 34 + ((i - 1) % 3) * 179, 708 + ((i - 1) // 3) * 54, 174, m.id, m.n, th) end
    end
    if #miss > 0 and Smith.stocked and not Smith.run and not Trader.run and not Base.search then
        if pen:chip(34, 872, 532, 32, "Get live prices for all " .. #miss, { icon = "coins", size = 13 }) then Shop.start(miss) end
    end
end

function View.draw(pen, plan, cfg, th, now, set, close)
    header(pen, th, close)
    local ring = Smith.ring
    hero(pen, ring, plan, cfg, th, now)
    stepper(pen, Smith.away and { step = 5 } or plan, th)
    step_card(pen, not Smith.away and plan or nil, cfg, th, set)
    local act = View.action(plan, cfg, now)
    main_button(pen, act, th, now)
    card(pen, 20, 670, 560, 242, th)
    local w = Smith.well
    local mods = w and w.revealed and w.mods
    if mods and #mods > 0 then
        choices(pen, mods, th, now)
    elseif View.offer and not Trader.run then
        offer_ask(pen, cfg, th)
    elseif not Shop.run and (Base.search or plan and plan.id == "nocost" or Base.searched and (not ring or plan and plan.base)) then
        offers(pen, cfg, th)
    else
        shopping(pen, ring, cfg, th)
    end
end

return View
