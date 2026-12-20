local Shim = require("bot.evade.shim")

local R = { shapes = 0, active = 0, loaded = {} }

local GROUPS = {
    { file = "bot.evade.bosses", group = "Bosses", key = "boss_patterns" },
    { file = "bot.evade.effects", group = "Effects", key = "effect_patterns" },
    { file = "bot.evade.sanctum", group = "SanctumTraps", key = "sanctum_patterns" },
    { file = "bot.evade.ultimatum", group = "Ultimatum", key = "ultimatum_patterns" },
    { file = "bot.evade.voidfog", group = "AmanamusVoidFog", key = "void_fog" },
}

local modules = {}
for _, g in ipairs(GROUPS) do
    local ok, m = pcall(require, g.file)
    if ok then
        modules[g.group] = m
        R.loaded[#R.loaded + 1] = g.group
    else
        core.log_warning("Bot: evade patterns " .. g.group .. " failed to load: " .. tostring(m))
    end
end

local count = 0
for _ in pairs(Shim.registry) do count += 1 end
R.patterns = count
core.log("Bot: " .. count .. " evade patterns loaded (" .. table.concat(R.loaded, ", ") .. ")")

local OWNER = "bot_patterns"
local SCAN_MS = 100
local LOOKUPS_PER_SCAN = 80

local aos = {}
local area = nil
local at = -math.huge
local sent = false
local logged = {}

function R.clear()
    if sent then
        core.nav.set_danger_shapes(OWNER, {})
        sent = false
    end
    R.shapes, R.active = 0, 0
end

function R.update(ctx, cfg)
    if ctx.now - at < SCAN_MS then return end
    at = ctx.now
    if not cfg.enabled then
        R.clear()
        return
    end
    local aid = ctx.area:get_id()
    if area ~= aid then
        area = aid
        aos = {}
    end
    local on = {}
    for _, g in ipairs(GROUPS) do on[g.group] = cfg[g.key] ~= false end
    local fog = modules.AmanamusVoidFog
    if type(fog) == "table" then
        fog.AmanamusVoidFogHighDanger = cfg.void_fog_high == true
        fog.AmanamusVoidFogRadius = cfg.void_fog_radius or 50
    end
    local out = {}
    local q = Shim.query(out)
    local lookups, active = 0, 0
    for _, e in ipairs(core.object_manager.get_entities({ max_distance = 200 }) or {}) do
        local kind = e:get_kind()
        if kind ~= "item" and kind ~= "player" and kind ~= "chest" and kind ~= "npc" then
            local id = e:get_id()
            local ao = id and aos[id]
            if id and ao == nil and lookups < LOOKUPS_PER_SCAN then
                lookups += 1
                local ok, p = pcall(e.get_animated_path, e)
                ao = ok and p and tostring(p) or false
                aos[id] = ao
            end
            local entry = ao and Shim.registry[ao]
            if entry and on[entry.group] and e:is_hostile() ~= false then
                active += 1
                local ok, err = pcall(entry.fn, Shim.wrap(e, ao), q)
                if not ok and not logged[ao] then
                    logged[ao] = true
                    core.log_warning("Bot: evade pattern " .. ao .. " failed: " .. tostring(err))
                end
            end
        end
    end
    local shapes = {}
    for _, s in ipairs(out) do
        if #shapes >= 512 then break end
        if s.kind ~= "polygon" or #s.points <= 256 then
            s.ttl = 0.5
            shapes[#shapes + 1] = s
        end
    end
    out = shapes
    R.shapes, R.active = #out, active
    if #out > 0 or sent then
        core.nav.set_danger_shapes(OWNER, out)
        sent = #out > 0
    end
end

return R
