local K = {}

local real = core.ui.kit
local MAX_WORDS = 20
local LABEL_WIDTH = 280
local NOTHING = function() end

local run = nil
local dry = {}

local function try(body, ...)
    local ok, err = pcall(body, ...)
    if not ok and run and not run.err then run.err = tostring(err) end
end

local function clean(label)
    return (tostring(label):gsub("##.*$", ""))
end

local function name_key(label)
    return tostring(run.card) .. "|" .. tostring(run.section) .. "|" .. label
end

local function next_key(label)
    local base = name_key(label)
    run.count[base] = (run.count[base] or 0) + 1
    return base .. "|" .. run.count[base]
end

local function add(kind, label, detail, key, words)
    run.found[#run.found + 1] = { kind = kind, label = label, detail = detail and tostring(detail) or nil, card = run.card, section = run.section, key = key, words = words, under = run.under }
end

local function live(f, ...)
    local before = run
    run = nil
    local out = table.pack(pcall(f, ...))
    run = before
    if not out[1] then
        run.err = run.err or tostring(out[2])
        return nil
    end
    return table.unpack(out, 2, out.n)
end

local function row(label, detail, body)
    local key = next_key(label)
    run.last = label
    if run.want then return run.want[key] == true end
    run.words = {}
    if body then try(body) end
    add("field", label, detail, key, run.words)
    run.words = nil
    return false
end

local function note_options(options)
    if not run.words then return end
    for i, o in ipairs(type(options) == "table" and options or {}) do
        if i > MAX_WORDS then return end
        run.words[#run.words + 1] = tostring(o)
    end
end

function dry.card(title, body)
    local card, section, last = run.card, run.section, run.last
    run.card, run.section, run.last = clean(title or ""), nil, nil
    if not run.want and run.card ~= "" then add("card", run.card) end
    try(body)
    run.card, run.section, run.last = card, section, last
end

function dry.section(title)
    run.section = clean(title)
end

function dry.columns(ratios, body)
    for i = 1, #ratios do try(body, i) end
end

function dry.grid(n, body)
    for i = 1, n do try(body, i) end
end

function dry.reveal(id, shown, body)
    id = tostring(id)
    if id:sub(1, 9) == "row_open_" then return end
    local depends, last, under = run.depends, run.last, run.under
    if last and id:sub(1, 5) ~= "more_" then
        run.under = last
        if not shown then run.depends = last end
    end
    try(body)
    run.depends, run.last, run.under = depends, last, under
end

function dry.field(label, body, opts)
    local text = clean(label)
    if not row(text, opts and opts.detail, body) then return end
    local shown = opts and table.clone(opts) or {}
    if run.depends then shown.detail = (shown.detail and tostring(shown.detail) .. ". " or "") .. "Depends on \"" .. run.depends .. "\"" end
    live(real.field, label, body, shown)
end

function dry.slider(label, value, ...)
    if row(clean(label)) then return live(real.slider, label, value, ...) end
    return false, value
end

function dry.toggle(label, value, ...)
    if row(clean(label)) then return live(real.toggle, label, value, ...) end
    return false, value
end

function dry.dropdown(_, options, index)
    note_options(options)
    return false, index or 1
end

function dry.segmented(_, options, index)
    note_options(options)
    return false, index or 1
end

function dry.tabs(_, _, index)
    return false, index or 1
end

function dry.multiselect(_, _, selected)
    return false, selected
end

function dry.number(_, value)
    return false, value
end

function dry.switch(_, value)
    return false, value
end

function dry.input(_, value)
    return false, value or "", false
end

function dry.button()
    return false
end

function dry.item()
    return false, false
end

function dry.width()
    return 400
end

setmetatable(K, {
    __index = function(_, name)
        local fake = dry[name] or NOTHING
        local f = function(...)
            if run then return fake(...) end
            return real[name](...)
        end
        K[name] = f
        return f
    end,
})

function K.field(label, body, opts)
    if run then return dry.field(label, body, opts) end
    opts = opts or {}
    opts.label_width = opts.label_width or LABEL_WIDTH
    return real.field(label, body, opts)
end

function K.running()
    return run ~= nil
end

function K.skim(label, detail)
    if not run then return false end
    local text = clean(label)
    local base = name_key(text)
    if run.want and run.want[base .. "|" .. ((run.count[base] or 0) + 1)] then return false end
    row(text, detail)
    return true
end

function K.links(list)
    if not run then return false end
    if not run.want then
        for _, tile in ipairs(list) do add("link", tostring(tile.title), tile.text) end
    end
    return true
end

function K.scan(draw, ...)
    run = { found = {}, count = {} }
    local ok, err = pcall(draw, ...)
    local found, why = run.found, run.err or not ok and tostring(err) or nil
    run = nil
    return found, why
end

function K.only(want, draw, ...)
    run = { want = want, found = {}, count = {} }
    local ok, err = pcall(draw, ...)
    local why = run.err or not ok and tostring(err) or nil
    run = nil
    return why
end

return K
