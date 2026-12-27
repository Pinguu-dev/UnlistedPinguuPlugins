local Rules = require("rules")

local Prices = { rev = 0, waiting = 0 }

local DIVINE = "Metadata/Items/Currency/CurrencyModValues"
local PER_TICK = 4
local RETRY_MS = 4000
local TRIES = 3
local GEAR = { "gear", "jewel", "flask", "relic", "waystone", "tablet" }

local known, queue, queued = {}, {}, {}
local divine, divine_at = nil, -math.huge

local function key_of(row)
    return tostring(row.id) .. "|" .. tostring(row.unique_name or "")
end

local function has_price(row)
    if row.rarity == "unique" then return row.unique_name ~= nil and row.unique_name ~= "" end
    for _, id in ipairs(GEAR) do
        if Rules.category(id).match(row) then return false end
    end
    return row.class ~= "QuestItem"
end

local function ask(item)
    local ok, r = pcall(core.economy.get_price, item)
    return ok and type(r) == "table" and tonumber(r.chaos) or nil
end

function Prices.divine(row)
    local key = key_of(row)
    local v = known[key]
    if v == nil then
        if not has_price(row) then
            known[key] = 0
        elseif not queued[key] then
            queued[key] = true
            queue[#queue + 1] = { key = key, row = row, tries = 0, at = 0 }
            Prices.waiting = #queue
        end
        return 0
    end
    return divine and v * (row.stack or 1) / divine or 0
end

function Prices.tick(now)
    if not divine then
        if #queue == 0 or now - divine_at < RETRY_MS then return end
        divine_at = now
        divine = ask(DIVINE)
        if not divine then return end
    end
    for _ = 1, math.min(PER_TICK, #queue) do
        local q = table.remove(queue, 1)
        if now < q.at then
            queue[#queue + 1] = q
        else
            local v = ask(q.row)
            q.tries += 1
            if v or q.tries >= TRIES then
                known[q.key], queued[q.key] = v or 0, nil
                if v then Prices.rev += 1 end
            else
                q.at = now + RETRY_MS
                queue[#queue + 1] = q
            end
        end
    end
    Prices.waiting = #queue
end

function Prices.text(v)
    if v >= 100 then return string.format("%.0f div", v) end
    if v >= 1 then return string.format("%.1f div", v) end
    if v <= 0 or not divine then return "" end
    local chaos = v * divine
    if chaos >= 0.95 then return string.format("%.0f chaos", chaos) end
    return "< 1 chaos"
end

return Prices
