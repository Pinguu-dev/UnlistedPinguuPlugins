local Pickup = require("bot.pickup")

local RANK = { normal = 1, magic = 2, rare = 3, unique = 4 }
local RARITIES = { "normal", "magic", "rare", "unique" }

local function opened(e)
    if e:is_opened() == true then return true end
    local c = e:get_chest()
    return c ~= nil and c.opened == true
end

return Pickup.module({
    id = "chests",
    name = "Chests",
    icon = "package",
    text = "Opens chests of at least the chosen rarity, also league chests (Abyss troves, Breach and Vaal chests, supply chests).",
    priority = "chests", priority_label = "Chest", priority_default = 1.0,
    defaults = { enabled = true, min_rarity = "rare", league_any = true, radius = 70 },
    scan = function(ctx, mc)
        local out = {}
        local min = RANK[mc.min_rarity] or 3
        for _, e in ipairs(core.object_manager.get_entities({ kind = "chest", max_distance = mc.radius }) or {}) do
            local c = e:get_chest()
            if c and not c.strongbox and not c.opened and not c.open_on_damage and e:is_targetable() ~= false then
                local path = tostring(c.path or e:get_path() or "")
                local league = path:find("Abyss", 1, true) or path:find("Breach", 1, true) or path:find("Vaal", 1, true)
                    or path:find("Supply", 1, true) or path:find("Conqueror", 1, true) or path:find("Expedition", 1, true)
                if (RANK[c.rarity or "normal"] or 1) >= min or (league and mc.league_any) then
                    local row = Pickup.entity_row(e, "Open " .. tostring(c.name or "chest"), league and 110 or 90)
                    if row then
                        local d = math.sqrt((row.x - ctx.pos.x) ^ 2 + (row.y - ctx.pos.y) ^ 2)
                        if d <= 30 then
                            row.interrupt = true
                            row.force = true
                            row.base = 600
                        end
                        out[#out + 1] = row
                    end
                end
            end
        end
        return out
    end,
    finished = function(e) return opened(e) end,
    finish_after_send = true,
    max_sends = 4,
    settings = function(mc, W)
        W.choice(mc, "min_rarity", "Min chest rarity", RARITIES)
        W.toggle(mc, "league_any", "League chests of any rarity", "Abyss troves, Breach, Vaal, supply and Expedition chests")
        W.number(mc, "radius", "Search radius", { min = 20, max = 200, unit = "cells" })
    end,
})
