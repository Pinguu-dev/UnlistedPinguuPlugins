local Rules = require("bot.rules")
local Items = require("bot.items")
local Lock = require("bot.baglock")
local Store = require("bot.store")

local R = Rules.rule

local M = {
    id = "stash",
    name = "Stashing",
    icon = "package",
    scope = "town",
    order = 1,
    text = "Identifies items, then follows Stasher routing: in-game affinities first, then the configured rest tab. Keeps and locks still apply.",
    defaults = {
        enabled = true,
        identify = true,
        dump_tabs = "1, 2",
        stasher_affinity = true,
        stasher_rest = "1",
        currency_tabs = "",
        any_tab = true,
        keep_waystones = 10,
        keep_tablets = 10,
        keep_text = "Scroll of Wisdom, Portal Scroll",
        ignored = {},
        locked_ids = {},
        lock_key = 0,
        lock_icons = true,
        rules = {
            R({}, { "Aldur's Saga", "Medved's Saga", "Olroth's Saga", "Uhtred's Saga", "Vorana's Saga" }, {}, { tabs = "1, 2" }),
            R({ "Active Skill Gem", "Support Skill Gem", "UncutSkillGemStackable", "UncutReservationGemStackable", "UncutSupportGemStackable" }, {}, {}, { tabs = "Gems" }),
            R({ "DelveStackableSocketableCurrency" }, {}, {}, { tabs = "Delirium" }),
        },
    },
}

local KEEP_CLASSES = { Map = "keep_waystones", TowerAugmentation = "keep_tablets" }
-- Imported from the installed Stasher config: affinity=true, rest="1".
-- No category rules/groups were configured. Storage is per plugin, not shared.
local AFFINITY_TRIES = 3
local MAX_TRIES = 5
local REQUEST_GAP_MS = 500
local TAB_LOAD_TIMEOUT_MS = 10000
local PAGED_LAYOUTS = { map = true, breach = true, unique = true }
local WISDOM = "Scroll of Wisdom"
local WISDOM_ID = "Metadata/Items/Currency/CurrencyIdentification"
local VAAL = "Vaal Orb"
local VAAL_ID = "Metadata/Items/Currency/CurrencyCorrupt"
local IDENTIFY_NPC_BLACKLIST = { "BalbalaNPC" }

local function fresh(tabs)
    return {
        tabs = tabs, ignored = {}, tries = {}, last_req = {}, same = {}, tab_fail = {}, any_tries = {}, affinity_tries = {}, affinity_wait = {}, affinity_done = {},
        tab_wait = {}, bad_tab = {}, id_failed = {}, id_tries = {}, read_done = {}, restock_fail = {},
    }
end

local st = fresh(nil)

