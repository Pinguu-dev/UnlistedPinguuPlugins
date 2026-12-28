local Kit = require("kit")
local W = require("bot.widgets")
local Bot = require("bot.init")
local Store = require("bot.store")

local S = {}

local kit = core.ui.kit

local MIN_LETTERS = 2
local AREAS_SHOWN, ROWS_SHOWN = 10, 8
local REFRESH_MS = 3000
local SEP = "  >  "
local ALSO = {
    { "dodge", "evade", "roll", "blink", "ausweichen", "rolle" }, { "loot", "pickup", "pick up", "beute", "aufheben" },
    { "stash", "tab", "truhe", "lager" }, { "town", "stadt", "hideout" }, { "sell", "vendor", "verkaufen" }, { "price", "worth", "value", "preis", "wert" },
    { "key", "hotkey", "taste" }, { "flask", "potion", "flasche" }, { "deaths", "dying", "die", "tod", "sterben" }, { "break", "rest", "pause" },
    { "distance", "range", "within", "abstand", "reichweite", "entfernung" }, { "time", "minutes", "zeit" }, { "login", "log in", "disconnect", "relog", "einloggen" },
    { "tablet", "tafel" }, { "waystone", "wegstein" }, { "map", "atlas", "karte" }, { "monster", "enemy", "mob", "gegner" }, { "defer", "favour", "zurücklegen" },
    { "overlay", "hud", "panel", "anzeige" }, { "speed", "sprint", "faster", "schneller" }, { "skill", "rotation", "fähigkeit" }, { "profile", "profil" },
}

local query = ""
local areas = nil
local index = {}
local step, passed_at, complete = 1, nil, false
local logged = {}
local hits, hits_for = {}, nil
local revision = 0

local function link(title, text)
    return function() Kit.links({ { title = title, text = text } }) end
end

local function bot_page(tab, name, area)
    return { name = "Map Bot" .. SEP .. tab .. (name and SEP .. name or ""), draw = area.draw, page = 2, open = function()
        if area.open then area.open() end
        Bot.ui_page = tab
    end }
end

