local Recipe = {}

local C = "Metadata/Items/Currency/"

Recipe.BASE = "Metadata/Items/Rings/FourRingB3"
Recipe.STEPS = { "Base", "+1 Wind", "% Mana", "Regen", "Cooldown", "Finish" }
Recipe.FULL = 20
Recipe.MIN_LEVEL = 79

local ID = {
    vial = C .. "ConquerorsReforgeMaraketh", crystal = C .. "OmenOnPerfectEssenceSuffix", essence = C .. "CurrencyPerfectEssenceMana",
    neural = C .. "CurrencyJewelleryQualityMana", catalysing = C .. "OmenOnExaltConsumeQuality", exalt = C .. "CurrencyAddModToRare3", plain_exalt = C .. "CurrencyAddModToRare",
    erasure = C .. "OmenOnChaosSuffix", chaos = C .. "CurrencyRerollRare3", kurgal = C .. "OmenOnAbyssGuarenteeLichTypeMod3",
    bone = C .. "AbyssalBenchTicketJewelleryHigh", echoes = C .. "OmenOnAbyssRerollOptions", light = C .. "OmenOnAnnulRemoveAbyssMod",
    annul = C .. "CurrencyRemoveMod", divine = C .. "CurrencyModValues", add_suffix = C .. "OmenOnExaltAddSuffixes", add_prefix = C .. "OmenOnExaltAddPrefixes", annul_prefix = C .. "OmenOnAnnulRemovePrefixes",
    bone_suffix = C .. "OmenOnAbyssAddSuffixes", annul_suffix = C .. "OmenOnAnnulRemoveSuffixes",
}
Recipe.ID = ID
Recipe.NAME = {
    [ID.vial] = "Bloodvial of Rithva", [ID.crystal] = "Omen of Dextral Crystallisation", [ID.essence] = "Perfect Essence of the Mind",
    [ID.neural] = "Neural Catalyst", [ID.catalysing] = "Omen of Catalysing Exaltation", [ID.exalt] = "Perfect Exalted Orb", [ID.plain_exalt] = "Exalted Orb",
    [ID.erasure] = "Omen of Dextral Erasure", [ID.chaos] = "Perfect Chaos Orb", [ID.kurgal] = "Omen of the Blackblooded",
    [ID.bone] = "Ancient Collarbone", [ID.echoes] = "Omen of Abyssal Echoes", [ID.light] = "Omen of Light",
    [ID.annul] = "Orb of Annulment", [ID.divine] = "Divine Orb", [ID.add_suffix] = "Omen of Dextral Exaltation", [ID.add_prefix] = "Omen of Sinistral Exaltation",
    [ID.annul_prefix] = "Omen of Sinistral Annulment",
    [ID.bone_suffix] = "Omen of Dextral Necromancy", [ID.annul_suffix] = "Omen of Dextral Annulment",
}

Recipe.WIND = "ConquerorsMarakethRingWindSkillLevel1"
Recipe.COOLDOWN = "AbyssModRingAmuletKurgalSuffixCooldownRecoveryRate"

local RANGE = {
    SpellCostEfficiency6 = { 23, 26 }, IncreasedMana12 = { 165, 179 }, IncreasedMana13 = { 180, 189 }, EssenceIncreasedManaPercent1 = { 4, 6 },
    ManaRegeneration5 = { 50, 59 }, ManaRegeneration6 = { 60, 69 }, [Recipe.COOLDOWN] = { 8, 12 }, RingImplicitPercentMana = { 4, 6 },
}

local BOOSTED = {
    { "^IncreasedMana%d+$", "base_maximum_mana" }, { "^SpellCostEfficiency%d$", "base_spell_mana_cost_efficiency_+%" }, { "^ManaRegeneration%d$", "mana_regeneration_rate_+%" },
    { "^RingImplicitPercentMana$", "maximum_mana_+%" }, { "^EssenceIncreasedManaPercent", "maximum_mana_+%" }, { "^MaximumManaIncrease%d$", "maximum_mana_+%" },
}

