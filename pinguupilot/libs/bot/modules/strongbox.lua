local Pickup = require("bot.pickup")
local Items = require("bot.items")
local Move = require("bot.move")
local Store = require("bot.store")
local W = require("bot.widgets")

local CRAFT = {
    identify = { base = "Scroll of Wisdom", label = "Identifying" },
    transmute = { base = "Orb of Transmutation", label = "Transmuting" },
    augment = { base = "Orb of Augmentation", label = "Augmenting" },
    alchemy = { base = "Orb of Alchemy", label = "Alchemising" },
    regal = { base = "Regal Orb", label = "Regaling" },
    exalt = { base = "Exalted Orb", label = "Exalting" },
}

local UNIQUE_AO = {
    { ao = "Metadata/Chests/StrongBoxes/VaalStrongbox.ao", key = "ixchel", label = "Ixchel's Torment" },
    { ao = "Metadata/Chests/StrongBoxes/EzomyteStrongBox.ao", key = "ogham", label = "Ogham's Legacy" },
    { ao = "Metadata/Chests/StrongBoxes/Unique/LargeEtchedBeetleBossChest.ao", key = "beetle", label = "Festival Beetle" },
    { ao = "Metadata/Chests/StrongBoxes/VentorStrongbox/VentorStrongbox.ao", key = "ventor", label = "Ventor's Contraption" },
}

local KINDS = {
    { key = "arcane", label = "Arcane Strongbox", words = { "arcane" } },
    { key = "armourer", label = "Armourer's Strongbox", words = { "armourer", "armorer" } },
    { key = "blacksmith", label = "Blacksmith's Strongbox", words = { "blacksmith" } },
    { key = "cartographer", label = "Cartographer's Strongbox", words = { "cartographer" } },
    { key = "jeweller", label = "Jeweller's Strongbox", words = { "jeweller", "jeweler" } },
    { key = "large", label = "Large Strongbox", words = { "large" } },
    { key = "ornate", label = "Ornate Strongbox", words = { "ornate" } },
    { key = "researcher", label = "Researcher's Strongbox", words = { "researcher", "research" } },
    { key = "corruption", label = "Solidified Corruption", words = { "corruption", "corrupt" } },
    { key = "plain", label = "Strongbox", words = {} },
}

local function box_defaults()
    local out = {}
    for _, k in ipairs(KINDS) do out[k.key] = { enabled = true, min = "Normal" } end
    return out
end

local GUARD_RANGE = 200
local IDLE_FINISH_MS = 5000
local MOD_WAIT_MS = 1000

local function chest(e)
    local ok, c = pcall(e.get_chest, e)
    return ok and c or nil
end

local function ao_of(e)
    local ok, p = pcall(e.get_animated_path, e)
    return ok and p and tostring(p) or ""
end

