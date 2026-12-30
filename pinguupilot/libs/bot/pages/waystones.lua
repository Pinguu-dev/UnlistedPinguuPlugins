local Store = require("bot.store")
local Ways = require("bot.waystones")
local W = require("bot.widgets")
local Parts = require("bot.parts")
local Choices = require("bot.choices")
local King = require("bot.king")
local RowList = require("rowlist")

local P = {}

local kit = require("kit")

local FIRST = {
    { "highest", "Highest tier" }, { "lowest", "Lowest tier" }, { "item_rarity", "Most item rarity" }, { "pack_size", "Most pack size" },
    { "monster_rarity", "Most monster rarity" }, { "monster_effectiveness", "Most monster effectiveness" }, { "waystone_drop_chance", "Most waystone drop chance" },
}
local VALUES = {
    { "min_item_rarity", "Item rarity", 300 }, { "min_pack_size", "Pack size", 300 }, { "min_monster_rarity", "Monster rarity", 300 },
    { "min_waystone_drop", "Waystone drop chance", 1000 }, { "min_monster_effectiveness", "Monster effectiveness", 300 },
}
local RARITIES = { "normal", "magic", "rare" }
local LISTS = { "Normal", "Attempted" }
local MAX_TIER, TIER_W = 16, 90

local open_spec, shown_for = nil, nil
local spec_keys, next_key = setmetatable({}, { __mode = "k" }), 0

local function spec_key(sp)
    if not spec_keys[sp] then
        next_key += 1
        spec_keys[sp] = "spec" .. next_key
    end
    return spec_keys[sp]
end

local function tier_range(sp)
    local from, to = tostring(sp.tiers or ""):match("^%s*(%d+)%s*%-%s*(%d+)%s*$")
    return tonumber(from), tonumber(to)
end

local function tier_field(sp)
    local from, to = tier_range(sp)
    if not from then
        W.text(sp, "tiers", "Tiers", "For example 5-16 or 1,2,3")
        return
    end
    local function save(a, b)
        sp.tiers = a .. "-" .. b
        Store.touch()
    end
    kit.field("Tier from and to", function()
        local ch, v = kit.number("from##tiers", from, { min = 1, max = MAX_TIER, width = TIER_W })
        if ch then save(v, math.max(v, to)) end
        kit.same_line()
        ch, v = kit.number("to##tiers", to, { min = 1, max = MAX_TIER, width = TIER_W })
        if ch then save(math.min(from, v), v) end
    end)
end

local function values_set(sp)
    local n, only = 0, nil
    for _, v in ipairs(VALUES) do
        if (sp[v[1]] or 0) > 0 then n, only = n + 1, v end
    end
    return n, only
end

