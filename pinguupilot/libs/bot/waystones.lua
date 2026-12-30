local Items = require("bot.items")

local W = {}

W.CUR = {
    wisdom = "Scroll of Wisdom",
    transmute = "Orb of Transmutation",
    aug = "Orb of Augmentation",
    alch = "Orb of Alchemy",
    regal = "Regal Orb",
    exalt = "Exalted Orb",
    vaal = "Vaal Orb",
    chaos = "Chaos Orb",
}

W.STATS = {
    { key = "item_rarity", label = "Item rarity", min = "min_item_rarity", words = { "rarity of items" } },
    { key = "monster_rarity", label = "Monster rarity", min = "min_monster_rarity", words = { "magic monsters", "rare monsters", "magic and rare" } },
    { key = "pack_size", label = "Pack size", min = "min_pack_size", words = { "pack size" } },
    { key = "monster_effectiveness", label = "Monster effectiveness", min = "min_monster_effectiveness", words = { "effectiveness", "monster power" } },
    { key = "waystone_drop_chance", label = "Waystone drop chance", min = "min_waystone_drop", words = { "waystones found" } },
}

W.OMENS = {
    { label = "Rarity", name = "Omen of Chaotic Rarity", filter = "item_rarity" },
    { label = "Quantity", name = "Omen of Chaotic Quantity", filter = "pack_size" },
    { label = "Monsters", name = "Omen of Chaotic Monsters", filter = "monster_rarity" },
    { label = "Effectiveness", name = "Omen of Chaotic Effectiveness", filter = "monster_effectiveness" },
}
W.MAX_OMENS = 3

local STAT_BY_KEY = {}
for _, s in ipairs(W.STATS) do STAT_BY_KEY[s.key] = s end

local OMEN_NAMES = {}
for _, o in ipairs(W.OMENS) do OMEN_NAMES[o.name] = o end
W.OMEN_NAMES = OMEN_NAMES

W.RANK = { normal = 1, magic = 2, rare = 3, unique = 4 }
local RANK_NAME = { "Normal", "Magic", "Rare", "Unique" }

local MAGIC_AFFIXES = 1
local RARE_AFFIXES = 3
local ALCHEMY_MODS = 4
local REGAL_PATH_MODS = 3
local NEXUS_MODS = 4

