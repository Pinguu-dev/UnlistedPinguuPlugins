local World = require("world")

local Words = {}

local HEAD = "Art/Textures/Interface/2D/2DArt/UIImages/InGame/AtlasScreen/AtlasIconContent/"
local OWN = {
    Corrupted = { "Corrupted", "The corruption has spread to this map.", "AtlasIconContentCorruption" }, Nexus = { "Corrupted Nexus", "The source of a corrupted area.", "AtlasIconContentCorruptionNexus" },
    Cleansed = { "Cleansed", "The corruption here is gone." }, Citadel = { "Citadel", "Home of a pinnacle boss.", "AtlasIconCitadelTower" },
    Unique = { "Unique Map", "A one of a kind map.", "AtlasIconContentUniqueMap" }, Tower = { "Tower", "Takes Precursor Tablets and reveals the maps around it." },
    Simulacrum = { "Simulacrum", "Waves of Delirium monsters.", "AtlasIconContentDelirium" }, Hideout = { "Hideout", "", "AtlasIconContentHideout" },
    BreachCity = { "Breach Hives", "Complete all the Breach Hives in this map.", "AtlasIconContentBreach" }, AbyssFissure = { "Abyssal Fissure", "An Abyss runs through this map.", "AtlasIconContentAbyss" },
}
local cards, prices = nil, {}
local PRICE_MS = 60000

Words.ICON = HEAD

local function clean(s)
    s = tostring(s or ""):gsub("%[([^%]|]*)|?([^%]]*)%]", function(a, b) return b ~= "" and b or a end)
    return (s:gsub("%s+", " "))
end

local function spaced(id)
    return (id:gsub("(%l)(%u)", "%1 %2"):gsub("_", " "))
end

function Words.content(id)
    if not cards then
        local list = core.endgame.get_data("content")
        if type(list) == "table" and #list > 0 then
            cards = {}
            for _, r in ipairs(list) do
                if r.id then
                    local name, text = clean(r.name), clean(r.description)
                    if name == "" or name:find("DNT", 1, true) then name = spaced(r.id) end
                    if text:find("DNT", 1, true) then text = "" end
                    local icon = r.atlas_icon and r.atlas_icon ~= "" and "Art/Textures/Interface/2D/" .. r.atlas_icon:gsub("^Art/", "") .. ".dds" or nil
                    cards[r.id] = { name = name, text = text, icon = icon }
                end
            end
            for k, o in pairs(OWN) do cards[k] = { name = o[1], text = o[2], icon = o[3] and HEAD .. o[3] .. ".dds" or nil } end
        end
    end
    local hit = cards and cards[id]
    if hit then return hit end
    local fresh = { name = spaced(id), text = "" }
    if cards then cards[id] = fresh end
    return fresh
end

function Words.number(n)
    local s = tostring(math.floor(n + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return s
end

function Words.maps(n)
    return n == 1 and "1 map" or Words.number(n) .. " maps"
end

function Words.value(i)
    local text = World.reward[i]
    if not text then return 0 end
    local n, name = text:match("^%s*(%d+)%s*x%s+(.-)%s*$")
    name = name or text:match("^%s*(.-)%s*$")
    local now = core.get_update_time()
    local p = prices[name]
    if not p or now - p.at > PRICE_MS then
        local r = core.economy.get_price(name)
        p = { v = type(r) == "table" and tonumber(r.chaos) or p and p.v or 0, at = now }
        prices[name] = p
    end
    return p.v * (tonumber(n) or 1)
end

return Words
