local Move = require("bot.move")

local FORGET_COLLECTED_RANGE = 5
local COST_MS = 500

local KINDS = {
    { key = "grim", label = "Grim Remnant", pri = "remnant_grim", pool = "energy_shield",
        ao = { "Metadata/Effects/Spells/reservation_grimfeast/Audio/grimFeastGlobeCollectAudio.ao" } },
    { key = "mana", label = "Mana Remnant", pri = "remnant_mana", pool = "mana",
        ao = { "Metadata/Effects/Spells/lightning_energyremnants/remnant.ao" } },
    { key = "life", label = "Life Remnant", pri = "remnant_life", pool = "life",
        ao = { "Metadata/Effects/Spells/blood_liferemnants/life_remnant.ao" } },
    { key = "infusion", label = "Lightning Infusion Remnant", pri = "remnant_infusion", buff = "infusion_lightning",
        ao = { "Metadata/Effects/Spells/skill_infusion/infusion_lightning_01.ao" } },
    { key = "infusion", label = "Cold Infusion Remnant", pri = "remnant_infusion", buff = "infusion_cold",
        ao = { "Metadata/Effects/Spells/skill_infusion/infusion_cold_01.ao" } },
    { key = "infusion", label = "Fire Infusion Remnant", pri = "remnant_infusion", buff = "infusion_fire",
        ao = { "Metadata/Effects/Spells/skill_infusion/infusion_fire_01.ao" } },
}

local TOGGLES = {
    { key = "life", label = "Life", icon = "heart-pulse" },
    { key = "mana", label = "Mana", icon = "droplet" },
    { key = "infusion", label = "Infusions", icon = "zap" },
    { key = "grim", label = "Grim Remnants", icon = "skull" },
    { key = "chayula", label = "Flames of Chayula", icon = "flame" },
}

local M = {
    id = "remnants",
    name = "Remnant Collecting",
    icon = "droplet",
    scope = "map",
    default_on = false,
    text = "Collects Grim, Mana, Life and Infusion Remnants (and Flames of Chayula).",
    defaults = { enabled = false, range = 50, grim = true, mana = true, life = true, infusion = true, chayula = true },
    priorities = {
        { key = "remnant_grim", label = "Grim Remnant Collecting", default = 1.0 },
        { key = "remnant_mana", label = "Mana Remnant Collecting", default = 1.0 },
        { key = "remnant_life", label = "Life Remnant Collecting", default = 1.0 },
        { key = "remnant_infusion", label = "Infusion Remnant Collecting", default = 1.0 },
        { key = "remnant_chayula", label = "Flame of Chayula Collecting", default = 1.0 },
    },
}

local forgotten = {}
local costs = {}

function M.on_area()
    forgotten = {}
    costs = {}
end

local function pool_wanted(vitals, pool)
    local v = vitals and vitals[pool]
    if type(v) ~= "table" then return false end
    return (tonumber(v.current) or 0) < 2 * (tonumber(v.max) or 0)
end

local function infusion_full(buffs, name)
    for _, b in ipairs(buffs or {}) do
        if b.name == name and (tonumber(b.charges) or 0) >= 3 then return true end
    end
    return false
end

local function reachable(ctx, id, p, range)
    local c = costs[id]
    if c and ctx.now - c.at < COST_MS then return c.ok end
    local ok, cost = pcall(core.nav.get_path_cost, p, { max_cost = range })
    local good = ok and type(cost) == "number" and cost <= range
    costs[id] = { at = ctx.now, ok = good }
    return good
end

local function consider(ctx, out, e, label, pri, range)
    local okI, id = pcall(e.get_id, e)
    local okP, p = pcall(e.get_position, e)
    if not okI or not okP or not id or not p or forgotten[id] then return end
    local d = Move.dist(ctx.pos, p)
    if d <= FORGET_COLLECTED_RANGE then
        forgotten[id] = true
        return
    end
    if d > range or not reachable(ctx, id, p, range) then return end
    out[#out + 1] = { key = "remnant:" .. id, kind = "remnant", label = "Collecting " .. label, entity_id = id, cell = p,
        score = ctx.score(100, ctx.priority(pri), d) }
end

function M.propose(ctx, out)
    local mc = ctx.mcfg(M.id)
    local range = tonumber(mc.range) or 50
    local vitals, buffs
    for _, k in ipairs(KINDS) do
        if mc[k.key] then
            local wanted = true
            if k.pool then
                if vitals == nil then
                    local ok, v = pcall(ctx.me.get_vitals, ctx.me)
                    vitals = ok and v or false
                end
                wanted = pool_wanted(vitals, k.pool)
            elseif k.buff then
                if buffs == nil then
                    local ok, b = pcall(ctx.me.get_buffs, ctx.me)
                    buffs = ok and b or false
                end
                wanted = not infusion_full(buffs, k.buff)
            end
            if wanted then
                for _, ao in ipairs(k.ao) do
                    for _, e in ipairs(core.object_manager.get_entities({ ao_path = ao, max_distance = range }) or {}) do
                        consider(ctx, out, e, k.label, k.pri, range)
                    end
                end
            end
        end
    end
    if mc.chayula then
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Chayula", max_distance = range }) or {}) do
            local okK, kind = pcall(e.get_kind, e)
            if okK and kind ~= "monster" then consider(ctx, out, e, "Flame of Chayula", "remnant_chayula", range) end
        end
    end
end

function M.run(task, ctx)
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "done", "collected" end
    if forgotten[task.entity_id] or Move.dist(ctx.pos, task.cell) <= FORGET_COLLECTED_RANGE then
        forgotten[task.entity_id] = true
        return "done", "collected"
    end
    local res, why = Move.to(ctx, task.cell, task.key, { near = FORGET_COLLECTED_RANGE - 1 })
    if res == "fail" then return "fail", why end
    if res == "arrived" then
        forgotten[task.entity_id] = true
        return "done", "collected"
    end
    return "running", tostring(task.label)
end

function M.settings(mc, W)
    require("kit").section("What to collect")
    local list = {}
    for i, k in ipairs(TOGGLES) do list[i] = { t = mc, key = k.key, label = k.label, icon = k.icon } end
    require("bot.parts").switches(list)
    W.number(mc, "range", "Collect within", { min = 10, max = 150, unit = "cells" })
end

return M
