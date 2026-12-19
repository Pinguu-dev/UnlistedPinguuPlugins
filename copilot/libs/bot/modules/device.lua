local Items = require("bot.items")
local Stash = require("bot.modules.stash")

local M = {
    id = "device",
    name = "Map Device",
    icon = "map",
    scope = "town",
    order = 9,
    text = "Picks a waystone by your specs, chooses the next Atlas node, puts the waystone and tablets into the map device, opens the map and walks into the portal.",
    defaults = {
        enabled = true,
        waystone_tabs = "",
        prefer_unattempted = true,
        prefer_content = "",
        avoid_corrupted = false,
        max_jumps = 0,
        specs = {
            { name = "Default Rare", tiers = "5-16", rarity = "rare", required = "", blacklist = "", preroll = true, exalt = false, prefer = "highest" },
            { name = "Default Magic", tiers = "1-4", rarity = "magic", required = "", blacklist = "", preroll = true, exalt = false, prefer = "highest" },
        },
        tablets = {
            { enabled = false, contains = "" },
            { enabled = false, contains = "" },
            { enabled = false, contains = "" },
            { enabled = false, contains = "" },
        },
    },
}

local STEP_TIMEOUT_MS = 20000
local PREROLL = {
    normal = { magic = "Orb of Transmutation", rare = "Orb of Alchemy" },
    magic = { rare = "Regal Orb" },
}

local st = { step = "waystone", at = nil, node = nil, waystone = nil, tablet_slot = 1, pins = nil, note = nil }

function M.on_area()
    st = { step = "waystone", at = nil, node = nil, waystone = nil, tablet_slot = 1, pins = st.pins, note = nil }
end

local function tiers_of(text)
    local set = {}
    for part in string.gmatch(text or "", "[^,]+") do
        local a, b = part:match("(%d+)%s*%-%s*(%d+)")
        if a then
            for t = tonumber(a), tonumber(b) do set[t] = true end
        else
            local n = tonumber(part:match("%d+"))
            if n then set[n] = true end
        end
    end
    return set
end
M.tiers_of = tiers_of

