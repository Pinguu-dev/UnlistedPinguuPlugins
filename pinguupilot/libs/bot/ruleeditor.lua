local Store = require("bot.store")
local Rules = require("bot.rules")
local Items = require("bot.items")
local Catalog = require("bot.itemcatalog")
local Picker = require("bot.itempicker")
local Pictures = require("bot.pictures")
local Nav = require("nav")
local D = require("draw")
local W = require("bot.widgets")
local RowList = require("rowlist")

local E = {}

local kit = require("kit")

local HEAD_H = 60

local OP_WORDS = { [">="] = "is at least", ["<="] = "is at most", ["=="] = "is", ["!="] = "is not" }
local OP_TEXT = { ["=="] = "contains", ["!="] = "does not contain" }
local RARITIES = { "Normal", "Magic", "Rare", "Unique" }

local state = nil

E.class_name = Catalog.label

local function empty(rule)
    return not rule.all and next(rule.bases or {}) == nil and next(rule.classes or {}) == nil and #(rule.conds or {}) == 0
end

function E.close()
    if not state then return end
    local at = empty(state.rule) and table.find(state.list, state.rule)
    if at then
        table.remove(state.list, at)
        Store.touch()
    end
    state = nil
end

function E.edit(list, rule, opts)
    E.close()
    rule.bases, rule.classes, rule.conds = rule.bases or {}, rule.classes or {}, rule.conds or {}
    state = { list = list, rule = rule, opts = opts or {}, page = Nav.page, pick = Picker.start(rule) }
end

function E.active(page)
    if state and (state.page ~= page or not table.find(state.list, state.rule)) then E.close() end
    return state ~= nil
end

local function op_label(field, op)
    if field and field.kind == "text" then return OP_TEXT[op] or "contains" end
    return OP_WORDS[op] or op
end

local function ops_for(field)
    if field.kind == "bool" or field.kind == "text" then return { "==", "!=" } end
    return { ">=", "<=", "==", "!=" }
end

local function cond_text(c)
    local f = Rules.field(c.field)
    if not f then return "" end
    local v = c.value
    if f.kind == "bool" then
        return f.label .. " " .. ((c.op == "!=") == (v == true) and "no" or "yes")
    end
    if f.kind == "rarity" then v = tostring(v):gsub("^%l", string.upper) end
    local label = f.label
    if f.kind == "text" then
        v = '"' .. tostring(v) .. '"'
        label = label:gsub(" contains$", "")
    end
    return label .. " " .. op_label(f, c.op) .. " " .. tostring(v)
end

