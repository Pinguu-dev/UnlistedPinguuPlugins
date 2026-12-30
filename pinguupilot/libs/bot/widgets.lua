local Store = require("bot.store")

local W = {}

local kit = require("kit")
local icons = nil
local capture = { id = nil, armed = false }

local VK_NAMES = {
    [0x01] = "Left mouse", [0x02] = "Right mouse", [0x04] = "Middle mouse", [0x05] = "Mouse 4", [0x06] = "Mouse 5",
    [0x08] = "Backspace", [0x09] = "Tab", [0x0D] = "Enter", [0x10] = "Shift", [0x11] = "Ctrl", [0x12] = "Alt",
    [0x13] = "Pause", [0x14] = "Caps Lock", [0x20] = "Space", [0x21] = "Page Up", [0x22] = "Page Down", [0x23] = "End",
    [0x24] = "Home", [0x2D] = "Insert", [0x2E] = "Delete", [0xC0] = "`",
}

function W.key_name(vk)
    if not vk or vk == 0 then return "None" end
    if VK_NAMES[vk] then return VK_NAMES[vk] end
    if vk >= 0x70 and vk <= 0x87 then return "F" .. (vk - 0x6F) end
    if (vk >= 0x30 and vk <= 0x39) or (vk >= 0x41 and vk <= 0x5A) then return string.char(vk) end
    if vk >= 0x60 and vk <= 0x69 then return "Num " .. (vk - 0x60) end
    return string.format("0x%02X", vk)
end

function W.key_button(id, vk, set, opts)
    opts = opts or {}
    if capture.id == id then
        if not capture.armed then
            if not core.input.is_key_down(0x01) then capture.armed = true end
        elseif core.input.is_key_down(0x1B) then
            capture.id = nil
        else
            for code = 2, 254 do
                if code ~= 0x1B and core.input.is_key_down(code) then
                    set(code)
                    vk = code
                    capture.id = nil
                    break
                end
            end
        end
    end
    local text = capture.id == id and "Press a key (Esc cancels)" or (opts.prefix or "") .. W.key_name(vk)
    core.imgui.push_id(id)
    if kit.button(text, { kind = opts.kind or "secondary", icon = opts.icon }) then
        capture.id, capture.armed = id, false
    end
    core.imgui.pop_id()
end

function W.key_field(id, label, vk, set, detail)
    kit.field(label, function() W.key_button(id, vk, set) end, { detail = detail })
end

local LIKE = {
    home = "house", ["alert-triangle"] = "triangle-alert", ["arrow-down"] = "chevron-down", ["arrow-right"] = "chevron-right", ["arrow-left-right"] = "refresh-cw",
    ["bar-chart-3"] = "trending-up", bomb = "zap", book = "scroll-text", ["book-open"] = "scroll-text", box = "package", circle = "target", ["circle-dot"] = "target",
    cloud = "layers", ["cloud-fog"] = "layers", crown = "trophy", ["door-open"] = "external-link", droplet = "flask-conical", droplets = "flask-conical",
    flag = "pin", flame = "zap", gift = "package", ["git-branch"] = "network", hammer = "wand-sparkles", hand = "user", ["key-round"] = "key", landmark = "library",
    ["log-in"] = "download", ["log-out"] = "upload", ["message-circle"] = "user", mountain = "layers", ["mouse-pointer"] = "crosshair", pyramid = "library",
    send = "rocket", square = "power", sun = "star", trees = "map", ["undo-2"] = "refresh-cw", users = "user", waypoints = "network",
}

function W.icon(name)
    if icons == nil then
        icons = {}
        for _, n in ipairs(core.ui.icons() or {}) do icons[n] = true end
    end
    if name and icons[name] then return name end
    local like = LIKE[name]
    return like and icons[like] and like or nil
end

function W.cfg_key(t, key, label, detail)
    W.key_field(key, label, t[key], function(vk)
        t[key] = vk
        Store.touch()
    end, detail)
end

function W.setting_key(el)
    W.key_button(el:id(), el:get(), function(vk) el:set(vk) end)
    if el:get() == 0 then return end
    kit.same_line()
    core.imgui.push_id(el:id())
    if kit.button("", { kind = "ghost", icon = "x" }) then el:set(0) end
    kit.tooltip("Remove the key")
    core.imgui.pop_id()
end

function W.setting_toggle(el, label, detail)
    kit.field(label, function()
        local ch, v = kit.switch(el:id(), el:get() == true)
        if ch then el:set(v) end
    end, { detail = detail })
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
