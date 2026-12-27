local Coins = require("coins")
local Goods = require("goods")

local OPEN_MS, OPEN_RETRY_MS = 30000, 3000
local GAP_MS = 2600
local RESULT_MS = 12000
local SETTLE_MS = 400
local LIMIT_MS = 90000
local ENOUGH, FEW, SAMPLE, READ = 5, 3, 5, 10
local JUNK = 0.4
local KEEP_MS = 1800000

local Pricer = { prices = {}, job = nil }
local answers = {}

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function median(list)
    local n = #list
    return n % 2 == 1 and list[(n + 1) // 2] or (list[n // 2] + list[n // 2 + 1]) / 2
end

local function judge(rows, name)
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
    return median(cheap), #list, list[1]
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
    Pricer.job = { queue = queue, total = #queue, done = 0, at = core.get_update_time(), next_at = 0, stage = 1, search = 1, undercut = undercut, on_price = on_price, on_done = on_done, text = "Opening the market" }
end

local function finish(kind, text)
    local job = Pricer.job
    Pricer.job = nil
    if job.opened then call(core.game_ui.close_panels) end
    job.on_done(kind, text)
end

function Pricer.forget()
    table.clear(Pricer.prices)
    table.clear(answers)
end

function Pricer.stop()
    if Pricer.job then finish("info", "Stopped. " .. Pricer.job.done .. " of " .. Pricer.job.total .. " priced.") end
end

local function settle(job, price)
    local g = table.remove(job.queue, 1)
    Pricer.prices[g.sig] = price
    job.done += 1
    job.plan, job.stage, job.search, job.best, job.solid, job.cap, job.loose, job.refused = nil, 1, 1, nil, nil, nil, nil, nil
    job.on_price(g.sig, price)
end

local function key_of(q, loose)
    local parts = { q.type, tostring(q.name or loose) }
    for group, body in pairs(q.filters) do
        for id, f in pairs(body.filters) do parts[#parts + 1] = group .. id .. tostring(f.option) .. tostring(f.min) end
    end
    for _, group in ipairs(q.stats or {}) do
        for _, f in ipairs(group.filters) do parts[#parts + 1] = f.id .. ":" .. tostring(f.min) .. ":" .. tostring(f.max) .. group.type .. tostring(group.min) end
    end
    table.sort(parts)
    return table.concat(parts, "|")
end

local function conclude(job, solid)
    local best = job.best
    if not best then return settle(job, { conf = "none", why = job.refused and "The market does not know this item" or "Nobody sells one like it" }) end
    local chaos, what = best.chaos, best.what
    if job.cap and job.cap < chaos then chaos, what = job.cap, "a better one is cheaper" end
    local amount, code = Coins.nice(chaos * (1 - job.undercut / 100))
    settle(job, {
        amount = amount, code = code, count = best.count, low = best.low,
        conf = solid and best.exact and best.count >= ENOUGH and "sure" or "rough",
        why = best.count .. (best.count >= READ and "+" or "") .. " offers, " .. what,
    })
end

local function take(job, answer)
    local stage = job.plan[job.stage]
    local chaos, count = answer.chaos, answer.count
    if chaos then
        local solid = count >= (stage.all and FEW or ENOUGH)
        if stage.exact and not solid then job.cap = answer.low end
        local best = job.best
        if not best or solid and (not job.solid or chaos > best.chaos) then
            job.best = { chaos = chaos, count = count, low = answer.low, what = stage.what, exact = stage.exact }
        end
        job.solid = job.solid or solid
    end
    job.search += 1
    if job.search <= #stage.searches then return end
    job.search, job.stage = 1, job.stage + 1
    if job.solid or job.stage > #job.plan then conclude(job, job.solid) end
end

local function read(job)
    local rows = call(core.market.results, READ)
    local chaos, count, low = judge(type(rows) == "table" and rows or {}, job.loose and job.queue[1].row.unique_name or nil)
    local answer = { chaos = chaos, count = count, low = low, at = core.get_update_time() }
    job.sent = nil
    answers[job.key] = answer
    take(job, answer)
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
        if not st.searching and not st.loading and (loaded or age > RESULT_MS) then return read(job) end
        if age > RESULT_MS then
            job.sent = nil
            settle(job, { conf = "none", why = "The market did not answer" })
        end
        return
    end
    if st.searching or st.loading then return end
    local g = job.queue[1]
    job.plan = job.plan or Goods.plan(g.row)
    local stage = job.plan[job.stage]
    job.text = "Comparing " .. Goods.name(g.row) .. ", " .. stage.what
    local q = stage.searches[job.search]
    if job.loose then q.term, q.name = g.row.unique_name, nil end
    local key = key_of(q, job.loose and g.row.unique_name)
    local known = answers[key]
    if known and now - known.at < KEEP_MS then return take(job, known) end
    if now < job.next_at then return end
    local ok, why = call(core.market.search, q)
    if ok then
        job.sent, job.next_at, job.limited = now, now + GAP_MS, nil
        job.key = key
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
    job.refused = true
    take(job, { count = 0 })
end

return Pricer
