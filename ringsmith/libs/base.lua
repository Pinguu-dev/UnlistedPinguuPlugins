local Recipe = require("recipe")
local Trader = require("trader")

local Base = { offers = {}, search = nil, note = nil, searched = false }

local OPEN_MS, RETRY_MS, READ_MS = 30000, 1500, 500
local SHOWN = 40
local read_at = -math.huge

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function say(kind, text)
    Base.note = { kind = kind, text = text, at = core.get_update_time() }
end

local function query(cheap)
    local q = {
        type = "Mnemonic Ring", status = "securable", sort = { key = "price", dir = "asc" },
        filters = {
            type_filters = { filters = { rarity = { option = "rare" }, ilvl = { min = Recipe.MIN_LEVEL } } },
            misc_filters = { filters = { corrupted = { option = "false" }, fractured_item = { option = "false" }, desecrated = { option = "false" }, crafted = { option = "false" } } },
        },
        stats = { { type = "and", filters = {
            { id = "explicit.stat_2653231923", min = 23 },
            { id = "pseudo.pseudo_number_of_prefix_mods", min = cheap and 1 or 2, max = cheap and 1 or 2 }, { id = "pseudo.pseudo_number_of_suffix_mods", min = 2, max = 2 },
        } } },
    }
    if not cheap then table.insert(q.stats[1].filters, { id = "explicit.stat_1050105434", min = 165 }) end
    return q
end

function Base.start(cheap)
    if Base.search or Trader.run then return end
    Base.note, Base.offers, Base.searched = nil, {}, false
    Base.cheap = cheap
    Base.search = { q = query(cheap), at = core.get_update_time(), text = "Opening the trade market" }
end

function Base.stop()
    Base.search = nil
    if Trader.run then Trader.stop() end
end

local function finish(kind, text)
    Base.search = nil
    if text then say(kind, text) end
end

local function trim(q, why)
    local filter = tostring(why):match("unknown_filter: misc_filters%.([%w_]+)")
    if filter and q.filters.misc_filters.filters[filter] then
        q.filters.misc_filters.filters[filter] = nil
        return true
    end
    local stat = tostring(why):match("unknown_stat: (pseudo%.[%w_]+)")
    for i, f in ipairs(q.stats[1].filters) do
        if stat and f.id == stat then
            table.remove(q.stats[1].filters, i)
            return true
        end
    end
    return false
end

local function run_search(s, now)
    if now - s.at > OPEN_MS then return finish("error", "The market did not answer.") end
    if s.next and now < s.next then return end
    if not Trader.market_open then
        s.next = now + RETRY_MS
        local ok, why = call(core.market.open)
        if not ok and why == "market_disabled" then finish("error", "The market is not available here, go to your hideout.") end
        return
    end
    local st = call(core.market.get_state)
    if type(st) ~= "table" or not st.ready or st.searching or st.loading then return end
    if st.tab ~= "search" then
        s.next = now + RETRY_MS
        call(core.market.select_tab, "search")
        return
    end
    if not s.sent then
        local ok, why = call(core.market.search, s.q)
        if ok then
            s.sent, s.id, s.at = now, st.query_id, now
            s.text = "Searching for bases"
        elseif why == "rate_limited" or why == "request_pending" or why == "searching" then
            s.next, s.at = now + 1000, now
            s.text = "Waiting for the search limit"
        elseif not trim(s.q, why) then
            finish("error", "The search failed: " .. tostring(why))
        end
        return
    end
    if now - s.sent < RETRY_MS then return end
    if (st.loaded or 0) < math.min(SHOWN, st.ids or 0) then
        s.next = now + 700
        if call(core.market.load_more) then s.at = now end
        return
    end
    Base.searched = true
    s.settle = s.settle or now
    if now - s.settle < 1500 then return end
    finish()
end

local function read_offers()
    local out = {}
    for _, l in ipairs(Trader.listings) do
        if l.raw and l.raw.id == Recipe.BASE and l.price then
            local ring = Recipe.read(l.raw)
            if #Recipe.base_faults(ring, Base.cheap and "cheap" or "exact") == 0 then
                out[#out + 1] = { listing = l, ring = ring, worth = Trader.value(l.price), implicit = ring.implicit or 0 }
            end
        end
    end
    table.sort(out, function(a, b)
        local x, y = a.worth or math.huge, b.worth or math.huge
        if x ~= y then return x < y end
        return a.implicit > b.implicit
    end)
    Base.offers = out
end

function Base.buy(offer, cfg)
    if Trader.run or Base.search or not offer.worth then return end
    Trader.clear()
    Trader.reset_spent()
    cfg.max_each, cfg.budget = offer.worth * 1.0005, offer.worth * 1.0005
    offer.listing.status = "pending"
    Trader.toggle(offer.listing)
    Trader.start()
end

function Base.tick(now)
    if Base.search or Base.searched and Trader.market_open then Trader.want_listings() end
    Trader.tick(now)
    if Base.search then run_search(Base.search, now) end
    if (Base.search or Base.searched and not Trader.run) and now - read_at > READ_MS then
        read_at = now
        read_offers()
    end
end

return Base
