local V = require("vault")
local Money = require("money")

local ANGE = "Metadata/NPC/Hideout/Ange"
local SEARCH = 400
local FIND_MS, SHOP_MS = 1500, 2000
local LIFT_MIN, LIFT_MAX, LIFT_GAP = 150, 320, 50
local BAG_FULL = 30

local Stations = {
    list = {
        { key = "stash", label = "Stash", icon = "gem" },
        { key = "device", label = "Map Device", icon = "map" },
        { key = "shop", label = "Ange", icon = "store" },
    },
    of = {},
}
for _, s in ipairs(Stations.list) do Stations.of[s.key] = s end

local found_at, shop_at = -math.huge, -math.huge
local first_total = nil
local earned, on_sale, sales = 0, nil, 0

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function nearest(part, me)
    local best, near = nil, math.huge
    for _, e in ipairs(call(core.object_manager.get_entities, { path_contains = part, max_distance = SEARCH }) or {}) do
        if not tostring(call(e.get_path, e)):find("Guild", 1, true) and call(e.is_targetable, e) ~= false then
            local d = me and call(e.distance, e, me) or 0
            if d < near then best, near = e, d end
        end
    end
    return best
end

function Stations.entity(key)
    local me = call(core.object_manager.get_local_player)
    if key == "shop" then return call(core.npc.find, ANGE, { max_distance = SEARCH }) end
    return nearest(key == "stash" and "Stash" or "MapDevice", me)
end

local function locate(now)
    if now - found_at < FIND_MS then return end
    found_at = now
    for _, s in ipairs(Stations.list) do
        local e = Stations.entity(s.key)
        local ground = e and (call(e.get_ground_position, e) or call(e.get_world_position, e))
        local cell = e and call(e.get_position, e)
        if ground and cell then
            local middle = call(e.get_world_position, e)
            local height = middle and (ground.z - middle.z) * 2 or 0
            if not s.at then s.born = now end
            s.at = { x = ground.x, y = ground.y, z = ground.z }
            s.cell = { x = cell.x, y = cell.y }
            s.lift = math.clamp(height + LIFT_GAP, LIFT_MIN, LIFT_MAX)
        else
            s.at, s.cell, s.born = nil, nil, nil
        end
    end
end

local function read_shop(now)
    if now - shop_at < SHOP_MS then return end
    shop_at = now
    local list = call(core.merchant.earnings)
    if type(list) == "table" then
        earned, sales = 0, 0
        for _, e in ipairs(list) do
            if (e.amount or 0) > 0 then
                local p = call(core.economy.get_price, e.id or "")
                sales += 1
                if type(p) == "table" and p.chaos then earned += p.chaos * e.amount end
            end
        end
    end
    local tabs = call(core.merchant.tabs)
    if type(tabs) == "table" then
        local n, known = 0, false
        for _, t in ipairs(tabs) do
            if t.kind == "shop" and t.items then n, known = n + t.items, true end
        end
        if known then on_sale = n end
    end
end

local function plural(n, word)
    return n .. " " .. word .. (n == 1 and "" or "s")
end

local function describe()
    local stash, device, shop = Stations.of.stash, Stations.of.device, Stations.of.shop
    if V.ready then
        if V.missing == 0 then first_total = first_total or V.total end
        local day = V.missing == 0 and V.since_yesterday() or nil
        local change = day or first_total and V.total - first_total or 0
        stash.value = Money.text(V.total)
        if V.bag >= BAG_FULL then
            stash.text, stash.task = V.bag .. " items to put away", "Empty your bag"
        elseif V.missing > 0 then
            stash.text, stash.task = "Open it once to count all", nil
        else
            stash.text, stash.task = math.abs(change) > (Money.exalted or 0) * 0.5 and Money.signed(change) .. (day and " since yesterday" or " this session") or "Your vault", nil
        end
        stash.good = stash.task == nil and change > 0
        local m = V.maps
        device.value = m.ready > 0 and plural(m.ready, "map") or "No maps"
        device.text = m.ready > 0 and "Ready, best is tier " .. m.best or m.plain > 0 and plural(m.plain, "waystone") .. " to roll" or "You need waystones"
        device.task = m.ready > 0 and "Run your next map" or nil
        device.idle = m.ready == 0
    else
        stash.value, stash.text, stash.task = "...", V.problem or "Counting", nil
        device.value, device.text, device.task, device.idle = "...", "Counting", nil, true
    end
    if sales > 0 then
        shop.value = earned > 0 and Money.divine and Money.text(earned) or "Earnings"
        shop.text, shop.task, shop.idle = "waiting for you", "Collect your sales", false
    else
        shop.value = on_sale and on_sale .. " for sale" or "Your shop"
        shop.text, shop.task, shop.idle = "Nothing to collect", nil, true
    end
end

function Stations.next_task()
    for _, key in ipairs({ "stash", "shop", "device" }) do
        local s = Stations.of[key]
        if s.at and s.task and s.on ~= false then return s end
    end
    return nil
end

function Stations.tick(now)
    locate(now)
    V.tick(now, false)
    read_shop(now)
    describe()
end

function Stations.left()
    found_at = -math.huge
    for _, s in ipairs(Stations.list) do s.at, s.cell, s.born = nil, nil, nil end
end

return Stations