local function sorted_keys(t)
    local out = {}
    for k in pairs(t or {}) do out[#out + 1] = k end
    table.sort(out)
    return out
end

function E.title(rule)
    if rule.all then return "Every item" end
    if empty(rule) then return "New rule" end
    local parts = {}
    for _, b in ipairs(sorted_keys(rule.bases)) do parts[#parts + 1] = b end
    for _, c in ipairs(sorted_keys(rule.classes)) do parts[#parts + 1] = E.class_name(c) end
    if #parts == 0 then return "Every item" end
    if #parts > 3 then return table.concat(parts, ", ", 1, 3) .. " +" .. (#parts - 3) end
    return table.concat(parts, ", ")
end

local function rule_sub(rule)
    local parts = {}
    for _, c in ipairs(rule.conds or {}) do parts[#parts + 1] = cond_text(c) end
    return #parts > 0 and "Only when " .. table.concat(parts, "  and  ") or "Always"
end

local function rule_picture(rule)
    if rule.all then return nil end
    for _, b in ipairs(sorted_keys(rule.bases)) do
        local path = Items.base_art(b)
        if path then return path end
    end
    for _, c in ipairs(sorted_keys(rule.classes)) do
        local picture = Catalog.picture(c)
        if picture then return picture end
    end
    return nil
end

local function cond_rows(rule)
    local fields, labels = Rules.FIELDS, {}
    for i, f in ipairs(fields) do labels[i] = f.label end
    local remove = nil
    local room = kit.width()
    local op_w = math.floor(room * 0.42)
    local value_w = room - op_w - 12
    if #rule.conds == 0 then kit.text("Always. Add a condition to be more exact, e.g. only Rare items.", { muted = true }) end
    for ci, cnd in ipairs(rule.conds) do
        core.imgui.push_id("cond" .. ci)
        local f = Rules.field(cnd.field) or fields[1]
        local fi = 1
        for i, x in ipairs(fields) do
            if x.id == f.id then fi = i end
        end
        local ch, i = kit.dropdown("field", labels, fi, { width = room - 48 })
        if ch then
            f = fields[i]
            cnd.field = f.id
            cnd.op = ops_for(f)[1]
            cnd.value = f.kind == "rarity" and "rare" or (f.kind == "bool" and true or (f.kind == "text" and "" or 0))
            Store.touch()
        end
        kit.same_line()
        if kit.button("", { kind = "ghost", icon = "x" }) then remove = ci end
        local ops = ops_for(f)
        local words, oi = {}, 1
        for k, o in ipairs(ops) do
            words[k] = op_label(f, o)
            if o == cnd.op then oi = k end
        end
        local och, o = kit.dropdown("op", words, oi, { width = op_w })
        if och then
            cnd.op = ops[o]
            Store.touch()
        end
        kit.same_line()
        if f.kind == "rarity" then
            local ri = 1
            for k, r in ipairs(Rules.RARITY_NAMES) do
                if r == tostring(cnd.value):lower() then ri = k end
            end
            local rch, r = kit.dropdown("value", RARITIES, ri, { width = value_w })
            if rch then cnd.value = Rules.RARITY_NAMES[r]; Store.touch() end
        elseif f.kind == "bool" then
            local bch, b = kit.switch("value", cnd.value == true)
            if bch then cnd.value = b; Store.touch() end
        elseif f.kind == "text" then
            local tch, t = kit.input("value", tostring(cnd.value or ""), { width = value_w })
            if tch then cnd.value = t; Store.touch() end
        else
            local nch, n = kit.number("value", tonumber(cnd.value) or 0, { decimals = 2, step = 1, width = value_w, max = 1e9 })
            if nch then cnd.value = n; Store.touch() end
        end
        kit.space(6)
        core.imgui.pop_id()
    end
    if remove then
        table.remove(rule.conds, remove)
        Store.touch()
    end
    if kit.button("Add condition", { kind = "ghost", icon = "plus" }) then
        rule.conds[#rule.conds + 1] = { field = "rarity", op = ">=", value = "rare" }
        Store.touch()
    end
end

local function head(theme, rule)
    local back, switched, removed = false, false, false
    kit.canvas(nil, HEAD_H, function(p)
        local w, h = p:size()
        p:rect(0, 0, w, h, { color = D.faded(theme.accent, 20), rounding = 12, border = D.faded(theme.accent, 90), border_width = 1 })
        local over, hit = p:hit(8, 10, 128, h - 20)
        back = hit
        p:rect(8, 10, 128, h - 20, { color = D.faded(theme.muted, over and 60 or 34), rounding = 9 })
        p:icon(18, h / 2 - 8, "chevron-left", { size = 16, color = theme.text })
        p:text(40, h / 2 - 9, "Back to list", { size = 13, font = "semibold", color = theme.text })
        Pictures.draw(p, 150, h / 2 - 18, 36, rule_picture(rule), rule.all and "layers" or "filter", theme.accent)
        local on = rule.enabled ~= false
        local bin, gone = p:hit(w - 46, h / 2 - 17, 34, 34)
        removed = gone
        p:icon(w - 38, h / 2 - 9, "trash-2", { size = 18, color = bin and theme.error or theme.muted })
        local _, flip = p:hit(w - 180, h / 2 - 17, 124, 34)
        switched = flip
        p:text(w - 108, h / 2 - 9, on and "Rule is on" or "Rule is off", { size = 12, color = on and theme.text2 or theme.muted, align = "right" })
        D.switch(p, w - 98, h / 2 - 9, on, theme)
        local room = w - 200 - 190
        p:text(200, 11, D.fit(p, E.title(rule), room, { size = 16, font = "semibold" }), { size = 16, font = "semibold", color = theme.text })
        p:text(200, 35, D.fit(p, empty(rule) and "Choose items below. An empty rule is not kept." or rule_sub(rule) .. ". Changes are saved at once.", room, { size = 12 }), { size = 12, color = theme.muted })
    end)
    if switched then
        rule.enabled = rule.enabled == false
        Store.touch()
    end
    return back, removed
end

function E.draw(theme)
    local list, rule, opts = state.list, state.rule, state.opts
    core.imgui.push_id("rule_" .. tostring(rule.key))
    local back, removed = head(theme, rule)
    kit.space(4)
    kit.columns({ 2, 1 }, function(col)
        if col == 1 then
            kit.card("Which items?", function()
                local ch, i = kit.segmented("scope", { "Only what I choose", "Every item" }, rule.all and 2 or 1)
                if ch then
                    rule.all = i == 2 or nil
                    Store.touch()
                end
                if rule.all then
                    kit.text("This rule counts for every item. Add a condition on the right to narrow it down.", { muted = true })
                else
                    Picker.draw(state.pick, rule)
                end
            end)
            return
        end
        if opts.tabs then
            kit.card("Where does it go?", function()
                local ch, t = W.tab_picker("tabs", rule.tabs or "", "Same tabs as everything else")
                if ch then
                    rule.tabs = t
                    Store.touch()
                end
            end)
        end
        if opts.extra then kit.card("Price and tabs", function() opts.extra(rule) end) end
        kit.card("Only when", function() cond_rows(rule) end)
        if kit.button("Done", { kind = "primary", icon = "check" }) then back = true end
    end)
    core.imgui.pop_id()
    if removed then
        table.remove(list, table.find(list, rule))
        Store.touch()
        state = nil
    elseif back then
        E.close()
    end
end

function E.list(id, list, title, opts)
    opts = opts or {}
    local theme = core.ui.theme()
    core.imgui.push_id(id)
    if title then kit.section(title) end
    local rows = {}
    for i, rule in ipairs(list) do
        if not rule.key then
            rule.key = id .. "_" .. i .. "_" .. os.time()
            Store.touch()
        end
        rows[i] = {
            key = rule.key, title = E.title(rule), sub = rule_sub(rule), enabled = rule.enabled ~= false,
            picture = rule_picture(rule), icon = rule.all and "layers" or "filter",
            state = opts.tabs and "to " .. (rule.tabs and rule.tabs ~= "" and rule.tabs or "dump tabs") or opts.state and opts.state(rule) or nil,
            state_color = theme.text2,
        }
    end
    if #rows == 0 then kit.text("No rules yet.", { muted = true }) end
    local event = RowList.draw(id, rows, {})
    if event and event.kind == "open" then
        for _, rule in ipairs(list) do
            if rule.key == event.key then E.edit(list, rule, opts) end
        end
    elseif event then
        local _, changed = RowList.apply(event, list)
        if changed then Store.touch() end
    end
    if kit.button("Add rule", { kind = "secondary", icon = "plus" }) then
        local r = Rules.rule({}, {}, {}, opts.tabs and { tabs = "" } or nil)
        r.key = id .. "_new_" .. (#list + 1) .. "_" .. math.floor(core.get_update_time())
        list[#list + 1] = r
        Store.touch()
        E.edit(list, r, opts)
    end
    core.imgui.pop_id()
end

return E
