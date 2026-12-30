local W = require("bot.widgets")
local Store = require("bot.store")
local Ways = require("bot.waystones")

local C = {}

local kit = require("kit")

local RETRY_MS = 5000
local PICKER_WIDTH = 520
local WAYSTONE_DOMAIN, TABLET_DOMAIN = 6, 36

local MOD_QUERY = [[SELECT m.Id Id, m.Name Name,
 (SELECT group_concat(s.Id, ' ') FROM gd_Stats s WHERE s._row IN (m.Stat1, m.Stat2, m.Stat3, m.Stat4, m.Stat5, m.Stat6, m.Stat7, m.Stat8)) Stats
 FROM gd_Mods m WHERE m.Domain = ? AND m.GenerationType IN (1, 2) AND m.Name != ''
 AND EXISTS (SELECT 1 FROM gd_Mods__SpawnWeight_Values w WHERE w._row = m._row AND w.value > 0) ORDER BY m.Id]]
local MAP_QUERY = [[SELECT DISTINCT w.Name Name FROM gd_EndgameMaps m JOIN gd_WorldAreas w ON w._row = m.WorldArea WHERE w.Name != '' AND w.Name NOT LIKE '[%' ORDER BY w.Name]]
local SAGA_QUERY = [[SELECT DISTINCT Name FROM gd_BaseItemTypes WHERE Name LIKE '%''s Saga' ORDER BY Name]]
local BIOME_QUERY = [[SELECT DISTINCT Name FROM gd_EndgameMapBiomes WHERE Name != '' ORDER BY Name]]
local CONTENT_QUERY = [[SELECT c.Id Id, c.Name Name FROM gd_EndgameMapContent c JOIN gd_EndgameMapContentVisualIdentity v ON v._row = c.VisualIdentity
 WHERE c.Name != '' AND v.AtlasIcon != '' AND c.Name NOT LIKE 'Precursor Fragment%' ORDER BY c.Name]]

local GIVES = {
    { "map_pack_size", "pack size" }, { "map_item_drop_rarity", "item rarity" }, { "map_monster_potency", "monster effectiveness" },
    { "map_number_of_magic_and_rare_packs", "monster rarity" }, { "map_number_of_rare_packs", "monster rarity" },
}
local ONLY_ON = { "Breach", "Expedition", "Delirium", "Ritual", "MapBoss", "Abyss", "Incursion" }
local TABLET_NAMES = { MapBoss = "Overseer", Incursion = "Temple" }

local lists = {}

local function plain(line)
    local text = tostring(line):gsub("%[[^%]|]*|([^%]]*)%]", "%1"):gsub("[%[%]]", "")
    text = text:gsub("^%s*[%+%-]?#%%?%s+", ""):gsub("#", "X"):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return (text:gsub("^%l", string.upper))
end

local function mod_label(row, stem)
    for _, line in ipairs(core.data.mod_text(row.Id) or {}) do
        local text = plain(line)
        if text ~= "" then return text end
    end
    return (stem:gsub("^Map", ""):gsub("^Tower", ""):gsub("(%l)(%u)", "%1 %2"))
end

local function gives(stats)
    for _, g in ipairs(GIVES) do
        if stats:find(g[1], 1, true) then return "more " .. g[2] end
    end
    return nil
end

local function make_exact(options)
    for _, a in ipairs(options) do
        for _, b in ipairs(options) do
            if a ~= b and b.value:find(a.value, 1, true) then
                a.value = tostring(a.name):lower()
                break
            end
        end
    end
end

