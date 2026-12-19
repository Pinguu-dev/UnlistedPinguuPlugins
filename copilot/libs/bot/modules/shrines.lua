local Pickup = require("bot.pickup")

return Pickup.module({
    id = "shrines",
    name = "Shrines",
    icon = "sparkles",
    text = "Takes shrines. Shrine types you switch off on the list are left alone.",
    priority = "shrines", priority_label = "Shrine", priority_default = 1.0,
    defaults = { enabled = true, skip_text = "GoldShrine" },
    scan = function(ctx, mc)
        local out = {}
        local skip = {}
        for part in string.gmatch(mc.skip_text or "", "[^,]+") do
            skip[(part:gsub("^%s+", ""):gsub("%s+$", "")):lower()] = true
        end
        local s = core.league.shrine.get_state()
        for _, sh in ipairs((s and s.shrines) or {}) do
            local e = sh.entity
            local name = tostring(sh.name or sh.id or "Shrine")
            if e and sh.available ~= false and not skip[tostring(sh.id):lower()] and not skip[tostring(sh.name):lower()] then
                out[#out + 1] = Pickup.entity_row(e, "Shrine: " .. name, 100)
            end
        end
        return out
    end,
    finished = function(e)
        local s = core.league.shrine.get_state()
        for _, sh in ipairs((s and s.shrines) or {}) do
            if sh.entity and sh.entity:get_id() == e:get_id() then return sh.available == false end
        end
        return false
    end,
    finish_after_send = true,
    max_sends = 3,
    settings = function(mc, W)
        W.text(mc, "skip_text", "Skip shrines (comma separated)", "Shrine ids or names, e.g. GoldShrine, Smoke")
    end,
})
