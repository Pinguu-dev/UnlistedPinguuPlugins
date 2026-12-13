local SCAN_PER_TICK = 25

local FILTERS = { "All", "Active", "Done", "Not started", "No states" }
local PAGE_SIZE = 16

local quests = {}
local by_id = {}
local columns = {}
local load_error = nil
local loaded = false
local cursor = 1
local active = {}
local active_why = nil
local type_names = {}
local page = 1
local dirty = true
local flags = { quest = 0, league = 0, list = {} }
local filter_index = 1
local search = ""
local selected_id = nil
local note = nil
local known_icons = nil

local function icon(name)
    if known_icons == nil then
        known_icons = {}
        local list = core.ui.icons()
        if type(list) == "table" then
            for _, n in ipairs(list) do known_icons[n] = true end
        end
    end
    if known_icons[name] then return name end
    return nil
end

local function field(row, ...)
    for i = 1, select("#", ...) do
        local v = row[select(i, ...)]
        if v ~= nil and v ~= "" then return v end
    end
    return nil
end

local function load_quests()
    loaded = true
    quests = {}
    by_id = {}
    columns = {}

    type_names = {}
    local types = core.data.sql("SELECT * FROM gd_QuestType")
    if type(types) == "table" then
        for i, t in ipairs(types) do
            local tid = field(t, "Id", "Name")
            if tid then type_names[t._row or (i - 1)] = tostring(tid) end
        end
    end

    local rows, why = core.data.sql("SELECT * FROM gd_Quest")
    if type(rows) ~= "table" then
        load_error = "Quest table did not read: " .. tostring(why)
        return
    end
    if #rows == 0 then
        load_error = "The Quest table is empty."
        return
    end

    for k in pairs(rows[1]) do columns[#columns + 1] = tostring(k) end
    table.sort(columns)

    for i, row in ipairs(rows) do
        local id = field(row, "Id", "id")
        if type(id) == "string" then
            local q = {
                id = id,
                name = field(row, "Name", "name") or "",
                act = field(row, "Act", "act"),
                type = type_names[row.Type] or field(row, "Type", "QuestType", "type"),
                row = i,
                status = "pending",
            }
            quests[#quests + 1] = q
            by_id[id] = q
        end
    end
    load_error = nil
    cursor = 1
end

local function read_state(q)
    local st, why = core.quests.get_state(q.id)
    if st then
        q.state = st
        q.why = nil
        if st.complete then
            q.status = "done"
        else
            q.status = "active"
        end
    elseif why == "unknown_quest" then
        q.state = nil
        q.why = why
        q.status = "no_states"
    elseif why then
        q.state = nil
        q.why = why
        q.status = "error"
    else
        q.state = nil
        q.why = nil
        q.status = "not_started"
    end
end

local function export()
    local lines = {}
    lines[#lines + 1] = "Quest table columns: " .. table.concat(columns, ", ")
    lines[#lines + 1] = ""
    for _, q in ipairs(quests) do
        local st = q.state
        lines[#lines + 1] = table.concat({
            q.id,
            q.name,
            "act " .. tostring(q.act),
            "type " .. tostring(q.type),
            q.status,
            st and ("order " .. tostring(st.order)) or "-",
            st and tostring(st.text or "") or "",
            st and st.message and ("msg: " .. st.message) or "",
            q.why and ("why: " .. q.why) or "",
        }, " | ")
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Active (" .. #active .. ")" .. (active_why and (", get_active: " .. active_why) or "") .. ":"
    for _, a in ipairs(active) do
        lines[#lines + 1] = string.format("%s | %s | act %s | %s | order %s | %s | objective: %s | area %s | here %s",
            tostring(a.id), tostring(a.name), tostring(a.act), tostring(a.type), tostring(a.order),
            tostring(a.text), tostring(a.objective), tostring(a.area), tostring(a.here))
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Quest flags set (" .. #flags.list .. "):"
    for _, name in ipairs(flags.list) do
        lines[#lines + 1] = tostring(name)
    end
    local ok, why = core.storage.export_file("quests.txt", table.concat(lines, "\n"))
    note = ok and "Exported to data/exports/questdebug/quests.txt" or ("Export failed: " .. tostring(why))
end

local function scan_some()
    local n = #quests
    if n == 0 then return end
    if cursor > n then return end
    for _ = 1, SCAN_PER_TICK do
        read_state(quests[cursor])
        cursor = cursor + 1
        if cursor > n then
            export()
            return
        end
    end
end

local function read_active()
    if not dirty then return end
    dirty = false
    local list, why = core.quests.get_active({ hidden = true })
    active = type(list) == "table" and list or {}
    active_why = type(list) == "table" and nil or tostring(why)
    local f = core.quests.get_flags()
    if type(f) == "table" then
        flags.quest = type(f.quest) == "table" and #f.quest or 0
        flags.list = type(f.quest) == "table" and f.quest or {}
        flags.league = type(f.league) == "table" and #f.league or 0
    end
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    if not loaded then load_quests() end
    scan_some()
    read_active()
end

function on_area_change()
    dirty = true
    cursor = 1
end

function on_quest_flags_changed()
    dirty = true
    cursor = 1
end

local function counts()
    local c = { done = 0, active = 0, not_started = 0, no_states = 0, error = 0, pending = 0 }
    for _, q in ipairs(quests) do
        c[q.status] = (c[q.status] or 0) + 1
    end
    return c
end

local function matches(q)
    if filter_index == 2 and q.status ~= "active" then return false end
    if filter_index == 3 and q.status ~= "done" then return false end
    if filter_index == 4 and q.status ~= "not_started" then return false end
    if filter_index == 5 and q.status ~= "no_states" then return false end
    if search ~= "" then
        local hay = (q.id .. " " .. q.name):lower()
        if not hay:find(search:lower(), 1, true) then return false end
    end
    return true
end

local function status_text(q)
    if q.status == "done" then return "done" end
    if q.status == "active" then
        return "order " .. tostring(q.state.order) .. ": " .. tostring(q.state.text or "")
    end
    if q.status == "not_started" then return "not started" end
    if q.status == "no_states" then return "no state data" end
    if q.status == "error" then return "error: " .. tostring(q.why) end
    return "reading..."
end

local function status_tone(q)
    if q.status == "done" then return "good" end
    if q.status == "active" then return "warning" end
    if q.status == "error" then return "bad" end
    return "muted"
end


function on_workspace()
    local kit = core.ui.kit
    local c = counts()

    kit.heading("Quest Debug", { subtitle = "Every quest in the game data and its state", icon = icon("scroll-text") })

    kit.grid(4, function(i)
        if i == 1 then
            kit.stat("Quests", #quests, { unit = c.pending > 0 and (c.pending .. " still reading") or nil })
        elseif i == 2 then
            kit.stat("Done", c.done)
        elseif i == 3 then
            kit.stat("Active", c.active, { unit = #active .. " in the log" })
        else
            local extra = c.no_states .. " without states"
            if c.error > 0 then extra = extra .. ", " .. c.error .. " errors" end
            kit.stat("Not started", c.not_started, { unit = extra })
        end
    end, { min = 180 })

    if load_error then
        kit.space(6)
        kit.callout("error", load_error)
    end
    if note then
        kit.space(6)
        kit.callout("info", note)
    end

    kit.space(8)

    kit.columns({ 3, 2 }, function(col)
        if col == 1 then
            kit.card("All quests", function()
                local fch, idx = kit.segmented("filter", FILTERS, filter_index)
                if fch then
                    filter_index = idx
                    page = 1
                end
                local ch, v = kit.input("search", search, { hint = "id or name" })
                if ch then
                    search = v
                    page = 1
                end
                kit.space(4)

                local shown = {}
                for _, q in ipairs(quests) do
                    if matches(q) then shown[#shown + 1] = q end
                end

                if #shown == 0 then
                    kit.empty(icon("search") or "scroll-text", "No quests", "Nothing matches this filter.")
                    return
                end

                local pages = math.max(1, math.ceil(#shown / PAGE_SIZE))
                if page > pages then page = pages end
                local first = (page - 1) * PAGE_SIZE + 1
                local last = math.min(first + PAGE_SIZE - 1, #shown)

                local rows = {}
                for i = first, last do
                    local q = shown[i]
                    local tone = status_tone(q)
                    rows[#rows + 1] = {
                        { q.id, q.id == selected_id and "accent" or nil },
                        q.name,
                        tostring(q.act or "?"),
                        tostring(q.type or "?"),
                        { status_text(q), tone },
                    }
                end

                local clicked = kit.table("quests", { "Id", "Name", "Act", "Type", "State" }, rows,
                    { weights = { 3, 3, 1, 2, 6 } })
                if clicked then selected_id = shown[first + clicked - 1].id end

                kit.space(4)
                local pch, np = kit.pager("questpages", page, pages)
                if pch then page = np end
                kit.same_line()
                kit.text(string.format("%d-%d of %d", first, last, #shown), { muted = true })
            end)
        else
            local q = selected_id and by_id[selected_id] or nil
            kit.card(q and (q.id .. "  " .. q.name) or "Selected quest", function()
                if not q then
                    kit.text("Pick a quest on the left.", { muted = true })
                    return
                end
                read_state(q)
                local st = q.state
                kit.kv("Status", q.status)
                kit.kv("Act", tostring(q.act or "?"))
                kit.kv("Type", tostring(q.type or "?"))
                if st then
                    kit.kv("Order", tostring(st.order))
                    kit.kv("Complete", tostring(st.complete))
                    kit.kv("Visible", st.visible == nil and ("? " .. tostring(st.visible_reason)) or tostring(st.visible))
                    kit.space(4)
                    kit.text(tostring(st.text or ""))
                    if st.message then kit.text(st.message, { muted = true }) end
                elseif q.why then
                    kit.kv("Reason", q.why)
                end
            end)

            kit.card("Active now", function()
                if #active == 0 then
                    if not active_why then
                        kit.text("No active quests.", { muted = true })
                        return
                    end
                    kit.text("get_active: " .. active_why .. "; showing get_state instead.", { muted = true })
                    kit.space(4)
                    local n = 0
                    for _, q in ipairs(quests) do
                        if q.status == "active" then
                            n = n + 1
                            if n <= 8 then
                                kit.kv(q.id .. "  " .. q.name, tostring(q.state.text or ""))
                            end
                        end
                    end
                    if n > 8 then
                        kit.text("+" .. (n - 8) .. " more under the Active filter", { muted = true })
                    end
                    return
                end
                for i = 1, math.min(#active, 8) do
                    local a = active[i]
                    kit.kv(tostring(a.id) .. "  " .. tostring(a.name),
                        (a.here and "here  " or "") .. tostring(a.objective or a.text or ""))
                end
                if #active > 8 then
                    kit.text("+" .. (#active - 8) .. " more in the export", { muted = true })
                end
            end)

            kit.card("Data", function()
                kit.kv("Quest flags set", flags.quest)
                kit.kv("League flags set", flags.league)
                kit.kv("Table columns", #columns)
                kit.space(6)
                if kit.button("Reload table", { icon = icon("refresh-cw") }) then
                    load_quests()
                end
                kit.same_line()
                if kit.button("Export", { kind = "primary", icon = icon("download") }) then
                    export()
                end
            end)
        end
    end)
end
