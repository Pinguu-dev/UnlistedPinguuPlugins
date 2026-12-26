local World = require("world")
local Words = require("words")
local Finds = require("finds")
local Surface = require("surface")
local Pen = require("pen")

local alpha = Pen.alpha
local Panels = { scroll = 0 }

local BRIGHT, INK = { 236, 242, 252, 255 }, { 8, 12, 21, 255 }
local ROW = 60
local SORTS = { { "near", "Nearest" }, { "name", "A to Z" }, { "value", "Value" } }
local STOPS = 5

local zones, before = {}, {}

function Panels.begin()
    before, zones = zones, {}
end

function Panels.free(mx, my)
    for _, z in ipairs(before) do
        if mx >= z[1] and mx < z[1] + z[3] and my >= z[2] and my < z[2] + z[4] then return false end
    end
    return true
end

local function plate(pen, x, y, w, h, th, tone)
    zones[#zones + 1] = { pen.x + x * pen.k, pen.y + y * pen.k, w * pen.k, h * pen.k }
    pen:rect(x, y, w, h, { gradient = { { 19, 27, 47, 246 }, { 10, 15, 28, 250 } }, vertical = true, rounding = 18, border = alpha(tone or th.accent, tone and 120 or 60), border_width = 1.2 })
end

local function badge(pen, x, y, size, id, th, tone)
    local c = Words.content(id)
    if c.icon then
        pen:image(x, y, c.icon, size)
    else
        pen:circle(x + size / 2, y + size / 2, size * 0.36, { color = alpha(tone or th.accent, 50) })
        pen:icon(x + size * 0.27, y + size * 0.27, "sparkles", size * 0.46, tone or th.accent)
    end
    return c
end

local function wrap(pen, text, limit, size, most)
    local out, rest = {}, text
    while rest ~= "" and #out < most do
        local line, tail = "", rest
        while tail ~= "" do
            local word, after = tail:match("^(%S+)%s*(.*)$")
            local try = line == "" and word or line .. " " .. word
            if line ~= "" and pen:width(try, size) > limit then break end
            line, tail = try, after
        end
        if #out == most - 1 and tail ~= "" then line = pen:fit(rest, limit, size) end
        out[#out + 1] = line
        rest = tail
    end
    return out
end

function Panels.head(pen, th, W)
    pen:circle(48, 50, 46, { color = alpha(th.accent, 60), edge = alpha(th.accent, 0) })
    pen:icon(30, 32, "compass", 36, th.accent)
    pen:text(80, 24, "Atlas Explorer", 28, BRIGHT, nil, "bold")
    local share = World.n > 0 and World.finished / World.n or 0
    pen:text(82, 60, Words.number(World.finished) .. " of " .. Words.number(World.n) .. " known maps finished", 13.5, th.text2, nil, "medium")
    pen:rect(82, 82, 205, 5, { color = alpha(th.muted, 60), rounding = 2.5 })
    pen:rect(82, 82, math.max(5, 205 * share), 5, { gradient = { th.accent2, th.accent }, rounding = 2.5 })
    if pen:chip(W - 62, 24, 38, 34, "", { icon = "x", size = 15 }) then return "close" end
end

function Panels.search(pen, th, W, query)
    local w = 460
    local x = (W - w) / 2
    plate(pen, x, 24, w, 46, th)
    pen:icon(x + 17, 37, "search", 19, th.accent)
    local size = 16 * pen.k
    local text, active = Surface.field("search", pen.x + (x + 48) * pen.k, pen.y + 26 * pen.k, (w - 100) * pen.k, 42 * pen.k, size, query)
    if text == "" then
        pen:text(x + 48, 36.5, "Map, boss, reward, player or biome", 15.5, th.muted)
    else
        pen:text(x + 48, 36, pen:fit(text, w - 110, 16, "medium"), 16, BRIGHT, nil, "medium")
        if pen:chip(x + w - 42, 33, 28, 28, "", { icon = "x", size = 12 }) then text = "" end
    end
    if active and core.get_update_time() % 1000 < 550 then
        pen:rect(x + 49 + math.min(w - 110, text == "" and 0 or pen:width(text, 16, "medium")), 37, 1.6, 21, { color = th.accent })
    end
    return text
end

function Panels.groups(pen, th, W, current)
    local widths, total = {}, 0
    for i, g in ipairs(Finds.GROUPS) do
        widths[i] = 52 + pen:width(g.name, 13, "medium") + pen:width(Words.number(Finds.count[g.id] or 0), 13, "bold")
        total += widths[i] + 8
    end
    local x, y, pick = math.max(24, (W - total + 8) / 2), 84, nil
    for i, g in ipairs(Finds.GROUPS) do
        local w, on = widths[i], current == g.id
        zones[#zones + 1] = { pen.x + x * pen.k, pen.y + y * pen.k, w * pen.k, 36 * pen.k }
        local over, click = pen:hit(x, y, w, 36)
        if on then pen:glow(x, y, w, 36, alpha(g.color, 80), 12, 18) end
        pen:rect(x, y, w, 36, { color = on and alpha(Pen.mix(INK, g.color, 0.32), 250) or { 15, 22, 39, over and 255 or 238 }, rounding = 18, border = alpha(g.color, on and 255 or over and 190 or 70), border_width = on and 1.6 or 1 })
        if g.image then pen:image(x + 9, y + 6, g.image, 24) else pen:icon(x + 13, y + 9.5, g.icon, 17, g.color) end
        pen:text(x + 38, y + 10, g.name, 13, (on or over) and BRIGHT or th.text2, nil, "medium")
        pen:text(x + w - 12, y + 10, Words.number(Finds.count[g.id] or 0), 13, g.color, "right", "bold")
        if click then pick = on and "" or g.id end
        x += w + 8
    end
    return pick
end

local function row_icon(pen, x, y, i, group, th)
    if group and group.image and group.id ~= "league" then return pen:image(x, y, group.image, 36) end
    if group and group.id == "league" then return pen:image(x, y, Finds.badge(i), 36) end
    local first = World.content[i][1]
    if first and Words.content(first).icon and not (group and group.icon) then return pen:image(x, y, Words.content(first).icon, 36) end
    local tone = group and group.color or th.accent
    pen:circle(x + 18, y + 18, 15, { color = alpha(tone, 42) })
    pen:icon(x + 9.5, y + 9.5, group and group.icon or "map", 17, tone)
end

function Panels.results(pen, th, W, H, s, dist)
    local out = {}
    local group = Finds.BY[s.group]
    if not group and s.query == "" then return out end
    local list = Finds.list
    local x, w, y = W - 404, 380, 140
    local h = H - y - 24
    local fits = math.floor((h - 148) / ROW)
    local need = math.min(fits, math.max(#list, 2))
    h = 148 + need * ROW
    plate(pen, x, y, w, h, th, group and group.color)
    pen:text(x + 20, y + 16, pen:fit(s.query ~= "" and "Search" .. (group and " in " .. group.name or "") or group.name, 240, 19, "bold"), 19, BRIGHT, nil, "bold")
    pen:text(x + w - 20, y + 20, Words.number(#list) .. (#list == 1 and " match" or " matches"), 13.5, group and group.color or th.accent, "right", "semibold")
    local cx = x + 20
    for _, o in ipairs(SORTS) do
        if o[1] ~= "value" or s.group == "reward" then
            local cw = pen:width(o[2], 12.5, "medium") + 24
            if pen:chip(cx, y + 48, cw, 27, o[2], { on = s.sort == o[1] }) then out.sort = o[1] end
            cx += cw + 6
        end
    end
    local top, most = y + 86, math.max(0, #list - need)
    Panels.scroll = math.clamp(Panels.scroll - pen:scroll(x, top, w, need * ROW) * 2, 0, most)
    local from = math.floor(Panels.scroll)
    if #list == 0 then
        pen:icon(x + w / 2 - 14, top + 18, "search", 28, th.muted)
        pen:text(x + w / 2, top + 58, "Nothing found", 15, th.text2, "center", "semibold")
        pen:text(x + w / 2, top + 80, "Move around the Atlas to discover more maps.", 13, th.muted, "center")
    end
    for q = 1, need do
        local i = list[from + q]
        if i then
            local ry = top + (q - 1) * ROW
            local over, click = pen:hit(x + 10, ry, w - 26, ROW - 4)
            local on = s.selected == i
            if on or over then pen:rect(x + 10, ry, w - 26, ROW - 4, { color = alpha(on and th.accent or th.raised, on and 40 or 210), rounding = 13, border = on and alpha(th.accent, 200) or nil, border_width = 1.2 }) end
            row_icon(pen, x + 19, ry + 10, i, group, th)
            local done = World.status[i] == World.DONE
            local far = done and "Finished" or dist[i] and Words.maps(dist[i]) or "No path yet"
            local fw = pen:width(far, 13, "semibold")
            pen:text(x + 66, ry + 10, pen:fit(World.name[i], w - 112 - fw, 15, "semibold"), 15, done and th.muted or BRIGHT, nil, "semibold")
            pen:text(x + w - 28, ry + 11, far, 13, done and th.success or dist[i] and (group and group.color or th.accent) or th.muted, "right", "semibold")
            local sub = World.reward[i] or World.owner[i]
            if not sub then
                local names = {}
                for _, c in ipairs(World.content[i]) do
                    if #names < 2 then names[#names + 1] = Words.content(c).name end
                end
                if World.biome[i] then names[#names + 1] = World.biome[i] end
                sub = table.concat(names, ", ")
            end
            pen:text(x + 66, ry + 31, pen:fit(sub, w - 110, 12.5), 12.5, World.reward[i] and Finds.BY.reward.color or th.text2)
            if click then out.pick = i end
            if over then out.hover = i end
        end
    end
    if most > 0 then
        local th_h = need * ROW - 8
        local bar = math.max(30, th_h * need / #list)
        pen:rect(x + w - 11, top + 2 + (th_h - bar) * Panels.scroll / most, 4, bar, { color = alpha(th.muted, 130), rounding = 2 })
    end
    local reachable = 0
    for _, i in ipairs(list) do
        if dist[i] and World.status[i] ~= World.DONE then reachable += 1 end
        if reachable >= STOPS then break end
    end
    local label = reachable > 1 and "Plan a tour to the nearest " .. reachable or "No tour possible here"
    if pen:chip(x + 16, y + h - 50, w - 32, 36, label, { icon = "sparkles", size = 14, off = reachable < 2, on = reachable > 1, color = group and group.color }) then out.tour = reachable end
    return out
end

local function button(pen, x, y, w, text, icon, th)
    local over, click = pen:hit(x, y, w, 42)
    pen:glow(x, y, w, 42, alpha(th.accent, over and 110 or 55), 12, 14)
    pen:rect(x, y, w, 42, { gradient = { th.accent2, th.accent }, rounding = 14 })
    if over then pen:rect(x, y, w, 42, { color = { 255, 255, 255, 30 }, rounding = 14 }) end
    local tw = pen:width(text, 15, "bold")
    pen:icon(x + (w - tw - 26) / 2, y + 12, icon, 18, INK)
    pen:text(x + (w - tw - 26) / 2 + 26, y + 11, text, 15, INK, nil, "bold")
    return click
end

local function timeline(pen, x, y, w, plan, th, tone, most)
    local path = plan.legs[1].path
    local shown = math.min(#path, most)
    for q = 1, shown do
        local i = path[#path > most and q > most - 2 and #path - (most - q) or q]
        local ly = y + (q - 1) * 25
        if q < shown then pen:line(x + 7, ly + 14, x + 7, ly + 31, 2, alpha(tone, 110)) end
        if #path > most and q == most - 2 then
            pen:text(x + 26, ly + 1, "and " .. (#path - most + 1) .. " more", 13, th.muted)
        else
            pen:circle(x + 7, ly + 9, q == shown and 6 or 4, { color = tone })
            pen:text(x + 26, ly + 1, pen:fit(World.name[i], w - 110, 13.5, q == shown and "semibold" or nil), 13.5, q == shown and BRIGHT or th.text2, nil, q == shown and "semibold" or nil)
            if q == 1 then pen:text(x + w, ly + 1, "Start here", 12.5, tone, "right", "medium") end
        end
    end
    return shown * 25
end

function Panels.details(pen, th, H, s, preview, tracked)
    local i, out = s.selected, {}
    if not i then return out end
    local x, y, w = 24, 140, 400
    local cards, tall = {}, 0
    for _, c in ipairs(World.content[i]) do
        if #cards < 4 then
            local info = Words.content(c)
            local lines = info.text ~= "" and wrap(pen, info.text, w - 100, 12.5, 2) or {}
            cards[#cards + 1] = { id = c, lines = lines, h = math.max(44, 25 + #lines * 17) + 6 }
            tall += cards[#cards].h
        end
    end
    local path = preview and #preview.legs[1].path or 0
    local steps = math.min(path, 7)
    local extra = (World.reward[i] or World.owner[i]) and 58 or 0
    local h = 106 + tall + extra + (steps > 0 and 40 + steps * 25 or 34) + 66
    plate(pen, x, y, w, h, th)
    pen:text(x + 22, y + 16, pen:fit(World.name[i], w - 116, 23, "bold"), 23, BRIGHT, nil, "bold")
    local fav = Finds.fav[World.tag(i)] == true
    if pen:chip(x + w - 88, y + 16, 34, 32, "", { icon = "heart", size = 14, on = fav, color = Finds.BY.fav.color }) then out.fav = true end
    if pen:chip(x + w - 48, y + 16, 32, 32, "", { icon = "x", size = 13 }) then out.close = true end
    local st = World.status[i]
    local tone = st == World.DONE and th.success or st == World.LOCKED and th.muted or st == 3 and th.error or st == 1 and th.accent or th.text2
    local label = st == 1 and "Ready to run" or st == 4 and "Not reached yet" or World.STATUS[st]
    local lw = pen:width(label, 12.5, "semibold") + 22
    pen:rect(x + 22, y + 54, lw, 25, { color = alpha(tone, 42), rounding = 12.5 })
    pen:text(x + 22 + lw / 2, y + 59, label, 12.5, tone, "center", "semibold")
    local more = { World.biome[i] }
    if World.points[i] > 0 then more[#more + 1] = "+" .. World.points[i] .. " Atlas point" .. (World.points[i] > 1 and "s" or "") end
    pen:text(x + 34 + lw, y + 59, table.concat(more, ",  "), 13, World.points[i] > 0 and Finds.BY.points.color or th.text2, nil, "medium")
    local at = y + 94
    if extra > 0 then
        pen:rect(x + 16, at, w - 32, 48, { color = alpha(Finds.BY.reward.color, 28), rounding = 13, border = alpha(Finds.BY.reward.color, 110), border_width = 1 })
        pen:image(x + 24, at + 6, Finds.BY.reward.image, 36)
        local v = Words.value(i)
        pen:text(x + 70, at + 7, pen:fit(World.reward[i] or "Player hideout", 210, 15, "semibold"), 15, BRIGHT, nil, "semibold")
        pen:text(x + 70, at + 27, World.owner[i] and pen:fit("Hideout of " .. World.owner[i], 210, 12.5) or "Reward for visiting", 12.5, th.text2)
        if v > 0 then pen:text(x + w - 30, at + 15, Words.number(v) .. " chaos", 14, Finds.BY.points.color, "right", "bold") end
        at += extra
    end
    for _, c in ipairs(cards) do
        local info = badge(pen, x + 20, at, 40, c.id, th)
        pen:text(x + 72, at + (c.lines[1] and 2 or 11), pen:fit(info.name, w - 96, 14.5, "semibold"), 14.5, BRIGHT, nil, "semibold")
        for q, line in ipairs(c.lines) do pen:text(x + 72, at + 4 + q * 17, line, 12.5, th.text2) end
        at += c.h
    end
    if steps > 0 then
        pen:line(x + 20, at + 2, x + w - 20, at + 2, 1, alpha(th.muted, 50))
        pen:text(x + 22, at + 12, "Your way there", 14, BRIGHT, nil, "semibold")
        pen:text(x + w - 22, at + 12, Words.maps(preview.maps) .. " to run", 13.5, th.accent, "right", "semibold")
        at += 38 + timeline(pen, x + 22, at + 38, w - 44, preview, th, th.accent, 7)
    else
        pen:text(x + 22, at + 6, st == World.DONE and "You have finished this map." or "I do not know a path to this map yet.", 13.5, th.text2)
        at += 34
    end
    if button(pen, x + 16, y + h - 56, steps > 0 and 214 or w - 32, "Show on the Atlas", "map-pin", th) then out.fly = true end
    if steps > 0 and pen:chip(x + 238, y + h - 56, w - 254, 42, tracked and "Stop route" or "Track route", { icon = tracked and "x" or "pin", size = 14, on = tracked, color = Finds.BY.points.color }) then out.track = true end
    return out
end

function Panels.tour(pen, th, H, track, gold)
    local out = {}
    local x, w = 24, 400
    local n = math.min(#track.legs, 6)
    local h = 118 + n * 46
    local y = H - h - 24
    plate(pen, x, y, w, h, th, gold)
    pen:icon(x + 20, y + 19, "pin", 20, gold)
    pen:text(x + 50, y + 16, #track.legs > 1 and "Your tour" or "Your route", 19, BRIGHT, nil, "bold")
    pen:text(x + w - 20, y + 20, Words.maps(track.maps) .. " in total", 13.5, gold, "right", "semibold")
    for q = 1, n do
        local leg = track.legs[q]
        local ry = y + 52 + (q - 1) * 46
        local over, click = pen:hit(x + 10, ry, w - 20, 42)
        if over then pen:rect(x + 10, ry, w - 20, 42, { color = alpha(th.raised, 200), rounding = 12 }) end
        pen:circle(x + 33, ry + 21, 12, { color = gold })
        pen:text(x + 33, ry + 12.5, tostring(q), 14, INK, "center", "bold")
        pen:text(x + 56, ry + 4, pen:fit(World.name[leg.target], 220, 14.5, "semibold"), 14.5, BRIGHT, nil, "semibold")
        pen:text(x + 56, ry + 23, pen:fit(#leg.path == 1 and "Ready to run now" or "Start with " .. World.name[leg.path[1]], 230, 12.5), 12.5, th.text2)
        pen:text(x + w - 24, ry + 13, "+" .. Words.maps(leg.maps), 13, gold, "right", "semibold")
        if click then out.pick = leg.target end
    end
    if pen:chip(x + 16, y + h - 50, 180, 36, "Show it all", { icon = "maximize-2", size = 13.5 }) then out.fit = true end
    if pen:chip(x + 204, y + h - 50, 180, 36, "Stop", { icon = "x", size = 13.5 }) then out.stop = true end
    return out, h
end

function Panels.tools(pen, th, W, H, me)
    local w = me and 236 or 140
    local x, y, out = (W - w) / 2, H - 68, nil
    plate(pen, x, y, w, 44, th)
    if pen:chip(x + 8, y + 7, 38, 30, "", { icon = "minus", size = 14 }) then out = "out" end
    if pen:chip(x + 50, y + 7, 38, 30, "", { icon = "plus", size = 14 }) then out = "in" end
    if pen:chip(x + 92, y + 7, 40, 30, "", { icon = "maximize-2", size = 14 }) then out = "all" end
    if me and pen:chip(x + 136, y + 7, 92, 30, "Find me", { size = 13 }) then out = "me" end
    return out
end

function Panels.tip(pen, th, W, H, i, sx, sy, dist)
    local x, y = (sx - pen.x) / pen.k + 20, (sy - pen.y) / pen.k - 34
    local names = {}
    for _, c in ipairs(World.content[i]) do
        if #names < 3 then names[#names + 1] = Words.content(c).name end
    end
    local sub = World.status[i] == World.DONE and "Finished" or dist[i] and Words.maps(dist[i]) .. " to run" or "No path yet"
    if World.biome[i] then sub ..= ",  " .. World.biome[i] end
    local line = table.concat(names, ", ")
    local w = math.min(330, 28 + math.max(pen:width(World.name[i], 15.5, "bold"), pen:width(sub, 13), pen:width(line, 13)))
    local h = line ~= "" and 74 or 54
    if x + w > W - 12 then x -= w + 40 end
    y = math.clamp(y, 12, H - h - 12)
    pen:rect(x, y, w, h, { color = { 12, 18, 33, 250 }, rounding = 12, border = alpha(th.accent, 130), border_width = 1.2 })
    pen:text(x + 14, y + 8, pen:fit(World.name[i], w - 26, 15.5, "bold"), 15.5, BRIGHT, nil, "bold")
    pen:text(x + 14, y + 30, pen:fit(sub, w - 26, 13), 13, th.accent, nil, "medium")
    if line ~= "" then pen:text(x + 14, y + 49, pen:fit(line, w - 26, 13), 13, th.text2) end
end

function Panels.reset()
    Panels.scroll = 0
end

return Panels
