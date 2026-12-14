local SORTS = {
    { key = "price", label = "Price" },
    { key = "indexed", label = "Recently Listed" },
    { key = "statgroup.0", label = "Weighted Sum" },
    { key = "dps", label = "DPS" },
    { key = "pdps", label = "Physical DPS" },
    { key = "edps", label = "Elemental DPS" },
    { key = "ar", label = "Armour" },
    { key = "ev", label = "Evasion" },
    { key = "es", label = "Energy Shield" },
    { key = "quality", label = "Quality" },
    { key = "ilvl", label = "Item Level" },
    { key = "aps", label = "Attacks per Second" },
    { key = "crit", label = "Critical Chance" },
    { key = "res_total", label = "Total Resistances" },
    { key = "fee", label = "Fee" },
}

local DIRS = { { key = "asc", label = "Ascending" }, { key = "desc", label = "Descending" } }

local state = {
    folders = {},
    next_id = 1,
    selected = nil,
    sort = 1,
    dir = 1,
    overlay = true,
    url = "",
    rename_id = nil,
    rename_buf = "",
    new_folder = "",
    status = nil,
    status_kind = "info",
    status_at = 0,
    busy = false,
}

local function now()
    return core.get_update_time() or 0
end

local function say(kind, text)
    state.status_kind = kind
    state.status = text
    state.status_at = now()
end

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function new_id()
    local id = state.next_id
    state.next_id = id + 1
    return id
end

local function save()
    local out = {
        next_id = state.next_id,
        folders = {},
        sort = state.sort,
        dir = state.dir,
        overlay = state.overlay,
    }
    for i, f in ipairs(state.folders) do
        local items = {}
        for j, it in ipairs(f.items) do
            items[j] = { id = it.id, name = it.name, query = it.query, sort = it.sort, dir = it.dir }
        end
        out.folders[i] = { id = f.id, name = f.name, items = items }
    end
    core.storage.set("bookmarks", out)
end

