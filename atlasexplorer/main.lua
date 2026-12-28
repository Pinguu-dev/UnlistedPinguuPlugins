local World = require("world")
local Route = require("route")
local Words = require("words")
local Finds = require("finds")
local Surface = require("surface")
local Pen = require("pen")
local Stars = require("stars")
local Panels = require("panels")
local Overlay = require("overlay")

local kit = core.ui.kit
local alpha = Pen.alpha
local DEFAULT_KEY = 0x23
local LOOK_MS, SCAN_MS, REST_MS, LOAD_MS, OPEN_MS, FAIL_MS = 400, 2500, 12000, 1200, 6000, 5000
local MOVED = 6
local GOLD, INK = { 255, 205, 110, 255 }, { 8, 12, 21, 255 }
local STOPS = 5

local cfg = core.storage.get("config") or {}
if cfg.marks == nil then cfg.marks = true end
if cfg.group == nil then cfg.group = "citadel" end
cfg.sort, cfg.track = cfg.sort or "near", cfg.track or {}
Finds.fav = core.storage.get("fav") or {}
if cfg.up then Stars.up = cfg.up end

World.load()

local auto = core.ui.checkbox({ id = "auto_load", label = "Discover more maps while the Atlas is open", panel = "Atlas Explorer", default = true, tooltip = "Asks the game for the maps around the place you are looking at" })
local tried = core.ui.slider_int({ id = "attempted_cost", label = "How many maps a failed attempt counts as", panel = "Atlas Explorer", default = 2, min = 1, max = 10 })
local key = core.ui.keybind({ id = "open_key", label = "Open the star chart", panel = "Hotkeys", default = DEFAULT_KEY })

local bound = { vk = 0 }
local s = { query = "", group = cfg.group, sort = cfg.sort, selected = nil }
local playing, shown, atlas, placed = false, false, false, false
local looked_at, scanned_at, loaded_at, ticket = -math.huge, -math.huge, -math.huge, nil
local seen, asked, me, trip, note = nil, nil, nil, nil, nil
local routed, dist, prev, found, preview, preview_for, track = -1, {}, {}, nil, nil, nil, nil

local function save()
    cfg.group, cfg.sort = s.group, s.sort
    core.storage.set("config", cfg)
end

local function say(text)
    note = { text = text, till = core.get_update_time() + FAIL_MS }
end

local function close()
    shown = false
    Surface.reset()
end

local function find_me()
    local n = core.endgame.get_current_node()
    me = type(n) == "table" and { x = n.x, y = n.y } or nil
end

local function open()
    shown = true
    find_me()
end

local function pressed()
    if not playing or core.game_ui.is_open("chat") == true then return end
    if shown then close() else open() end
end

local function bind()
    local vk = tonumber(key:get()) or 0
    if vk == bound.vk then return end
    if bound.handle then core.input.remove_key_callback(bound.handle) end
    bound = { vk = vk, handle = vk ~= 0 and core.input.on_key_press(vk, pressed) or nil }
end

