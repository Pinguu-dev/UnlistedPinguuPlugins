local Graph = require("graph")
local Guide = require("guide")
local Overlay = require("overlay")
local Paint = require("paint")
local Skin = require("skin")
local fit = require("fit")

local kit = core.ui.kit
local alpha = Skin.alpha
local button, plate, choice = Paint.button, Paint.plate, Paint.choice

local HEIGHT, TOP, GAP = 724, 128, 12
local LIST_W, PAD = 480, 16
local ROW, LIST_TOP = 52, 58
local PER_PAGE = 10
local PICK = 12
local STRAIGHT = 16
local CLEAR = { 0, 0, 0, 0 }
local NOTE = { success = Skin.GOOD, error = Skin.BAD, warning = Skin.WARNING }
local WISH = Overlay.WISH

local View = {}
local tab, page = 1, 1
local map = {}
local shown = 0
local last_frame, read_frame = 0, -1

local function plural(n, word)
    return n .. " " .. word .. (n == 1 and "" or "s")
end

local function class_name()
    return Guide.mine and Guide.mine.class
end

local function stats_soon(id)
    local known = Graph.known_stats(id, class_name())
    if known or read_frame == last_frame then return known end
    read_frame = last_frame
    return Graph.stats(id, class_name())
end

local function landing(p, w, in_game)
    plate(p, 0, 0, w, HEIGHT, Skin.MAIN, 130)
    local cx = w / 2
    p:circle(cx, 190, 170, { color = alpha(Skin.MAIN, 60), edge = alpha(Skin.MAIN, 0) })
    p:icon(cx - 40, 146, "compass", { size = 80, color = Skin.LIGHT })
    p:text(cx, 278, "Build a clean tree", { size = 34, font = "bold", align = "center", color = Skin.WHITE })
    p:text(cx, 326, "Copy a Path of Building code or an official build file, then press the button.", { size = 15, align = "center", color = Skin.MUTED })
    if button(p, cx - 170, 366, 340, 60, "Paste build", Skin.MAIN, Graph.ready, "download") then Guide.import(core.imgui.get_clipboard_text()) end
    local note = Guide.note()
    if note then p:text(cx, 444, note.text, { size = 14, font = "semibold", align = "center", color = NOTE[note.kind] })
    elseif not in_game then p:text(cx, 444, "Load your character to compare your own tree.", { size = 14, align = "center", color = Skin.MUTED }) end
    local cards = {
        { "plus", "What is missing", "In the best order, point by point" }, { "circle-x", "What is wrong", "And what you can take back now" }, { "map", "Right on your tree", "Soft marks you can switch off" },
    }
    local sw = math.min(300, (w - 120) / 3)
    for i, c in ipairs(cards) do
        local x = cx + (i - 2) * (sw + 20) - sw / 2
        p:rect(x, 500, sw, 130, { color = alpha(Skin.PLATE, 90), rounding = 14, border = alpha(Skin.SECOND, 90), border_width = 1 })
        p:icon(x + sw / 2 - 14, 520, c[1], { size = 28, color = Skin.LIGHT })
        p:text(x + sw / 2, 562, c[2], { size = 16, font = "semibold", align = "center", color = Skin.TEXT })
        p:text(x + sw / 2, 590, c[3], { size = 13, align = "center", color = Skin.MUTED })
    end
    p:text(cx, 660, "It never takes or refunds a point by itself.", { size = 13, align = "center", color = Skin.LIGHT })
end

local function summary(R)
    if not R then return "Comparing your tree", Skin.MUTED end
    if not R.class_ok then return "This build is a " .. Guide.build.class .. ", you play a " .. tostring(class_name()) .. ".", Skin.BAD end
    if not R.asc_ok then return "Other ascendancy (" .. tostring(R.goal_asc) .. "), so I only compare the main tree.", Skin.WARNING end
    if #R.steps == 0 and #R.wrong == 0 and #R.fixes == 0 then return "Your tree is exactly like the build.", Skin.GOOD end
    if R.short > 0 then return "The build needs " .. plural(R.short, "more point") .. " than you have at level " .. R.points.level .. ".", Skin.MUTED end
    return R.left > 0 and plural(R.left, "point") .. " to spend now." or "No free points right now.", Skin.MUTED
end