local function load()
    local data = core.storage.get("bookmarks")
    if type(data) ~= "table" then
        state.folders = { { id = 1, name = "Default", items = {} } }
        state.next_id = 2
        state.selected = 1
        return
    end
    state.next_id = tonumber(data.next_id) or 1
    state.sort = tonumber(data.sort) or 1
    state.dir = tonumber(data.dir) or 1
    state.overlay = data.overlay ~= false
    state.folders = {}
    if type(data.folders) == "table" then
        for _, f in ipairs(data.folders) do
            if type(f) == "table" then
                local folder = {
                    id = tonumber(f.id) or new_id(),
                    name = trim(f.name) ~= "" and f.name or "Folder",
                    items = {},
                }
                if type(f.items) == "table" then
                    for _, it in ipairs(f.items) do
                        if type(it) == "table" and type(it.query) == "table" then
                            folder.items[#folder.items + 1] = {
                                id = tonumber(it.id) or new_id(),
                                name = trim(it.name) ~= "" and it.name or "Bookmark",
                                query = it.query,
                                sort = tonumber(it.sort) or 1,
                                dir = tonumber(it.dir) or 1,
                            }
                        end
                    end
                end
                state.folders[#state.folders + 1] = folder
            end
        end
    end
    if #state.folders == 0 then
        state.folders = { { id = new_id(), name = "Default", items = {} } }
    end
    local max = 0
    for _, f in ipairs(state.folders) do
        if f.id > max then max = f.id end
        for _, it in ipairs(f.items) do
            if it.id > max then max = it.id end
        end
    end
    if state.next_id <= max then state.next_id = max + 1 end
    state.selected = state.folders[1].id
end

local function folder_by_id(id)
    for i, f in ipairs(state.folders) do
        if f.id == id then return f, i end
    end
    return nil, nil
end

local function selected_folder()
    local f = folder_by_id(state.selected)
    if f then return f end
    state.selected = state.folders[1].id
    return state.folders[1]
end

local function add_folder(name)
    local clean = trim(name)
    local f = { id = new_id(), name = clean ~= "" and clean or ("Folder " .. (#state.folders + 1)), items = {} }
    state.folders[#state.folders + 1] = f
    state.selected = f.id
    save()
    return f
end

local function remove_folder(id)
    local _, idx = folder_by_id(id)
    if not idx then return end
    table.remove(state.folders, idx)
    if #state.folders == 0 then
        state.folders = { { id = new_id(), name = "Default", items = {} } }
    end
    if state.selected == id then state.selected = state.folders[1].id end
    save()
end

local function remove_bookmark(folder, id)
    for i, it in ipairs(folder.items) do
        if it.id == id then
            table.remove(folder.items, i)
            save()
            return
        end
    end
end

local function opt_value(v)
    if type(v) == "table" then return v.option end
    return v
end

local function describe_query(q)
    if type(q) ~= "table" then return "Bookmark" end
    local name = opt_value(q.name) or opt_value(q.type)
    if type(name) == "string" and name ~= "" then return name end
    local f = q.filters
    local cat = f and f.type_filters and f.type_filters.filters and f.type_filters.filters.category
    cat = cat and opt_value(cat.option or cat)
    if type(cat) == "string" and cat ~= "" then return cat end
    if type(q.stats) == "table" then
        local rows = 0
        for _, g in ipairs(q.stats) do
            rows = rows + #(g.filters or {})
        end
        if rows > 0 then return rows .. " stat filters" end
    end
    return "Bookmark"
end

local function query_summary(q)
    if type(q) ~= "table" then return "empty query" end
    local parts = {}
    if q.status then parts[#parts + 1] = "status " .. tostring(opt_value(q.status)) end
    if q.name then parts[#parts + 1] = "name " .. tostring(opt_value(q.name)) end
    if q.type then parts[#parts + 1] = "type " .. tostring(opt_value(q.type)) end
    if type(q.stats) == "table" then
        local groups, rows = 0, 0
        for _, g in ipairs(q.stats) do
            groups = groups + 1
            rows = rows + #(g.filters or {})
        end
        if groups > 0 then parts[#parts + 1] = groups .. " stat groups / " .. rows .. " rows" end
    end
    if type(q.filters) == "table" then
        local n = 0
        for _, g in pairs(q.filters) do
            for _ in pairs(g.filters or {}) do n = n + 1 end
        end
        if n > 0 then parts[#parts + 1] = n .. " filters" end
    end
    if #parts == 0 then return "empty query" end
    return table.concat(parts, "  |  ")
end

local function sort_arg(sort_index, dir_index)
    local s = SORTS[sort_index or 1] or SORTS[1]
    local d = DIRS[dir_index or 1] or DIRS[1]
    return { key = s.key, dir = d.key }
end

local function apply(item)
    local st = core.market.get_state()
    if not st or not st.open then
        say("warning", "Open the market window first.")
        return
    end
    if not st.ready then
        say("warning", "The market filter data is not ready yet.")
        return
    end
    if st.searching then
        say("warning", "A search is still running.")
        return
    end
    if st.tab ~= "search" then
        local ok, reason = core.market.select_tab("search")
        if not ok then
            say("error", "Cannot select the search tab: " .. tostring(reason))
            return
        end
    end
    local q = {}
    for k, v in pairs(item.query) do q[k] = v end
    q.sort = sort_arg(item.sort, item.dir)
    local ok, reason = core.market.search(q)
    if ok then
        say("success", "Searching: " .. item.name)
    else
        say("error", "Search refused: " .. tostring(reason))
    end
end

local function save_current(folder, name)
    local q, reason = core.market.get_query()
    if not q then
        say("error", "Cannot read the search form: " .. tostring(reason))
        return
    end
    local clean = trim(name)
    local item = {
        id = new_id(),
        name = clean ~= "" and clean or describe_query(q),
        query = q,
        sort = state.sort,
        dir = state.dir,
    }
    folder.items[#folder.items + 1] = item
    save()
    say("success", "Saved '" .. item.name .. "' to " .. folder.name)
end

local function parse_trade_input(input)
    input = trim(input)
    if input == "" then return nil, nil end
    local league, id = input:match("/trade2?/search/poe2/([^/]+)/([^/?#]+)")
    if league and id then return league, id end
    league, id = input:match("^([^/]+)/([%w_%-]+)$")
    if league and id then return league, id end
    if input:match("^[%w_%-]+$") then return nil, input end
    return nil, nil
end

local function league_name()
    local rows = core.market.results(1)
    if type(rows) == "table" and rows[1] and type(rows[1].league) == "string" and rows[1].league ~= "" then
        return rows[1].league
    end
    local me = core.object_manager.get_local_player()
    local name = me and me:get_name()
    if type(name) == "string" and name ~= "" then
        local contact = core.social.get_contact(name)
        if contact and type(contact.league) == "string" and contact.league ~= "" then
            return contact.league
        end
    end
    return nil
end

local function import_url(input, folder, apply_now)
    local league, id = parse_trade_input(input)
    if not id then
        say("error", "Give a trade URL, 'league/id' or a search id.")
        return
    end
    if not league then league = league_name() end
    if not league then
        say("error", "League unknown: paste the full trade URL.")
        return
    end
    if state.busy then
        say("warning", "A fetch is already running.")
        return
    end
    state.busy = true
    local url = ("https://www.pathofexile.com/api/trade2/search/poe2/%s/%s"):format(league, id)
    local req = core.http.get(url, { ["User-Agent"] = "Unlisted.PoE2 MarketAssistant" }, function(r)
        state.busy = false
        if not r or r.error then
            say("error", "Fetch failed: " .. tostring(r and r.error or "no response"))
            return
        end
        if r.status ~= 200 then
            say("error", "Fetch failed: HTTP " .. tostring(r.status))
            return
        end
        local data = core.http.json_decode(r.body or "")
        local q = data and (data.query or (data.result and data.result.query))
        if type(q) ~= "table" then
            say("error", "The response holds no query.")
            return
        end
        local item = {
            id = new_id(),
            name = describe_query(q) .. " (" .. id .. ")",
            query = q,
            sort = state.sort,
            dir = state.dir,
        }
        folder.items[#folder.items + 1] = item
        save()
        say("success", "Imported '" .. item.name .. "'")
        if apply_now then apply(item) end
    end)
    if not req then
        state.busy = false
        say("error", "The host refused the request.")
    end
end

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

local function sort_labels()
    local t = {}
    for i, s in ipairs(SORTS) do t[i] = s.label end
    return t
end

local function dir_labels()
    local t = {}
    for i, d in ipairs(DIRS) do t[i] = d.label end
    return t
end

local function market_anchor()
    local x, y
    local tabs = core.market.get_tabs()
    if type(tabs) == "table" then
        for _, t in ipairs(tabs) do
            if t.shown and t.x and t.y then
                if not x or t.x < x then x = t.x end
                if not y or t.y < y then y = t.y end
            end
        end
    end
    if x and y then return x, y end
    local w, h = core.render.screen_size()
    return math.floor((w or 1280) * 0.60), math.floor((h or 720) * 0.08)
end

function on_workspace()
    local kit = core.ui.kit
    local st = core.market.get_state()
    local open = st and st.open or false
    local ready = st and st.ready or false

    kit.heading("Market Assistant", {
        subtitle = "Save market searches and run them with one click",
        icon = icon("bookmark"),
    })

    kit.grid(4, function(i)
        if i == 1 then
            kit.stat("Market", open and "open" or "closed")
        elseif i == 2 then
            kit.stat("Search form", ready and "ready" or (st and st.resource or "unknown"))
        elseif i == 3 then
            local n = 0
            for _, f in ipairs(state.folders) do n = n + #f.items end
            kit.stat("Bookmarks", n, { unit = #state.folders .. " folders" })
        else
            kit.stat("Results", st and st.loaded or 0, { unit = "of " .. (st and #(st.ids or {}) or 0) })
        end
    end, { min = 200 })

    if state.status then
        kit.space(8)
        kit.callout(state.status_kind, state.status)
    end

    kit.space(8)

    kit.columns({ 2, 1 }, function(col)
        if col == 1 then
            local folder = selected_folder()
            kit.card("Bookmarks", function()
                local names = {}
                local index = 1
                for i, f in ipairs(state.folders) do
                    names[i] = f.name .. "  " .. #f.items
                    if f.id == state.selected then index = i end
                end
                local changed, pick = kit.segmented("folders", names, index)
                if changed then
                    state.selected = state.folders[pick].id
                    folder = selected_folder()
                end

                kit.space(6)
                if kit.button("Save current search", { kind = "primary", icon = icon("plus") }) then
                    save_current(folder)
                end
                kit.same_line()
                if kit.button("Delete folder", { kind = "danger", icon = icon("trash-2") }) then
                    remove_folder(folder.id)
                    folder = selected_folder()
                end

                kit.space(8)
                if #folder.items == 0 then
                    kit.empty("bookmark", "No bookmarks here",
                        "Open the market, build a search and press Save current search.")
                else
                    for _, it in ipairs(folder.items) do
                        kit.field(it.name, function()
                            if kit.button("##run" .. it.id, { kind = "primary", icon = icon("play") }) then
                                apply(it)
                            end
                            kit.tooltip("Run this search")
                            kit.same_line()
                            if kit.button("##edit" .. it.id, { kind = "ghost", icon = icon("pencil") }) then
                                state.rename_id = (state.rename_id ~= it.id) and it.id or nil
                                state.rename_buf = it.name
                            end
                            kit.same_line()
                            if kit.button("##del" .. it.id, { kind = "danger", icon = icon("trash-2") }) then
                                remove_bookmark(folder, it.id)
                            end
                        end, { detail = query_summary(it.query) })
                        kit.reveal("edit" .. it.id, state.rename_id == it.id, function()
                            kit.field("Name", function()
                                local ch, v, entered = kit.input("name" .. it.id, state.rename_buf)
                                if ch then state.rename_buf = v end
                                if entered then
                                    local clean = trim(state.rename_buf)
                                    if clean ~= "" then it.name = clean end
                                    state.rename_id = nil
                                    save()
                                end
                            end)
                            kit.field("Sort", function()
                                local ch, idx = kit.dropdown("sort" .. it.id, sort_labels(), it.sort or 1)
                                if ch then
                                    it.sort = idx
                                    save()
                                end
                            end)
                            kit.field("Direction", function()
                                local ch, idx = kit.dropdown("dir" .. it.id, dir_labels(), it.dir or 1)
                                if ch then
                                    it.dir = idx
                                    save()
                                end
                            end)
                        end)
                    end
                end
            end)
        else
            kit.card("New folder", function()
                local ch, v, entered = kit.input("newfolder", state.new_folder, { hint = "Folder name" })
                if ch then state.new_folder = v end
                local add = kit.button("Add folder", { icon = icon("folder-plus") })
                if (entered or add) and trim(state.new_folder) ~= "" then
                    add_folder(state.new_folder)
                    state.new_folder = ""
                end
            end)

            kit.card("Import from trade site", function()
                kit.text("A pathofexile.com trade URL, 'league/id' or a bare search id.", { muted = true })
                local ch, v, entered = kit.input("url", state.url, { hint = "https://www.pathofexile.com/trade2/..." })
                if ch then state.url = v end
                local go = kit.button("Import", { kind = "primary", icon = icon("download") })
                kit.same_line()
                local go_search = kit.button("Import and search", { icon = icon("play") })
                if entered or go then
                    import_url(state.url, selected_folder(), false)
                elseif go_search then
                    import_url(state.url, selected_folder(), true)
                end
                if state.busy then
                    kit.space(6)
                    kit.text("Fetching...", { muted = true })
                end
            end)

            kit.card("Defaults", function()
                kit.field("Sort", function()
                    local ch, idx = kit.dropdown("defsort", sort_labels(), state.sort)
                    if ch then
                        state.sort = idx
                        save()
                    end
                end, { changed = state.sort ~= 1 })
                kit.field("Direction", function()
                    local ch, idx = kit.dropdown("defdir", dir_labels(), state.dir)
                    if ch then
                        state.dir = idx
                        save()
                    end
                end, { changed = state.dir ~= 1 })
                kit.field("Overlay", function()
                    local ch, v = kit.toggle("overlay", state.overlay)
                    if ch then
                        state.overlay = v
                        save()
                    end
                end, { detail = "Bookmark bar while the market window is open" })
            end)
        end
    end)
end

function on_render()
    if not state.overlay then return end
    local st = core.market.get_state()
    if not st or not st.open then return end

    local ax, ay = market_anchor()
    core.imgui.set_next_window_pos(ax, ay + 6, "first_use")
    core.imgui.set_next_window_size(340, 0, "first_use")
    core.imgui.set_next_window_bg_alpha(0.85)

    local visible = core.imgui.begin_window("Market Assistant##ma", {
        no_collapse = true,
        always_auto_resize = true,
    })
    if visible then
        local folder = selected_folder()
        local names = {}
        local index = 1
        for i, f in ipairs(state.folders) do
            names[i] = f.name
            if f.id == state.selected then index = i end
        end

        core.imgui.set_next_item_width(150)
        local changed, pick = core.imgui.combo("##ma_folder", index, names)
        if changed then
            state.selected = state.folders[pick].id
            folder = selected_folder()
        end
        core.imgui.same_line()
        if core.imgui.small_button("Save current") then
            save_current(folder)
        end
        core.imgui.set_item_tooltip("Stores the search form as a bookmark in this folder")

        core.imgui.separator()

        if #folder.items == 0 then
            core.imgui.text_disabled("(no bookmarks)")
        else
            for _, it in ipairs(folder.items) do
                if core.imgui.small_button("Run##ma_use_" .. it.id) then
                    apply(it)
                end
                core.imgui.set_item_tooltip(query_summary(it.query))
                core.imgui.same_line()
                core.imgui.text(it.name)
            end
        end

        if state.status and (now() - state.status_at) < 6000 then
            core.imgui.separator()
            local theme = core.ui.theme()
            local color = theme.text2
            if state.status_kind == "error" then
                color = theme.error
            elseif state.status_kind == "success" then
                color = theme.success
            elseif state.status_kind == "warning" then
                color = theme.warning
            end
            core.imgui.text_colored(color, state.status)
        end
    end
    core.imgui.end_window()
end

function on_unload()
    save()
end

load()
