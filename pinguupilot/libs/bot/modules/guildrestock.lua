local Items = require("bot.items")
local Store = require("bot.store")
local Stash = require("bot.modules.stash")

local M = {
    id = "guildrestock",
    name = "Guild Restocking",
    icon = "boxes",
    scope = "town",
    text = "Takes items out of guild stash tabs until you hold the amount of each rule in your inventory and stash together.",
    defaults = {
        enabled = false,
        rules = {},
    },
}

local TRANSFER_TIMEOUT_MS = 2000

local function fresh()
    return { pending = nil, failed = {}, yield = false, yielded = false }
end

local st = fresh()
local ui = { search = {}, found = {}, tabs = {}, tabs_at = -math.huge }

function M.on_area()
    st = fresh()
end

local function lower(s)
    return tostring(s or ""):lower()
end

local function row_names(row)
    return lower(Items.base_name(row) or row.name), lower(row.name)
end

local function is_item(row, name)
    local base, plain = row_names(row)
    local want = lower(name)
    return base == want or plain == want
end

local function count_in(rows, name)
    local n = 0
    for _, row in ipairs(rows or {}) do
        if is_item(row, name) then n = n + (row.stack or 1) end
    end
    return n
end

local function personal_rows()
    local ok, rows = pcall(core.stash.get_loaded_items, { light = true })
    if ok and type(rows) == "table" then return rows end
    return {}
end

local function pending_count(name)
    local p = st.pending
    if p and lower(p.name) == lower(name) then return p.count end
    return 0
end

local function have(name, main, stash)
    return count_in(main, name) + count_in(stash, name) + pending_count(name)
end

local function rule_items(rule)
    if type(rule.items) ~= "table" then rule.items = {} end
    return rule.items
end

local function tab_names(rule)
    return Stash.list_of(rule.tabs)
end

