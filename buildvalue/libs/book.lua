local Gear = require("gear")
local Appraiser = require("appraiser")

local FORMAT = 2
local FRESH_S = 86400
local KEEP_S, KEEP_MAX = 7 * 86400, 80
local HISTORY = 30
local NOTE_MS = 9000

local Book = { items = {}, total = 0, tiers = { same = 0, close = 0, rough = 0 }, priced = 0, missing = 0, todo = {}, popped = {} }

local store, save = nil, nil
local dirty = true

local function price_of(it)
    return it.listed or store.prices[it.sig]
end

function Book.price(it)
    return price_of(it)
end

local function count()
    local total, priced, missing = 0, 0, 0
    Book.checked = false
    local tiers, todo = { same = 0, close = 0, rough = 0 }, {}
    local now = os.time()
    for _, it in ipairs(Book.items) do
        local p = price_of(it)
        if p and p.chaos then
            total += p.chaos
            priced += 1
            tiers[p.tier] += 1
        elseif p then
            missing += 1
        end
        if p and not it.listed then Book.checked = true end
        if not p or now - p.at > FRESH_S then todo[#todo + 1] = it end
    end
    Book.total, Book.priced, Book.missing, Book.tiers, Book.todo = total, priced, missing, tiers, todo
    local ranked = {}
    for _, it in ipairs(Book.items) do
        local p = price_of(it)
        if p and p.chaos then ranked[#ranked + 1] = { item = it, chaos = p.chaos, tier = p.tier } end
    end
    table.sort(ranked, function(a, b) return a.chaos > b.chaos end)
    Book.ranked = ranked
end

local function prune()
    local now, list = os.time(), {}
    for sig, p in pairs(store.prices) do list[#list + 1] = { sig = sig, at = p.at } end
    table.sort(list, function(a, b) return a.at > b.at end)
    for i, e in ipairs(list) do
        if i > KEEP_MAX or now - e.at > KEEP_S then store.prices[e.sig] = nil end
    end
end

function Book.setup(data, on_save)
    store, save = data, on_save
    if store.format ~= FORMAT then store.format, store.prices, store.history = FORMAT, {}, {} end
    prune()
    count()
end

function Book.mark()
    dirty = true
end

function Book.refresh()
    if not dirty then return end
    dirty = false
    local items, why = Gear.read()
    Book.error = not items and tostring(why) or nil
    if not items then
        dirty = true
        return
    end
    Book.items = items
    count()
end

function Book.recount()
    count()
end

function Book.say(kind, text)
    Book.note = { kind = kind, text = text, at = core.get_update_time() }
end

function Book.current_note()
    local n = Book.note
    return n and core.get_update_time() - n.at < NOTE_MS and n or nil
end

function Book.last()
    return store.history[#store.history - (Book.recorded and 1 or 0)]
end

local function on_price(it, price)
    price.at = os.time()
    store.prices[it.sig] = price
    Book.popped[it.sig] = core.get_update_time()
    count()
    save()
end

function Book.start(items)
    local full = items == nil
    local list = items or #Book.todo > 0 and Book.todo or nil
    if not list then
        list = {}
        for _, it in ipairs(Book.items) do
            if not it.listed then list[#list + 1] = it end
        end
    end
    Book.note = nil
    Appraiser.start(list, on_price, function(kind, text)
        Book.say(kind, text)
        if full and kind == "success" and Book.total > 0 then
            store.history[#store.history + 1] = { at = os.time(), total = Book.total }
            while #store.history > HISTORY do table.remove(store.history, 1) end
            Book.recorded = true
        end
        save()
        core.log("Build Value: " .. text)
    end)
end

function Book.show(it)
    local p = price_of(it)
    Book.note = nil
    Appraiser.show(it, p and p.level, Book.say)
end

return Book
