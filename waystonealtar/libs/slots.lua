local Orbs = require("orbs")
local Art = require("art")
local Reels = require("reels")
local Skin = require("skin")
local fit = require("fit")

local kit = core.ui.kit
local alpha, mood_of = Skin.alpha, Skin.mood
local WHITE, NIGHT, MUTED = Skin.WHITE, Skin.NIGHT, Skin.MUTED
local NAVY, BLUE, SKY, YELLOW, ORANGE, RED, WINE = { 6, 10, 46, 255 }, { 18, 38, 140, 255 }, { 70, 150, 255, 255 }, { 255, 222, 40, 255 }, { 255, 140, 20, 255 }, { 228, 20, 36, 255 }, { 88, 4, 14, 255 }
local GREEN, VIOLET, DIGIT, STEEL, SILVER = { 40, 214, 90, 255 }, { 176, 70, 236, 255 }, { 255, 54, 40, 255 }, { 86, 98, 140, 255 }, { 206, 214, 236, 255 }

local WIDTH, HEIGHT = 1040, 640
local BOX_X, BOX_W = 60, 920
local SCREEN_X, SCREEN_Y, SCREEN_W, SCREEN_H = 120, 92, 800, 324
local REEL_W, STEP, ROW, SIZE = 156, 161, 108, 84
local SPEED, GRAVITY, COINS = 24, 1500, 60
local WARM_MS, CONFIRM_MS, NOTE_MS, IDLE_MS, SHAKE_MS, OLD_MS, CARD_MS = 30000, 6000, 9000, 6500, 420, 3000, 1100
local JACKPOT, BIG, FINE, CLOSE = 130, 115, 107, 88
local PACE = { [true] = { spin = 380, stop = 220, gap = 60, hold = 420, tease = 0 }, [false] = { spin = 700, stop = 380, gap = 210, hold = 500, tease = 620 } }
local AWAY_MS = 1500
local COST, FREE, FREE_TIMES, GAMBLES = 50, 10, 3, 6
local PAY = { [3] = 100, [4] = 300, [5] = 1500, books = 5000 }
local LETTER = { A = RED, K = SKY, Q = GREEN, J = ORANGE, ["10"] = VIOLET }
local LINE_COLOR = { YELLOW, RED, GREEN, SKY, VIOLET, ORANGE, { 255, 120, 200, 255 }, { 80, 240, 230, 255 }, { 190, 255, 80, 255 }, { 255, 255, 255, 255 } }
local BETS = { { label = "BET 1", n = 1 }, { label = "BET 10", n = 10 }, { label = "MAX BET" } }

local IDLE = {
    "PRESS START", "Three books open the gate to 10 free games.", "Tip: hitting the button harder does not help.", "Somebody left this machine warm. It is ready to pay.",
    "The next one is it. Uncle Doryani told me.", "Your Exalted Orbs look lonely.", "Just one more. Then we go home.", "The coffee here is free. The orbs are not.",
}
local MISS = {
    "Nothing.", "The machine is still hungry.", "It took that one personally.", "Have you tried another machine?", "That one was just warming up.", "The guy next to you is nodding slowly.",
    "It was a tax. A luck tax.", "Not today, Exile.", "It pays right after you leave. Always.",
}
local NEAR = { "TWO BOOKS! The third one was RIGHT THERE!", "So close you could smell the free games.", "One row higher and we would be rich." }
local WIN = { "It pays! Act natural.", "There it is!", "Told you it was warm.", "Skill. Pure skill." }
local HUGE = { "FIVE IN A ROW! The whole hall is staring!", "FULL LINE! Quit your job!" }
local TOP = { "THREE BOOKS!  10 FREE GAMES!", "THE BOOK OPENS!  10 FREE GAMES!" }

