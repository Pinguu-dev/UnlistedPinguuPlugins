local Coins = require("coins")
local Match = require("match")
local Needs = require("needs")
local Pace = require("pace")

local OPEN_MS, OPEN_RETRY_MS = 30000, 3000
local GAP_MS, SETTLE_MS, RESULT_MS, LIMIT_MS = 2600, 400, 12000, 90000
local PAGE, PAGE_MS, PAGES, FIND_PAGES = 10, 900, 2, 5
local GOOD, PLENTY, FEW = 0.75, 12, 3
local LOWEST, LAST_RESORT = 0.35, 0.15
local SWAP = 0.6
local ZEROS = 3
local BREAKS = { 125, 310, 1810 }
local LOG_MAX = 600

local Shopper = { job = nil }

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function begin(job, on_done)
    job.at, job.next_at, job.log, job.on_done, job.text = core.get_update_time(), 0, {}, on_done, "Opening the market"
    Shopper.job = job
end

function Shopper.start(entries, on_found, on_done, title)
    if Shopper.job or #entries == 0 then return end
    begin({ kind = "find", entries = entries, i = 1, step = 1, zeros = 0, breaks = 0, total = #entries, on_found = on_found, title = title or "Searching " }, on_done)
end

function Shopper.visit(entry, offer, travel, on_done)
    if Shopper.job then return end
    begin({ kind = "visit", entries = { entry }, i = 1, step = 1, offer = offer, travel = travel, total = 1 }, on_done)
end

function Shopper.current()
    local job = Shopper.job
    return job and job.entries[job.i] or nil
end

function Shopper.progress()
    local job = Shopper.job
    if not job then return 0 end
    local e = job.entries[job.i]
    local part = e and e.wish and (job.step - 1) / #e.wish.steps or 0
    return math.min(1, (job.i - 1 + part) / job.total)
end

local function finish(kind, text, extra)
    local job = Shopper.job
    Shopper.job = nil
    if job.opened and job.kind == "find" then call(core.game_ui.close_panels) end
    if #job.log > 0 then call(core.storage.export_file, "last_run.txt", table.concat(job.log, "\n") .. "\n" .. text) end
    job.on_done(kind, text, extra)
end

local function record(job, text)
    if #job.log < LOG_MAX then job.log[#job.log + 1] = text end
end

local function so_far(job)
    return job.kind == "find" and " " .. job.i - 1 .. " of " .. job.total .. " pieces done." or ""
end

function Shopper.stop()
    local job = Shopper.job
    if job then finish("info", "Stopped." .. so_far(job)) end
end

local function readable(row)
    for _, m in ipairs(row.mods or {}) do
        if type(m.text) ~= "table" then
            local lines = call(core.data.mod_text, m.id, m.values)
            m.text = type(lines) == "table" and lines or nil
        end
    end
end
Shopper.readable = readable

function Shopper.candidate(wish, theirs, step)
    readable(theirs)
    local mine = wish.row
    if mine.rarity == "unique" and step ~= "swap" and theirs.unique_name ~= mine.unique_name then return nil end
    if step == "swap" and theirs.rarity == "unique" then return nil end
    local alike, rows, extra = Match.compare(wish, theirs, 0.9)
    if step == "swap" then alike *= SWAP elseif mine.rarity == "unique" then alike = 0.7 + 0.3 * alike elseif #wish.list == 0 then alike = 1 end
    if alike < ((step == 5 or type(step) == "string" and step ~= "own") and LAST_RESORT or LOWEST) then return nil end
    return {
        alike = alike, rows = rows, extra = extra, gain = Needs.gains(theirs), need = Needs.requirement(theirs), step = step, name = tostring(theirs.unique_name and theirs.unique_name ~= "" and theirs.unique_name or theirs.name),
        base = tostring(theirs.name), rarity = tostring(theirs.rarity), visual_id = theirs.visual_id, w = theirs.w, h = theirs.h, corrupted = theirs.corrupted == true,
    }
end

local function collect(job, entry, step)
    local new = 0
    for _, r in ipairs(call(core.market.results, job.pages * PAGE) or {}) do
        local p, theirs = r.price, r.item
        local chaos = p and not r.gone and Coins.worth(tonumber(p.amount), p.currency)
        if chaos and type(theirs) == "table" and not entry.seen[r.id] then
            entry.seen[r.id] = true
            local c = Shopper.candidate(entry.wish, theirs, step)
            if c then
                c.id, c.chaos, c.amount, c.currency, c.seller = tostring(r.id), chaos, tonumber(p.amount), p.currency, tostring(r.seller or r.character or "?")
                entry.cands[#entry.cands + 1] = c
                new += 1
            end
        end
    end
    return new
end

local function enough(entry, step)
    local good = 0
    for _, c in ipairs(entry.cands) do
        if c.alike >= GOOD then good += 1 end
    end
    if step == "roll" then return false end
    if step == "any" then return entry.wish.steps[3] == nil end
    if type(step) == "string" then return step == "swap" end
    return step >= 2 and good >= PLENTY or step >= 3 and good >= FEW
end

local function next_entry(job)
    local entry = job.entries[job.i]
    record(job, string.format("= %s: %d offers", entry.name, #entry.cands))
    job.on_found(entry)
    job.i, job.step = job.i + 1, 1
end

local function advance(job)
    local entry = job.entries[job.i]
    local step = entry.wish.steps[job.step]
    if step == nil or enough(entry, step) or job.step >= #entry.wish.steps then return next_entry(job) end
    job.step += 1
end

local function blocked(job, now)
    job.breaks += 1
    local wait = BREAKS[job.breaks]
    record(job, "! the server answers nothing, break " .. job.breaks)
    if not wait then return finish("error", "The trade server is blocking searches. Try again in half an hour." .. so_far(job)) end
    job.zeros, job.probing, job.held = 0, nil, nil
    job.rest_until = now + wait * 1000
    for k = job.safe.i, math.min(job.i, #job.entries) do
        local e = job.entries[k]
        if k > job.safe.i then e.cands, e.seen = {}, {} end
    end
    job.i, job.step = job.safe.i, job.safe.step
    job.recheck = true
end

local function answered(job, now, st)
    local ids, loaded, matched = tonumber(st.ids) or 0, tonumber(st.loaded) or 0, tonumber(st.matched) or 0
    if job.probing or job.recheck then
        job.sent, job.probing = nil, nil
        if ids == 0 then return blocked(job, now) end
        job.zeros, job.recheck, job.breaks = 0, nil, 0
        record(job, "! probe found offers, the server is fine")
        if job.held then
            job.held = nil
            advance(job)
        end
        return
    end
    if loaded < ids and job.pages < (job.kind == "visit" and FIND_PAGES or PAGES) then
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
    local entry = job.entries[job.i]
    if job.kind == "visit" then
        for _, r in ipairs(call(core.market.results, job.pages * PAGE) or {}) do
            if tostring(r.id) == job.offer.id and not r.gone then
                if not job.travel then return finish("success", "The market shows it now. It is number " .. r.index .. " in the list.") end
                local ok, why = call(core.market.secure, r.index)
                if ok then return finish("success", "Travelling to " .. job.offer.seller .. ". Buy it there.") end
                return finish("error", "The market refused the trip: " .. tostring(why))
            end
        end
        if ids == 0 then return finish("warning", "The market found nothing. Try again in two minutes.") end
        return finish("warning", "This offer is gone. I picked the next best one.", { gone = job.offer.id })
    end
    local step = entry.wish.steps[job.step]
    local new = collect(job, entry, step)
    record(job, string.format("%s | step %s | ids %d loaded %d matched %d | new %d", entry.name, tostring(step), ids, loaded, matched, new))
    if ids == 0 then
        if job.zeros == 0 then job.safe = { i = job.i, step = job.step } end
        job.zeros += 1
        if job.zeros >= ZEROS then
            job.probing, job.held = true, true
            return
        end
    else
        job.zeros = 0
    end
    advance(job)
end

function Shopper.tick(now)
    local job = Shopper.job
    if not job then return end
    local entry = job.entries[job.i]
    if not entry then return finish("success", "Done. All " .. job.total .. " pieces searched.") end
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
        if job.ready then return finish("warning", "The market was closed." .. so_far(job)) end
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
    if job.sent then
        local age = now - job.sent
        if age < SETTLE_MS then return end
        local loaded = (tonumber(st.loaded) or 0) > 0 or (tonumber(st.ids) or 0) == 0
        if not st.searching and not st.loading and (loaded or age > RESULT_MS) or age > RESULT_MS * 1.5 then answered(job, now, st) end
        return
    end
    if st.searching or st.loading then return end
    if job.rest_until then
        local left = job.rest_until - now
        if left > 0 then
            job.text = string.format("The trade server needs a break, %d:%02d", left // 60000, left % 60000 // 1000)
            return
        end
        job.rest_until = nil
    end
    if not entry.wish then
        entry.wish, entry.cands, entry.seen = Match.wish(entry.row), {}, {}
        if entry.steps then entry.wish.steps = entry.steps end
    end
    local wait = Pace.wait()
    if wait > 0 then
        job.text = string.format("Not too fast, next search in %d s", wait)
        return
    end
    job.text = (job.title or "Finding the offer again: ") .. entry.name
    if now < job.next_at then return end
    local query = (job.probing or job.recheck) and Match.probe() or Match.ask(entry.wish, job.kind == "visit" and job.offer.step or entry.wish.steps[job.step])
    local ok, why = call(core.market.search, query)
    job.next_at = now + GAP_MS
    if ok then
        Pace.used()
        job.sent, job.limited, job.pages, job.next_page = now, nil, 1, now + PAGE_MS
        return
    end
    if why == "rate_limited" or why == "request_pending" or why == "searching" or why == "not_ready" then
        job.limited = job.limited or now
        job.text = "The market asks for a short break"
        if now - job.limited > LIMIT_MS then finish("error", "The market stopped answering." .. so_far(job)) end
        return
    end
    core.log_warning("Build Shopper: search for " .. entry.name .. " refused: " .. tostring(why))
    record(job, entry.name .. " | refused: " .. tostring(why))
    if job.kind == "visit" then return finish("error", "The market refused this search.") end
    if job.probing or job.recheck then
        job.probing, job.recheck, job.zeros = nil, nil, 0
        if not job.held then return end
        job.held = nil
    end
    advance(job)
end

return Shopper
