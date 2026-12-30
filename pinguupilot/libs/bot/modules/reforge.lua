local Items = require("bot.items")
local Store = require("bot.store")
local King = require("bot.king")
local Stash = require("bot.modules.stash")
local W = require("bot.waystones")
local Lock = require("bot.baglock")

local M = {
    id = "reforge",
    name = "Reforging Bench",
    icon = "hammer",
    scope = "town",
    text = "In your hideout, takes waystones (and tablets) that none of your specs keeps out of the stash, three of the same type at a time, and reforges them at the Reforging Bench.",
    defaults = {
        enabled = false,
        waystones = true,
        tablets = false,
        keep_at_least = 0,
    },
}

local SET_SIZE = 3
local MAX_REFORGE_TIER = 14
local BENCH_PATH = "Metadata/MiscellaneousObjects/Hideout/ReforgingBench"
local CHANGE_TIMEOUT_MS = 2000
local WITHDRAW_TIMEOUT_MS = 2500
local BUTTON_TIMEOUT_MS = 5000

local function fresh()
    return { phase = "withdraw", withdrew = false, pending = nil, wait = nil, failed = {}, tab_tries = {} }
end

local st = fresh()

function M.on_area()
    st = fresh()
end

local function device_cfg()
    return King.mcfg("device")
end

local function spec_keeping(dm, row)
    return (W.first_match(W.all_specs(dm), W.facts(row), W.words(dm.global_blacklist)))
end

local function waystone_tier(row)
    local n = tostring(row.id or ""):match("^Metadata/Items/Maps/MapKeyTier(%d+)$")
    n = tonumber(n)
    if n and n >= 1 and n <= MAX_REFORGE_TIER then return n end
    return nil
end

local function waystone_candidate(row)
    if not waystone_tier(row) then return false, "Not T1-T" .. MAX_REFORGE_TIER end
    if row.corrupted == true then return false, "Corrupted" end
    if row.rarity == "unique" then return false, "Unique" end
    local dm, own = device_cfg(), Store.module("device")
    local index = spec_keeping(dm, row)
    if index == nil and dm ~= own then index = spec_keeping(own, row) end
    if index ~= nil then return false, "Kept by spec #" .. index end
    return true, "Reforge"
end

local function waystone_reforgable(row)
    return row.identified ~= false and (waystone_candidate(row))
end

local function waystone_key(row)
    return tostring(row.id)
end

local function tablet_kept_by(row)
    local mc = device_cfg()
    if King.active() and W.tablet_matches({ contains = "", type = "Ritual", blacklist = "" }, row) then return "Ritual" end
    if mc.strategy == "Breach Farmer" and mc.breach_tablets ~= false and W.tablet_matches({ contains = "", type = "Breach", blacklist = "" }, row) then return "Breach" end
    if mc.strategy == "Abyss Farmer" and mc.abyss_tablets ~= false and W.tablet_matches({ contains = "", type = "Abyss", blacklist = "" }, row) then return "Abyss" end
    local king = King.settings()
    local lists = {
        mc.tablets or {}, mc.exp_way_own == true and mc.exp_way_tablets or {}, mc.exp_grand_own == true and mc.exp_grand_tablets or {},
        mc.ritual_tablet_own == true and mc.ritual_tablet_slots or {}, mc.breach_tablet_own == true and mc.breach_tablet_slots or {},
        mc.abyss_tablet_own == true and mc.abyss_tablet_slots or {}, king.tablet_own == true and king.tablet_slots or {},
    }
    for _, list in ipairs(lists) do
        for index, t in ipairs(list) do
            local slot = W.tablet_slot(t)
            if slot.enabled and W.tablet_matches(slot, row) then return index end
        end
    end
    return nil
end

local function tablet_candidate(row)
    if tostring(row.class or "") ~= W.TABLET_CLASS then return false, "Not a tablet" end
    if row.corrupted == true then return false, "Corrupted" end
    if row.rarity ~= "magic" and row.rarity ~= "rare" then return false, "Not magic or rare" end
    if row.identified == false then return false, "Not identified" end
    local index = tablet_kept_by(row)
    if index ~= nil then return false, "Kept by tablet slot #" .. index end
    return true, "Reforge"
