local kit = core.ui.kit
local M = require("model")
local E = require("engine")
local R = require("report")
local T = require("tools")

local CELL = 38
local PANEL_COLS = 12
local PANEL_ROWS = 9.3
local PER_PAGE = 14
local UPGRADES_PER_PAGE = 10
local VISIBLE_MS = 1500

local RARITY = {
    normal = { 200, 200, 200, 255 }, magic = { 136, 136, 255, 255 }, rare = { 255, 255, 119, 255 }, unique = { 200, 110, 50, 255 },
}
local EQUIP = {
    helm = { 5.01, 0, 2, 2 }, body = { 5.01, 2.24, 2, 3 }, weapon = { 1.07, 0.24, 2, 4 }, offhand = { 8.94, 0.24, 2, 4 },
    ring1 = { 3.54, 3.24, 1, 1 }, ring2 = { 7.47, 3.24, 1, 1 }, amulet = { 7.47, 2, 1, 1 }, gloves = { 2.54, 4.5, 2, 2 },
    belt = { 5.01, 5.5, 2, 1 }, boots = { 7.47, 4.5, 2, 2 },
}
local FLASKS = { [0] = { 3.04, 6.71, 1, 2 }, [1] = { 7.98, 6.71, 1, 2 }, [2] = { 4.54, 7.19, 1, 1 }, [3] = { 5.51, 7.19, 1, 1 }, [4] = { 6.48, 7.19, 1, 1 } }
local TABS = { "Overview", "Items", "Skills & passives", "Upgrades", "Ask AI" }
local FOCUS = { "Balanced", "Damage", "Defence" }
local KINDS = { "wishes", "tree", "owned", "market" }
local KIND_NAMES = { "New mods", "Passives", "My items", "Trade results" }
local QUESTIONS = {
    "What are the biggest problems of my build, and in which order should I fix them?",
    "Which item should I replace first, and which mods or uniques should I look for?",
    "Are there alternative items or uniques that make this build clearly stronger?",
    "Which passives should I refund, and which ones should I take instead?",
    "Are my skills and support gems right? What would you change?",
    "How do I get more damage without losing survivability?",
    "How do I survive better, above all against one-shots?",
}

local saved = core.storage.get("prefs")
saved = type(saved) == "table" and saved or {}
local prefs = {
    skill = type(saved.skill) == "string" and saved.skill or nil,
    focus = FOCUS[saved.focus] and saved.focus or 1,
    budget = type(saved.budget) == "string" and saved.budget or "",
    question = type(saved.question) == "string" and saved.question or "",
    picked = type(saved.picked) == "table" and saved.picked or {},
}
for i = 1, #QUESTIONS do
    if type(prefs.picked[i]) ~= "boolean" then prefs.picked[i] = i <= 3 end
end
M.set_skill(prefs.skill)

local tab = 1
local kind = 1
local pages = { 1, 1, 1, 1 }
local picked_row = nil
local slot_key = "weapon1"
local set_two = false
local seen_at = -math.huge
local message = nil
local wanted_file = false
local cache = {}
local passive_page = 1

T.register()

local function save()
    core.storage.set("prefs", { skill = prefs.skill, focus = prefs.focus, budget = prefs.budget, question = prefs.question, picked = prefs.picked })
end

local function cached(name, key, fn)
    local c = cache[name]
    if not c or c.key ~= key then
        c = { key = key, value = fn() }
        cache[name] = c
    end
    return c.value
end