local function mod_options(domain)
    local rows = core.data.sql(MOD_QUERY, domain)
    if type(rows) ~= "table" or #rows == 0 then return nil end
    local groups, out = {}, {}
    for _, row in ipairs(rows) do
        local stem = row.Id:gsub("%d+$", "")
        local g = groups[stem]
        if g then
            g.value = stem:lower()
        else
            g = { value = row.Id:lower(), label = mod_label(row, stem), name = row.Name }
            if domain == WAYSTONE_DOMAIN then
                g.hint = gives(row.Stats or "")
            else
                for _, kind in ipairs(ONLY_ON) do
                    if stem:find("^Tower" .. kind) then
                        g.only = TABLET_NAMES[kind] or kind
                        g.hint = "only " .. g.only .. " tablets"
                    end
                end
            end
            groups[stem] = g
            out[#out + 1] = g
        end
    end
    local seen = {}
    for _, g in ipairs(out) do seen[g.label] = (seen[g.label] or 0) + 1 end
    for _, g in ipairs(out) do
        if seen[g.label] > 1 then g.label = g.label .. " (" .. tostring(g.name) .. ")" end
    end
    make_exact(out)
    table.sort(out, function(a, b) return a.label < b.label end)
    return out
end

local function name_options(query)
    local rows = core.data.sql(query)
    if type(rows) ~= "table" or #rows == 0 then return nil end
    local out = {}
    for i, row in ipairs(rows) do out[i] = { value = tostring(row.Id or row.Name):lower(), label = row.Name } end
    return out
end

local BUILD = {
    waystone = function() return mod_options(WAYSTONE_DOMAIN) end,
    tablet = function() return mod_options(TABLET_DOMAIN) end,
    map = function() return name_options(MAP_QUERY) end,
    biome = function() return name_options(BIOME_QUERY) end,
    saga = function() return name_options(SAGA_QUERY) end,
    content = function() return name_options(CONTENT_QUERY) end,
    omen = function()
        local out = {}
        for i, o in ipairs(Ways.OMENS) do out[i] = { value = o.name:lower(), label = o.name } end
        return out
    end,
}

local list_of

local function fitting(kind, only)
    local all = list_of(kind)
    if not all.options or not only then return all end
    all.fitting = all.fitting or {}
    local list = all.fitting[only]
    if list then return list end
    list = { options = {}, index = {}, labels = {}, parent = all }
    for _, o in ipairs(all.options) do
        if not o.only or o.only == only then
            list.options[#list.options + 1] = o
            list.index[o.value] = #list.options
            list.labels[#list.options] = o.label
        end
    end
    all.fitting[only] = list
    return list
end

function list_of(kind)
    local list = lists[kind]
    if list and (list.options or core.get_update_time() - list.at < RETRY_MS) then return list end
    list = { at = core.get_update_time(), options = BUILD[kind](), index = {}, labels = {} }
    for i, o in ipairs(list.options or {}) do
        list.index[o.value] = i
        list.labels[i] = o.label .. (o.hint and "   (" .. o.hint .. ")" or "")
    end
    lists[kind] = list
    return list
end

local label_of

function label_of(list, word)
    local i = list.index[word]
    if not i and list.parent then return label_of(list.parent, word) end
    return i and list.options[i].label or '"' .. word .. '"'
end

function C.describe(kind, text)
    local words = Ways.words(text)
    if #words == 0 then return nil end
    if #words > 2 then return #words .. " mods" end
    local list, out = list_of(kind), {}
    for i, w in ipairs(words) do out[i] = label_of(list, w) end
    return table.concat(out, " and ")
end

local function save(t, key, words)
    t[key] = table.concat(words, ", ")
    Store.touch()
end

function C.named(t, key, label, values, names, detail)
    kit.field(label, function()
        local ch, i = kit.dropdown(label .. "##" .. key, names, table.find(values, t[key]) or 1)
        if ch then
            t[key] = values[i]
            Store.touch()
        end
    end, { detail = detail })
end

function C.named_set(t, key, label, values, names, opts)
    kit.field(label, function()
        local chosen, selected = t[key] or {}, {}
        for i, v in ipairs(values) do
            if chosen[v] then selected[i] = true end
        end
        local ch, now = kit.multiselect(label .. "##" .. key, names, selected, { search = #names > 10, placeholder = opts.placeholder })
        if not ch then return end
        local out = {}
        for i, v in ipairs(values) do
            if now[i] then out[v] = true end
        end
        t[key] = out
        Store.touch()
    end, { detail = opts.detail })
end

function C.pick(t, key, label, kind, opts)
    if kit.skim(label) then return end
    opts = opts or {}
    local list = fitting(kind, opts.only)
    if not list.options then
        W.text(t, key, label, "The list shows up once the game data is loaded")
        return
    end
    local words = Ways.words(t[key])
    local chosen, selected = {}, {}
    for _, w in ipairs(words) do
        chosen[w] = true
        if list.index[w] then selected[list.index[w]] = true end
    end
    core.imgui.push_id("pick_" .. key)
    kit.field(label, function()
        local width = math.min(PICKER_WIDTH, kit.width() or PICKER_WIDTH)
        local changed, now = kit.multiselect("list", list.labels, selected, { width = width, search = #list.labels > 8, placeholder = opts.placeholder or "Choose...", max_label = 1 })
        if not changed then return end
        local out = {}
        for _, w in ipairs(words) do
            if not list.index[w] or now[list.index[w]] then out[#out + 1] = w end
        end
        for i, o in ipairs(list.options) do
            if now[i] and not chosen[o.value] then out[#out + 1] = o.value end
        end
        save(t, key, out)
    end, { detail = opts.detail, wide = true })
    if #words > 0 then
        local names = {}
        for i, w in ipairs(words) do names[i] = label_of(list, w) end
        local removed = kit.chips("chosen", names, { color = opts.color })
        if removed then
            table.remove(words, removed)
            save(t, key, words)
        end
    end
    core.imgui.pop_id()
end

return C