end

local function tablet_reforgable(row)
    return (tablet_candidate(row))
end

local function tablet_key(row)
    return tostring(row.id) .. "|" .. tostring(row.rarity)
end

local function map_tab_names()
    local out = {}
    local ok, tabs = pcall(core.stash.get_tab_state)
    if not ok or type(tabs) ~= "table" then return out end
    for _, t in ipairs(tabs) do
        if t.layout == "map" and t.hidden ~= true and t.parent == nil and t.name and t.name ~= "" then out[#out + 1] = t.name end
    end
    return out
end

local function kinds(mc)
    local out = {}
    local dm = device_cfg()
    if mc.waystones ~= false then
        local tabs = Stash.list_of(dm.waystone_tabs)
        out[#out + 1] = {
            name = "waystone", candidate = waystone_candidate, reforgable = waystone_reforgable, key = waystone_key,
            type_of = function(row) return waystone_tier(row) and tostring(row.id) or nil end,
            tabs = function() return #tabs > 0 and tabs or map_tab_names() end,
            identified_only = false,
        }
    end
    if mc.tablets == true then
        local tabs = Stash.list_of(dm.tablet_tabs)
        out[#out + 1] = {
            name = "tablet", candidate = tablet_candidate, reforgable = tablet_reforgable, key = tablet_key,
            type_of = function(row)
                if tostring(row.class or "") == W.TABLET_CLASS and row.rarity ~= "unique" then return tostring(row.id) end
                return nil
            end,
            tabs = function() return tabs end,
            identified_only = true,
        }
    end
    return out
end

local function main_rows()
    local rows = core.inventory.get_items("main", { details = true }) or {}
    for i = #rows, 1, -1 do
        if Lock.is_locked_item(rows[i]) then table.remove(rows, i) end
    end
    return rows
end

local function reforgable_any(list, row)
    for _, k in ipairs(list) do
        if k.reforgable(row) then return k end
    end
    return nil
end

local function tab_rows(tab)
    local ok, s = pcall(core.stash.get_tab_state, tab)
    if not ok or type(s) ~= "table" or not s.loaded then return nil end
    local okI, rows = pcall(core.stash.get_items, tab, { details = true })
    if okI and type(rows) == "table" then return rows end
    return nil
end

local function load_tab(ctx, tab)
    local ok, s = pcall(core.stash.get_tab_state, tab)
    if ok and type(s) == "table" and s.loaded then return nil end
    if ok and type(s) == "table" and not s.shown then
        if ctx.act.every("reforge_show_" .. tostring(tab), 900, ctx.now) then pcall(core.stash.show_tab, tab) end
        return "opening stash tab " .. tostring(tab)
    end
    if ctx.act.every("reforge_load_" .. tostring(tab), 1500, ctx.now) then pcall(core.stash.load_tab, tab) end
    return "loading stash tab " .. tostring(tab)
end

local function pool_of(kind, main, ctx)
    local pool = { inventory = {}, groups = {}, stashed = {}, order = {}, unloaded = nil }
    for _, row in ipairs(main) do
        if kind.reforgable(row) then
            local key = kind.key(row)
            pool.inventory[key] = (pool.inventory[key] or 0) + 1
        end
    end
    for _, t in ipairs(kind.tabs()) do
        local rows = tab_rows(t)
        if not rows then
            if not st.failed["tab_" .. tostring(t)] then pool.unloaded = pool.unloaded or t end
        else
            for _, row in ipairs(rows) do
                local ty = kind.type_of(row)
                if ty then
                    pool.stashed[ty] = (pool.stashed[ty] or 0) + 1
                    if not st.failed[tostring(row.record) .. "_" .. tostring(row.item_id)] and kind.candidate(row)
                        and (row.identified ~= false or not kind.identified_only) then
                        local key = kind.key(row)
                        if not pool.groups[key] then
                            pool.groups[key] = { type = ty, list = {} }
                            pool.order[#pool.order + 1] = key
                        end
                        table.insert(pool.groups[key].list, { row = row, tab = t })
                    end
                end
            end
        end
    end
    return pool
end

local function target_of(kind, pool, keep)
    local keys = {}
    for _, key in ipairs(pool.order) do keys[#keys + 1] = key end
    if kind.name == "waystone" then
        table.sort(keys, function(a, b)
            return (waystone_tier({ id = pool.groups[a].type }) or 99) < (waystone_tier({ id = pool.groups[b].type }) or 99)
        end)
    end
    local target = nil
    for _, key in ipairs(keys) do
        local group = pool.groups[key]
        local needed = SET_SIZE - (pool.inventory[key] or 0) % SET_SIZE
        if needed <= #group.list and (pool.stashed[group.type] or 0) - needed >= keep then
            if needed < SET_SIZE then return key end
            target = target or key
        end
    end
    return target
end

local function fits_main(row)
    local ok, cell = pcall(core.inventory.find_space, row.w or 1, row.h or 1, "main")
    return ok and cell ~= nil
end

local function withdraw_pending(ctx)
    local p = st.pending
    if not p then return false end
    local rows = tab_rows(p.tab) or {}
    local gone = true
    for _, row in ipairs(rows) do
        if row.item_id == p.item_id then gone = false end
    end
    if gone or ctx.now - p.at > WITHDRAW_TIMEOUT_MS then
        st.pending = nil
        return false
    end
    return true
end

local function step_withdraw(ctx, mc)
    if withdraw_pending(ctx) then return "running", "withdrawing " .. tostring(st.pending.name) end
    local main = main_rows()
    for _, kind in ipairs(kinds(mc)) do
        local pool = pool_of(kind, main, ctx)
        if pool.unloaded then
            local open, note = ctx.act.open_stash(ctx)
            if not open then return "running", note end
            st.tab_tries[pool.unloaded] = (st.tab_tries[pool.unloaded] or 0) + 1
            if st.tab_tries[pool.unloaded] > 40 then
                st.failed["tab_" .. tostring(pool.unloaded)] = true
                ctx.log_once("reforge tab " .. tostring(pool.unloaded), "Bot: stash tab " .. tostring(pool.unloaded) .. " does not load")
            end
            local why = load_tab(ctx, pool.unloaded)
            if why then return "running", why end
        end
        local key = target_of(kind, pool, math.max(0, math.floor(tonumber(mc.keep_at_least) or 0)))
        if key then
            local c = pool.groups[key].list[1]
            if not fits_main(c.row) then return nil end
            local open, note = ctx.act.open_stash(ctx)
            if not open then return "running", note end
            local r, w = core.stash.withdraw(c.row, { tab = c.tab })
            if not r then
                st.failed[tostring(c.row.record) .. "_" .. tostring(c.row.item_id)] = true
                ctx.log_once("reforge withdraw " .. tostring(w), "Bot: withdraw for reforging refused: " .. tostring(w))
                return "running", "withdraw refused: " .. tostring(w)
            end
            st.withdrew = true
            st.pending = { tab = c.tab, item_id = c.row.item_id, at = ctx.now, name = c.row.name }
            return "running", "withdrawing " .. kind.name .. " to reforge: " .. tostring(c.row.name)
        end
    end
    return nil
end

local function bench_items()
    local ok, b = pcall(core.town.get_reforge_items)
    if ok and type(b) == "table" then return b end
    return nil
end

local function bench_sig(b)
    local parts = {}
    for _, it in ipairs((b and b.inputs) or {}) do parts[#parts + 1] = tostring(it.item_id) end
    parts[#parts + 1] = "|"
    for _, it in ipairs((b and b.output) or {}) do parts[#parts + 1] = tostring(it.item_id) end
    parts[#parts + 1] = "|" .. tostring(#Items.main())
    return table.concat(parts, ",")
end

local function waiting(ctx, b)
    local w = st.wait
    if not w then return false end
    if bench_sig(b) ~= w.sig or ctx.now - w.at > CHANGE_TIMEOUT_MS then
        st.wait = nil
        return false
    end
    return true
end

local function sent(ctx, b)
    st.wait = { sig = bench_sig(b), at = ctx.now }
end

local function transfer(ctx, b, from, row, to, label)
    local r, why = core.inventory.transfer(from, row, to)
    if not r then
        ctx.log_once("reforge transfer " .. tostring(why), "Bot: Reforging Bench transfer refused: " .. tostring(why))
        return "fail", label .. " refused: " .. tostring(why)
    end
    sent(ctx, b)
    return "running", label
end

local function remove_output(ctx, b)
    for _, row in ipairs(b.output or {}) do
        if not fits_main(row) then return "fail", "Could not collect the Reforging Bench output: inventory is full." end
        return transfer(ctx, b, "reforge_output", row, "main", "collecting Reforging Bench output: " .. tostring(row.name))
    end
    return nil
end

local function do_reforge(ctx, b)
    local ok, s = pcall(core.town.get_reforge_state)
    if not ok or type(s) ~= "table" or not s.can_reforge then return nil end
    local r, why = core.town.reforge()
    if not r then
        ctx.log_once("reforge " .. tostring(why), "Bot: reforge refused: " .. tostring(why))
        return "fail", "reforge refused: " .. tostring(why)
    end
    sent(ctx, b)
    return "running", "reforging"
end

local function complete_existing_input(ctx, b, list, main)
    local existing, existing_kind, count = nil, nil, 0
    for _, row in ipairs(b.inputs or {}) do
        local kind = reforgable_any(list, row)
        if kind and existing == nil then
            existing, existing_kind = kind.key(row), kind
            count = count + 1
        elseif not kind or kind ~= existing_kind or kind.key(row) ~= existing then
            if not fits_main(row) then return "fail", "Could not clear the Reforging Bench input: inventory is full." end
            return transfer(ctx, b, "reforge_input", row, "main", "removing mismatched item from the Reforging Bench: " .. tostring(row.name))
        else
            count = count + 1
        end
    end
    if existing == nil then return nil end
    if count >= SET_SIZE then
        st.button_since = st.button_since or ctx.now
        if ctx.now - st.button_since > BUTTON_TIMEOUT_MS then return "fail", "the Reforge button stays disabled" end
        return "running", "waiting for the Reforge button"
    end
    st.button_since = nil
    local remaining = SET_SIZE - count
    for _, row in ipairs(main) do
        if existing_kind.reforgable(row) and existing_kind.key(row) == existing then
            remaining = remaining - 1
            if remaining <= 0 then
                return transfer(ctx, b, "main", row, "reforge", "completing Reforging Bench set: " .. tostring(row.name))
            end
        end
    end
    for _, row in ipairs(b.inputs or {}) do
        if not fits_main(row) then return "fail", "Could not clear the Reforging Bench input: inventory is full." end
        return transfer(ctx, b, "reforge_input", row, "main", "removing item from the Reforging Bench input: " .. tostring(row.name))
    end
    return nil
end

local function set_new_input(ctx, b, list, main)
    local available = {}
    for _, row in ipairs(main) do
        local kind = reforgable_any(list, row)
        if kind then
            local key = kind.name .. ":" .. kind.key(row)
            available[key] = (available[key] or 0) + 1
            if available[key] >= SET_SIZE then
                return transfer(ctx, b, "main", row, "reforge", "starting Reforging Bench set: " .. tostring(row.name))
            end
        end
    end
    return nil
end

local function find_bench(ctx)
    local best, bd = nil, math.huge
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "ReforgingBench", max_distance = 400 }) or {}) do
        local path = tostring(e:get_path() or "")
        if path == BENCH_PATH or path:sub(1, #BENCH_PATH + 1) == BENCH_PATH .. "@" then
            local p = ctx.act.position(e)
            local d = p and ctx.move.dist(p, ctx.pos) or math.huge
            if d < bd then best, bd = e, d end
        end
    end
    return best
end

local function close_other_panels(ctx)
    for _, panel in ipairs({ "stash", "guild_stash", "exchange" }) do
        if core.game_ui.is_open(panel) == true then
            if ctx.act.every("reforge_close_" .. panel, 800, ctx.now) then core.game_ui.close(panel) end
            return "running", "closing the " .. panel:gsub("_", " ") .. " panel"
        end
    end
    return nil
end

local function step_bench(ctx, mc)
    local open = core.town.is_reforge_open() == true
    if not open then
        local cr, cn = close_other_panels(ctx)
        if cr then return cr, cn end
        local bench = find_bench(ctx)
        if not bench then return "fail", "Could not find the Reforging Bench. Place one in your hideout." end
        local res, why = ctx.act.interact(ctx, bench, "reforging_bench", { retry_ms = 1500 })
        if res == "fail" then return "fail", "cannot reach the Reforging Bench: " .. tostring(why) end
        return "running", "interacting with the Reforging Bench"
    end
    local cr, cn = close_other_panels(ctx)
    if cr then return cr, cn end
    local b = bench_items()
    if not b then return "running", "reading the Reforging Bench" end
    if waiting(ctx, b) then return "running", "waiting for the Reforging Bench" end
    local list = kinds(mc)
    local main = main_rows()
    local r, note = remove_output(ctx, b)
    if r then return r, note end
    r, note = do_reforge(ctx, b)
    if r then return r, note end
    r, note = complete_existing_input(ctx, b, list, main)
    if r then return r, note end
    r, note = set_new_input(ctx, b, list, main)
    if r then return r, note end
    return nil
end

local function finish(ctx)
    if core.town.is_reforge_open() == true then
        if ctx.act.every("reforge_close", 800, ctx.now) then core.town.close_reforge() end
        return "running", "closing the Reforging Bench"
    end
    return "done"
end

local function inventory_set(mc)
    local list = kinds(mc)
    local available = {}
    for _, row in ipairs(main_rows()) do
        local kind = reforgable_any(list, row)
        if kind then
            local key = kind.name .. ":" .. kind.key(row)
            available[key] = (available[key] or 0) + 1
            if available[key] >= SET_SIZE then return true end
        end
    end
    return false
end

function M.need(ctx)
    if not ctx.area:is_hideout() then return false end
    if st.active then return true end
    local mc = ctx.mcfg(M.id)
    local list = kinds(mc)
    if #list == 0 then return false end
    if inventory_set(mc) then return true end
    local main = main_rows()
    local keep = math.max(0, math.floor(tonumber(mc.keep_at_least) or 0))
    for _, kind in ipairs(list) do
        if target_of(kind, pool_of(kind, main, ctx), keep) then return true end
    end
    return false
end

local function step(ctx, mc)
    if st.phase == "withdraw" then
        local r, note = step_withdraw(ctx, mc)
        if r then return r, note end
        if not st.withdrew and not inventory_set(mc) then return finish(ctx) end
        st.phase = "identify"
    end
    if st.phase == "identify" then
        local r, note = Stash.ensure_identified(ctx)
        if r then return r, note end
        st.phase = "bench"
    end
    if st.phase == "bench" then
        local r, note = step_bench(ctx, mc)
        if r then return r, note end
        st.phase = "finish"
    end
    return finish(ctx)
end

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    local r, note = step(ctx, mc)
    st.active = r == "running"
    return r, note
end

function M.settings(mc, W)
    W.toggle(mc, "waystones", "Waystones", "Up to tier " .. MAX_REFORGE_TIER .. ", only those you never run")
    W.toggle(mc, "tablets", "Tablets", "Only those that fit none of your rules")
    W.number(mc, "keep_at_least", "Keep at least", { min = 0, max = 500, detail = "Of each kind in your stash" })
    require("kit").space(8)
    require("bot.parts").link("Where they are taken from", "Your tabs for waystones and tablets", "stash")
end

return M
