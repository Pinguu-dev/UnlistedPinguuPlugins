local Pickup = require("bot.pickup")
local Items = require("bot.items")
local Move = require("bot.move")

local CRAFT = {
    { key = "identify", base = "Scroll of Wisdom", label = "Identify" },
    { key = "transmute", base = "Orb of Transmutation", label = "Transmute normal boxes" },
    { key = "augment", base = "Orb of Augmentation", label = "Augment magic boxes" },
    { key = "regal", base = "Regal Orb", label = "Regal magic boxes" },
    { key = "exalt", base = "Exalted Orb", label = "Exalt rare boxes" },
}

local function chest(e)
    local ok, c = pcall(e.get_chest, e)
    return ok and c or nil
end

local function next_craft(c, mc)
    local mods = #(c.mods or {})
    if mc.identify and c.identified == false then return CRAFT[1] end
    if c.rarity == "normal" and mc.transmute then return CRAFT[2] end
    if c.rarity == "magic" and mc.augment and mods < 2 then return CRAFT[3] end
    if c.rarity == "magic" and mc.regal then return CRAFT[4] end
    if c.rarity == "rare" and mc.exalt and mods < (mc.exalt_up_to or 6) then return CRAFT[5] end
    return nil
end

return Pickup.module({
    id = "strongbox",
    name = "Strongboxes",
    icon = "box",
    text = "Opens strongboxes. Can identify and craft them with your currency first (keeps a reserve of each orb).",
    priority = "strongbox", priority_label = "Strongbox", priority_default = 1.0,
    defaults = {
        enabled = true, unique = true, max_ventor_gold = 200, identify = true, transmute = false, augment = false,
        regal = false, exalt = false, exalt_up_to = 6, keep = 5, skip_text = "",
    },
    scan = function(ctx, mc)
        local out = {}
        local skip = {}
        for part in string.gmatch(mc.skip_text or "", "[^,]+") do skip[(part:gsub("^%s+", ""):gsub("%s+$", "")):lower()] = true end
        for _, row in ipairs(core.league.map_content.get() or {}) do
            if row.kind == "strongbox" and not row.opened and row.entity then
                local c = chest(row.entity)
                local name = tostring(row.name or (c and c.name) or "Strongbox")
                local unique = c and c.rarity == "unique"
                if not skip[name:lower()] and (not unique or mc.unique) then
                    out[#out + 1] = Pickup.entity_row(row.entity, "Strongbox: " .. name, unique and 130 or 105)
                end
            end
        end
        return out
    end,
    finished = function(e)
        local c = chest(e)
        return c ~= nil and c.opened == true
    end,
    run = function(e, task, ctx, st)
        local c = chest(e)
        if not c then return "fail", "not a strongbox" end
        local mc = ctx.mcfg("strongbox")
        local p = e:get_position()
        if p and Move.dist(ctx.pos, p) > 20 then
            local res, why = Move.to(ctx, p, task.key, { near = 16 })
            if res == "fail" then return "fail", why end
            return "running", "walking to the box"
        end
        local craft = next_craft(c, mc)
        local stamp = tostring(c.rarity) .. "/" .. #(c.mods or {}) .. "/" .. tostring(c.identified)
        task.state.tried = task.state.tried or {}
        if craft and not task.state.tried[craft.key .. stamp] then
            local item = Items.find(craft.base)
            if item and Items.count(craft.base) > (craft.key == "identify" and 0 or mc.keep) then
                if ctx.act.every("craft:" .. task.key, 600, ctx.now) then
                    task.state.tried[craft.key .. stamp] = true
                    core.inventory.use_on_entity("main", item, e, { queued = true })
                end
                return "running", craft.label
            end
        end
        task.state.sends = task.state.sends or 0
        local res = ctx.act.interact(ctx, e, task.key)
        if res == "sent" then
            task.state.sends += 1
            if task.state.sends > 5 then return "fail", "did not open" end
        end
        return "running", "opening"
    end,
    settings = function(mc, W)
        W.toggle(mc, "unique", "Unique strongboxes", "Ixchel's Torment, Ogham's Legacy, The Rain Festival Beetle, Ventor's Contraption")
        W.text(mc, "skip_text", "Skip these boxes", "Comma separated names, e.g. Arcane Strongbox, Large Strongbox")
        for _, cr in ipairs(CRAFT) do W.toggle(mc, cr.key, cr.label, "Uses " .. cr.base) end
        W.number(mc, "exalt_up_to", "Exalt up to", { min = 1, max = 6, unit = "mods" })
        W.number(mc, "keep", "Keep at least", { min = 0, max = 200, unit = "orbs", detail = "Crafting stops when you are down to this many" })
    end,
})
