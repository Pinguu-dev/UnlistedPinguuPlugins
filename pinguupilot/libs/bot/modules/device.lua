local Trace = require("bot.trace")
local Items = require("bot.items")
local Store = require("bot.store")
local Stash = require("bot.modules.stash")
local Atlas = require("bot.atlas")
local Hideouts = require("bot.hideouts")
local Marks = require("bot.marks")
local W = require("bot.waystones")
local King = require("bot.king")
local Trip = require("bot.kingtrip")
local okEF, EF = pcall(require, "bot.expfarmer")
if not okEF then EF = nil end

local function own_slots(kind, filled, wish)
    local out = {}
    for i = 1, 4 do
        out[i] = { enabled = i <= filled, contains = "", type = kind, blacklist = "", wish = wish, optional = true, roll = false, regal = "off" }
    end
    return out
end

local M = {
    id = "device",
    name = "Map Device",
    icon = "map",
    scope = "town",
    order = 9,
    text = "Picks a waystone by your specs and rolls it, chooses the next Atlas node, prepares tablets for the node, puts the waystone and tablets into the map device, opens the map and walks into the portal.",
    defaults = {
        enabled = true,
        waystone_tabs = "",
        prefer_unattempted = true,
        prefer_content = "",
        avoid_corrupted = false,
        max_jumps = 0,
        strategy = "Default",
        biomes = "",
        cost_limit = 5,
        use_marks = true,
        mark_range = 3,
        skip_attempted = true,
        attempted_cost = 1.5,
        max_delirium = 200,
        jade_only_unlock = false,
        ritual_tablets = true,
        ritual_tablet_natural = false,
        ritual_tablet_roll = false,
        ritual_tablet_own = false,
        ritual_tablet_slots = own_slots("Ritual", 1, ""),
        breach_tablets = true,
        breach_tablet_count = 3,
        breach_tablet_for = "Hiveblood",
        breach_tablet_must = false,
        breach_no_water = true,
        breach_tablet_roll = false,
        breach_tablet_own = false,
        breach_tablet_slots = own_slots("Breach", 3, "towerbreachhivebloodquantity, towerbreachwombgiftquantity"),
        breach_tablet_hive = false,
        breach_hives = false,
        breach_minutes = 15,
        abyss_tablets = true,
        abyss_tablet_count = 3,
        abyss_tablet_for = "More Abysses",
        abyss_tablet_must = false,
        abyss_tablet_roll = false,
        abyss_tablet_own = false,
        abyss_tablet_slots = own_slots("Abyss", 3, "towerabyss4additionalchance, towerabyssadditionalchance, towerabyssincreasedrewards"),
        abyss_no_water = true,
        abyss_minutes = 15,
        hideout_min_ex = 0,
        hideout_unknown = true,
        hideout_towers = true,
        hideout_overlay = true,
        hideout_flip = false,
        exp_mode = "Logbook Farming",
        exp_subarea_policy = "Run If Needed",
        exp_auto_quest = true,
        exp_load_until_found = true,
        exp_logbook_tabs = "",
        exp_logbook_any = false,
        exp_sagas = "",
        exp_saga_tabs = "",
        exp_saga_any = false,
        exp_sagas_optional = false,
        exp_use_time_limit = true,
        exp_time_limit = 10,
        exp_force_extend = false,
        exp_way_own = false,
        exp_way_tablets = {
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
        },
        exp_grand_own = false,
        exp_grand_tablets = {
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
        },
        manual_exit = true,
        progression = {},
        allow_unique = false,
        allow_citadels = false,
        allow_anomalies = false,
        allow_special = false,
        global_blacklist = "", map_filter = "",
        stash_currency = true,
        preroll_stash = false,
        preroll_cap = 10,
        vendor_unmatched = false,
        vendor_blacklisted = false,
        tablet_tabs = "",
        tablet_exalt = "off",
        sacred_bloom = false,
        atlas_load_limit_s = 30,
        atlas_node_limit = 10000,
        prefer_points = false,
        specs = {
            { name = "Default Rare", tiers = "5-16", rarity = "rare", required = "", blacklist = "", preroll = true, exalt = false, exalt_max = 6, vaal = false, omen_rolling = false, omens = "", prefer = "highest" },
            { name = "Default Magic", tiers = "1-4", rarity = "magic", required = "", blacklist = "", preroll = true, exalt = false, exalt_max = 6, vaal = false, omen_rolling = false, omens = "", prefer = "highest" },
        },
        attempted_specs = { W.ANY_WAYSTONE },
        tablets = {
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
            { enabled = false, contains = "", type = "Any", blacklist = "", optional = true, roll = true, regal = "off" },
        },
    },
}

local STEP_TIMEOUT_MS = 20000
local ACTIVATION_TIMEOUT_MS = 10000
local MAX_NODE_FAILS = 4
local MAX_RUN_FAILS = 6
local MAX_SENDS = 3
local CRAFT_LIMIT = 15
local TAB_WAIT_MS = 10000
local HEAD_MS, TRIP_SEARCH_MS, ATLAS_CLOSED_MS = 180000, 30000, 3000
local TAB_EMPTY_MS, TAB_LOADING_MS = 1500, 5000
local OMEN_TOGGLE_WAIT = 1000
local BLOOM_NAME = "Sacred Bloom"
local MAX_BLOOM_TRIES = 3
local QUICK_MS = 100
local TABLET_SEND_MS, TABLET_SLOT_WAIT_MS, TABLET_LIMIT_MS = 900, 8000, 20000

local function fresh(pins)
    return { step = "waystone", at = nil, node = nil, waystone = nil, pins = pins, note = nil }
end

local st = fresh(nil)
local node_fails = {}
local blacklist = {}
local banned = {}

local function place_of(n)
    return n.x and n.y and n.x .. "," .. n.y or tostring(n.id)
end

local function ban(n)
    blacklist[n.id] = true
    if n.x and n.y then banned[n.x .. "," .. n.y] = true end
end

local function rebuild_bans(nodes)
    table.clear(blacklist)
    if not next(banned) then return end
    for _, n in ipairs(nodes) do
        if banned[tostring(n.x) .. "," .. tostring(n.y)] then blacklist[n.id] = true end
    end
end

function M.sync_node(node)
    if not node or not node.id or not node.x or core.endgame.is_open() ~= true then return end
    local n = core.endgame.get_node(node.id)
    if type(n) == "table" and n.x == node.x and n.y == node.y then return end
    for _, m in ipairs(core.endgame.get_nodes() or {}) do
        if m.x == node.x and m.y == node.y then
            core.log("Bot: the Atlas number of " .. tostring(node.name) .. " changed from " .. tostring(node.id) .. " to " .. tostring(m.id))
            node.id = m.id
            return
        end
    end
end
local run_fails = 0
local REFUSED_KEEP_S = 6 * 3600
local refused_nodes = nil

local function refused_list()
    if refused_nodes == nil then
        local ok, saved = pcall(core.storage.get, "refused_nodes")
        refused_nodes = ok and type(saved) == "table" and saved or {}
    end
    return refused_nodes
end

local function refuse_node(node)
    local list = refused_list()
    for k, at in pairs(list) do
        if os.time() - (tonumber(at) or 0) > REFUSED_KEEP_S then list[k] = nil end
    end
    if node.x and node.y then list["p" .. node.x .. "_" .. node.y] = os.time() end
    pcall(core.storage.set, "refused_nodes", list)
end

local function block_refused(nodes)
    local list = refused_list()
    if not next(list) then return end
    for _, n in ipairs(nodes) do
        local at = list["p" .. tostring(n.x) .. "_" .. tostring(n.y)]
        if at and os.time() - (tonumber(at) or 0) <= REFUSED_KEEP_S then blacklist[n.id] = true end
    end
end
local running = nil
local unfinished = {}
local MAX_UNFINISHED = 2

function M.ended(reason)
    King.map_done()
    local node = running
    running = nil
    if not node or King.active() then return end
    local place = place_of(node)
    if reason == "map done" then unfinished[place] = nil end
    if reason ~= "nothing left" then return end
    unfinished[place] = (unfinished[place] or 0) + 1
    if unfinished[place] < MAX_UNFINISHED then return end
    unfinished[place] = nil
    refuse_node(node)
    core.log("Bot: " .. tostring(node.name) .. " could not be finished " .. MAX_UNFINISHED .. " times, leaving it out for " .. REFUSED_KEEP_S / 3600 .. " hours")
end

local sends = {}
local stuck = {}
local omen_toggled = {}
local rows_cache = { at = nil, rows = nil }
local bloomed = {}
local dead_portals = {}
local bloom_tries = {}

function M.on_area(area)
    if area and not area:is_hideout() and not area:is_town() then
        run_fails = 0
        if st.node and st.node.area and area:get_id() ~= st.node.area then
            local ok, stats = pcall(area.get_stats, area)
            if ok and type(stats) == "table" and (tonumber(stats.map_corrupted_waystone_world_area_is_random_map) or 0) > 0 then
                core.log("Bot: " .. tostring(st.node.name) .. " opened as " .. tostring(area:get_name()) .. ": your Atlas tree makes corrupted waystones open a random map, it still counts as " .. tostring(st.node.name))
            end
        end
        if st.node then
            node_fails[place_of(st.node)] = nil
            running = { id = st.node.id, x = st.node.x, y = st.node.y, name = st.node.name }
        end
    end
    st = fresh(st.pins)
    sends = {}
    stuck = {}
    omen_toggled = {}
    rows_cache = { at = nil, rows = nil }
end

function M.blacklisted()
    return blacklist
end

M.tiers_of = W.tiers_of

local function global_words(mc)
    return W.words(mc.global_blacklist)
end

local function main_rows(ctx)
    if rows_cache.at == ctx.now and rows_cache.rows then return rows_cache.rows end
    local rows = core.inventory.get_items("main", { details = true }) or Items.main()
    rows_cache = { at = ctx.now, rows = rows }
    return rows
end

local function best_of(specs, rows, tab, global, requirement, best)
    for _, row in ipairs(rows or {}) do
        if tostring(row.class or "") == "Map" then
            local c = W.candidate(specs, W.facts(row), tab, global, requirement)
            if c and (best == nil or W.is_better(c, best)) then best = c end
        end
    end
    return best
end

local function pick_waystone(mc, rows)
    local best = best_of(mc.specs or {}, rows, nil, global_words(mc), nil, nil)
    if best then return best.row, best.spec, best end
    return nil
end
M.pick_waystone = pick_waystone

function M.sell_reason(row)
    local own, mc = Store.module(M.id), King.mcfg(M.id)
    local why = W.sell_reason(mc, row)
    if why and mc ~= own then return W.sell_reason(own, row) end
    return why
end

local function step(name, note)
    st.step = name
    st.at = nil
    st.note = note
end

local function timed_out(ctx, ms)
    st.at = st.at or ctx.now
    return ctx.now - st.at > (ms or STEP_TIMEOUT_MS)
end

local function stash_open()
    return core.game_ui.is_open("stash") == true
end

