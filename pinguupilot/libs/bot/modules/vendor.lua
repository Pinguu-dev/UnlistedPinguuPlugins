local Rules = require("bot.rules")
local Items = require("bot.items")

local Stash = require("bot.modules.stash")
local Act = require("bot.act")

local R = Rules.rule

local GEAR = {
    "Body Armour", "Helmet", "Gloves", "Boots", "Belt", "Ring", "Amulet", "Bow", "Crossbow", "Quiver", "Wand", "Staff",
    "Warstaff", "Sceptre", "Focus", "Shield", "Buckler", "Dagger", "Claw", "One Hand Sword", "Two Hand Sword",
    "One Hand Axe", "Two Hand Axe", "One Hand Mace", "Two Hand Mace", "Spear", "Flail", "Talisman",
}

local VENDOR_BLACKLIST = {
    "Metadata/NPC/Four_Act4/KaruiMedicineWomanKingsmarch",
    "Metadata/NPC/League/Expedition/FarrowTown_Sitting_Kingsmarch",
    "Metadata/NPC/League/Expedition/FarrowZigguratEncampment",
}

local M = {
    id = "vendor",
    name = "Vendoring",
    icon = "coins",
    scope = "town",
    order = 0,
    default_on = false,
    text = "Sells items from your inventory that match the vendor rules. Careful: everything that matches is sold.",
    defaults = {
        enabled = false,
        all_tabs = false,
        stash_tabs = "",
        rules = { R(GEAR, {}, { { field = "rarity", op = "<=", value = "rare" }, { field = "identified", op = "==", value = true } }) },
        ignore = { R({}, {}, { { field = "value", op = ">=", value = 60 } }, { all = true }) },
    },
}

local SELL_TRIES = 5

local Lock = require("bot.baglock")
local King = require("bot.king")

local function fresh()
    return { npc_id = nil, skip = {}, tries = {}, wd_tries = {}, wd_skip = {}, eval = {}, stash_done = false, wait = nil, bad_npc = {} }
end

local st = fresh()

local function item_key(row)
    return tostring(row.item_id or (tostring(row.x) .. "_" .. tostring(row.y)))
end

local function sellable(mc, row, from_stash)
    if row.locked_in_place == true or row.class == "QuestItem" or King.keeps(row) then return false end
    if Lock.keeps(Items.base_name(row), row.name) or not from_stash and Lock.is_locked(row) then return false end
    local item = Items.normalize(row, true)
    if item.rarity == "unique" then return false end
    return Rules.decide({ rules = mc.rules, ignore = mc.ignore }, item) == true
end