local function words(text)
    local out = {}
    for part in string.gmatch(text or "", "[^,]+") do
        local w = part:gsub("^%s+", ""):gsub("%s+$", ""):lower()
        if w ~= "" then out[#out + 1] = w end
    end
    return out
end

local function blacklisted(c, mc)
    local list = words(mc.mod_blacklist)
    if #list == 0 then return nil end
    for _, m in ipairs(c.mods or {}) do
        local text = type(m.text) == "table" and table.concat(m.text, " ") or tostring(m.text or "")
        local hay = (tostring(m.id or "") .. " " .. tostring(m.name or "") .. " " .. text):lower()
        for _, w in ipairs(list) do
            if hay:find(w, 1, true) then return m.id or m.name end
        end
    end
    return nil
end

local function rarity_of(c)
    if c.rarity == "unique" then return "unique" end
    if c.identified == false then return c.rarity end
    local n = #(c.mods or {})
    if n == 0 then return "normal" end
    if n <= 2 then return "magic" end
    return "rare"
end

local function next_craft(c, mc)
    local r = rarity_of(c)
    if (r == "magic" or r == "rare") and c.identified == false then
        return mc.identify and "identify" or nil
    end
    if c.corrupted or r == "unique" then return nil end
    local bad = blacklisted(c, mc) ~= nil
    local n = #(c.mods or {})
    if r == "normal" then
        if mc.alchemy then return "alchemy" end
        if mc.transmute and not bad then return "transmute" end
    elseif r == "magic" then
        if mc.alchemy then return "alchemy" end
        if mc.augment and n == 1 and not bad then return "augment" end
        if mc.regal and n == 2 and not bad then return "regal" end
    elseif r == "rare" then
        if mc.exalt and n < math.min(6, mc.exalt_up_to or 6) and not bad then return "exalt" end
    end
    return nil
end

local function kind_of(name, path)
    local n, p = name:lower(), path:lower()
    for _, k in ipairs(KINDS) do
        for _, w in ipairs(k.words) do
            if n:find(w, 1, true) then return k end
        end
    end
    for _, k in ipairs(KINDS) do
        for _, w in ipairs(k.words) do
            if p:find(w, 1, true) then return k end
        end
    end
    return KINDS[#KINDS]
end

local function box_rule(mc, kind)
    local b = type(mc.boxes) == "table" and mc.boxes[kind.key] or nil
    if type(b) ~= "table" then return true, "Normal" end
    return b.enabled ~= false, b.min or "Normal"
end

local function below_min(c, mc, kind)
    local _, min = box_rule(mc, kind)
    return W.rank(rarity_of(c)) < W.rank(min)
end

local function ventor_cost(c)
    for _, list in ipairs({ c.mods or {}, c.implicit_mods or {}, c.kind_mods or {} }) do
        for _, m in ipairs(list) do
            if tostring(m.id or ""):find("VentorsStrongboxGoldCost", 1, true) then
                local s = m.stats and m.stats[1]
                local v = (s and (s.value or s.min)) or (m.values and m.values[1])
                if tonumber(v) then return tonumber(v) end
            end
        end
    end
    return 200
end

local function guards(ctx, p)
    local best, bd = nil, math.huge
    for _, r in ipairs(require("snapshot").threats({ range = GUARD_RANGE + 60, limit = 30 }) or {}) do
        local immune = r.entity and r.entity:cannot_be_damaged() == true
        if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not immune and not ctx.bot.is_ignored(r.id) then
            local dx, dy = r.x - p.x, r.y - p.y
            if dx * dx + dy * dy <= GUARD_RANGE * GUARD_RANGE and r.distance < bd then best, bd = r, r.distance end
        end
    end
    return best
end

local function box_list(mc)
    local kit = require("kit")
    local unique = {}
    for i, u in ipairs(UNIQUE_AO) do unique[i] = { t = mc, key = u.key, label = u.label, icon = "gem" } end
    kit.section("Unique strongboxes")
    require("bot.parts").switches(unique)
    kit.reveal("strongbox_ventor", mc.ventor == true, function()
        W.number(mc, "max_ventor_gold", "Pay Ventor up to", { min = 0, max = 100000, unit = "gold" })
    end)
    kit.section("Normal strongboxes, from which rarity")
    mc.boxes = type(mc.boxes) == "table" and mc.boxes or box_defaults()
    for _, k in ipairs(KINDS) do
        local b = mc.boxes[k.key]
        if type(b) ~= "table" then
            b = { enabled = true, min = "Normal" }
            mc.boxes[k.key] = b
        end
        kit.field(k.label, function()
            local ch, v = kit.switch("box_on##" .. k.key, b.enabled ~= false)
            if ch then
                b.enabled = v
                Store.touch()
            end
            kit.same_line()
            local rch, ri = kit.dropdown("box_min##" .. k.key, W.RARITIES, W.rank(b.min), { width = 140 })
            if rch then
                b.min = W.RARITIES[ri]
                Store.touch()
            end
        end)
    end
end

return Pickup.module({
    id = "strongbox",
    name = "Strongboxes",
    icon = "box",
    text = "Opens strongboxes. Can identify and roll them with your currency first, skips boxes with dangerous mods and kills the monsters that guard an opened box.",
    priority = "strongbox", priority_label = "Strongbox", priority_default = 1.0,
    defaults = {
        enabled = true, ixchel = true, ogham = true, beetle = true, ventor = true, max_ventor_gold = 200,
        identify = true, require_identified = false, transmute = false, augment = false, alchemy = false,
        regal = false, exalt = false, exalt_up_to = 6, keep = 0, skip_text = "", boxes = box_defaults(),
        mod_blacklist = "ChestFreeze, ChestChaosProjectiles",
    },
    scan = function(ctx, mc)
        local out = {}
        local skip = {}
        for _, w in ipairs(words(mc.skip_text)) do skip[w] = true end
        for _, row in ipairs(core.league.map_content.get() or {}) do
            if row.kind == "strongbox" and not row.opened and row.entity and not ctx.bot.is_ignored(row.entity:get_id()) then
                local e = row.entity
                local c = chest(e)
                local path = tostring((c and c.path) or e:get_path() or "")
                local name = tostring(row.name or (c and c.name) or "Strongbox")
                local ok = not path:find("Expedition", 1, true) and not skip[name:lower()]
                if ok and c and c.rarity == "unique" then
                    local ao = ao_of(e)
                    local known = false
                    for _, u in ipairs(UNIQUE_AO) do
                        if ao == u.ao then
                            known = true
                            ok = mc[u.key] ~= false
                            if ok and u.key == "ventor" then
                                local cost = ventor_cost(c)
                                local gold = tonumber(core.town.get_gold()) or 0
                                ok = cost <= (mc.max_ventor_gold or 200) and gold >= cost
                            end
                        end
                    end
                    if not known then ok = false end
                elseif ok and c then
                    local kind = kind_of(name, path)
                    local enabled = box_rule(mc, kind)
                    ok = enabled and not (below_min(c, mc, kind) and next_craft(c, mc) == nil)
                end
                if ok then out[#out + 1] = Pickup.entity_row(e, "Strongbox: " .. name, c and c.rarity == "unique" and 130 or 105) end
            end
        end
        return out
    end,
    finished = function(e)
        local c = chest(e)
        return c ~= nil and c.opened == true
    end,
    run = function(e, task, ctx)
        local c = chest(e)
        if not c then return "fail", "not a strongbox" end
        local mc = ctx.mcfg("strongbox")
        local s = task.state
        local p = e:get_position()
        if not p then return "fail", "gone" end
        s.last_action = s.last_action or ctx.now
        if c.locked then
            local g = guards(ctx, p)
            if g then
                s.last_action = ctx.now
                local res = Move.to(ctx, { x = g.x, y = g.y }, task.key .. ":guard:" .. tostring(g.id), { near = math.max(4, ctx.pilot.reach() * 0.6), circle = true })
                return "running", "killing the guards" .. (res == "fail" and " (no path)" or "")
            end
            if ctx.now - s.last_action > IDLE_FINISH_MS then
                ctx.bot.ignore(e:get_id())
                return "done", "the box stays locked"
            end
            if Move.dist(ctx.pos, p) > 12 then Move.to(ctx, p, task.key, { near = 10 }) end
            return "running", "waiting for the box to unlock"
        end
        local nmods = #(c.mods or {})
        if s.rolled_at and ctx.now - s.rolled_at < MOD_WAIT_MS and nmods == s.rolled_mods and c.identified == s.rolled_id then
            return "running", "waiting for the new mods"
        end
        local craft = next_craft(c, mc)
        local cur = craft and CRAFT[craft]
        local item = cur and Items.find(cur.base)
        if item and Items.count(cur.base) > (craft == "identify" and 0 or (mc.keep or 0)) then
            if Move.dist(ctx.pos, p) > 40 then
                local res, why = Move.to(ctx, p, task.key, { near = 30 })
                if res == "fail" then return "fail", why end
                return "running", "walking to the box"
            end
            if ctx.act.every("craft:" .. task.key, 300, ctx.now) then
                ctx.act.keep(core.inventory.use_on_entity("main", item, e, { queued = true }))
                s.rolled_at, s.rolled_mods, s.rolled_id = ctx.now, nmods, c.identified
                s.last_action = ctx.now
            end
            return "running", cur.label
        end
        if mc.require_identified and c.identified == false and c.rarity ~= "normal" and c.rarity ~= "unique" then
            ctx.bot.ignore(e:get_id())
            return "done", "skipped: not identified"
        end
        if c.rarity ~= "unique" then
            local kind = kind_of(tostring(c.name or ""), tostring(c.path or e:get_path() or ""))
            if below_min(c, mc, kind) then
                ctx.bot.ignore(e:get_id())
                return "done", "skipped: below minimum rarity"
            end
        end
        local bad = blacklisted(c, mc)
        if bad then
            ctx.bot.ignore(e:get_id())
            ctx.event("skipped a strongbox with " .. tostring(bad))
            return "done", "skipped: " .. tostring(bad)
        end
        s.sends = s.sends or 0
        local res, why = ctx.act.interact(ctx, e, task.key)
        if res == "sent" then
            s.sends = s.sends + 1
            s.last_action = ctx.now
            if s.sends > 8 then return "fail", "did not open" end
        end
        if res == "fail" then return "fail", why end
        return "running", "opening"
    end,
    settings = function(mc, W)
        local kit, Parts = require("kit"), require("bot.parts")
        kit.section("Use currency on them first")
        Parts.switches({
            { t = mc, key = "identify", label = "Scroll of Wisdom", icon = "eye", detail = "Identifies magic and rare boxes" },
            { t = mc, key = "alchemy", label = "Orb of Alchemy", icon = "sparkles", detail = "On normal and magic boxes, instead of the two below" },
            { t = mc, key = "transmute", label = "Transmutation", icon = "sparkles", detail = "On normal boxes" },
            { t = mc, key = "augment", label = "Augmentation", icon = "sparkles", detail = "On magic boxes with one mod" },
            { t = mc, key = "regal", label = "Regal Orb", icon = "sparkles", detail = "On magic boxes" },
            { t = mc, key = "exalt", label = "Exalted Orb", icon = "sparkles", detail = "On rare boxes" },
        })
        kit.reveal("strongbox_exalt", mc.exalt == true, function()
            W.number(mc, "exalt_up_to", "Exalt up to", { min = 4, max = 6, unit = "mods" })
        end)
        kit.reveal("strongbox_keep", mc.transmute or mc.augment or mc.alchemy or mc.regal or mc.exalt or false, function()
            W.number(mc, "keep", "Never use the last", { min = 0, max = 200, unit = "orbs", detail = "Of every kind of orb" })
        end)
        Parts.more("strongbox_kinds", "Which strongboxes?", function() box_list(mc) end)
        Parts.more("strongbox_mods", "Dangerous boxes", function()
            W.toggle(mc, "require_identified", "Only open identified boxes")
            W.text(mc, "mod_blacklist", "Never with these mods", "Mod names, separated by commas")
            W.text(mc, "skip_text", "Never open these", "Box names, separated by commas")
        end)
    end,
})
