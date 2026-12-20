local M = {
    id = "hideout",
    name = "Hideout NPCs",
    icon = "message-circle",
    scope = "town",
    text = "Clicks through open NPC dialogues, talks to NPCs that offer a quest and can buy waystones from Doryani.",
    defaults = { enabled = true, continue_dialogs = true, start_quests = false, buy_waystones = false },
}

local DORYANI = "Metadata/NPC/Hideout/Doryani"
local st = { talked = {}, waystones = false, bought = 0, buy_tries = 0, shop_tries = 0 }

function M.on_area()
    st = { talked = {}, waystones = false, bought = 0, buy_tries = 0, shop_tries = 0 }
end

local function continue_choice()
    local d = core.npc.get_dialog()
    for _, c in ipairs((d and d.choices) or {}) do
        if c.kind == "Continue" and c.enabled ~= false then return c end
    end
    return nil
end

local function quest_npc(ctx)
    local best, bd = nil, math.huge
    for _, e in ipairs(core.object_manager.get_entities({ kind = "npc", max_distance = 250 }) or {}) do
        local id = e:get_id()
        local n = e:get_npc()
        if id and n and n.has_quest and e:is_targetable() == true and (st.talked[id] or 0) < 3 then
            local p = e:get_position()
            local d = p and ctx.move.dist(ctx.pos, p) or math.huge
            if d < bd then best, bd = e, d end
        end
    end
    return best
end

local function affordable(row, gold)
    local price = row.price
    if type(price) ~= "table" or #price == 0 then return false end
    for _, p in ipairs(price) do
        if not tostring(p.name or p.id or ""):find("Gold", 1, true) then return false end
        if (tonumber(p.amount) or math.huge) > gold then return false end
    end
    return true
end

function M.need(ctx)
    if not ctx.area:is_hideout() then return false end
    local mc = ctx.mcfg(M.id)
    if mc.continue_dialogs ~= false and continue_choice() then return true end
    if mc.start_quests and quest_npc(ctx) then return true end
    if mc.buy_waystones and not st.waystones then return true end
    return false
end

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    if mc.continue_dialogs ~= false and continue_choice() then
        if ctx.act.every("hideout_continue", 500, ctx.now) then core.npc.pick("Continue") end
        return "running", "continuing the dialogue"
    end
    if mc.start_quests then
        local npc = quest_npc(ctx)
        if npc then
            local res = ctx.act.interact(ctx, npc, "quest_npc:" .. npc:get_id(), { retry_ms = 1500 })
            if res == "sent" then st.talked[npc:get_id()] = (st.talked[npc:get_id()] or 0) + 1 end
            return "running", "talking to " .. tostring(npc:get_name())
        end
    end
    if mc.buy_waystones and not st.waystones then
        if core.game_ui.is_open("purchase") == true and core.vendor.get_mode() == "buy" then
            local gold = tonumber(core.town.get_gold()) or 0
            for _, row in ipairs(core.inventory.get_items("vendor") or {}) do
                if (row.class == "Map" or row.class_name == "Waystones") and affordable(row, gold) and st.buy_tries < 40 then
                    if ctx.act.every("hideout_buy", 600, ctx.now) then
                        st.buy_tries = st.buy_tries + 1
                        local r, why = core.vendor.buy(row)
                        if r then
                            st.bought = st.bought + 1
                            ctx.event("bought " .. tostring(row.name))
                        else
                            core.log("Bot: waystone buy refused: " .. tostring(why))
                        end
                    end
                    return "running", "buying waystones"
                end
            end
            st.waystones = true
            ctx.act.close_panels(ctx.now)
            return "running", "bought " .. st.bought .. " waystones"
        end
        local d = core.npc.get_dialog()
        if d then
            for _, c in ipairs(d.choices or {}) do
                if (c.kind == "BuyItems" or tostring(c.text):lower():find("buy", 1, true)) and ctx.act.every("hideout_buyopen", 800, ctx.now) then
                    core.npc.pick(c.index)
                    return "running", "opening the shop"
                end
            end
        end
        local npc = core.npc.find(DORYANI)
        if not npc then
            st.waystones = true
            return "running", "Doryani is not here"
        end
        local res, why = ctx.act.interact(ctx, npc, "doryani_shop", { retry_ms = 1500 })
        if res == "sent" then st.shop_tries = st.shop_tries + 1 end
        if res == "fail" or st.shop_tries > 6 then
            st.waystones = true
            return "running", "could not open Doryani's shop (" .. tostring(why or res) .. ")"
        end
        return "running", "walking to Doryani"
    end
    return "done"
end

function M.settings(mc, W)
    W.toggle(mc, "continue_dialogs", "Click through NPC dialogues")
    W.toggle(mc, "start_quests", "Talk to NPCs that offer a quest")
    W.toggle(mc, "buy_waystones", "Buy waystones from Doryani", "Buys every waystone Doryani sells for gold")
end

return M