local function words(text)
    local out = {}
    for part in string.gmatch(text or "", "[^,]+") do
        local s = part:gsub("^%s+", ""):gsub("%s+$", ""):lower()
        if s ~= "" then out[#out + 1] = s end
    end
    return out
end

local RANK = { normal = 1, magic = 2, rare = 3, unique = 4 }

local function spec_accepts(spec, item)
    if not item.tier then return false end
    if not tiers_of(spec.tiers)[item.tier] then return false end
    local mods = (item.mods or ""):lower()
    for _, w in ipairs(words(spec.required)) do
        if not mods:find(w, 1, true) then return false end
    end
    for _, w in ipairs(words(spec.blacklist)) do
        if mods:find(w, 1, true) then return false end
    end
    if not spec.preroll and RANK[item.rarity] < RANK[spec.rarity or "normal"] then return false end
    return true
end

local function pick_waystone(mc, rows)
    for _, spec in ipairs(mc.specs or {}) do
        local best, bt = nil, nil
        for _, row in ipairs(rows) do
            if row.class == "Map" then
                local item = Items.normalize(row, false)
                if spec_accepts(spec, item) then
                    local better = not best or (spec.prefer == "lowest" and item.tier < bt) or (spec.prefer ~= "lowest" and item.tier > bt)
                    if better then best, bt = row, item.tier end
                end
            end
        end
        if best then return best, spec end
    end
    return nil
end
M.pick_waystone = pick_waystone

local function step(name, note)
    st.step = name
    st.at = nil
    st.note = note
end

local function timed_out(ctx, ms)
    st.at = st.at or ctx.now
    return ctx.now - st.at > (ms or STEP_TIMEOUT_MS)
end

local function withdraw_waystone(ctx, mc)
    local open, note = ctx.act.open_stash(ctx)
    if not open then return "running", note end
    local tabs = Stash.list_of(mc.waystone_tabs)
    if #tabs == 0 then
        local all = core.stash.get_tabs() or {}
        for _, t in ipairs(all) do
            if tostring(t.type or ""):lower():find("map", 1, true) then tabs[#tabs + 1] = t.name end
        end
        if #tabs == 0 then
            for _, t in ipairs(all) do
                if not t.is_folder and not t.remove_only then tabs[#tabs + 1] = t.name end
            end
        end
    end
    st.checked = st.checked or {}
    for _, tab in ipairs(tabs) do
        if not st.checked[tab] then
            local state = core.stash.get_tab_state(tab)
            if state and not state.shown then
                if ctx.act.every("device_show_" .. tostring(tab), 900, ctx.now) then core.stash.show_tab(tab) end
                return "running", "opening stash tab " .. tostring(tab)
            end
            if state and not state.loaded then
                if ctx.act.every("device_load_" .. tostring(tab), 1500, ctx.now) then core.stash.load_tab(tab) end
                return "running", "loading stash tab " .. tostring(tab)
            end
            local items = core.stash.get_items(tab)
            local row = items and pick_waystone(mc, items) or nil
            if row then
                if ctx.act.every("device_withdraw", 700, ctx.now) then
                    local r, why = core.stash.withdraw(row, { tab = tab })
                    if not r then core.log("Bot: withdraw refused: " .. tostring(why)) end
                end
                return "running", "taking a waystone from " .. tostring(tab)
            end
            st.checked[tab] = true
        end
    end
    return "fail", "no waystone matches your specs (checked " .. #tabs .. " tabs)"
end

local function preroll(ctx, row, spec)
    if not spec.preroll then return false end
    local want = spec.rarity or "normal"
    local have = row.rarity or "normal"
    local orb = PREROLL[have] and PREROLL[have][want]
    if not orb and have == "rare" and spec.exalt and #(row.mods or {}) < 6 then orb = "Exalted Orb" end
    if not orb then return false end
    local currency = Items.find(orb)
    if not currency then return false end
    if ctx.act.every("device_preroll", 700, ctx.now) then
        core.inventory.apply("main", currency, "main", row, { queued = true })
    end
    return true
end

local function node_score(mc, n, here)
    local s = 0
    local state = n.state or {}
    local e = tostring(state.pin_state or ""):lower()
    if e == "complete" or e == "unavailable" then return nil end
    if mc.avoid_corrupted and state.corrupted then return nil end
    if mc.prefer_unattempted and e ~= "failed" then s = s + 50 end
    for _, w in ipairs(words(mc.prefer_content)) do
        for _, c in ipairs(n.content or {}) do
            if tostring(c):lower():find(w, 1, true) then s = s + 40 end
        end
    end
    if state.powerful_boss then s = s + 5 end
    if here then
        local dx, dy = n.x - here.x, n.y - here.y
        s = s - math.sqrt(dx * dx + dy * dy) / 50
    end
    return s
end

local function choose_node(mc, tier)
    local nodes = core.endgame.get_nodes()
    if not nodes then return nil, nil, 0, "no Atlas pins yet" end
    local counts = { total = #nodes, available = 0, too_high = 0 }
    local here = core.endgame.get_current_node()
    local best, bs, index = nil, -math.huge, nil
    for i, n in ipairs(nodes) do
        local e = tostring((n.state or {}).pin_state or ""):lower()
        if e == "available" or e == "failed" then counts.available += 1 end
        if (e == "available" or e == "failed") and (n.required_tier or 0) > tier then counts.too_high += 1 end
        if (e == "available" or e == "failed") and (n.required_tier or 0) <= tier then
            local s = node_score(mc, n, here)
            if s and s > bs then best, bs, index = n, s, i end
        end
    end
    return best, index, #nodes, string.format("%d pins, %d open, %d need a higher tier than T%s", counts.total, counts.available, counts.too_high, tostring(tier))
end

local function find_pin_container()
    local function good(path)
        local el = core.game_ui.get_element(path)
        return el and (el.child_count or 0) >= 300
    end
    if good({ 24, 1, 7 }) then return { 24, 1, 7 } end
    local queue = { {} }
    local head = 1
    while head <= #queue and head < 400 do
        local path = queue[head]
        head = head + 1
        local el = core.game_ui.get_element(#path == 0 and "" or path, { children = true })
        for _, c in ipairs((el and el.children) or {}) do
            local p2 = {}
            for i, v in ipairs(path) do p2[i] = v end
            p2[#p2 + 1] = c.index
            if (c.child_count or 0) >= 300 and c.on_screen then return p2 end
            if (c.child_count or 0) > 0 and #p2 < 4 then queue[#queue + 1] = p2 end
        end
    end
    return nil
end

local function pin_rect(index, count)
    st.pins = st.pins or find_pin_container()
    if not st.pins then return nil end
    local el = core.game_ui.get_element(st.pins, { children = true })
    if not el or not el.children then
        st.pins = nil
        return nil
    end
    local order = {}
    for _, c in ipairs(el.children) do
        local r = c.rect
        if r and r.w and (r.x ~= 0 or r.y ~= 0) then order[#order + 1] = r end
    end
    if #order ~= count then return nil end
    return order[index]
end

local logged_portals = {}

local function portals(ctx)
    local dev = core.endgame.get_map_device()
    local dev_id = dev and dev:get_id()
    local out = {}
    for _, e in ipairs(core.object_manager.get_entities({ max_distance = 120 }) or {}) do
        local kind = e:get_kind()
        local path = tostring(e:get_path() or "")
        if e:get_id() ~= dev_id and (kind == "portal" or path:find("Portal", 1, true)) and kind ~= "monster" and kind ~= "item" then
            local okO, owner = pcall(e.get_portal_owner, e)
            owner = okO and owner or nil
            local id = e:get_id()
            if id and not logged_portals[id] then
                logged_portals[id] = true
                core.log("Bot: hideout portal " .. path .. " kind=" .. tostring(kind) .. " owner=" .. tostring(owner))
            end
            if owner == nil or owner == "" or owner == ctx.me:get_name() then out[#out + 1] = e end
        end
    end
    return out
end

local function new_portal(ctx)
    for _, e in ipairs(portals(ctx)) do
        if not (st.old_portals or {})[e:get_id()] then return e end
    end
    return nil
end

function M.need()
    return true
end

function M.status()
    return st.step, st.note, st.node
end

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    if st.step == "waystone" then
        if not st.old_portals then
            st.old_portals = {}
            for _, e in ipairs(portals(ctx)) do
                st.old_portals[e:get_id()] = true
                local name = tostring(e:get_name() or "")
                local last = ctx.bot.stats.data().maps[1]
                local finished_here = last and last.reason == "map done" and name:lower():find(tostring(last.name):lower(), 1, true)
                if not st.reuse_id and name ~= "" and not finished_here and not name:lower():find("complet", 1, true) then
                    st.reuse_id = e:get_id()
                    ctx.event("an open map is still running (" .. name .. "), going back in")
                end
            end
        end
        if st.reuse_id then
            step("portal", "back into the open map")
        end
    end
    if st.step == "waystone" then
        local row, spec = pick_waystone(mc, Items.main())
        if timed_out(ctx, 60000) then return "fail", "could not get a waystone ready" end
        if not row then return withdraw_waystone(ctx, mc) end
        if preroll(ctx, row, spec) then return "running", "pre-rolling the waystone" end
        st.waystone = { tier = Items.tier(row), name = row.name, item_id = row.item_id }
        ctx.act.close_panels(ctx.now)
        step("open", "waystone T" .. tostring(st.waystone.tier))
    end
    if st.step == "open" then
        if core.endgame.is_open() == true then
            step("node")
        else
            local dev = core.endgame.get_map_device()
            if not dev then return "fail", "no map device in this area" end
            if timed_out(ctx) then return "fail", "map device did not open" end
            ctx.act.interact(ctx, dev, "map_device", { retry_ms = 1500 })
            return "running", "opening the map device"
        end
    end
    if st.step == "node" then
        if not st.node then
            if not ctx.act.every("device_nodes", 1000, ctx.now) then return "running", "reading the Atlas" end
            local node, index, count, info = choose_node(mc, st.waystone and st.waystone.tier or 16)
            if not node then
                if not timed_out(ctx, 10000) then return "running", "reading the Atlas (" .. tostring(info) .. ")" end
                return "fail", "no Atlas node fits the waystone: " .. tostring(info)
            end
            st.node = { id = node.id, x = node.x, y = node.y, name = node.area_name or node.area or tostring(node.id), index = index, count = count }
            ctx.event("next map: " .. st.node.name)
        end
        local active = core.endgame.get_active_node()
        if active and active.map_device and active.id == st.node.id then
            step("insert")
        else
            if timed_out(ctx) then return "fail", "could not select " .. st.node.name end
            if ctx.act.every("device_pin", 1200, ctx.now) then
                local sx, sy = nil, nil
                if core.endgame.get_node_points then
                    for _, pt in ipairs(core.endgame.get_node_points() or {}) do
                        if pt.x == st.node.x and pt.y == st.node.y then sx, sy = pt.sx, pt.sy end
                    end
                end
                if not sx then
                    local r = pin_rect(st.node.index, st.node.count)
                    if r then sx, sy = r.x + r.w / 2, r.y + r.h / 2 end
                end
                local sw, sh = core.render.screen_size()
                local inside = sx and sx > 40 and sy > 40 and sx < (sw or 9999) - 40 and sy < (sh or 9999) - 140
                if inside and (st.centered or 0) > 0 then
                    local ok, why = core.input.click("left", sx, sy)
                    st.note = ok and nil or ("click refused: " .. tostring(why))
                    if not ok then core.log("Bot: atlas pin click refused: " .. tostring(why)) end
                else
                    core.endgame.center_camera(st.node.id)
                    st.centered = (st.centered or 0) + 1
                end
            end
            return "running", "selecting " .. st.node.name .. (st.note and (" (" .. st.note .. ")") or "")
        end
    end
    if st.step == "insert" then
        local active = core.endgame.get_active_node()
        local in_device = 0
        local inv = active and active.waystone_inventory
        if inv and inv ~= "" then
            for _, it in ipairs(core.inventory.get_items(inv) or {}) do
                if it.class == "Map" then in_device = in_device + 1 end
            end
        end
        local row = nil
        for _, r in ipairs(Items.main()) do
            if st.waystone and r.item_id ~= nil and r.item_id == st.waystone.item_id then row = r end
        end
        if not row and not (st.waystone and st.waystone.item_id) then row = pick_waystone(mc, Items.main()) end
        if st.inserted and row and in_device == 0 and ctx.now - (st.inserted_at or 0) > 5000 then st.inserted = false end
        if in_device > 0 or (st.inserted and not row) then
            step("tablets")
        elseif not row then
            return "fail", "the chosen waystone is gone"
        else
            if timed_out(ctx) then return "fail", "waystone did not go into the device" end
            if not st.inserted and ctx.act.every("device_insert", 2500, ctx.now) then
                local r, why = core.inventory.transfer("main", row, "map_device")
                if r then
                    st.inserted = true
                    st.inserted_at = ctx.now
                else
                    st.note = tostring(why)
                    core.log("Bot: waystone transfer refused: " .. tostring(why) .. " (popup " .. tostring(active and active.slot_state) .. ")")
                end
            end
            return "running", "putting the waystone in" .. (st.note and (" (" .. st.note .. ")") or "")
        end
    end
    if st.step == "tablets" then
        local slots = mc.tablets or {}
        while st.tablet_slot <= #slots and not (slots[st.tablet_slot] and slots[st.tablet_slot].enabled) do
            st.tablet_slot = st.tablet_slot + 1
        end
        if st.tablet_slot > #slots or core.endgame.is_tablet_unlocked() ~= true then
            step("activate")
        else
            local spec = slots[st.tablet_slot]
            local want = (spec.contains or ""):lower()
            local tablet = nil
            for _, row in ipairs(Items.main()) do
                if row.class == "TowerAugmentation" and (want == "" or tostring(row.name):lower():find(want, 1, true) or Items.mods_text(row):lower():find(want, 1, true)) then
                    tablet = row
                    break
                end
            end
            if not tablet then
                st.tablet_slot = st.tablet_slot + 1
            elseif ctx.act.every("device_tablet", 900, ctx.now) then
                local cursor = core.inventory.get_items("cursor") or {}
                if #cursor == 0 then
                    core.inventory.lift("main", tablet)
                else
                    core.endgame.place_tablet(st.tablet_slot - 1)
                    st.tablet_slot = st.tablet_slot + 1
                end
            end
            return "running", "placing tablet " .. st.tablet_slot
        end
    end
    if st.step == "activate" then
        if new_portal(ctx) then
            step("portal")
        else
            if timed_out(ctx) then return "fail", "the map did not open" end
            if ctx.act.every("device_activate", 1500, ctx.now) then
                local r, why = core.endgame.activate_node(st.node.id)
                if not r and why then st.note = tostring(why) end
            end
            return "running", "opening " .. tostring(st.node and st.node.name)
        end
    end
    if st.step == "portal" then
        local p = st.reuse_id and core.object_manager.get_entity(st.reuse_id) or new_portal(ctx)
        if not p then
            if timed_out(ctx) then return "fail", "no portal appeared" end
            return "running", "waiting for the portal"
        end
        ctx.act.close_panels(ctx.now)
        ctx.act.interact(ctx, p, "map_portal", { retry_ms = 1500 })
        return "running", "entering " .. tostring(st.node and st.node.name or "the map")
    end
    return "running", st.note
end

return M
