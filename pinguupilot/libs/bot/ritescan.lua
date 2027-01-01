local King = require("bot.king")
local Rite = require("bot.rite")

local S = { active = false, note = nil, tries = 0, results = {}, proven = false, done = false }

local STEP_MS, PRESS_MS, WAIT_MS, LABEL_MS, SETTLE_MS = 100, 1500, 12000, 2000, 600
local EXPAND = 200
local KEEP = 40
local MAX_TROUBLE = 5

local SHARES = {
    RitualRiteOtherMapsIncreasedTribute = 0.25,
    RitualRiteOtherMapsRerollCost = 0.15,
    RitualRiteOtherMapsFreeRerolls = 0.15,
    RitualRiteOtherMapsRewardsAmount = 0.20,
    RitualRiteOtherMapsAdditionalPacks = 0.15,
}
local MORE_REROLLS = 0.15

local g, st = nil, nil
local prices = {}

local function key_of(p)
    return p.x .. "," .. p.y
end

local function price(name)
    if prices[name] == nil then
        local singular = name:gsub("^Orbs of", "Orb of"):gsub(" Orbs of", " Orb of"):gsub(" Orbs$", " Orb")
        for _, n in ipairs({ name, singular }) do
            local ok, p = pcall(core.economy.get_price, n)
            if ok and type(p) == "table" and tonumber(p.divine) then
                prices[name] = tonumber(p.divine)
                break
            end
        end
        if prices[name] == nil then
            if singular == "Divine Orb" then return 1 end
            prices[name] = false
        end
    end
    return prices[name] or nil
end

function S.worth(line, maps)
    local text = Rite.plain(line)
    local what = text:match("Foretold Bounty: (.+)$")
    if what then
        local n, name = what:match("^(%d+) (.+)$")
        local each = price(name or what)
        return each and each * (tonumber(n) or 1) or 0, each == nil
    end
    local one = (tonumber(King.settings().rite_map_worth) or 1) * math.max(0, maps - 1)
    for _, w in ipairs(Rite.WANTED) do
        if Rite.matches(w, text) then return one * (SHARES[w.mod] or 0) end
    end
    local low = text:lower()
    if low:find("additional", 1, true) and low:find("reroll", 1, true) then return one * MORE_REROLLS end
    return 0, true
end