function W.words(text)
    local out = {}
    for part in string.gmatch(text or "", "[^,]+") do
        local s = part:gsub("^%s+", ""):gsub("%s+$", ""):lower()
        if s ~= "" then out[#out + 1] = s end
    end
    return out
end

function W.tiers_of(text)
    local set = {}
    for part in string.gmatch(text or "", "[^,]+") do
        local a, b = part:match("(%d+)%s*%-%s*(%d+)")
        if a then
            for t = tonumber(a), tonumber(b) do set[t] = true end
        else
            local n = tonumber(part:match("%d+"))
            if n then set[n] = true end
        end
    end
    return set
end

local function action(key, extra)
    local a = { key = key, name = W.CUR[key] }
    if extra then for k, v in pairs(extra) do a[k] = v end end
    return a
end

local function mod_text(m)
    local parts = {}
    if type(m.text) == "table" then
        for _, t in ipairs(m.text) do parts[#parts + 1] = tostring(t) end
    elseif m.text then
        parts[#parts + 1] = tostring(m.text)
    end
    if m.name then parts[#parts + 1] = tostring(m.name) end
    if m.id then parts[#parts + 1] = tostring(m.id) end
    if m.group then parts[#parts + 1] = tostring(m.group) end
    return table.concat(parts, " | "):lower()
end

function W.facts(row)
    local f = {
        row = row,
        tier = row.tier or Items.tier(row),
        rank = W.RANK[row.rarity or "normal"] or 1,
        identified = row.identified ~= false,
        corrupted = row.corrupted == true,
        explicit = {},
        texts = {},
        prefixes = 0,
        suffixes = 0,
        props = row.properties or {},
    }
    for _, m in ipairs(row.mods or {}) do
        if type(m) == "table" and not m.implicit and not m.enchant then
            f.explicit[#f.explicit + 1] = m
            f.texts[#f.texts + 1] = mod_text(m)
            if m.kind == "prefix" then f.prefixes += 1 elseif m.kind == "suffix" then f.suffixes += 1 end
        end
    end
    f.mods = #f.explicit
    local sig = {}
    for _, m in ipairs(f.explicit) do sig[#sig + 1] = tostring(m.id or m.name) end
    f.sig = table.concat({ tostring(row.item_id or (tostring(row.x) .. "_" .. tostring(row.y))), tostring(row.rarity), tostring(f.identified), tostring(f.corrupted), table.concat(sig, ",") }, "|")
    return f
end

local function has_word(f, w)
    for _, t in ipairs(f.texts) do
        if t:find(w, 1, true) then return true end
    end
    return false
end

local function fits(names, free_p, free_s)
    if #names == 0 then return true end
    return #names <= math.max(0, free_p) + math.max(0, free_s)
end

local function no_match(reason, unmet)
    return { met = false, matches = false, unmet = unmet, actions = {}, reason = reason }
end

local function met(spec, reason)
    if spec.vaal == true then
        return { matches = true, met = true, actions = { action("vaal") }, reason = reason .. "; ready to corrupt" }
    end
    return { matches = true, met = true, actions = {}, reason = reason }
end

local function exalt_max(spec)
    return tonumber(spec.exalt_max) or 6
end

local function regal_path_mods(spec)
    return spec.exalt == true and math.max(REGAL_PATH_MODS, exalt_max(spec)) or REGAL_PATH_MODS
end

local function alchemy_reaches(spec, required)
    local max_mods = spec.exalt == true and math.max(ALCHEMY_MODS, exalt_max(spec)) or ALCHEMY_MODS
    return max_mods >= #required and fits(required, RARE_AFFIXES, RARE_AFFIXES)
end

local function low_stat(spec, f)
    for _, s in ipairs(W.STATS) do
        local min = tonumber(spec[s.min]) or 0
        if min > 0 and (tonumber(f.props[s.key]) or 0) < min then return s.label end
    end
    return nil
end

function W.selected_omens(spec)
    local out = {}
    local want = W.words(spec.omens)
    for _, o in ipairs(W.OMENS) do
        for _, w in ipairs(want) do
            if o.label:lower() == w or o.name:lower():find(w, 1, true) then
                out[#out + 1] = o
                break
            end
        end
    end
    return out
end

local function omens_active(spec)
    if spec.omen_rolling ~= true then return false end
    local n = #W.selected_omens(spec)
    return n >= 1 and n <= W.MAX_OMENS
end

local function excluded_stats(omens)
    local out = {}
    for _, o in ipairs(omens) do out[o.filter] = true end
    return out
end

local function grants_excluded(text, excluded)
    for key in pairs(excluded) do
        local s = STAT_BY_KEY[key]
        for _, w in ipairs(s and s.words or {}) do
            if text:find(w, 1, true) then return true end
        end
    end
    return false
end

local function chaos_step(spec, f, missing, unmet)
    local omens = W.selected_omens(spec)
    local excluded = excluded_stats(omens)
    local max_mods = RARE_AFFIXES * 2
    if f.mods > max_mods then return nil end
    for _, s in ipairs(W.STATS) do
        if (tonumber(spec[s.min]) or 0) > 0 and excluded[s.key] then
            return no_match(s.label .. " is excluded by the selected omens", unmet)
        end
    end
    if f.mods < max_mods then
        return { met = false, matches = true, unmet = unmet, actions = { action("exalt") }, reason = "Exalt to " .. max_mods .. " mods before Chaos Orbs" }
    end
    local problem = unmet
    if problem == nil then
        for i, t in ipairs(f.texts) do
            if grants_excluded(t, excluded) then
                problem = "Excluded by omens: " .. tostring(f.explicit[i].name or f.explicit[i].id)
                break
            end
        end
    end
    if problem == nil then return nil end
    local names, labels = {}, {}
    for _, o in ipairs(omens) do
        names[#names + 1] = o.name
        labels[#labels + 1] = o.label
    end
    return { met = false, matches = true, unmet = unmet, actions = { action("chaos", { omens = names, name = W.CUR.chaos .. " (" .. table.concat(labels, ", ") .. " omens)" }) }, reason = problem .. "; use a Chaos Orb" }
end

function W.evaluate(spec, f, global)
    local tier = f.tier
    if not tier or not W.tiers_of(spec.tiers)[tier] then
        local reason = "T" .. tostring(tier) .. " isn't one of the spec's tiers"
        return no_match(reason, reason)
    end
    local rank = f.rank
    local target = W.RANK[spec.rarity or "rare"] or 3
    local blacklisted = nil
    local black = W.words(spec.blacklist)
    for _, w in ipairs(global or {}) do black[#black + 1] = w end
    for _, w in ipairs(black) do
        if has_word(f, w) then
            blacklisted = w
            break
        end
    end
    local required = W.words(spec.required)
    local missing = {}
    for _, w in ipairs(required) do
        if not has_word(f, w) then missing[#missing + 1] = w end
    end
    local low = low_stat(spec, f)
    local unmet = nil
    if blacklisted then
        unmet = "Blacklisted mod: " .. blacklisted
    elseif #missing > 0 then
        unmet = "Missing mod: " .. missing[1]
    elseif low then
        unmet = low .. " below minimum"
    end
    if not f.identified then
        return { met = false, matches = true, reason = "Unidentified", unmet = unmet, actions = { action("wisdom") } }
    end
    if f.corrupted then
        if rank < target then
            return no_match("Corrupted, below " .. RANK_NAME[target], unmet)
        elseif blacklisted then
            return no_match("Corrupted, blacklisted mod: " .. blacklisted, unmet)
        elseif #missing > 0 then
            return no_match("Corrupted, missing mod: " .. missing[1], unmet)
        elseif low then
            return no_match("Corrupted, " .. low .. " below minimum", unmet)
        end
        return { matches = true, met = true, reason = "Corrupted, spec met", actions = {} }
    end
    if rank == 3 and omens_active(spec) then
        local s = chaos_step(spec, f, missing, unmet)
        if s ~= nil then return s end
    end
    if target <= rank then
        if blacklisted then return no_match("Blacklisted mod: " .. blacklisted, unmet) end
        if rank == 2 then
            if not fits(missing, MAGIC_AFFIXES * 2 - f.mods, 0) then
                return no_match("Missing mod: " .. missing[1], unmet)
            end
            local free = (f.prefixes < MAGIC_AFFIXES or f.suffixes < MAGIC_AFFIXES) and f.mods < MAGIC_AFFIXES * 2
            if free and (target == 2 or unmet ~= nil) then
                return { met = false, matches = true, reason = "Free affix", unmet = unmet, actions = { action("aug") } }
            end
            if low then return no_match(low .. " below minimum", unmet) end
            return met(spec, "Spec met")
        end
        if rank == 3 then
            local free = RARE_AFFIXES * 2 - f.mods
            if #missing > 0 then
                if spec.exalt == true and f.mods + #missing <= exalt_max(spec) and #missing <= free then
                    return { met = false, matches = true, reason = "Missing mods; use an Exalted Orb", unmet = unmet, actions = { action("exalt") } }
                end
                return no_match("Missing mod: " .. missing[1], unmet)
            end
            local can_exalt = spec.exalt == true and f.mods < exalt_max(spec) and free > 0
            if low then
                if can_exalt then
                    return { met = false, matches = true, unmet = unmet, actions = { action("exalt") }, reason = low .. " below minimum; use an Exalted Orb" }
                end
                return no_match(low .. " below minimum", unmet)
            end
            if can_exalt then
                return { matches = true, met = true, reason = "Below target mod count", actions = { action("exalt") } }
            end
            return met(spec, "Spec met")
        end
        if #missing > 0 then return no_match("Missing mod: " .. missing[1], unmet) end
        if low then return no_match(low .. " below minimum", unmet) end
        return met(spec, "Spec met")
    end
    local actions = {}
    if rank == 1 and target == 2 then
        if fits(required, MAGIC_AFFIXES, MAGIC_AFFIXES) then actions[#actions + 1] = action("transmute") end
    elseif rank == 1 and target == 3 then
        if alchemy_reaches(spec, required) then actions[#actions + 1] = action("alch") end
        if #required <= regal_path_mods(spec) and fits(required, RARE_AFFIXES, RARE_AFFIXES) then actions[#actions + 1] = action("transmute") end
    elseif rank == 2 and target == 3 then
        local alch = alchemy_reaches(spec, required)
        local keep_mods = #missing < #required
        if alch and not keep_mods then actions[#actions + 1] = action("alch") end
        if not blacklisted and f.mods + #missing <= regal_path_mods(spec) and fits(missing, RARE_AFFIXES * 2 - f.mods, 0) then
            if f.mods < MAGIC_AFFIXES * 2 then actions[#actions + 1] = action("aug") end
            actions[#actions + 1] = action("regal")
        end
        if alch and keep_mods then actions[#actions + 1] = action("alch") end
    end
    if #actions == 0 then return no_match("No path to " .. RANK_NAME[target], unmet) end
    return { met = false, matches = true, unmet = unmet, actions = actions, reason = "Rolling to " .. RANK_NAME[target] }
end

function W.preference(spec, f)
    local p = spec.prefer or "highest"
    if p == "lowest" then return -(f.tier or 0) end
    if STAT_BY_KEY[p] then return tonumber(f.props[p]) or 0 end
    return f.tier or 0
end

function W.nexus_eligible(f)
    return not f.corrupted or f.mods >= NEXUS_MODS
end

function W.nexus_meets(f)
    return f.mods >= NEXUS_MODS
end

function W.nexus_actions(f)
    if not f.identified then return { action("wisdom") } end
    if f.rank == 1 then return { action("alch"), action("transmute") } end
    if f.rank == 2 then
        if f.mods < 2 then return { action("alch"), action("aug"), action("regal") } end
        return { action("alch"), action("regal") }
    end
    if f.rank == 3 then return { action("exalt") } end
    return {}
end

function W.candidate(specs, f, tab, global, requirement)
    if tostring(f.row.class or "") ~= "Map" then return nil end
    if requirement then
        if (requirement.tier or 0) > 0 and (f.tier or 0) < requirement.tier then return nil end
        if requirement.nexus and not W.nexus_eligible(f) then return nil end
    end
    for index, spec in ipairs(specs) do
        if spec.enabled ~= false then
            local ev = W.evaluate(spec, f, global)
            local ok = ev.unmet == nil
            if ok and spec.preroll == false and f.rank < (W.RANK[spec.rarity or "rare"] or 3) then ok = false end
            if ok then
                return {
                    row = f.row, facts = f, tab = tab, committed = tab == nil, index = index, spec = spec,
                    evaluation = ev, tier = f.tier or 0, preference = W.preference(spec, f), rarity = f.rank,
                    finished = #ev.actions == 0,
                    meets_node = requirement == nil or not requirement.nexus or W.nexus_meets(f),
                }
            end
        end
    end
    return nil
end

function W.is_better(a, b)
    if a.committed ~= b.committed then return a.committed end
    if a.index ~= b.index then return a.index < b.index end
    if a.meets_node ~= b.meets_node then return a.meets_node end
    if a.preference ~= b.preference then return a.preference > b.preference end
    if a.rarity ~= b.rarity then return a.rarity > b.rarity end
    return a.finished and not b.finished
end

function W.first_match(specs, f, global, include)
    for index, spec in ipairs(specs) do
        if spec.enabled ~= false and (include == nil or include(spec)) then
            local ev = W.evaluate(spec, f, global)
            if ev.matches then return index, spec, ev end
        end
    end
    return nil
end

W.ANY_WAYSTONE = { name = "Any Waystone", tiers = "1-16", rarity = "normal", required = "", blacklist = "", preroll = false, exalt = false, exalt_max = 6, vaal = false, omen_rolling = false, omens = "", prefer = "highest", keep = false }

function W.attempted_list(mc)
    return mc.attempted_specs
end

function W.node_attempted(n)
    if type(n) ~= "table" then return false end
    if n.attempted == true then return true end
    local s = n.state
    if type(s) ~= "table" then return false end
    return s.attempted == true or tostring(s.pin_state or ""):lower() == "failed"
end

local function any_enabled(specs)
    for _, sp in ipairs(specs) do
        if sp.enabled ~= false then return true end
    end
    return false
end

function W.active_specs(mc, node)
    if W.node_attempted(node) then
        local a = W.attempted_list(mc)
        if any_enabled(a) then return a end
    end
    return mc.specs or {}
end

function W.all_specs(mc)
    local out = {}
    for _, sp in ipairs(mc.specs or {}) do out[#out + 1] = sp end
    for _, sp in ipairs(W.attempted_list(mc)) do out[#out + 1] = sp end
    return out
end

function W.kept_by(mc, f)
    local index, spec = W.first_match(W.all_specs(mc), f, nil, function(sp) return sp.keep == true end)
    if index then return spec end
    return nil
end

function W.sell_reason(mc, row)
    if tostring(row.class or "") ~= "Map" then return nil end
    local f = W.facts(row)
    if W.kept_by(mc, f) then return nil end
    local global = W.words(mc.global_blacklist)
    if mc.vendor_blacklisted == true then
        for _, w in ipairs(global) do
            if has_word(f, w) then return "Has the globally blacklisted mod " .. w end
        end
    end
    if mc.vendor_unmatched == true and W.first_match(W.all_specs(mc), f, global) == nil then
        return "No spec matches"
    end
    return nil
end

W.TABLET_CLASS = "TowerAugmentation"
W.TABLET_MAX_RARE_MODS = 4

function W.tablet_slot(t)
    if t.take == "unique" then
        local names = t.unique or ""
        return {
            enabled = t.enabled == true and #W.words(names) > 0, contains = names, type = "Any", blacklist = "",
            optional = t.optional ~= false, roll = false, regal = "off", unique = true,
        }
    end
    local wish = W.words(t.wish)
    return {
        enabled = t.enabled == true, contains = t.contains or "", type = t.type or "Any", blacklist = t.blacklist or "",
        optional = t.optional ~= false, roll = t.roll ~= false, regal = t.regal or "off", prefer = #wish > 0 and wish or nil,
    }
end

local function tablet_text(row)
    local parts = { tostring(row.name or ""), tostring(row.unique_name or ""), tostring(Items.base_name(row) or "") }
    for _, m in ipairs(row.mods or {}) do
        if type(m) == "table" and not m.implicit then parts[#parts + 1] = mod_text(m) end
    end
    return table.concat(parts, " | "):lower()
end

local function tablet_explicit(row)
    local n = 0
    for _, m in ipairs(row.mods or {}) do
        if type(m) == "table" and not m.implicit and not m.enchant then n += 1 end
    end
    return n
end

local function covers_type(slot, row)
    local t = tostring(slot.type or "Any"):lower()
    if t == "" or t == "any" then return true end
    local id = tostring(row.id or ""):lower()
    local base = tostring(Items.base_name(row) or row.name or ""):lower()
    return id:find(t, 1, true) ~= nil or base:find(t, 1, true) ~= nil
end

local function tablet_unfit(slot, row)
    if not covers_type(slot, row) then return "The slot is for " .. tostring(slot.type) end
    if slot.skip_type and covers_type({ type = slot.skip_type }, row) then return slot.skip_type .. " tablets are saved for other maps" end
    local want = W.words(slot.contains)
    if row.rarity == "unique" then
        local uname = tostring(row.unique_name or row.name or ""):lower()
        for _, w in ipairs(want) do
            if uname:find(w, 1, true) then return nil end
        end
        return "Unique; only a slot naming it takes it"
    end
    local text = tablet_text(row)
    for _, w in ipairs(W.words(slot.blacklist)) do
        if text:find(w, 1, true) then return "Has the blacklisted mod " .. w end
    end
    return nil
end

function W.tablet_missing(slot, row)
    local text = tablet_text(row)
    local n = 0
    for _, w in ipairs(W.words(slot.contains)) do
        if not text:find(w, 1, true) then n += 1 end
    end
    return n
end

function W.tablet_matches(slot, row)
    if tablet_unfit(slot, row) ~= nil then return false end
    if row.rarity == "unique" then return true end
    return W.tablet_missing(slot, row) == 0
end

function W.tablet_score(slot, row)
    local s = 0
    for _, m in ipairs(row.mods or {}) do
        if type(m) == "table" and not m.implicit then
            local t = mod_text(m)
            for _, w in ipairs(W.words(slot.contains)) do
                if t:find(w, 1, true) then
                    s += 1
                    break
                end
            end
            for i, w in ipairs(slot.prefer or {}) do
                if t:find(w, 1, true) then s += 2 ^ (#slot.prefer - i + 1) end
            end
        end
    end
    return s
end

local function league_flag(name)
    local ok, v = pcall(core.quests.is_league_flag_set, name)
    return ok and v == true
end

function W.tablet_next(row, slot, exalt_mode)
    if slot.roll == false then return nil, "Rolling is off for this slot" end
    if row.corrupted == true then return nil, "Corrupted" end
    if row.rarity == "unique" then return nil, "Unique" end
    if row.identified == false then return action("wisdom"), "Not identified" end
    local rarity = row.rarity or "normal"
    local mods = tablet_explicit(row)
    if rarity == "normal" then return action("transmute"), "Normal" end
    if rarity == "magic" then
        if mods < 2 then return action("aug"), "Magic with fewer than 2 mods" end
        local regal = tostring(slot.regal or "off")
        local wants = false
        if regal == "match" then
            wants = W.tablet_matches(slot, row)
        elseif regal == "complete" and tablet_unfit(slot, row) == nil then
            local room = 1 + (exalt_mode == "potential" and (W.TABLET_MAX_RARE_MODS - 3) or 0)
            wants = W.tablet_missing(slot, row) <= room
        end
        if wants then
            if not league_flag("TabletRegalUnlock") then return nil, "Regal Orbs are locked for tablets" end
            return action("regal"), "Regal for the slot"
        end
        if not league_flag("TabletAlchemyExaltUnlock") then return nil, "Orbs of Alchemy are locked for tablets" end
        return action("alch"), "No slot requires a Regal Orb"
    end
    if rarity == "rare" then
        local room = W.TABLET_MAX_RARE_MODS - mods
        if exalt_mode == nil or exalt_mode == "off" or room <= 0 then return nil, "Finished" end
        local wants = W.tablet_matches(slot, row)
        if not wants and exalt_mode == "potential" and tablet_unfit(slot, row) == nil then
            wants = room >= W.tablet_missing(slot, row)
        end
        if wants then
            if not league_flag("TabletAlchemyExaltUnlock") then return nil, "Exalted Orbs are locked for tablets" end
            return action("exalt"), "Exalt for the slot"
        end
        return nil, "No slot requires an Exalted Orb"
    end
    return nil, "No further action"
end

W.SOURCE_TOWER = 1
W.SOURCE_MAIN = 2
W.SOURCE_STASH = 3

function W.tablet_choose(slot, locations, reserved, exalt_mode)
    local best, best_score, best_action = nil, -1, nil
    for _, list in ipairs(locations) do
        for _, c in ipairs(list) do
            if not reserved[c] and W.tablet_matches(slot, c.row) then
                local farther = best ~= nil and c.source > best.source
                if not farther or slot.prefer then
                    local score = W.tablet_score(slot, c.row)
                    if not (best and (score < best_score or farther and score == best_score)) then
                        local act = nil
                        if c.source ~= W.SOURCE_TOWER then act = W.tablet_next(c.row, slot, exalt_mode) end
                        if not (best and score == best_score and (best_action == nil or act ~= nil)) then
                            best, best_score, best_action = c, score, act
                        end
                    end
                end
            end
        end
    end
    if not best then return nil end
    return { candidate = best, action = best_action }
end

function W.tablet_choices(slots, usable, tower_rows, main_rows, stash_list, exalt_mode)
    local tower, main = {}, {}
    for _, r in ipairs(tower_rows or {}) do
        if tostring(r.class or "") == W.TABLET_CLASS and usable[(r.x or 0) + 1] == true then
            tower[#tower + 1] = { row = r, source = W.SOURCE_TOWER }
        end
    end
    for _, r in ipairs(main_rows or {}) do
        if tostring(r.class or "") == W.TABLET_CLASS then main[#main + 1] = { row = r, source = W.SOURCE_MAIN } end
    end
    local stash = {}
    for _, s in ipairs(stash_list or {}) do
        if tostring(s.row.class or "") == W.TABLET_CLASS then stash[#stash + 1] = { row = s.row, tab = s.tab, source = W.SOURCE_STASH } end
    end
    local slot_count = 0
    for i = 1, 4 do if usable[i] then slot_count += 1 end end
    local choices, closed, reserved, used = {}, {}, {}, 0
    for index, slot in ipairs(slots) do
        if slot.enabled == true then
            if used >= slot_count then
                closed[index] = true
            else
                local choice = W.tablet_choose(slot, { tower, main, stash }, reserved, exalt_mode)
                if choice or not slot.yields then used += 1 end
                if choice then
                    reserved[choice.candidate] = true
                    choices[index] = choice
                end
            end
        end
    end
    return choices, closed
end

function W.tablet_absent(slots, choices, closed)
    for index, slot in ipairs(slots) do
        if slot.enabled and not slot.optional and choices[index] == nil and not (closed and closed[index]) then return slot end
    end
    return nil
end

function W.tablet_placement(slots, choices, usable)
    local plan = {}
    for _, choice in pairs(choices) do
        local c = choice.candidate
        if c.source == W.SOURCE_TOWER then
            local col = (c.row.x or 0) + 1
            if usable[col] then plan[col] = c.row end
        end
    end
    local col = 1
    for index = 1, #slots do
        local choice = choices[index]
        if choice and choice.candidate.source == W.SOURCE_MAIN and choice.action == nil then
            while col <= 4 and (plan[col] ~= nil or not usable[col]) do col += 1 end
            if col <= 4 then plan[col] = choice.candidate.row end
        end
    end
    return plan
end

return W
