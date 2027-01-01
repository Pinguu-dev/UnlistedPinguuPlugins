local Data = require("bot.leveldata")
local Store = require("bot.store")
local Tree = require("bot.passivetree")

local L = { TOWN_REASON = "new gear is waiting in the stash" }

local GEM_SLOTS = 9
local CONFIRM_MS = 2500
local TRIES = 3
local BLOCK_MS = 300000
local PASSIVE_MS = 600
local PLAN_MS = 700
local SAFE_CELLS = 70
local NO_STASH_MS = 8000
local STASH_MS = 90000
local ARRIVE_MS = 3000
local ROWS_MS = 1500
local BUSY_MS, IDLE_MS = 250, 1000
local LEARN_MS = 10000
local CLASS_MS = 1000
local IMPORT_KEY, INDEX_KEY = "leveling_builds", "leveling_stash"
local TWO_HANDED = { ["Two Hand Sword"] = true, ["Two Hand Axe"] = true, ["Two Hand Mace"] = true, Staff = true, Warstaff = true, Bow = true, Crossbow = true }
local PARTNER = { Weapon1 = "Offhand1", Weapon2 = "Offhand2" }
local ATTRIBUTES = { "strength", "dexterity", "intelligence" }
local SHORT = { strength = "str", dexterity = "dex", intelligence = "int" }
local WORDS = { strength = "Strength", dexterity = "Dexterity", intelligence = "Intelligence" }
local UNCUT = { skill = "Metadata/Items/Gems/SkillGemUncut", spirit = "Metadata/Items/Gems/ReservationGemUncut", support = "Metadata/Items/Gems/SupportGemUncut" }
local ORB = "Metadata/Items/Currency/CurrencyAddSkillGemSocket"
local ORB_NAMES = { [3] = "Lesser Jeweller's Orb", [4] = "Greater Jeweller's Orb" }
L.ATTRIBUTE_CHOICES = { "Automatic", "Strength", "Dexterity", "Intelligence" }
L.SLOTS = {
    { id = "Weapon1", name = "Weapon, set 1" }, { id = "Offhand1", name = "Off hand, set 1" },
    { id = "Weapon2", name = "Weapon, set 2" }, { id = "Offhand2", name = "Off hand, set 2" },
    { id = "Helm1", name = "Helmet" }, { id = "BodyArmour1", name = "Body armour" }, { id = "Gloves1", name = "Gloves" },
    { id = "Boots1", name = "Boots" }, { id = "Belt1", name = "Belt" }, { id = "Amulet1", name = "Amulet" },
    { id = "Ring1", name = "Left ring" }, { id = "Ring2", name = "Right ring" },
    { id = "Flask1:0", name = "Life flask", x = 0 }, { id = "Flask1:1", name = "Mana flask", x = 1 },
    { id = "Charm1:0", name = "Charm 1", x = 2, charm = 1 }, { id = "Charm1:1", name = "Charm 2", x = 3, charm = 2 }, { id = "Charm1:2", name = "Charm 3", x = 4, charm = 3 },
}
local BELT = {}
for _, s in ipairs(L.SLOTS) do
    if s.x then BELT[s.id] = s.x end
end
L.DEFAULTS = {
    guide = false, guide_name = Data[1].name, guide_passives = true, guide_gear = true, guide_gems = true,
    guide_stash = true, guide_tabs = "", guide_fetch = true, guide_orbs = true, guide_attribute = "Automatic", guide_skip = {}, guide_tree = {},
}

local imported = nil
local infos = setmetatable({}, { __mode = "k" })
local index = nil
local run = nil
local view = { at = -math.huge }
local told = {}
local mine = { at = -math.huge, class = nil }

local function fresh()
    return { blocked = {}, tries = {}, refused = {}, wait = nil, plan_at = -math.huge, passive_at = -math.huge, safe_at = -math.huge, area = nil, visit = nil, town_level = nil }
end
run = fresh()

local function cfg()
    return Store.module("story")
end

local function log_once(key, text)
    if told[key] == text then return end
    told[key] = text
    core.log("Bot: guide: " .. text)
end

local function builds()
    if not imported then
        local ok, saved = pcall(core.storage.get, IMPORT_KEY)
        imported = ok and type(saved) == "table" and saved or {}
    end
    return imported
end

