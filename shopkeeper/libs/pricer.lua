local Coins = require("coins")
local Goods = require("goods")

local OPEN_MS, OPEN_RETRY_MS = 30000, 3000
local GAP_MS = 2600
local RESULT_MS = 12000
local SETTLE_MS = 400
local LIMIT_MS = 90000
local ENOUGH, SAMPLE, READ = 5, 5, 10
local JUNK = 0.4

local Pricer = { prices = {}, job = nil }

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function median(list)
    local n = #list
    return n % 2 == 1 and list[(n + 1) // 2] or (list[n // 2] + list[n // 2 + 1]) / 2
end

local function judge(rows, undercut, name)
    local list = {}
    for _, r in ipairs(rows) do
        local p = r.price
        local v = p and not r.gone and (not name or r.item and r.item.unique_name == name) and Coins.worth(tonumber(p.amount), p.currency)
        if v then list[#list + 1] = v end
    end
    if #list == 0 then return nil, 0 end
    table.sort(list)
    local typical = median(list)
    while #list > 2 and list[1] < typical * JUNK do table.remove(list, 1) end
    local cheap = {}
    for i = 1, math.min(SAMPLE, #list) do cheap[i] = list[i] end
    return median(cheap) * (1 - undercut / 100), #list, list[1]
end

function Pricer.start(rows, undercut, on_price, on_done)
    if Pricer.job then return end
    local queue, seen = {}, {}
    for _, g in ipairs(rows) do
        if not seen[g.sig] then
            seen[g.sig] = true
            queue[#queue + 1] = g
        end
    end
    Pricer.job = { queue = queue, total = #queue, done = 0, at = core.get_update_time(), next_at = 0, step = 1, undercut = undercut, on_price = on_price, on_done = on_done, text = "Opening the market" }
end

local function finish(kind, text)
    local job = Pricer.job
    Pricer.job = nil
    if job.opened then call(core.game_ui.close_panels) end
    job.on_done(kind, text)
end

function Pricer.stop()
    if Pricer.job then finish("info", "Stopped. " .. Pricer.job.done .. " of " .. Pricer.job.total .. " priced.") end
end

local function settle(job, price)
    local g = table.remove(job.queue, 1)
    Pricer.prices[g.sig] = price
    job.done += 1
    job.step, job.best, job.loose = 1, nil, nil
    job.on_price(g.sig, price)
end

local function read(job, st)
    local rows = call(core.market.results, READ)
    local chaos, count, low = judge(type(rows) == "table" and rows or {}, job.undercut, job.loose and job.queue[1].row.unique_name or nil)
    local total = tonumber(st.ids) or type(st.ids) == "table" and #st.ids or count
    job.sent = nil
    if chaos and (not job.best or count > job.best.count) then
        local amount, code = Coins.nice(chaos)
        job.best = { amount = amount, code = code, count = count, low = low, exact = job.exact, what = job.what, total = total }
    end
    if count < ENOUGH and job.step < Goods.STEPS and not job.last then
        job.step += 1
        return
    end
    local best = job.best
    if not best then return settle(job, { conf = "none", why = "Nobody sells one like it" }) end
    best.conf = best.exact and best.count >= ENOUGH and "sure" or "rough"
    best.why = best.count .. (best.count >= READ and "+" or "") .. " offers, " .. best.what
    settle(job, best)
end

function Pricer.tick(now)
    local job = Pricer.job
    if not job then return end
    if #job.queue == 0 then return finish("success", job.done .. (job.done == 1 and " item priced." or " items priced.")) end
    if not Coins.ready() then
        job.text = "Waiting for currency rates"
        if now - job.at > OPEN_MS then finish("error", "The currency rates did not load.") end
        return
    end
    local st = call(core.market.get_state)
    if type(st) ~= "table" then return end
    if not st.open then
        if job.ready then return finish("warning", "The market was closed. " .. job.done .. " of " .. job.total .. " priced.") end
        if now - job.at > OPEN_MS then return finish("error", "The market did not open.") end
        if not job.tried or now - job.tried > OPEN_RETRY_MS then
            job.tried, job.opened = now, true
            local ok, why = call(core.market.open)
            if not ok and why == "market_disabled" then finish("error", "The market is not available here.") end
        end
        return
    end
    if not st.ready then
        job.text = "The market is loading its lists"
        if now - job.at > OPEN_MS * 2 then finish("error", "The market lists did not load.") end
        return
    end
    job.ready = true
    if st.tab ~= "search" then
        if not job.tabbed or now - job.tabbed > OPEN_RETRY_MS then
            job.tabbed = now
            call(core.market.select_tab, "search")
        end
        return
    end
    if job.sent then
        local age = now - job.sent
        if age < SETTLE_MS then return end
        local loaded = (tonumber(st.loaded) or 0) > 0 or (tonumber(st.ids) or 0) == 0
        if not st.searching and not st.loading and (loaded or age > RESULT_MS) then return read(job, st) end
        if age > RESULT_MS then
            job.sent = nil
            settle(job, { conf = "none", why = "The market did not answer" })
        end
        return
    end
    if now < job.next_at or st.searching or st.loading then return end
    local g = job.queue[1]
    job.text = "Looking up " .. Goods.name(g.row)
    local q, exact, what, last = Goods.query(g.row, job.step, job.loose)
    local ok, why = call(core.market.search, q)
    if ok then
        job.sent, job.next_at, job.limited = now, now + GAP_MS, nil
        job.exact, job.what, job.last = exact, what, last
        return
    end
    if why == "rate_limited" or why == "request_pending" or why == "searching" or why == "not_ready" then
        job.limited = job.limited or now
        job.text = "The market asks for a short break"
        job.next_at = now + GAP_MS
        if now - job.limited > LIMIT_MS then finish("error", "The market stopped answering. " .. job.done .. " of " .. job.total .. " priced.") end
        return
    end
    if tostring(why):find("^form_mismatch") and g.row.rarity == "unique" and not job.loose then
        job.loose, job.next_at = true, now + GAP_MS
        return
    end
    core.log_warning("Shopkeeper: search refused: " .. tostring(why))
    job.next_at = now + GAP_MS
    settle(job, { conf = "none", why = "The market does not know this item" })
end

return Pricer