local BLOOD = {
    ConquerorsMarakethRingWindSkillLevel1 = "+1 to Wind Skills", ConquerorsMarakethRingEnemyStormElementalResistance1 = "Storm resistance",
    ConquerorsMarakethRingSkillSpeedInStorm1 = "Skill speed in storms", ConquerorsMarakethRingBreakArmourOnStun1 = "Armour break on stun",
    ConquerorsMarakethRingReservationEfficiency1 = "Reservation efficiency",
}
Recipe.BLOOD = BLOOD

function Recipe.crafting_omen(id)
    local tail = id:match("/OmenOn(%a+)")
    return tail ~= nil and (tail:find("^Exalt") or tail:find("^Annul") or tail:find("^PerfectEssence") or tail:find("^Abyss") or tail == "ChaosSuffix" or tail == "ChaosPrefix" or tail == "ChaosLowestLevelMod" or tail:find("^Divine")) and true or false
end

local function role_of(id)
    local regen = id:match("^ManaRegeneration(%d)$")
    if regen then return "regen", tonumber(regen) end
    if id == "SpellCostEfficiency6" then return "cost" end
    if id == "IncreasedMana12" or id == "IncreasedMana13" then return "mana" end
    if id:find("^EssenceIncreasedManaPercent") or id:find("^MaximumManaIncrease%d$") then return "pct" end
    if id == Recipe.WIND then return "wind" end
    if id == Recipe.COOLDOWN then return "cooldown" end
    if id:find("^Conquerors") then return "blood" end
    if id:find("^Reforged") then return "mark" end
    if id:find("^Veiled") then return "veiled" end
    return "other"
end

local function text_of(m, role)
    if role == "mark" then return "Bloodmark, ready to reforge" end
    if role == "veiled" then return "Hidden desecrated modifier" end
    local t = m.text
    if type(t) == "table" then t = t[1] end
    if t and t ~= "" then return (tostring(t):gsub("%[([^%]|]*)|?([^%]]*)%]", function(a, b) return b ~= "" and b or a end)) end
    return m.name and m.name ~= "" and m.name or m.id
end

local function quality_of(mods, stats)
    if type(stats) ~= "table" then return nil end
    local parts = {}
    for _, m in ipairs(mods or {}) do
        for _, b in ipairs(BOOSTED) do
            if m.id:find(b[1]) and m.values and m.values[1] then
                parts[b[2]] = parts[b[2]] or {}
                table.insert(parts[b[2]], m.values[1])
                break
            end
        end
    end
    if next(parts) == nil then return nil end
    local low, high = nil, nil
    for q = 0, 2 * Recipe.FULL do
        local fits = true
        for stat, values in pairs(parts) do
            local sum = 0
            for _, v in ipairs(values) do sum += v * (100 + q) // 100 end
            fits = fits and sum == stats[stat]
        end
        if fits then low, high = low or q, q end
    end
    if not low then return nil end
    return math.min(low, Recipe.FULL), high
end

