local Pickup = require("bot.pickup")

local shrine_ids, shrine_names = nil, nil

local function all_shrines()
    if shrine_ids then return shrine_ids end
    shrine_ids = {}
    local ok, rows = pcall(core.data.sql, "SELECT Id FROM gd_Shrines")
    if ok and type(rows) == "table" then
        local seen = {}
        for _, r in ipairs(rows) do
            local id = r.Id and tostring(r.Id)
            if id and id ~= "" and not seen[id] then
                seen[id] = true
                shrine_ids[#shrine_ids + 1] = id
            end
        end
        table.sort(shrine_ids)
    end
    shrine_names = {}
    for i, id in ipairs(shrine_ids) do
        shrine_names[i] = id:gsub("(.)Shrine$", "%1"):gsub("_", " "):gsub("(%l)(%u)", "%1 %2"):gsub("(%a)(%d)", "%1 %2")
    end
    return shrine_ids
end

local function disabled_set(mc)
    local skip = {}
    for part in string.gmatch(mc.skip_text or "", "[^,]+") do
        local s = (part:gsub("^%s+", ""):gsub("%s+$", "")):lower()
        if s ~= "" then skip[s] = true end
    end
    for id, on in pairs(mc.disabled or {}) do
        if on then skip[tostring(id):lower()] = true end
    end
    return skip
end

local function shrine_of(e)
    local okI, id = pcall(e.get_id, e)
    if not okI then return nil end
    local s = core.league.shrine.get_state()
    for _, sh in ipairs((s and s.shrines) or {}) do
        if sh.entity then
            local ok, sid = pcall(sh.entity.get_id, sh.entity)
            if ok and sid == id then return sh end
        end
    end
    return nil
end

local function targetable(e)
    local ok, v = pcall(e.is_targetable, e)
    return ok and v ~= false
end

local function encased(e)
    if not tostring(e:get_path() or ""):find("EncasedShrine", 1, true) then return false end
    local ok, it = pcall(e.get_interaction, e)
    return ok and type(it) == "table" and it.available == false
end

return Pickup.module({
    id = "shrines",
    name = "Shrines",
    icon = "sparkles",
    text = "Activates shrines. Shrine types you switch off are left alone.",
    priority = "shrines", priority_label = "Shrine", priority_default = 1.0,
    defaults = { enabled = true, skip_text = "", disabled = { GoldShrine = true } },
    scan = function(ctx, mc)
        local out = {}
        local skip = disabled_set(mc)
        local s = core.league.shrine.get_state()
        for _, sh in ipairs((s and s.shrines) or {}) do
            local e = sh.entity
            local id = tostring(sh.id or "")
            local name = tostring(sh.name or sh.id or "Shrine")
            if e and targetable(e) and not encased(e) and sh.available ~= false and not skip[id:lower()] and not skip[name:lower()] then
                local row = Pickup.entity_row(e, "Shrine: " .. name, 100)
                if row then out[#out + 1] = row end
            end
        end
        return out
    end,
    finished = function(e)
        if not targetable(e) then return true end
        local sh = shrine_of(e)
        return sh ~= nil and sh.available == false
    end,
    max_sends = 6,
    calm = 4,
    settings = function(mc, W)
        local ids = all_shrines()
        require("kit").reveal("shrine_list", #ids > 0, function()
            require("bot.choices").named_set(mc, "disabled", "Leave these alone", ids, shrine_names, { placeholder = "None" })
        end)
        require("bot.parts").more("shrines", "Fine tuning", function()
            W.text(mc, "skip_text", "Leave alone by name", "e.g. GoldShrine, Acceleration")
        end)
    end,
})
