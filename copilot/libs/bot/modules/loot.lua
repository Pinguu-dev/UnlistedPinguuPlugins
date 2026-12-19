local Rules = require("bot.rules")
local Items = require("bot.items")
local Move = require("bot.move")

local R = Rules.rule

local M = {
    id = "loot",
    name = "Loot",
    icon = "gem",
    scope = "map",
    text = "Picks up items that match your loot rules, the loot filter or a gold amount.",
    defaults = {
        enabled = true,
        apply_filter = false,
        gold = 300,
        radius = 60,
        min_value = 0,
        overlay = true,
        uniques_all = true,
        rules = {
            R({ "StackableCurrency", "UncutReservationGemStackable", "UncutSkillGemStackable", "UncutSupportGemStackable" }),
            R({ "QuestItem", "Jewel", "MapFragment", "Omen", "PinnacleKeyStackable", "UniqueFragment", "TowerAugmentation",
                "ItemisedSanctum", "VaultKey", "Map", "Breachstone", "BrequelFruit", "Relic", "SanctumSpecialRelic",
                "ExpeditionLogbook", "Expedition2Logbooks" }),
            R({ "Active Skill Gem", "Support Skill Gem", "Meta Skill Gem" }),
            R({}, {}, { { field = "rarity", op = ">=", value = "unique" } }, { all = true }),
        },
        ignore = {},
    },
    priorities = { { key = "looting", label = "Looting", default = 5.0 } },
}

local SCAN_MS = 300
local MAX_TRIES = 8

local st = { list = {}, at = -math.huge, verdict = {}, full = false, memory = {}, used = {} }

function M.on_area()
    st = { list = {}, at = -math.huge, verdict = {}, full = false, memory = {}, used = {} }
end

local function is_gold(row)
    return row and (row.name == "Gold" or tostring(row.id or ""):find("Gold", 1, true) ~= nil)
end

function M.wanted(e, mc)
    local id = e:get_id()
    local v = id and st.verdict[id]
    if v ~= nil then return v.want, v end
    local row = e:get_item()
    if not row then return false end
    local item = Items.normalize(row, true)
    local want, why = false, nil
    if is_gold(row) then
        want = (row.stack or 0) >= (mc.gold or 0)
        why = "gold"
    else
        local ok, rule = Rules.decide({ rules = mc.rules, ignore = mc.ignore }, item)
        if ok then
            want, why = true, "rule: " .. Rules.describe(rule)
        elseif rule ~= "ignore rule" then
            if mc.apply_filter then
                local f = e:get_loot_filter()
                if f and f.shown and not f.hidden then want, why = true, "loot filter" end
            end
            if not want and mc.min_value > 0 and (item.value or 0) >= mc.min_value then want, why = true, "value" end
        end
    end
    local verdict = { want = want, why = why, name = item.name or item.base or "item", item = item }
    if id then st.verdict[id] = verdict end
    return want, verdict
end

local function fits(item)
    if item.class == "StackableCurrency" or is_gold(item.row) then return true end
    return core.inventory.find_space(item.width, item.height, "main") ~= nil
end

function M.visible()
    return st.list
end

function M.propose(ctx, out)
    local mc = ctx.mcfg(M.id)
    if ctx.now - st.at >= SCAN_MS then
        st.at = ctx.now
        local list = core.object_manager.get_entities({ kind = "item", max_distance = mc.radius }) or {}
        local found = {}
        for _, e in ipairs(list) do
            local want, v = M.wanted(e, mc)
            if want then
                local ls = e:get_loot_state()
                if not ls or ls.can_loot ~= false then
                    local p = e:get_position()
                    if p then found[#found + 1] = { id = e:get_id(), x = p.x, y = p.y, name = v.name, why = v.why, value = v.item and v.item.value, item = v.item } end
                end
            end
        end
        st.list = found
        local seen = {}
        for _, f in ipairs(found) do
            seen[f.id] = true
            st.memory[f.id] = f
        end
        for id, f in pairs(st.memory) do
            if not seen[id] and Move.dist(ctx.pos, f) < 25 then st.used[id] = true end
        end
    end
    st.full = false
    for id, f in pairs(st.memory) do
        if not st.used[id] and not ctx.tasks.blacklist["loot:" .. id] then
            if fits(f.item) then
                local far = Move.dist(ctx.pos, f)
                out[#out + 1] = {
                    key = "loot:" .. id, kind = "loot", label = "Loot " .. tostring(f.name) .. " (" .. tostring(f.why) .. ")" .. (far > 80 and " (remembered)" or ""), entity_id = id,
                    cell = { x = f.x, y = f.y }, value = f.value, data = f, collect = true,
                    score = ctx.score(100, ctx.priority("looting"), far),
                }
            else
                st.full = true
            end
        end
    end
end

function M.inventory_full()
    return st.full
end

function M.run(task, ctx)
    local e = core.object_manager.get_entity(task.entity_id)
    if not e or e:get_kind() ~= "item" then
        if not e and task.data and Move.dist(ctx.pos, task.data) > 20 then
            local res, why = Move.to(ctx, task.data, task.key .. ":back", { near = 12 })
            if res == "fail" then
                st.used[task.entity_id] = true
                return "fail", why
            end
            return "running", "walking back to " .. tostring(task.data.name)
        end
        st.used[task.entity_id] = true
        if task.state.tries and task.state.tries > 0 then ctx.bot.note_loot(task.value) end
        return "done", "picked up"
    end
    task.state.tries = task.state.tries or 0
    local res, why = ctx.act.pickup(ctx, e, task.key)
    if res == "sent" then
        task.state.tries = task.state.tries + 1
        if task.state.tries > MAX_TRIES then
            st.used[task.entity_id] = true
            return "fail", "could not pick it up"
        end
    end
    if res == "fail" then return "fail", why end
    return "running", res
end

return M
