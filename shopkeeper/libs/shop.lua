local Coins = require("coins")
local Goods = require("goods")
local Pricer = require("pricer")
local Walk = require("walk")

local BAG = "main"
local ANGE = "Metadata/NPC/Hideout/Ange"
local STATES_MS, SHOP_MS, EARN_MS = 2000, 1500, 2000
local OPEN_MS, OPEN_RETRY_MS, PICK_MS = 60000, 2500, 800
local SEARCH = 400
local TAB_MS = 10000
local STEP_MS, CONFIRM_MS, GAP_MS = 2500, 5000, 200
local MAX_TRIES = 3
local HOUR = 3600
local SALE_MS = 6000

local S = { sources = {}, goods = {}, picked = {}, shop = {}, sales = {}, earned = 0, till = {}, run = nil, note = nil, source = BAG, open = false, loading = false }

local cfg, ledger, save_ledger, save_shop = nil, nil, nil, nil
local pages, dirty = {}, {}
local states_at, shop_at, earn_at = -math.huge, -math.huge, -math.huge
local built = nil
local earned_before = nil
local shelf_key = nil

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function rows_of(v)
    return type(v) == "table" and v or {}
end

local function plural(n, word)
    return n .. " " .. word .. (n == 1 and "" or "s")
end

local function say(kind, text)
    S.note = { kind = kind, text = text, at = core.get_update_time() }
    core.log("Shopkeeper: " .. text)
end

function S.setup(config, book, on_book, shelf, on_shelf)
    cfg, ledger, save_ledger, S.shop, save_shop = config, book, on_book, shelf, on_shelf
    S.source = cfg.source or BAG
end

local function epoch()
    return core.get_utc_time().epoch
end

local function place_of(record)
    return record == BAG and BAG or { stash_tab = record }
end

local function raw_rows(record)
    if record == BAG then return call(core.inventory.get_items, BAG, { details = true }) end
    return call(core.stash.get_items, { record = record }, { details = true })
end

