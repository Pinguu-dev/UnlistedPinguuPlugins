local Pickup = require("bot.pickup")

local WAYPOINT_PATH = "Metadata/MiscellaneousObjects/Waypoint"

local function area_id(ctx)
    local ok, id = pcall(function() return ctx.area and ctx.area:get_id() end)
    return ok and id or nil
end

local function act_area(ctx, mc)
    local ok, t = pcall(ctx.area.get_area_type, ctx.area)
    if not ok then return false end
    return t == 2 or (t == 1 and (mc.towns == true or ctx.bot.story_on()))
end

local function unlocked(id)
    if not id then return nil end
    local ok, v = pcall(core.world.is_area_unlocked, id)
    if not ok then return nil end
    return v
end

return Pickup.module({
    remember = false,
    id = "waypoints",
    name = "Waypoints",
    icon = "map-pin",
    default_on = false,
    text = "Touches the waypoint of a campaign area that is not unlocked yet.",
    priority = "waypoints", priority_label = "Waypoint Unlocking", priority_default = 1.0,
    defaults = { enabled = false, towns = false },
    scan = function(ctx, mc)
        local out = {}
        if not ctx.area or not act_area(ctx, mc) then return out end
        if unlocked(area_id(ctx)) ~= false then return out end
        for _, e in ipairs(core.object_manager.get_entities({ path_prefix = WAYPOINT_PATH }) or {}) do
            local row = Pickup.entity_row(e, "Waypoint", 100)
            if row then out[#out + 1] = row end
        end
        return out
    end,
    finished = function(e, task, ctx)
        if unlocked(area_id(ctx)) ~= true then return false end
        pcall(core.game_ui.set_world_panel_visible, false)
        return true
    end,
    done_text = "unlocked",
    max_sends = 4,
    settings = function(mc, W)
        W.toggle(mc, "towns", "Also in towns", "Unlock town waypoints the character does not have yet")
    end,
})
