local M = require("model")
local E = require("engine")
local R = require("report")

local T = { registered = 0, used_at = nil }

local function tool(def)
    local run = def.run
    def.run = function(args)
        T.used_at = core.get_update_time()
        return run(args or {})
    end
    local ok, why = M.call(core.mcp.tool, def)
    if ok then T.registered = T.registered + 1 else T.error = tostring(why) end
end

local function focus_of(text)
    if text == "damage" then return 2 end
    if text == "defence" then return 3 end
    return 1
end

function T.register()
    tool({
        name = "build_report",
        description = "The player's live Path of Exile 2 build as text: stats, problems, items with the value of every mod, skills, passive tree and calculated upgrades. Call it first for any question about the build. When it says nothing is calculated yet, call build_analyse and read section upgrades afterwards.",
        params = {
            section = { type = "string", optional = true, description = "One of stats, problems, items, skills, passives, upgrades. Leave it out for everything." },
            focus = { type = "string", optional = true, description = "balanced (default), damage or defence: how upgrades are ranked" },
        },
        run = function(args)
            local focus = focus_of(args.focus)
            local text, why
            if args.section and args.section ~= "" then text, why = R.section(args.section, focus) else text, why = R.build(focus) end
            return text, why
        end,
    })
    tool({
        name = "build_analyse",
        description = "Runs the calculations with Path of Building in the background and tells how far they are. Call it again until busy is false, then read build_report section upgrades.",
        params = { kinds = { type = "array", optional = true, description = "Any of worn (value of each worn mod), wishes (best new mods per slot), tree (passives in reach), owned (inventory and loaded stash tabs), market (listings of the trade search open in game). Leave it out to only read the progress." } },
        run = function(args)
            local kinds = {}
            for _, k in ipairs(M.list(args.kinds)) do
                if not E.TITLES[k] then return nil, "unknown kind " .. tostring(k) end
                kinds[#kinds + 1] = k
            end
            if #kinds > 0 then E.start(kinds) end
            local what, done, total = E.progress()
            return {
                busy = E.busy(), now = what, done = done, total = total,
                results = { wishes = #E.wishes, tree = #E.tree, owned = #E.owned, market = #E.market }, market_note = E.market_note,
            }
        end,
    })
    tool({
        name = "build_what_if",
        description = "Calculates the build with a changed item in one slot, for example a mod swapped or a planned new item. Nothing changes in game. Mod numbers are the ones build_report section items shows.",
        params = {
            slot = { type = "string", description = "Weapon 1, Weapon 2, Helmet, Body Armour, Gloves, Boots, Amulet, Ring 1, Ring 2 or Belt" },
            remove = { type = "array", optional = true, description = "Numbers of worn mods to drop" },
            add = { type = "array", optional = true, description = "Mods to add: {id, values?}. Ids come from build_find_mods; without values an average roll is used." },
            empty = { type = "boolean", optional = true, description = "true starts from an item without mods" },
            base = { type = "string", optional = true, description = "BaseItemTypes id of another item base" },
            quality = { type = "number", optional = true },
        },
        run = function(args) return E.what_if(args.slot, args) end,
    })
    tool({
        name = "build_find_mods",
        description = "Lists the best tier of the mods that can roll on the worn item of a slot, with ids for build_what_if.",
        params = {
            slot = { type = "string", description = "Slot name as in build_what_if" },
            text = { type = "string", optional = true, description = "Only mods whose text contains this" },
            item_level = { type = "number", optional = true, description = "Default 82" },
        },
        run = function(args)
            local s = M.slot(args.slot)
            local row = s and M.worn(s.key)
            if not row then return nil, "no item in that slot" end
            local want = tostring(args.text or ""):lower()
            local out = {}
            for _, q in ipairs(E.slot_mods(row, args.item_level)) do
                local lo, hi = E.mod_values(q.id, #q.stats, "min"), E.mod_values(q.id, #q.stats, "max")
                local text = lo and M.mod_text({ id = q.id, values = lo }) or ""
                if text ~= "" and (want == "" or text:lower():find(want, 1, true)) then
                    out[#out + 1] = { id = q.id, kind = q.generation, tier = q.tier, lowest_roll = text, highest_roll = M.mod_text({ id = q.id, values = hi }), item_level = q.level }
                end
            end
            return out
        end,
    })
end

return T