local function read_states(now)
    if now - states_at < STATES_MS then return end
    states_at = now
    local states = rows_of(call(core.stash.get_tab_state))
    local sources, by_record = { { key = BAG, name = "Inventory", records = { BAG } } }, {}
    for _, s in ipairs(states) do
        if not s.parent and not s.hidden and s.layout ~= "slots" then
            local src = { key = s.record, name = tostring(s.name), records = { s.record } }
            by_record[s.record] = src
            sources[#sources + 1] = src
        end
    end
    S.loading = false
    for _, s in ipairs(states) do
        local src = by_record[s.parent]
        if src then table.insert(src.records, s.record) end
        if not s.loaded and (src or by_record[s.record]) and (src or by_record[s.record]).key == S.source then
            S.loading = true
            call(core.stash.load_tab, { record = s.record })
        end
    end
    S.sources = sources
    if not table.find(sources, S.current_source()) then S.pick_source(BAG) end
end

function S.current_source()
    for _, src in ipairs(S.sources) do
        if src.key == S.source then return src end
    end
    return nil
end

function S.pick_source(key)
    if S.run or Pricer.job then return end
    S.source, cfg.source = key, key
    pages, dirty, built, S.picked, S.goods = {}, {}, nil, {}, {}
    states_at = -math.huge
end

local function read_source()
    local src = S.current_source()
    if not src then return end
    for _, record in ipairs(src.records) do
        if not pages[record] or dirty[record] then
            local rows = raw_rows(record)
            if type(rows) == "table" then
                local list = {}
                for _, row in ipairs(rows) do
                    if Goods.sellable(row) then
                        list[#list + 1] = { key = record .. ":" .. row.x .. ":" .. row.y, record = record, row = row, sig = Goods.sig(row), name = Goods.name(row) }
                    end
                end
                pages[record], dirty[record], built = list, nil, nil
                return
            end
        end
    end
    if built then return end
    built = true
    local goods, alive = {}, {}
    for _, record in ipairs(src.records) do
        for _, g in ipairs(pages[record] or {}) do
            goods[#goods + 1] = g
            alive[g.key] = g.sig
        end
    end
    for key, sig in pairs(S.picked) do
        if alive[key] ~= sig then S.picked[key] = nil end
    end
    S.goods = goods
    S.arrange()
end

function S.price(g)
    return Pricer.prices[g.sig]
end

function S.arrange()
    table.sort(S.goods, function(a, b)
        local pa, pb = S.price(a), S.price(b)
        local va, vb = pa and Coins.worth(pa.amount, pa.code) or -1, pb and Coins.worth(pb.amount, pb.code) or -1
        if va ~= vb then return va > vb end
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
end

function S.toggle(g)
    if S.run then return end
    local p = S.price(g)
    if S.picked[g.key] then S.picked[g.key] = nil elseif p and p.amount then S.picked[g.key] = g.sig end
end

function S.set_price(g, amount, code)
    if S.run then return end
    local old = S.price(g) or {}
    Pricer.prices[g.sig] = { amount = amount, code = code, conf = "yours", why = "Your price", count = old.count or 0 }
end

function S.chosen()
    local n, chaos = 0, 0
    for _, g in ipairs(S.goods) do
        if S.picked[g.key] then
            local p = S.price(g)
            n += 1
            chaos += Coins.worth(p.amount, p.code) or 0
        end
    end
    return n, chaos
end

function S.unpriced()
    local n, seen = 0, {}
    for _, g in ipairs(S.goods) do
        if not S.price(g) and not seen[g.sig] then
            seen[g.sig] = true
            n += 1
        end
    end
    return n
end

function S.find_prices()
    if S.run or Pricer.job then return end
    S.note = nil
    local list = {}
    for _, g in ipairs(S.goods) do
        if not S.price(g) then list[#list + 1] = g end
    end
    if #list == 0 then return end
    Pricer.start(list, cfg.undercut, function(sig, price)
        if price.conf == "sure" then
            for _, g in ipairs(S.goods) do
                if g.sig == sig then S.picked[g.key] = sig end
            end
        end
    end, function(kind, text)
        S.arrange()
        say(kind, text)
    end)
end

function S.forget_prices()
    if S.run or Pricer.job then return end
    table.clear(Pricer.prices)
    S.picked = {}
end

local function shop_tabs()
    local out = {}
    for _, t in ipairs(rows_of(call(core.merchant.tabs))) do
        if t.kind == "shop" then out[#out + 1] = t end
    end
    table.sort(out, function(a, b) return (a.order or a.index) < (b.order or b.index) end)
    return out
end

local function read_shop()
    local tabs = shop_tabs()
    if #tabs == 0 then return nil end
    local shelf, seen = {}, {}
    for _, t in ipairs(tabs) do
        local rows, why = call(core.merchant.items, t.index, { details = true })
        if type(rows) ~= "table" then
            if why == "tab_not_loaded" then call(core.merchant.load_tab, t.index) end
            return nil
        end
        for _, row in ipairs(rows) do
            local sig = Goods.sig(row)
            seen[sig] = true
            shelf[#shelf + 1] = {
                sig = sig, name = Goods.name(row), id = row.id, visual_id = row.visual_id, tab = t.index, item_id = row.item_id, x = row.x, y = row.y,
                amount = row.price and row.price.amount, code = row.price and row.price.currency, locked = row.locked == true or row.secured == true,
            }
        end
    end
    return shelf, seen
end

local function keep_shop(shelf, seen)
    local changed = false
    for sig in pairs(ledger) do
        if not seen[sig] then
            ledger[sig] = nil
            changed = true
        end
    end
    for _, it in ipairs(shelf) do
        local rec = ledger[it.sig]
        if rec and it.amount and (rec.amount ~= it.amount or rec.code ~= it.code) then
            rec.amount, rec.code, rec.at = it.amount, it.code, epoch()
            changed = true
        end
    end
    if changed then save_ledger() end
    local key = {}
    for i, it in ipairs(shelf) do key[i] = table.concat({ it.sig, tostring(it.tab), tostring(it.x), tostring(it.y), tostring(it.amount), tostring(it.code), tostring(it.locked) }, ":") end
    local now_key = table.concat(key, "|")
    S.shop = shelf
    if now_key ~= shelf_key then
        shelf_key = now_key
        save_shop(shelf)
    end
end

function S.record(it)
    return ledger[it.sig]
end

function S.lowered(rec)
    local now = Coins.worth(rec.amount, rec.code)
    if not now then return nil end
    local floor = rec.first * cfg.floor / 100
    if now <= floor * 1.001 then return nil end
    return Coins.below(math.max(floor, now * (1 - cfg.drop / 100)), floor)
end

function S.due(it)
    local rec = ledger[it.sig]
    if not cfg.lower or not rec or epoch() - rec.at < cfg.every * HOUR then return nil end
    return S.lowered(rec)
end

function S.waiting(it)
    local rec = ledger[it.sig]
    if not cfg.lower or not rec or not S.lowered(rec) then return nil end
    return math.clamp((epoch() - rec.at) / (cfg.every * HOUR), 0, 1)
end

function S.due_count()
    local n = 0
    for _, it in ipairs(S.shop) do
        if S.due(it) then n += 1 end
    end
    return n
end

local function read_till(now)
    if now - earn_at < EARN_MS then return end
    earn_at = now
    local list = call(core.merchant.earnings)
    if type(list) ~= "table" then return end
    local total, till = 0, {}
    for _, e in ipairs(list) do
        if (e.amount or 0) > 0 then
            local v = e.currency and Coins.worth(e.amount, e.currency) or 0
            total += v
            till[#till + 1] = { key = e.key, amount = e.amount, code = e.currency, id = e.id, name = e.name }
        end
    end
    if earned_before and total > earned_before * 1.001 + 1e-6 then S.sale = { at = now, chaos = total - earned_before } end
    earned_before, S.earned, S.till = total, total, till
end

function S.sale_age(now)
    local age = S.sale and now - S.sale.at
    return age and age < SALE_MS and age / SALE_MS or nil
end

local function read_sales()
    local list = call(core.merchant.history)
    if type(list) ~= "table" then return end
    local out = {}
    for i, h in ipairs(list) do
        if i > 30 then break end
        out[i] = { name = Goods.name(h.item), id = h.item.id, visual_id = h.item.visual_id, amount = h.price and h.price.amount, code = h.price and h.price.currency }
    end
    S.sales = out
end

local function let_go(run)
    if run.stash_hold then
        run.stash_hold = nil
        for _, s in ipairs(rows_of(call(core.skill_book.get_skills))) do
            if tostring(s.id):find("Interact", 1, true) then call(core.combat.release_skill, s.skill_key or s.id, { queued = true }) end
        end
    end
end

local function finish(kind, text)
    local run = S.run
    let_go(run)
    Walk.stop()
    S.run = nil
    pages, built = {}, nil
    local left = run.strays or 0
    for _, e in ipairs(run.bagged) do
        if e.fetched then left += 1 end
    end
    if left > 0 then text ..= " " .. plural(left, "item") .. (left == 1 and " is" or " are") .. " still in your inventory. Pick Inventory above to put " .. (left == 1 and "it" or "them") .. " up." end
    say(left > 0 and kind == "success" and "warning" or kind, text)
end

local function summary(run)
    if run.kind == "round" then return run.lowered .. " lowered, " .. (run.collected and "earnings collected." or "nothing to collect.") end
    return plural(run.listed, "item") .. " put up for sale." .. (run.failed > 0 and " " .. run.failed .. " skipped: " .. run.why .. "." or "")
end

function S.stop()
    local run = S.run
    if Pricer.job then return Pricer.stop() end
    if not run then return end
    run.stopping = true
    run.text = "Stopping"
end

function S.start_sale()
    if S.run or Pricer.job then return end
    local queue = {}
    for _, g in ipairs(S.goods) do
        local p = S.picked[g.key] and S.price(g)
        if p and p.amount then queue[#queue + 1] = { sig = g.sig, name = g.name, record = g.record, row = g.row, x = g.row.x, y = g.row.y, w = g.row.w or 1, h = g.row.h or 1, base = g.row.id, amount = p.amount, code = p.code, tries = 0 } end
    end
    if #queue == 0 then return end
    S.note = nil
    S.run = { kind = "sale", phase = "fetch", queue = queue, bagged = {}, total = #queue, listed = 0, failed = 0, at = core.get_update_time(), next_at = 0, text = "Starting" }
end

function S.start_round()
    if S.run or Pricer.job then return end
    S.note = nil
    S.run = { kind = "round", phase = "shop", bagged = {}, total = 1, lowered = 0, at = core.get_update_time(), next_at = 0, text = "Opening your shop" }
end

local function skip(run, e, why)
    run.failed += 1
    run.why = why
    e.dead = true
    if e.fetched then run.strays = (run.strays or 0) + 1 end
end

local function find_row(record, e, x, y)
    for _, row in ipairs(rows_of(raw_rows(record))) do
        if row.x == x and row.y == y and row.id == e.base and Goods.sig(row) == e.sig then return row end
    end
    return nil
end

local function open_stash(run, now)
    if call(core.game_ui.is_open, "stash") == true then
        Walk.stop()
        if run.stash_hold then let_go(run) end
        run.opening = nil
        return true
    end
    run.opening = run.opening or now
    if now - run.opening > OPEN_MS then
        finish("error", "The stash did not open. " .. summary(run))
        return false
    end
    local way = Walk.to_stash(now)
    if way == "blocked" then
        finish("error", "I cannot reach your stash, something is in the way. " .. summary(run))
        return false
    end
    run.text = way == "walking" and "Walking to your stash" or "Opening the stash"
    if way == "walking" then return false end
    if not run.asked or now - run.asked > OPEN_RETRY_MS then
        run.asked = now
        local ok, why = call(core.stash.open)
        if ok then run.stash_hold = true elseif why == "no_stash_nearby" then finish("error", "There is no stash nearby. " .. summary(run)) end
    end
    return false
end

local function next_entry(run)
    while run.queue[1] and run.queue[1].dead do table.remove(run.queue, 1) end
    return run.queue[1]
end

local function to_shop(run)
    run.phase, run.opening, run.asked, run.carry = "shop", nil, nil, nil
end

local function run_fetch(run, now)
    local e = next_entry(run)
    local c = run.carry
    if not c and (run.stopping or not e) then
        if #run.bagged == 0 or run.stopping then return finish(run.failed > 0 and not run.stopping and "warning" or "info", (run.stopping and "Stopped. " or "") .. summary(run)) end
        return to_shop(run)
    end
    if not c and e.record == BAG then
        run.bagged[#run.bagged + 1] = table.remove(run.queue, 1)
        return
    end
    if not open_stash(run, now) then return end
    local cursor = call(core.cursor.get)
    if type(cursor) ~= "table" then return end
    if not c then
        if not cursor.empty then
            run.text = "Put down the item on your cursor"
            return
        end
        local cell, why = call(core.inventory.find_space, e.w, e.h, BAG)
        if not cell then
            if why ~= nil then return end
            if #run.bagged == 0 then return finish("warning", "Your inventory is full. " .. summary(run)) end
            return to_shop(run)
        end
        local row = find_row(e.record, e, e.x, e.y)
        if not row then return skip(run, e, "no longer where it was") end
        run.text = "Taking " .. e.name
        local r, refused = call(core.inventory.lift, place_of(e.record), row)
        if r then
            run.carry = { e = e, at = now, cell = cell, step = "lift" }
        else
            e.tries += 1
            run.next_at = now + 400
            if e.tries >= MAX_TRIES then skip(run, e, "the game refused it (" .. tostring(refused) .. ")") end
        end
        return
    end
    if c.step == "lift" then
        if cursor.empty then
            if now - c.at > STEP_MS then
                run.carry = nil
                c.e.tries += 1
                if c.e.tries >= MAX_TRIES then skip(run, c.e, "the game did not pick it up") end
            end
            return
        end
        if not cursor.item or cursor.item.id ~= c.e.base then return finish("error", "Something else is on your cursor, so I stopped. " .. summary(run)) end
        if call(core.inventory.place, BAG, c.cell.x, c.cell.y) then c.step, c.at = "drop", now end
        return
    end
    if not cursor.empty then
        if now - c.at > STEP_MS then
            c.drops = (c.drops or 0) + 1
            if c.drops >= MAX_TRIES then return finish("error", c.e.name .. " is stuck on your cursor. " .. summary(run)) end
            c.cell = call(core.inventory.find_space, c.e.w, c.e.h, BAG) or c.cell
            c.step, c.at = "lift", now
        end
        return
    end
    if not find_row(BAG, c.e, c.cell.x, c.cell.y) then
        if now - c.at > STEP_MS then
            table.remove(run.queue, 1)
            run.carry = nil
            skip(run, c.e, "lost track of it, look in your inventory")
        end
        return
    end
    c.e.x, c.e.y, c.e.fetched = c.cell.x, c.cell.y, true
    run.bagged[#run.bagged + 1] = table.remove(run.queue, 1)
    run.carry = nil
    run.next_at = now + GAP_MS
end

local function open_shop(run, now)
    if call(core.merchant.is_shop_open) == true then
        Walk.stop()
        run.opening = nil
        return true
    end
    run.opening = run.opening or now
    if now - run.opening > OPEN_MS then
        finish("error", "Your shop did not open. " .. summary(run))
        return false
    end
    if call(core.game_ui.is_open, "npc_dialog") == true then
        run.text = "Opening your shop"
        if not run.picked or now - run.picked > PICK_MS then
            run.picked = now
            call(core.merchant.request_shop)
        end
        return false
    end
    local npc = call(core.npc.find, ANGE, { max_distance = SEARCH })
    if not npc then
        finish("error", "Ange is not here. Go to your hideout and try again. " .. summary(run))
        return false
    end
    local way = Walk.to(npc, now)
    if way == "blocked" then
        finish("error", "I cannot reach Ange, something is in the way. " .. summary(run))
        return false
    end
    run.text = way == "there" and "Talking to Ange" or "Walking to Ange"
    if way ~= "there" or run.asked and now - run.asked < OPEN_RETRY_MS then return false end
    call(core.game_ui.close_panels)
    local ctx = call(core.combat.get_context, { unattended = true })
    if not ctx then return false end
    run.asked = now
    local opts = { queued = true }
    for _, t in ipairs(rows_of(call(core.npc.get_talks, npc))) do
        if t.category == "ManageAsyncTrade" and t.enabled ~= false then
            for _, mask in ipairs(t.clicks or {}) do
                if mask ~= 0 then opts.ctrl, opts.alt = bit32.band(mask, 1) ~= 0, bit32.band(mask, 2) ~= 0 end
            end
        end
    end
    local r = call(core.npc.interact, npc, ctx, opts)
    if r and r.instance_id then call(core.combat.release_skill, r.instance_id, { queued = true }) end
    return false
end

local function settle_listing(run, now)
    local e = run.sent
    if find_row(BAG, e, e.x, e.y) then
        if now - e.at > CONFIRM_MS then
            run.sent = nil
            e.tries += 1
            if e.tries >= MAX_TRIES then
                table.remove(run.bagged, 1)
                skip(run, e, "your shop did not take it")
            end
        end
        return
    end
    local shelf, seen = read_shop()
    local found, right = nil, false
    for _, it in ipairs(shelf or {}) do
        if it.sig == e.sig then
            found = it
            right = right or it.amount == e.amount and it.code == e.code
        end
    end
    if not found or not right then
        if now - e.at < CONFIRM_MS then return end
        table.remove(run.bagged, 1)
        run.listed += found and 1 or 0
        if found then return finish("error", e.name .. " is up for " .. Coins.text(found.amount, found.code) .. " instead of " .. Coins.text(e.amount, e.code) .. ". Check it in your shop.") end
        return finish("error", e.name .. " left your inventory but is not in your shop. Please check. " .. summary(run))
    end
    table.remove(run.bagged, 1)
    run.sent = nil
    run.listed += 1
    run.next_at = now + GAP_MS
    ledger[e.sig] = { first = Coins.worth(e.amount, e.code), amount = e.amount, code = e.code, at = epoch() }
    save_ledger()
    keep_shop(shelf, seen)
end

local function run_list(run, now)
    if run.sent then return settle_listing(run, now) end
    if run.stopping then return finish("info", "Stopped. " .. summary(run)) end
    local e = run.bagged[1]
    if not e then
        if next_entry(run) then
            run.phase, run.asked, run.opening = "fetch", nil, nil
            call(core.game_ui.close_panels)
            return
        end
        return finish(run.failed == 0 and "success" or "warning", summary(run))
    end
    local row = find_row(BAG, e, e.x, e.y)
    if not row then
        table.remove(run.bagged, 1)
        return skip(run, e, "no longer in your inventory")
    end
    local target = nil
    for _, t in ipairs(shop_tabs()) do
        if not target and not t.locked and call(core.inventory.find_space, e.w, e.h, { shop_tab = t.index }) then target = t end
    end
    if not target then return finish("warning", "Your shop is full. " .. summary(run)) end
    run.text = "Selling " .. e.name .. " for " .. Coins.text(e.amount, e.code)
    local r, why = call(core.merchant.list, row.item_id, target.index, e.amount, e.code)
    if r then
        e.at = now
        run.sent = e
        return
    end
    e.tries += 1
    run.next_at = now + 500
    if e.tries >= MAX_TRIES then
        table.remove(run.bagged, 1)
        skip(run, e, "the game refused it (" .. tostring(why) .. ")")
    end
end

local function run_round(run, now)
    if run.ticket then
        local r, why = call(core.inventory.poll_message, run.ticket)
        if not r and why == "pending" then return end
        local job = run.job
        run.ticket, run.job, run.next_at = nil, nil, now + GAP_MS
        if r then
            run.lowered += 1
            run.done[job.sig] = job
        else
            run.refused = tostring(why)
        end
        return
    end
    if not run.todo then
        run.todo, run.done, run.takes = {}, {}, {}
        for _, it in ipairs(S.shop) do
            local amount, code = S.due(it)
            if amount and not it.locked then run.todo[#run.todo + 1] = { sig = it.sig, name = it.name, tab = it.tab, item_id = it.item_id, amount = amount, code = code } end
        end
        for _, e in ipairs(S.till) do run.takes[#run.takes + 1] = e end
        run.total = #run.todo + #run.takes
        call(core.merchant.request_history)
        return
    end
    if run.taking then
        local left = 0
        for _, e in ipairs(rows_of(call(core.merchant.earnings))) do
            if e.key == run.taking.key then left = e.amount or 0 end
        end
        if left >= run.taking.amount then
            if now - run.taking.at < CONFIRM_MS then return end
            run.stuck = "the game did not hand them over"
        else
            run.collected = true
        end
        run.taking = nil
        earned_before, earn_at = nil, -math.huge
        return
    end
    local job = not run.stopping and table.remove(run.todo, 1)
    if job then
        run.text = "Lowering " .. job.name .. " to " .. Coins.text(job.amount, job.code)
        local r, why = call(core.merchant.set_price, job.tab, job.item_id, job.amount, job.code, { queued = true })
        if r then run.ticket, run.job = r.ticket, job else run.refused = tostring(why) end
        run.next_at = now + GAP_MS
        return
    end
    local take = not run.stopping and table.remove(run.takes, 1)
    if take then
        run.text = "Collecting " .. Coins.text(take.amount, take.code)
        local r, why = call(core.merchant.take_earnings, take.key)
        if r then run.taking = { key = take.key, amount = take.amount, at = now } else run.stuck = why == "no_space" and "your inventory is full" or tostring(why):find("unbound", 1, true) and "this client version cannot, take them by hand" or tostring(why) end
        return
    end
    for sig, d in pairs(run.done) do
        local rec = ledger[sig]
        if rec then rec.amount, rec.code, rec.at = d.amount, d.code, epoch() end
    end
    save_ledger()
    shop_at = -math.huge
    read_sales()
    local text = summary(run)
    if run.refused then text ..= " Some prices were refused (" .. run.refused .. ")." end
    if run.stuck then text ..= " Earnings stay in the shop: " .. run.stuck .. "." end
    finish((run.refused or run.stuck) and "warning" or "success", (run.stopping and "Stopped. " or "") .. text)
end

local function run_shop(run, now)
    if not run.in_shop and run.stopping then return finish("info", "Stopped. " .. summary(run)) end
    if not open_shop(run, now) then
        return
    end
    if not run.in_shop then
        run.text = "Reading your shop"
        run.reading = run.reading or now
        local shelf, seen = read_shop()
        if not shelf then
            if now - run.reading > TAB_MS then finish("error", "Your shop did not load. " .. summary(run)) end
            return
        end
        run.reading, run.in_shop = nil, true
        keep_shop(shelf, seen)
        earn_at = -math.huge
        read_till(now)
        return
    end
    if run.kind == "round" then run_round(run, now) else run_list(run, now) end
end

function S.stash_changed(record)
    dirty[record] = true
end

function S.bag_changed()
    dirty[BAG] = true
end

function S.busy()
    return S.run ~= nil or Pricer.job ~= nil
end

function S.tick(now, visible)
    if not Coins.ready() then return end
    read_till(now)
    if Pricer.job then Pricer.tick(now) end
    local run = S.run
    if run then
        if now >= run.next_at then
            if run.phase == "fetch" then
                run.in_shop = nil
                run_fetch(run, now)
            else
                run_shop(run, now)
            end
        end
        return
    end
    if not visible then return end
    if not Pricer.job then
        read_states(now)
        read_source()
    end
    if now - shop_at > SHOP_MS then
        shop_at = now
        S.open = call(core.merchant.is_shop_open) == true
        if S.open then
            local shelf, seen = read_shop()
            if shelf then keep_shop(shelf, seen) end
            read_sales()
        end
    end
end

function S.area_changed()
    if Pricer.job then Pricer.stop() end
    if S.run then finish("warning", "Stopped: you left the area.") end
    pages, dirty, built, S.goods, S.picked = {}, {}, nil, {}, {}
    states_at = -math.huge
end

return S