local function header(p, w, still)
    local R, s = Guide.result, Guide.store()
    plate(p, 0, 0, w, TOP - GAP, Skin.MAIN, 130)
    p:rect(1, 1, w - 2, TOP - GAP - 2, { gradient = { alpha(Skin.MAIN, 70), alpha(Skin.DARK, 120) }, rounding = 16 })
    local match = R and R.class_ok and R.match or 0
    if still or math.abs(shown - match) < 0.003 then shown = match else shown += (match - shown) * 0.12 end
    p:ring(66, 58, 40, shown, { thickness = 7, color = match >= 0.999 and Skin.GOOD or Skin.MAIN, track = alpha(Skin.PLATE, 200) })
    p:text(66, 45, R and R.class_ok and string.format("%.0f%%", math.floor(shown * 100 + 1e-6)) or "?", { size = 20, font = "bold", align = "center", color = Skin.WHITE })
    local spec = Guide.spec()
    local room = w - 124 - 540
    p:text(124, 16, fit(p, ((R and R.goal_asc or Guide.build.class) .. (Guide.build.level and ", level " .. Guide.build.level or "") .. (#Guide.build.specs > 1 and ", " .. spec.title or "")):upper(), room, { size = 12, font = "semibold" }), { size = 12, font = "semibold", color = Skin.LIGHT })
    if R and R.class_ok then
        local x = 124
        for _, c in ipairs({ { #R.steps, "missing", Skin.MAIN }, { #R.wrong, "wrong", Skin.BAD }, { #R.fixes, "to change", Skin.WARNING } }) do
            local n = tostring(c[1])
            p:text(x, 36, n, { size = 32, font = "bold", color = c[1] > 0 and c[3] or alpha(Skin.WHITE, 110) })
            local nw = p:measure(n, { size = 32, font = "bold" })
            p:text(x + nw + 7, 52, c[2], { size = 14, color = Skin.MUTED })
            x += nw + 7 + p:measure(c[2], { size = 14 }) + 22
        end
    end
    local note = Guide.note()
    local text, tone = summary(R)
    if note then text, tone = note.text, NOTE[note.kind] end
    p:text(124, 84, fit(p, text, room, { size = 13 }), { size = 13, color = tone })

    local right = w - 24
    local bx = right - 190
    if button(p, bx, 16, 190, 40, "Load another build", Skin.EDGE, true, "download") then Guide.import(core.imgui.get_clipboard_text()) end
    if button(p, bx, 64, 190, 34, "Remove this build", Skin.EDGE, true, "trash-2") then Guide.forget() return false end

    local sx, sw = bx - 20 - 290, 290
    local over, clicked = p:hit(sx, 14, sw, 40)
    local on = s.on
    if on then p:glow(sx, 14, sw, 40, { color = alpha(Skin.MAIN, 80), size = 14, rounding = 20 }) end
    p:rect(sx, 14, sw, 40, { gradient = on and { alpha(Skin.MAIN, over and 150 or 110), alpha(Skin.SECOND, over and 110 or 70) } or { alpha(Skin.PLATE, over and 200 or 130), alpha(Skin.DARK, 200) }, rounding = 20, border = on and Skin.MAIN or alpha(Skin.EDGE, 120), border_width = 1.5 })
    p:rect(sx + 12, 24, 36, 20, { color = on and Skin.MAIN or alpha(Skin.PLATE, 255), rounding = 10 })
    p:circle(sx + (on and 38 or 22), 34, 7.5, { color = Skin.WHITE })
    p:text(sx + 60, 25, on and "Marks on your tree are on" or "Marks on your tree are off", { size = 14, font = "semibold", color = on and Skin.WHITE or Skin.MUTED })
    if clicked then Overlay.toggle() end
    local a = choice(p, sx, 66, 154, 28, { "Next", "Whole way" }, s.whole == false and 1 or 2)
    if a then s.whole = a == 2 Guide.save() end
    local b = choice(p, sx + 160, 66, 130, 28, { "Soft", "Clear", "Bold" }, s.strength or 1)
    if b then s.strength = b Guide.save() end
    return true
end

local function bounds(R, asc, loose)
    local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
    for _, set in ipairs({ R.goal, R.mine }) do
        for id in pairs(set) do
            local n = Graph.node[id]
            if (n.asc ~= nil) == asc and not loose[id] then x0, x1, y0, y1 = math.min(x0, n.x), math.max(x1, n.x), math.min(y0, n.y), math.max(y1, n.y) end
        end
    end
    return x0, y0, x1, y1
end

local function lay(R, x, y, w, h)
    if map.of == R and map.x == x and map.w == w then return end
    map = { of = R, x = x, w = w, lines = {}, nodes = {} }
    local loose = {}
    for _, id in ipairs(R.loose) do loose[id] = true end
    local function area(asc, ax, ay, aw, ah, most)
        local x0, y0, x1, y1 = bounds(R, asc, loose)
        if x0 > x1 then return end
        local k = math.min(aw / math.max(1, x1 - x0), ah / math.max(1, y1 - y0), most)
        local ox, oy = ax + aw / 2 - (x0 + x1) / 2 * k, ay + ah / 2 - (y0 + y1) / 2 * k
        local function put(id)
            local n = Graph.node[id]
            return ox + n.x * k, oy + n.y * k
        end
        local seen = {}
        local starts = {}
        for _, id in ipairs(R.seeds or {}) do
            if (Graph.node[id].asc ~= nil) == asc then starts[id] = true end
        end
        local function part(id) return R.goal[id] ~= nil or R.mine[id] ~= nil or starts[id] end
        local function visit(id)
            if seen[id] then return end
            seen[id] = true
            local n = Graph.node[id]
            local px, py = put(id)
            if loose[id] and (px < x + 12 or px > x + w - 12 or py < y + 12 or py > y + h - 40) then return end
            local state = R.status[id]
            if starts[id] then state = "start" elseif R.kept[id] then state = "kept" elseif not state and R.goal[id] and not R.mine[id] then state = "loose" end
            map.nodes[#map.nodes + 1] = { id = id, x = px, y = py, r = starts[id] and 7 or n.keystone and 7 or n.big and 5 or 2.6, state = state or "right" }
            for other, edge in pairs(Graph.near[id]) do
                if part(other) and not seen[other] then
                    local qx, qy = put(other)
                    local function kind(i) return R.status[i] == "missing" and 2 or (R.status[i] == "now" or R.status[i] == "later") and 3 or 1 end
                    local ka, kb = kind(id), kind(other)
                    if not (ka == 2 and kb == 3 or ka == 3 and kb == 2) then
                        local a, b = Graph.node[edge.a], Graph.node[edge.b]
                        local pts = { { ox + a.x * k, oy + a.y * k } }
                        local dx, dy = qx - px, qy - py
                        local bend = dx * dx + dy * dy > STRAIGHT * STRAIGHT and Graph.bend(edge)
                        if bend then
                            local ex, ey = (b.x - a.x) * k, (b.y - a.y) * k
                            for i = 1, #bend, 4 do pts[#pts + 1] = { pts[1][1] + ex * bend[i] - ey * bend[i + 1], pts[1][2] + ey * bend[i] + ex * bend[i + 1] } end
                        end
                        pts[#pts + 1] = { ox + b.x * k, oy + b.y * k }
                        map.lines[#map.lines + 1] = { pts = pts, kind = math.max(ka, kb) }
                    end
                end
            end
        end
        for id in pairs(R.goal) do if (Graph.node[id].asc ~= nil) == asc then visit(id) end end
        for id in pairs(R.mine) do if (Graph.node[id].asc ~= nil) == asc then visit(id) end end
        for id in pairs(starts) do visit(id) end
        return true
    end
    area(false, x + 30, y + 30, w - 60, h - 86, 0.5)
    local ax, ay = x + 14, y + h - 190
    if area(true, ax + 16, ay + 16, 128, 108, 0.2) then map.asc = { ax, ay, 160, 140 } end
    table.sort(map.nodes, function(a, b) return a.r < b.r end)
    table.sort(map.lines, function(a, b) return a.kind < b.kind end)
end

local STATE = {
    missing = { "Take this", Skin.MAIN }, now = { "Wrong, you can take it back now", Skin.BAD }, later = { "Wrong, first take the new way", Skin.BAD }, fix = { "You have it, but change it", Skin.WARNING },
    right = { "You have it", Skin.GOOD }, start = { "Your start", Skin.LIGHT }, kept = { "Yours. The build says nothing about weapon set III", Skin.SECOND }, loose = { "Comes from an item or a jewel", Skin.CYAN },
}

local function tip(p, n, x, y, w, h)
    local R, spec = Guide.result, Guide.spec()
    local name = n.state == "start" and Graph.node[n.id].name or Graph.name(n.id, class_name())
    local lines = { { STATE[n.state][1] .. (R.place[n.id] and ", step " .. R.place[n.id] or ""), STATE[n.state][2] } }
    local tag = R.goal[n.id] or R.mine[n.id]
    if tag and tag > 0 then lines[#lines + 1] = { "Only for weapon set " .. Guide.roman(tag), Skin.LIGHT } end
    local wish = spec.attr[n.id]
    if wish then lines[#lines + 1] = { "Choose " .. wish:sub(1, 1):upper() .. wish:sub(2), WISH[wish][2] }
    elseif n.state ~= "start" then
        for _, s in ipairs(stats_soon(n.id) or {}) do lines[#lines + 1] = { s, Skin.TEXT } end
    end
    local bw = p:measure(name, { size = 15, font = "semibold" })
    for _, l in ipairs(lines) do bw = math.max(bw, (p:measure(l[1], { size = 13 }))) end
    bw = math.min(bw + 24, w - 20)
    local bh = 36 + #lines * 19
    local tx, ty = math.clamp(n.x + 16, x + 8, x + w - bw - 8), math.clamp(n.y + 16, y + 8, y + h - bh - 8)
    p:rect(tx, ty, bw, bh, { color = alpha(Skin.NIGHT, 250), rounding = 10, border = alpha(STATE[n.state][2], 200), border_width = 1.2 })
    p:text(tx + 12, ty + 8, fit(p, name, bw - 24, { size = 15, font = "semibold" }), { size = 15, font = "semibold", color = Skin.WHITE })
    for i, l in ipairs(lines) do p:text(tx + 12, ty + 11 + i * 19, fit(p, l[1], bw - 24, { size = 13 }), { size = 13, color = l[2] }) end
end

local function chart(p, x, y, w, h, now, still)
    local R = Guide.result
    plate(p, x, y, w, h, Skin.SECOND, 110)
    if not R or not R.seeds then
        local text, tone = summary(R)
        p:icon(x + w / 2 - 24, y + h / 2 - 50, R and "circle-x" or "refresh-cw", { size = 48, color = alpha(tone, 150) })
        p:text(x + w / 2, y + h / 2 + 14, R and "Nothing to compare" or "Comparing your tree", { size = 18, font = "semibold", align = "center", color = Skin.TEXT })
        p:text(x + w / 2, y + h / 2 + 42, R and "Load a build for your own class." or "This takes a moment.", { size = 13, align = "center", color = Skin.MUTED })
        return
    end
    lay(R, x, y, w, h)
    if map.asc then p:rect(map.asc[1], map.asc[2], map.asc[3], map.asc[4], { color = alpha(Skin.PLATE, 60), rounding = 14, border = alpha(Skin.EDGE, 60), border_width = 1 }) end
    local tones = { alpha(Skin.GOOD, 90), alpha(Skin.MAIN, 210), alpha(Skin.BAD, 200) }
    for _, l in ipairs(map.lines) do
        local pts = l.pts
        if #pts == 2 then p:line(pts[1][1], pts[1][2], pts[2][1], pts[2][2], { thickness = l.kind == 1 and 1.5 or 2.5, color = tones[l.kind] })
        else p:polyline(pts, { thickness = l.kind == 1 and 1.5 or 2.5, color = tones[l.kind] }) end
    end
    local beat = still and 0.5 or 0.5 + 0.5 * math.sin(now / 420)
    local lit = {}
    for _, id in ipairs(Guide.focus and Guide.focus.ids or { R.steps[1] }) do lit[id] = true end
    local mx, my = p:mouse()
    local best, near = nil, PICK * PICK
    for _, n in ipairs(map.nodes) do
        if lit[n.id] then p:circle(n.x, n.y, n.r + 5 + 4 * beat, { color = alpha(Skin.WHITE, 30), border = alpha(Skin.WHITE, 140 + 100 * beat), border_width = 1.5 }) end
        local tone = STATE[n.state][2]
        if n.state == "right" then p:circle(n.x, n.y, n.r, { color = alpha(tone, 170) })
        elseif n.state == "later" then p:circle(n.x, n.y, n.r, { color = alpha(Skin.NIGHT, 255), border = tone, border_width = 1.5 })
        else p:circle(n.x, n.y, n.r, { color = tone }) end
        if mx then
            local far = (mx - n.x) ^ 2 + (my - n.y) ^ 2
            if far < near then best, near = n, far end
        end
    end
    local lx = x + w - 20
    local legend = { { "wrong", Skin.BAD }, { "missing", Skin.MAIN }, { "right", Skin.GOOD } }
    if R.kept_count > 0 then legend[4] = { "set III", Skin.SECOND } end
    for _, l in ipairs(legend) do
        p:text(lx, y + h - 30, l[1], { size = 12, align = "right", color = Skin.MUTED })
        lx -= p:measure(l[1], { size = 12 }) + 10
        p:circle(lx, y + h - 22, 4.5, { color = l[2] })
        lx -= 22
    end
    p:text(x + 18, y + h - 30, R.kept_count > 0 and "This build says nothing about weapon set III, so your " .. plural(R.kept_count, "point") .. " there stay." or "Point at a passive to see what it does", { size = 12, color = Skin.MUTED })
    local in_area = p:hit(x, y, w, h)
    if best and in_area then tip(p, best, x, y, w, h) end
end

local function rows_for(R)
    local rows = {}
    if tab == 1 then
        for _, g in ipairs(R.groups) do
            local tag, wish = R.goal[g.id], nil
            rows[#rows + 1] = {
                group = g, id = g.id, tone = Skin.MAIN, right = plural(#g.ids, "point"), name = g.small and #g.ids > 1 and "Small passives" or nil,
                note = (#g.ids == 1 and "Step " .. g.first or "Steps " .. g.first .. " to " .. R.place[g.ids[#g.ids]]) .. (tag and tag > 0 and ", set " .. Guide.roman(tag) or ""), dim = g.first > R.bright, wish = wish,
            }
        end
    elseif tab == 2 then
        for _, g in ipairs(R.back) do
            rows[#rows + 1] = {
                group = g, id = g.id, tone = Skin.BAD, right = plural(#g.ids, "point"), dim = g.open == 0, note = g.open == #g.ids and "Take back now" or g.open == 0 and "After the new way" or g.open .. " now, rest later",
            }
        end
    else
        for _, f in ipairs(R.fixes) do
            local text = f.kind == "set" and (f.tag == 0 and "Should count for all sets" or "Belongs to weapon set " .. Guide.roman(f.tag)) or f.kind == "attribute" and "Change to " .. f.want:sub(1, 1):upper() .. f.want:sub(2) or "Choose this in your ascendancy"
            rows[#rows + 1] = { group = { id = f.id, ids = { f.id } }, id = f.id, tone = Skin.WARNING, right = f.kind == "attribute" and WISH[f.want][1] or f.kind == "set" and (f.tag == 0 and "ALL" or "SET " .. Guide.roman(f.tag)) or "FREE", note = f.kind == "choice" and "costs no point" or "", stat = text }
        end
        for _, id in ipairs(R.loose) do rows[#rows + 1] = { group = { id = id, ids = { id } }, id = id, tone = Skin.CYAN, right = "ITEM", note = "", stat = "Not connected. An item or a jewel gives it." } end
    end
    return rows
end

local EMPTY = { { "Nothing is missing", "You have every point of this build." }, { "Nothing is wrong", "You have no point too many." }, { "Nothing to change", "Attributes and weapon sets are right." } }

local function list(p, x, y, w, h)
    plate(p, x, y, w, h, Skin.SECOND, 110)
    local R = Guide.result
    if not R or not R.seeds then return end
    local tabs = { { "Take", #R.steps, Skin.MAIN }, { "Take back", #R.wrong, Skin.BAD }, { "Change", #R.fixes + #R.loose, Skin.WARNING } }
    local tx = x + 14
    for i, t in ipairs(tabs) do
        local label = t[1] .. "  " .. t[2]
        local tw = p:measure(label, { size = 14, font = "semibold" }) + 26
        local over, clicked = p:hit(tx, y + 12, tw, 34)
        local on = tab == i
        if on or over then p:rect(tx, y + 12, tw, 34, { color = alpha(t[3], on and 75 or 30), rounding = 10, border = alpha(t[3], on and 220 or 80), border_width = 1.2 }) end
        p:text(tx + tw / 2, y + 20, label, { size = 14, font = "semibold", align = "center", color = on and Skin.WHITE or Skin.MUTED })
        if clicked then tab, page = i, 1 end
        tx += tw + 6
    end
    local rows = rows_for(R)
    if #rows == 0 then
        p:icon(x + w / 2 - 22, y + h / 2 - 56, "circle-check", { size = 44, color = alpha(Skin.GOOD, 200) })
        p:text(x + w / 2, y + h / 2 + 4, EMPTY[tab][1], { size = 17, font = "semibold", align = "center", color = Skin.TEXT })
        p:text(x + w / 2, y + h / 2 + 30, EMPTY[tab][2], { size = 13, align = "center", color = Skin.MUTED })
        return
    end
    local pages = math.max(1, math.ceil(#rows / PER_PAGE))
    page = math.clamp(page, 1, pages)
    if pages > 1 then
        local px = x + w - 14
        if page < pages and button(p, px - 30, y + 14, 30, 30, "", Skin.EDGE, true, "chevron-right") then page += 1 end
        if page > 1 and button(p, px - 66, y + 14, 30, 30, "", Skin.EDGE, true, "chevron-left") then page -= 1 end
    end
    for i = 1, PER_PAGE do
        local r = rows[(page - 1) * PER_PAGE + i]
        if not r then break end
        local ry = y + LIST_TOP + (i - 1) * ROW
        local rw = w - 24
        local over, clicked = p:hit(x + 12, ry, rw, ROW - 4)
        local on = Guide.focus and Guide.focus.id == r.id
        p:rect(x + 12, ry, rw, ROW - 4, { gradient = { alpha(r.tone, on and 90 or over and 65 or r.dim and 18 or 40), alpha(Skin.DARK, 150) }, rounding = 10, border = alpha(on and Skin.WHITE or r.tone, on and 200 or over and 150 or 35), border_width = 1 })
        local n = Graph.node[r.id]
        if type(n.icon) == "string" and n.icon ~= "" then p:image(x + 20, ry + 7, n.icon, { size = 34, tint = r.dim and { 255, 255, 255, 120 } or nil }) end
        local rwide = math.max(p:measure(r.right, { size = 14, font = "bold" }), (p:measure(r.note, { size = 12 })))
        local room = rw - 66 - rwide - 20
        p:text(x + 64, ry + 6, fit(p, r.name or Graph.name(r.id, class_name()), room, { size = 15, font = "semibold" }), { size = 15, font = "semibold", color = r.dim and Skin.MUTED or Skin.TEXT })
        local stats = r.stat or not r.name and (stats_soon(r.id) or {})[1] or ""
        p:text(x + 64, ry + 27, fit(p, stats, room, { size = 12 }), { size = 12, color = Skin.MUTED })
        p:text(x + w - 22, ry + 6, r.right, { size = 14, font = "bold", align = "right", color = r.dim and Skin.MUTED or r.tone })
        p:text(x + w - 22, ry + 27, r.note, { size = 12, align = "right", color = Skin.MUTED })
        if clicked then Guide.focus = not on and r.group or nil end
    end
end

function View.draw(in_game)
    local th = Skin.theme()
    local now = core.get_update_time()
    last_frame = now
    local b = Guide.build
    if b and #b.specs > 1 then
        local names = {}
        for i, s in ipairs(b.specs) do names[i] = s.title end
        local changed, i = kit.dropdown("Tree", names, b.active)
        if changed then
            Guide.pick_spec(i)
            page = 1
        end
    end
    kit.canvas(nil, HEIGHT, function(p)
        local w = p:size()
        if not Guide.build then return landing(p, w, in_game) end
        if not header(p, w, th.reduce_motion) then return end
        local mw = w - LIST_W - GAP
        chart(p, 0, TOP, mw, HEIGHT - TOP, now, th.reduce_motion)
        list(p, mw + GAP, TOP, LIST_W, HEIGHT - TOP)
    end)
end

function View.open(i)
    tab, page = i, 1
end

return View