local function questions()
    local out = {}
    for i, q in ipairs(QUESTIONS) do
        if prefs.picked[i] then out[#out + 1] = q end
    end
    if prefs.question ~= "" then out[#out + 1] = prefs.question end
    if #out == 0 then out[1] = QUESTIONS[1] end
    return out
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    local now = core.get_update_time()
    local asked = T.used_at and now - T.used_at < 60000
    if now - seen_at < VISIBLE_MS or asked or E.busy() or not M.ready() then M.step(now) end
    E.step(now)
    if wanted_file then
        wanted_file = false
        local text, why = R.prompt(questions(), prefs.budget, prefs.focus)
        local path = text and core.storage.export_file("build.md", text)
        message = path and ("Saved: " .. path) or ("Not saved: " .. tostring(why or "file error"))
    end
end

function on_inventory_changed()
    M.mark()
end

local function alpha(c, a)
    return { c[1], c[2], c[3], a }
end

local art_cache = {}
local art_budget = 0

local function art_of(id)
    if id == nil then return nil end
    if art_cache[id] == nil then
        if art_budget <= 0 then return nil end
        art_budget = art_budget - 1
        local v = M.call(core.data.get, "ItemVisualIdentity:" .. tostring(id))
        art_cache[id] = type(v) == "table" and v.DDSFile or false
    end
    return art_cache[id] or nil
end

local function draw_item(p, row, x, y, w, h, selected)
    local color = RARITY[tostring(row.rarity)] or RARITY.normal
    local over, clicked = p:hit(x, y, w, h)
    p:rect(x, y, w, h, { color = (over or selected) and alpha(color, 70) or { 20, 24, 60, 150 }, rounding = 2, border = alpha(color, (over or selected) and 240 or 90), border_width = 1 })
    local art = art_of(row.visual_id)
    if art and tostring(row.class):find("Flask", 1, true) and not tostring(row.class):find("Utility", 1, true) then
        for _, part in ipairs({ 1, 2, 0 }) do
            p:image(x + 2, y + 2, art, { width = w - 4, height = h - 4, uv = { part / 3, 0, (part + 1) / 3, 1 } })
        end
    elseif art then
        p:image(x + 2, y + 2, art, { width = w - 4, height = h - 4 })
    end
    return over, clicked
end

local function draw_tip(p, row)
    local mx, my = p:mouse()
    if not mx or not row then return end
    local th = core.ui.theme()
    local lines = { { M.title(row), RARITY[tostring(row.rarity)] or RARITY.normal, 14, "semibold" } }
    for _, m in ipairs(row.mods or {}) do lines[#lines + 1] = { M.mod_text(m), { 150, 170, 255, 255 }, 12, "regular" } end
    local w, h = 0, 12
    for _, l in ipairs(lines) do
        local lw, lh = p:measure(l[1], { size = l[3], font = l[4] })
        w, l.h = math.max(w, lw), lh + 3
        h = h + l.h
    end
    w = w + 20
    local pw, ph = p:size()
    local x, y = math.max(0, math.min(mx + 14, pw - w)), math.max(0, math.min(my + 16, ph - h))
    p:rect(x, y, w, h, { color = { 10, 10, 14, 245 }, rounding = 6, border = alpha(th.muted, 140), border_width = 1 })
    y = y + 6
    for _, l in ipairs(lines) do
        p:text(x + 10, y, l[1], { size = l[3], font = l[4], color = l[2] })
        y = y + l.h
    end
end

local function character()
    local th = core.ui.theme()
    art_budget = 4
    kit.canvas(PANEL_COLS * CELL, PANEL_ROWS * CELL, function(p)
        local c = CELL
        local tip = nil
        p:rect(0, 0, PANEL_COLS * c, PANEL_ROWS * c, { color = { 6, 6, 10, 200 }, rounding = 6, border = alpha(th.muted, 60), border_width = 1 })
        for _, r in pairs(EQUIP) do p:rect(r[1] * c, r[2] * c + 4, r[3] * c, r[4] * c, { color = { 8, 9, 16, 190 }, rounding = 2, border = alpha(th.muted, 60), border_width = 1 }) end
        local set = set_two and "2" or "1"
        for _, row in ipairs(M.state.items) do
            local name = tostring(row.slot_name)
            local r = EQUIP[name]
            if name == "weapon" .. set then r = EQUIP.weapon elseif name == "offhand" .. set then r = EQUIP.offhand end
            if r then
                local w, h = math.min(r[3], row.w or r[3]), math.min(r[4], row.h or r[4])
                local over, clicked = draw_item(p, row, (r[1] + (r[3] - w) / 2) * c, (r[2] + (r[4] - h) / 2) * c + 4, w * c, h * c, tab == 2 and slot_key == name)
                if over then tip = row end
                if clicked then slot_key, tab = name, 2 end
            end
        end
        for _, row in ipairs(M.state.extra) do
            local r = FLASKS[row.x or -1]
            if r and draw_item(p, row, r[1] * c, r[2] * c + 4, r[3] * c - 1, r[4] * c, false) then tip = row end
        end
        draw_tip(p, tip)
    end)
    if kit.button(set_two and "Show weapon set I" or "Show weapon set II", { kind = "ghost" }) then set_two = not set_two end
end

local function tone(v)
    if v > 0.05 then return { text = R.pct(v), tone = "good" } end
    if v < -0.05 then return { text = R.pct(v), tone = "bad" } end
    return { text = "0%", tone = "muted" }
end

local function toolbar()
    local names, at = { "Main skill: automatic" }, 1
    local sum = M.state.sum
    local seen = {}
    for _, sk in ipairs(sum and sum.skills or {}) do
        if not seen[sk.name] then
            seen[sk.name] = true
            names[#names + 1] = sk.name
        end
    end
    if prefs.skill and not seen[prefs.skill] then names[#names + 1] = prefs.skill end
    for i, n in ipairs(names) do
        if i > 1 and n == prefs.skill then at = i end
    end
    local changed, index = kit.dropdown("skill", names, at, { width = 230 })
    if changed then
        prefs.skill = index > 1 and names[index] or nil
        M.set_skill(prefs.skill)
        save()
    end
    kit.same_line()
    local fc, fi = kit.segmented("focus", FOCUS, prefs.focus)
    if fc then
        prefs.focus = fi
        save()
    end
    kit.same_line()
    if E.busy() then
        if kit.button("Stop", { kind = "secondary" }) then E.stop() end
        kit.same_line()
        local what, done, total = E.progress()
        kit.text((what or "Working") .. ": " .. (done or 0) .. " of " .. (total or 0), { muted = true })
    elseif kit.button("Analyse my build", { kind = "primary", icon = "sparkles" }) then
        E.start({ "worn", "wishes", "tree", "owned" })
    end
end

local function tile(label, key, unit, icon)
    kit.stat(label, R.num(M.value(key)), { unit = unit, icon = icon })
end

local function overview()
    local st = M.state.sum.stats
    kit.grid(8, function(i)
        if i == 1 then tile("Life", "life", nil, "heart")
        elseif i == 2 then tile("Energy shield", "es", nil, "shield")
        elseif i == 3 then tile("DPS (PoB)", "dps", nil, "swords")
        elseif i == 4 then tile("EHP (PoB)", "ehp", nil, "activity")
        elseif i == 5 then kit.stat("Fire / cold res", R.num(st.fire_res) .. " / " .. R.num(st.cold_res), { unit = "%" })
        elseif i == 6 then kit.stat("Light. / chaos", R.num(st.lightning_res) .. " / " .. R.num(st.chaos_res), { unit = "%" })
        elseif i == 7 then tile("Max phys hit", "max_hit_phys")
        else tile("Crit chance", "crit_chance", "%") end
    end, { min = 140, gap = 8 })
    kit.columns({ 1, 1 }, function(i)
        if i == 1 then
            kit.card("Equipment", character)
        else
            kit.card("Problems found", function()
                local th = core.ui.theme()
                local list = cached("problems", M.state.rev .. "/" .. E.rev, R.problems)
                if #list == 0 then kit.empty("circle-check", "No obvious problem", "Run the analysis and ask the AI for fine tuning.") end
                for n = 1, math.min(#list, 7) do
                    local q = list[n]
                    kit.text(q.title, { color = q.level == "error" and th.error or q.level == "warning" and th.warning or th.info })
                    kit.text(q.text, { muted = true })
                end
                if #list > 7 then kit.text((#list - 7) .. " more are in the text for the AI.", { muted = true }) end
            end)
        end
    end)
end

local function item_page()
    kit.columns({ 1, 1.2 }, function(i)
        if i == 1 then
            kit.card("Click an item", character)
            return
        end
        local row = M.worn(slot_key)
        kit.card(row and M.title(row) or "No item", function()
            if not row then
                kit.empty("package", "Nothing worn here")
                return
            end
            local slot = M.slot(slot_key)
            local runes = M.state.runes[slot.pob]
            kit.text(tostring(row.class_name or row.class) .. "   item level " .. tostring(row.ilvl) .. ((row.quality or 0) > 0 and "   quality " .. row.quality .. "%" or "") .. (row.corrupted and "   corrupted" or ""), { muted = true })
            if runes and runes[1] then kit.text("Runes: " .. table.concat(runes, ", "), { muted = true }) end
            local worn = E.worn[slot_key]
            local rows = cached("mods", slot_key .. "/" .. M.state.rev .. "/" .. E.rev .. "/" .. tostring(E.busy()), function()
                local out = {}
                local tiers = M.state.tiers[slot_key] or {}
                for n, m in ipairs(row.mods or {}) do
                    local g, t = worn and worn[n], tiers[n]
                    out[n] = { M.mod_text(m), m.implicit and "implicit" or tostring(m.kind), t and tostring(t[1]) or "", g and tone(g.dps) or "", g and tone(g.ehp) or "" }
                end
                return out
            end)
            kit.table("mods", { "Mod", "Type", "Tier", "DPS", "EHP" }, rows, { weights = { 5, 1.3, 0.7, 1, 1 } })
            if slot.swap then
                kit.text("Mods of the second weapon set are not rated.", { muted = true })
            elseif not worn then
                kit.text("Press Analyse my build to see what each mod is worth.", { muted = true })
            else
                kit.text("DPS and EHP: what this mod gives you. 0% can also mean that Path of Building does not support it with this skill.", { muted = true })
                if E.stale("worn") then kit.text("Your build changed since. Analyse again.", { color = core.ui.theme().warning }) end
            end
        end)
    end)
end

local function skill_page()
    kit.columns({ 1, 1.2 }, function(i)
        if i == 1 then
            kit.card("Skills", function()
                for _, g in ipairs(M.state.groups) do
                    kit.text(g.name .. "   level " .. g.level)
                    kit.text(g.supports[1] and table.concat(g.supports, ", ") or "No supports", { muted = true })
                end
            end)
        else
            kit.card("Notables, keystones and ascendancy", function()
                local nodes = M.state.nodes
                local total = math.max(1, math.ceil(#nodes / PER_PAGE))
                passive_page = math.min(passive_page, total)
                local rows = cached("nodes", passive_page .. "/" .. M.state.rev, function()
                    local out = {}
                    for n = (passive_page - 1) * PER_PAGE + 1, math.min(#nodes, passive_page * PER_PAGE) do
                        out[#out + 1] = { nodes[n].name, nodes[n].kind, table.concat(nodes[n].stats, "; ") }
                    end
                    return out
                end)
                kit.table("nodes", { "Passive", "Type", "Effect" }, rows, { weights = { 2, 1, 5 } })
                local changed, page = kit.pager("nodes_page", passive_page, total)
                if changed then passive_page = page end
            end)
        end
    end)
end

local function upgrade_rows(name, rows, first)
    local out = {}
    for i = first, math.min(#rows, first + UPGRADES_PER_PAGE - 1) do
        local g = rows[i]
        if name == "wishes" then
            out[#out + 1] = { g.text .. (g.replaces and "  (now " .. g.replaces .. ")" or ""), g.slot, g.kind, tone(g.dps), tone(g.ehp) }
        elseif name == "tree" then
            out[#out + 1] = { g.name, g.kind, g.cost .. (g.cost == 1 and " point" or " points"), tone(g.dps), tone(g.ehp) }
        else
            out[#out + 1] = { M.title(g.row), (tostring(g.slot):gsub("^Jewel %d+", "Jewel")), g.price or g.where, tone(g.dps), tone(g.ehp) }
        end
    end
    return out
end

local HEADS = {
    wishes = { "Mod (average top roll)", "Slot", "Type", "DPS", "EHP" },
    tree = { "Passive", "Type", "Cost", "DPS", "EHP" },
    owned = { "Item", "Slot", "Where", "DPS", "EHP" },
    market = { "Item", "Slot", "Price", "DPS", "EHP" },
}
local EMPTY = {
    wishes = { "No mods tested yet", "Tests which new mods would help most on your rare items." },
    tree = { "No passives tested yet", "Tests every notable and keystone up to 6 points away." },
    owned = { "No items tested yet", "Tests your inventory and stash against your worn gear. Open the stash first." },
    market = { "No trade results tested yet", "Search for an item in the trade window of the game, then test the listings against your build." },
}

local function upgrade_page()
    local changed, index = kit.segmented("kind", KIND_NAMES, kind)
    if changed then kind, picked_row = index, nil end
    local name = KINDS[kind]
    kit.same_line()
    if not E.busy() then
        if name == "owned" then
            if kit.button("Load stash and test", { icon = "search" }) then E.load_stash() end
        elseif kit.button(name == "market" and "Test trade results" or "Test again", { icon = "refresh-cw" }) then
            E.start({ name })
        end
    else
        kit.text("Working...", { muted = true })
    end
    if E.note and name == "owned" then kit.text(E.note, { muted = true }) end
    if E.market_note and name == "market" then kit.text("The trade window has no results: " .. E.market_note, { muted = true }) end
    if E.stale(name) then kit.text("Your build changed since. Test again.", { color = core.ui.theme().warning }) end
    local rows = E.sorted(name, prefs.focus)
    kit.card(KIND_NAMES[kind], function()
        if #rows == 0 then
            if E.hash[name] and not E.busy() then
                kit.empty("search", "Nothing to compare", EMPTY[name][2])
            else
                kit.empty("trending-up", EMPTY[name][1], EMPTY[name][2])
            end
            return
        end
        local total = math.max(1, math.ceil(#rows / UPGRADES_PER_PAGE))
        pages[kind] = math.min(pages[kind], total)
        local first = (pages[kind] - 1) * UPGRADES_PER_PAGE + 1
        local shown = cached("up" .. name, first .. "/" .. prefs.focus .. "/" .. E.rev .. "/" .. #rows, function() return upgrade_rows(name, rows, first) end)
        local hit = kit.table("up_" .. name, HEADS[name], shown, { weights = { 5, 1.4, 1.6, 1, 1 } })
        if hit then picked_row = rows[first + hit - 1] end
        local pc, page = kit.pager("page_" .. name, pages[kind], total)
        if pc then pages[kind] = page end
        kit.text("Best for " .. FOCUS[prefs.focus]:lower() .. " first" .. (name == "tree" and ", per point." or ".") .. " Click a row for details.", { muted = true })
    end)
    if picked_row then
        local g = picked_row
        kit.card(g.name or g.text or M.title(g.row), function()
            local text = {}
            if g.row then
                for _, m in ipairs(g.row.mods or {}) do text[#text + 1] = M.mod_text(m) end
            elseif g.name then
                local info = M.node(g.id)
                text = info and M.list(info.stats) or {}
            end
            if text[1] then kit.text(table.concat(text, "; ")) end
            local function n(v) return string.format("%+.0f", v or 0) end
            kit.text("Life " .. n(g.life) .. "   Energy shield " .. n(g.es) .. "   Resistances: fire " .. n(g.fire) .. ", cold " .. n(g.cold) .. ", lightning " .. n(g.lightning) .. ", chaos " .. n(g.chaos) .. (g.ok == false and "   Requirements not met" or ""), { muted = true })
        end)
    end
end

local function ask_page()
    kit.columns({ 1.4, 1 }, function(i)
        if i == 1 then
            kit.card("What do you want to know?", function()
                for n, q in ipairs(QUESTIONS) do
                    if kit.item("q" .. n, q, { icon = prefs.picked[n] and "circle-check" or "plus", selected = prefs.picked[n] }) then
                        prefs.picked[n] = not prefs.picked[n]
                        save()
                    end
                end
                kit.space(4)
                local c1, text = kit.input("question", prefs.question, { hint = "Your own question" })
                if c1 then prefs.question = text end
                local c2, budget = kit.input("budget", prefs.budget, { hint = "Budget, for example 5 divine" })
                if c2 then prefs.budget = budget end
                if c1 or c2 then save() end
            end)
        else
            kit.card("Any AI chat", function()
                kit.text("Copies your questions and your whole build as text. Paste it into Claude, ChatGPT or another AI. Your character and account names are not included.", { muted = true })
                if kit.button("Copy for AI", { kind = "primary", icon = "copy" }) then
                    local text, why = R.prompt(questions(), prefs.budget, prefs.focus)
                    if text then
                        core.imgui.set_clipboard_text(text)
                        message = "Copied " .. R.num(#text) .. " characters."
                    else
                        message = tostring(why)
                    end
                end
                kit.same_line()
                if kit.button("Save as file", { icon = "package" }) then wanted_file = true end
                if message then kit.text(message, { muted = true }) end
                if not E.hash.wishes then kit.text("Run Analyse my build first, then the AI also gets the calculated upgrades.", { color = core.ui.theme().warning }) end
            end)
            kit.card("Claude Code, live", function()
                kit.text("Claude Code can read this build itself and calculate changes while you talk to it. Just ask there: What is wrong with my PoE2 build?", { muted = true })
                kit.kv("Tools offered", T.registered)
                kit.kv("Last used", T.used_at and math.floor((core.get_update_time() - T.used_at) / 1000) .. " s ago" or "never")
                if T.error then kit.text(T.error, { color = core.ui.theme().error }) end
            end)
        end
    end)
end

function on_workspace()
    seen_at = core.get_update_time()
    local s = M.state
    if not s.sum or s.sum_error then
        local why = s.sum_error or s.error or s.status_error
        kit.empty("bot", why and "The build could not be read" or "Reading your build", why or "Path of Building is calculating your character.")
        if s.sum_error and prefs.skill and kit.button("Use the automatic main skill") then
            prefs.skill = nil
            M.set_skill(nil)
            save()
        end
        return
    end
    toolbar()
    local changed, index = kit.tabs("tabs", TABS, tab)
    if changed then tab = index end
    if tab == 1 then overview() elseif tab == 2 then item_page() elseif tab == 3 then skill_page() elseif tab == 4 then upgrade_page() else ask_page() end
end