local function refresh()
    local cost = tried:get()
    if routed == World.version and Route.tried_cost == cost then return end
    Route.tried_cost, routed = cost, World.version
    dist, prev = Route.spread()
    Finds.recount()
    local targets, kept = {}, {}
    for _, tag in ipairs(cfg.track) do
        local i = World.by_tag(tag)
        if i and World.status[i] ~= World.DONE then
            targets[#targets + 1] = i
            kept[#kept + 1] = tag
        end
    end
    if #kept ~= #cfg.track then
        cfg.track = kept
        save()
    end
    track = #targets > 0 and Route.plan(targets, #targets, dist, prev) or nil
    found, preview_for = nil, nil
end

local function look()
    refresh()
    local id = s.query .. "\n" .. s.group .. "\n" .. s.sort
    if found ~= id then
        found = id
        Finds.search(s.query, s.group, s.sort, dist)
    end
    if preview_for ~= s.selected then
        preview_for = s.selected
        preview = s.selected and Route.plan({ s.selected }, 1, dist, prev) or nil
    end
end

local function follow(ids)
    cfg.track = {}
    for k, i in ipairs(ids) do cfg.track[k] = World.tag(i) end
    track = #ids > 0 and Route.plan(ids, #ids, dist, prev) or nil
    save()
end

local function tracked(i)
    return track ~= nil and track.stop[i] ~= nil
end

local function travel(i, now)
    trip = { i = i, till = now + OPEN_MS }
    if core.endgame.is_open() ~= true then
        local ok, why = core.game_ui.open("atlas", { direct = true })
        if not ok then
            trip = nil
            return say("Open your Atlas first, then try again. (" .. tostring(why) .. ")")
        end
    end
    close()
end

local function journey(now)
    if not trip then return end
    if now > trip.till then
        trip = nil
        return
    end
    if not atlas then return end
    local i = trip.i
    if core.endgame.center_camera({ x = World.x[i], y = World.y[i] }) then
        Overlay.mark(i, now)
        trip = nil
    end
end

local function discover(now)
    if World.work() then found = nil end
    if ticket then
        local r, why = core.endgame.poll_tiles(ticket)
        if r or why ~= "pending" then
            ticket = nil
            if r then scanned_at = math.min(scanned_at, now - REST_MS + SCAN_MS) end
        end
    end
    local cam = core.endgame.get_camera()
    if type(cam) ~= "table" then return end
    local moved = not seen or math.abs(cam.x - seen.x) + math.abs(cam.y - seen.y) > MOVED
    if now - scanned_at >= (moved and SCAN_MS or REST_MS) then
        scanned_at, seen = now, { x = cam.x, y = cam.y }
        World.scan()
        return
    end
    local far = not asked or math.abs(cam.x - asked.x) + math.abs(cam.y - asked.y) > MOVED
    if auto:get() and far and not ticket and now - loaded_at >= LOAD_MS then
        loaded_at, asked = now, { x = cam.x, y = cam.y }
        local r = core.endgame.load_tiles({ queued = true })
        ticket = type(r) == "table" and r.ticket or nil
    end
end

function on_tick(stage)
    bind()
    playing = stage == core.stage.IN_GAME
    if not playing then
        if shown then close() end
        return
    end
    local now = core.get_update_time()
    if now - looked_at >= LOOK_MS or trip then
        looked_at = now
        local was = atlas
        atlas = core.endgame.is_open() == true
        if was and not atlas then
            seen, asked = nil, nil
            World.save(true)
        end
    end
    if atlas then discover(now) end
    if shown or atlas then look() end
    journey(now)
    World.save(false)
end

local function pick(i, center)
    s.selected = i
    if i and center then Stars.fly(World.x[i], World.y[i], math.max(Stars.z, 17)) end
    look()
end

local function welcome(pen, th, W, H)
    pen:text(W / 2, H / 2 - 40, "Your star chart is still empty", 26, th.text, "center", "bold")
    pen:text(W / 2, H / 2 + 2, "Open your Atlas once and move around. Every map you see is saved here.", 15, th.text2, "center")
end

local function chart(p, w, h, k, now)
    local th = core.ui.theme()
    Pen.theme = th
    local W, H = w / k, h / k
    Surface.begin(0, 0, w, h, now)
    local free = Panels.free(Surface.mx, Surface.my)
    if not placed and World.n > 0 then
        placed = true
        if me then Stars.place(me.x, me.y, 11) else
            Stars.all(w, h)
        end
    end
    Stars.input(free)
    local sx, sy = Stars.draw(p, k, now, { group = s.group, selected = s.selected, preview = preview, track = track, gold = GOLD, me = me, free = free })
    local pen = Pen.new(p, k, 0, 0)
    Panels.begin()
    if Panels.head(pen, th, W) then return close() end
    if World.n == 0 then return welcome(pen, th, W, H) end
    local query = Panels.search(pen, th, W, s.query)
    local group = Panels.groups(pen, th, W, s.group)
    if query ~= s.query or group then
        if s.query == "" and query ~= "" then s.group = "" end
        s.query, s.group = query, group or s.group
        if s.sort == "value" and s.group ~= "reward" then s.sort = "near" end
        Panels.reset()
        save()
    end
    look()
    local r = Panels.results(pen, th, W, H, s, dist)
    if r.sort then
        s.sort = r.sort
        Panels.reset()
        save()
    end
    if r.pick then pick(r.pick, true) end
    if r.tour then
        local ids = {}
        local plan = Route.plan(Finds.list, math.min(STOPS, r.tour), dist, prev)
        for _, leg in ipairs(plan and plan.legs or {}) do ids[#ids + 1] = leg.target end
        follow(ids)
        s.selected = nil
        look()
        if track then
            local on = {}
            for i in pairs(track.on) do on[#on + 1] = i end
            Stars.fit(on, w, h)
        end
    end
    if s.selected then
        local d = Panels.details(pen, th, H, s, preview, tracked(s.selected))
        if d.fav then
            local tag = World.tag(s.selected)
            Finds.fav[tag] = not Finds.fav[tag] or nil
            core.storage.set("fav", Finds.fav)
            Finds.touch()
            Finds.recount()
            found = nil
        elseif d.track then
            follow(tracked(s.selected) and {} or { s.selected })
        elseif d.fly then
            travel(s.selected, now)
        elseif d.close then
            pick(nil)
        end
    elseif track then
        local d = Panels.tour(pen, th, H, track, GOLD)
        if d.stop then follow({}) elseif d.pick then pick(d.pick, true) elseif d.fit then
            local on = {}
            for i in pairs(track.on) do on[#on + 1] = i end
            Stars.fit(on, w, h)
        end
    end
    local tool = Panels.tools(pen, th, W, H, me)
    if tool == "in" then Stars.zoom(1.5) elseif tool == "out" then Stars.zoom(1 / 1.5) elseif tool == "all" then Stars.all(w, h) elseif tool == "me" then
        Stars.fly(me.x, me.y, 18)
    end
    if note and now < note.till then
        local tw = pen:width(note.text, 14, "medium") + 40
        pen:rect((W - tw) / 2, H - 122, tw, 38, { color = { 30, 22, 14, 250 }, rounding = 19, border = alpha(th.warning, 200), border_width = 1.2 })
        pen:text(W / 2, H - 112, note.text, 14, th.warning, "center", "medium")
    end
    local hover = free and Stars.hover
    if hover and sx then
        Panels.tip(pen, th, W, H, hover, sx, sy, dist)
        local _, click = Surface.hit(0, 0, w, h)
        if click then pick(hover ~= s.selected and hover or nil) end
    end
end

local function pill(p, k, h)
    local th = core.ui.theme()
    Pen.theme = th
    local w = 182
    local x, y = 18 * k, h * 0.5 - 22 * k
    local click, over = Surface.pane("pill", x, y, w * k, 44 * k)
    local pen = Pen.new(p, k, x, y)
    pen:glow(0, 0, w, 44, alpha(th.accent, over and 120 or 60), 12, 22)
    pen:rect(0, 0, w, 44, { gradient = { { 22, 32, 56, 250 }, { 11, 16, 30, 250 } }, vertical = true, rounding = 22, border = alpha(th.accent, over and 255 or 170), border_width = 1.4 })
    pen:icon(17, 12, "compass", 20, th.accent)
    pen:text(47, 12, "Open star chart", 14.5, th.text, nil, "semibold")
    if click then open() end
end

local function draw_pinguu_overlay()
    if not playing then return end
    if not shown and not atlas then return end
    local p = core.render.painter()
    local w, h = p:size()
    if w < 1 or h < 1 then return end
    local k = math.clamp(math.min(h / 1080, w / 1660), 0.6, 2.5)
    local now = core.get_update_time()
    if shown then return chart(p, w, h, k, now) end
    if core.endgame.is_open() ~= true then return end
    local up = Overlay.draw(p, k, now, { group = s.group, marks = cfg.marks, track = track, gold = GOLD, oriented = cfg.up ~= nil })
    if up and up ~= cfg.up then
        cfg.up, Stars.up = up, up
        save()
    end
    pill(p, k, h)
end

function on_workspace()
    kit.heading("Atlas Explorer", { icon = "compass" })
    Finds.recount()
    kit.grid(4, function(i)
        if i == 1 then kit.stat("Known maps", Words.number(World.n))
        elseif i == 2 then kit.stat("Finished", Words.number(World.finished))
        elseif i == 3 then kit.stat("Maps with Atlas points left", Words.number(Finds.count.points or 0))
        else kit.stat("Citadels left", Words.number(Finds.count.citadel or 0)) end
    end)
    kit.card("Star chart", function()
        kit.text("Press the hotkey anywhere in the game, or use the button on the left edge of your Atlas.")
        if kit.button("Open the star chart", { kind = "primary", icon = "compass" }) and playing then open() end
        local changed, on = kit.toggle("Mark your current search on the real Atlas", cfg.marks)
        if changed then
            cfg.marks = on
            save()
        end
    end)
end

function on_unload()
    World.save(true)
end

-- SDK 36: use the foreground layer for this plugin only. Restore the default
-- even if drawing returns early or raises an error, so other plugins are unaffected.
function on_render()
    local set_depth = core.render.set_depth
    if type(set_depth) ~= "function" then
        draw_pinguu_overlay()
        return
    end
    set_depth("top")
    local ok, err = pcall(draw_pinguu_overlay)
    set_depth()
    if not ok then error(err, 0) end
end
