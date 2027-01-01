local Coins = require("coins")
local Match = require("match")
local Pace = require("pace")

local OPEN_MS, OPEN_RETRY_MS = 30000, 3000
local GAP_MS, SETTLE_MS, RESULT_MS, LIMIT_MS = 2600, 400, 12000, 90000
local PAGE, PAGE_MS, KEEP_OFFERS = 10, 900, 5
local CLOSE = 0.8
local LOG_MAX = 600

local Appraiser = { job = nil }

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

function Appraiser.start(items, on_price, on_done)
    if Appraiser.job then return end
    local queue, seen = {}, {}
    for _, it in ipairs(items) do
        if not seen[it.sig] then
            seen[it.sig] = true
            queue[#queue + 1] = it
        end
    end
    if #queue == 0 then return end
    Appraiser.job = { queue = queue, total = #queue, done = 0, log = {}, at = core.get_update_time(), next_at = 0, on_price = on_price, on_done = on_done, text = "Opening the market" }
end

function Appraiser.show(item, level, on_done)
    if Appraiser.job then return end
    Appraiser.job = { queue = { item }, total = 1, done = 0, log = {}, at = core.get_update_time(), next_at = 0, show = level or 0, on_done = on_done, text = "Opening the market" }
end

local function finish(kind, text)
    local job = Appraiser.job
    Appraiser.job = nil
    if job.opened and not job.show then call(core.game_ui.close_panels) end
    if #job.log > 0 then call(core.storage.export_file, "last_run.txt", table.concat(job.log, "\n") .. "\n" .. text) end
    job.on_done(kind, text)
end

function Appraiser.stop()
    local job = Appraiser.job
    if job then finish("info", "Stopped. " .. job.done .. " of " .. job.total .. " checked.") end
end

local function record(job, text)
    if #job.log < LOG_MAX then job.log[#job.log + 1] = text end
end

local function next_item(job, price)
    local it = table.remove(job.queue, 1)
    job.done += 1
    record(job, string.format("= %s: %s chaos, %s, level %s, %s", it.name, tostring(price.chaos), tostring(price.tier), tostring(price.level), tostring(price.what)))
    job.quest, job.offers, job.ids, job.refused, job.pages, job.steps, job.other = nil, nil, nil, nil, nil, nil, nil
    job.on_price(it, price)
end

local function market_price(row)
    if row.rarity ~= "unique" then return nil end
    local p = call(core.economy.get_price, row)
    return type(p) == "table" and p.chaos and p.chaos > 0 and p.chaos or nil
end

local function conclude(job)
    local it, quest = job.queue[1], job.quest
    local v = Match.verdict(quest, job.offers)
    local known = market_price(it.row)
    if not v then
        if known then return next_item(job, { chaos = known, tier = "rough", count = 0, offers = {}, what = "price list" }) end
        return next_item(job, { none = true, offers = {}, what = job.refused and "The market does not know this item" or "Nobody sells anything like it" })
    end
    table.sort(job.offers, function(a, b)
        if a.has ~= b.has then return a.has > b.has end
        if math.abs(a.alike - b.alike) > 0.02 then return a.alike > b.alike end
        return a.chaos < b.chaos
    end)
    local best = {}
    for i = 1, math.min(KEEP_OFFERS, #job.offers) do best[i] = job.offers[i] end
    local tier = v.level == 0 and "same" or (v.level == 1 or best[1].alike >= CLOSE) and "close" or "rough"
    if it.row.rarity == "unique" and known and tier == "rough" then v.chaos = math.max(v.chaos, known) end
    next_item(job, { chaos = v.chaos, tier = tier, count = v.count, offers = best, level = v.level })
end

local function readable(row)
    for _, m in ipairs(row.mods or {}) do
        if type(m.text) ~= "table" then
            local lines = call(core.data.mod_text, m.id, m.values)
            m.text = type(lines) == "table" and lines or nil
        end
    end
end

local function collect(job)
    local quest = job.quest
    local mine = quest.row
    for _, r in ipairs(call(core.market.results, job.pages * PAGE) or {}) do
        local p, theirs = r.price, r.item
        local chaos = p and not r.gone and Coins.worth(tonumber(p.amount), p.currency)
        local right = type(theirs) == "table" and (mine.rarity ~= "unique" or theirs.unique_name == mine.unique_name)
        if not right then job.other = type(theirs) == "table" and tostring(theirs.unique_name) .. " / " .. tostring(theirs.name) or "no item data" end
        if chaos and right and not job.ids[r.id] then
            job.ids[r.id] = true
            readable(theirs)
            local alike, rows, extra = Match.compare(quest, theirs, quest.keep())
            job.offers[#job.offers + 1] = {
                chaos = chaos, amount = tonumber(p.amount), currency = p.currency, alike = alike, rows = rows, extra = extra, seller = tostring(r.seller or r.character or "?"),
                base = tostring(theirs.name), corrupted = theirs.corrupted == true, has = 0,
            }
        end
    end
end

local function trace(job, st)
    record(job, string.format("%s | level %d %s %d | ids %s loaded %s matched %s | offers %d | other names %s", job.queue[1].name, job.quest.level, job.quest.mode, job.quest.combo or 0, tostring(st.ids), tostring(st.loaded), tostring(st.matched), #job.offers, tostring(job.other)))
end

local function answered(job, now, st)
    local quest = job.quest
    local ids, loaded = tonumber(st.ids) or 0, tonumber(st.loaded) or 0
    if loaded < ids and job.pages < quest.pages() then
        if now < job.next_page then return end
        local ok, why = call(core.market.load_more)
        job.next_page = now + PAGE_MS
        if ok then
            job.pages += 1
            job.sent = now
            return
        end
        if why == "rate_limited" or why == "request_pending" or why == "loading" then return end
    end
    job.sent = nil
    collect(job)
    trace(job, st)
    job.steps = (job.steps or 0) + 1
    local v = Match.verdict(quest, job.offers)
    if quest.answered(loaded >= math.max(ids, tonumber(st.matched) or 0), v and v.count or 0) == "done" then conclude(job) end
end

function Appraiser.tick(now)
    local job = Appraiser.job
    if not job then return end
    if #job.queue == 0 then return finish("success", job.total == 1 and "Checked." or "All " .. job.done .. " items checked.") end
    if not Coins.ready() then
        job.text = "Waiting for currency rates"
        if now - job.at > OPEN_MS then finish("error", "The currency rates did not load. Try again in a minute.") end
        return
    end
    local st = call(core.market.get_state)
    if type(st) ~= "table" then
        if now - job.at > OPEN_MS and not job.ready then finish("error", "The market cannot be read right now.") end
        return
    end
    if not st.open then
        if job.ready then return finish("warning", "The market was closed. " .. job.done .. " of " .. job.total .. " checked.") end
        if now - job.at > OPEN_MS then return finish("error", "The market did not open.") end
        if not job.tried or now - job.tried > OPEN_RETRY_MS then
            job.tried, job.opened = now, true
            local ok, why = call(core.market.open)
            if not ok and why == "market_disabled" then finish("error", "The market is not available here. Go to a town or your hideout.") end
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
    local it = job.queue[1]
    if job.sent then
        local age = now - job.sent
        if age < SETTLE_MS then return end
        local loaded = (tonumber(st.loaded) or 0) > 0 or (tonumber(st.ids) or 0) == 0
        if not st.searching and not st.loading and (loaded or age > RESULT_MS) or age > RESULT_MS * 1.5 then
            if job.show then
                table.remove(job.queue, 1)
                return finish("success", "The market now shows items like your " .. it.name .. ".")
            end
            answered(job, now, st)
        end
        return
    end
    if st.searching or st.loading then return end
    if not job.quest then
        job.quest = Match.quest(it.row)
        job.offers, job.ids = {}, {}
        if job.show then job.quest.jump(job.show) end
    end
    job.text = "Looking for " .. job.quest.what()
    local wait = Pace.wait()
    if wait > 0 then
        job.text = string.format("Not too fast, next search in %d s", wait)
        return
    end
    if now < job.next_at then return end
    local q = job.quest.query()
    local ok, why = call(core.market.search, q)
    if ok then
        Pace.used()
        job.sent, job.next_at, job.limited, job.pages, job.next_page = now, now + GAP_MS, nil, 1, now + PAGE_MS
        return
    end
    job.next_at = now + GAP_MS
    if why == "rate_limited" or why == "request_pending" or why == "searching" or why == "not_ready" then
        job.limited = job.limited or now
        job.text = "The market asks for a short break"
        if now - job.limited > LIMIT_MS then finish("error", "The market stopped answering. " .. job.done .. " of " .. job.total .. " checked.") end
        return
    end
    core.log_warning("Build Value: search for " .. it.name .. " refused: " .. tostring(why))
    job.refused = true
    record(job, it.name .. " | refused: " .. tostring(why))
    if job.show then return finish("error", "The market refused this search.") end
    if job.quest.answered(true, 0) == "done" then conclude(job) end
end

return Appraiser
