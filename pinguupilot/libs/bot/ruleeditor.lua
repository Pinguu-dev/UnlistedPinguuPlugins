local Store = require("bot.store")
local Rules = require("bot.rules")
local Items = require("bot.items")
local W = require("bot.widgets")
local RowList = require("rowlist")

local E = {}

local kit = require("kit")

local OP_WORDS = { [">="] = "is at least", ["<="] = "is at most", ["=="] = "is", ["!="] = "is not" }
local OP_TEXT = { ["=="] = "contains", ["!="] = "does not contain" }
local RARITIES = { "Normal", "Magic", "Rare", "Unique" }
local CLASS_PICTURES = {
    StackableCurrency = "divine", Map = "waystone", TowerAugmentation = "tablet", Omen = "omen", Breachstone = "breach",
    UncutSkillGem = "gem", UncutSkillGemStackable = "gem", UncutSupportGem = "gem", UncutSupportGemStackable = "gem",
    UncutReservationGem = "gem", UncutReservationGemStackable = "gem", ["Active Skill Gem"] = "gem", ["Support Skill Gem"] = "gem",
    ["Meta Skill Gem"] = "gem", Expedition2Logbooks = "logbook", ExpeditionLogbook = "logbook", MapFragment = "ritual",
}

local editors = {}

local function editor(id)
    editors[id] = editors[id] or { open = nil, query = "", found = {} }
    return editors[id]
end

function E.open(id, key)
    editor(id).open = key
end

function E.class_name(id)
    local known = Items.class_labels()[id]
    if known then return known end
    local s = tostring(id):gsub("(%l)(%u)", "%1 %2"):gsub("(%a)(%d)", "%1 %2")
    return s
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
    if rule.all then return "All items" end
    local parts = {}
    for _, b in ipairs(sorted_keys(rule.bases)) do parts[#parts + 1] = b end
    for _, c in ipairs(sorted_keys(rule.classes)) do parts[#parts + 1] = E.class_name(c) end
    if #parts == 0 then return "All items" end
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
        if CLASS_PICTURES[c] then return CLASS_PICTURES[c] end
    end
    return nil
end

local function cond_rows(rule)
    local fields, labels = Rules.FIELDS, {}
    for i, f in ipairs(fields) do labels[i] = f.label end
    local remove = nil
    for ci, cnd in ipairs(rule.conds) do
        core.imgui.push_id("cond" .. ci)
        local f = Rules.field(cnd.field) or fields[1]
        local fi = 1
        for i, x in ipairs(fields) do
            if x.id == f.id then fi = i end
        end
        local ch, i = kit.dropdown("field", labels, fi, { width = 170 })
        if ch then
            f = fields[i]
            cnd.field = f.id
            cnd.op = ops_for(f)[1]
            cnd.value = f.kind == "rarity" and "rare" or (f.kind == "bool" and true or (f.kind == "text" and "" or 0))
            Store.touch()
        end
        kit.same_line()
        local ops = ops_for(f)
        local words, oi = {}, 1
        for k, o in ipairs(ops) do
            words[k] = op_label(f, o)
            if o == cnd.op then oi = k end
        end
        local och, o = kit.dropdown("op", words, oi, { width = 140 })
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
            local rch, r = kit.dropdown("value", RARITIES, ri, { width = 110 })
            if rch then cnd.value = Rules.RARITY_NAMES[r]; Store.touch() end
        elseif f.kind == "bool" then
            local bch, b = kit.switch("value", cnd.value == true)
            if bch then cnd.value = b; Store.touch() end
        elseif f.kind == "text" then
            local tch, t = kit.input("value", tostring(cnd.value or ""), { width = 160 })
            if tch then cnd.value = t; Store.touch() end
        else
            local nch, n = kit.number("value", tonumber(cnd.value) or 0, { decimals = 2, step = 1, width = 130, max = 1e9 })
            if nch then cnd.value = n; Store.touch() end
        end
        kit.same_line()
        if kit.button("", { kind = "ghost", icon = "x" }) then remove = ci end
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

local function item_picker(ed, rule)
    local classes = Items.pick_classes()
    local labels = { "Add a kind of item..." }
    for _, c in ipairs(classes) do labels[#labels + 1] = E.class_name(c) end
    local cch, ci = kit.dropdown("add_class", labels, 1, { width = 260, search = true })
    if cch and ci > 1 then
        rule.classes[classes[ci - 1]] = true
        Store.touch()
    end
    kit.same_line()
    local bch, q = kit.input("base_query", ed.query, { hint = "Or type a name, e.g. Divine Orb" })
    if bch then
        ed.query = q
        ed.found = Items.find_bases(q, 8)
    end
    for _, b in ipairs(ed.found) do
        if not rule.bases[b] and kit.item("found_" .. b, b, { image = Items.base_art(b), icon = W.icon("plus"), detail = "add" }) then
            rule.bases[b] = true
            ed.query, ed.found = "", {}
            Store.touch()
            break
        end
    end
    local chosen, keys = {}, {}
    for _, c in ipairs(sorted_keys(rule.classes)) do
        chosen[#chosen + 1] = E.class_name(c)
        keys[#keys + 1] = { "classes", c }
    end
    for _, b in ipairs(sorted_keys(rule.bases)) do
        chosen[#chosen + 1] = b
        keys[#keys + 1] = { "bases", b }
    end
    if #chosen == 0 then
        kit.text("Nothing chosen yet, so this rule fits every item.", { muted = true })
        return
    end
    local rm = kit.chips("chosen", chosen)
    if rm then
        rule[keys[rm][1]][keys[rm][2]] = nil
        Store.touch()
    end
end

local function rule_body(id, rule, opts)
    kit.section("Which items")
    local ach, all = kit.toggle("Every item", rule.all == true)
    if ach then rule.all = all; Store.touch() end
    if not rule.all then item_picker(editor(id), rule) end
    kit.section("Only when")
    cond_rows(rule)
    if opts.tabs then
        kit.section("Goes to")
        local tch, t = W.tab_picker("tabs", rule.tabs or "", "Dump tabs")
        if tch then rule.tabs = t; Store.touch() end
    end
    if opts.extra then opts.extra(rule) end
end

function E.list(id, list, title, opts)
    opts = opts or {}
    local ed = editor(id)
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
    local event = RowList.draw(id, rows, { open = ed.open, body = function(i) rule_body(id, list[i], opts) end })
    if event then
        local before = ed.open
        local changed
        ed.open, changed = RowList.apply(event, list, ed.open)
        if before ~= ed.open then ed.query, ed.found = "", {} end
        if changed then Store.touch() end
    end
    if kit.button("Add rule", { kind = "secondary", icon = "plus" }) then
        local r = Rules.rule({}, {}, {}, opts.tabs and { tabs = "" } or nil)
        r.key = id .. "_new_" .. (#list + 1) .. "_" .. math.floor(core.get_update_time())
        list[#list + 1] = r
        ed.open, ed.query, ed.found = r.key, "", {}
        Store.touch()
    end
    core.imgui.pop_id()
end

return E