local function list_of(text)
    local out = {}
    for part in string.gmatch(text or "", "[^,]+") do
        local s = part:gsub("^%s+", ""):gsub("%s+$", "")
        if s ~= "" then out[#out + 1] = tonumber(s) or s end
    end
    return out
end
M.list_of = list_of

local function item_key(row)
    return tostring(row.item_id or (tostring(row.x) .. "_" .. tostring(row.y)))
end

local function base_of(row)
    return Items.base_name(row) or row.name
end

local function keep_names(mc)
    local out = {}
    for _, n in ipairs(list_of(mc.keep_text)) do out[tostring(n)] = true end
    return out
end

local function quest_item(row)
    if row.class == "QuestItem" then return true end
    if tostring(row.id or ""):find("SkillGemUncutQuest", 1, true) then return true end
    return false
end

local function keep_omen(row)
    local ok, Omens = pcall(require, "bot.modules.omens")
    if not ok or type(Omens) ~= "table" or not Omens.keep then return false end
    local okK, keep = pcall(Omens.keep, row)
    return okK and keep == true
end

local function essence_cfg()
    local ok, Store = pcall(require, "bot.store")
    if not ok or type(Store) ~= "table" or not Store.module then return nil end
    local okM, mc = pcall(Store.module, "essence")
    if okM and type(mc) == "table" and mc.enabled ~= false then return mc end
    return nil
end

local function is_vaal(row)
    return row.id == VAAL_ID or base_of(row) == VAAL
end

local function keep_vaal(row)
    if not is_vaal(row) then return false end
    local ec = essence_cfg()
    return ec ~= nil and ec.corrupt == true
end

local function vaal_restock_target()
    local ec = essence_cfg()
    if not ec or ec.corrupt ~= true then return 0 end
    return math.max(0, math.floor(tonumber(ec.keep) or 0))
end

local KEEP_WORDS = { Map = "waystones", TowerAugmentation = "tablets" }

local function story_keeps(row)
    local ok, Bot = pcall(require, "bot.init")
    if not ok or type(Bot) ~= "table" or not Bot.story_on or not Bot.story_on() then return false end
    return Bot.by_id.story.keeps(row)
end

local function split(mc)
    local keep = keep_names(mc)
    local counts, out, stays = {}, {}, {}
    for _, row in ipairs(Items.main()) do
        local cls = row.class
        local limit = KEEP_CLASSES[cls] and (mc[KEEP_CLASSES[cls]] or 0) or 0
        local why = nil
        if Lock.is_locked(row) then
            why = "you locked it"
        elseif st.ignored[item_key(row)] then
            why = "it did not fit into a tab"
        elseif quest_item(row) then
            why = "it is a quest item"
        elseif keep[tostring(base_of(row))] or keep[tostring(row.name)] then
            why = "it is on your keep list"
        elseif story_keeps(row) then
            why = "you need it for the story"
        elseif row.locked_in_place == true then
            why = "it is locked in place"
        elseif keep_omen(row) or keep_vaal(row) then
            why = "the bot needs it"
        elseif KEEP_CLASSES[cls] then
            counts[cls] = (counts[cls] or 0) + 1
            if counts[cls] <= limit then why = "you keep " .. limit .. " " .. KEEP_WORDS[cls] end
        end
        if why then stays[row.item_id or row] = why else out[#out + 1] = row end
    end
    return out, stays
end

function M.to_stash(mc)
    return (split(mc))
end

function M.stays(mc, row)
    local _, stays = split(mc)
    return stays[row.item_id or row]
end

local function stash_tabs()
    local ok, tabs = pcall(core.stash.get_tabs)
    if not ok or type(tabs) ~= "table" then return nil end
    return tabs
end

local function usable(t)
    return not t.is_folder and t.record ~= nil and t.supported ~= false and t.name ~= nil and t.name ~= ""
end

local function find_tabs(all, name)
    local out = {}
    local want = tostring(name):lower()
    for _, t in ipairs(all or {}) do
        if usable(t) and not t.remove_only and tostring(t.name):lower() == want then out[#out + 1] = t end
    end
    if #out == 0 and type(name) == "number" then
        for _, t in ipairs(all or {}) do
            if usable(t) and not t.remove_only and t.index == name then out[#out + 1] = t end
        end
    end
    return out
end
M.find_tabs = find_tabs
function M.targets_of(mc, row, all)
    local tabs = M.pick_targets(mc, row, all)
    if mc.any_tab then M.add_free_tabs(tabs, all) end
    return tabs
end
M.stash_tabs = stash_tabs

local function tab_state(t)
    local ok, s = pcall(core.stash.get_tab_state, { record = t.record })
    if ok and type(s) == "table" then return s end
    return nil
end

local function tab_ready(ctx, t, show, paged)
    if st.bad_tab[t.record] then return nil, "stash tab " .. tostring(t.name) .. " does not load" end
    local s = tab_state(t)
    if s and (s.loaded or paged) and (not show or s.shown) then
        st.tab_wait[t.record] = nil
        return true
    end
    local since = st.tab_wait[t.record]
    if not since then
        since = ctx.now
        st.tab_wait[t.record] = since
    end
    if ctx.now - since > TAB_LOAD_TIMEOUT_MS then
        st.bad_tab[t.record] = true
        st.tab_wait[t.record] = nil
        ctx.event("stash tab " .. tostring(t.name) .. " did not load in " .. (TAB_LOAD_TIMEOUT_MS / 1000) .. " s")
        return nil, "stash tab " .. tostring(t.name) .. " does not load"
    end
    if ctx.act.every("stash_tab_" .. tostring(t.record), 400, ctx.now) then
        if show then
            local okS, r, why = pcall(core.stash.show_tab, { record = t.record })
            if okS and not r then ctx.log_once("show_tab " .. tostring(t.record), "Bot: show_tab " .. tostring(t.name) .. " refused: " .. tostring(why)) end
        else
            local okL, r, why = pcall(core.stash.load_tab, { record = t.record })
            if okL and not r and why ~= "pending" and why ~= "already_loaded" then
                pcall(core.stash.show_tab, { record = t.record })
            end
        end
    end
    return false, (show and "showing" or "loading") .. " stash tab " .. tostring(t.name)
end
M.tab_ready = tab_ready

local function stack_room(row, t)
    local ok, items = pcall(core.stash.get_items, { record = t.record })
    if not ok or type(items) ~= "table" then return false end
    for _, it in ipairs(items) do
        if it.id == row.id and it.stack and it.max_stack and it.stack < it.max_stack then return true end
    end
    return false
end

local function fits(row, t)
    local ok, cell, why = pcall(core.inventory.find_space, row.w or 1, row.h or 1, { stash_tab = t.record })
    if not ok then return true end
    if cell then return true end
    if why == nil then return row.stack ~= nil and stack_room(row, t) end
    return why ~= "not_loaded" and why ~= "loading"
end

local SEARCHED_IN = { Map = "waystone_tabs", TowerAugmentation = "tablet_tabs" }
local PLAIN_TABS = { normal = true, premium = true, quad = true }

local function rule_tab_names(mc, row)
    local item = Items.normalize(row, false)
    local names = {}
    for _, rule in ipairs(mc.rules or {}) do
        if rule.tabs and Rules.matches(rule, item) then
            for _, n in ipairs(list_of(rule.tabs)) do names[#names + 1] = n end
        end
    end
    if row.class == "StackableCurrency" and (mc.currency_tabs or "") ~= "" then
        for _, n in ipairs(list_of(mc.currency_tabs)) do names[#names + 1] = n end
    end
    local searched = SEARCHED_IN[row.class]
    if searched then
        for _, n in ipairs(list_of(Store.module("device")[searched])) do names[#names + 1] = n end
    end
    for _, n in ipairs(list_of(mc.dump_tabs)) do names[#names + 1] = n end
    return names
end

function M.rule_tabs(class)
    local set = {}
    for _, rule in ipairs(Store.module("stash").rules or {}) do
        if rule.enabled ~= false and type(rule.classes) == "table" and rule.classes[class] then
            for _, n in ipairs(list_of(rule.tabs or "")) do set[tostring(n):lower()] = true end
        end
    end
    return set
end

local function currency_tabs_of(all)
    local out = {}
    for _, t in ipairs(all or {}) do
        if usable(t) and not t.remove_only and tostring(t.type):lower() == "currency" then out[#out + 1] = t end
    end
    return out
end

local function add_free_tabs(tabs, all)
    local known = {}
    for _, t in ipairs(tabs) do known[t.record] = true end
    local dm = Store.module("device")
    for _, text in ipairs({ dm.waystone_tabs or "", dm.tablet_tabs or "" }) do
        for _, n in ipairs(list_of(text)) do
            for _, t in ipairs(find_tabs(all, n)) do known[t.record] = true end
        end
    end
    for _, t in ipairs(all or {}) do
        if usable(t) and not t.remove_only and not known[t.record] and PLAIN_TABS[tostring(t.type):lower()] then tabs[#tabs + 1] = t end
    end
end

M.add_free_tabs = add_free_tabs

local function targets(mc, row, all)
    local out, seen = {}, {}
    for _, name in ipairs(rule_tab_names(mc, row)) do
        local found = find_tabs(all, name)
        if #found == 0 then
            st.missing = st.missing or {}
            if not st.missing[tostring(name)] then
                st.missing[tostring(name)] = true
                core.log_warning("Bot: stash tab not found: " .. tostring(name))
            end
            if row.class == "StackableCurrency" then found = currency_tabs_of(all) end
        end
        for _, t in ipairs(found) do
            if not seen[t.record] then
                seen[t.record] = true
                out[#out + 1] = t
            end
        end
    end
    return out
end

M.pick_targets = targets

local function count_main(match)
    local n = 0
    for _, row in ipairs(Items.main()) do
        if match(row) then n = n + (row.stack or 1) end
    end
    return n
end

local function find_main(match)
    for _, row in ipairs(Items.main()) do
        if match(row) then return row end
    end
    return nil
end

local function is_wisdom(row)
    return row.id == WISDOM_ID or base_of(row) == WISDOM
end

local function find_loaded(match, prefer)
    local ok, rows = pcall(core.stash.get_loaded_items, { light = true })
    if not ok or type(rows) ~= "table" then return nil end
    local best = nil
    for _, row in ipairs(rows) do
        if row.record ~= nil and match(row) then
            if prefer and prefer[tostring(row.tab_name or "")] then return row end
            best = best or row
        end
    end
    return best
end

local function load_from(ctx, list, filter)
    for _, t in ipairs(list or {}) do
        if (not filter or usable(t)) and not st.bad_tab[t.record] and not st.read_done[t.record] then
            local s = tab_state(t)
            if s and s.loaded then
                st.read_done[t.record] = true
            else
                local ready, why = tab_ready(ctx, t, false)
                if ready then
                    st.read_done[t.record] = true
                elseif ready == false then
                    return why
                end
            end
        end
    end
    return nil
end

local function load_next_tab(ctx, all, first)
    return load_from(ctx, first, false) or load_from(ctx, all, true)
end

local function preferred(mc)
    local set = {}
    for _, n in ipairs(list_of(mc.currency_tabs)) do set[tostring(n)] = true end
    return set
end

local function preferred_tabs(mc, all)
    local out = {}
    for _, n in ipairs(list_of(mc.currency_tabs)) do
        for _, t in ipairs(find_tabs(all, n)) do out[#out + 1] = t end
    end
    return out
end

local function withdraw_row(ctx, row, label)
    local t = { record = row.record, name = row.tab_name or tostring(row.record) }
    local ready, why = tab_ready(ctx, t, true)
    if ready == nil then return nil, why end
    if not ready then return "running", why end
    if ctx.act.every("stash_withdraw_" .. label, REQUEST_GAP_MS, ctx.now) then
        local r, w = core.stash.withdraw(row, { tab = { record = row.record } })
        if not r then
            ctx.log_once("withdraw " .. label, "Bot: withdraw of " .. tostring(row.name) .. " refused: " .. tostring(w))
            return nil, tostring(w)
        end
        return "sent", "taking " .. tostring(row.name) .. " from " .. tostring(t.name)
    end
    return "running", "taking " .. tostring(row.name) .. " from " .. tostring(t.name)
end

local function restock(ctx, mc, match, want, label)
    local have = count_main(match)
    if have >= want then
        st.restock_wait = nil
        return nil
    end
    local w = st.restock_wait
    if w and w.label == label and w.have == have and ctx.now - w.at < 1500 then
        return "running", "taking " .. label .. " from the stash"
    end
    local all = stash_tabs()
    if not all then return "running", "reading the stash tabs" end
    local row = find_loaded(match, preferred(mc))
    if row then
        local r, note = withdraw_row(ctx, row, label)
        if r == "sent" then
            st.restock_wait = { label = label, have = have, at = ctx.now }
            return "running", note
        end
        if r == nil then
            st.restock_fail[label] = (st.restock_fail[label] or 0) + 1
            if st.restock_fail[label] > 3 then return nil, note end
            return "running", note
        end
        return r, note
    end
    local why = load_next_tab(ctx, all, preferred_tabs(mc, all))
    if why then return "running", why end
    return nil, "no " .. label .. " in the stash"
end

local function identifiable(row)
    return row.identified == false and not st.id_failed[item_key(row)] and (row.rarity == "magic" or row.rarity == "rare" or row.rarity == "unique")
end

function M.unidentified()
    local out = {}
    for _, row in ipairs(Items.main()) do
        if identifiable(row) then out[#out + 1] = row end
    end
    return out
end

local function blacklisted_npc(e)
    local path = tostring(e:get_path() or "")
    for _, p in ipairs(IDENTIFY_NPC_BLACKLIST) do
        if path:find(p, 1, true) then return true end
    end
    return false
end

local function find_identify_npc(ctx)
    local scan = st.id_npc_scan
    if scan and ctx.now - scan.at < 2000 then
        if not scan.id then return nil end
        local e = core.object_manager.get_entity(scan.id)
        if e and e:is_valid() then return e end
    end
    st.id_npc_scan = { at = ctx.now }
    for _, e in ipairs(core.object_manager.get_entities({ kind = "npc", max_distance = 400 }) or {}) do
        if e:is_targetable() == true and not blacklisted_npc(e) then
            local talks, busy = ctx.act.talks(e)
            if busy then
                st.id_npc_scan = nil
                return nil
            end
            for _, t in ipairs(talks or {}) do
                if t.category == "IdentifyItems" and t.enabled ~= false then
                    st.id_npc_scan.id = e:get_id()
                    return e
                end
            end
        end
    end
    return nil
end

local function identify_with_npc(ctx, count)
    if st.id_npc_failed then return nil end
    local npc = find_identify_npc(ctx)
    if not npc then return nil end
    local name = tostring(npc:get_name() or "the NPC")
    if core.game_ui.is_open("npc_dialog") == true then
        local d = core.npc.get_dialog()
        for _, c in ipairs((d and d.choices) or {}) do
            if c.kind == "IdentifyItems" then
                if c.enabled == false then
                    st.id_npc_failed = true
                    return nil
                end
                if st.id_npc_before and count < st.id_npc_before then
                    st.id_npc_before = count
                    st.id_npc_picks = 0
                    return "running", "identifying at " .. name
                end
                if ctx.act.every("stash_id_npc_pick", 1000, ctx.now) then
                    st.id_npc_picks = (st.id_npc_picks or 0) + 1
                    if st.id_npc_picks > 3 then
                        st.id_npc_failed = true
                        ctx.event("identifying at " .. name .. " did nothing, using Scrolls of Wisdom")
                        return nil
                    end
                    st.id_npc_before = count
                    st.id_npc_used = true
                    local r, why = core.npc.pick("IdentifyItems")
                    if not r then ctx.log_once("id npc pick", "Bot: identify line refused: " .. tostring(why)) end
                end
                return "running", "identifying at " .. name
            end
        end
    end
    local res, why = ctx.act.interact(ctx, npc, "identify_npc", { retry_ms = 1500 })
    if res == "fail" then
        st.id_npc_failed = true
        ctx.log_once("id npc", "Bot: cannot reach the identify NPC: " .. tostring(why))
        return nil
    end
    if res == "sent" then
        st.id_npc_sends = (st.id_npc_sends or 0) + 1
        if st.id_npc_sends > 8 then
            st.id_npc_failed = true
            return nil
        end
    end
    return "running", "talking to " .. name .. " to identify"
end

local function next_unidentified()
    for _, row in ipairs(Items.main()) do
        if identifiable(row) then return row, item_key(row) end
    end
    return nil
end

local function still_unidentified(key)
    for _, row in ipairs(Items.main()) do
        if item_key(row) == key then return row.identified == false end
    end
    return false
end

local function apply_scroll(ctx, src_inv, scroll)
    local row, k = next_unidentified()
    if not row then return nil end
    st.id_tries[k] = (st.id_tries[k] or 0) + 1
    if st.id_tries[k] > 4 then
        st.id_failed[k] = true
        return "running", "skipping " .. tostring(row.name)
    end
    local source = scroll
    if type(src_inv) == "table" then source = scroll.item_id or scroll end
    local r, why = core.inventory.apply(src_inv, source, "main", row, { queued = true })
    if not r then
        if type(src_inv) == "table" then
            st.id_tries[k] = st.id_tries[k] - 1
            st.wis_withdraw = true
            ctx.log_once("wis apply", "Bot: Scroll of Wisdom from the stash refused (" .. tostring(why) .. "), taking scrolls out instead")
            return "running", "taking Scrolls of Wisdom"
        end
        st.id_failed[k] = true
        ctx.log_once("id apply " .. tostring(why), "Bot: identify refused: " .. tostring(why))
        return "running", "identify refused: " .. tostring(why)
    end
    st.id_pending = { ticket = r.ticket, key = k, at = ctx.now, stash = type(src_inv) == "table" }
    return "running", "identifying"
end

local function identify_with_scrolls(ctx, mc)
    local p = st.id_pending
    if p then
        if p.ticket and not p.done then
            local r, why = core.inventory.poll_message(p.ticket)
            if r == nil and why == "pending" then return "running", "identifying" end
            p.done = true
            if r == nil then
                if p.stash then
                    st.wis_withdraw = true
                    st.id_tries[p.key] = math.max(0, (st.id_tries[p.key] or 1) - 1)
                else
                    st.id_failed[p.key] = true
                end
                ctx.log_once("id poll " .. tostring(why), "Bot: identify failed: " .. tostring(why))
                st.id_pending = nil
            end
        end
        if st.id_pending and still_unidentified(p.key) and ctx.now - p.at < 1500 then
            return "running", "identifying"
        end
        st.id_pending = nil
    end
    local scroll = find_main(is_wisdom)
    if scroll then return apply_scroll(ctx, "main", scroll) end
    local open, note = ctx.act.open_stash(ctx)
    if not open then return "running", note end
    if st.wis_withdraw then
        local r, n = restock(ctx, mc, is_wisdom, 1, "Scrolls of Wisdom")
        if r then return r, n end
        return nil, n
    end
    local row = find_loaded(is_wisdom, preferred(mc))
    if row then return apply_scroll(ctx, { stash_tab = row.record }, row) end
    local all = stash_tabs()
    if not all then return "running", "reading the stash tabs" end
    local why = load_next_tab(ctx, all, preferred_tabs(mc, all))
    if why then return "running", "looking for Scrolls of Wisdom: " .. why end
    return nil, "no Scroll of Wisdom in the stash"
end

function M.ensure_identified(ctx)
    local mc = ctx.mcfg(M.id)
    local list = M.unidentified()
    if #list == 0 then
        -- An identified item can update before the queued receipt is read.
        -- Collect that receipt before dropping the ticket.
        if st.id_pending and st.id_pending.ticket and not st.id_pending.done then
            local _,why=core.inventory.poll_message(st.id_pending.ticket)
            if why=="pending" then return "running","finishing identify receipt" end
        end
        st.id_pending = nil
        st.wis_withdraw = nil
        if st.id_npc_used then
            st.id_npc_used = nil
            core.game_ui.close_panels()
        end
        return nil
    end
    local r, note = identify_with_npc(ctx, #list)
    if r then return r, note end
    r, note = identify_with_scrolls(ctx, mc)
    if r then
        if note == "identifying" then note = "identifying " .. #list .. " item" .. (#list == 1 and "" or "s") end
        return r, note
    end
    ctx.log_once("no wisdom", "Bot: " .. tostring(note or "cannot identify") .. ", " .. #list .. " items stay unidentified")
    for _, row in ipairs(list) do st.id_failed[item_key(row)] = true end
    return nil
end

function M.identify_one(mc)
    local scroll = find_main(is_wisdom)
    if not scroll then return false end
    local row, k = next_unidentified()
    if not row then return false end
    st.id_tries[k] = (st.id_tries[k] or 0) + 1
    if st.id_tries[k] > 4 then
        st.id_failed[k] = true
        return false
    end
    local r = core.inventory.apply("main", scroll, "main", row)
    if not r then st.id_failed[k] = true end
    return true
end

local function own_place(row, t)
    local ok, r = pcall(core.stash.resolve_deposit, row, { affinity = "only" })
    if not ok or type(r) ~= "table" then return false end
    for _, target in ipairs(r.targets or {}) do
        if target.record == t.record then return true end
    end
    return false
end

local function stash_item(ctx, mc, row, all)
    local k = item_key(row)
    local last = st.last_req[k]
    if last and ctx.now - last < REQUEST_GAP_MS then return "busy", "waiting for the stash" end
    -- Let the client's own resolver choose the affinity, regardless of which
    -- stash tab is on screen. Never force a dump tab before this step.
    if mc.stasher_affinity ~= false and not st.affinity_done[k] then
        local resolved, route = core.stash.resolve_deposit(row, { affinity = "only" })
        if resolved and type(resolved.targets) == "table" and #resolved.targets > 0 then
            local n = st.affinity_tries[k] or 0
            if n < AFFINITY_TRIES then
                local r, why = core.stash.deposit(row, { affinity = "only" })
                if r then
                    st.affinity_tries[k] = n + 1
                    st.last_req[k] = ctx.now
                    return "sent", "stashing " .. tostring(row.unique_name or row.name) .. " by in-game affinity"
                end
                if why == "cursor_not_empty" then return "wait", "the cursor holds an item" end
                st.affinity_tries[k] = n + 1
                st.last_req[k] = ctx.now
                ctx.log_once("affinity refuse " .. tostring(why), "Bot: affinity deposit refused: " .. tostring(why))
                return "busy", "retrying affinity deposit"
            end
            ctx.log_once("affinity full " .. k, "Bot: affinity deposit did not complete; trying Stasher rest tab")
            st.affinity_done[k] = true
        elseif route == "no_affinity" or route == "affinity_off" then
            if route == "affinity_off" then ctx.log_once("affinity off", "Bot: in-game stash affinities are disabled") end
            st.affinity_done[k] = true
        elseif route == "cursor_not_empty" then
            return "wait", "the cursor holds an item"
        else
            -- An unreadable/closed window is not evidence of no affinity.
            -- Keep the item if the resolver cannot make a reliable decision.
            st.affinity_wait[k] = st.affinity_wait[k] or ctx.now
            if ctx.now - st.affinity_wait[k] < TAB_LOAD_TIMEOUT_MS then
                st.last_req[k] = ctx.now
                return "busy", "reading item affinity"
            end
            st.ignored[k] = true
            ctx.event("could not resolve stash affinity for " .. tostring(row.name) .. ": " .. tostring(route) .. "; leaving in inventory")
            return "skip"
        end
    end
    local rest = mc.stasher_rest == nil and "1" or tostring(mc.stasher_rest)
    local tabs = rest ~= "" and find_tabs(all, rest) or {}
    st.tab_fail[k] = st.tab_fail[k] or {}
    local fails = st.tab_fail[k]
    for _, t in ipairs(tabs) do
        if not st.bad_tab[t.record] and not fails[t.record] then
            local same = st.same[k]
            if same and same.record == t.record and same.n >= 2 then
                fails[t.record] = true
            else
                local s = tab_state(t)
                local special = s ~= nil and s.layout ~= nil and s.layout ~= "grid"
                local paged = special and PAGED_LAYOUTS[s.layout] == true
                local opts = nil
                if special and own_place(row, t) then
                    opts = { affinity = "only" }
                elseif paged then
                    local ready, why = tab_ready(ctx, t, true, true)
                    if ready == false then return "wait", why end
                    if ready then opts = { affinity = false } end
                end
                if opts then
                    local r, w = core.stash.deposit(row, opts)
                    if r then
                        st.last_req[k] = ctx.now
                        st.tries[k] = (st.tries[k] or 0) + 1
                        if same and same.record == t.record then same.n = same.n + 1 else st.same[k] = { record = t.record, n = 1 } end
                        if st.tries[k] >= MAX_TRIES then st.ignored[k] = true end
                        return "sent", "stashing " .. tostring(row.unique_name or row.name) .. " in " .. tostring(t.name)
                    end
                    if w == "cursor_not_empty" then return "wait", "the cursor holds an item" end
                    ctx.log_once("deposit own " .. tostring(t.name) .. " " .. tostring(w), "Bot: deposit into " .. tostring(t.name) .. " refused: " .. tostring(w))
                    fails[t.record] = true
                elseif paged then
                    fails[t.record] = true
                elseif not s or not s.loaded then
                    local ready, why = tab_ready(ctx, t, true)
                    if ready ~= nil then return "wait", why end
                elseif fits(row, t) then
                    local ready, why = tab_ready(ctx, t, true)
                    if ready == false then return "wait", why end
                    if ready then
                        local r, w = core.stash.deposit(row, { tab = { record = t.record } })
                        if r then
                            st.last_req[k] = ctx.now
                            st.tries[k] = (st.tries[k] or 0) + 1
                            if same and same.record == t.record then same.n = same.n + 1 else st.same[k] = { record = t.record, n = 1 } end
                            if st.tries[k] >= MAX_TRIES then st.ignored[k] = true end
                            return "sent", "stashing " .. tostring(row.unique_name or row.name) .. " in " .. tostring(t.name)
                        end
                        if w == "cursor_not_empty" then return "wait", "the cursor holds an item" end
                        ctx.log_once("deposit " .. tostring(w), "Bot: deposit into " .. tostring(t.name) .. " refused: " .. tostring(w))
                        fails[t.record] = true
                    end
                end
            end
        end
    end
    st.ignored[k] = true
    local names = {}
    for _, t in ipairs(tabs) do names[#names + 1] = tostring(t.name) end
    if #tabs == 0 then
        ctx.event("no stash tab for " .. tostring(row.name) .. ", it stays in the inventory")
    else
        ctx.event("could not stash " .. tostring(row.name) .. ", tried tabs: " .. table.concat(names, ", "))
    end
    return "skip"
end

function M.need(ctx)
    local mc = ctx.mcfg(M.id)
    if #M.to_stash(mc) > 0 then return true end
    local want = vaal_restock_target()
    return want > 0 and not st.vaal_done and count_main(is_vaal) < want
end

function M.tab_names()
    return st.tabs
end

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    if mc.identify ~= false then
        local idr, idn = M.ensure_identified(ctx)
        if idr then return idr, idn end
    end
    local open, note = ctx.act.open_stash(ctx)
    if not open then return "running", note end
    local all = stash_tabs()
    if not all then return "running", "reading the stash tabs" end
    if not st.tabs then
        st.tabs = {}
        for _, t in ipairs(all) do st.tabs[#st.tabs + 1] = t.name end
    end
    local busy = false
    for _, row in ipairs(M.to_stash(mc)) do
        local res, n = stash_item(ctx, mc, row, all)
        if res == "sent" or res == "wait" then return "running", n end
        if res == "busy" then busy = true end
    end
    if busy then return "running", "waiting for the stash" end
    local want = vaal_restock_target()
    if want > 0 and not st.vaal_done then
        local r, n = restock(ctx, mc, is_vaal, want, "Vaal Orbs")
        if r then return r, n end
        st.vaal_done = true
        if n then ctx.log_once("vaal restock", "Bot: Vaal Orb restock: " .. tostring(n)) end
    end
    ctx.act.close_panels(ctx.now)
    return "done"
end

function M.on_area()
    local pending=st.id_pending
    st = fresh(st.tabs)
    st.id_pending=pending
end

return M
