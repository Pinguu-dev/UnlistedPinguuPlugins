local Store = require("bot.store")
local King = require("bot.king")

local R = { active = false, note = nil, rounds = 0 }

local AREA, HEAD = King.AREA, King.HEAD
local STATUE = "Metadata/Monsters/RitualWendigo/"
local ATTACH = "attach the head of the king"
local STEP_MS, PRESS_MS, WAIT_MS, LABEL_MS, SETTLE_MS, SHOW_MS = 100, 1500, 12000, 2000, 600, 2000
local MODE_FIELD, PINS_FIELD = 16, 24
local MAX_ROUNDS, AUTO_ROUNDS = 400, 150

R.WANTED = {
    { key = "rite_tribute", label = "Increased Tribute", mod = "RitualRiteOtherMapsIncreasedTribute", values = { 25 }, words = { "increased", "tribute" } },
    { key = "rite_cost", label = "Cheaper rerolls", mod = "RitualRiteOtherMapsRerollCost", values = { -20 }, words = { "reroll", "cost", "%" } },
    { key = "rite_free", label = "First reroll is free", mod = "RitualRiteOtherMapsFreeRerolls", values = { 1 }, words = { "no cost" } },
    { key = "rite_favours", label = "More Favours", mod = "RitualRiteOtherMapsRewardsAmount", values = { 20 }, words = { "increased", "favours", "%" } },
    { key = "rite_packs", label = "Extra Wildwood packs", mod = "RitualRiteOtherMapsAdditionalPacks", values = { 1 }, words = { "additional", "pack" } },
}

local st = {}

function R.plain(text)
    text = tostring(text):gsub("%[([^%]|]*)|([^%]]*)%]", "%2"):gsub("%[([^%]]*)%]", "%1"):gsub("<[^>]*>", ""):gsub("[{}]", "")
    return (text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

function R.matches(w, text)
    local low = R.plain(text):lower()
    if w.lines == nil then
        w.lines = {}
        for i, line in ipairs(core.data.mod_text(w.mod, w.values) or {}) do w.lines[i] = R.plain(line):lower() end
    end
    for _, line in ipairs(w.lines) do
        if line ~= "" and low:find(line, 1, true) then return true end
    end
    for _, word in ipairs(w.words) do
        if not low:find(word, 1, true) then return false end
    end
    return true
end

function R.judge(texts, cfg)
    local asked, met, have = 0, 0, {}
    for _, w in ipairs(R.WANTED) do
        if cfg[w.key] == true then
            asked += 1
            for _, t in ipairs(texts) do
                if R.matches(w, t) then
                    met += 1
                    have[#have + 1] = w.label
                    break
                end
            end
        end
    end
    return asked > 0 and (cfg.rite_any == true and met > 0 or met == asked), have
end

function R.best(options, texts, cfg)
    local best, score = nil, -1
    for _, o in ipairs(options) do
        local s = 0
        for i, w in ipairs(R.WANTED) do
            if o.foretold_text and R.matches(w, o.foretold_text) then
                local known = false
                for _, t in ipairs(texts) do known = known or R.matches(w, t) end
                s += (cfg[w.key] == true and not known and 100 or 1) * (#R.WANTED + 1 - i)
            end
        end
        if s > score then best, score = o, s end
    end
    return best
end

local function say(text)
    if R.note ~= text then core.log("Rite: " .. text) end
    R.note = text
end

local function go(phase, now)
    st.phase, st.since, st.pressed, st.loaded = phase, now, nil, nil
end

function R.stop(why)
    if not R.active then return end
    R.active = false
    say(why)
end

function R.asked()
    if King.by_value() then return true end
    for _, w in ipairs(R.WANTED) do
        if King.settings()[w.key] == true then return true end
    end
    return false
end

local function heads()
    local n = 0
    for _, i in ipairs(core.inventory.get_items("main") or {}) do
        if i.id == HEAD then n += i.stack or 1 end
    end
    return n
end

R.heads = heads

function R.start(auto)
    if R.active or require("bot.ritescan").active then return end
    R.auto, R.result = auto == true, false
    local area = core.object_manager.get_current_area()
    if not area or area:get_id() ~= AREA then return say("Go to Caer Tarth first and stand next to the statue") end
    if not core.endgame.pick_selection_node or not core.world_labels.press then return say("Update Unlisted first, this needs the newest version") end
    if heads() == 0 then return say("There is no Head of the King in your bag") end
    if not R.asked() then return say("Choose at least one bonus") end
    R.active, R.rounds = true, 0
    R.route, R.placed = nil, nil
    st = { at = -math.huge, tried = {}, seen = {}, best = {} }
    say("Starting")
    go("attach", core.get_update_time())
    return true
end

function R.take(result, auto)
    if R.active or require("bot.ritescan").active then return false end
    R.auto, R.result, R.changed = auto == true, false, false
    local area = core.object_manager.get_current_area()
    if not area or area:get_id() ~= AREA then
        say("Go to Caer Tarth first and stand next to the statue")
        return false
    end
    if heads() == 0 then
        say("There is no Head of the King in your bag")
        return false
    end
    R.active, R.rounds, R.route, R.placed = true, 0, nil, nil
    st = { at = -math.huge, tried = {}, seen = {}, best = {}, follow = result, again_left = 3 }
    say(string.format("Taking the path worth about %.2f Divine", result.value))
    go("attach", core.get_update_time())
    return true
end

local function changed(why)
    R.changed = true
    R.stop("That path is not there any more: " .. why)
    core.game_ui.close_panels()
end

local function selection()
    local sel = core.endgame.get_selection()
    return sel and sel.mode == "ritual" and sel or nil
end

function R.statue()
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = STATUE }) or {}) do
        for _, b in ipairs(core.world_labels.get_buttons(e) or {}) do
            if R.plain(b.text or ""):lower() == ATTACH then return e, b.index end
        end
    end
    return nil