local function pick(list)
    return list[math.random(#list)]
end

local function settle(t)
    local u = t - 1
    return 1 + 2.1 * u * u * u + 1.1 * u * u
end

local function dots(n)
    local text = tostring(math.floor(n))
    return (text:reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", ""):gsub("^%-%.", "-"))
end

return function(Engine, Recipe, cfg, other, book, save)
    local Page = {}
    book.credit, book.best = book.credit or 1000, book.best or 0
    local reels = {}
    for i = 1, 5 do reels[i] = { pos = i * 3, cells = {} } end
    local state, state_at, last_at = "rest", 0, 0
    local queue, show, coins = {}, nil, {}
    local seen, bet, auto = nil, 1, false
    local message, tone, message_at = IDLE[1], YELLOW, 0
    local sure_until, sure_for, asking = -math.huge, nil, false
    local shake_at, vaal_at = -math.huge, -math.huge
    local win, shown_win, shown_credit, free, burned = 0, 0, book.credit, 0, 0
    local gamble, history = nil, {}
    local noted = nil

    local function say(text, color, now)
        message, tone, message_at = text, color, now
    end

    local function cell(reel, i)
        local c = reel.cells[i]
        if not c then
            c = Reels.any()
            reel.cells[i] = c
        end
        return c
    end

    local function rate(item)
        return Recipe.rating and Recipe.rating(item, cfg) or 100
    end

    local function plan(r)
        if not r.good then
            r.near = r.rating >= CLOSE
            r.grid, r.pay = Reels.miss(r.near), 0
        elseif r.rating >= JACKPOT then
            r.grid, r.pay, r.top = Reels.books(), PAY.books, true
        else
            local n = r.rating >= BIG and 5 or r.rating >= FINE and 4 or 3
            r.grid, r.line = Reels.win(n == 5 and "exalt" or n == 4 and Reels.orb() or Reels.card(), n)
            r.pay = PAY[n]
        end
    end

    local function pay_of(r)
        if not r.good then return 0 end
        return r.rating >= JACKPOT and PAY.books or PAY[r.rating >= BIG and 5 or r.rating >= FINE and 4 or 3]
    end

    local function book_result(r)
        local pay = (r.pay or pay_of(r)) * (free > 0 and FREE_TIMES or 1)
        if free > 0 then free -= 1 end
        if r.good and r.rating >= JACKPOT then free += FREE end
        return pay
    end

    local function collect()
        if win == 0 then return end
        book.credit += win
        book.best = math.max(book.best, win)
        win = 0
        save()
    end

    local function throw_coins(n, now)
        for _ = 1, n do
            if #coins >= COINS then return end
            coins[#coins + 1] = { x = SCREEN_X + math.random() * SCREEN_W, y = SCREEN_Y + SCREEN_H - 20, vx = (math.random() - 0.5) * 520, vy = -520 - math.random() * 520, at = now, spin = math.random() * 6 }
        end
    end

    local function reveal(now)
        local r = show.result
        show.told = true
        for _, h in ipairs(show.hidden) do win += book_result(h) end
        if not r then return end
        local was_free = free > 0
        local pay = book_result(r)
        win += pay
        if not r.good then return say(pick(r.near and NEAR or MISS), r.near and ORANGE or MUTED, now) end
        if r.top then
            shake_at = now
            throw_coins(COINS, now)
            say(pick(TOP), YELLOW, now)
        elseif r.line.n == 5 then
            shake_at = now
            throw_coins(34, now)
            say(pick(HUGE), YELLOW, now)
        else
            throw_coins(r.line.n * 3, now)
            say((was_free and "FREE GAME x" .. FREE_TIMES .. "!  " or "") .. pick(WIN), GREEN, now)
        end
    end

    local function begin_show(result, hidden, now, bulk)
        local pace = PACE[bulk]
        if result then plan(result) end
        local grid = result and result.grid or Reels.miss(false)
        local at, books = now, 0
        for i, reel in ipairs(reels) do
            if i > 1 then at += pace.gap end
            reel.tease = books >= 2 and pace.tease > 0
            if reel.tease then at += pace.tease end
            local to = math.ceil(reel.pos) + 6 + math.ceil((at - now) / 1000 * SPEED)
            for row = 1, 3 do
                reel.cells[to + 2 - row] = grid[i][row]
                if grid[i][row] == "book" then books += 1 end
            end
            reel.to, reel.at, reel.ms, reel.from = to, at, pace.stop, nil
        end
        local finish = at + pace.stop
        local hold = not result and 0 or result.top and 2600 or result.good and pace.hold + 700 or pace.hold
        show = { result = result, hidden = hidden, finish = finish, over = finish + hold }
        state, state_at = "show", now
    end

    local function listen(now)
        local newest = 0
        for _, e in ipairs(Engine.events) do
            newest = math.max(newest, e.n)
            if seen and e.n > seen and now - e.at < OLD_MS then
                if e.kind == "done" or e.kind == "aside" then
                    queue[#queue + 1] = { good = e.kind == "done", rating = rate(e.item) }
                elseif e.kind == "orb" then
                    burned += 1
                elseif e.kind == "throw" and e.orb == "vaal" then
                    vaal_at = now
                end
            end
        end
        seen = math.max(seen or 0, newest)
    end

    local function take_result()
        local best = #queue
        for i, r in ipairs(queue) do
            if r.good and (not queue[best].good or r.rating >= JACKPOT and r.rating > queue[best].rating) then best = i end
        end
        local result, hidden = table.remove(queue, best), queue
        queue = {}
        return result, hidden
    end

    local function begin(now)
        collect()
        gamble = nil
        local n = math.min(auto and 1 or BETS[bet].n or math.huge, Engine.count.roll)
        Engine.start(auto and 1 or BETS[bet].n)
        if not Engine.run then
            auto = false
            return
        end
        noted = Engine.note
        if free == 0 then book.credit -= COST * n end
        save()
    end

    local function press(now)
        if Engine.run or Engine.scan or other.busy() or state ~= "rest" then return end
        if not Engine.ready or not Engine.open then
            say("Filling the machine with your stash...", SKY, now)
            return Engine.load()
        end
        if Engine.count.roll == 0 then
            auto = false
            return say("Out of waystones. Go touch grass.", ORANGE, now)
        end
        local key = auto and "auto" or bet
        if cfg.goal == "corrupt" and not (sure_for == key and now < sure_until) then
            sure_until, sure_for, asking = now + CONFIRM_MS, key, true
            return say((auto and "AUTO" or "This") .. " CORRUPTS them for real, forever. Press START again if you dare!", RED, now)
        end
        sure_until, asking = cfg.goal == "corrupt" and (auto and math.huge or BETS[bet].n and now + WARM_MS) or -math.huge, false
        say(auto and "AUTO is on. Lean back." or BETS[bet].n and "Good luck, Exile..." or "MAX BET?! Absolute mad lad.", YELLOW, now)
        begin(now)
    end

    local function stop_auto()
        auto = false
        if sure_for == "auto" then sure_until, asking = -math.huge, false end
    end

    local function move_reels(now, dt, still)
        for _, reel in ipairs(reels) do
            if state == "spin" or state == "show" and now < reel.at then
                reel.pos += SPEED * dt
                reel.fast = true
            elseif state == "show" then
                if not reel.from then
                    reel.from = math.min(reel.pos, reel.to - 3)
                    reel.pos = reel.from
                end
                local t = still and 1 or math.min(1, (now - reel.at) / reel.ms)
                reel.pos = reel.from + (reel.to - reel.from) * settle(t)
                reel.fast, reel.tease = t < 0.4, reel.tease and t < 1
            else
                reel.fast, reel.tease = false, false
            end
        end
    end

    local function update(now, still)
        if auto and now - last_at > AWAY_MS then stop_auto() end
        local dt = math.min(100, now - last_at) / 1000
        last_at = now
        listen(now)
        local run = Engine.run
        local bulk = run ~= nil and run.total > 1 or #queue > 1
        if state == "rest" and (run or #queue > 0) then
            state, state_at, gamble, show = "spin", now, nil, nil
        elseif state == "spin" and now - state_at >= PACE[bulk].spin then
            if #queue > 0 then
                local result, hidden = take_result()
                begin_show(result, hidden, now, bulk)
            elseif not run then
                stop_auto()
                begin_show(nil, {}, now, false)
            end
        elseif state == "show" then
            if now >= show.finish and not show.told then reveal(now) end
            if now >= show.over then
                if run or #queue > 0 then
                    if bulk then collect() end
                    show, state, state_at = nil, "spin", now
                else
                    state = "rest"
                    save()
                end
            end
        end
        move_reels(now, dt, still)
        for i = #coins, 1, -1 do
            if now - coins[i].at > 2400 then table.remove(coins, i) end
        end
        if gamble and gamble.card and now - gamble.at > CARD_MS then
            gamble.card = nil
            if win == 0 or gamble.left == 0 then
                if win > 0 then say("The machine has seen enough. Well played.", GREEN, now) end
                collect()
                gamble = nil
            end
        end
        local ease = 1 - math.exp(-dt * 7)
        shown_win += (win - shown_win) * ease
        shown_credit += (book.credit - shown_credit) * ease
        if math.abs(win - shown_win) < 1 then shown_win = win end
        if math.abs(book.credit - shown_credit) < 1 then shown_credit = book.credit end
        if run or state ~= "rest" then return end
        Engine.last = nil
        local note = Engine.note
        if note and note ~= noted and note.kind ~= "success" and now - note.at < NOTE_MS then
            noted = note
            say(note.text, note.kind == "error" and RED or ORANGE, now)
        elseif auto and not asking and not Engine.scan and Engine.ready and Engine.open then
            press(now)
        elseif not gamble and not asking and now - message_at > IDLE_MS then
            say(win > 0 and "GAMBLE it or take it. You know you want to." or pick(IDLE), YELLOW, now)
        elseif asking and now > sure_until then
            asking = false
            if auto then stop_auto() end
        end
    end

    local function guess(red, now)
        if not gamble or gamble.card or win == 0 then return end
        local is_red = math.random(2) == 1
        gamble.card, gamble.at = { red = is_red, suit = math.random(2) }, now
        gamble.left -= 1
        table.insert(history, 1, is_red)
        history[7] = nil
        if is_red == red then
            win *= 2
            throw_coins(8, now)
            say("DOUBLED!  " .. dots(win) .. ". Again?", GREEN, now)
        else
            win = 0
            say("Gone. All of it. The machine burps.", RED, now)
        end
    end

    local function draw_symbol(p, k, x, y, symbol, fast, lit)
        local grow = 1 + 0.14 * lit
        local w, h = SIZE * k * grow * (fast and 0.94 or 1), SIZE * k * grow * (fast and 1.3 or 1)
        local shade = fast and 150 or 255
        local color = LETTER[symbol]
        if color then
            local size = (symbol == "10" and 62 or 74) * k * grow
            p:text(x, y - size * 0.64, symbol, { size = size, font = "bold", align = "center", color = alpha(color, shade), outline = alpha(WHITE, fast and 90 or 235) })
        elseif symbol == "book" then
            p:circle(x, y, 52 * k * grow, { color = alpha(YELLOW, fast and 90 or 170 + 60 * lit), edge = alpha(ORANGE, 0) })
            local path = Art.base("Metadata/Items/Maps/MapKeyTier16")
            if path then p:image(x - w / 2, y - h / 2 - 6 * k, path, { width = w, height = h, tint = alpha(WHITE, shade) }) end
            if not fast then p:text(x, y + 24 * k, "BOOK", { size = 19 * k, font = "bold", align = "center", color = YELLOW, outline = alpha(WINE, 255) }) end
        else
            local path = Art.base(Orbs.ORB[symbol].id)
            if path then p:image(x - w / 2, y - h / 2, path, { width = w, height = h, tint = alpha(WHITE, shade) }) end
        end
    end

    local function lit_cells(now)
        if not show or not show.told or not show.result then return nil end
        local r, out = show.result, {}
        if r.line then
            for c = 1, r.line.n do out[c * 10 + Reels.LINES[r.line.line][c]] = true end
        elseif r.top then
            for c = 1, 5 do
                for row = 1, 3 do
                    if r.grid[c][row] == "book" then out[c * 10 + row] = true end
                end
            end
        else
            return nil
        end
        return out, 0.5 + 0.5 * math.sin(now / 90)
    end

    local function draw_screen(p, X, k, now, dy)
        local lit, glow = lit_cells(now)
        local y0 = SCREEN_Y * k + dy
        for c, reel in ipairs(reels) do
            local x = X(SCREEN_X + (c - 1) * STEP)
            p:rect(x, y0, REEL_W * k, SCREEN_H * k, { gradient = { { 34, 30, 120, 255 }, { 12, 12, 58, 255 } }, vertical = true })
            if reel.tease then p:rect(x, y0, REEL_W * k, SCREEN_H * k, { color = alpha(YELLOW, 50 + 40 * math.sin(now / 45)) }) end
            local base = math.floor(reel.pos)
            local part = reel.pos - base
            for i = -2, 2 do
                local at = (1.5 + part - i) * ROW
                if at > -40 and at < SCREEN_H + 40 then
                    local row = 2 - i
                    local on = lit and part < 0.01 and lit[c * 10 + row] and glow or 0
                    if on > 0 then p:rect(x + 3 * k, y0 + (at - ROW / 2 + 3) * k, (REEL_W - 6) * k, (ROW - 6) * k, { color = alpha(YELLOW, 40 + 70 * on), rounding = 8 * k }) end
                    draw_symbol(p, k, x + REEL_W * k / 2, y0 + at * k, cell(reel, base + i), reel.fast, on)
                end
            end
            for i in pairs(reel.cells) do
                if i < base - 4 then reel.cells[i] = nil end
            end
        end
    end

    local function line_point(X, k, dy, c, row)
        return { X(SCREEN_X + (c - 1) * STEP + REEL_W / 2), (SCREEN_Y + (row - 0.5) * ROW) * k + dy }
    end

    local function draw_lines(p, X, k, now, dy)
        local r = show and show.told and show.result
        if not r then return end
        if r.line then
            local color, points = LINE_COLOR[r.line.line], {}
            local rows = Reels.LINES[r.line.line]
            points[1] = { X(SCREEN_X - 4), (SCREEN_Y + (rows[1] - 0.5) * ROW) * k + dy }
            for c = 1, 5 do points[c + 1] = line_point(X, k, dy, c, rows[c]) end
            points[7] = { X(SCREEN_X + SCREEN_W + 4), (SCREEN_Y + (rows[5] - 0.5) * ROW) * k + dy }
            p:polyline(points, { color = alpha(NIGHT, 160), thickness = 9 * k })
            p:polyline(points, { color = color, thickness = 5 * k })
        end
        local lit = lit_cells(now)
        local color = r.line and LINE_COLOR[r.line.line] or YELLOW
        if lit and math.floor(now / 160) % 3 > 0 then
            for key in pairs(lit) do
                local c, row = key // 10, key % 10
                p:rect(X(SCREEN_X + (c - 1) * STEP + 3), (SCREEN_Y + (row - 1) * ROW + 3) * k + dy, (REEL_W - 6) * k, (ROW - 6) * k, { color = alpha(NIGHT, 0), border = color, border_width = 4 * k, rounding = 8 * k })
            end
        end
    end

    local function draw_box(p, X, k, now, dy, plain)
        local x, w = X(BOX_X), BOX_W * k
        local hot = now - vaal_at < 900
        local top, low = hot and RED or BLUE, hot and WINE or NAVY
        p:rect(x, 6 * k + dy, w, (SCREEN_Y - 6) * k, { gradient = { top, low }, vertical = true, rounding = 24 * k })
        p:rect(x, (SCREEN_Y - 26) * k + dy, w, 26 * k, { color = low })
        local under = SCREEN_Y + SCREEN_H
        p:rect(x, under * k + dy, w, (HEIGHT - 6 - under) * k, { gradient = { low, top }, vertical = true, rounding = 24 * k })
        p:rect(x, under * k + dy, w, 26 * k, { color = low })
        p:rect(x, SCREEN_Y * k + dy - 0.5, (SCREEN_X - BOX_X) * k, SCREEN_H * k + 1, { color = low })
        p:rect(X(SCREEN_X + SCREEN_W) - 0.5, SCREEN_Y * k + dy - 0.5, (BOX_X + BOX_W - SCREEN_X - SCREEN_W) * k + 0.5, SCREEN_H * k + 1, { color = low })
        for c = 1, plain and 0 or 4 do p:rect(X(SCREEN_X + c * STEP - 5), SCREEN_Y * k + dy, 5 * k, SCREEN_H * k, { gradient = { SILVER, STEEL } }) end
        p:rect(X(SCREEN_X - 5), (SCREEN_Y - 5) * k + dy, (SCREEN_W + 10) * k, (SCREEN_H + 10) * k, { color = alpha(NIGHT, 0), border = SILVER, border_width = 5 * k, rounding = 8 * k })
        p:rect(x, 6 * k + dy, w, (HEIGHT - 12) * k, { color = alpha(NIGHT, 0), border = hot and RED or SKY, border_width = 3, rounding = 24 * k })
        local r = show and show.told and show.result
        for i = 1, #Reels.LINES do
            local left = i % 2 == 1
            local tx, ty = left and BOX_X + 14 or SCREEN_X + SCREEN_W + 12, SCREEN_Y + 8 + (i - 1) // 2 * 64
            local on = r and r.line and r.line.line == i
            p:rect(X(tx), ty * k + dy, 34 * k, 50 * k, { color = on and WHITE or LINE_COLOR[i], rounding = 7 * k, border = alpha(NIGHT, 180), border_width = 1.5 })
            p:text(X(tx + 17), (ty + 12) * k + dy, tostring(i), { size = 20 * k, font = "bold", align = "center", color = NIGHT })
        end
    end

    local function draw_title(p, X, k, now, dy, still)
        local r = show and show.told and show.result
        local hot = now - vaal_at < 900
        local title = r and r.top and "10 FREE GAMES" or free > 0 and "FREE GAMES:  " .. free .. "   x" .. FREE_TIMES or hot and "ALL ON RED!" or "BOOK OF VAAL"
        local wild = r and (r.top or r.line and r.line.n == 5)
        local bounce = not still and wild and math.sin(now / 60) * 4 or 0
        p:text(X(WIDTH / 2), (17 + bounce) * k + dy, title, { size = 50 * k, font = "bold", align = "center", color = wild and math.floor(now / 90) % 2 == 0 and WHITE or YELLOW, outline = RED })
        local step = still and 0 or math.floor(now / (wild and 60 or Engine.run and 120 or 340))
        for i = 0, 8 do
            for _, sign in ipairs({ -1, 1 }) do
                local on = (i + step) % 3 == 0
                p:circle(X(WIDTH / 2 + sign * (258 + i * 21)), 47 * k + dy, (on and 7 or 5) * k, { color = on and WHITE or alpha(YELLOW, 90), border = alpha(ORANGE, on and 255 or 120), border_width = 1.5 })
            end
        end
    end

    local function field(p, X, k, dy, x, w, label, value, bright)
        local y = 466 * k + dy
        p:rect(X(x), y, w * k, 54 * k, { color = { 14, 2, 4, 255 }, rounding = 7 * k, border = bright and YELLOW or STEEL, border_width = bright and 2.5 or 1.5 })
        p:text(X(x + 10), y + 5 * k, label, { size = 11 * k, font = "bold", color = SILVER })
        local opts = { size = 29 * k, font = "bold" }
        p:text(X(x + w - 12), y + 14 * k, fit(p, value, (w - 20) * k, opts), { size = 29 * k, font = "bold", align = "right", color = DIGIT, shadow = true })
    end

    local function draw_panel(p, X, k, now, dy)
        local y = 426 * k + dy
        p:rect(X(SCREEN_X), y, SCREEN_W * k, 32 * k, { color = NIGHT, rounding = 6 * k })
        local text = Engine.scan and Engine.scan.text or Engine.run and state == "spin" and now - message_at > 1700 and Engine.run.text .. "..." or message
        local opts = { size = 17 * k, font = "bold" }
        p:text(X(WIDTH / 2), y + 6 * k, fit(p, text, (SCREEN_W - 20) * k, opts), { size = 17 * k, font = "bold", align = "center", color = tone })
        local blink = win > 0 and state == "rest" and math.floor(now / 350) % 2 == 0
        field(p, X, k, dy, 120, 210, "CREDIT", dots(shown_credit))
        field(p, X, k, dy, 340, 130, "BET", dots(COST * (auto and 1 or BETS[bet].n or Engine.ready and math.max(1, Engine.count.roll) or 1)))
        field(p, X, k, dy, 480, 210, "WIN", dots(shown_win), blink)
        field(p, X, k, dy, 700, 110, "MAPS", tostring(Engine.ready and Engine.count.roll or 0))
        field(p, X, k, dy, 820, 100, "ORBS USED", dots(burned))
    end

    local function button(p, X, k, now, dy, x, w, label, look, active, run)
        local y, h = 534 * k + dy, 64 * k
        local over, clicked = p:hit(X(x), y, w * k, h)
        local color = look == "start" and RED or look == "go" and GREEN or look == "gold" and ORANGE or BLUE
        local blink = look == "start" and active and 0.5 + 0.5 * math.sin(now / 170) or look == "gold" and active and 0.5 + 0.5 * math.sin(now / 90) or 0
        if active and (blink > 0 or over) then p:glow(X(x), y, w * k, h, { color = alpha(color, 70 + 130 * math.max(blink, over and 1 or 0)), size = 14, rounding = 14 * k }) end
        p:rect(X(x), y, w * k, h, { color = alpha(NIGHT, 255), rounding = 14 * k })
        local press_in = over and active and 3 * k or 0
        p:rect(X(x) + 3 * k, y + 2 * k + press_in, w * k - 6 * k, h - 9 * k, { gradient = active and { mood_of(color, WHITE, 0.25 + 0.25 * blink), color } or { STEEL, NAVY }, vertical = true, rounding = 12 * k, border = alpha(WHITE, active and 170 or 50), border_width = 1.5 })
        local size = (look == "start" and 28 or 16) * k
        local opts = { size = size, font = "bold" }
        p:text(X(x + w / 2), y + press_in + h / 2 - size * 0.72, fit(p, label, (w - 14) * k, opts), { size = size, font = "bold", align = "center", color = active and WHITE or MUTED, shadow = true })
        if clicked and active then run(now) end
    end

    local function draw_buttons(p, X, k, now, dy)
        local busy = Engine.run or Engine.scan
        local free_hands = not busy and state == "rest" and not other.busy()
        local loaded = Engine.ready and Engine.open
        for i, b in ipairs(BETS) do
            button(p, X, k, now, dy, 120 + (i - 1) * 92, 86, b.label, bet == i and not auto and "go" or "flat", free_hands, function()
                bet = i
                stop_auto()
                asking = false
            end)
        end
        button(p, X, k, now, dy, 396, 96, auto and "AUTO ON" or "AUTO", auto and "go" or "flat", auto or free_hands and loaded, function()
            if auto then
                stop_auto()
                return say("AUTO is off.", YELLOW, now)
            end
            auto, asking = true, false
            press(now)
        end)
        local to_sort = loaded and Engine.count.sort or 0
        if win == 0 and to_sort > 0 and free_hands then
            button(p, X, k, now, dy, 498, 122, "MOVE " .. to_sort, "flat", true, Engine.sort)
        else
            button(p, X, k, now, dy, 498, 122, "GAMBLE", "gold", free_hands and win > 0 and not gamble and not auto, function()
                gamble = { left = GAMBLES }
                say("RED or BLACK? This only risks points, never your maps.", YELLOW, now)
            end)
        end
        button(p, X, k, now, dy, 626, 86, "REFILL", "flat", free_hands and loaded, Engine.load)
        if busy then
            button(p, X, k, now, dy, 718, 202, "STOP", "start", true, function()
                stop_auto()
                Engine.stop()
            end)
        elseif gamble then
            button(p, X, k, now, dy, 718, 202, "COLLECT", "go", not gamble.card, function()
                say(dots(win) .. " points collected. Coward. Smart coward.", GREEN, now)
                collect()
                gamble = nil
            end)
        else
            button(p, X, k, now, dy, 718, 202, not loaded and "LOAD MAPS" or asking and "DO IT!" or "START", "start", free_hands, press)
        end
        p:text(X(WIDTH / 2), 608 * k + dy, "Points are just for fun. Orbs and waystones are real, with your goal and mods from the Waystones tab.", { size = 11 * k, align = "center", color = alpha(SILVER, 170) })
    end

    local function heart(p, x, y, s, color, down)
        local d = down and -1 or 1
        p:circle(x - s * 0.27, y - s * 0.15 * d, s * 0.3, { color = color })
        p:circle(x + s * 0.27, y - s * 0.15 * d, s * 0.3, { color = color })
        p:polyline({ { x - s * 0.53, y - s * 0.02 * d }, { x + s * 0.53, y - s * 0.02 * d }, { x, y + s * 0.62 * d } }, { fill = color, color = color, closed = true, thickness = 1 })
    end

    local function draw_suit(p, x, y, s, red, suit)
        local color = red and RED or { 14, 14, 20, 255 }
        if red and suit == 1 then
            heart(p, x, y, s, color)
        elseif red then
            p:polyline({ { x, y - s * 0.62 }, { x + s * 0.45, y }, { x, y + s * 0.62 }, { x - s * 0.45, y } }, { fill = color, color = color, closed = true, thickness = 1 })
        else
            if suit == 1 then
                heart(p, x, y - s * 0.02, s, color, true)
            else
                for _, c in ipairs({ { 0, -0.3 }, { -0.29, 0.12 }, { 0.29, 0.12 } }) do p:circle(x + s * c[1], y + s * c[2], s * 0.28, { color = color }) end
            end
            p:polyline({ { x, y }, { x + s * 0.2, y + s * 0.62 }, { x - s * 0.2, y + s * 0.62 } }, { fill = color, color = color, closed = true, thickness = 1 })
        end
    end

    local function draw_gamble(p, X, k, now, dy)
        local y = SCREEN_Y * k + dy
        p:rect(X(SCREEN_X), y, SCREEN_W * k, SCREEN_H * k, { gradient = { { 24, 60, 40, 255 }, { 4, 20, 14, 255 } }, vertical = true })
        p:text(X(300), y + 18 * k, "GAMBLE AMOUNT", { size = 13 * k, font = "bold", align = "center", color = SILVER })
        p:text(X(300), y + 34 * k, dots(win), { size = 34 * k, font = "bold", align = "center", color = YELLOW })
        p:text(X(740), y + 18 * k, "GAMBLE TO WIN", { size = 13 * k, font = "bold", align = "center", color = SILVER })
        p:text(X(740), y + 34 * k, dots(win * 2), { size = 34 * k, font = "bold", align = "center", color = YELLOW })
        local card = gamble.card
        local cx, cy, w, h = X(WIDTH / 2), y + 176 * k, 128 * k, 178 * k
        local red = card and card.red
        if not card then red = math.floor(now / 90) % 2 == 0 end
        p:glow(cx - w / 2, cy - h / 2, w, h, { color = alpha(red and RED or SKY, 170), size = 22, rounding = 12 * k })
        if card then
            p:rect(cx - w / 2, cy - h / 2, w, h, { color = WHITE, rounding = 12 * k })
            draw_suit(p, cx, cy, 84 * k, card.red, card.suit)
        else
            p:rect(cx - w / 2, cy - h / 2, w, h, { gradient = red and { RED, WINE } or { STEEL, NIGHT }, vertical = true, rounding = 12 * k, border = WHITE, border_width = 5 * k })
            p:text(cx, cy - 34 * k, "?", { size = 58 * k, font = "bold", align = "center", color = WHITE })
        end
        for i, b in ipairs({ { "RED", true, 300 }, { "BLACK", false, 740 } }) do
            local bx, by, bw, bh = X(b[3] - 100), y + 118 * k, 200 * k, 110 * k
            local over, clicked = p:hit(bx, by, bw, bh)
            local free_now = not card
            p:rect(bx, by, bw, bh, { gradient = b[2] and { RED, WINE } or { STEEL, NIGHT }, vertical = true, rounding = 18 * k, border = alpha(over and free_now and YELLOW or WHITE, free_now and 230 or 70), border_width = over and 4 or 2 })
            p:text(bx + bw / 2, by + 36 * k, b[1], { size = 32 * k, font = "bold", align = "center", color = alpha(WHITE, free_now and 255 or 110) })
            if clicked and free_now then guess(b[2], now) end
        end
        for i, was_red in ipairs(history) do
            local hx = X(WIDTH / 2 + (i - (#history + 1) / 2) * 34)
            p:rect(hx - 13 * k, y + 282 * k, 26 * k, 34 * k, { color = WHITE, rounding = 4 * k })
            draw_suit(p, hx, y + 299 * k, 17 * k, was_red, 1)
        end
    end

    local function draw_coins(p, X, k, now, dy)
        for _, c in ipairs(coins) do
            local t = (now - c.at) / 1000
            local x, y = c.x + c.vx * t, c.y + c.vy * t + GRAVITY * t * t / 2
            if y > 14 and y < HEIGHT - 14 and x > -20 and x < WIDTH + 20 then
                local thin = math.abs(math.sin(t * 9 + c.spin))
                p:rect(X(x) - 10 * k * thin, y * k + dy - 10 * k, math.max(2, 20 * k * thin), 20 * k, { color = YELLOW, rounding = 10 * k, border = ORANGE, border_width = 2 })
            end
        end
    end

    function Page.draw()
        kit.canvas(nil, HEIGHT, function(p)
            local still = Skin.theme().reduce_motion
            local now = core.get_update_time()
            update(now, still)
            local width = p:size()
            local k = math.min(1, width / WIDTH)
            local jolt = not still and math.max(0, 1 - (now - shake_at) / SHAKE_MS) * 8 or 0
            local left = (width - WIDTH * k) / 2 + math.sin(now * 0.12) * jolt
            local dy = math.cos(now * 0.15) * jolt * 0.5
            local function X(x) return left + x * k end
            p:glow(X(BOX_X), 6 * k, BOX_W * k, (HEIGHT - 12) * k, { color = alpha(now - vaal_at < 900 and RED or SKY, Engine.run and 150 or 90), size = 24, rounding = 24 * k })
            if gamble then draw_gamble(p, X, k, now, dy) else draw_screen(p, X, k, now, dy) end
            draw_box(p, X, k, now, dy, gamble)
            if not gamble then draw_lines(p, X, k, now, dy) end
            draw_title(p, X, k, now, dy, still)
            draw_panel(p, X, k, now, dy)
            draw_buttons(p, X, k, now, dy)
            draw_coins(p, X, k, now, dy)
        end)
    end

    return Page
end