local function to_sell(mc)
    local out = {}
    for _, row in ipairs(Items.main()) do
        if not st.skip[item_key(row)] and sellable(mc, row) then out[#out + 1] = row end
    end
    return out
end
M.to_sell = to_sell

local function wants_stash(mc)
    return mc.all_tabs == true or (mc.stash_tabs or "") ~= ""
end

local function blacklisted(e)
    local path = tostring(e:get_path() or "")
    for _, p in ipairs(VENDOR_BLACKLIST) do
        if path:find(p, 1, true) then return true end
    end
    return false
end

local function sell_line(e)
    local talks = Act.talks(e)
    if type(talks) ~= "table" then return nil end
    local fallback = nil
    for _, t in ipairs(talks) do
        if t.enabled ~= false then
            if t.category == "BuyItems" then return t end
            if t.category == "SellItems" then fallback = fallback or t end
        end
    end
    return fallback
end

local function find_vendor(ctx)
    local best, bd, bline = nil, math.huge, nil
    for _, e in ipairs(core.object_manager.get_entities({ kind = "npc", max_distance = 400 }) or {}) do
        local id = e:get_id()
        if e:is_targetable() == true and not blacklisted(e) and not st.bad_npc[id] then
            local line = sell_line(e)
            if line then
                local p = ctx.act.position(e)
                local d = p and ctx.move.dist(ctx.pos, p) or math.huge
                if d < bd then best, bd, bline = e, d, line end
            end
        end
    end
    return best, bline
end

local function vendor_entity(ctx)
    if st.npc_id then
        local e = core.object_manager.get_entity(st.npc_id)
        if e and e:is_valid() then return e end
        st.npc_id = nil
    end
    local e, line = find_vendor(ctx)
    if e then
        st.npc_id = e:get_id()
        st.line = line and line.category or "BuyItems"
    end
    return e
end

local function window_open()
    if core.game_ui.is_open("purchase") == true then return true end
    local ok, mode = pcall(core.vendor.get_mode)
    if ok and mode ~= nil then return true end
    return core.game_ui.is_open("sell") == true
end

local function stash_sellable(mc, row)
    local k = item_key(row)
    local v = st.eval[k]
    if v == nil then
        v = sellable(mc, row, true)
        st.eval[k] = v
    end
    return v
end

local function selected_tabs(mc, all)
    local out, seen = {}, {}
    if mc.all_tabs == true then
        for _, t in ipairs(all) do
            if not t.is_folder and t.record ~= nil and t.supported ~= false and t.name and t.name ~= "" then
                seen[t.record] = true
                out[#out + 1] = t
            end
        end
        return out
    end
    for _, n in ipairs(Stash.list_of(mc.stash_tabs)) do
        for _, t in ipairs(Stash.find_tabs(all, n)) do
            if not seen[t.record] then
                seen[t.record] = true
                out[#out + 1] = t
            end
        end
    end
    return out
end

local function withdraw_for_sale(ctx, mc)
    local open, note = ctx.act.open_stash(ctx)
    if not open then return "running", note end
    local all = Stash.stash_tabs()
    if not all then return "running", "reading the stash tabs" end
    local w = st.wait
    if w and w.kind == "withdraw" then
        local still = false
        for _, it in ipairs(core.stash.get_item_rows({ record = w.record }) or {}) do
            if item_key(it) == w.key then still = true break end
        end
        if still and ctx.now - w.at < 1500 then return "running", "taking items to sell" end
        st.wait = nil
    end
    for _, t in ipairs(selected_tabs(mc, all)) do
        local ready, why = Stash.tab_ready(ctx, t, false)
        if ready == false then return "running", why end
        if ready then
            local ok, items = pcall(core.stash.get_items, { record = t.record })
            for _, row in ipairs((ok and type(items) == "table" and items) or {}) do
                local k = item_key(row)
                if not st.wd_skip[k] and stash_sellable(mc, row) then
                    local okF, cell = pcall(core.inventory.find_space, row.w or 1, row.h or 1, "main")
                    if not okF or not cell then return nil end
                    local shown, why2 = Stash.tab_ready(ctx, t, true)
                    if shown == false then return "running", why2 end
                    if shown == nil then break end
                    st.wd_tries[k] = (st.wd_tries[k] or 0) + 1
                    if st.wd_tries[k] > 3 then
                        st.wd_skip[k] = true
                    else
                        local r, why3 = core.stash.withdraw(row, { tab = { record = t.record } })
                        if r then
                            st.wait = { kind = "withdraw", key = k, record = t.record, at = ctx.now }
                            return "running", "taking " .. tostring(row.name) .. " from " .. tostring(t.name) .. " to sell"
                        end
                        st.wd_skip[k] = true
                        ctx.log_once("vendor withdraw " .. tostring(why3), "Bot: withdraw to sell refused: " .. tostring(why3))
                    end
                end
            end
        end
    end
    return nil
end

local function sell_step(ctx, list)
    local w = st.wait
    if w and w.kind == "sell" then
        local still = false
        for _, row in ipairs(Items.main()) do
            if item_key(row) == w.key then still = true break end
        end
        if still and ctx.now - w.at < 1000 then return "running", "selling " .. tostring(w.name) end
        st.wait = nil
    end
    local row = list[1]
    local k = item_key(row)
    st.tries[k] = (st.tries[k] or 0) + 1
    if st.tries[k] > SELL_TRIES then
        st.skip[k] = true
        ctx.event("could not sell " .. tostring(row.name))
        return "running", "skipping " .. tostring(row.name)
    end
    local r, why = core.vendor.sell(row)
    if not r then
        if why == "no_item" or why == "not_main_inventory" then st.skip[k] = true end
        return "running", "sell refused: " .. tostring(why)
    end
    st.wait = { kind = "sell", key = k, name = row.name, at = ctx.now }
    return "running", "selling " .. tostring(row.name)
end

function M.need(ctx)
    local mc = ctx.mcfg(M.id)
    if wants_stash(mc) and not st.stash_done then return true end
    return #to_sell(mc) > 0
end

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    local idr, idn = Stash.ensure_identified(ctx)
    if idr then return idr, idn end
    if wants_stash(mc) and not st.stash_done then
        local r, n = withdraw_for_sale(ctx, mc)
        if r then return r, n end
        st.stash_done = true
        if core.game_ui.is_open("stash") == true then core.game_ui.close_panels() end
    end
    local list = to_sell(mc)
    if #list == 0 then
        ctx.act.close_panels(ctx.now)
        return "done"
    end
    if window_open() then return sell_step(ctx, list) end
    local npc = vendor_entity(ctx)
    if not npc then return "fail", "no NPC found to sell items to" end
    if core.game_ui.is_open("npc_dialog") == true then
        local d = core.npc.get_dialog()
        for _, c in ipairs((d and d.choices) or {}) do
            if c.kind == st.line or (c.kind == nil and tostring(c.text):lower():find("purchase", 1, true)) then
                if ctx.act.every("vendor_choose", 800, ctx.now) then
                    local r, why = core.npc.pick(c.kind or c.index)
                    if not r then
                        local ok2 = core.npc.choose(c.index)
                        if not ok2 then ctx.log_once("vendor pick", "Bot: vendor line refused: " .. tostring(why)) end
                    end
                end
                return "running", "opening the shop of " .. tostring(npc:get_name() or "the vendor")
            end
        end
    end
    local res, why = ctx.act.interact(ctx, npc, "vendor", { retry_ms = 1500 })
    if res == "fail" then
        st.bad_npc[st.npc_id or 0] = true
        st.npc_id = nil
        return "running", "vendor unreachable: " .. tostring(why)
    end
    return "running", "talking to " .. tostring(npc:get_name() or "the vendor") .. " to sell items"
end

function M.settings(mc, W)
    W.toggle(mc, "all_tabs", "Also sell from the whole stash", "Off = only from the tabs you choose")
    require("kit").reveal("vendor_tabs", mc.all_tabs ~= true, function()
        W.tabs(mc, "stash_tabs", "Also sell from these tabs", nil, "Only from my bag")
    end)
end

function M.on_area()
    st = fresh()
end

return M