local function spec_text(sp)
    local from, to = tier_range(sp)
    local parts = { from and (from == to and "Tier " .. from or "Tier " .. from .. " to " .. to) or "Tier " .. tostring(sp.tiers), tostring(sp.rarity or "rare") }
    if sp.exalt then parts[#parts + 1] = "Exalted Orbs" end
    if sp.vaal then parts[#parts + 1] = "corrupted" end
    local with, without = Choices.describe("waystone", sp.required), Choices.describe("waystone", sp.blacklist)
    local values, only = values_set(sp)
    if with then parts[#parts + 1] = "with " .. with end
    if without then parts[#parts + 1] = "without " .. without end
    if values > 0 then parts[#parts + 1] = values == 1 and "at least " .. sp[only[1]] .. "% " .. only[2]:lower() or values .. " minimum values" end
    return table.concat(parts, ",  ")
end

local function first_field(sp)
    kit.field("Take first", function()
        local names, index = {}, 1
        for i, f in ipairs(FIRST) do
            names[i] = f[2]
            if f[1] == sp.prefer then index = i end
        end
        local ch, i = kit.dropdown("first##prefer", names, index)
        if ch then
            sp.prefer = FIRST[i][1]
            Store.touch()
        end
    end)
end

local function spec_body(sp)
    local theme = core.ui.theme()
    local key = spec_key(sp)
    tier_field(sp)
    first_field(sp)
    Choices.pick(sp, "required", "Must have", "waystone", { placeholder = "Anything", color = theme.success })
    Choices.pick(sp, "blacklist", "Must not have", "waystone", { placeholder = "None", color = theme.error })
    W.segmented(sp, "rarity", "Rarity at least", RARITIES)
    W.toggle(sp, "preroll", "Craft them until they fit")
    W.toggle(sp, "exalt", "Add mods with Exalted Orbs")
    kit.reveal("exalt", sp.exalt == true, function()
        sp.exalt_max = sp.exalt_max or 6
        W.number(sp, "exalt_max", "Up to", { min = 4, max = 6, unit = "mods" })
    end)
    W.toggle(sp, "vaal", "Corrupt with a Vaal Orb")
    local values = values_set(sp)
    Parts.more("waystone_" .. key, values > 0 and "Fine tuning (" .. values .. " set)" or "Fine tuning", function()
        W.toggle(sp, "omen_rolling", "Swap bad mods", "With Chaos Orbs and omens")
        kit.reveal("omens", sp.omen_rolling == true, function()
            Choices.pick(sp, "omens", "Omens", "omen", { detail = "Up to " .. Ways.MAX_OMENS })
        end)
        W.toggle(sp, "keep", "Never sell these")
        W.text(sp, "name", "Name of this rule")
        kit.section("It must have at least")
        for _, v in ipairs(VALUES) do W.number(sp, v[1], v[2], { min = 0, max = v[3], step = 5, unit = "%" }) end
    end)
end

local function list_choice(dm)
    kit.field("Rules for", function()
        local ch, i = kit.segmented("for##spec_list", { "New maps", "Maps it already tried" }, dm.spec_list == LISTS[2] and 2 or 1)
        if ch then
            dm.spec_list = LISTS[i]
            Store.touch()
        end
    end)
    kit.space(6)
end

local function spec_card(dm, king)
    kit.card(king and "Your own rules" or "Which waystones are used?", function()
        list_choice(dm)
        local tried = dm.spec_list == LISTS[2]
        local list = tried and Ways.attempted_list(dm) or dm.specs
        if king and not tried then
            kit.text("These rest while " .. King.NAME .. " is your goal.", { muted = true })
        elseif #list == 0 then
            kit.text(tried and "No rule here, so tried maps use the rules for new maps." or "Add a rule, or no map can be opened.", { muted = true })
        else
            kit.text("The first rule that finds a waystone wins. Drag to change the order.", { muted = true })
        end
        if shown_for ~= king then
            shown_for = king
            open_spec = not king and list[1] and spec_key(list[1]) or nil
        end
        local rows = {}
        for i, sp in ipairs(list) do
            rows[i] = { key = spec_key(sp), title = tostring(sp.name), sub = spec_text(sp), picture = "waystone", icon = "map", enabled = sp.enabled ~= false }
        end
        local event = RowList.draw("specs", rows, { open = open_spec, body = function(i) spec_body(list[i]) end })
        if event then
            local changed
            open_spec, changed = RowList.apply(event, list, open_spec)
            if changed then Store.touch() end
        end
        if kit.button("Add a rule", { kind = "secondary", icon = W.icon("plus") }) then
            local sp = { name = "New waystones", tiers = "1-16", rarity = "rare", required = "", blacklist = "", preroll = false, exalt = false, prefer = "highest", keep = false }
            list[#list + 1] = sp
            open_spec = spec_key(sp)
            Store.touch()
        end
    end)
end

local function king_card(active)
    local s = King.settings()
    kit.card("For " .. King.NAME, function()
        if active then
            kit.callout("success", "In use now. It replaces your own rules while this is your goal.")
        else
            kit.text("Only used when this is your goal.", { muted = true })
        end
        tier_field(s)
        W.toggle(s, "corrupt", "Corrupt with a Vaal Orb")
        if active then
            kit.space(4)
            kit.text("They are always made rare" .. (s.exalt == true and " and filled up with Exalted Orbs" or "") .. ". The most pack size goes first.", { muted = true })
        end
    end)
end

local function source_card(dm)
    kit.card("Where they come from", function()
        local tabs = dm.waystone_tabs or ""
        Parts.link(tabs ~= "" and "Stash tab: " .. tabs or "Every map tab in your stash", "Choose the tabs on the Stash page", "stash")
        W.toggle(dm, "stash_currency", "Take currency from the stash", "Off = only what is in your inventory")
        W.toggle(dm, "preroll_stash", "Craft some in advance", "Off = crafts one when none is ready")
        kit.reveal("preroll", dm.preroll_stash == true, function()
            W.number(dm, "preroll_cap", "Keep ready", { min = 1, max = 60, unit = "waystones" })
        end)
    end)
end

local function unwanted_card(dm)
    kit.card("Waystones you do not want", function()
        Choices.pick(dm, "global_blacklist", "Mods it never runs", "waystone", { placeholder = "None", color = core.ui.theme().error, detail = "Counts for every rule" })
        W.toggle(dm, "vendor_blacklisted", "Sell those")
        W.toggle(dm, "vendor_unmatched", "Sell what fits no rule")
    end)
end

function P.draw()
    local dm = Store.module("device")
    local king = King.active()
    kit.columns({ 3, 2 }, function(col)
        if col == 1 then
            if king then king_card(true) end
            spec_card(dm, king)
            return
        end
        source_card(dm)
        unwanted_card(dm)
        if not king then king_card(false) end
    end)
end

return P