function L.names()
    local out = {}
    for _, g in ipairs(Data) do out[#out + 1] = g.name end
    for _, g in ipairs(builds()) do out[#out + 1] = g.name end
    return out
end

local function my_class()
    local now = core.get_update_time()
    if now - mine.at >= CLASS_MS or now < mine.at then
        local ok, c = pcall(core.passives.get_class)
        mine.at, mine.class = now, ok and type(c) == "table" and c.class or nil
    end
    return mine.class
end

local function for_class(named)
    local class = my_class()
    if not class or named.class == class then return named end
    for _, g in ipairs(Data) do
        if g.class == class then return g end
    end
    if Tree.same_start(class, named.class) then return named end
    for _, g in ipairs(Data) do
        if Tree.same_start(class, g.class) then return g end
    end
    return named
end

function L.guide()
    local c = cfg()
    for _, g in ipairs(builds()) do
        if g.name == c.guide_name then return g end
    end
    local named = Data[1]
    for _, g in ipairs(Data) do
        if g.name == c.guide_name then named = g end
    end
    return c.guide_picked and named or for_class(named)
end

function L.choose(name)
    local c = cfg()
    c.guide_name, c.guide_picked = name, true
    L.reread()
    Store.touch()
end

function L.is_imported(g)
    return table.find(builds(), g) ~= nil
end

function L.on()
    local c = Store.cfg()
    return c.strategy == "Story" and cfg().guide == true
end

local starts = setmetatable({}, { __mode = "k" })

function L.stage(guide, level)
    local best = nil
    for i, s in ipairs(guide.stages) do
        if level >= (starts[s] or s.from) then best = i end
    end
    return guide.stages[best or 1], best or 1
end

local function quoted(ids)
    local out = {}
    for _, id in ipairs(ids) do out[#out + 1] = "'" .. id:gsub("'", "''") .. "'" end
    return #out > 0 and table.concat(out, ",") or "''"
end

local function rows_of(query)
    local ok, rows = pcall(core.data.sql, query)
    return ok and type(rows) == "table" and rows or {}
end

local function info(guide)
    local i = infos[guide]
    if i then return i end
    local gems, seen = {}, {}
    local function add(list, id)
        if not seen[id] then
            seen[id] = true
            list[#list + 1] = id
        end
    end
    for _, s in ipairs(guide.stages) do
        for _, sk in ipairs(s.skills) do
            add(gems, sk.id)
            for _, sup in ipairs(sk.supports) do add(gems, sup) end
        end
    end
    i = { gem = {}, levels = {} }
    for _, r in ipairs(rows_of("select b.Id as id, b.Name as name, b.HASH32 as hash, s.CraftingLevel as tier, s.ItemExperienceType as xp, s.MinLevelReq as need, s.StrengthRequirementPercent as str, s.DexterityRequirementPercent as dex, s.IntelligenceRequirementPercent as int, "
        .. "(select a.Id from gd_SkillGems__GemEffects ge join gd_GemEffects g on g._row = ge.value join gd_GrantedEffects e on e._row = g.GrantedEffect join gd_ActiveSkills a on a._row = e.ActiveSkill where ge._row = s._row order by ge.idx limit 1) as skill, "
        .. "(select count(*) from gd_SkillGems__GemEffects ge join gd_GemEffects g on g._row = ge.value join gd_GrantedEffects e on e._row = g.GrantedEffect join gd_ActiveSkills__ActiveSkillTypes t on t._row = e.ActiveSkill join gd_ActiveSkillType y on y._row = t.value where ge._row = s._row and y.Id = 'Persistent') as persistent, "
        .. "(select count(*) from gd_SkillGems__GemEffects ge join gd_GemEffects g on g._row = ge.value join gd_GrantedEffects e on e._row = g.GrantedEffect join gd_ActiveSkills__ActiveSkillTypes t on t._row = e.ActiveSkill join gd_ActiveSkillType y on y._row = t.value where ge._row = s._row and y.Id = 'Minion') as minion "
        .. "from gd_SkillGems s join gd_BaseItemTypes b on b._row = s.BaseItemType where b.Id in (" .. quoted(gems) .. ")")) do
        i.gem[r.id] = { id = r.id, name = r.name, hash = r.hash, tier = r.tier or 1, xp = r.xp, need = r.need or 1, str = r.str or 0, dex = r.dex or 0, int = r.int or 0, skill = r.skill, kind = (r.persistent or 0) > 0 and (r.minion or 0) == 0 and "spirit" or "skill" }
    end
    for _, r in ipairs(rows_of("select ItemExperienceType as xp, ItemCurrentLevel as gem, Level as need from gd_ItemExperiencePerLevel")) do
        i.levels[r.xp] = i.levels[r.xp] or {}
        i.levels[r.xp][r.gem] = r.need
    end
    if next(i.gem) == nil and #gems > 0 then
        log_once("data", "the game data is not readable yet")
        return i
    end
    for _, s in ipairs(guide.stages) do
        local main = nil
        for _, r in ipairs(s.rotation or {}) do
            if #(r.conditions or {}) == 0 then main = r.id end
        end
        for _, sk in ipairs(s.skills) do
            local g = i.gem[sk.id]
            if g and g.skill == main and s.from > 1 then starts[s] = math.max(s.from, g.need) end
        end
    end
    infos[guide] = i
    return i
end

local function gem_need(i, id, tier)
    local g = i.gem[id]
    local by = g and i.levels[g.xp]
    return math.max(g and g.need or 1, by and by[tier] or 1)
end

local function gem_requirement(i, id, tier)
    local g = i.gem[id]
    local level = gem_need(i, id, tier)
    local out = { level = level }
    for _, k in pairs(SHORT) do
        local share = g and g[k] or 0
        local v = share > 0 and math.floor((5 + (level - 3) * 1.7) * (share / 100) ^ 0.9 + 0.5) + 4 or 0
        out[k] = v >= 8 and v or 0
    end
    return out
end
L.gem_requirement = function(guide, id, tier) return gem_requirement(info(guide), id, tier) end

local function uncut_tier(row, kind)
    local id = tostring(row.id or "")
    local base = UNCUT[kind]
    if id:sub(1, #base) ~= base then return nil end
    local tier = id:sub(#base + 1)
    if tier == "Quest" then return 1 end
    return tonumber(tier:match("^Quest(%d+)$") or tier)
end

local known_needs, known_count = {}, 0

local function orb_sockets(row)
    local id = tostring(row.id or "")
    return id:sub(1, #ORB) == ORB and tonumber(id:sub(#ORB + 1)) or nil
end

local function requirement(row, where)
    if row.req then return row.req end
    local key = table.concat({ tostring(row.id), tostring(row.unique_name), tostring(row.item_id), where == "stash" and tostring(row.record) or "main" }, "|")
    local known = known_needs[key]
    if known then return known end
    local opts = { inventory = where == "stash" and { stash_tab = row.record } or "main" }
    local ok, r = pcall(core.inventory.get_item_requirements, row, opts)
    if ok and type(r) == "table" then
        if known_count > 500 then known_needs, known_count = {}, 0 end
        known_needs[key], known_count = r, known_count + 1
        return r
    end
    return { level = row.required_level or 0, str = 0, dex = 0, int = 0 }
end

local function stats_of(me)
    local out = { level = me:get_level() or 1 }
    for _, a in ipairs(ATTRIBUTES) do
        local ok, v = pcall(me.get_stat, me, a)
        out[SHORT[a]] = ok and tonumber(v) or 0
    end
    return out
end
L.stats_of = stats_of

local function missing(req, stats)
    if (req.level or 0) > stats.level then return "level " .. req.level end
    for _, a in ipairs(ATTRIBUTES) do
        local k = SHORT[a]
        if (req[k] or 0) > stats[k] then return (req[k] - stats[k]) .. " more " .. WORDS[a] end
    end
    return nil
end

local function worn(slot)
    local x = BELT[slot]
    local rows = core.inventory.get_items(x and "flasks" or slot)
    if type(rows) ~= "table" then return nil end
    if not x then return rows[1] end
    for _, row in ipairs(rows) do
        if row.x == x then return row end
    end
    return nil
end

local function plain(text)
    local s = tostring(text):lower():gsub("%[([^%]|]*)|([^%]]*)%]", "%2"):gsub("[%[%]]", "")
    return (s:gsub("[%+%-]?%d[%d%.]*", "#"):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end
L.plain = plain

local lines_of = setmetatable({}, { __mode = "k" })

local function lines(row)
    if row.lines then return row.lines end
    local out = lines_of[row]
    if out then return out end
    out = {}
    for _, m in ipairs(row.mods or {}) do
        if not m.implicit then
            local ok, text = pcall(core.data.mod_text, m.id, m.values)
            for _, l in ipairs(ok and type(text) == "table" and text or {}) do out[#out + 1] = plain(l) end
        end
    end
    lines_of[row] = out
    return out
end

local function score_of(g, row)
    if g.class then
        if row.class ~= g.class or row.rarity == "unique" then return nil end
        return row.required_level or 0
    end
    if not g.base then return row.unique_name == g.name and 1 or nil end
    if row.name ~= g.base or row.rarity == "unique" then return nil end
    local have, n = lines(row), 0
    for _, m in ipairs(g.mods or {}) do
        if table.find(have, plain(m)) then n += 1 end
    end
    return n >= (g.least or 0) and n or nil
end

local function charm_elsewhere(slot, name)
    for _, s in ipairs(L.SLOTS) do
        if s.charm and s.id ~= slot then
            local row = worn(s.id)
            if row and row.name == name then return true end
        end
    end
    return false
end

local function wanted_by(guide, row)
    for _, g in ipairs(guide.gear) do
        if score_of(g, row) then return true end
    end
    return false
end

function L.plan_gear(guide, stats, bag, stash)
    local skip = cfg().guide_skip or {}
    local ops, notes, used = {}, {}, {}
    local two = {}
    for _, slot in ipairs(L.SLOTS) do
        local note = { slot = slot.id, name = slot.name }
        notes[#notes + 1] = note
        local now = worn(slot.id)
        note.worn = now and (now.unique_name or now.name) or nil
        local blocked = false
        for main, off in pairs(PARTNER) do
            if off == slot.id and two[main] then blocked = true end
        end
        if blocked then
            note.state = "empty"
        elseif slot.charm and slot.charm > (core.charms.get_slot_count() or 0) then
            note.state = "locked"
        else
            for k = #guide.gear, 1, -1 do
                local g = guide.gear[k]
                if g.slot == slot.id and not skip[g.slot .. ":" .. g.name] then
                    if g.from > stats.level then
                        note.next, note.next_level = g.name, g.from
                    else
                        note.want = note.want or g.name
                        local found = nil
                        local best = now and score_of(g, now)
                        local mine = best ~= nil
                        local double = slot.charm and charm_elsewhere(slot.id, g.name)
                        for _, pool in ipairs({ { "bag", bag }, { "stash", stash } }) do
                            for _, row in ipairs(pool[2] or {}) do
                                local score = not used[row] and not double and score_of(g, row)
                                if score and (best == nil or score > best) then
                                    local why = missing(requirement(row, pool[1]), stats)
                                    if why then
                                        note.why = note.why or ((g.class and row.name or g.name) .. " needs " .. why)
                                        if g.name == note.want then note.waits = note.waits or "wait_" .. pool[1] end
                                    else
                                        best = score
                                        found = { kind = "equip", slot = slot.id, row = row, where = pool[1], name = g.class and row.name or g.name }
                                    end
                                end
                            end
                        end
                        if found then
                            used[found.row] = true
                            two[slot.id] = TWO_HANDED[found.row.class]
                            found.two = two[slot.id]
                            note.state = found.where
                            ops[#ops + 1] = found
                            break
                        end
                        if mine then
                            note.state = "worn"
                            two[slot.id] = TWO_HANDED[now.class]
                            break
                        end
                    end
                end
            end
            note.state = note.state or note.waits or (note.want and "missing" or "later")
        end
    end
    return ops, notes
end

local function has_support(gem, raw, g)
    local tail = g.id:match("SupportGem(.+)$") or g.name
    for _, s in ipairs(gem.supports or {}) do
        if s.name == g.name or s.id == g.id or s.base_id == g.id or type(s.id) == "string" and s.id:find(tail, 1, true) == 1 then return true end
    end
    for _, s in ipairs(raw and raw.gems or {}) do
        if type(s) == "table" and (s.id == g.id or s.name == g.name) then return true end
    end
    return false
end

local function placed_gems()
    local gems, why = core.gems.get_skills()
    if type(gems) ~= "table" then return nil, why end
    local raw = {}
    for _, row in ipairs(core.inventory.get_items("SkillSlots1") or {}) do raw[row.item_id] = row end
    return gems, raw
end

function L.plan_gems(guide, stats, bag, stash, gems, raw)
    local i, level = info(guide), stats.level
    local stage, at = L.stage(guide, level)
    local ops, notes, left = {}, {}, {}
    local function take(match, better)
        for _, pool in ipairs({ { "bag", bag }, { "stash", stash } }) do
            local best, score = nil, nil
            for _, row in ipairs(pool[2] or {}) do
                local v = (left[row] or row.stack or 1) > 0 and match(row) or nil
                if v and (score == nil or better(v, score)) then best, score = row, v end
            end
            if best then return best, pool[1], score end
        end
        return nil
    end
    local function reserve(row) left[row] = (left[row] or row.stack or 1) - 1 end
    local function lacks(id, tier) return missing(gem_requirement(i, id, tier), stats) end
    local function waiting(note, g, above)
        local tier, why = nil, nil
        for _, pool in ipairs({ bag, stash or {} }) do
            for _, r in ipairs(pool) do
                local t = uncut_tier(r, g.kind)
                if t and t > above and t >= g.tier and (not tier or t < tier) then
                    local w = lacks(g.id, t)
                    if w then tier, why = t, w end
                end
            end
        end
        if tier then note.why = "The uncut gem of level " .. tier .. " needs " .. why end
    end
    local function high(a, b) return a > b end
    local function low(a, b) return a < b end
    local by_id, wanted = {}, {}
    for _, g in ipairs(gems) do by_id[g.base_id or ""] = g end
    local before = at > 1 and starts[stage] and guide.stages[at - 1]
    if before then
        local missing_one = false
        for _, sk in ipairs(stage.skills) do
            local g = i.gem[sk.id]
            if g and level >= math.max(sk.from, g.need) and not by_id[sk.id] then missing_one = true end
        end
        for _, sk in ipairs(missing_one and before.skills or {}) do wanted[sk.id] = #gems < 9 or nil end
    end
    for _, sk in ipairs(stage.skills) do
        local g = i.gem[sk.id]
        if g then
            wanted[sk.id] = true
            local note = { id = sk.id, name = g.name, from = math.max(sk.from, g.need), supports = {} }
            notes[#notes + 1] = note
            local have = by_id[sk.id]
            note.level = have and have.level or nil
            if level < note.from then
                note.state = "later"
            elseif not have then
                note.state = "missing"
                local row, where = take(function(r) return r.id == sk.id and not lacks(sk.id, r.gem_level or 1) and (r.gem_level or 1) or nil end, high)
                if row then
                    ops[#ops + 1] = { kind = "gem", row = row, where = where, gem = g, name = g.name }
                else
                    row, where = take(function(r)
                        local t = uncut_tier(r, g.kind)
                        return t and t >= g.tier and not lacks(sk.id, t) and t or nil
                    end, high)
                    if row then ops[#ops + 1] = { kind = "cut", row = row, where = where, gem = g, name = g.name } end
                end
                if row then
                    reserve(row)
                    note.state = where
                else
                    waiting(note, g, 0)
                end
            else
                note.state = "placed"
                local free = {}
                if have.support_sockets_known then
                    for _, s in ipairs(have.support_sockets or {}) do
                        if not s.occupied then free[#free + 1] = s.socket end
                    end
                end
                local waiting_supports, promised = 0, {}
                local function spare(r) return (left[r] or r.stack or 1) - (promised[r] or 0) > 0 end
                for _, sid in ipairs(sk.supports) do
                    local sg = i.gem[sid]
                    if sg then
                        local sn = { name = sg.name, state = "missing" }
                        note.supports[#note.supports + 1] = sn
                        if has_support(have, raw[have.item_id], sg) then
                            sn.state = "placed"
                        elseif #free == 0 then
                            sn.state = "no socket"
                            local r = take(function(x) return x.id == sid and spare(x) and 1 or nil end, high)
                            if not r then
                                r = take(function(x)
                                    local t = uncut_tier(x, "support")
                                    return t and t >= sg.tier and spare(x) and t or nil
                                end, low)
                            end
                            if r then
                                promised[r] = (promised[r] or 0) + 1
                                waiting_supports += 1
                            end
                        else
                            local row, where = take(function(r) return r.id == sid and 1 or nil end, high)
                            local kind = "support"
                            if not row then
                                kind = "engrave"
                                row, where = take(function(r)
                                    local t = uncut_tier(r, "support")
                                    return t and t >= sg.tier and t or nil
                                end, low)
                            end
                            if row then
                                reserve(row)
                                sn.state = where
                                ops[#ops + 1] = { kind = kind, row = row, where = where, gem = sg, name = sg.name, into = have, socket = table.remove(free, 1) }
                            end
                        end
                    end
                end
                local total = have.support_sockets_known and #(have.support_sockets or {}) or 0
                if waiting_supports > 0 and total >= 2 and total < 4 and have.corrupted ~= true and cfg().guide_orbs ~= false then
                    local first = total + waiting_supports >= 4 and 4 or 3
                    for _, to in ipairs({ first, first == 4 and 3 or 4 }) do
                        local row, where = nil, nil
                        if to > total then row, where = take(function(r) return orb_sockets(r) == to and 1 or nil end, high) end
                        if row then
                            reserve(row)
                            ops[#ops + 1] = { kind = "orb", row = row, where = where, gem = g, name = ORB_NAMES[to], into = have, sockets = total }
                            break
                        end
                    end
                end
            end
        end
    end
    for _, sk in ipairs(stage.skills) do
        local have, g = by_id[sk.id], i.gem[sk.id]
        if have and g and level >= sk.from and have.corrupted ~= true then
            local row, where = take(function(r)
                local t = uncut_tier(r, g.kind)
                return t and t > (have.level or 1) and not lacks(sk.id, t) and t or nil
            end, high)
            local note = nil
            for _, n in ipairs(notes) do
                if n.id == sk.id then note = n end
            end
            if note and row then note.upgrade = uncut_tier(row, g.kind) elseif note then waiting(note, g, have.level or 1) end
            if row then
                reserve(row)
                ops[#ops + 1] = { kind = "upgrade", row = row, where = where, gem = g, name = g.name, into = have }
            end
        end
    end
    return ops, notes, wanted
end

function L.plan_passives(guide, level, class, allocated, now)
    local _, at = L.stage(guide, level)
    local plan = Tree.plan(guide, at, class)
    if not plan then return nil end
    local g = plan.graph
    local have, done = Tree.owned(g, class, allocated), 0
    for _, id in ipairs(plan.order) do
        if have[id] then done += 1 end
    end
    local function links(id)
        local n = 0
        for other in pairs(g.near[id]) do
            if have[other] or other == plan.start then n += 1 end
        end
        return n
    end
    local next_node, open, goals = nil, 0, {}
    local function resting(id)
        return now ~= nil and (run.blocked["node " .. id] or 0) > now
    end
    for k = at, #guide.stages do
        local p = Tree.plan(guide, k, class)
        for _, id in ipairs(p.order) do
            if not have[id] then
                open += 1
                local missing = Tree.missing(g, id, have)
                for _, needs in ipairs(missing) do
                    if not resting(needs) then goals[needs] = true end
                end
                if #missing == 0 and not resting(id) then
                    goals[id] = true
                    if not next_node and links(id) > 0 then next_node = g.node[id] end
                end
            end
        end
        if next_node or open > 0 and not now then break end
    end
    if not next_node and next(goals) ~= nil then
        local from = table.clone(have)
        from[plan.start] = true
        local way = Tree.path(g, from, goals, true)
        if way and way[1] and not resting(way[1]) then next_node = g.node[way[1]] end
    end
    local spare = nil
    if open > 0 then
        local old = {}
        for id in pairs(Tree.edits(guide, class).drop) do old[#old + 1] = id end
        table.sort(old)
        for k = 1, at - 1 do
            for _, id in ipairs(Tree.plan(guide, k, class).order) do old[#old + 1] = id end
        end
        for _, id in ipairs(old) do
            if have[id] and not plan.place[id] and g.node[id] and links(id) <= 1 then
                spare = g.node[id]
                break
            end
        end
    end
    return { next = next_node, spare = spare, open = open, done = done, total = #plan.order, loose = #plan.loose }
end

local function read_index()
    if not index then
        local ok, saved = pcall(core.storage.get, INDEX_KEY)
        index = ok and type(saved) == "table" and saved or {}
    end
    return index
end

function L.pick_attribute(guide, stats, pools)
    local set = cfg().guide_attribute
    for _, a in ipairs(ATTRIBUTES) do
        if WORDS[a] == set then return a end
    end
    local need = { str = 0, dex = 0, int = 0 }
    local names = {}
    for _, g in ipairs(guide.gear) do
        if g.from <= stats.level + 12 then names[g.name] = true end
    end
    for _, pool in ipairs(pools) do
        for _, row in ipairs(pool[2] or {}) do
            if names[row.unique_name or ""] then
                local r = requirement(row, pool[1])
                if (r.level or 0) <= stats.level + 12 then
                    for k, v in pairs(need) do need[k] = math.max(v, r[k] or 0) end
                end
            end
        end
    end
    local i = info(guide)
    for _, sk in ipairs((L.stage(guide, stats.level)).skills) do
        local g = i.gem[sk.id]
        if g and sk.from <= stats.level then
            for _, pool in ipairs(pools) do
                for _, row in ipairs(pool[2] or {}) do
                    local t = row.id == sk.id and (row.gem_level or 1) or uncut_tier(row, g.kind)
                    local r = t and t >= g.tier and gem_requirement(i, sk.id, t)
                    if r and r.level <= stats.level + 3 then
                        for k, v in pairs(need) do need[k] = math.max(v, r[k]) end
                    end
                end
            end
        end
    end
    local best, gap = "dexterity", 0
    for _, a in ipairs(ATTRIBUTES) do
        local miss = need[SHORT[a]] - stats[SHORT[a]]
        if miss > gap then best, gap = a, miss end
    end
    return best
end

function L.keeps(row)
    if not L.on() then return false end
    local guide = L.guide()
    if wanted_by(guide, row) then
        local me = core.object_manager.get_local_player()
        if not me then return false end
        for _, op in ipairs((L.plan_gear(guide, stats_of(me), { row }, {}))) do
            if op.row == row then return true end
        end
        return false
    end
    if not cfg().guide_gems then return false end
    for _, s in ipairs(guide.stages) do
        for _, sk in ipairs(s.skills) do
            if row.id == sk.id or table.find(sk.supports, row.id) then return true end
        end
    end
    return false
end

local function class_note(guide)
    if not guide.class then return nil end
    local ok, c = pcall(core.passives.get_class)
    if not ok or type(c) ~= "table" or not c.class then return nil end
    if Tree.same_start(c.class, guide.class) then return nil end
    if c.class ~= guide.class then return "This guide is for the " .. guide.class .. ". For your " .. c.class .. " only the start of the passive tree is different" end
    return nil
end

local function signature()
    local parts = {}
    for _, row in ipairs(core.inventory.get_items("main") or {}) do parts[#parts + 1] = tostring(row.item_id) .. ":" .. tostring(row.stack or 1) end
    local cur = core.cursor.get()
    parts[#parts + 1] = "c" .. tostring(cur and cur.empty == false and cur.item and cur.item.id or "-")
    for _, g in ipairs(core.gems.get_skills() or {}) do
        local used = 0
        for _, s in ipairs(g.support_sockets or {}) do
            if s.occupied then used += 1 end
        end
        parts[#parts + 1] = tostring(g.base_id) .. g.level .. "/" .. used
    end
    for _, slot in ipairs(L.SLOTS) do
        local w = worn(slot.id)
        parts[#parts + 1] = w and tostring(w.item_id) .. tostring(w.unique_name or w.name) or "-"
    end
    local p = core.passives.get_points()
    parts[#parts + 1] = "p" .. tostring(p and p.used)
    return table.concat(parts, "|")
end

local function send(ctx, key, text, fn, check)
    if (run.blocked[key] or 0) > ctx.now then return false end
    local before = signature()
    local ok, r, why = pcall(fn, run.tries[key] or 0)
    local failed = not ok and tostring(r) or not r and tostring(why) or nil
    if failed then log_once(key, text .. " refused: " .. failed) end
    run.wait = { key = key, text = text, at = ctx.now, before = before, why = failed, check = check }
    return true
end

local function settle(ctx)
    local w = run.wait
    if not w then return true end
    local done = nil
    if w.check then done = w.check() else done = signature() ~= w.before end
    if done then
        run.wait, run.tries[w.key] = nil, nil
        if w.text ~= "" then ctx.event("guide: " .. w.text) end
        return true
    end
    if ctx.now - w.at < CONFIRM_MS then return false end
    run.wait = nil
    run.tries[w.key] = (run.tries[w.key] or 0) + 1
    if run.tries[w.key] >= TRIES then
        run.tries[w.key] = nil
        run.refused[w.key] = (run.refused[w.key] or 0) + 1
        run.blocked[w.key] = ctx.now + BLOCK_MS * 5 ^ (run.refused[w.key] - 1)
        local what = w.text ~= "" and w.text or w.key
        ctx.event("guide: this did not work: " .. what .. (w.why and " (" .. w.why .. ")" or ""))
        core.log_warning("Bot: guide: " .. what .. " did not work after " .. TRIES .. " tries" .. (w.why and ": " .. w.why or ", the game changed nothing"))
    end
    return true
end

local function safe_here(ctx)
    if ctx.area:is_town() then return true end
    if ctx.now - run.safe_at < 500 then return run.safe end
    run.safe_at, run.safe = ctx.now, true
    for _, e in ipairs(core.object_manager.get_entities({ kind = "monster", max_distance = SAFE_CELLS }) or {}) do
        if e:is_alive() == true and e:is_hostile() == true then
            run.safe = false
            break
        end
    end
    return run.safe
end

local function is_blocked(ctx, key)
    return (run.blocked[key] or 0) > ctx.now
end

local function hand_empty()
    local cur = core.cursor.get()
    return cur ~= nil and cur.empty == true
end

local function has_gem(id)
    for _, row in ipairs(core.inventory.get_items("SkillSlots1") or {}) do
        if row.id == id then return true end
    end
    return false
end

local function free_gem_cell()
    local taken = {}
    for _, row in ipairs(core.inventory.get_items("SkillSlots1") or {}) do taken[row.x or 0] = true end
    for x = 0, GEM_SLOTS - 1 do
        if not taken[x] then return x end
    end
    return nil
end

local function unwanted_gem(wanted)
    for _, row in ipairs(core.inventory.get_items("SkillSlots1") or {}) do
        if not wanted[row.id] then return row end
    end
    return nil
end

local function place_held(ctx, guide, stats, gems, raw)
    local cur = core.cursor.get()
    if not cur or cur.empty ~= false or not cur.item then return nil end
    local held = cur.item
    local i = info(guide)
    local g = i.gem[held.id or ""]
    if not g then return nil end
    local ops = L.plan_gems(guide, stats, { held }, {}, gems, raw)
    for _, op in ipairs(ops) do
        if op.row == held then
            if op.kind == "gem" then
                local cell = free_gem_cell()
                if cell and send(ctx, "place " .. g.id, "socketed " .. g.name, function() return core.inventory.place("SkillSlots1", cell, 0) end, function()
                    run.placed = has_gem(g.id)
                    return run.placed
                end) then return "socketing " .. g.name end
            elseif op.kind == "support" then
                if send(ctx, "socket " .. op.into.base_id .. g.id, "put " .. g.name .. " into " .. tostring(op.into.name), function()
                    return core.inventory.socket_gem("SkillSlots1", op.into.item_id, op.socket)
                end, hand_empty) then return "putting " .. g.name .. " into " .. tostring(op.into.name) end
            end
        end
    end
    return nil
end

local compared = {}

local function compare_requirements(guide)
    local i = info(guide)
    for _, row in ipairs(core.inventory.get_items("SkillSlots1") or {}) do
        local key = tostring(row.id) .. tostring(row.gem_level)
        if (row.gem_level or 1) > 1 and i.gem[row.id] and not compared[key] then
            compared[key] = true
            local ok, r = pcall(core.inventory.get_item_requirements, row, { inventory = "SkillSlots1" })
            local e = gem_requirement(i, row.id, row.gem_level)
            if ok and r and (r.str ~= e.str or r.dex ~= e.dex or r.int ~= e.int) then
                log_once("req " .. row.id, string.format("%s level %d asks for str %s dex %s int %s, expected str %d dex %d int %d", tostring(row.name), row.gem_level,
                    tostring(r.str), tostring(r.dex), tostring(r.int), e.str, e.dex, e.int))
            end
        end
    end
end

local function orb_key(op) return "orb " .. op.into.base_id .. tostring(op.row.id) end

local function use_orb(ctx, op)
    return send(ctx, orb_key(op), "used a " .. op.name .. " on " .. tostring(op.into.name), function()
        for _, target in ipairs(core.inventory.get_items("SkillSlots1") or {}) do
            if target.item_id == op.into.item_id then
                return core.inventory.apply(op.where == "stash" and { stash_tab = op.row.record } or "main", op.where == "stash" and op.row.item_id or op.row, "SkillSlots1", target)
            end
        end
        return nil, "the gem is not there"
    end, function()
        for _, g in ipairs(core.gems.get_skills() or {}) do
            if g.item_id == op.into.item_id then return #(g.support_sockets or {}) > op.sockets end
        end
        return false
    end) and "opening a support socket in " .. tostring(op.into.name)
end

local function do_gem(ctx, op, wanted)
    local g, row = op.gem, op.row
    if op.kind == "orb" then return use_orb(ctx, op) end
    if op.kind == "cut" or op.kind == "gem" then
        if not free_gem_cell() then
            local old = unwanted_gem(wanted)
            if not old then return nil end
            return send(ctx, "remove " .. tostring(old.id), "took out " .. tostring(old.name), function() return core.inventory.lift("SkillSlots1", old) end) and "making room for " .. g.name
        end
    end
    if op.kind == "gem" then
        if is_blocked(ctx, "place " .. g.id) then return nil end
        return send(ctx, "gem " .. g.id, "", function(try)
            if try % 2 == 1 then return core.inventory.transfer("main", row, "skill_slots") end
            return core.inventory.lift("main", row)
        end) and "picking up " .. g.name
    elseif op.kind == "cut" then
        return send(ctx, "cut " .. g.id, "cut " .. g.name, function() return core.gems.cut_skill(row, g.hash) end) and "cutting " .. g.name
    elseif op.kind == "upgrade" then
        return send(ctx, "upgrade " .. g.id .. tostring(row.id), "levelled " .. g.name, function()
            for _, target in ipairs(core.inventory.get_items("SkillSlots1") or {}) do
                if target.item_id == op.into.item_id then return core.gems.upgrade_gem(row, target) end
            end
            return nil, "the gem is not there"
        end) and "levelling " .. g.name
    elseif op.kind == "support" then
        if is_blocked(ctx, "socket " .. op.into.base_id .. g.id) then return nil end
        return send(ctx, "support " .. op.into.base_id .. g.id, "", function() return core.inventory.lift("main", row) end) and "picking up " .. g.name
    elseif op.kind == "engrave" then
        return send(ctx, "engrave " .. op.into.base_id .. g.id, "cut " .. g.name .. " for " .. tostring(op.into.name), function(try)
            return core.gems.engrave_support(row, g.hash, try % 2 == 1 and { target_skill_slot = op.into.slot_index } or nil)
        end) and "cutting " .. g.name
    end
    return nil
end

local function do_equip(ctx, op)
    local off = op.two and PARTNER[op.slot]
    local other = off and worn(off)
    if is_blocked(ctx, "equip " .. op.slot .. op.name) then return nil end
    if other then
        return send(ctx, "off " .. off, "took off " .. tostring(other.unique_name or other.name), function() return core.inventory.lift(off, other) end) and "making room for " .. op.name
    end
    run.dress = { slot = op.slot, name = op.name, id = op.row.id, unique_name = op.row.unique_name }
    return send(ctx, "lift " .. op.slot .. op.name, "", function() return core.inventory.lift("main", op.row) end, function() return not hand_empty() end) and "putting on " .. op.name
end

local function put_on(ctx)
    local d = run.dress
    if not d then return nil end
    local cur = core.cursor.get()
    local held = cur and cur.empty == false and cur.item
    if not held or held.id ~= d.id or held.unique_name ~= d.unique_name then
        run.dress = nil
        return nil
    end
    local before = worn(d.slot)
    local sent = send(ctx, "equip " .. d.slot .. d.name, "put on " .. d.name, function()
        if BELT[d.slot] then return core.inventory.place("flasks", BELT[d.slot], 0) end
        return core.inventory.place(d.slot, 0, 0)
    end, function()
        local now = worn(d.slot)
        if not now or now.id ~= d.id or now.unique_name ~= d.unique_name or before and before.item_id == now.item_id then return false end
        run.dress = nil
        return true
    end)
    if sent then return "putting on " .. d.name end
    run.dress = nil
    return nil
end

local function do_passive(ctx, guide, stats, bag, class)
    if ctx.now - run.passive_at < PASSIVE_MS then return nil end
    run.passive_at = ctx.now
    local points = core.passives.get_points()
    local allocated = core.passives.get_allocated()
    if type(points) ~= "table" or type(allocated) ~= "table" then return nil end
    local plan = L.plan_passives(guide, stats.level, class, allocated, ctx.now)
    if not plan then return nil end
    if (points.left or 0) > 0 then
        local n = plan.next
        if not n then
            if plan.open > 0 then log_once("path", "no passive of the guide is next to one you have") end
            return nil
        end
        local attribute = n.attribute and L.pick_attribute(guide, stats, { { "bag", bag }, { "stash", read_index().rows } }) or nil
        return send(ctx, "node " .. n.id, "learned " .. (attribute and WORDS[attribute] or n.name), function()
            return core.passives.allocate(n.graph, attribute and { attribute = attribute } or nil)
        end) and "learning " .. (attribute and WORDS[attribute] or n.name)
    end
    if plan.spare and (points.refund or 0) > 0 then
        local n = plan.spare
        return send(ctx, "refund " .. n.id, "took back " .. n.name, function() return core.passives.refund(n.graph) end) and "taking back " .. n.name
    end
    return nil
end

local function wished(guide, stats, bag, stash, gems, raw)
    local c, out = cfg(), {}
    if c.guide_gear then
        for _, op in ipairs((L.plan_gear(guide, stats, bag, stash))) do
            if op.where == "stash" then out[#out + 1] = op end
        end
    end
    if c.guide_gems and gems then
        for _, op in ipairs((L.plan_gems(guide, stats, bag, stash, gems, raw))) do
            if op.where == "stash" and not (op.kind == "orb" and (run.blocked[orb_key(op)] or 0) > core.get_update_time()) then out[#out + 1] = op end
        end
    end
    return out
end

local function compact(guide, rows)
    local i, out, piles = info(guide), {}, {}
    for _, row in ipairs(rows) do
        local id = tostring(row.id or "")
        local gear = wanted_by(guide, row)
        local pile = (id:find("GemUncut", 1, true) or orb_sockets(row)) and id .. "|" .. tostring(row.record)
        if pile and piles[pile] then
            piles[pile].stack += row.stack or 1
        elseif gear or i.gem[id] or pile then
            out[#out + 1] = {
                id = row.id, name = row.name, unique_name = row.unique_name, class = row.class, stack = row.stack, gem_level = row.gem_level,
                rarity = row.rarity, required_level = row.required_level, lines = gear and row.rarity ~= "unique" and lines(row) or nil,
                record = row.record, tab_name = row.tab_name, req = gear and requirement(row, "stash") or nil,
            }
            if pile then
                piles[pile] = out[#out]
                out[#out].stack = row.stack or 1
            end
        end
    end
    return out
end

local function attack_missing(guide, stats, bag, stash, gems, raw)
    if not gems or not cfg().guide_gems then return nil end
    local first = select(2, L.plan_gems(guide, stats, bag, stash, gems, raw))[1]
    if not first or first.state ~= "missing" then return nil end
    local i = info(guide)
    local g, top = i.gem[first.id], nil
    for tier = g.tier, 20 do
        if not missing(gem_requirement(i, g.id, tier), stats) then top = tier end
    end
    local text = first.name .. " is missing"
    if not top then return text .. ", your attributes are too low for it" end
    return text .. ", it needs an uncut " .. g.kind .. " gem of level " .. g.tier .. (top > g.tier and " to " .. top or "")
end

local learned_at = -math.huge

local function learn(guide, now)
    if now - learned_at < LEARN_MS then return end
    learned_at = now
    if core.game_ui.is_open("stash") ~= true then return end
    local ok, rows = pcall(core.stash.get_loaded_items, {})
    if not ok or type(rows) ~= "table" or #rows == 0 then return end
    local names, any = {}, false
    for part in (cfg().guide_tabs or ""):gmatch("[^,]+") do
        names[(part:gsub("^%s+", ""):gsub("%s+$", "")):lower()] = true
        any = true
    end
    local fresh_rows, records = {}, {}
    for _, row in ipairs(rows) do
        if row.record ~= nil and orb_sockets(row) then
            fresh_rows[#fresh_rows + 1] = row
            records[row.record] = true
        elseif row.record ~= nil and (not any or names[tostring(row.tab_name):lower()]) then
            records[row.record] = true
            fresh_rows[#fresh_rows + 1] = row
        end
    end
    if #fresh_rows == 0 then return end
    local out = compact(guide, fresh_rows)
    for _, row in ipairs(read_index().rows or {}) do
        if not records[row.record] then out[#out + 1] = row end
    end
    index = { rows = out, at = os.time() }
    pcall(core.storage.set, INDEX_KEY, index)
end

local function chosen_tabs(Stash, all)
    local out, text = {}, cfg().guide_tabs or ""
    for part in text:gmatch("[^,]+") do
        local name = part:gsub("^%s+", ""):gsub("%s+$", "")
        for _, t in ipairs(Stash.find_tabs(all, tonumber(name) or name)) do out[#out + 1] = t end
    end
    if text:gsub("[%s,]", "") ~= "" then return out end
    for _, t in ipairs(all) do
        if not t.is_folder and t.record ~= nil and t.supported ~= false and t.name and t.name ~= "" then out[#out + 1] = t end
    end
    return out
end

local function visit_stash(ctx, guide, stats, bag, gems, raw)
    if core.npc.get_dialog() then return nil end
    local v = run.visit
    if not v then
        v = { since = ctx.now, taken = {}, skip = {} }
        run.visit = v
    end
    if v.done then return nil end
    local function finish(why)
        v.done, run.town_level, run.search = true, stats.level, nil
        if why then ctx.event("guide: " .. why) end
        if core.game_ui.is_open("stash") == true then ctx.act.close_panels(ctx.now) end
        return nil
    end
    if v.tidy then
        if ctx.bot.by_id.stash.need(ctx) and ctx.now - v.since < STASH_MS then return nil end
        v.tidy, v.rows, v.since = false, nil, ctx.now
    end
    if ctx.now - v.since > STASH_MS then return finish("the stash took too long, going on") end
    local open, note = ctx.act.open_stash(ctx)
    if not open then
        if not tostring(note):find("no stash found", 1, true) then
            v.missing = nil
            return note
        end
        v.missing = v.missing or ctx.now
        if ctx.now - v.missing > NO_STASH_MS then return finish("there is no stash here, going on") end
        return note
    end
    local Stash = ctx.bot.by_id.stash
    if not v.read then
        local all = Stash.stash_tabs()
        if not all or #all == 0 then return "reading the stash" end
        local tabs = chosen_tabs(Stash, all)
        if #tabs == 0 then
            if (cfg().guide_tabs or ""):gsub("[%s,]", "") == "" then return "reading the stash" end
            return finish("no stash tab called " .. cfg().guide_tabs)
        end
        v.only_orbs = v.only_orbs or {}
        if cfg().guide_orbs ~= false and Stash.currency_tabs then
            for _, t in ipairs(Stash.currency_tabs(all)) do
                local there = false
                for _, x in ipairs(tabs) do
                    if x.record == t.record then there = true end
                end
                if not there then
                    tabs[#tabs + 1] = t
                    v.only_orbs[t.record] = true
                end
            end
        end
        for _, t in ipairs(tabs) do
            if not v.skip[t.record] then
                local ready, why = Stash.tab_ready(ctx, t, false)
                if ready == false then return why end
                v.skip[t.record] = ready and "read" or "bad"
            end
        end
        v.read = true
    end
    if not v.rows or ctx.now - v.rows_at > ROWS_MS then
        local ok, rows = pcall(core.stash.get_loaded_items, {})
        if not ok or type(rows) ~= "table" then return "reading the stash" end
        v.rows, v.rows_at = rows, ctx.now
    end
    local pool = {}
    for _, row in ipairs(v.rows) do
        if v.skip[row.record] == "read" and not v.taken[tostring(row.record) .. ":" .. tostring(row.item_id)] and (not v.only_orbs[row.record] or orb_sockets(row)) then pool[#pool + 1] = row end
    end
    if v.pending then
        if signature() == v.pending.before and ctx.now - v.pending.at < ARRIVE_MS then return "taking " .. v.pending.name end
        if signature() ~= v.pending.before then ctx.event("guide: took " .. v.pending.name .. " from the stash") end
        v.pending = nil
    end
    local wish = wished(guide, stats, bag, pool, gems, raw)[1]
    if not wish then
        index = { rows = compact(guide, pool), char = ctx.me:get_name(), at = os.time() }
        pcall(core.storage.set, INDEX_KEY, index)
        run.short = attack_missing(guide, stats, bag, pool, gems, raw)
        return finish(run.short and run.short .. ", the stash has none")
    end
    if wish.kind == "orb" then return use_orb(ctx, wish) or "opening a support socket" end
    if not ctx.act.has_room(wish.row.w or 1, wish.row.h or 1) then
        if v.tidy == nil and ctx.bot.by_id.story.clutter() > 0 then
            v.tidy, v.since = true, ctx.now
            ctx.event("guide: making room in the bag for " .. wish.name)
            return nil
        end
        return finish("no room in the bag for " .. wish.name)
    end
    local row = wish.row
    local ready, why = Stash.tab_ready(ctx, { record = row.record, name = row.tab_name or tostring(row.record) }, true)
    if ready == false then return why end
    local key = tostring(row.record) .. ":" .. tostring(row.item_id)
    if ready == nil then
        v.taken[key] = true
        return why
    end
    local before = signature()
    local okW, r, w = pcall(core.stash.withdraw, row, { tab = { record = row.record } })
    v.taken[key] = true
    if not okW or not r then
        log_once("withdraw " .. wish.name, "could not take " .. wish.name .. ": " .. tostring(okW and w or r))
    else
        v.pending = { name = wish.name, before = before, at = ctx.now }
    end
    return "taking " .. wish.name
end

function L.wants_town(ctx)
    local c = cfg()
    if not L.on() or not c.guide_stash or not c.guide_fetch or ctx.area:is_town() then return false end
    local level = ctx.me:get_level() or 1
    if run.town_level == level or run.no_trip == level then return false end
    if run.trip_level == level then return true end
    if ctx.now - run.plan_at < PLAN_MS then return false end
    run.plan_at = ctx.now
    local guide, idx = L.guide(), read_index()
    if not idx.rows or not safe_here(ctx) then return false end
    local gems, raw = placed_gems()
    local stats = stats_of(ctx.me)
    for _, op in ipairs(wished(guide, stats, core.inventory.get_items("main") or {}, idx.rows, gems, gems and raw)) do
        local main = L.stage(guide, level).skills
        local attack = op.kind == "upgrade" and (main[1] and main[1].id == op.gem.id or main[2] and main[2].id == op.gem.id)
        if op.kind ~= "upgrade" or attack then
            run.trip_level = level
            ctx.event("guide: going to town, " .. (attack and "a better gem for " or "") .. op.name .. " is waiting in the stash")
            return true
        end
    end
    local short = run.search and attack_missing(guide, stats, core.inventory.get_items("main") or {}, idx.rows, gems, raw)
    if short then
        run.trip_level = level
        ctx.event("guide: going to town to search the stash: " .. short)
        return true
    end
    return false
end

function L.busy(ctx)
    local c = cfg()
    if not L.on() or not c.guide_stash or not (c.guide_gear or c.guide_gems) then return false end
    return run.town_level ~= ctx.me:get_level()
end

function L.wants_room()
    return run.visit ~= nil and run.visit.tidy == true
end

function L.skip_trip()
    run.no_trip, run.search = run.trip_level, nil
end

local function step(ctx)
    local guide = L.guide()
    local area = ctx.area:get_id()
    if run.area ~= area then
        run.area, run.visit, run.wait = area, nil, nil
        if run.short and ctx.area:is_town() then run.town_level, run.short = nil, nil end
        for key in pairs(run.blocked) do
            if (run.refused[key] or 0) < 2 and key:sub(1, 5) ~= "node " then run.blocked[key] = nil end
        end
    end
    if ctx.pilot and ctx.pilot.ensure_level_rotations then ctx.pilot.ensure_level_rotations(guide) end
    if not settle(ctx) then return run.wait.text ~= "" and run.wait.text or "working on the guide" end
    local dressing = put_on(ctx)
    if dressing then return dressing end
    local c = cfg()
    local stats = stats_of(ctx.me)
    local bag = core.inventory.get_items("main") or {}
    local okC, class = pcall(core.passives.get_class)
    if c.guide_passives and okC and class and class.class == mine.class then
        local note = do_passive(ctx, guide, stats, bag, okC and class and class.class)
        if note then return note end
    end
    if not c.guide_gear and not c.guide_gems or not safe_here(ctx) then return nil end
    local gems, raw = placed_gems()
    if not gems then log_once("gems", "the skill gems are not readable: " .. tostring(raw)) end
    if gems and c.guide_gems then
        compare_requirements(guide)
        local note = place_held(ctx, guide, stats, gems, raw)
        if note then return note end
    end
    local cur = core.cursor.get()
    if cur and cur.empty == false then return nil end
    if c.guide_gear then
        for _, op in ipairs((L.plan_gear(guide, stats, bag, {}))) do
            local note = do_equip(ctx, op)
            if note then return note end
        end
    end
    if gems and c.guide_gems then
        local ops, _, wanted = L.plan_gems(guide, stats, bag, {}, gems, raw)
        for _, op in ipairs(ops) do
            local note = do_gem(ctx, op, wanted)
            if note then return note end
        end
    end
    if run.placed and ctx.area:is_town() and run.town_level == stats.level then
        run.placed = nil
        for _, op in ipairs(wished(guide, stats, bag, read_index().rows or {}, gems, gems and raw)) do
            if op.kind == "support" then run.visit, run.town_level = nil, nil end
        end
    end
    if c.guide_stash and ctx.area:is_town() and run.town_level ~= stats.level then return visit_stash(ctx, guide, stats, bag, gems, raw) end
    return nil
end

function L.wear(ctx, slot, row)
    if run.dress or run.wait then return "putting on " .. tostring(row.name) end
    return do_equip(ctx, { slot = slot, row = row, name = tostring(row.unique_name or row.name) }) or nil
end

function L.fixed(slot, row, level)
    if not L.on() or not cfg().guide_gear then return false end
    local skip = cfg().guide_skip or {}
    for _, g in ipairs(L.guide().gear) do
        if g.slot == slot and not g.class and g.from <= level and not skip[g.slot .. ":" .. g.name] and score_of(g, row) then return true end
    end
    return false
end

function L.step(ctx)
    if not L.on() then
        if not run.dress and not run.wait then return nil end
        if not settle(ctx) then return "putting on " .. (run.dress and run.dress.name or "gear") end
        return put_on(ctx)
    end
    if not Tree.ready() then Tree.load() end
    if run.stepped and ctx.now - run.stepped < (run.note and BUSY_MS or IDLE_MS) then return run.note end
    run.stepped = ctx.now
    run.note = step(ctx) or nil
    return run.note
end

function L.reset()
    run = fresh()
    view.at = -math.huge
end

function L.started()
    L.reread()
    run.trip_level, run.no_trip, run.search = nil, nil, true
end

function L.reread()
    run.town_level, run.visit = nil, nil
    run.blocked, run.tries = {}, {}
end

function L.view(now)
    if now - view.at < 1000 and view.guide == L.guide() then return view end
    local guide = L.guide()
    view = { at = now, guide = guide }
    local me = core.object_manager.get_local_player()
    if not me then return view end
    local stats = stats_of(me)
    view.level = stats.level
    view.stage, view.stage_index = L.stage(guide, stats.level)
    view.class_note = class_note(guide)
    local bag = core.inventory.get_items("main") or {}
    learn(guide, now)
    local rows = read_index().rows
    local _, gear = L.plan_gear(guide, stats, bag, rows)
    view.gear = gear
    local gems, raw = placed_gems()
    if gems then
        local _, notes = L.plan_gems(guide, stats, bag, rows, gems, raw)
        view.gems = notes
    end
    local okC, class = pcall(core.passives.get_class)
    local okA, allocated = pcall(core.passives.get_allocated)
    if okA and type(allocated) == "table" then view.passives = L.plan_passives(guide, stats.level, okC and class and class.class, allocated) end
    local okP, points = pcall(core.passives.get_points)
    view.left = okP and type(points) == "table" and points.left or nil
    view.read_at = read_index().at
    return view
end

function L.import(text)
    if type(text) ~= "string" or text:gsub("%s", "") == "" then return nil, "The clipboard is empty" end
    local ok, b = pcall(core.http.json_decode, text)
    if not ok or type(b) ~= "table" or type(b.passives) ~= "table" and type(b.skills) ~= "table" then return nil, "This is not a .build file. Open the file, copy everything and try again" end
    local title = tostring(b.name or "Imported build")
    local from, to = title:match("(%d+)%s*%-%s*(%d+)")
    from, to = tonumber(from) or 1, tonumber(to) or 100
    local stage = { from = from, to = to, passives = {}, skills = {} }
    local seen = {}
    for _, p in ipairs(b.passives or {}) do
        local id = type(p) == "table" and p.id or p
        if type(id) == "string" and not seen[id] and not id:find("^QuestFlagRewardPassive") then
            seen[id] = true
            stage.passives[#stage.passives + 1] = id
        end
    end
    for _, s in ipairs(b.skills or {}) do
        if type(s) == "table" and type(s.id) == "string" then
            local supports = {}
            for _, x in ipairs(s.support_skills or {}) do
                if type(x) == "table" and type(x.id) == "string" then supports[#supports + 1] = x.id end
            end
            stage.skills[#stage.skills + 1] = { id = s.id, from = type(s.level_interval) == "table" and tonumber(s.level_interval[1]) or 1, supports = supports }
        end
    end
    local source = tostring(b.link or title)
    local guide = nil
    for _, g in ipairs(builds()) do
        if g.source == source then guide = g end
    end
    if not guide then
        local name = source:match("/([%w%-_]+)/?$") or title
        name = name:gsub("[%-_]+", " ")
        if table.find(L.names(), name) then name = name .. " (imported)" end
        guide = { name = name, source = source, author = type(b.author) == "string" and b.author or nil, gear = {}, stages = {} }
        builds()[#builds() + 1] = guide
    end
    for k = #guide.stages, 1, -1 do
        if guide.stages[k].from == from then table.remove(guide.stages, k) end
    end
    guide.stages[#guide.stages + 1] = stage
    table.sort(guide.stages, function(x, y) return x.from < y.from end)
    for k = #guide.gear, 1, -1 do
        if guide.gear[k].stage == from then table.remove(guide.gear, k) end
    end
    for _, s in ipairs(b.inventory_slots or {}) do
        local slot = type(s) == "table" and s.inventory_id
        local since = slot and math.max(from, type(s.level_interval) == "table" and tonumber(s.level_interval[1]) or 1)
        local belt = slot == "Flask1" or slot == "Charm1"
        if belt then slot = slot .. ":" .. tostring(tonumber(s.slot_x) or 0) end
        if slot and s.unique_name then
            guide.gear[#guide.gear + 1] = { slot = slot, name = s.unique_name, from = since, stage = from }
        elseif slot and type(s.additional_text) == "string" then
            local base, mods = nil, {}
            for line in s.additional_text:gmatch("[^\n]+") do
                local mod = line:match("^%s*%d+%.%s+(.+)$")
                if mod then mods[#mods + 1] = mod else base = base or line:match("^%s*(.-)%s*$") end
            end
            if base and base ~= "" then
                local row = { slot = slot, name = base, base = base, from = since, mods = mods, least = belt and 0 or math.ceil(#mods / 2), stage = from }
                guide.gear[#guide.gear + 1] = row
                if slot:find("^Charm1:[12]") then
                    local spare = table.clone(row)
                    spare.slot, spare.spare = "Charm1:0", true
                    guide.gear[#guide.gear + 1] = spare
                end
            end
        end
    end
    for _, f in ipairs({ { "Flask1:0", "LifeFlask", "Best life flask" }, { "Flask1:1", "ManaFlask", "Best mana flask" } }) do
        guide.gear[#guide.gear + 1] = { slot = f[1], name = f[3], class = f[2], from = from, stage = from }
    end
    table.sort(guide.gear, function(x, y)
        if x.from ~= y.from then return x.from < y.from end
        if (x.class ~= nil) ~= (y.class ~= nil) then return x.class ~= nil end
        if (x.spare == true) ~= (y.spare == true) then return x.spare == true end
        return x.slot .. x.name < y.slot .. y.name
    end)
    infos[guide] = nil
    local i = info(guide)
    stage.rotation = {}
    for _, s in ipairs(stage.skills) do
        local g = i.gem[s.id]
        if g and g.skill then stage.rotation[#stage.rotation + 1] = { id = g.skill, name = g.name } end
    end
    core.storage.set(IMPORT_KEY, builds())
    cfg().guide_name = guide.name
    Store.touch()
    view.at = -math.huge
    return guide, "Level " .. from .. " to " .. to
end

function L.remove(guide)
    local k = table.find(builds(), guide)
    if not k then return end
    table.remove(builds(), k)
    core.storage.set(IMPORT_KEY, builds())
    cfg().guide_name, cfg().guide_picked = Data[1].name, nil
    Store.touch()
    view.at = -math.huge
end

return L