function Recipe.read(row, stats)
    local ring = {
        x = row.x, y = row.y, ilvl = row.ilvl or 0, rarity = row.rarity, corrupted = row.corrupted == true, mirrored = row.mirrored == true,
        identified = row.identified ~= false, complete = row.mods_complete ~= false, visual_id = row.visual_id, item_id = row.item_id, prefixes = {}, suffixes = {},
    }
    local sig, key = {}, { ring.ilvl }
    for _, m in ipairs(row.mods or {}) do
        local values = {}
        for i, v in ipairs(m.values or {}) do values[i] = tostring(v) end
        local shown = m.id .. ":" .. table.concat(values, ",")
        sig[#sig + 1] = shown
        if m.implicit then
            ring.implicit = m.values and m.values[1]
            key[#key + 1] = shown
        elseif m.kind == "prefix" or m.kind == "suffix" then
            local role, tier = role_of(m.id)
            local mod = { id = m.id, role = role, tier = tier, text = text_of(m, role), value = m.values and m.values[1], fractured = m.fractured == true or row.fractured == true and (role == "wind" or role == "blood"), crafted = m.crafted == true or role == "pct" and m.id:find("^Essence") ~= nil }
            local list = m.kind == "prefix" and ring.prefixes or ring.suffixes
            if m.id:find("^SpellCostEfficiency") then ring.saves = true end
            list[#list + 1] = mod
            if role ~= "other" and role ~= "mark" and role ~= "veiled" and not ring[role] then ring[role] = mod end
            if role == "mark" or role == "veiled" then ring[role] = mod end
            if role == "cost" or role == "mana" then key[#key + 1] = shown end
            if mod.fractured then ring.fractured = mod end
            if mod.crafted then ring.crafted = mod end
        end
    end
    local quality, most = quality_of(row.mods, stats)
    ring.quality, ring.blur = quality or 0, quality == nil or quality < Recipe.FULL and most >= Recipe.FULL
    ring.sig = table.concat(sig, "|") .. (ring.corrupted and "c" or "")
    ring.key = table.concat(key, "|") .. (ring.wind and ring.wind.fractured and "|wind" or "") .. (ring.pct and "|" .. ring.pct.id .. tostring(ring.pct.value) or "")
    ring.shape = table.concat(sig, "|")
    return ring
end

function Recipe.roll(mod)
    local r = RANGE[mod.id]
    if not r or not mod.value or r[2] == r[1] then return nil end
    return math.clamp((mod.value - r[1]) / (r[2] - r[1]), 0, 1)
end

function Recipe.base_faults(ring, kind)
    local out = {}
    local function add(t) out[#out + 1] = t end
    if ring.ilvl < Recipe.MIN_LEVEL then add("item level " .. ring.ilvl .. ", T1 regeneration needs 79") end
    if not ring.cost and kind ~= "own" then add("no 23 to 26% spell cost efficiency") end
    if not ring.mana and not (kind == "cheap" and #ring.prefixes == 1) and kind ~= "own" then add("no +165 mana or more") end
    if #ring.prefixes > 2 and kind ~= "own" and not ring.pct then add("the third prefix is taken") end
    if #ring.suffixes ~= 2 and not ring.fractured and kind ~= "own" then add(#ring.suffixes .. (#ring.suffixes == 1 and " suffix" or " suffixes") .. " instead of 2") end
    if kind == "own" and not ring.saves then add("no spell cost efficiency, and it can never be added") end
    if kind == "own" and #ring.prefixes > 2 then add("all three prefixes are taken, freeing one costs extra") end
    if kind == "own" and #ring.suffixes == 1 then add("only one suffix, a second one has to be added later") end
    if ring.crafted and not ring.pct then add("already has a crafted modifier") end
    if ring.fractured and ring.fractured.role ~= "wind" then add("already fractured") end
    if ring.corrupted then add("corrupted") end
    if ring.mirrored then add("mirrored") end
    if ring.rarity ~= "rare" then add("not rare") end
    for _, m in ipairs(ring.suffixes) do
        if m.role == "veiled" or m.id:find("^AbyssMod") then add("desecrated") break end
    end
    return out
end

local function loose(ring)
    local out = {}
    for _, m in ipairs(ring.suffixes) do
        if not m.fractured then out[#out + 1] = m end
    end
    return out
end

function Recipe.score(ring)
    if ring.corrupted or ring.mirrored or ring.rarity == "magic" or ring.fractured and not ring.wind then return 0 end
    if ring.rarity == "normal" then return ring.ilvl >= Recipe.MIN_LEVEL and 0.5 or 0 end
    if ring.mark then return 1.5 end
    return 1 + (ring.wind and 1 or 0) + (ring.pct and 1 or 0) + (ring.regen and ring.regen.tier >= 5 and 1 or 0) + (ring.cooldown and 1 or 0)
end

function Recipe.tuned(ring, flags)
    return ring.quality >= Recipe.FULL or ring.blur and flags.tuned == true
end

local function tune(ring, step)
    return {
        step = step, id = "tune", orb = ID.neural, count = math.max(1, Recipe.FULL - ring.quality), omens = {}, title = "Raise the mana quality to 20%",
        text = step < 6 and "The next omen burns this quality to pull the new modifier towards mana." or "The exalt used it up. This brings every mana modifier back to full strength.",
        button = "Use Neural Catalysts",
    }
end

function Recipe.plan(ring, cfg, flags)
    if not ring.complete then return { step = 1, id = "wait", title = "Reading the ring", text = "One moment.", block = true } end
    if ring.rarity == "normal" and not ring.corrupted and not ring.mirrored then
        return { step = 1, id = "white", title = "Make this ring rare first", text = "It needs at least one suffix for the vial, two are better. Everything after that happens here.", block = true }
    end
    if ring.corrupted or ring.mirrored or ring.rarity ~= "rare" or not ring.identified then
        return { step = 1, id = "dead", title = "This ring cannot be crafted", text = "It is " .. (ring.corrupted and "corrupted" or ring.mirrored and "mirrored" or not ring.identified and "not identified" or "not rare") .. ". Take another one.", block = true, base = true }
    end
    local free = loose(ring)
    if not ring.wind then
        if ring.fractured then
            return { step = 2, id = "spent", title = "No +1 Wind this time", text = "The vial gave: " .. (BLOOD[ring.fractured.id] or ring.fractured.text) .. ". A ring can be reforged only once, so this one is done.", block = true, base = true }
        end
        if ring.mark then
            return { step = 2, id = "reforge", manual = "bench", title = "Reforge it at Varric's bench", text = "Put the ring into the Reforging Bench and press Reforge. Do nothing else with it first, any orb could remove the mark.", button = "Walk to the bench", omens = {} }
        end
        if #ring.suffixes == 0 then return { step = 2, id = "bare", title = "This ring has no suffix", text = "The vial replaces a suffix, so the base needs two of them.", block = true, base = true } end
        local worst = ring.suffixes[1]
        for _, m in ipairs(ring.suffixes) do
            if m.role == "other" then worst = m break end
        end
        local faults = Recipe.base_faults(ring, "own")
        return {
            step = 2, id = "vial", manual = "vial", orb = ID.vial, count = 1, omens = {}, mark = worst, title = "Put the Bloodvial on a suffix",
            text = "Right click the vial, click the ring, then pick: " .. worst.text, button = "Get the vial ready", warn = #faults > 0 and "Careful: " .. table.concat(faults, ", ") or nil,
        }
    end
    local complete = ring.pct and ring.cooldown and ring.regen and ring.regen.tier >= cfg.regen
    if not ring.saves and not flags.nocost and not complete then
        return { step = ring.pct and 4 or 3, id = "nocost", title = "Spell cost efficiency is missing", text = "No orb, essence or bone can add it to a ring. Only rings from the Genesis Tree can have it, so I stop here.", block = true, base = true }
    end
    if not ring.pct then
        if not ring.wind.fractured then return { step = 3, id = "loose", title = "+1 Wind is not locked", text = "The game does not show it as fractured, so the essence could remove it. I will not touch this ring.", block = true } end
        if ring.crafted then return { step = 3, id = "crafted", title = "A crafted modifier is in the way", text = "An item holds only one crafted modifier, and this ring has: " .. ring.crafted.text, block = true, base = true } end
        if #ring.prefixes >= 3 and not ring.regen and not ring.cooldown then
            local all = table.clone(ring.prefixes)
            for _, m in ipairs(free) do all[#all + 1] = m end
            return {
                step = 3, id = "strip", orb = ID.annul, count = 1, omens = {}, removes = all, title = "Free a prefix", text = "The essence needs a free prefix. +1 Wind is locked and the other suffixes have to go anyway, so this works without an omen. It can take a few orbs.",
                button = "Use an Orb of Annulment", warn = (ring.cost or ring.mana) and "The orb picks at random and can take a good prefix" or nil,
            }
        end
        if #ring.prefixes >= 3 then
            return {
                step = 3, id = "room", orb = ID.annul, count = 1, omens = { ID.annul_prefix }, removes = ring.prefixes, title = "Free a prefix", text = "The essence needs a free prefix, and all three are taken. The omen limits the orb to prefixes.", button = "Remove a prefix",
                warn = (ring.cost or ring.mana) and "The orb picks at random and can take a good prefix" or nil,
            }
        end
        if #free == 0 then
            return { step = 3, id = "filler", orb = ID.plain_exalt, count = 1, omens = { ID.add_suffix }, title = "Add a suffix to throw away", text = "The essence has to remove a suffix, and only +1 Wind is left. Any suffix will do, so a normal Exalted Orb is enough.", button = "Add a suffix" }
        end
        return { step = 3, id = "essence", orb = ID.essence, count = 1, omens = { ID.crystal }, removes = free, title = "Lock in % maximum mana", text = "The omen limits the essence to suffixes, and +1 Wind is fractured. Only the leftover can go.", button = "Use the essence" }
    end
    local open_prefix = #ring.prefixes < 3
    if open_prefix and not ring.mana then
        if not Recipe.tuned(ring, flags) then return tune(ring, 3) end
        return { step = 3, id = "fill", orb = ID.exalt, count = 1, omens = { ID.catalysing, ID.add_prefix }, title = "Roll the missing mana prefix", text = "The last free prefix gets a random modifier of level 50 or higher. The quality makes mana more likely, but nothing guarantees it.", button = "Use the Perfect Exalted Orb" }
    end
    if not ring.regen or ring.regen.tier < cfg.regen then
        if #ring.suffixes == 1 then
            if not Recipe.tuned(ring, flags) then return tune(ring, 4) end
            return { step = 4, id = "exalt", orb = ID.exalt, count = 1, omens = open_prefix and { ID.catalysing, ID.add_suffix } or { ID.catalysing }, title = "Roll for mana regeneration", text = "The prefixes are full, so the new modifier is always a suffix. The quality makes mana more likely.", button = "Use the Perfect Exalted Orb" }
        end
        if cfg.method == "annul" and not ring.cooldown and not ring.veiled then
            return {
                step = 4, id = "clear", orb = ID.annul, count = 1, omens = { ID.annul_suffix }, removes = free, title = "Remove the wrong suffix", text = "Then a new exalt rolls with full mana quality again, which a Chaos Orb cannot do.", button = "Remove it",
                warn = #free > 1 and "Two suffixes can go, the orb picks one at random" or nil,
            }
        end
        return {
            step = 4, id = "chaos", orb = ID.chaos, count = 1, omens = { ID.erasure }, removes = free, loop = true, title = "Reroll the wrong suffix", text = "Only suffixes that are not locked can go. +1 Wind and all prefixes stay.",
            button = "Reroll it", warn = open_prefix and "A prefix is free, the new modifier can land there" or #free > 1 and "Two suffixes can go, the orb picks one at random" or nil,
        }
    end
    if not ring.cooldown then
        if ring.veiled then
            return { step = 5, id = "reveal", manual = "well", omens = cfg.echoes and { ID.echoes } or {}, title = "Reveal it at the Well of Souls", text = "Open the Well of Souls and put the ring in. I read the choices and mark the right one.", button = "Reveal" }
        end
        if #ring.suffixes >= 3 then
            local rest = {}
            for _, m in ipairs(free) do
                if m ~= ring.regen then rest[#rest + 1] = m end
            end
            if flags.boned or rest[1] and rest[1].id:find("^AbyssMod") then
                return { step = 5, id = "light", orb = ID.annul, count = 1, omens = { ID.light }, removes = rest, title = "Remove the wrong reveal", text = "Omen of Light lets the orb take only the desecrated modifier. The rest is safe.", button = "Remove it" }
            end
            return { step = 5, id = "annul", orb = ID.annul, count = 1, omens = { ID.annul_suffix }, removes = free, title = "Make room for cooldown", text = "One suffix has to go, and nothing can tell the two apart.", button = "Remove a suffix", warn = "50% chance to lose the mana regeneration instead" }
        end
        return { step = 5, id = "bone", orb = ID.bone, count = 1, omens = open_prefix and { ID.kurgal, ID.bone_suffix } or { ID.kurgal }, title = "Desecrate the last suffix", text = "One of Kurgal's six ring suffixes is guaranteed among the choices. Cooldown Recovery is one of them.", button = "Use the Ancient Collarbone" }
    end
    if not Recipe.tuned(ring, flags) then return tune(ring, 6) end
    local sum, n = 0, 0
    for _, list in ipairs({ ring.prefixes, ring.suffixes }) do
        for _, m in ipairs(list) do
            local r = Recipe.roll(m)
            if r then sum, n = sum + r, n + 1 end
        end
    end
    local pct = n > 0 and math.floor(sum / n * 100 + 0.5) or 100
    return { step = 7, id = "done", done = true, roll = pct, orb = ID.divine, count = 1, omens = {}, title = "Your ring is finished", text = "The rolls are at " .. pct .. "% of their maximum. A Divine Orb rerolls all of them at once, better or worse.", button = "Reroll the values", warn = "Every value is rolled again, good ones too" }
end

function Recipe.needs(plan)
    local out = {}
    if not plan or plan.block then return out end
    for _, id in ipairs(plan.omens or {}) do out[#out + 1] = { id = id, n = 1 } end
    if plan.orb and not plan.done then out[#out + 1] = { id = plan.orb, n = plan.count } end
    return out
end

function Recipe.rest(ring, cfg, flags)
    local out, at = {}, {}
    local function add(id, n)
        if at[id] then
            out[at[id]].n += n
        else
            out[#out + 1] = { id = id, n = n }
            at[id] = #out
        end
    end
    local r = ring or { quality = 0, suffixes = {}, prefixes = {} }
    if r.fractured and not r.wind then r = { quality = 0, suffixes = {}, prefixes = {} } end
    if not r.wind and not r.mark then add(ID.vial, 1) end
    if not r.pct then
        add(ID.crystal, 1)
        add(ID.essence, 1)
    end
    local fill = not r.mana and (r.pct and #r.prefixes < 3 or not r.pct and #r.prefixes == 1)
    if fill then
        add(ID.neural, Recipe.FULL - (ring and Recipe.tuned(r, flags) and Recipe.FULL or r.quality))
        add(ID.catalysing, 1)
        add(ID.add_prefix, 1)
        add(ID.exalt, 1)
    end
    local regen = r.regen and r.regen.tier >= cfg.regen and r.pct
    if not regen then
        if r.pct and #r.suffixes > 1 and cfg.method ~= "annul" then
            add(ID.erasure, 1)
            add(ID.chaos, 1)
        else
            add(ID.neural, Recipe.FULL - (not fill and (ring and Recipe.tuned(r, flags) and Recipe.FULL or r.quality) or 0))
            add(ID.catalysing, 1)
            add(ID.exalt, 1)
        end
    end
    if not r.cooldown then
        if not r.veiled then
            add(ID.kurgal, 1)
            add(ID.bone, 1)
        end
        if cfg.echoes then add(ID.echoes, 1) end
    end
    local left = regen and (Recipe.tuned(r, flags) and Recipe.FULL or r.quality) or 0
    if left < Recipe.FULL then add(ID.neural, Recipe.FULL - left) end
    for i = #out, 1, -1 do
        if out[i].n < 1 then table.remove(out, i) end
    end
    return out
end

return Recipe
