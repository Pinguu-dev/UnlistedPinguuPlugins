local Store = require("bot.store")

local K = { NAME = "Head of the King", AREA = "MapUberBoss_Ritual", HEAD = "Metadata/Items/Currency/Ritual/RitualPinnacleKey" }

K.DEFAULTS = {
    tiers = "15-16",
    corrupt = true,
    exalt = true,
    min_pack_size = 0,
    faith = true,
    tablet_must = false,
    tablet_own = false,
    tablet_slots = {
        { enabled = true, take = "unique", unique = "Freedom of Faith", contains = "", type = "Ritual", blacklist = "", optional = true, roll = false, regal = "off" },
        {
            enabled = true, contains = "", type = "Ritual", blacklist = "", optional = true, roll = false, regal = "off",
            wish = "towerritualrerollcostincrease, towerritualdefercostincrease, towerritualomenchance, towerritualtributeincrease, towerritualadditionalreroll",
        },
        {
            enabled = true, contains = "", type = "Ritual", blacklist = "", optional = true, roll = false, regal = "off",
            wish = "towerritualdefercostincrease, towerritualomenchance, towerritualtributeincrease, towerritualadditionalreroll, towerritualrerollcostincrease",
        },
        {
            enabled = true, contains = "", type = "Ritual", blacklist = "", optional = true, roll = false, regal = "off",
            wish = "towerritualtributeincrease, towerritualadditionalreroll, towerritualomenchance, towerritualdefercostincrease, towerritualrerollcostincrease",
        },
    },
    boss_first = true,
    boss_minutes = 10,
    minutes = 25,
    omens_first = true,
    save_up = true,
    offer_king = true,
    only_path = false,
    rite_tribute = true,
    rite_cost = true,
    rite_free = false,
    rite_favours = false,
    rite_packs = false,
    rite_any = false,
    rite_review = false,
    rite_auto = true,
    rite_tabs = "",
    rite_best = true,
    rite_scan_tries = 60,
    rite_map_worth = 1,
    rite_choice = "Fixed bonuses",
    rite_min_value = 3,
    rite_low = "Ritual maps, then look again",
    rite_low_maps = 5,
}

K.VALUE, K.FIXED = "Most valuable", "Fixed bonuses"
K.LOW_MAPS, K.LOW_BEST, K.LOW_STOP = "Ritual maps, then look again", "Take the best one anyway", "Stop the bot"

Store.register("modules.king", K.DEFAULTS)

K.WEIGHTS = {
    RitualRiteOtherMapsIncreasedTribute = 100,
    RitualRiteOtherMapsRerollCost = 90,
    RitualRiteOtherMapsFreeRerolls = 80,
    RitualRiteOtherMapsRewardsAmount = 70,
    RitualRiteOtherMapsAdditionalRerolls = 60,
    RitualRiteOtherMapsAdditionalPacks = 50,
}

local LINE_MS, RETRY_MS, UNREAD_MS = 5000, 500, 10000
local EMPTY_MS = 3000
local MAX_TRIES = 3

local line = { at = -math.huge, nodes = {}, wait = LINE_MS }

function K.settings()
    return Store.module("king")
end

function K.active()
    return Store.module("device").strategy == K.NAME and Store.cfg().strategy ~= "Story"
end

function K.auto()
    return K.active() and K.settings().rite_auto ~= false
end

local rest = 0

function K.by_value()
    return K.settings().rite_choice == K.VALUE
end

function K.rest(maps)
    rest = math.max(0, math.floor(tonumber(maps) or 0))
end

function K.resting()
    return rest > 0, rest
end

function K.map_done()
    rest = math.max(0, rest - 1)
end

function K.attaches()
    return K.auto() and rest == 0
end

function K.keeps(row)
    return row.id == K.HEAD and K.auto()
end

function K.kills_boss(clearing)
    return clearing.kill_bosses ~= false or K.active() and K.settings().boss_first == true
end

function K.line(now)
    line.first = line.first or now
    if now - line.at >= line.wait then
        line.at, line.wait = now, RETRY_MS
        local r, why = core.endgame.get_ritual_line()
        if type(r) == "table" and type(r.nodes) == "table" then
            line.nodes, line.read, line.wait = r.nodes, true, LINE_MS
        elseif not line.told then
            line.told = true
            core.log("Bot: the path of the Head of the King is not readable: " .. tostring(why))
        end
    end
    return line.nodes, line.read == true or now - line.first > UNREAD_MS
end

local tries = {}

function K.reread()
    line.at, line.empty, tries = -math.huge, nil, {}
end

function K.known()
    return line.read == true
end

function K.tried(node)
    local key = node.x .. "," .. node.y
    tries[key] = (tries[key] or 0) + 1
end

function K.again(node)
    return (tries[node.x .. "," .. node.y] or 0) < MAX_TRIES
end

function K.over(now)
    local nodes, ready = K.line(now)
    if #nodes > 0 or not line.read then
        line.empty = nil
        return not ready and "wait" or false
    end
    if not line.empty then
        line.at, line.empty = -math.huge, now
    end
    if now - line.empty < EMPTY_MS then return "wait" end
    tries = {}
    return true
end

local MAP_KEY = "king_map"

function K.note_map(node, later)
    local old = core.storage.get(MAP_KEY)
    if type(old) == "table" and old.x == node.x and old.y == node.y and old.later == later then return end
    core.storage.set(MAP_KEY, { x = node.x, y = node.y, later = later })
end

function K.later(now)
    local nodes = K.line(now)
    if not line.read then return nil end
    local ok, cur = pcall(core.endgame.get_current_node)
    cur = ok and type(cur) == "table" and cur or nil
    local others = 0
    for _, n in ipairs(nodes) do
        if not (cur and n.x == cur.x and n.y == cur.y) then others += 1 end
    end
    local map = core.storage.get(MAP_KEY)
    if type(map) ~= "table" then return others end
    if cur and map.x == cur.x and map.y == cur.y then return map.later end
    return cur and others or math.max(others, map.later or 0)
end

function K.saving(now)
    if not K.active() or K.settings().save_up ~= true then return false end
    local later = K.later(now)
    return later == nil or later > 0, later
end

function K.weight(node)
    local best = 0
    for _, m in ipairs(node.mods or {}) do best = math.max(best, K.WEIGHTS[m.id] or 0) end
    return best
end

local function device(s)
    return {
        specs = {
            {
                name = K.NAME, tiers = s.tiers, rarity = "rare", required = "", blacklist = "", preroll = true, exalt = s.exalt == true, exalt_max = 6,
                vaal = s.corrupt == true, omen_rolling = false, omens = "", prefer = "pack_size", min_pack_size = s.min_pack_size,
            },
        },
        ritual_tablets = false,
    }
end

local function ritual(s)
    return {
        enabled = true, explore = true, reroll = true, defer = true, optimized_defer = true, use_prices = true, use_loot_rules = true,
        only_buy_after_rerolls = false, reroll_after = "Loot Rules", defer_filter = "All", king = s.offer_king == true, omens_first = s.omens_first == true,
    }
end

local PRESETS = { device = device, ritual = ritual }
local overlays = {}

function K.mcfg(id)
    local own = Store.module(id)
    local preset = PRESETS[id]
    if not preset or not K.active() then return own end
    local o = overlays[id]
    if not o or o.changes ~= Store.changes or o.own ~= own then
        o = { changes = Store.changes, own = own, view = setmetatable(preset(K.settings()), { __index = own }) }
        overlays[id] = o
    end
    return o.view
end

return K