end

local function press_statue()
    local e, index = R.statue()
    if not e then return false, "the statue is not in sight" end
    local r, err = core.world_labels.press(e, index)
    return r ~= nil and r ~= false, tostring(err)
end

R.press_statue = press_statue

local function signature(nodes)
    local out = {}
    for i, n in ipairs(nodes) do out[i] = n.x .. "," .. n.y end
    return table.concat(out, " ")
end

local PHASES = {}

function PHASES.attach(now)
    local sel = selection()
    if sel then return go(#sel.selected > 0 and "close" or "start", now) end
    if now - st.since > WAIT_MS then return R.stop("The map selection does not open: " .. tostring(st.why or "no answer")) end
    if st.pressed and now - st.pressed < PRESS_MS then return end
    st.pressed = now
    local ok, why = press_statue()
    st.why = why
    if ok then say("Attaching the head, try " .. R.rounds + 1) else core.log("Rite: the statue refused: " .. why) end
end

local function loading(sel, now)
    local n = 0
    for _, p in ipairs(sel.possible) do
        if p.id then n += 1 end
    end
    if st.loaded ~= n then st.loaded, st.loaded_at = n, now end
    if n == 0 then return now - st.since < WAIT_MS end
    return now - st.loaded_at < SETTLE_MS
end

local function next_start(sel)
    if st.ordered ~= st.loaded then
        st.ordered = st.loaded
        local ids = {}
        for _, p in ipairs(sel.possible) do ids[#ids + 1] = p.id end
        st.order = {}
        for _, n in ipairs(core.endgame.get_nodes({ ids = ids }) or {}) do
            st.order[#st.order + 1] = { id = n.id, x = n.x, y = n.y, name = tostring(n.name or n.area_name), open = n.state and n.state.traversable == true }
        end
        table.sort(st.order, function(a, b)
            if a.open ~= b.open then return a.open end
            return a.id < b.id
        end)
        core.log("Rite: " .. #sel.possible .. " start maps, " .. #st.order .. " loaded, " .. tostring(sel.remaining) .. " to pick")
    end
    local can = {}
    for _, p in ipairs(sel.possible) do
        if p.id then can[p.id] = true end
    end
    for _, n in ipairs(st.order) do
        if can[n.id] and not st.tried[n.id] then return n end
    end
    return nil
end

local function pick(id, sel, now)
    if type(sel.remaining) ~= "number" or sel.remaining < 2 then return R.stop("The number of maps to pick is not readable") end
    local r, why = core.endgame.pick_selection_node(id)
    if r and r.buffered then
        st.count, st.refused = #sel.selected + 1, nil
        go("walk", now)
        return true
    end
    st.refused = tostring(why)
    return false
end

local function give_up(why)
    local found = #(st.best.have or {})
    if R.auto and not st.settle and found > 0 and King.settings().rite_best ~= false then
        st.settle, st.tried, st.seen, st.again, st.passed, R.rounds = found, {}, {}, nil, nil, 0
        core.log("Rite: " .. why .. ", now taking a path with " .. found .. " of the bonuses")
        go("close", core.get_update_time())
        return
    end
    local best = st.best.have and #st.best.have > 0 and ". Best was " .. table.concat(st.best.have, ", ") .. " from " .. st.best.name or ""
    R.stop(why .. best)
end

function PHASES.start(now)
    local sel = selection()
    if not sel then return go("attach", now) end
    if #sel.selected > 0 then return go("close", now) end
    local limit = R.auto and AUTO_ROUNDS or MAX_ROUNDS
    if R.rounds >= limit then return give_up("Nothing found in " .. limit .. " tries") end
    if loading(sel, now) then return end
    if st.follow then
        st.again_left -= 1
        if st.again_left < 0 then return changed("the selection closes again and again") end
        local key = st.follow.cells[1]
        for _, p in ipairs(sel.possible) do
            if p.id and p.x .. "," .. p.y == key then
                st.texts, st.route = {}, { { x = p.x, y = p.y } }
                if pick(p.id, sel, now) then
                    R.route = st.route
                elseif R.active then
                    changed("its first map was refused: " .. tostring(st.refused))
                end
                return
            end
        end
        return changed("its first map cannot be picked")
    end
    local node = next_start(sel)
    if not node then
        if next(st.tried) == nil then return R.stop("No map can be picked") end
        if (st.passed or 0) == R.rounds then return R.stop("No map can be picked: " .. tostring(st.refused)) end
        core.log("Rite: every start map was tried, starting over")
        st.tried, st.again, st.passed = {}, true, R.rounds
        return
    end
    st.node, st.texts, st.route = node, {}, { { x = node.x, y = node.y, name = node.name } }
    if pick(node.id, sel, now) then
        core.endgame.center_camera(node.id)
        R.route = st.route
        R.rounds += 1
        st.tried[node.id] = true
    elseif R.active and now - st.since > PRESS_MS then
        core.log("Rite: " .. node.name .. " was refused: " .. st.refused)
        st.tried[node.id], st.since = true, now
    end
end

local function finish_round(now, good, have)
    local text = table.concat(st.texts, " | ")
    core.log("Rite: try " .. R.rounds .. ", start " .. st.node.name .. " " .. st.node.id .. ": " .. text)
    if good or st.settle and #have >= st.settle then return true end
    if st.again and st.seen[st.node.id] == text then return give_up("Every start map was tried, the bonuses stay the same") end
    st.seen[st.node.id] = text
    if #have > #(st.best.have or {}) then st.best = { have = have, name = st.node.name } end
    say("Try " .. R.rounds .. ": " .. (#have > 0 and "only " .. table.concat(have, ", ") or "nothing useful") .. ", next one")
    go("close", now)
    return false
end

function PHASES.walk(now)
    local sel = selection()
    if not sel then return go("attach", now) end
    if #sel.selected ~= st.count then
        if now - st.since > LABEL_MS then go("close", now) end
        return
    end
    local options, read = {}, 0
    for _, p in ipairs(sel.possible) do
        if p.id then
            options[#options + 1] = p
            if p.foretold_text and p.foretold_text ~= "" then read += 1 end
        end
    end
    if read < #options or #options == 0 then
        if now - st.since < LABEL_MS then return end
        if #options > 0 and read == 0 then core.log("Rite: no bonus text on " .. #options .. " maps") end
    end
    if st.follow then
        local part, hit = st.follow.parts[st.count], nil
        for _, p in ipairs(options) do
            if part and p.x .. "," .. p.y == part.key then hit = p end
        end
        if not hit then return changed("map " .. st.count + 1 .. " cannot be picked") end
        if R.plain(hit.foretold_text or "") ~= part.raw then return changed("map " .. st.count + 1 .. " has another bonus now") end
        local n = core.endgame.get_node(hit.id)
        st.route = table.clone(st.route)
        st.route[#st.route + 1] = { x = hit.x, y = hit.y, text = hit.foretold_text, name = n and (n.area_name or n.name) }
        R.route = st.route
        if sel.remaining == 1 then
            if #st.follow.parts ~= st.count then return changed("it has another length now") end
            st.last, st.have = hit.id, string.format("about %.2f Divine", st.follow.value)
            core.endgame.center_camera(st.last)
            say("Taking the path: " .. st.have)
            return go("confirm", now)
        end
        if not pick(hit.id, sel, now) and R.active then changed("map " .. st.count + 1 .. " was refused: " .. tostring(st.refused)) end
        return
    end
    local cfg = King.settings()
    local o = R.best(options, st.texts, cfg)
    if not o then
        local _, have = R.judge(st.texts, cfg)
        finish_round(now, false, have)
        return
    end
    if o.foretold_text then st.texts[#st.texts + 1] = R.plain(o.foretold_text) end
    local n = core.endgame.get_node(o.id)
    st.route = table.clone(st.route)
    st.route[#st.route + 1] = { x = o.x, y = o.y, text = o.foretold_text, name = n and (n.name or n.area_name) }
    R.route = st.route
    if sel.remaining == 1 then
        local good, have = R.judge(st.texts, cfg)
        if not finish_round(now, good, have) then return end
        st.last, st.have = o.id, table.concat(have, " and ")
        if cfg.rite_review == true and not R.auto then
            R.placed = true
            return R.stop("Found after " .. R.rounds .. " tries: " .. st.have .. ". Click map 6 on the Atlas to take this path")
        end
        core.endgame.center_camera(st.last)
        say("Found after " .. R.rounds .. " tries: " .. st.have)
        return go("confirm", now)
    end
    if not pick(o.id, sel, now) and R.active then
        core.log("Rite: the next map was refused: " .. st.refused)
        go("close", now)
    end
end

local function send_pins()
    local pins = {}
    for i, p in ipairs(st.route) do pins[i] = { p.x % 4294967296, p.y % 4294967296 } end
    local fields = { [MODE_FIELD] = 1, [PINS_FIELD] = pins }
    local r, why = core.net.send(st.opcode, fields, { dry_run = true })
    if r then r, why = core.net.send(st.opcode, fields) end
    core.log("Rite: sending all " .. #pins .. " maps: " .. (r and tostring(r.sent) or tostring(why)))
end

function PHASES.confirm(now)
    if not st.sent then
        if now - st.since < SHOW_MS then return end
        local old = core.endgame.get_ritual_line()
        st.before = signature(old and old.nodes or {})
        local had = heads()
        local r, why = core.endgame.pick_selection_node(st.last)
        if r and r.sent then
            st.sent, st.since, st.heads, st.opcode = true, now, had, r.opcode
            say("Sent the path, waiting for the game")
        elseif now - st.since > SHOW_MS + PRESS_MS then
            R.stop("Found " .. st.have .. ", but the last map was refused: " .. tostring(why) .. ". Click it yourself")
        end
        return
    end
    local r = core.endgame.get_ritual_line()
    if r and #r.nodes > 0 and signature(r.nodes) ~= st.before then
        if selection() and now - st.since < WAIT_MS then
            if not st.closing or now - st.closing >= PRESS_MS then
                st.closing = now
                core.game_ui.close_panels()
            end
            return
        end
        King.reread()
        R.placed, R.result = not R.auto, true
        return R.stop("Your path is set" .. (st.follow and "" or " after " .. R.rounds .. " tries") .. ": " .. st.have)
    end
    if now - st.since > WAIT_MS then
        if heads() < st.heads then
            King.reread()
            R.result = true
            return R.stop("The path was sent and the head is used")
        end
        return R.stop("The path was sent, but the game shows none. The head is still in your bag")
    end
    if now - (st.pressed or st.since) < PRESS_MS then return end
    if not st.full then
        st.full, st.pressed = true, now
        send_pins()
    elseif core.endgame.is_open() == true then
        st.pressed = now
        core.game_ui.close_panels()
    end
end

function PHASES.close(now)
    if not selection() and core.endgame.is_open() ~= true then return go("attach", now) end
    if now - st.since > WAIT_MS then return R.stop("The map selection does not close") end
    if st.pressed and now - st.pressed < PRESS_MS then return end
    st.pressed = now
    core.game_ui.close_panels()
end

function R.tick(now)
    if not R.active or core.get_stage() ~= core.stage.IN_GAME or now - st.at < STEP_MS then return end
    st.at = now
    local area = core.object_manager.get_current_area()
    if not area or area:get_id() ~= AREA then return R.stop("Stopped, you left Caer Tarth") end
    PHASES[st.phase](now)
end

function R.draw()
    local scan = require("bot.ritescan")
    local note = R.active and R.note or scan.active and scan.note
    if not note then return end
    local w = core.render.screen_size()
    if core.render.set_depth then core.render.set_depth("top") end
    core.render.text(w / 2, 150, "Head of the King: " .. tostring(note), { size = 20, color = { 200, 170, 255 }, centered = true })
    if core.render.set_depth then core.render.set_depth() end
end

return R
