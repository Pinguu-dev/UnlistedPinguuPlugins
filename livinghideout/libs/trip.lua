local Walk = require("walk")
local Stations = require("stations")

local GIVE_UP_MS, CLICK_MS, PICK_MS = 45000, 2500, 800
local NOTE_MS = 4000
local WINDOW = { stash = "stash", device = "map_device" }

local Trip = { going = nil, note = nil }
local hold = false

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function let_go()
    if not hold then return end
    hold = false
    for _, s in ipairs(call(core.skill_book.get_skills) or {}) do
        if tostring(s.id):find("Interact", 1, true) then call(core.combat.release_skill, s.skill_key or s.id, { queued = true }) end
    end
end

local function finish(text)
    Trip.going = nil
    Walk.stop()
    let_go()
    if text then
        Trip.note = { text = text, at = core.get_update_time() }
        core.log("Living Hideout: " .. text)
    end
end

function Trip.stop()
    if Trip.going then finish() end
end

function Trip.start(key)
    if Trip.going then
        local same = Trip.going.key == key
        finish()
        if same then return end
    end
    Trip.note = nil
    Trip.going = { key = key, at = core.get_update_time(), clicks = 0 }
end

function Trip.message(now)
    return Trip.note and now - Trip.note.at < NOTE_MS and Trip.note.text or nil
end

local function is_open(key)
    if key == "shop" then return call(core.merchant.is_shop_open) == true end
    return call(core.game_ui.is_open, WINDOW[key]) == true
end

local function click(go, entity)
    if go.key == "stash" then
        local ok = call(core.stash.open)
        hold = hold or ok == true
        return ok == true
    end
    call(core.game_ui.close_panels)
    local ctx = call(core.combat.get_context, { unattended = true })
    if not ctx then return false end
    local r = nil
    if go.key == "shop" then
        local opts = { queued = true }
        for _, t in ipairs(call(core.npc.get_talks, entity) or {}) do
            if t.category == "ManageAsyncTrade" and t.enabled ~= false then
                for _, mask in ipairs(t.clicks or {}) do
                    if mask ~= 0 then opts.ctrl, opts.alt = bit32.band(mask, 1) ~= 0, bit32.band(mask, 2) ~= 0 end
                end
            end
        end
        r = call(core.npc.interact, entity, ctx, opts)
    else
        r = call(core.combat.interact, entity, ctx, { queued = true })
    end
    if r and r.instance_id then call(core.combat.release_skill, r.instance_id, { queued = true }) end
    return r ~= nil
end

function Trip.tick(now)
    local go = Trip.going
    if not go then return end
    if is_open(go.key) then return finish() end
    local station = Stations.of[go.key]
    if now - go.at > GIVE_UP_MS then return finish(station.label .. " did not open.") end
    if go.key == "shop" and call(core.game_ui.is_open, "npc_dialog") == true then
        if not go.picked or now - go.picked > PICK_MS then
            go.picked = now
            call(core.merchant.request_shop)
        end
        return
    end
    local entity = Stations.entity(go.key)
    if not entity then return finish(station.label .. " is not here.") end
    local way = Walk.to(entity, now)
    if way == "blocked" then return finish("Something blocks the way to " .. station.label .. ".") end
    if way ~= "there" then return end
    if go.clicked and now - go.clicked < CLICK_MS then return end
    if go.key == "device" and go.clicks >= 1 then return finish() end
    if click(go, entity) then go.clicks += 1 end
    go.clicked = now
end

return Trip