local function all_tab_names(filter)
    local out = {}
    for _, t in ipairs(core.stash.get_tabs() or {}) do
        if not t.is_folder and filter(t) then out[#out + 1] = t.name end
    end
    return out
end

local function tab_label(tab)
    if type(tab) == "table" then
        local ok, s = pcall(core.stash.get_tab_state, tab)
        return ok and type(s) == "table" and s.name and s.name ~= "" and (tostring(s.name) .. " (page " .. tostring(tab.record) .. ")") or ("page " .. tostring(tab.record))
    end
    return tostring(tab)
end

local function pages_of(s, all)
    local filled, unread = {}, {}
    for _, t in ipairs(all) do
        if t.parent == s.record and t.record then
            if (t.count or 0) > 0 or t.loaded then
                filled[#filled + 1] = { record = t.record }
            elseif not t.received then
                unread[#unread + 1] = { record = t.record }
            end
        end
    end
    return #filled > 0 and filled or unread
end

local function expand_tabs(tabs)
    local out, all = {}, nil
    for _, tab in ipairs(tabs) do
        local okS, s = pcall(core.stash.get_tab_state, tab)
        local pages = {}
        if okS and type(s) == "table" and not s.hidden and s.record then
            if all == nil then
                local okA, a = pcall(core.stash.get_tab_state)
                all = okA and type(a) == "table" and a or {}
            end
            pages = pages_of(s, all)
        end
        if #pages > 0 then
            if s.layout ~= "list" then out[#out + 1] = tab end
            for _, p in ipairs(pages) do out[#out + 1] = p end
        else
            out[#out + 1] = tab
        end
    end
    return out
end

local function withdraw_from(row, tab)
    local okS, state = pcall(core.stash.get_tab_state, tab)
    if okS and type(state) == "table" then
        local target = tab
        if state.hidden and state.parent and state.layout ~= "breach" then
            target = { record = state.parent }
            local okP, parent = pcall(core.stash.get_tab_state, target)
            if okP and type(parent) == "table" then state = parent end
        end
        if state.shown == false then
            pcall(core.stash.show_tab, target)
            return nil, "showing the tab"
        end
    end
    local res, why = core.stash.withdraw(row, { tab = tab })
    if res or type(tab) ~= "table" or not tostring(why):find("tab", 1, true) then return res, why end
    return core.stash.withdraw(row, { tab = tab, any_tab = true })
end

local function page_open(tab, row)
    if type(tab) ~= "table" then return true end
    local ok, r = pcall(core.stash.withdraw, row, { tab = tab, any_tab = true, dry_run = true })
    return ok and r ~= nil
end

local function with_rule_tabs(tabs, class, kind)
    local known, out = {}, {}
    for i, name in ipairs(tabs) do
        out[i] = name
        known[tostring(name):lower()] = true
    end
    local set = Stash.rule_tabs(class)
    for _, name in ipairs(all_tab_names(function(t)
        return not t.remove_only and (set[tostring(t.name):lower()] == true or kind ~= nil and tostring(t.type or ""):lower():find(kind, 1, true) ~= nil)
    end)) do
        if not known[tostring(name):lower()] then
            known[tostring(name):lower()] = true
            out[#out + 1] = name
        end
    end
    return out
end

local king_tabs = {}

function M.king_tabs()
    local names, all = {}, Stash.stash_tabs()
    if not all or #all == 0 then return king_tabs end
    for _, n in ipairs(Stash.list_of(Store.module("stash").dump_tabs)) do
        for _, t in ipairs(Stash.find_tabs(all, n)) do names[#names + 1] = t.name end
    end
    king_tabs = with_rule_tabs(names, "TowerAugmentation", "map")
    return king_tabs
end

local function tablet_tab_names(mc)
    local tabs = Stash.list_of(mc.tablet_tabs)
    if #tabs == 0 and mc.strategy == King.NAME then return M.king_tabs() end
    return #tabs > 0 and with_rule_tabs(tabs, "TowerAugmentation") or tabs
end

M.tablet_tab_names = tablet_tab_names

local function waystone_tab_names(mc)
    local tabs = Stash.list_of(mc.waystone_tabs)
    if #tabs > 0 and st.more_ways then return with_rule_tabs(tabs, "Map", "map") end
    if #tabs == 0 then
        tabs = all_tab_names(function(t) return tostring(t.type or ""):lower():find("map", 1, true) ~= nil end)
    end
    if #tabs == 0 then tabs = all_tab_names(function(t) return not t.remove_only end) end
    return tabs
end

local function currency_tab_names(ctx)
    if st.cur_tabs then return st.cur_tabs end
    local tabs = Stash.list_of(ctx.mcfg("stash").currency_tabs)
    if #tabs == 0 then
        tabs = all_tab_names(function(t) return tostring(t.type or ""):lower():find("currency", 1, true) ~= nil end)
    end
    if not stash_open() then return tabs end
    local all, closed = Stash.stash_tabs(), #tabs == 0
    if not all or #all == 0 then return tabs end
    local there = {}
    for _, name in ipairs(tabs) do
        if #Stash.find_tabs(all, name) == 0 then closed = true end
        for _, t in ipairs(all) do
            if tostring(t.name):lower() == tostring(name):lower() then
                there[#there + 1] = name
                break
            end
        end
    end
    tabs = there
    if closed then
        local known = {}
        for _, name in ipairs(tabs) do known[tostring(name):lower()] = true end
        for _, list in ipairs({ all_tab_names(function(t) return tostring(t.type):lower() == "currency" end), Stash.list_of(ctx.mcfg("stash").dump_tabs) }) do
            for _, name in ipairs(list) do
                if not known[tostring(name):lower()] then
                    known[tostring(name):lower()] = true
                    tabs[#tabs + 1] = name
                end
            end
        end
    end
    st.cur_tabs = tabs
    return tabs
end

local function loaded_rows(tabs)
    local out, unloaded = {}, {}
    for _, tab in ipairs(expand_tabs(tabs)) do
        local state = core.stash.get_tab_state(tab)
        if state and state.loaded then
            for _, row in ipairs(core.stash.get_items(tab, { details = true }) or {}) do
                out[#out + 1] = { row = row, tab = tab }
            end
        else
            unloaded[#unloaded + 1] = tab
        end
    end
    return out, unloaded
end

local function contents_pending(ctx, tab, label)
    st.tab_loaded = st.tab_loaded or {}
    local since = st.tab_loaded[label]
    if since == true then return false end
    if not since then
        since = ctx.now
        st.tab_loaded[label] = since
    end
    local rows, why = core.stash.get_items(tab)
    local filled, waited = rows ~= nil and #rows > 0, ctx.now - since
    if filled or waited >= (rows == nil and TAB_LOADING_MS or TAB_EMPTY_MS) then
        st.tab_loaded[label] = true
        if waited > 0 then core.log("Bot: stash tab " .. label .. " was empty for " .. math.floor(waited) .. " ms after it opened, " .. (filled and "now " .. #rows .. " items" or "still empty " .. tostring(why or ""))) end
        return false
    end
    return true
end

local function ensure_tab(ctx, tab, what)
    local state = core.stash.get_tab_state(tab)
    local label = tab_label(tab)
    if state and state.hidden and state.parent then
        local okP, parent = pcall(core.stash.get_tab_state, { record = state.parent })
        if okP and type(parent) == "table" and not parent.shown then
            if ctx.act.every("device_show_parent_" .. label, 900, ctx.now) then core.stash.show_tab({ record = state.parent }) end
            return "running", "opening " .. what .. " stash tab " .. tostring(parent.name)
        end
    end
    if state and state.loaded then
        if contents_pending(ctx, tab, label) then return "running", "reading " .. what .. " stash tab " .. label end
        return nil
    end
    if state and not state.shown and (not state.hidden or state.layout == "breach") then
        if ctx.act.every("device_show_" .. label, 900, ctx.now) then core.stash.show_tab(tab) end
        return "running", "opening " .. what .. " stash tab " .. label
    end
    if ctx.act.every("device_load_" .. label, 1500, ctx.now) then core.stash.load_tab(tab) end
    return "running", "loading " .. what .. " stash tab " .. label
end

local function request_pages(ctx, tabs)
    for _, tab in ipairs(tabs) do
        local state = core.stash.get_tab_state(tab)
        if state and state.hidden and state.parent and not state.loaded and state.layout ~= "breach" then
            local okP, parent = pcall(core.stash.get_tab_state, { record = state.parent })
            if okP and type(parent) == "table" and parent.shown and ctx.act.every("device_load_" .. tab_label(tab), 2500, ctx.now) then
                core.stash.load_tab(tab)
            end
        end
    end
end

local function ensure_tabs(ctx, tabs, what)
    st.tab_tries = st.tab_tries or {}
    tabs = expand_tabs(tabs)
    request_pages(ctx, tabs)
    for _, tab in ipairs(tabs) do
        local key = what .. "|" .. tab_label(tab)
        st.tab_tries[key] = st.tab_tries[key] or ctx.now
        if ctx.now - st.tab_tries[key] < TAB_WAIT_MS then
            local r, note = ensure_tab(ctx, tab, what)
            if r then return r, note end
        end
    end
    return nil
end

local function base_of(row)
    return Items.base_name(row) or row.name
end

M.currency_tab_names = currency_tab_names
M.waystone_tab_names = function(mc, more)
    st.more_ways = more
    return waystone_tab_names(mc)
end

local function find_currency(ctx, mc, name)
    for _, row in ipairs(main_rows(ctx)) do
        if base_of(row) == name then return row, "main" end
    end
    if mc.stash_currency == false then return nil end
    local rows, unloaded = loaded_rows(currency_tab_names(ctx))
    for _, r in ipairs(rows) do
        if base_of(r.row) == name and r.row.record then return r.row, { stash_tab = r.row.record }, r.tab end
    end
    return nil, nil, nil, unloaded
end

local function omens_ready(ctx, mc, names)
    local rows = main_rows(ctx)
    local wanted, keep = {}, {}
    for _, n in ipairs(names) do wanted[n] = true end
    for _, row in ipairs(rows) do
        local b = base_of(row)
        if wanted[b] and (keep[b] == nil or (row.toggled == true and keep[b].toggled ~= true)) then keep[b] = row end
    end
    for _, n in ipairs(names) do
        if keep[n] == nil then
            if mc.stash_currency == false then return false, "no omen found: " .. n end
            local found = nil
            for _, r in ipairs((loaded_rows(currency_tab_names(ctx)))) do
                if base_of(r.row) == n then found = r end
            end
            if not found then return false, "no omen found: " .. n end
            if not stash_open() then return "need_stash", "fetching " .. n end
            if not ctx.act.has_room(found.row.w, found.row.h) then return false, "no inventory space for " .. n end
            if ctx.act.every("device_omen_withdraw", 700, ctx.now) then
                local r, why = withdraw_from(found.row, found.tab)
                if not r then core.log("Bot: omen withdraw refused: " .. tostring(why)) end
            end
            return "wait", "withdrawing " .. n
        end
    end
    local waiting = false
    for _, row in ipairs(rows) do
        local b = base_of(row)
        if W.OMEN_NAMES[b] then
            local want = keep[b] ~= nil and keep[b].item_id == row.item_id
            if (row.toggled == true) ~= want then
                local id = tostring(row.item_id)
                local at = omen_toggled[id]
                if at and ctx.now - at < OMEN_TOGGLE_WAIT then
                    waiting = true
                else
                    local r = core.inventory.use("main", row)
                    if r then omen_toggled[id] = ctx.now end
                    return "wait", (want and "activating " or "deactivating ") .. b
                end
            end
        end
    end
    if waiting then return "wait", "waiting for omen toggles" end
    return true
end

local function apply_actions(ctx, mc, row, target_inv, actions, sig)
    local missing_tabs = nil
    for _, a in ipairs(actions) do
        local key = tostring(sig) .. "|" .. a.key
        if not stuck[key] then
            local cur, src, tab, unloaded = find_currency(ctx, mc, a.name or W.CUR[a.key])
            if cur then
                if src ~= "main" and not stash_open() then return "need_stash", "fetching " .. tostring(a.name) end
                local ready, why = true, nil
                if a.omens then ready, why = omens_ready(ctx, mc, a.omens) end
                if ready == "need_stash" or ready == "wait" then return ready, why end
                if ready == true then
                    if ctx.act.every("device_apply", 900, ctx.now) then
                        sends[key] = (sends[key] or 0) + 1
                        if sends[key] > MAX_SENDS then
                            stuck[key] = true
                            ctx.log_once("stuck " .. key, "Bot: " .. tostring(a.name) .. " did not change " .. tostring(row.name) .. ", giving up on it")
                        else
                            local r, w = core.inventory.apply(src, cur, target_inv, row, { queued = true })
                            ctx.act.keep(r)
                            if not r then
                                core.log("Bot: using " .. tostring(a.name) .. " refused: " .. tostring(w))
                            else
                                st.at = ctx.now
                            end
                        end
                    end
                    return "wait", "using " .. tostring(a.name) .. (tab and (" from " .. tostring(tab)) or "")
                end
            elseif unloaded and #unloaded > 0 then
                missing_tabs = unloaded
            end
        end
    end
    if missing_tabs then
        if not stash_open() then return "need_stash", "looking for currency" end
        local r, note = ensure_tabs(ctx, missing_tabs, "currency")
        if r then return "wait", note end
    end
    return nil
end

local function craftable(mc, tabs, global)
    local cands, finished = {}, 0
    for _, s in ipairs((loaded_rows(tabs))) do
        if tostring(s.row.class or "") == "Map" and s.row.record then
            local f = W.facts(s.row)
            local index, spec, ev = W.first_match(mc.specs or {}, f, global, function(sp) return sp.preroll ~= false end)
            if index then
                if ev.met then finished += 1 end
                if #ev.actions > 0 then
                    cands[#cands + 1] = { row = s.row, f = f, index = index, actions = ev.actions, pref = W.preference(spec, f) }
                end
            end
        end
    end
    table.sort(cands, function(a, b)
        if a.index ~= b.index then return a.index < b.index end
        if a.pref ~= b.pref then return a.pref > b.pref end
        return a.f.mods > b.f.mods
    end)
    return cands, finished
end

local function preroll_stash(ctx, mc)
    if mc.preroll_stash ~= true or st.preroll_done then return nil end
    local open, note = ctx.act.open_stash(ctx)
    if not open then return "running", note end
    local tabs = waystone_tab_names(mc)
    local r, n = ensure_tabs(ctx, tabs, "waystone")
    if r then return r, n end
    local cap = tonumber(mc.preroll_cap) or 10
    local cands, finished = craftable(mc, tabs, global_words(mc))
    if finished >= cap then
        st.preroll_done = true
        return nil
    end
    for _, c in ipairs(cands) do
        local res, why = apply_actions(ctx, mc, c.row, { stash_tab = c.row.record }, c.actions, c.f.sig)
        if res then return "running", "pre-rolling waystones (" .. finished .. "/" .. cap .. "): " .. tostring(why) end
    end
    st.preroll_done = true
    return nil
end

local REFUSED = {
    { "isn't one of the spec's tiers", "wrong tier" }, { "Corrupted", "corrupted" }, { "below minimum", "values too low" },
    { "Blacklisted", "mods you do not want" }, { "Missing mod", "without the mods you want" },
}

local function refused_text(mc, tabs, global)
    for _, s in ipairs(core.stash.get_tab_state() or {}) do
        for _, tab in ipairs(tabs) do
            local own = core.stash.get_tab_state(tab)
            if own and (s.record == own.record or s.parent == own.record) then
                core.log(string.format("Bot: stash tab %s record=%s parent=%s layout=%s count=%s received=%s loaded=%s shown=%s hidden=%s", tostring(s.name), tostring(s.record),
                    tostring(s.parent), tostring(s.layout), tostring(s.count), tostring(s.received), tostring(s.loaded), tostring(s.shown), tostring(s.hidden)))
            end
        end
    end
    local seen, tally, order = 0, {}, {}
    for _, s in ipairs((loaded_rows(tabs))) do
        if tostring(s.row.class or "") == "Map" then
            seen += 1
            local f = W.facts(s.row)
            local why = "not to be crafted"
            for _, spec in ipairs(mc.specs or {}) do
                if spec.enabled ~= false then
                    local ev = W.evaluate(spec, f, global)
                    if not ev.matches then
                        for _, r in ipairs(REFUSED) do
                            if ev.reason:find(r[1], 1, true) then why = r[2] break end
                        end
                    end
                    if seen <= 5 then core.log("Bot: waystone T" .. tostring(f.tier) .. " rank " .. f.rank .. ", " .. f.mods .. " mods, record " .. tostring(s.row.record) .. ": " .. tostring(ev.reason)) end
                    break
                end
            end
            if not tally[why] then
                tally[why] = 0
                order[#order + 1] = why
            end
            tally[why] += 1
        end
    end
    if seen == 0 then return "no waystones found in it" end
    for i, why in ipairs(order) do order[i] = tally[why] .. " " .. why end
    return seen .. " waystones, none fits: " .. table.concat(order, ", ")
end

local function craft_one(ctx, mc, tabs, global)
    st.crafted = st.crafted or { count = 0, keys = {} }
    local crafted = st.crafted
    local cands = craftable(mc, tabs, global)
    local names = {}
    for _, started in ipairs({ true, false }) do
        for _, c in ipairs(cands) do
            local key = c.f.sig:match("^[^|]*") .. "@" .. tostring(c.row.record)
            if (crafted.keys[key] == true) == started then
                if not started and crafted.count >= CRAFT_LIMIT then
                    return "fail", CRAFT_LIMIT .. " crafted waystones did not reach your wishes, lower the values or mods"
                end
                local res, why = apply_actions(ctx, mc, c.row, { stash_tab = c.row.record }, c.actions, c.f.sig)
                if res then
                    if not started and tostring(why):find("^using") then
                        crafted.keys[key] = true
                        crafted.count += 1
                    end
                    return "running", "crafting a waystone: " .. tostring(why)
                end
                for _, a in ipairs(c.actions) do names[tostring(a.name)] = true end
            end
        end
    end
    if #cands == 0 then return nil end
    local missing = {}
    for name in pairs(names) do missing[#missing + 1] = name end
    table.sort(missing)
    return "fail", "cannot craft a waystone, needed: " .. table.concat(missing, " or ")
end

local function prepare_waystone(ctx, mc)
    local global = global_words(mc)
    local best = best_of(mc.specs or {}, main_rows(ctx), nil, global, nil, nil)
    if not best then
        local open, note = ctx.act.open_stash(ctx)
        if not open then return "running", note end
        local tabs = waystone_tab_names(mc)
        if #tabs == 0 then return "fail", "no waystone stash tabs found" end
        local r, n = ensure_tabs(ctx, tabs, "waystone")
        if r then return r, n end
        local rows = loaded_rows(tabs)
        for _, s in ipairs(rows) do
            if tostring(s.row.class or "") == "Map" and page_open(s.tab, s.row) then
                local c = W.candidate(mc.specs or {}, W.facts(s.row), s.tab, global, nil)
                if c and (best == nil or W.is_better(c, best)) then best = c end
            end
        end
        if not best then
            local res, why = craft_one(ctx, mc, tabs, global)
            if res then return res, why end
            if not st.more_ways then
                st.more_ways = true
                if #waystone_tab_names(mc) > #tabs then
                    core.log("Bot: no fitting waystone in the chosen tabs, looking where the stash rules put them: " .. table.concat(waystone_tab_names(mc), ", "))
                    st.at = ctx.now
                    return "running", "looking for waystones in more tabs"
                end
            end
            local names = {}
            for i, t in ipairs(tabs) do names[i] = tab_label(t) end
            return "fail", "stash tab " .. table.concat(names, ", ") .. ": " .. refused_text(mc, tabs, global)
        end
        if ctx.act.every("device_withdraw", st.withdraw_refused and QUICK_MS or 700, ctx.now) then
            local res, why = withdraw_from(best.row, best.tab)
            st.withdraw_refused = not res
            if res then st.at = ctx.now else ctx.log_once("withdraw refused " .. tostring(why), "Bot: withdraw refused: " .. tostring(why)) end
        end
        return "running", "withdrawing a waystone from " .. tab_label(best.tab)
    end
    if not st.attempted_ready then
        local alist = W.attempted_list(mc)
        local use = false
        for _, sp in ipairs(alist) do
            if sp.enabled ~= false then use = true end
        end
        if use and not best_of(alist, main_rows(ctx), nil, global, nil, nil) then
            local open, note = ctx.act.open_stash(ctx)
            if not open then return "running", note end
            local tabs = waystone_tab_names(mc)
            local r, n = ensure_tabs(ctx, tabs, "waystone")
            if r then return r, n end
            local alt = nil
            for _, s in ipairs(loaded_rows(tabs)) do
                if tostring(s.row.class or "") == "Map" and page_open(s.tab, s.row) then
                    local c = W.candidate(alist, W.facts(s.row), s.tab, global, nil)
                    if c and (alt == nil or W.is_better(c, alt)) then alt = c end
                end
            end
            if alt then
                if ctx.act.every("device_withdraw_attempted", 700, ctx.now) then
                    local res, why = withdraw_from(alt.row, alt.tab)
                    if res then st.attempted_ready = true else core.log("Bot: withdraw for attempted nodes refused: " .. tostring(why)) end
                end
                return "running", "withdrawing a waystone for attempted nodes"
            end
        end
        st.attempted_ready = true
    end
    local actions = best.evaluation.actions
    if #actions > 0 then
        local res, why = apply_actions(ctx, mc, best.row, "main", actions, best.facts.sig)
        if res == "wait" then return "running", "rolling the waystone: " .. tostring(why) .. " (" .. tostring(best.evaluation.reason) .. ")" end
        if res == "need_stash" then
            local open, note = ctx.act.open_stash(ctx)
            if not open then return "running", note end
            return "running", tostring(why)
        end
    end
    return nil, best
end

local function node_score(mc, n, here, maxed)
    local s = 0
    local state = n.state or {}
    local e = tostring(state.pin_state or ""):lower()
    if e == "complete" or e == "unavailable" then return nil end
    if mc.avoid_corrupted and state.corrupted then return nil end
    if not Atlas.allowed(mc, n) then return nil end
    if state.traversable ~= true or state.in_progress then return nil end
    if state.nexus and st.waystone and st.waystone.nexus_ok == false then return nil end
    if mc.prefer_unattempted and e ~= "failed" then s = s + 50 end
    for _, w in ipairs(W.words(mc.prefer_content)) do
        for _, c in ipairs(n.content or {}) do
            if tostring(c):lower():find(w, 1, true) then s = s + 40 end
        end
    end
    if state.powerful_boss then s = s + 5 end
    if mc.prefer_points and Atlas.point_value(n, maxed) > 0 then s = s + 60 end
    if here then
        local dx, dy = n.x - here.x, n.y - here.y
        s = s - math.sqrt(dx * dx + dy * dy) / 50
    end
    return s
end

local function choose_node(mc, tier)
    Trace.log("device choose get_nodes")
    local nodes = core.endgame.get_nodes()
    Trace.log("device choose nodes " .. tostring(nodes and #nodes))
    if not nodes or #nodes == 0 or core.endgame.is_open() ~= true then return nil, nil, 0, "the Atlas is not open yet", "wait" end
    local counts = { total = #nodes, available = 0, too_high = 0 }
    local here = core.endgame.get_current_node()
    Atlas.set_limits(mc)
    local considered = Atlas.limit_nodes(nodes, here)
    local marks = mc.use_marks ~= false and Marks.resolve(considered) or nil
    local picked = {}
    for _, n in ipairs(marks and marks.run or {}) do picked[n.id] = true end
    if King.active() then
        for _, n in ipairs(considered) do
            if M.on_line(n) then picked[n.id] = true end
        end
    end
    local skip_words = W.words(mc.map_filter)
    if #skip_words > 0 then
        local kept = {}
        for _, n in ipairs(considered) do
            local name = tostring(n.area_name or n.area or ""):lower()
            local hit = false
            for _, w in ipairs(skip_words) do
                if name:find(w, 1, true) then hit = true break end
            end
            if not hit or picked[n.id] then kept[#kept + 1] = n end
        end
        considered = kept
    end
    local okS, sd = pcall(function() return require("bot.stats").data() end)
    local last = okS and type(sd) == "table" and type(sd.maps) == "table" and sd.maps[1] or nil
    if last and mc.strategy ~= "Expedition Farmer" and mc.strategy ~= Atlas.HIDEOUT_HUNTER and mc.strategy ~= King.NAME and last.reason ~= "map done" and os.time() - (tonumber(last.at) or 0) < 1800 then
        local bad = tostring(last.name):lower()
        local kept = {}
        for _, n in ipairs(considered) do
            if picked[n.id] or tostring(n.area_name or n.area or ""):lower() ~= bad then kept[#kept + 1] = n end
        end
        if #kept > 0 then considered = kept end
    end
    local index_of = {}
    for i, n in ipairs(nodes) do index_of[n.id] = i end
    rebuild_bans(nodes)
    block_refused(nodes)
    Hideouts.sync(nodes)
    if marks then
        for id in pairs(marks.skip) do blacklist[id] = true end
        local pick, why, mode = Atlas.marked(mc, considered, tier, blacklist, marks)
        if pick then return pick, index_of[pick.id], #nodes, tostring(why) end
        if mode then return nil, nil, #nodes, tostring(why), mode end
    end
    if mc.strategy and mc.strategy ~= "Default" then
        Trace.log("device choose strategy")
        local okA, pick, why, mode = pcall(Atlas.choose, mc, considered, tier, blacklist)
        Trace.log("device choose strategy done")
        if not okA then
            core.log_warning("Bot: atlas strategy error: " .. tostring(pick))
        elseif pick then
            local i = index_of[pick.id]
            if i then return nodes[i], i, #nodes, tostring(why), mode end
        elseif mode == "wait" or mode == "stop" or mode == "ocean" or mode == "attach" then
            return nil, nil, #nodes, tostring(why), mode
        elseif why then
            core.log("Bot: " .. tostring(why) .. ", using the default choice")
        end
    end
    local maxed = mc.prefer_points and Atlas.maxed_trees() or nil
    local best, bs, index = nil, -math.huge, nil
    for _, n in ipairs(considered) do
        local i = index_of[n.id]
        local e = tostring((n.state or {}).pin_state or ""):lower()
        if e == "available" or e == "failed" then counts.available += 1 end
        if (e == "available" or e == "failed") and (n.required_tier or 0) > tier then counts.too_high += 1 end
        if (e == "available" or e == "failed") and (n.required_tier or 0) <= tier and not blacklist[n.id] then
            local s = node_score(mc, n, here, maxed)
            if s and s > bs then best, bs, index = n, s, i end
        end
    end
    return best, index, #nodes, string.format("%d pins, %d open, %d need a higher tier than T%s", counts.total, counts.available, counts.too_high, tostring(tier))
end

local function apply_bloom(ctx, mc)
    if mc.sacred_bloom ~= true then return end
    if not ctx.act.every("device_bloom", 1500, ctx.now) then return end
    local item = nil
    for _, row in ipairs(main_rows(ctx)) do
        if base_of(row) == BLOOM_NAME or row.name == BLOOM_NAME then item = row end
    end
    if not item then return end
    local okN, nodes = pcall(core.endgame.get_nodes, { state = "wisps" })
    if not okN or type(nodes) ~= "table" then return end
    local target = nil
    for _, n in ipairs(nodes) do
        local s = n.state or {}
        if s.wisps == true and not s.completed and not s.in_progress and not bloomed[n.id] then
            if st.node and n.id == st.node.id then
                target = n
                break
            end
            target = target or n
        end
    end
    if not target then return end
    local r, why = core.endgame.use_item_on_node(item, target.id)
    local name = target.area_name or target.area or tostring(target.id)
    if r and r.sent ~= false then
        bloomed[target.id] = true
        ctx.event("used a Sacred Bloom on " .. name)
        return
    end
    bloom_tries[target.id] = (bloom_tries[target.id] or 0) + 1
    if bloom_tries[target.id] >= MAX_BLOOM_TRIES then bloomed[target.id] = true end
    ctx.log_once("bloom " .. tostring(target.id), "Bot: Sacred Bloom on " .. name .. " refused: " .. tostring(why or (r and r.message)))
end

local function count_try()
    if not st.node or st.node.counted then return end
    st.node.counted = true
    Marks.tried(st.node)
    if King.active() and not st.trip then King.tried(st.node) end
end

local function find_pin_container()
    local function good(path)
        local el = core.game_ui.get_element(path)
        return el and (el.child_count or 0) >= 300
    end
    if good({ 24, 1, 7 }) then return { 24, 1, 7 } end
    local queue = { {} }
    local head = 1
    while head <= #queue and head < 400 do
        local path = queue[head]
        head = head + 1
        local el = core.game_ui.get_element(#path == 0 and "" or path, { children = true })
        for _, c in ipairs((el and el.children) or {}) do
            local p2 = {}
            for i, v in ipairs(path) do p2[i] = v end
            p2[#p2 + 1] = c.index
            if (c.child_count or 0) >= 300 and c.on_screen then return p2 end
            if (c.child_count or 0) > 0 and #p2 < 4 then queue[#queue + 1] = p2 end
        end
    end
    return nil
end

local function pin_rect(index, count)
    st.pins = st.pins or find_pin_container()
    if not st.pins then return nil end
    local el = core.game_ui.get_element(st.pins, { children = true })
    if not el or not el.children then
        st.pins = nil
        return nil
    end
    local order = {}
    for _, c in ipairs(el.children) do
        local r = c.rect
        if r and r.w and (r.x ~= 0 or r.y ~= 0) then order[#order + 1] = r end
    end
    if #order ~= count then return nil end
    return order[index]
end

local logged_portals = {}

local function rejoin_refusals()
    local n = 0
    for _, m in ipairs(core.chat.get_messages(100) or {}) do
        if tostring(m.text or ""):find("cannot rejoin this area", 1, true) then n += 1 end
    end
    return n
end

local function shut_out(now)
    if not st.refusals then
        st.refusals, st.refusals_at = rejoin_refusals(), now
        return false
    end
    if now - st.refusals_at < 300 then return false end
    local n = rejoin_refusals()
    local more = n > st.refusals
    st.refusals, st.refusals_at = n, now
    return more
end

function M.hub_portal(e)
    local ok, target = pcall(e.get_target_area, e)
    if ok and target == Atlas.MONASTERY then return true end
    return tostring(e:get_name() or ""):lower():find("monastery of the keepers", 1, true) ~= nil
end

local function portals(ctx)
    local dev = core.endgame.get_map_device()
    local dev_id = dev and dev:get_id()
    local out = {}
    for _, e in ipairs(core.object_manager.get_entities({ max_distance = 120 }) or {}) do
        local kind = e:get_kind()
        local path = tostring(e:get_path() or "")
        if e:get_id() ~= dev_id and (kind == "portal" or path:find("Portal", 1, true)) and kind ~= "monster" and kind ~= "item" then
            local okO, owner = pcall(e.get_portal_owner, e)
            owner = okO and owner or nil
            local id = e:get_id()
            if id and not logged_portals[id] then
                logged_portals[id] = true
                core.log("Bot: hideout portal " .. path .. " kind=" .. tostring(kind) .. " owner=" .. tostring(owner))
            end
            if (owner == nil or owner == "" or owner == ctx.me:get_name()) and not M.hub_portal(e) then out[#out + 1] = e end
        end
    end
    return out
end

local function new_portal(ctx)
    for _, e in ipairs(portals(ctx)) do
        local name = tostring(e:get_name() or ""):lower()
        local caer = Trip.on() and Trip.portal(e)
        local wrong = caer and not st.trip or st.trip and not caer and name ~= "" and not name:find("map portal", 1, true)
        if not wrong and not (st.old_portals or {})[e:get_id()] then return e end
    end
    return nil
end

function M.need()
    return true
end

function M.manual()
    return Store.module(M.id).strategy == "Manual Map Clearer"
end

function M.hold_exit(reason)
    local mc = Store.module(M.id)
    return mc.strategy == "Manual Map Clearer" and mc.manual_exit == false and reason == "map done"
end

local function quest_flag(name)
    local f = core.quests.get_flags()
    if type(f) ~= "table" or type(f.quest) ~= "table" then return nil end
    for _, q in ipairs(f.quest) do
        if q == name then return true end
    end
    return false
end

local function reset_node_state()
    st.node = nil
    st.map_fallback = nil
    st.open_node_failed = nil
    st.attempted_ready = nil
    st.centered = nil
    st.wfp = nil
    st.pins = nil
    st.activated_at = nil
    st.tablet_plan = nil
    st.usable = nil
    st.tablet_stash_done = nil
    st.tablet_tabs_read = nil
    st.prefetch_at, st.prefetch_done, st.prefetched = nil, nil, nil
    st.tablet_needed = nil
    st.tablets_rechecked = nil
    st.quest_msgs = nil
end

local function retry(ctx, why)
    run_fails = run_fails + 1
    local n = st.node
    if n and n.id then
        local place = place_of(n)
        node_fails[place] = (node_fails[place] or 0) + 1
        if node_fails[place] >= MAX_NODE_FAILS then
            ban(n)
            ctx.event("Atlas node " .. tostring(n.name) .. " blacklisted after " .. MAX_NODE_FAILS .. " failures")
        end
    end
    if run_fails >= MAX_RUN_FAILS then
        run_fails = 0
        return "fail", why .. " (" .. MAX_RUN_FAILS .. " tries)"
    end
    ctx.event("map device: " .. why .. ", resetting the Atlas (try " .. run_fails .. "/" .. MAX_RUN_FAILS .. ")")
    core.game_ui.close_panels()
    reset_node_state()
    step("open", "retrying after: " .. why)
    return "running", "resetting the Atlas"
end

function M.status()
    return st.step, st.note, st.node
end

local function waystone_row(ctx)
    if not st.waystone then return nil end
    for _, r in ipairs(main_rows(ctx)) do
        if r.item_id ~= nil and r.item_id == st.waystone.item_id then return r end
    end
    local active = core.endgame.get_active_node()
    local inv = active and active.waystone_inventory
    if (not inv or inv == "") and core.game_ui.is_open("map_device") == true then inv = "Map1" end
    if inv and inv ~= "" then
        for _, r in ipairs(core.inventory.get_items(inv, { details = true }) or {}) do
            if tostring(r.class or "") == "Map" then return r end
        end
    end
    return nil
end

local function waystone_mod_count(row)
    if not row then return 0 end
    if row.identified == false then
        if row.rarity == "rare" then return 4 end
        if row.rarity == "magic" then return 1 end
        return 0
    end
    return W.facts(row).mods
end

local function usable_slots(node, wrow)
    local usable = { false, false, false, false }
    if core.endgame.is_tablet_unlocked() ~= true then return usable end
    if node.simulacrum then return usable end
    if node.tablet_slots ~= nil and node.tablet_slots == 0 then return usable end
    local count = waystone_mod_count(wrow)
    local okS, slots = pcall(core.endgame.get_tablet_slots)
    if okS and type(slots) == "table" then
        for _, s in ipairs(slots) do
            local i = (tonumber(s.slot) or -1) + 1
            if i >= 1 and i <= 4 then
                local biome_ok = true
                if type(s.biomes) == "table" and #s.biomes > 0 then
                    biome_ok = false
                    for _, b in ipairs(s.biomes) do
                        if b == node.biome_id then biome_ok = true end
                    end
                end
                usable[i] = count >= (s.required_modifiers or 0) and s.unlocked ~= false and biome_ok
            end
        end
    end
    local okU, list = pcall(core.endgame.get_usable_tablet_slots, node.id, wrow)
    if okU and type(list) == "table" then
        for _, i in ipairs(list) do
            if i + 1 >= 1 and i + 1 <= 4 then usable[i + 1] = true end
        end
    end
    return usable
end

local function is_for(slot, kind)
    return (slot.type .. " " .. slot.contains):lower():find(kind:lower(), 1, true) ~= nil
end

local function with_kind(slots, kind, prefer, optional)
    local at = 1
    for i, s in ipairs(slots) do
        if s.enabled and is_for(s, kind) then
            if not optional then s.optional, s.yields = false, nil end
            return slots
        end
        if s.unique and at == i then at = i + 1 end
    end
    table.insert(slots, at, {
        enabled = true, contains = "", type = kind, blacklist = "", optional = optional, roll = false, regal = "off", number = kind, prefer = prefer,
    })
    return slots
end

function M.slots(list, own)
    local out = {}
    for i, t in ipairs(list or {}) do
        local slot = W.tablet_slot(t)
        slot.number, slot.from = i, t
        slot.yields = own == true and slot.optional or nil
        out[i] = slot
    end
    return out
end

function M.own_slots(mc, key)
    return mc[key .. "_own"] == true and M.slots(mc[key .. "_slots"], true) or nil
end

function M.ritual_slots(mc, slots, role)
    local wanted = role == "tablet" or (role == "ritual" and mc.ritual_tablet_natural == true)
    local own = mc.ritual_tablet_own == true
    local covered = false
    for _, s in ipairs(slots) do
        if s.unique then
            covered = covered or own and s.enabled
        elseif is_for(s, "Ritual") then
            s.enabled = s.enabled and wanted
            covered = covered or s.enabled
        else
            s.skip_type = "Ritual"
        end
    end
    if wanted and not covered then
        table.insert(slots, 1, {
            enabled = true, contains = "", type = "Ritual", blacklist = "", optional = true, roll = mc.ritual_tablet_roll == true, regal = "off",
        })
    end
    return slots
end

M.BREACH_GAINS = { "Hiveblood", "Wombgifts", "Rare monsters" }
local BREACH_PREFER = {
    ["Hiveblood"] = { "breachhivebloodquantity", "breachwombgiftquantity" },
    ["Wombgifts"] = { "breachwombgiftquantity", "breachwombgiftlevelchance", "breachhivebloodquantity" },
    ["Rare monsters"] = { "breachadditionalrares", "breachraremonsterpotency", "breachmonsterquantity" },
}

M.ABYSS_GAINS = { "More Abysses", "Rewards", "Abyssal Depths" }
local ABYSS_PREFER = {
    ["More Abysses"] = { "abyss4additionalchance", "abyssadditionalchance", "abyssincreasedrewards" },
    ["Rewards"] = { "abyssincreasedrewards", "abyssextratickets", "abyssextramodifiers", "abyss4additionalchance" },
    ["Abyssal Depths"] = { "abyssdepthschance", "abyss4additionalchance", "abyssadditionalchance" },
}

local function goal_slots(slots, kind, count, must, roll, prefer)
    local own, rest = {}, {}
    for _, s in ipairs(slots) do
        local fits = is_for(s, kind)
        if fits and s.enabled then own[#own + 1] = s else rest[#rest + 1] = s end
    end
    for i = #own + 1, math.max(1, math.min(4, tonumber(count) or 3)) do
        own[i] = {
            enabled = true, contains = "", type = kind, blacklist = "", optional = not (must == true and i == 1),
            roll = roll == true, regal = "off", number = kind, prefer = prefer,
        }
    end
    for _, s in ipairs(rest) do own[#own + 1] = s end
    return own
end

function M.breach_slots(mc, slots, role)
    if role == "hive" and mc.breach_tablet_hive ~= true then
        for _, s in ipairs(slots) do
            if is_for(s, "Breach") then s.enabled = false end
            if not s.unique then s.skip_type = "Breach" end
        end
        return slots
    end
    if mc.breach_tablet_own == true then return with_kind(slots, "Breach", nil, true) end
    return goal_slots(slots, "Breach", mc.breach_tablet_count, mc.breach_tablet_must, mc.breach_tablet_roll, BREACH_PREFER[mc.breach_tablet_for] or BREACH_PREFER["Hiveblood"])
end

function M.abyss_slots(mc, slots)
    if mc.abyss_tablet_own == true then return with_kind(slots, "Abyss", nil, true) end
    return goal_slots(slots, "Abyss", mc.abyss_tablet_count, mc.abyss_tablet_must, mc.abyss_tablet_roll, ABYSS_PREFER[mc.abyss_tablet_for] or ABYSS_PREFER["More Abysses"])
end

local KING_PREFER = {
    { "towerritualrerollcostincrease", "towerritualdefercostincrease", "towerritualomenchance", "towerritualtributeincrease", "towerritualadditionalreroll" },
    { "towerritualdefercostincrease", "towerritualomenchance", "towerritualtributeincrease", "towerritualadditionalreroll", "towerritualrerollcostincrease" },
    { "towerritualtributeincrease", "towerritualadditionalreroll", "towerritualomenchance", "towerritualdefercostincrease", "towerritualrerollcostincrease" },
}

function M.king_slots(mode)
    local out = {}
    if mode == "transit" then return out end
    local s = King.settings()
    if s.tablet_own == true then return with_kind(M.slots(s.tablet_slots, true), "Ritual", KING_PREFER[1], mode ~= "tablet" or King.auto()) end
    local function add(contains, prefer, optional, yields)
        out[#out + 1] = {
            enabled = true, contains = contains, type = "Ritual", blacklist = "", optional = optional, roll = false, regal = "off",
            number = #out + 1, prefer = prefer, yields = yields,
        }
    end
    if s.faith == true then add("Freedom of Faith", {}, true, true) end
    local must = mode == "tablet" and not King.auto() or s.tablet_must == true
    for i, prefer in ipairs(KING_PREFER) do add("", prefer, i > 1 or not must, false) end
    return out
end

function M.on_line(node)
    for _, n in ipairs(King.line(core.get_update_time())) do
        if n.x == node.x and n.y == node.y then return true end
    end
    return false
end

function M.king_mode(node, mode)
    return mode or M.on_line(node) and "rite" or Atlas.is_ritual(node) and "ritual" or "tablet"
end

function M.tablet_list(mc, role)
    if role == "grand" and mc.exp_grand_own == true then return mc.exp_grand_tablets or {} end
    if role == "way" and mc.exp_way_own == true then return mc.exp_way_tablets or {} end
    return mc.tablets or {}
end

local function tablet_slots_cfg(mc)
    local node = st.node or {}
    if node.king then return M.king_slots(node.king) end
    local shared = M.slots(M.tablet_list(mc, node.expedition))
    if node.ritual and mc.ritual_tablets ~= false then return M.ritual_slots(mc, M.own_slots(mc, "ritual_tablet") or shared, node.ritual) end
    if node.breach and mc.breach_tablets ~= false then return M.breach_slots(mc, M.own_slots(mc, "breach_tablet") or shared, node.breach) end
    if node.abyss and mc.abyss_tablets ~= false then return M.abyss_slots(mc, M.own_slots(mc, "abyss_tablet") or shared) end
    return shared
end

local function any_tablet_slot(slots)
    for _, s in ipairs(slots) do
        if s.enabled then return true end
    end
    return false
end

local function tower_inv()
    local active = core.endgame.get_active_node()
    local inv = active and active.tablet_inventory
    if inv and inv ~= "" then return inv end
    return "Tower1"
end

local function tablet_choices(ctx, mc, slots, with_stash)
    local stash_list, unloaded = {}, {}
    local tabs = tablet_tab_names(mc)
    if with_stash and #tabs > 0 then
        stash_list, unloaded = loaded_rows(tabs)
    elseif with_stash and st.node.king and not stash_open() then
        unloaded = { "stash" }
    end
    local tower = core.inventory.get_items(tower_inv(), { details = true }) or {}
    local choices, closed = W.tablet_choices(slots, st.usable, tower, main_rows(ctx), stash_list, mc.tablet_exalt)
    return choices, unloaded, closed or {}
end

local function open_slots(usable)
    local n = 0
    for i = 1, 4 do if usable and usable[i] then n += 1 end end
    return n
end

local function prepare_tablets(ctx, mc)
    local slots = tablet_slots_cfg(mc)
    st.tablet_plan, st.tablet_needed = {}, {}
    st.tablets_in, st.tablets_since, st.tablets_started, st.tablet_why = nil, nil, nil, nil
    if st.node.player_hideout or not any_tablet_slot(slots) or core.endgame.is_tablet_unlocked() ~= true or st.node.simulacrum or st.node.tablet_slots == 0 then return nil end
    st.usable = st.usable or usable_slots(st.node, waystone_row(ctx))
    if st.prefetched and open_slots(st.usable) > st.prefetched then st.tablet_stash_done = nil end
    st.prefetched = nil
    local choices, unloaded, closed = tablet_choices(ctx, mc, slots, not st.tablet_stash_done)
    if next(closed) ~= nil then
        local open = 0
        for i = 1, 4 do if st.usable[i] then open += 1 end end
        ctx.log_once("tablet slots open", "Bot: this waystone opens " .. open .. " tablet slot(s), the others stay empty (more mods on the waystone open more)")
    end
    local need_stash = false
    for index, slot in ipairs(slots) do
        local c = choices[index]
        if slot.enabled then
            if c == nil and not closed[index] and #unloaded > 0 and not st.tablet_stash_done then need_stash = true end
            if c and c.candidate.source == W.SOURCE_STASH then need_stash = true end
        end
    end
    if need_stash then return "stash" end
    local absent = W.tablet_absent(slots, choices, closed)
    if absent and Store.cfg().movement.continuous ~= true then return "fail", "no tablet matches tablet slot " .. absent.number end
    if absent then ctx.log_once("tablets used up " .. tostring(absent.number), "Bot: no tablet matches tablet slot " .. tostring(absent.number) .. ", running the map without it because Start by itself is on") end
    for index, slot in ipairs(slots) do
        local c = choices[index]
        if c ~= nil and c.action ~= nil then
            local res, why = apply_actions(ctx, mc, c.candidate.row, "main", { c.action }, W.facts(c.candidate.row).sig)
            if res == "wait" then return "running", "rolling a tablet: " .. tostring(why) end
            if res == "need_stash" and not st.tablet_stash_done then return "stash" end
            ctx.log_once("tablet unrolled " .. tostring(c.action.name), "Bot: no " .. tostring(c.action.name) .. " left, using the tablet for slot " .. tostring(slot.number) .. " as it is")
        end
    end
    local plan = W.tablet_placement(slots, choices, st.usable)
    for col, row in pairs(plan) do st.tablet_plan[col] = row.item_id end
    for index, c in pairs(choices) do
        if slots[index].optional == false and c.candidate.row.item_id ~= nil then st.tablet_needed[c.candidate.row.item_id] = true end
    end
    return nil
end

local function tablet_stash(ctx, mc)
    local open, note = ctx.act.open_stash(ctx)
    if not open then return "running", note end
    local slots = tablet_slots_cfg(mc)
    local tabs = tablet_tab_names(mc)
    local choices = nil
    if st.tablet_tabs_read then
        local found, _, closed = tablet_choices(ctx, mc, slots, true)
        choices = found
        for index, slot in ipairs(slots) do
            if slot.enabled and found[index] == nil and not closed[index] then
                choices = nil
                break
            end
        end
    end
    if not choices then
        local r, n = ensure_tabs(ctx, tabs, "tablet")
        if r then return r, n end
        st.tablet_tabs_read = true
        choices = tablet_choices(ctx, mc, slots, true)
    end
    if next(choices) == nil then
        local rows, unloaded = loaded_rows(tabs)
        local seen = 0
        for _, r in ipairs(rows) do
            if tostring(r.row.class or "") == W.TABLET_CLASS then seen += 1 end
        end
        ctx.log_once("tablets none " .. tostring(ctx.now), "Bot: no fitting tablet in stash tab " .. table.concat(tabs, ", ") .. ": " .. #rows .. " items, " .. seen .. " tablets, " .. #unloaded .. " tabs not loaded, " .. open_slots(st.usable) .. " slots open")
    end
    for index, slot in ipairs(slots) do
        local c = choices[index]
        if c and slot.enabled then
            if c.candidate.source == W.SOURCE_STASH then
                if not ctx.act.has_room(c.candidate.row.w, c.candidate.row.h) then
                    ctx.log_once("tablet space", "Bot: no inventory space for a tablet")
                else
                    if ctx.act.every("device_tablet_withdraw:" .. tostring(c.candidate.row.item_id), st.withdraw_refused and QUICK_MS or 700, ctx.now) then
                        local res, why = withdraw_from(c.candidate.row, c.candidate.tab)
                        st.withdraw_refused = not res
                        if res then st.at = ctx.now else ctx.log_once("tablet withdraw refused " .. tostring(why), "Bot: tablet withdraw refused: " .. tostring(why)) end
                    end
                    return "running", "withdrawing a tablet from " .. tab_label(c.candidate.tab)
                end
            elseif c.action ~= nil then
                local res, why = apply_actions(ctx, mc, c.candidate.row, "main", { c.action }, W.facts(c.candidate.row).sig)
                if res == "wait" or res == "need_stash" then return "running", "rolling a tablet: " .. tostring(why) end
            end
        end
    end
    return nil
end

local PREFETCH_MS = 8000

function M.prefetch_tablets(ctx, mc)
    if st.prefetch_done or mc.strategy ~= King.NAME or st.trip or st.node then return nil end
    if not st.prefetch_at and not stash_open() then return nil end
    st.prefetch_at = st.prefetch_at or ctx.now
    if ctx.now - st.prefetch_at > PREFETCH_MS or core.endgame.is_tablet_unlocked() ~= true then
        st.prefetch_done = true
        return nil
    end
    st.node = { king = "ritual" }
    st.usable = usable_slots(st.node, waystone_row(ctx))
    local slots = open_slots(st.usable)
    local ok, res, note = pcall(tablet_stash, ctx, mc)
    st.node, st.usable = nil, nil
    if ok and res then return res, note end
    st.prefetch_done = true
    if ok then st.tablet_stash_done, st.prefetched = true, slots end
    return nil
end

local function tablets_stopped(s, left, why)
    for _, row in ipairs(left) do
        if s.tablet_needed and s.tablet_needed[row.item_id] then return "retry", "a tablet you need does not go in: " .. why end
    end
    core.log("Bot: map device: going on without " .. #left .. " tablet(s): " .. why)
    s.tablets_in = true
    return nil
end

function M.put_tablets(ctx, s, usable)
    if s.tablets_in then return nil end
    local wanted = {}
    for i = 1, 4 do
        local id = (s.tablet_plan or {})[i]
        if id ~= nil then wanted[id] = true end
    end
    local left = {}
    for _, row in ipairs(Items.main()) do
        if row.item_id ~= nil and wanted[row.item_id] and tostring(row.class or "") == W.TABLET_CLASS then left[#left + 1] = row end
    end
    if #left == 0 then
        s.tablets_in = true
        return nil
    end
    s.tablets_since = s.tablets_since or ctx.now
    local waited = ctx.now - s.tablets_since
    local free = open_slots(usable)
    if free == 0 then
        if waited < TABLET_SLOT_WAIT_MS then return "running", "waiting for the tablet slots to open" end
        return tablets_stopped(s, left, "no tablet slot is open on this map")
    end
    if waited > TABLET_LIMIT_MS then return tablets_stopped(s, left, tostring(s.tablet_why or "it took too long")) end
    local tower = core.inventory.get_items(tower_inv()) or {}
    if not s.tablets_started then
        for _, row in ipairs(tower) do
            if not wanted[row.item_id] then
                if ctx.act.every("device_tablet_return:" .. tostring(row.item_id), TABLET_SEND_MS, ctx.now) then
                    local r, why = core.inventory.transfer("map_device", row, "main")
                    if r then
                        s.tablet_why = nil
                    elseif why == "inventory_panel_closed" then
                        pcall(core.game_ui.open, "inventory", { direct = true })
                    else
                        s.tablet_why = "the old " .. tostring(row.name) .. " does not come out (" .. tostring(why) .. ")"
                        ctx.log_once("tablet out " .. tostring(why), "Bot: map device: " .. s.tablet_why)
                    end
                end
                return "running", "taking an old tablet out"
            end
        end
    end
    if #tower >= free then
        s.tablets_in = true
        return nil
    end
    if ctx.act.every("device_tablet_put:" .. tostring(left[1].item_id), TABLET_SEND_MS, ctx.now) then
        local r, why = core.inventory.transfer("main", left[1], "map_device")
        if r then
            s.tablets_started = true
        else
            s.tablet_why = why
            if why == "inventory_panel_closed" then
                pcall(core.game_ui.open, "inventory", { direct = true })
            else
                ctx.log_once("tablet put " .. tostring(why), "Bot: map device: tablet refused: " .. tostring(why))
            end
        end
    end
    return "running", "putting tablets in, " .. #left .. " left"
end

local function map_inv_empty()
    if not st.map_inv or st.map_inv == "" then return false end
    local items = core.inventory.get_items(st.map_inv)
    if type(items) ~= "table" then return false end
    for _, it in ipairs(items) do
        if tostring(it.class or "") == "Map" then return false end
    end
    return true
end

local D = {
    open_stash = function(ctx) return ctx.act.open_stash(ctx) end,
    ensure_tabs = ensure_tabs,
    loaded_rows = loaded_rows,
    withdraw_from = withdraw_from,
    tab_label = tab_label,
    all_tab_names = all_tab_names,
    list_of = Stash.list_of,
    main_rows = main_rows,
    base_of = base_of,
    stash_open = stash_open,
}

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    Trace.log("device step " .. tostring(st.step))
    if st.node and ctx.act.every("device_sync_node", 300, ctx.now) then M.sync_node(st.node) end
    if st.step == "waystone" then
        if not st.old_portals then
            st.old_portals = {}
            local resume = ctx.bot.map and ctx.bot.map.resume and tostring(ctx.bot.map.name or ""):lower() or nil
            local any_completed = false
            for _, e in ipairs(portals(ctx)) do
                if tostring(e:get_name() or ""):lower():find("complet", 1, true) then any_completed = true end
            end
            for _, e in ipairs(portals(ctx)) do
                st.old_portals[e:get_id()] = true
                if Trip.on() and Trip.portal(e) then
                    if not dead_portals[e:get_id()] and e:is_targetable() ~= false then st.trip_portal = e:get_id() end
                    continue
                end
                if dead_portals[e:get_id()] or not resume and e:is_targetable() == false then continue end
                local name = tostring(e:get_name() or "")
                local sdata = ctx.bot.stats.data()
                local last = sdata.last_left or sdata.maps[1]
                local recent = last and os.time() - (tonumber(last.at) or 0) < 3600
                local generic = name:lower():find("map portal", 1, true) ~= nil
                local finished_here = recent and (name:lower():find(tostring(last.name):lower(), 1, true) or (generic and os.time() - (tonumber(last.at) or 0) < 600))
                if EF and name:lower():find("kingsmarch", 1, true) and EF.kingsmarch_done() then finished_here = true end
                if Hideouts.finished_portal(e, name, last and tonumber(last.at)) then finished_here = true end
                if resume then
                    local path = tostring(e:get_path() or "")
                    local okO, owner = pcall(e.get_portal_owner, e)
                    local mine = path:find("TownPortal", 1, true) ~= nil or (okO and owner ~= nil and owner == ctx.me:get_name())
                    local rank = (resume ~= "" and name:lower():find(resume, 1, true)) and 3 or mine and 2 or (name ~= "" and not name:lower():find("complet", 1, true)) and 1 or 0
                    if rank > (st.reuse_rank or 0) then
                        st.reuse_id, st.reuse_rank = e:get_id(), rank
                    end
                elseif not st.reuse_id and name ~= "" and not finished_here and not name:lower():find("complet", 1, true)
                    and not (any_completed and (function() local okT, ta = pcall(e.get_target_area, e) return not (okT and ta ~= nil) end)()) then
                    st.reuse_id = e:get_id()
                    ctx.event("an open map is still running (" .. name .. "), going back in")
                end
            end
            if resume and st.reuse_id then
                ctx.event("stashing done, going back into " .. tostring(ctx.bot.map.name))
            elseif resume then
                ctx.event("the portal back into " .. tostring(ctx.bot.map.name) .. " is gone, starting a new map")
                ctx.bot.map.resume = false
            end
        end
        if st.reuse_id then
            step("portal", "back into the open map")
        end
    end
    if st.step == "waystone" and mc.strategy == "Manual Map Clearer" then
        if new_portal(ctx) then
            step("portal", "into the map you opened")
        else
            st.note = "Waiting for portals!"
            return "running", "Waiting for portals!"
        end
    end
    if st.step == "waystone" and Trip.on() then
        local over = King.over(ctx.now)
        if over == "wait" then return "running", "reading the path of the Head of the King" end
        if over and not King.resting() then
            Trip.begin()
            step("head")
        end
    end
    if st.step == "head" then
        if timed_out(ctx, HEAD_MS) then return "fail", "could not take a Head of the King out of the stash" end
        local r, note = Trip.fetch(ctx, D)
        if r then return r, note end
        if core.game_ui.is_open("stash") == true then
            ctx.act.close_panels(ctx.now)
            return "running", "closing the stash"
        end
        st.trip = true
        if st.trip_portal then
            st.reuse_id, st.trip_portal = st.trip_portal, nil
            step("portal", "back to Caer Tarth")
        else
            step("open", "going to Caer Tarth")
        end
    end
    if st.step == "waystone" then
        local idr, idn = Stash.ensure_identified(ctx)
        if idr then return idr, idn end
        if timed_out(ctx, 60000) then return "fail", "could not get a waystone ready" end
        local pr, pn = preroll_stash(ctx, mc)
        if pr then return pr, pn end
        local res, best = prepare_waystone(ctx, mc)
        if res == "fail" and Trip.on() then
            st.no_waystone = tostring(best)
            ctx.act.close_panels(ctx.now)
            step("open", "looking whether the path is done")
        elseif res then
            return res, best
        else
            local f = best.facts
            st.waystone = { tier = best.tier, name = best.row.name, item_id = best.row.item_id, nexus_ok = W.nexus_eligible(f), spec = best.spec.name }
            local pre, pnote = M.prefetch_tablets(ctx, mc)
            if pre then return pre, pnote end
            ctx.act.close_panels(ctx.now)
            step("open", "waystone T" .. tostring(st.waystone.tier))
        end
    end
    if st.step == "open" then
        if core.endgame.is_open() == true then
            step("node")
        else
            local dev = core.endgame.get_map_device()
            if not dev then
                if timed_out(ctx, 60000) then return "fail", "no map device in this area" end
                if not ctx.area:is_hideout() and ctx.act.every("device_hideout", 4000, ctx.now) then core.chat.command("hideout", nil, { direct = true }) end
                return "running", "going to the hideout"
            end
            if timed_out(ctx) then return retry(ctx, "map device did not open") end
            ctx.act.interact(ctx, dev, "map_device", { retry_ms = 1500 })
            return "running", "opening the map device"
        end
    end
    if st.step == "node" and not st.node then
        st.closed_at = core.endgame.is_open() ~= true and (st.closed_at or ctx.now) or nil
        if st.closed_at and ctx.now - st.closed_at > ATLAS_CLOSED_MS then
            st.closed_at = nil
            step("open", "the Atlas was closed")
            return "running", "opening the Atlas again"
        end
    end
    if st.step == "node" then
        local curN = core.cursor.get()
        if curN and curN.empty == false then
            if ctx.act.every("device_cursor_back", 1200, ctx.now) then
                local okS, cell = pcall(core.inventory.find_space, tonumber(curN.w) or 1, tonumber(curN.h) or 1, "main")
                if okS and type(cell) == "table" then
                    core.inventory.place("main", cell.x, cell.y)
                else
                    ctx.log_once("cursor back", "Bot: no room to put the held item back")
                end
            end
            return "running", "putting the held item back"
        end
        local okB, errB = pcall(apply_bloom, ctx, mc)
        if not okB then ctx.log_once("bloom error", "Bot: Sacred Bloom error: " .. tostring(errB)) end
        if not st.node then
            if not ctx.act.every("device_nodes", 300, ctx.now) then return "running", "reading the Atlas" end
            local node, index, count, info, mode
            if st.trip then
                node, index, count, info = Trip.choose()
                if not node and timed_out(ctx, TRIP_SEARCH_MS) then return retry(ctx, "Caer Tarth was not found on your Atlas") end
                if not node then return "running", info end
            else
                node, index, count, info, mode = choose_node(mc, st.waystone and st.waystone.tier or 16)
            end
            if not node and mode == "attach" then
                ctx.event(tostring(info))
                Trip.begin()
                ctx.act.close_panels(ctx.now)
                step("head")
                return "running", "getting the next Head of the King"
            end
            if not node and mode == "wait" then return "running", tostring(info) end
            if st.no_waystone and not st.trip then return "fail", st.no_waystone end
            if not node and mode == "stop" then return "fail", tostring(info) end
            if not node and mode == "ocean" and EF then
                EF.ocean_begin(ctx.now)
                step("ocean", tostring(info))
                return "running", tostring(info)
            end
            if not node then
                if (count or 0) < Atlas.node_limit() then pcall(core.endgame.load_tiles) end
                if not timed_out(ctx, 10000) then return "running", "reading the Atlas (" .. tostring(info) .. ")" end
                return "fail", "no Atlas node fits the waystone: " .. tostring(info)
            end
            local ns = node.state or {}
            st.node = {
                id = node.id, x = node.x, y = node.y, name = node.area_name or node.area or tostring(node.id), index = index, count = count,
                biome_id = node.biome_id, tablet_slots = node.tablet_slots, simulacrum = ns.simulacrum == true, nexus = ns.nexus == true,
                required_tier = node.required_tier, attempted = not st.trip and W.node_attempted(node),
                no_waystone = st.trip or EF ~= nil and EF.no_waystone(mc, node) or nil,
                area = node.area, player_hideout = Hideouts.is_hideout(node), hideout_mod = Hideouts.is_modded(node), reward = Hideouts.reward(node),
                ritual = mc.strategy == Atlas.RITUAL_FARMER and (mode or (Atlas.is_ritual(node) and "ritual" or "tablet")) or nil,
                king = not st.trip and mc.strategy == King.NAME and M.king_mode(node, mode) or nil,
                breach = mc.strategy == Atlas.BREACH_FARMER and Atlas.breach_role(node) or nil,
                abyss = mc.strategy == Atlas.ABYSS_FARMER and Atlas.abyss_role(node) or nil,
                expedition = EF ~= nil and mc.strategy == EF.NAME and (EF.is_grand(node) and "grand" or "way") or nil,
            }
            st.at = nil
            if st.node.expedition then
                local own = st.node.expedition == "grand" and mc.exp_grand_own == true or st.node.expedition == "way" and mc.exp_way_own == true
                core.log("Bot: Expedition: " .. (st.node.expedition == "grand" and "this is a Grand Expedition" or "this map is on the way") .. ", " .. (own and "its own tablets" or "the normal tablets"))
            end
            if st.node.attempted and W.active_specs(mc, node) ~= (mc.specs or {}) then
                local alt = best_of(W.active_specs(mc, node), main_rows(ctx), nil, global_words(mc), nil, nil)
                if alt and (tonumber(alt.tier) or 0) >= (tonumber(node.required_tier) or 0) then
                    st.waystone = { tier = alt.tier, name = alt.row.name, item_id = alt.row.item_id, nexus_ok = W.nexus_eligible(W.facts(alt.row)), spec = alt.spec.name }
                    ctx.event("attempted node: using " .. tostring(alt.row.name) .. " (" .. tostring(alt.spec.name) .. ")")
                end
            end
            pcall(function()
                local lines = {}
                local function dump(t, pre)
                    for k, v in pairs(t) do
                        if type(v) == "table" then dump(v, pre .. tostring(k) .. ".") else lines[#lines + 1] = pre .. tostring(k) .. " = " .. tostring(v) end
                    end
                end
                dump(node, "")
                table.sort(lines)
                core.storage.export_file("atlas_last_node.txt", table.concat(lines, string.char(10)))
            end)
            if ns.completed then Atlas.revisits[node.id] = (Atlas.revisits[node.id] or 0) + 1 end
            pcall(core.storage.set, "wisp_map", { area = st.node.area or node.area, wisps = node.state ~= nil and node.state.wisps == true, at = os.time() })
            ctx.event("next map: " .. st.node.name .. ((mc.strategy and mc.strategy ~= "Default") and (" (" .. tostring(info) .. ")") or ""))
        end
        local active = core.endgame.get_active_node()
        if active and active.map_device and active.id == st.node.id then
            local popup_open = core.game_ui.is_open("map_device") == true
            if (active.slot_state == "loading" or active.slot_state == "disabled") and not popup_open then
                if timed_out(ctx) then return retry(ctx, "the node popup did not load") end
                return "running", "waiting for the atlas node"
            end
            st.map_inv = (active.waystone_inventory ~= nil and active.waystone_inventory ~= "") and active.waystone_inventory or "Map1"
            if st.node.player_hideout then
                core.log("Bot: Player Hideout popup: state=" .. tostring(active.slot_state) .. " waystone inventory=" .. tostring(active.waystone_inventory))
                if active.slot_state == "loaded" and (active.waystone_inventory or "") == "" then st.node.no_waystone = true end
            end
            step("prep")
        else
            if timed_out(ctx) then return retry(ctx, "could not select " .. st.node.name) end
            if core.endgame.open_node and not st.open_node_failed and ctx.act.every("device_open_node", 1200, ctx.now) then
                M.sync_node(st.node)
                local r, why = core.endgame.open_node(st.node.id)
                if r then
                    st.note = nil
                    return "running", "selecting " .. st.node.name
                end
                ctx.log_once("open_node", "Bot: open_node refused: " .. tostring(why))
                if tostring(why):find("unbound", 1, true) or tostring(why):find("not_selectable", 1, true) then st.open_node_failed = true end
                st.note = tostring(why)
                return "running", "selecting " .. st.node.name .. " (" .. tostring(why) .. ")"
            end
            if (st.open_node_failed or not core.endgame.open_node) and ctx.act.every("device_pin", 1200, ctx.now) then
                local sx, sy = nil, nil
                if core.endgame.get_node_points then
                    for _, pt in ipairs(core.endgame.get_node_points() or {}) do
                        if pt.x == st.node.x and pt.y == st.node.y then sx, sy = pt.sx, pt.sy end
                    end
                end
                if not sx then
                    local r = pin_rect(st.node.index, st.node.count)
                    if r then sx, sy = r.x + r.w / 2, r.y + r.h / 2 end
                end
                local sw, sh = core.render.screen_size()
                local inside = sx and sx > 40 and sy > 40 and sx < (sw or 9999) - 40 and sy < (sh or 9999) - 140
                if inside and (st.centered or 0) > 0 then
                    local ok, why = core.input.click("left", sx, sy)
                    if ok then st.note = nil else st.note = "click refused: " .. tostring(why) end
                    if not ok then ctx.log_once("atlas click", "Bot: atlas pin click refused: " .. tostring(why)) end
                    if not ok and (why == "not_focused" or why == "covered" or why == "paused") then
                        st.at = nil
                        return "running", "waiting for the game window to be in front (the Atlas pin needs a mouse click)"
                    end
                else
                    core.endgame.center_camera(st.node.id)
                    st.centered = (st.centered or 0) + 1
                end
            end
            return "running", "selecting " .. st.node.name .. (st.note and (" (" .. st.note .. ")") or "")
        end
    end
    if st.step == "prep" and st.node and st.node.no_waystone then step("activate", "no waystone needed") end
    if st.step == "prep" then
        if timed_out(ctx, 60000) then return retry(ctx, "could not prepare the node") end
        if st.node.nexus then
            local row = waystone_row(ctx)
            local f = row and W.facts(row)
            if f and not W.nexus_meets(f) then
                local why = "the waystone cannot reach 4 mods for a Corrupted Nexus"
                if not f.corrupted then
                    local res, note = apply_actions(ctx, mc, row, "main", W.nexus_actions(f), f.sig)
                    if res == "wait" then return "running", "rolling the waystone for the Corrupted Nexus: " .. tostring(note) end
                    if res == "need_stash" then
                        ctx.act.close_panels(ctx.now)
                        step("nexus_stash", "fetching currency for the Corrupted Nexus")
                        return "running", "fetching currency for the Corrupted Nexus"
                    end
                    why = "no currency left to roll the waystone for a Corrupted Nexus"
                end
                ban(st.node)
                return retry(ctx, why)
            end
        end
        local res, note = prepare_tablets(ctx, mc)
        if res == "stash" then
            st.tablet_stash_done = true
            ctx.act.close_panels(ctx.now)
            step("tablet_stash", "fetching tablets")
            return "running", "fetching tablets from the stash"
        end
        if res == "fail" then return "fail", note end
        if res then return res, note end
        step("activate_map")
    end
    if st.step == "activate_map" and st.node.player_hideout and timed_out(ctx, 15000) then
        core.log("Bot: the Player Hideout did not open with a waystone (" .. tostring(st.note) .. "), trying without one")
        step("activate", "trying without a waystone")
    end
    if st.step == "activate_map" then
        if timed_out(ctx, 120000) then return retry(ctx, "activate_map did not finish") end
        if not ctx.act.every("device_activate_map", 400, ctx.now) then return "running", "opening " .. tostring(st.node.name) end
        local row = nil
        for _, r in ipairs(Items.main()) do
            if st.waystone and r.item_id ~= nil and r.item_id == st.waystone.item_id then row = r end
        end
        if not row and not (st.waystone and st.waystone.item_id) then row = pick_waystone(mc, main_rows(ctx)) end
        local in_device, extra = 0, nil
        for _, it in ipairs(core.inventory.get_items("Map1") or {}) do
            if it.class == "Map" then
                in_device = in_device + 1
                if in_device > 1 then extra = it end
            end
        end
        if extra then
            local rx, wx = core.inventory.transfer("map_device", extra, "main")
            if not rx and wx == "inventory_panel_closed" then pcall(core.game_ui.open, "inventory", { direct = true }) end
            return "running", "taking a second waystone out of the device"
        end
        if in_device == 0 then
            if not row then
                row = pick_waystone(mc, main_rows(ctx))
                if not row then
                    for _, r2 in ipairs(Items.main()) do
                        if tostring(r2.class or "") == "Map" then row = r2 break end
                    end
                end
                local cur = core.cursor.get()
                local holding = cur and cur.empty == false
                if not row and not holding then return "fail", "no waystone left in the inventory" end
                if row then
                    st.waystone = st.waystone or {}
                    st.waystone.item_id = row.item_id
                end
                if holding and core.game_ui.is_open("map_device") == true and ctx.act.every("device_ws_place", 1500, ctx.now) then
                    core.inventory.place("Map1", 0, 0)
                    return "running", "putting the waystone in"
                end
                if not row then return "running", "putting the waystone in" end
            end
            local popup = core.game_ui.is_open("map_device") == true
            if popup and ctx.act.every("device_ws_transfer", 1500, ctx.now) then
                local pick = row
                local okD, d = pcall(core.inventory.transfer, "main", row, "map_device", { dry_run = true })
                if not (okD and d) then
                    pick = nil
                    for _, r2 in ipairs(Items.main()) do
                        if tostring(r2.class or "") == "Map" and r2.item_id ~= row.item_id then
                            local okE, e2 = pcall(core.inventory.transfer, "main", r2, "map_device", { dry_run = true })
                            if okE and e2 then pick = r2 break end
                        end
                    end
                    if pick then
                        ctx.log_once("ws swap " .. tostring(pick.item_id), "Bot: the chosen waystone is refused by the device, using " .. tostring(pick.name) .. " #" .. tostring(pick.item_id))
                        st.waystone = st.waystone or {}
                        st.waystone.item_id = pick.item_id
                    end
                end
                if pick then
                    local rt, wt = core.inventory.transfer("main", pick, "map_device")
                    if not rt then ctx.log_once("ws transfer " .. tostring(wt), "Bot: waystone transfer refused: " .. tostring(wt)) end
                else
                    local cur = core.cursor.get()
                    if cur and cur.empty == false then
                        local rp, wp = core.inventory.place("Map1", 0, 0)
                        if not rp then ctx.log_once("ws place " .. tostring(wp), "Bot: placing the waystone in the device refused: " .. tostring(wp)) end
                    else
                        ctx.log_once("ws lift", "Bot: the device check refuses every waystone, lifting one in by hand")
                        local rl, wl = core.inventory.lift("main", row)
                        if not rl then ctx.log_once("ws lift " .. tostring(wl), "Bot: lifting the waystone refused: " .. tostring(wl)) end
                    end
                end
            end
            if popup then return "running", "putting the waystone in" end
        end
        if in_device > 0 and not st.tablets_in then
            local usable = usable_slots(st.node, waystone_row(ctx))
            if not st.tablets_rechecked and st.usable and open_slots(usable) > open_slots(st.usable) then
                st.tablets_rechecked, st.usable = true, usable
                step("prep", "more tablet slots are open now")
                return "running", "choosing tablets for the open slots"
            end
            local res, note = M.put_tablets(ctx, st, usable)
            if res == "retry" then return retry(ctx, note) end
            if res then return res, note end
        end
        if not core.endgame.activate_map then
            step(in_device > 0 and "activate" or "open")
            return "running", "opening " .. tostring(st.node.name)
        end
        M.sync_node(st.node)
        local r, why = core.endgame.activate_map(st.node.id, {})
        if r then
            st.note = nil
            if r.done then
                st.activated_at = ctx.now
                core.log("Bot: activating " .. tostring(st.node.name))
                count_try()
                step("activate")
                st.activated_at = ctx.now
                return "running", "waiting for the map to open"
            end
            return "running", "map device: " .. tostring(r.step) .. (r.pending and " (pending)" or "")
        end
        st.note = tostring(why)
        ctx.log_once("activate_map " .. tostring(why), "Bot: activate_map refused: " .. tostring(why))
        return "running", "opening " .. tostring(st.node.name) .. " (" .. tostring(why) .. ")"
    end
    if st.step == "nexus_stash" then
        if timed_out(ctx, 60000) then return retry(ctx, "could not roll the waystone for the Corrupted Nexus") end
        local open, onote = ctx.act.open_stash(ctx)
        if not open then return "running", onote end
        local row = waystone_row(ctx)
        local f = row and W.facts(row)
        if not f then return retry(ctx, "the waystone is gone") end
        if not W.nexus_meets(f) then
            local res, note = f.corrupted and nil or apply_actions(ctx, mc, row, "main", W.nexus_actions(f), f.sig)
            if res then return "running", "rolling the waystone for the Corrupted Nexus: " .. tostring(note) end
            ban(st.node)
            return retry(ctx, "no currency left to roll the waystone for a Corrupted Nexus")
        end
        st.usable = nil
        ctx.act.close_panels(ctx.now)
        step("open", "waystone ready for the Corrupted Nexus")
        return "running", "going back to the map device"
    end
    if st.step == "tablet_stash" then
        if timed_out(ctx, 60000) then
            step("open", "tablet stash timed out")
            return "running", "going back to the map device"
        end
        local res, note = tablet_stash(ctx, mc)
        if res then return res, note end
        st.usable = nil
        ctx.act.close_panels(ctx.now)
        step("open", "tablets ready")
        return "running", "going back to the map device"
    end
    if st.step == "activate" then
        if ctx.act.every("device_questmsg", 800, ctx.now) then
            local n = 0
            for _, m in ipairs(core.chat.get_messages(30) or {}) do
                if tostring(m.text or ""):find("required quest state", 1, true) then n = n + 1 end
            end
            if st.quest_msgs == nil then
                st.quest_msgs = n
            elseif n > st.quest_msgs and st.node then
                if st.trip then return "fail", "Caer Tarth is not unlocked on this character" end
                ban(st.node)
                ctx.event("Atlas node " .. tostring(st.node.name) .. " needs a quest you do not have, skipping it")
                st.quest_msgs = nil
                refuse_node(st.node)
                run_fails = math.max(0, run_fails - 1)
                return retry(ctx, "quest state missing for " .. tostring(st.node.name))
            end
        end
        local wfp = ctx.act.every("device_wfp", 400, ctx.now) and quest_flag("WaitingForPortals") or nil
        if wfp == true then st.wfp = true end
        if new_portal(ctx) or (st.wfp and wfp == false) or (st.activated_at and map_inv_empty()) then
            step("portal")
        elseif st.activated_at then
            if ctx.now - st.activated_at > ACTIVATION_TIMEOUT_MS then return retry(ctx, "map activation timed out") end
            if core.endgame.is_open() == true then ctx.act.close_panels(ctx.now) end
            return "running", "waiting for the map to open"
        else
            if timed_out(ctx) then return retry(ctx, "the map did not open") end
            if ctx.act.every("device_activate", 1500, ctx.now) then
                M.sync_node(st.node)
                local r, why = core.endgame.activate_node(st.node.id)
                if r then
                    st.activated_at = ctx.now
                    core.log("Bot: activating " .. tostring(st.node.name))
                    count_try()
                elseif why then
                    st.note = tostring(why)
                end
            end
            return "running", "opening " .. tostring(st.node and st.node.name) .. (st.note and (" (" .. st.note .. ")") or "")
        end
    end
    if st.step == "portal" then
        local p = st.reuse_id and core.object_manager.get_entity(st.reuse_id) or new_portal(ctx)
        if not p then
            if mc.strategy == "Manual Map Clearer" and not st.reuse_id then
                step("waystone")
                return "running", "Waiting for portals!"
            end
            if timed_out(ctx) then
                if st.reuse_id then
                    st.reuse_id = nil
                    if ctx.bot.map then ctx.bot.map.resume = false end
                    step("waystone")
                    return "running", "the open map portal is gone"
                end
                return retry(ctx, "no portal appeared")
            end
            return "running", "waiting for the portal"
        end
        if not st.portal_since and st.node then Hideouts.entering(st.node) end
        st.portal_since = st.portal_since or ctx.now
        local closed = shut_out(ctx.now)
        if closed or ctx.now - st.portal_since > 25000 then
            st.portal_since, st.refusals = nil, nil
            local pid = p:get_id()
            if pid then dead_portals[pid] = true end
            if st.reuse_id then
                st.reuse_id = nil
                if ctx.bot.map then ctx.bot.map.resume = false end
                ctx.event(closed and "the open map is closed for me (died or left), opening a new map" or "the open map portal does not take me in, opening a new map")
                step("waystone")
                return "running", "the open map portal does not work"
            end
            if st.trip then
                st.old_portals = st.old_portals or {}
                for _, e in ipairs(portals(ctx)) do st.old_portals[e:get_id()] = true end
            end
            return retry(ctx, "the map portal does not take me in")
        end
        ctx.act.interact(ctx, p, "map_portal", { retry_ms = ctx.act.PORTAL_RETRY_MS or 400, force = true })
        return "running", "entering " .. tostring(st.node and st.node.name or "the map")
    end
    if st.step == "ocean" then
        if not EF then return "fail", "Expedition Farmer failed to load" end
        if timed_out(ctx, 120000) then return retry(ctx, "the ocean action did not finish") end
        local res, note = EF.ocean_step(ctx, mc, D)
        if res == "done" then
            reset_node_state()
            step("open", tostring(note))
            return "running", tostring(note)
        end
        if res == "fail" then return "fail", tostring(note) end
        st.note = note
        return "running", note
    end
    return "running", st.note
end

return M
