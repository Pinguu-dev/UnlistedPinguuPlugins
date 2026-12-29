local M = {
    id = "well",
    name = "Town Well",
    icon = "droplets",
    scope = "town",
    text = "Refills your flasks (and optionally life, mana and energy shield) at the well in town or hideout.",
    defaults = { enabled = true, flasks = true, life = false, mana = false, es = false },
}

local WELLS = {
    "Metadata/MiscellaneousObjects/Hideout/HideoutHealingWell",
    "Metadata/MiscellaneousObjects/HealingWell",
    "Metadata/MiscellaneousObjects/HealingWellEndgameTown",
    "Metadata/MiscellaneousObjects/HealingWellG2Town",
    "Metadata/MiscellaneousObjects/HealingWellG3_1",
    "Metadata/MiscellaneousObjects/HealingWellG3Town",
    "Metadata/MiscellaneousObjects/HealingWellG4Town",
    "Metadata/Terrain/Gallows/Act5/5_Town/Objects/A5HealingWell",
    "Metadata/Terrain/Gallows/Act6/6_Town/Objects/A6HealingWell",
}

local st = { sends = 0 }

function M.on_area()
    st = { sends = 0 }
end

local function short(pool)
    if type(pool) ~= "table" or not pool.max or not pool.current then return false end
    local cap = pool.max - (pool.reserved or 0)
    return pool.current < cap - 1 and pool.current / math.max(1, cap) < 0.99
end

local function needs(ctx, mc)
    if mc.flasks ~= false or ctx.bot.story_on() then
        for _, f in ipairs(core.flasks.get() or {}) do
            if f.max_charges and f.charges and f.charges < f.max_charges then return true end
        end
    end
    local v = ctx.me:get_vitals()
    if v then
        local okE, eternal = pcall(ctx.me.get_stat, ctx.me, "your_life_cannot_change_while_you_have_energy_shield")
        if mc.life and not (okE and eternal == 1) and short(v.life) then return true end
        if mc.mana and short(v.mana) then return true end
        if mc.es and short(v.energy_shield) then return true end
    end
    return false
end

local function find_well(ctx)
    local best, bd = nil, math.huge
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "HealingWell", max_distance = 400 }) or {}) do
        local path = tostring(e:get_path() or ""):lower()
        for _, w in ipairs(WELLS) do
            local wanted = w:lower()
            if path == wanted or path:sub(1, #wanted + 1) == wanted .. "@" then
                local p = e:get_position()
                local d = p and ctx.move.dist(ctx.pos, p) or math.huge
                if d < bd then best, bd = e, d end
            end
        end
    end
    return best
end

function M.need(ctx)
    return needs(ctx, ctx.mcfg(M.id)) and find_well(ctx) ~= nil
end

function M.run(ctx)
    local mc = ctx.mcfg(M.id)
    if not needs(ctx, mc) then return "done", "refilled" end
    local well = find_well(ctx)
    if not well then return "done", "no well here" end
    local res, why = ctx.act.interact(ctx, well, "town_well", { retry_ms = 1500 })
    if res == "fail" then return "fail", why end
    if res == "sent" then
        st.sends = st.sends + 1
        if st.sends > 5 then return "done", "the well did not refill" end
    end
    return "running", "using the well"
end

function M.settings(mc, W)
    W.toggle(mc, "flasks", "Refill flasks")
    W.toggle(mc, "life", "Refill life")
    W.toggle(mc, "mana", "Refill mana")
    W.toggle(mc, "es", "Refill energy shield")
end

return M