local function read_text(raw)
    local lines, value, open = {}, 0, false
    for line in tostring(raw or ""):gmatch("[^\n]+") do
        local plain = Rite.plain(line)
        if plain ~= "" then
            local v, unknown = S.worth(plain, g.maps)
            lines[#lines + 1] = { raw = plain, text = plain:gsub("^Foretold %a+: ", ""), bounty = plain:find("Foretold Bounty", 1, true) ~= nil, value = v, unknown = unknown == true }
            value += v
            open = open or unknown == true
        end
    end
    return lines, value, open
end

local function higher(a, b)
    if a.value ~= b.value then return a.value > b.value end
    return a.seq < b.seq
end

local function push(depth, e)
    g.seq += 1
    e.seq = g.seq
    local h = g.heaps[depth]
    if not h then
        h = {}
        g.heaps[depth] = h
    end
    local i = #h + 1
    h[i] = e
    while i > 1 do
        local up = i // 2
        if not higher(h[i], h[up]) then break end
        h[i], h[up] = h[up], h[i]
        i = up
    end
end

local function pop(depth)
    local h = g.heaps[depth]
    local top = h[1]
    local last = table.remove(h)
    if #h > 0 then
        h[1] = last
        local i = 1
        while true do
            local a, b, best = i * 2, i * 2 + 1, i
            if h[a] and higher(h[a], h[best]) then best = a end
            if h[b] and higher(h[b], h[best]) then best = b end
            if best == i then break end
            h[i], h[best] = h[best], h[i]
            i = best
        end
    end
    return top
end

local function rest(depth)
    local sum = 0
    for d = depth + 1, g.maps - 1 do sum += g.best[d] or 0 end
    return sum
end

local function has(cells, key)
    return table.find(cells, key) ~= nil
end

local function path_key(cells, n)
    return table.concat(cells, " ", 1, n or #cells)
end

local function kids_of(cells)
    return g.exact[path_key(cells)] or g.trust and g.learned[#cells .. "|" .. cells[#cells]] or nil
end

local function grow(e, kid)
    local cells = table.clone(e.cells)
    cells[#cells + 1] = kid.key
    local parts = table.clone(e.parts)
    parts[#parts + 1] = kid
    return { cells = cells, parts = parts, value = e.value + kid.value }
end

local function next_goal()
    for _ = 1, EXPAND do
        local at, bound = nil, -1
        for d = g.maps - 1, 0, -1 do
            local h = g.heaps[d]
            if h and h[1] and h[1].value + rest(d) > bound then at, bound = d, h[1].value + rest(d) end
        end
        if not at then return nil, "all" end
        local e = pop(at)
        if at == g.maps - 1 then
            if g.verified[path_key(e.cells)] then return nil, "proven" end
            return e
        end
        local kids = kids_of(e.cells)
        if not kids then return e end
        for _, kid in ipairs(kids) do
            if not has(e.cells, kid.key) then push(at + 1, grow(e, kid)) end
        end
    end
    return nil, "more"
end

local function say(text)
    if S.note ~= text then core.log("Rite scan: " .. text) end
    S.note = text
end

local function go(phase, now)
    st.phase, st.since, st.pressed = phase, now, nil
end

local function summary()
    local top = S.results[1]
    return top and string.format(", the best is worth about %.2f Divine", top.value) or ""
end

local function export()
    local out = {}
    for i, r in ipairs(S.results) do
        local parts = {}
        for _, kid in ipairs(r.parts) do
            for _, l in ipairs(kid.lines) do parts[#parts + 1] = string.format("%s (%.2f%s)", l.text, l.value, l.unknown and ", no price" or "") end
        end
        out[i] = string.format("%d. %.2f | %s | %s", i, r.value, table.concat(parts, " | "), path_key(r.cells))
    end
    for d = 1, (g and g.maps or 1) - 1 do
        local seen = {}
        for text, v in pairs(g.pools[d] or {}) do seen[#seen + 1] = string.format("%s = %.2f", text, v) end
        table.sort(seen)
        out[#out + 1] = "step " .. d .. ": " .. table.concat(seen, " | ")
    end
    core.storage.export_file("rite_paths.txt", table.concat(out, string.char(10)))
end

local function finish(text, done)
    st.finish, S.done = text, done == true
    export()
    go("close", core.get_update_time())
end

function S.stop(why)
    if not S.active then return end
    S.active = false
    say(why)
end

local function selection()
    local sel = core.endgame.get_selection()
    return sel and sel.mode == "ritual" and sel or nil
end

function S.start(auto)
    if S.active or Rite.active then return false end
    S.auto, S.done = auto == true, false
    local area = core.object_manager.get_current_area()
    if not area or area:get_id() ~= King.AREA then
        say("Go to Caer Tarth first and stand next to the statue")
        return false
    end
    if not core.endgame.pick_selection_node or not core.world_labels.press then
        say("Update Unlisted first, this needs the newest version")
        return false
    end
    if Rite.heads() == 0 then
        say("There is no Head of the King in your bag")
        return false
    end
    prices = {}
    g = { seq = 0, heaps = {}, best = {}, pools = {}, exact = {}, learned = {}, verified = {}, ids = {}, names = {}, shown = {}, trust = true, conflicts = 0, trouble = 0, worth = tonumber(King.settings().rite_map_worth) or 1 }
    S.active, S.tries, S.results, S.proven, S.heads = true, 0, {}, false, Rite.heads()
    st = { at = -math.huge }
    say("Starting")
    go("attach", core.get_update_time())
    return true
end

local PHASES = {}

function PHASES.attach(now)
    local sel = selection()
    if sel then return go(#sel.selected > 0 and "close" or "start", now) end
    if now - st.since > WAIT_MS then return S.stop("The map selection does not open: " .. tostring(st.why or "no answer")) end
    if st.pressed and now - st.pressed < PRESS_MS then return end
    st.pressed = now
    local _, why = Rite.press_statue()
    st.why = why
end

local function push_starts()
    g.heaps = {}
    for _, key in ipairs(g.starts) do push(0, { cells = { key }, parts = {}, value = 0 }) end
end

local function load_starts(sel, now)
    local n = 0
    for _, p in ipairs(sel.possible) do
        if p.id then n += 1 end
    end
    if st.loaded ~= n then st.loaded, st.loaded_at = n, now end
    if n == 0 or now - st.loaded_at < SETTLE_MS then
        if n == 0 and now - st.since > WAIT_MS then S.stop("No map can be picked") end
        return false
    end
    g.maps = #sel.selected + (tonumber(sel.remaining) or 0)
    if g.maps < 3 then
        S.stop("The number of maps to pick is not readable")
        return false
    end
    local ids, open = {}, {}
    for _, p in ipairs(sel.possible) do ids[#ids + 1] = p.id end
    for _, node in ipairs(core.endgame.get_nodes({ ids = ids }) or {}) do
        open[node.x .. "," .. node.y] = node.state ~= nil and node.state.traversable == true
        g.names[node.x .. "," .. node.y] = node.area_name or node.name
    end
    local starts = {}
    for _, p in ipairs(sel.possible) do
        if p.id then starts[#starts + 1] = key_of(p) end
    end
    table.sort(starts, function(a, b)
        if open[a] ~= open[b] then return open[a] == true end
        return a < b
    end)
    g.starts = starts
    push_starts()
    core.log("Rite scan: " .. #starts .. " start maps, " .. g.maps .. " maps in a path")
    return true
end

local function trouble(why, now)
    g.trouble += 1
    core.log("Rite scan: " .. why)
    if g.trouble >= MAX_TROUBLE then return finish("Stopped: " .. why) end
    go("close", now)
end

local function pick(key, sel, now)
    local left = sel.remaining
    if type(left) ~= "number" or left < 2 or #sel.selected + left ~= g.maps or #sel.selected > g.maps - 2 then
        finish("Stopped: the next click could use the head")
        return false
    end
    local id = nil
    for _, p in ipairs(sel.possible) do
        if key_of(p) == key then id = p.id end
    end
    if not id then return false, "not selectable" end
    local r, why = core.endgame.pick_selection_node(id)
    if r and r.buffered == true then
        st.picked = #sel.selected + 1
        go("read", now)
        return true
    end
    if r and r.sent then
        S.stop("The game sent a path although maps were missing, please check your head")
        return false
    end
    return false, tostring(why)
end

function PHASES.start(now)
    local sel = selection()
    if not sel then return go("attach", now) end
    if #sel.selected > 0 then return go("close", now) end
    if not g.starts and not load_starts(sel, now) then return end
    if S.tries >= (tonumber(King.settings().rite_scan_tries) or 60) then return finish("Looked at " .. S.tries .. " of many paths" .. summary(), true) end
    if not st.goal then
        local goal, why = next_goal()
        if why == "more" then return end
        if not goal then
            S.proven = true
            return finish((why == "proven" and "Done after " .. S.tries .. " tries, no path can be better" or "Done, every path was looked at") .. summary(), true)
        end
        st.goal = goal
    end
    local ok, why = pick(st.goal.cells[1], sel, now)
    if ok then
        S.tries += 1
        st.walk = { cells = { st.goal.cells[1] }, parts = {}, value = 0 }
        say("Try " .. S.tries .. summary())
    elseif S.active and st.phase == "start" and now - st.since > WAIT_MS then
        st.goal = nil
        trouble("a start map was refused: " .. tostring(why), now)
    end
end

local function learn(options)
    local cells = st.walk.cells
    local depth, kids = #cells, {}
    g.pools[depth] = g.pools[depth] or {}
    for i, p in ipairs(options) do
        local lines, value, open = read_text(p.foretold_text)
        kids[i] = { key = key_of(p), lines = lines, value = value, open = open, raw = Rite.plain(p.foretold_text or "") }
        g.best[depth] = math.max(g.best[depth] or 0, value)
        g.pools[depth][kids[i].raw] = value
        g.ids[kids[i].key] = p.id
    end
    local place = depth .. "|" .. cells[depth]
    local old = g.learned[place]
    if old and g.trust then
        local was = {}
        for _, kid in ipairs(old) do was[kid.key] = kid.raw end
        for _, kid in ipairs(kids) do
            if was[kid.key] ~= nil and was[kid.key] ~= kid.raw then
                g.trust, g.conflicts, st.goal = false, g.conflicts + 1, nil
                push_starts()
                core.log("Rite scan: the bonus of a map depends on the way to it, looking at every way on its own")
                break
            end
        end
    end
    g.learned[place] = kids
    g.exact[path_key(cells)] = kids
    return kids
end

local function keep(e)
    g.verified[path_key(e.cells)] = true
    local texts = {}
    for i, kid in ipairs(e.parts) do texts[i] = kid.raw end
    table.sort(texts)
    local sign = table.concat(texts, "|")
    if g.shown[sign] then return end
    g.shown[sign] = true
    S.results[#S.results + 1] = e
    table.sort(S.results, function(a, b) return a.value > b.value end)
    S.results[KEEP + 1] = nil
end

local function done_walking(now)
    local goal = st.goal
    st.goal = nil
    if goal and (#goal.parts == g.maps - 1 and g.verified[path_key(goal.cells)] or #goal.parts < g.maps - 1 and kids_of(goal.cells)) then push(#goal.parts, goal) end
    g.trouble = 0
    go("close", now)
end

function PHASES.read(now)
    local sel = selection()
    if not sel then return go("attach", now) end
    if #sel.selected ~= st.picked then
        if now - st.since > LABEL_MS then
            st.goal = nil
            trouble("a pick was not taken", now)
        end
        return
    end
    local options, read = {}, 0
    for _, p in ipairs(sel.possible) do
        if p.id then
            options[#options + 1] = p
            if p.foretold_text and p.foretold_text ~= "" then read += 1 end
        end
    end
    if #options == 0 or read < #options then
        if now - st.since < LABEL_MS then return end
    end
    if #options == 0 then return done_walking(now) end
    local kids = learn(options)
    if sel.remaining == 1 then
        for _, kid in ipairs(kids) do
            if not has(st.walk.cells, kid.key) then keep(grow(st.walk, kid)) end
        end
        return done_walking(now)
    end
    local want, best = st.goal and path_key(st.walk.cells) == path_key(st.goal.cells, math.min(#st.walk.cells, #st.goal.cells)) and st.goal.cells[#st.walk.cells + 1], nil
    for _, kid in ipairs(kids) do
        if kid.key == want then
            best = kid
            break
        end
        if not has(st.walk.cells, kid.key) and (not best or kid.value > best.value) then best = kid end
    end
    if not best then return done_walking(now) end
    local walk = grow(st.walk, best)
    local ok, why = pick(best.key, sel, now)
    if ok then
        st.walk = walk
    elseif S.active and st.phase == "read" then
        st.goal = nil
        trouble("the next map was refused: " .. tostring(why), now)
    end
end

function PHASES.close(now)
    if not selection() and core.endgame.is_open() ~= true then
        if st.finish then
            if Rite.heads() < S.heads then core.log_warning("Rite scan: a head is missing in the bag") end
            return S.stop(st.finish)
        end
        return go("attach", now)
    end
    if now - st.since > WAIT_MS then return S.stop("The map selection does not close, close it with Escape") end
    if st.pressed and now - st.pressed < PRESS_MS then return end
    st.pressed = now
    core.game_ui.close_panels()
end

function S.cancel()
    if S.active then finish("Stopped after " .. S.tries .. " tries" .. summary()) end
end

function S.tick(now, running)
    if not S.active or core.get_stage() ~= core.stage.IN_GAME or now - st.at < STEP_MS then return end
    st.at = now
    if running and not S.auto or Rite.active then return S.cancel() end
    local area = core.object_manager.get_current_area()
    if not area or area:get_id() ~= King.AREA then return S.stop("Stopped, you left Caer Tarth") end
    PHASES[st.phase](now)
end

local function dearer(a, b)
    return a.value > b.value
end

function S.revalue()
    local worth = tonumber(King.settings().rite_map_worth) or 1
    if not g or S.active or g.worth == worth then return end
    g.worth = worth
    for _, r in ipairs(S.results) do
        r.value = 0
        for _, kid in ipairs(r.parts) do
            kid.value = 0
            for _, l in ipairs(kid.lines) do
                l.value = (S.worth(l.raw, g.maps))
                kid.value += l.value
            end
            r.value += kid.value
        end
    end
    table.sort(S.results, dearer)
end

function S.route(result)
    local out = {}
    for i, key in ipairs(result.cells) do
        local x, y = key:match("^(-?%d+),(-?%d+)$")
        if g.names[key] == nil then
            local n = g.ids[key] and core.endgame.get_node(g.ids[key])
            g.names[key] = n and n.x == tonumber(x) and n.y == tonumber(y) and (n.area_name or n.name) or false
        end
        local part = result.parts[i - 1]
        local text = {}
        for _, l in ipairs(part and part.lines or {}) do text[#text + 1] = l.text end
        out[i] = { x = tonumber(x), y = tonumber(y), name = g.names[key] or "Map", text = part and table.concat(text, string.char(10)) or nil }
    end
    return out
end

return S