local function active_rules(mc)
    local out = {}
    for _, rule in ipairs(mc.rules or {}) do
        if rule.enabled ~= false and #rule_items(rule) > 0 and #tab_names(rule) > 0 and (tonumber(rule.amount) or 0) > 0 then
            out[#out + 1] = rule
        end
    end
    return out
end

local function item_key(row)
    return tostring(row.record) .. "_" .. tostring(row.item_id)
end

local function fits_main(row)
    local ok, cell = pcall(core.inventory.find_space, row.w or 1, row.h or 1, "main")
    return ok and cell ~= nil
end

local function guild_open()
    return core.game_ui.is_open("guild_stash") == true
end

local function guild_entity(ctx)
    local best, bd = nil, math.huge
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Stash", max_distance = 250 }) or {}) do
        local path = tostring(e:get_path() or "")
        if path:find("Guild", 1, true) and e:is_targetable() ~= false then
            local p = ctx.act.position(e)
            local d = p and ctx.move.dist(p, ctx.pos) or math.huge
            if d < bd then best, bd = e, d end
        end
    end
    return best
end

local function open_guild(ctx)
    if guild_open() then return true end
    if core.game_ui.is_open("stash") == true then
        ctx.act.close_panels(ctx.now)
        return false, "closing the stash"
    end
    local e = guild_entity(ctx)
    if e then
        local res, why = ctx.act.interact(ctx, e, "guild_stash", { retry_ms = 1500 })
        if res == "fail" then return nil, "cannot reach the guild stash: " .. tostring(why) end
        return false, "walking to the guild stash"
    end
    if ctx.act.every("guild_stash_open", 1500, ctx.now) then
        local ok, why = core.stash.open("guild")
        if not ok then
            if why == "no_stash_nearby" then return nil, "no guild stash here" end
            ctx.log_once("guild_open", "Bot: guild stash open refused: " .. tostring(why))
        end
    end
    return false, "walking to the guild stash"
end

local function guild_tabs(name)
    local ok, tabs, which = pcall(core.stash.get_tabs)
    if not ok or type(tabs) ~= "table" or which ~= "guild" then return nil end
    local out = {}
    local want = lower(name)
    for _, t in ipairs(tabs) do
        if not t.is_folder and t.record ~= nil and lower(t.name) == want then out[#out + 1] = t end
    end
    return out
end

local function tab_loaded(ctx, t)
    local ok, s = pcall(core.stash.get_tab_state, { record = t.record }, { list = "guild" })
    if ok and type(s) == "table" and s.loaded then return true end
    if ctx.act.every("guild_load_" .. tostring(t.record), 400, ctx.now) then
        local okL, r, why = pcall(core.stash.load_tab, { record = t.record }, { list = "guild" })
        if okL and not r and why ~= "pending" and why ~= "already_loaded" then
            pcall(core.stash.show_tab, { record = t.record }, { list = "guild" })
        end
    end
    return false
end

local function tab_shown(ctx, t)
    local ok, s = pcall(core.stash.get_tab_state, { record = t.record }, { list = "guild" })
    if ok and type(s) == "table" and s.loaded and s.shown then return true end
    if ctx.act.every("guild_show_" .. tostring(t.record), 400, ctx.now) then
        local okS, r, why = pcall(core.stash.show_tab, { record = t.record }, { list = "guild" })
        if okS and not r then ctx.log_once("guild_show " .. tostring(t.record), "Bot: guild show_tab " .. tostring(t.name) .. " refused: " .. tostring(why)) end
    end
    return false
end

local function guild_items(t)
    local ok, rows = pcall(core.stash.get_items, { record = t.record }, { list = "guild" })
    if ok and type(rows) == "table" then return rows end
    return nil
end

local function settle_pending(ctx)
    local p = st.pending
    if not p then return false end
    local rows = guild_items({ record = p.record })
    local gone = true
    for _, row in ipairs(rows or {}) do
        if row.item_id == p.item_id then gone = false end
    end
    if gone and count_in(Items.main(), p.name) > p.before then
        st.pending = nil
        return false
    end
    if ctx.now - p.at > TRANSFER_TIMEOUT_MS then
        core.log_warning("Bot: guild restock transfer of " .. tostring(p.name) .. " timed out")
        st.pending = nil
        return false
    end
    return true
end

local function withdraw(ctx, row, t, name, main)
    local k = item_key(row)
    local r, why = core.stash.withdraw(row, { list = "guild", tab = { record = t.record } })
    if not r then
        st.failed[k] = true
        ctx.log_once("guild_withdraw " .. tostring(why), "Bot: guild withdraw of " .. tostring(row.name) .. " refused: " .. tostring(why))
        return false
    end
    st.pending = {
        name = name, record = t.record, item_id = row.item_id, at = ctx.now,
        before = count_in(main, name), count = math.min(row.stack or 1, row.max_stack or row.stack or 1),
    }
    ctx.event("restocking " .. tostring(name) .. " from guild stash " .. tostring(t.name))
    return true
end

local function process_item(ctx, rule, name, main, stash)
    if have(name, main, stash) >= (tonumber(rule.amount) or 0) then return nil end
    local open, why = open_guild(ctx)
    if open == nil then return "fail", why end
    if not open then return "running", why end
    for _, tab_name in ipairs(tab_names(rule)) do
        local tabs = guild_tabs(tab_name)
        if not tabs then return "running", "reading the guild stash tabs" end
        if #tabs == 0 then ctx.log_once("guild_tab " .. lower(tab_name), "Bot: guild stash tab not found: " .. tostring(tab_name)) end
        for _, t in ipairs(tabs) do
            if not tab_loaded(ctx, t) then return "running", "loading guild stash: " .. tostring(t.name) end
            for _, row in ipairs(guild_items(t) or {}) do
                if is_item(row, name) and not st.failed[item_key(row)] then
                    if not fits_main(row) then
                        if st.yielded then return "fail", "inventory is full" end
                        st.yield = true
                        return "running", "making room in the inventory"
                    end
                    if not tab_shown(ctx, t) then return "running", "showing guild stash: " .. tostring(t.name) end
                    if withdraw(ctx, row, t, name, main) then
                        return "running", "restocking " .. tostring(name) .. " from " .. tostring(t.name)
                    end
                end
            end
        end
    end
    return nil
end

local function run_stash(ctx)
    if guild_open() then
        ctx.act.close_panels(ctx.now)
        return "running", "closing the guild stash"
    end
    local r, note = Stash.run(ctx)
    if r == "done" then
        st.yield = false
        st.yielded = true
        return "running", "inventory stashed"
    end
    return "running", note
end

function M.need(ctx)
    if st.active then return true end
    local mc = ctx.mcfg(M.id)
    local rules = active_rules(mc)
    if #rules == 0 then return false end
    local main, stash = Items.main(), personal_rows()
    for _, rule in ipairs(rules) do
        for _, name in ipairs(rule_items(rule)) do
            if have(name, main, stash) < (tonumber(rule.amount) or 0) then return true end
        end
    end
    return false
end

local function step(ctx)
    local mc = ctx.mcfg(M.id)
    if st.yield then return run_stash(ctx) end
    if settle_pending(ctx) then return "running", "restocking " .. tostring(st.pending.name) end
    local main, stash = Items.main(), personal_rows()
    for _, rule in ipairs(active_rules(mc)) do
        for _, name in ipairs(rule_items(rule)) do
            local r, note = process_item(ctx, rule, name, main, stash)
            if r == "fail" then
                if guild_open() then ctx.act.close_panels(ctx.now) end
                return "fail", note
            end
            if r then return r, note end
        end
    end
    if guild_open() then
        ctx.act.close_panels(ctx.now)
        return "running", "closing the guild stash"
    end
    return "done"
end

function M.run(ctx)
    local r, note = step(ctx)
    st.active = r == "running"
    return r, note
end

local function guild_tab_list()
    local now = core.get_update_time()
    if now - ui.tabs_at > 3000 then
        ui.tabs_at = now
        local ok, tabs = pcall(core.guild.stash_tabs)
        if ok and type(tabs) == "table" and #tabs > 0 then
            local names, seen = {}, {}
            for _, t in ipairs(tabs) do
                if t.name and t.name ~= "" and not seen[t.name] then
                    seen[t.name] = true
                    names[#names + 1] = t.name
                end
            end
            ui.tabs = names
        end
    end
    return ui.tabs
end

local function tabs_field(rule, kit)
    local names = guild_tab_list()
    kit.field("Guild stash tabs", function()
        if #names == 0 then
            local ch, v = kit.input("gr_tabs", rule.tabs or "", { hint = "Tab names, comma separated" })
            if ch then
                rule.tabs = v
                Store.touch()
            end
            return
        end
        local chosen = {}
        for _, n in ipairs(tab_names(rule)) do chosen[tostring(n)] = true end
        local sel = {}
        for i, n in ipairs(names) do
            if chosen[n] then sel[i] = true end
        end
        local ch, s = kit.multiselect("gr_tabs", names, sel, { search = #names > 10, placeholder = "No tab" })
        if ch then
            local out = {}
            for i, n in ipairs(names) do
                if s[i] then out[#out + 1] = n end
            end
            rule.tabs = table.concat(out, ", ")
            Store.touch()
        end
    end, { detail = "Taken from these tabs in order" })
end

local function items_field(i, rule, kit, W)
    local list = rule_items(rule)
    kit.field("Items", function()
        local q = ui.search[i] or ""
        local ch, v = kit.input("gr_search", q, { hint = "Search a base type to add" })
        if ch then
            ui.search[i] = v
            ui.found[i] = Items.find_bases(v, 8)
        end
        for j, name in ipairs(ui.found[i] or {}) do
            local present = false
            for _, n in ipairs(list) do
                if lower(n) == lower(name) then present = true end
            end
            if not present then
                if j > 1 then kit.same_line() end
                if kit.button(name .. "##gr_add_" .. j, { kind = "ghost", icon = W.icon("plus") }) then
                    list[#list + 1] = name
                    Store.touch()
                end
            end
        end
        local removed = kit.chips("gr_items", list)
        if removed then
            table.remove(list, removed)
            Store.touch()
        end
    end, { detail = "Every item is restocked on its own" })
end

function M.settings(mc, W)
    local kit = require("kit")
    mc.rules = mc.rules or {}
    kit.text("Each item of a rule is kept at the rule's amount, counted over your inventory and your loaded stash tabs. Missing items are taken from the guild stash tabs of the rule.", { muted = true })
    for i, rule in ipairs(mc.rules) do
        core.imgui.push_id("gr_rule_" .. i)
        kit.section("Rule " .. i)
        W.toggle(rule, "enabled", "Rule enabled")
        items_field(i, rule, kit, W)
        W.number(rule, "amount", "Amount", { min = 1, max = 100000 })
        tabs_field(rule, kit)
        local remove = kit.button("Remove rule", { kind = "danger", icon = W.icon("trash-2") })
        core.imgui.pop_id()
        if remove then
            table.remove(mc.rules, i)
            ui.search, ui.found = {}, {}
            Store.touch()
            break
        end
    end
    if kit.button("Add rule", { kind = "secondary", icon = W.icon("plus") }) then
        mc.rules[#mc.rules + 1] = { enabled = true, items = {}, amount = 1, tabs = "" }
        Store.touch()
    end
end

return M