local function build(s)
    areas = {
        { name = "Combat" .. SEP .. "Settings", page = 1, tab = "Settings", draw = function() require("settingspage").draw(s) end },
        { name = "Combat" .. SEP .. "Flasks", page = 1, tab = "Flasks", draw = function() require("flaskpage").draw(s) end },
        { name = "Combat" .. SEP .. "Orbwalker", page = 1, tab = "Orbwalker", draw = function() require("orbpage").draw(s, false, false) end },
        { name = "Combat" .. SEP .. "Rotation", page = 1, tab = "Rotation", draw = link("Your skills", "Rotations, conditions, combos and the settings of every skill") },
        { name = "Profiles", page = 3, draw = link("Profiles", "Switch, copy, rename, restore, one for each character") },
    }
    for _, tab in ipairs({ "Home", "Story", "Maps", "Content", "Loot", "Town", "Safety", "More" }) do
        local page = require("bot.pages." .. tab:lower())
        if page.areas then
            for _, area in ipairs(page.areas()) do areas[#areas + 1] = bot_page(tab, area.name, area) end
        else
            areas[#areas + 1] = bot_page(tab, nil, { draw = page.draw })
        end
    end
    areas[#areas + 1] = bot_page("Statistics", nil, { draw = link("Statistics", "Maps, loot, deaths and value per hour") })
end

local function report(area, why)
    if not why or logged[area.name] then return end
    logged[area.name] = true
    core.log_warning("Settings search: " .. area.name .. ": " .. why)
end

local function haystack(area, e)
    e.top = e.label:lower()
    e.all = table.concat({ e.top, tostring(e.detail or ""), tostring(e.card or ""), tostring(e.section or ""), tostring(e.under or ""), area.name, table.concat(e.words or {}, " ") }, " "):lower()
end

local function scan(now)
    if passed_at and now - passed_at < REFRESH_MS then return end
    local area = areas[step]
    local found, why = Kit.scan(area.draw, core.ui.theme())
    report(area, why)
    for _, e in ipairs(found) do haystack(area, e) end
    index[step] = found
    revision += 1
    step += 1
    passed_at = nil
    if step > #areas then step, passed_at, complete = 1, now, true end
end

local function alternatives(word)
    local out = { word }
    if #word < 3 then return out end
    for _, group in ipairs(ALSO) do
        for _, w in ipairs(group) do
            if w == word or #word >= 4 and w:sub(1, #word) == word then
                for _, other in ipairs(group) do out[#out + 1] = other end
                break
            end
        end
    end
    return out
end

local function any_in(text, list)
    for i, w in ipairs(list) do
        if text:find(w, 1, true) then return i == 1 and 2 or 1 end
    end
    return 0
end

local function score(e, words)
    local total = 0
    for _, list in ipairs(words) do
        local top = any_in(e.top, list)
        local all = top > 0 and top or any_in(e.all, list)
        if all == 0 then return 0 end
        total += top > 0 and 4 + top * 2 or all
    end
    return total / #words
end

local function better(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.at < b.at
end

local function find()
    local sig = query .. "|" .. revision
    if sig == hits_for then return end
    hits_for, hits = sig, {}
    local words = {}
    for word in query:lower():gmatch("%S+") do words[#words + 1] = alternatives(word) end
    for i, area in ipairs(areas) do
        local rows, cards = {}, {}
        for at, e in ipairs(index[i] or {}) do
            local sc = score(e, words)
            if sc > 0 then
                local to = e.kind == "card" and cards or rows
                to[#to + 1] = { e = e, score = sc, at = at }
            end
        end
        local covered = {}
        for _, r in ipairs(rows) do covered[tostring(r.e.card)] = true end
        for _, c in ipairs(cards) do
            if not covered[c.e.label] and c.score > 4 then rows[#rows + 1] = c end
        end
        if #rows > 0 then
            table.sort(rows, better)
            local hit = { area = area, at = i, score = rows[1].score, want = {}, links = {}, fields = 0, more = math.max(0, #rows - ROWS_SHOWN) }
            for n = 1, math.min(#rows, ROWS_SHOWN) do
                local e = rows[n].e
                if e.kind == "field" then
                    hit.want[e.key] = true
                    hit.fields += 1
                else
                    hit.links[#hit.links + 1] = e
                end
            end
            hits[#hits + 1] = hit
        end
    end
    table.sort(hits, better)
end

local function draw_hit(hit)
    local go = false
    kit.card(hit.area.name, function()
        if hit.fields > 0 then report(hit.area, Kit.only(hit.want, hit.area.draw, core.ui.theme())) end
        for i, e in ipairs(hit.links) do
            if kit.item("search_link" .. hit.at .. "_" .. i, e.label, { icon = W.icon("chevron-right"), detail = e.detail }) then go = true end
        end
        core.imgui.push_id("search_open" .. hit.at)
        local text = hit.more > 0 and "Open this page, " .. hit.more .. " more there" or "Open this page"
        if kit.button(text, { kind = "ghost", icon = W.icon("chevron-right") }) then go = true end
        core.imgui.pop_id()
    end)
    return go
end

local function draw_hits()
    local target = nil
    if #hits == 0 then
        if complete then kit.empty("search", "Nothing found", "Try another or a shorter word.") else kit.text("Searching...", { muted = true }) end
        return nil
    end
    local shown = math.min(#hits, AREAS_SHOWN)
    kit.columns({ 1, 1 }, function(col)
        for i = col, shown, 2 do
            if draw_hit(hits[i]) then target = hits[i].area end
        end
    end)
    if #hits > shown then kit.text("Found in " .. #hits - shown .. " more places. Add a word to narrow it down.", { muted = true }) end
    return target
end

function S.clear()
    query, hits, hits_for = "", {}, nil
end

function S.draw(s)
    local active = #query >= MIN_LETTERS
    local ch, q = kit.input("settings_search", query, { hint = "Search all settings, e.g. dodge, stash, tablets", reserve = query ~= "" and 48 or nil })
    if ch then query = q end
    if query ~= "" then
        kit.same_line()
        core.imgui.push_id("settings_search_clear")
        if kit.button("", { kind = "ghost", icon = "x" }) then S.clear() end
        core.imgui.pop_id()
    end
    kit.space(4)
    if #query < MIN_LETTERS or not query:find("%S%S") then return false end
    if not areas then build(s) end
    if not active then passed_at = nil end
    scan(core.get_update_time())
    find()
    local target = draw_hits()
    Store.flush()
    if target then
        if target.open then target.open() end
        S.clear()
    end
    return true, target
end

return S
