local Rules = require("bot.rules")
local Items = require("bot.items")

local R = Rules.rule

local M = {
    id = "stash",
    name = "Stashing",
    icon = "archive",
    scope = "town",
    order = 1,
    text = "Identifies items, then puts everything into the stash: by your rules into the named tabs, currency into the currency tabs, the rest into the dump tabs.",
    defaults = {
        enabled = true,
        identify = true,
        dump_tabs = "1, 2",
        currency_tabs = "",
        any_tab = true,
        keep_waystones = 10,
        keep_tablets = 10,
        keep_text = "Scroll of Wisdom, Portal Scroll",
        ignored = {},
        rules = {
            R({}, { "Aldur's Saga", "Medved's Saga", "Olroth's Saga", "Uhtred's Saga", "Vorana's Saga" }, {}, { tabs = "1, 2" }),
            R({ "Active Skill Gem", "Support Skill Gem", "UncutSkillGemStackable", "UncutReservationGemStackable", "UncutSupportGemStackable" }, {}, {}, { tabs = "Gems" }),
            R({ "DelveStackableSocketableCurrency" }, {}, {}, { tabs = "Delirium" }),
        },
    },
}

local KEEP_CLASSES = { Map = "keep_waystones", TowerAugmentation = "keep_tablets" }

local st = { tabs = nil, last = nil }

local function list_of(text)
    local out = {}
    for part in string.gmatch(text or "", "[^,]+") do
        local s = part:gsub("^%s+", ""):gsub("%s+$", "")
        if s ~= "" then out[#out + 1] = tonumber(s) or s end
    end
    return out
end
M.list_of = list_of

local function keep_names(mc)
    local out = {}
    for _, n in ipairs(list_of(mc.keep_text)) do out[tostring(n)] = true end
    return out
end

local function ignored(mc, row)
    return mc.ignored["c" .. tostring(row.x) .. "_" .. tostring(row.y)] == true
end

function M.to_stash(mc)
    local rows = Items.main()
    local keep = keep_names(mc)
    local counts = {}
    local out = {}
    for _, row in ipairs(rows) do
        local base = Items.base_name(row) or row.name
        local cls = row.class
        local limit_key = KEEP_CLASSES[cls]
        local skip = ignored(mc, row) or keep[tostring(base)] or keep[tostring(row.name)]
            or row.locked_in_place == true or row.class == "QuestItem"
        if not skip and limit_key then
            counts[cls] = (counts[cls] or 0) + 1
            if counts[cls] <= (mc[limit_key] or 0) then skip = true end
        end
        if not skip then out[#out + 1] = row end
    end
    return out
end

local function targets(mc, row)
    local item = Items.normalize(row, false)
    local rule = Rules.first(mc.rules, item)
    if rule and rule.tabs then return list_of(rule.tabs) end
    if row.class == "StackableCurrency" and mc.currency_tabs ~= "" then return list_of(mc.currency_tabs) end
    return list_of(mc.dump_tabs)
end

function M.identify_one(mc)
    if not mc.identify then return false end
    local scroll = Items.find("Scroll of Wisdom")
    if not scroll then return false end
    st.id_failed = st.id_failed or {}
    for _, row in ipairs(Items.main()) do
        local k = tostring(row.item_id or (row.x .. "_" .. row.y))
        if row.identified == false and not st.id_failed[k] and (row.rarity == "magic" or row.rarity == "rare" or row.rarity == "unique") and row.class ~= "Map" then
            st.id_tries = st.id_tries or {}
            st.id_tries[k] = (st.id_tries[k] or 0) + 1
            if st.id_tries[k] > 4 then
                st.id_failed[k] = true
            else
                local r = core.inventory.apply("main", scroll, "main", row, { queued = true })
                if not r then st.id_failed[k] = true end
                return true
            end
        end
    end
    return false
end

function M.need(ctx)
    local mc = ctx.mcfg(M.id)
    return #M.to_stash(mc) > 0
end

function M.tab_names()
    return st.tabs
end

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    if ctx.act.every("stash_identify", 300, ctx.now) and M.identify_one(mc) then return "running", "identifying" end
    local open, note = ctx.act.open_stash(ctx)
    if not open then return "running", note end
    if not st.tabs then
        local tabs = core.stash.get_tabs()
        if tabs then
            st.tabs = {}
            for _, t in ipairs(tabs) do st.tabs[#st.tabs + 1] = t.name end
        end
    end
    st.skip = st.skip or {}
    local row, key = nil, nil
    for _, r in ipairs(M.to_stash(mc)) do
        local k = tostring(r.item_id or (r.x .. "_" .. r.y))
        if not st.skip[k] then
            row, key = r, k
            break
        end
    end
    if not row then
        ctx.act.close_panels(ctx.now)
        return "done"
    end
    if not ctx.act.every("stash_deposit", 220, ctx.now) then return "running", "stashing" end
    st.tries = st.tries or {}
    st.tries[key] = (st.tries[key] or 0) + 1
    local tabs = targets(mc, row)
    local tab = tabs[((st.tries[key] - 1) % math.max(1, #tabs)) + 1]
    local r, why
    if tab ~= nil and st.tries[key] <= #tabs * 2 then
        r, why = core.stash.deposit(row, { tab = tab })
        if not r and (why == "tab_not_open" or why == "no_open_tab") then
            core.stash.select_tab(tab)
            return "running", "opening tab " .. tostring(tab)
        end
    elseif mc.any_tab and st.tries[key] <= #tabs * 2 + 3 then
        r, why = core.stash.deposit(row, { any_tab = true })
    else
        st.skip[key] = true
        ctx.event("could not stash " .. tostring(row.name) .. ": " .. tostring(why))
        return "running", "skipping " .. tostring(row.name)
    end
    return "running", "stashing " .. tostring(row.unique_name or row.name)
end

function M.on_area()
    st = { tabs = st.tabs }
end

return M
