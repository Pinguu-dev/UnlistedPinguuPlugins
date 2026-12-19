local Store = require("bot.store")

local W = {}

local kit = core.ui.kit
local icons = nil

function W.icon(name)
    if icons == nil then
        icons = {}
        for _, n in ipairs(core.ui.icons() or {}) do icons[n] = true end
    end
    if name and icons[name] then return name end
    return nil
end

function W.toggle(t, key, label, detail)
    kit.field(label, function()
        local ch, v = kit.switch(label .. "##" .. key, t[key] == true)
        if ch then
            t[key] = v
            Store.touch()
        end
    end, { detail = detail })
end

function W.number(t, key, label, opts)
    opts = opts or {}
    kit.field(label, function()
        local ch, v = kit.number(label .. "##" .. key, t[key] or 0, {
            min = opts.min, max = opts.max, step = opts.step, decimals = opts.decimals, unit = opts.unit, width = opts.width,
        })
        if ch then
            t[key] = v
            Store.touch()
        end
    end, { detail = opts.detail })
end

function W.choice(t, key, label, options, detail)
    kit.field(label, function()
        local index = 1
        for i, o in ipairs(options) do
            if o == t[key] then index = i end
        end
        local ch, i = kit.dropdown(label .. "##" .. key, options, index)
        if ch then
            t[key] = options[i]
            Store.touch()
        end
    end, { detail = detail })
end

function W.segmented(t, key, label, options, detail)
    kit.field(label, function()
        local index = 1
        for i, o in ipairs(options) do
            if o == t[key] then index = i end
        end
        local ch, i = kit.segmented(label .. "##" .. key, options, index)
        if ch then
            t[key] = options[i]
            Store.touch()
        end
    end, { detail = detail })
end

function W.set(t, key, label, options, detail)
    kit.field(label, function()
        local chosen = t[key] or {}
        local selected = {}
        for i, o in ipairs(options) do
            if chosen[o] then selected[i] = true end
        end
        local ch, sel = kit.multiselect(label .. "##" .. key, options, selected, { search = #options > 10, placeholder = "Any" })
        if ch then
            local out = {}
            for i, o in ipairs(options) do
                if sel[i] then out[o] = true end
            end
            t[key] = out
            Store.touch()
        end
    end, { detail = detail })
end

function W.text(t, key, label, detail)
    kit.field(label, function()
        local ch, v = kit.input(label .. "##" .. key, t[key] or "")
        if ch then
            t[key] = v
            Store.touch()
        end
    end, { detail = detail })
end

local tab_cache = { names = core.storage.get("bot_tabs"), at = -math.huge }
if type(tab_cache.names) ~= "table" then tab_cache.names = {} end

function W.stash_tabs()
    local now = core.get_update_time()
    if now - tab_cache.at > 3000 then
        tab_cache.at = now
        local ok, tabs = pcall(core.stash.get_tabs)
        if ok and type(tabs) == "table" and #tabs > 0 then
            local names = {}
            for _, t in ipairs(tabs) do
                if not t.is_folder and t.name and t.name ~= "" and not t.remove_only then names[#names + 1] = t.name end
            end
            if #names > 0 and table.concat(names, "|") ~= table.concat(tab_cache.names, "|") then
                tab_cache.names = names
                core.storage.set("bot_tabs", names)
            end
        end
    end
    return tab_cache.names
end

local function split(text)
    local out = {}
    for part in string.gmatch(text or "", "[^,]+") do
        local s = part:gsub("^%s+", ""):gsub("%s+$", "")
        if s ~= "" then out[#out + 1] = s end
    end
    return out
end

function W.tab_picker(id, value, placeholder)
    local names = W.stash_tabs()
    if #names == 0 then
        local ch, v = kit.input(id, value or "", { hint = "Open your stash once to pick tabs from a list" })
        return ch, v
    end
    local chosen = {}
    for _, n in ipairs(split(value)) do chosen[n] = true end
    local sel = {}
    for i, n in ipairs(names) do
        if chosen[n] then sel[i] = true end
    end
    local ch, s = kit.multiselect(id, names, sel, { search = #names > 10, placeholder = placeholder or "No tab" })
    if not ch then return false, value end
    local out = {}
    for i, n in ipairs(names) do
        if s[i] then out[#out + 1] = n end
    end
    return true, table.concat(out, ", ")
end

function W.tabs(t, key, label, detail, placeholder)
    kit.field(label, function()
        local ch, v = W.tab_picker(label .. "##" .. key, t[key], placeholder)
        if ch then
            t[key] = v
            Store.touch()
        end
    end, { detail = detail })
end

W.RARITIES = { "Normal", "Magic", "Rare", "Unique" }
W.RARITY_RANK = { normal = 1, magic = 2, rare = 3, unique = 4, Normal = 1, Magic = 2, Rare = 3, Unique = 4 }

function W.rank(rarity)
    return W.RARITY_RANK[rarity or "normal"] or 1
end

function W.fmt_time(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local h = math.floor(seconds / 3600)
    local m = math.floor(seconds % 3600 / 60)
    local s = seconds % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%d:%02d", m, s)
end

return W
