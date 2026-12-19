local Rules = require("bot.rules")
local Items = require("bot.items")

local Stash = require("bot.modules.stash")

local R = Rules.rule

local GEAR = {
    "Body Armour", "Helmet", "Gloves", "Boots", "Belt", "Ring", "Amulet", "Bow", "Crossbow", "Quiver", "Wand", "Staff",
    "Warstaff", "Sceptre", "Focus", "Shield", "Buckler", "Dagger", "Claw", "One Hand Sword", "Two Hand Sword",
    "One Hand Axe", "Two Hand Axe", "One Hand Mace", "Two Hand Mace", "Spear", "Flail", "Talisman",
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
        rules = { R(GEAR, {}, { { field = "rarity", op = "<=", value = "rare" }, { field = "identified", op = "==", value = true } }) },
        ignore = { R({}, {}, { { field = "value", op = ">=", value = 0.2 } }, { all = true }) },
    },
}

local st = { npc = nil, skip = {}, tries = {} }

local function to_sell(mc)
    local out = {}
    for _, row in ipairs(Items.main()) do
        local item = Items.normalize(row, true)
        local k = tostring(row.item_id or (row.x .. "_" .. row.y))
        if not st.skip[k] and row.locked_in_place ~= true and row.class ~= "QuestItem" and item.rarity ~= "unique" and Rules.decide({ rules = mc.rules, ignore = mc.ignore }, item) then out[#out + 1] = row end
    end
    return out
end
M.to_sell = to_sell

local function find_vendor()
    for _, e in ipairs(core.object_manager.get_entities({ kind = "npc", max_distance = 250 }) or {}) do
        local n = e:get_npc()
        if n and n.friendly ~= false then
            local talks = core.npc.get_talks(n.id)
            for _, t in ipairs(talks or {}) do
                if t.category == "SellItems" then return e, t end
            end
        end
    end
    return nil
end

function M.need(ctx)
    return #to_sell(ctx.mcfg(M.id)) > 0
end

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    if ctx.act.every("vendor_identify", 300, ctx.now) and Stash.identify_one(ctx.mcfg("stash")) then return "running", "identifying" end
    local list = to_sell(mc)
    if #list == 0 then
        ctx.act.close_panels(ctx.now)
        return "done"
    end
    if core.game_ui.is_open("sell") == true then
        if ctx.act.every("vendor_sell", 250, ctx.now) then
            local row = list[1]
            local k = tostring(row.item_id or (row.x .. "_" .. row.y))
            st.tries[k] = (st.tries[k] or 0) + 1
            if st.tries[k] > 5 then st.skip[k] = true end
            local r, why = core.vendor.sell(row)
            if not r then return "running", "sell refused: " .. tostring(why) end
        end
        return "running", "selling " .. tostring(list[1].name)
    end
    if core.game_ui.is_open("npc_dialog") == true then
        local d = core.npc.get_dialog()
        for _, c in ipairs((d and d.choices) or {}) do
            if tostring(c.text):lower():find("sell", 1, true) and ctx.act.every("vendor_choose", 800, ctx.now) then
                core.npc.choose(c.index)
                return "running", "opening the sell window"
            end
        end
    end
    if not st.npc then st.npc = find_vendor() end
    if not st.npc then return "fail", "no vendor in this area" end
    local res, why = ctx.act.interact(ctx, st.npc, "vendor", { retry_ms = 1500 })
    if res == "fail" then
        st.npc = nil
        return "fail", why
    end
    return "running", "walking to the vendor"
end

function M.on_area()
    st = { npc = nil, skip = {}, tries = {} }
end

return M
