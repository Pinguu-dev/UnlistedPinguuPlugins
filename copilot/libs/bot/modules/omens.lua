local Store = require("bot.store")

local OMENS = {
    { id = "Metadata/Items/Currency/OmenOnDeathPreventExpLoss", key = "omen_exp", label = "Keep the omen that prevents experience loss on death" },
    { id = "Metadata/Items/Currency/OmenOnLowLifeFullyHeal", key = "omen_heal", label = "Keep the omen that fully heals at low life" },
    { id = "Metadata/Items/Currency/OmenOnLowLifeRecoverCharges", key = "omen_charges", label = "Keep the omen that refills flask charges at low life" },
}

local M = {
    id = "omens",
    name = "Omens",
    icon = "sparkles",
    scope = "town",
    default_on = false,
    text = "Keeps the chosen Omens in your inventory and switches them on. Takes new ones from your stash.",
    defaults = { enabled = false, omen_exp = false, omen_heal = false, omen_charges = false, tabs = "" },
}

local st = { used = {}, checked = {}, missing = {} }

function M.on_area()
    st = { used = {}, checked = {}, missing = {} }
end

local function enabled(mc)
    local out = {}
    for _, o in ipairs(OMENS) do
        if mc[o.key] then out[#out + 1] = o end
    end
    return out
end

function M.keep(row)
    local mc = Store.module(M.id)
    if not mc or not mc.enabled then return false end
    for _, o in ipairs(enabled(mc)) do
        if row.id == o.id then return true end
    end
    return false
end

local function in_main(id)
    for _, row in ipairs(core.inventory.get_items("main") or {}) do
        if row.id == id then return row end
    end
    return nil
end

local function active(row)
    if row.toggled ~= nil then return row.toggled == true end
    return st.used[tostring(row.item_id or row.id)] == true
end

local function tab_list(mc)
    local out = {}
    for part in string.gmatch(mc.tabs or "", "[^,]+") do
        local n = part:gsub("^%s+", ""):gsub("%s+$", "")
        if n ~= "" then out[#out + 1] = n end
    end
    if #out == 0 then
        for _, t in ipairs(core.stash.get_tabs() or {}) do
            if not t.is_folder and not t.remove_only then out[#out + 1] = t.name end
        end
    end
    return out
end

function M.need(ctx)
    for _, o in ipairs(enabled(ctx.mcfg(M.id))) do
        local row = in_main(o.id)
        if (row and not active(row)) or (not row and not st.missing[o.id]) then return true end
    end
    return false
end

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    for _, o in ipairs(enabled(mc)) do
        local row = in_main(o.id)
        if row and not active(row) then
            if ctx.act.every("omen_use", 800, ctx.now) then
                local r, why = core.inventory.use("main", row)
                if r then
                    st.used[tostring(row.item_id or row.id)] = true
                    ctx.event("switched on " .. tostring(row.name))
                else
                    return "running", "use refused: " .. tostring(why)
                end
            end
            return "running", "switching on " .. tostring(row.name)
        elseif not row and not st.missing[o.id] then
            local open, note = ctx.act.open_stash(ctx)
            if not open then return "running", note end
            for _, tab in ipairs(tab_list(mc)) do
                local ck = o.id .. "|" .. tab
                if not st.checked[ck] then
                    local state = core.stash.get_tab_state(tab)
                    if state and not state.shown then
                        if ctx.act.every("omen_show_" .. tab, 900, ctx.now) then core.stash.show_tab(tab) end
                        return "running", "opening stash tab " .. tab
                    end
                    if state and not state.loaded then
                        if ctx.act.every("omen_load_" .. tab, 1500, ctx.now) then core.stash.load_tab(tab) end
                        return "running", "loading stash tab " .. tab
                    end
                    for _, item in ipairs(core.stash.get_items(tab) or {}) do
                        if item.id == o.id then
                            if core.inventory.find_space(item.w or 1, item.h or 1, "main") == nil then return "fail", "no room for the omen" end
                            if ctx.act.every("omen_withdraw", 700, ctx.now) then
                                local r, why = core.stash.withdraw(item, { tab = tab })
                                if not r then core.log("Bot: omen withdraw refused: " .. tostring(why)) end
                            end
                            return "running", "taking " .. tostring(item.name)
                        end
                    end
                    st.checked[ck] = true
                end
            end
            st.missing[o.id] = true
            ctx.log_once("omen " .. o.id, "Bot: no " .. o.id .. " found in the stash")
        end
    end
    ctx.act.close_panels(ctx.now)
    return "done"
end

function M.settings(mc, W)
    for _, o in ipairs(OMENS) do W.toggle(mc, o.key, o.label) end
    W.text(mc, "tabs", "Omen stash tabs", "Comma separated tab names, empty = every tab")
end

return M
