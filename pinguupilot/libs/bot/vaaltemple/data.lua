local Set = require("bot.vaaltemple.set")

local Data = {}

Data.GRID_WIDTH = 9
Data.GRID_HEIGHT = 9
Data.ENTRANCE_X = 0
Data.ENTRANCE_Y = 4

Data.N = 1
Data.E = 2
Data.S = 4
Data.W = 8
Data.ALL = 15
Data.MEDALLION_UPGRADE = 16
Data.DESTABILISATION_PREVENTED = 32
Data.ASSASSINATED = 64

Data.DIRS = {
    { flag = 1, x = 0, y = -1, opposite = 4, side = "north" },
    { flag = 2, x = 1, y = 0, opposite = 8, side = "east" },
    { flag = 4, x = 0, y = 1, opposite = 1, side = "south" },
    { flag = 8, x = -1, y = 0, opposite = 2, side = "west" },
}

local band, bor = bit32.band, bit32.bor

function Data.has(flags, bit)
    return band(flags or 0, bit) ~= 0
end

function Data.TileIndex(x, y)
    return y * Data.GRID_WIDTH + x
end

function Data.TileCoords(index)
    return index % Data.GRID_WIDTH, math.floor(index / Data.GRID_WIDTH)
end

function Data.GetDirection(from, to)
    for _, d in ipairs(Data.DIRS) do
        if d.x == to.x - from.x and d.y == to.y - from.y then return d.flag, d end
    end
    return nil, nil
end

function Data.ValidCoords(x, y)
    return x >= 0 and x < Data.GRID_WIDTH and y >= 0 and y < Data.GRID_HEIGHT
end

function Data.flags_of(conn)
    if type(conn) ~= "table" then return 0 end
    local f = 0
    if conn.north then f = bor(f, 1) end
    if conn.east then f = bor(f, 2) end
    if conn.south then f = bor(f, 4) end
    if conn.west then f = bor(f, 8) end
    return f
end

local REWARD_ROOMS = {
    CurrencyReward = true, LineageSupportReward = true, SocketableReward = true, TabletReward = true,
    UniqueReward = true, AccessChamber = true, UnsocketingReward = true,
}

Data.Rooms = nil
Data.RoomsByIndex = nil
Data.BaseRooms = nil
Data.PlaceableBase = nil
Data.Medallions = nil
Data.loaded = false

local function room_entry(id, index, is_path)
    return {
        MaxTier = 0, Index = index, Id = id, IsPath = is_path == true, IsRewardRoom = REWARD_ROOMS[id] == true,
        UpgradedBy = Set(), ConvertedBy = Set(), ConvertedTo = Set(), ConvertedFrom = Set(), Conversions = {}, Limits = {},
    }
end

function Data.load()
    if Data.loaded then return true end
    local rows, why = core.incursion.get_rooms()
    if type(rows) ~= "table" or #rows == 0 then return false, "rooms: " .. tostring(why or "empty") end
    local meds, mwhy = core.incursion.get_medallions()
    if type(meds) ~= "table" then return false, "medallions: " .. tostring(mwhy) end
    local Rooms, ByIndex = {}, {}
    for _, r in ipairs(rows) do
        local id = r.room_id
        if id and id ~= "" then
            local room = Rooms[id]
            if not room then
                room = room_entry(id, r.row, r.is_pathway)
                Rooms[id] = room
                local limits = {}
                for _, a in ipairs(r.upgraded_by or {}) do
                    room.UpgradedBy:add(a)
                    limits[a] = (limits[a] or 0) + 1
                end
                if id == "Garrison" then limits.Commander = 3 end
                room.Limits = limits
                for _, b in ipairs(r.converted_by or {}) do room.ConvertedBy:add(b) end
                for _, c in ipairs(r.converted_to or {}) do room.ConvertedTo:add(c) end
                local to = r.converted_to or {}
                for i, b in ipairs(r.converted_by or {}) do
                    if to[i] then room.Conversions[b] = to[i] end
                end
            end
            room.MaxTier = math.max(room.MaxTier, tonumber(r.level) or 0)
            if r.row ~= nil then ByIndex[r.row] = room end
        end
    end
    if not Rooms.Nothing then Rooms.Nothing = room_entry("Nothing", -1, false) end
    if not Rooms.Entrance then Rooms.Entrance = room_entry("Entrance", -2, true) end
    for id, room in pairs(Rooms) do
        for by, to in pairs(room.Conversions) do
            if Rooms[to] then Rooms[to].ConvertedFrom:add(id) end
        end
    end
    local Base = {}
    for _, room in pairs(Rooms) do
        Base[room.Id] = (Base[room.Id] or Set()):with(room.Id)
        for converted in room.ConvertedTo:iter() do
            Base[converted] = (Base[converted] or Set()):with(room.Id)
        end
    end
    local Placeable = {}
    for _, room in pairs(Rooms) do
        Placeable[room.Id] = room.Id
        for from in room.ConvertedFrom:iter() do
            if Rooms[from] and Rooms[from].ConvertedFrom:empty() then Placeable[room.Id] = from end
        end
    end
    local Medallions = {}
    for _, m in ipairs(meds) do
        if m.id then Medallions[m.id] = { Id = m.id, IsInstantUse = m.instant_use == true, Name = m.name } end
    end
    if not Medallions.Nothing then Medallions.Nothing = { Id = "Nothing", IsInstantUse = false } end
    Data.Rooms, Data.RoomsByIndex, Data.BaseRooms, Data.PlaceableBase, Data.Medallions = Rooms, ByIndex, Base, Placeable, Medallions
    Data.build_russians()
    Data.loaded = true
    return true
end

function Data.base_of(id)
    return Data.BaseRooms[id] or Set({ id })
end

function Data.room(id)
    if not id then return nil end
    local r = Data.Rooms[id]
    if not r then
        r = room_entry(id, -100, false)
        Data.Rooms[id] = r
        Data.BaseRooms[id] = Set({ id })
        Data.PlaceableBase[id] = id
    end
    return r
end

function Data.medallion(id, instant)
    if not id then return nil end
    local m = Data.Medallions[id]
    if not m then
        m = { Id = id, IsInstantUse = instant == true }
        Data.Medallions[id] = m
    end
    return m
end

function Data.WouldConnect(a, b)
    local distance = math.abs(a.x - b.x) + math.abs(a.y - b.y)
    if distance ~= 1 then return false end
    if a.room.Id == "Nothing" or b.room.Id == "Nothing" then return false end
    if a.room.IsPath ~= b.room.IsPath then return true end
    if a.room.IsPath and b.room.IsPath then
        local flag, d = Data.GetDirection(a, b)
        if d == nil then return false end
        if band(a.flags, flag) ~= 0 or band(b.flags, d.opposite) ~= 0 then return true end
    end
    if a.room.Id == "Architect" or b.room.Id == "Architect" then return true end
    if a.room.UpgradedBy:contains(b.room.Id) or b.room.UpgradedBy:contains(a.room.Id) then return true end
    if a.room.ConvertedBy:contains(b.room.Id) or b.room.ConvertedBy:contains(a.room.Id) then return true end
    return false
end

local RUSSIAN_SPECS = {
    { target = "ViperSpymaster", preceding = { { -1, 0, "ViperLegionBarracks" } }, steps = { { -1, 1, "Armoury" }, { 0, 1, "Garrison" } } },
    { target = "ViperSpymaster", preceding = { { -1, 0, "ViperLegionBarracks" }, { -1, 1, "ViperSpymaster" } }, steps = { { 0, 1, "Garrison" }, { 1, 1, "Armoury" }, { 1, 0, "Garrison" } } },
    { target = "Thaumaturge", preceding = { { -1, 0, "Corruption" } }, steps = { { -1, 1, "SacrificialChamber" }, { 0, 1, "Corruption" } } },
    { target = "Thaumaturge", preceding = { { -1, 0, "Corruption" }, { -1, 1, "Thaumaturge" } }, steps = { { 0, 1, "AlchemyLab" } } },
    { target = "Thaumaturge", preceding = { { -1, 0, "Corruption" }, { -2, 0, "Thaumaturge" } }, steps = { { -2, 1, "AlchemyLab" }, { -1, 1, "Thaumaturge" }, { 0, 1, "AlchemyLab" } } },
    { target = "Thaumaturge", preceding = { { -1, 0, "Corruption" }, { -2, 0, "Thaumaturge" }, { -2, -1, "SacrificialChamber" } }, steps = { { -1, -1, "Thaumaturge" }, { 0, -1, "AlchemyLab" } } },
    { target = "Thaumaturge", preceding = { { 0, -1, "Corruption" }, { -1, -1, "Thaumaturge" }, { -1, -2, "AlchemyLab" } }, steps = { { 0, -2, "Thaumaturge" }, { 1, -2, "AlchemyLab" }, { 1, -1, "Thaumaturge" }, { 1, 0, "AlchemyLab" } } },
    { target = "GolemWorks", preceding = { { -1, 0, "Smithy" }, { -2, 0, "GolemWorks" } }, steps = { { -1, 1, "Armoury" }, { 0, 1, "AlchemyLab" }, { 1, 1, "Armoury" }, { 1, 0, "Smithy" } } },
    { target = "GolemWorks", preceding = { { -1, 0, "Smithy" }, { -2, 0, "GolemWorks" } }, steps = { { -1, 1, "Armoury" }, { -1, 2, "AlchemyLab" }, { 0, 2, "Armoury" }, { 0, 1, "Smithy" } } },
    { target = "GolemWorks", preceding = { { -1, 0, "Smithy" }, { -1, 1, "GolemWorks" } }, steps = { { 0, 1, "Smithy" }, { 1, 1, "Armoury" }, { 2, 1, "AlchemyLab" }, { 2, 0, "Armoury" }, { 1, 0, "Smithy" } } },
}

local RussianCombinations = {}

function Data.build_russians()
    RussianCombinations = {}
    for _, spec in ipairs(RUSSIAN_SPECS) do
        local ok = Data.Rooms[spec.target] ~= nil
        local function conv(list)
            local out = {}
            for _, e in ipairs(list) do
                local r = Data.Rooms[e[3]]
                if not r then ok = false end
                out[#out + 1] = { x = e[1], y = e[2], room = r }
            end
            return out
        end
        local c = { target = Data.Rooms[spec.target], preceding = conv(spec.preceding), steps = conv(spec.steps) }
        if ok then RussianCombinations[#RussianCombinations + 1] = c end
    end
end

local DirectionalPermutations = {
    function(o, d) return { x = o.x + d.x, y = o.y + d.y } end,
    function(o, d) return { x = o.x + d.x, y = o.y - d.y } end,
    function(o, d) return { x = o.x - d.x, y = o.y + d.y } end,
    function(o, d) return { x = o.x - d.x, y = o.y - d.y } end,
    function(o, d) return { x = o.x + d.y, y = o.y + d.x } end,
    function(o, d) return { x = o.x + d.y, y = o.y - d.x } end,
    function(o, d) return { x = o.x - d.y, y = o.y + d.x } end,
    function(o, d) return { x = o.x - d.y, y = o.y - d.x } end,
}

function Data.GetRussianTechTilesPermutation(grid, combination, target, permutation)
    local precedings = {}
    for _, preceding in ipairs(combination.preceding) do
        local p = permutation(target, preceding)
        if not Data.ValidCoords(p.x, p.y) then return nil end
        if grid:get(p.x, p.y).room.Id ~= preceding.room.Id then return nil end
        precedings[#precedings + 1] = Data.CardAtTile(p, Data.SampleCard(preceding.room))
    end
    local steps = {}
    for _, step in ipairs(combination.steps) do
        local s = permutation(target, step)
        if not Data.ValidCoords(s.x, s.y) then return nil end
        steps[#steps + 1] = Data.CardAtTile(s, Data.SampleCard(step.room))
    end
    return { preceding = precedings, following = target, steps = steps }
end

function Data.GetRussianTechTiles(grid, target)
    local russians = Set()
    for _, combination in ipairs(RussianCombinations) do
        if target.room.Id == combination.target.Id then
            for _, permutation in ipairs(DirectionalPermutations) do
                local russian = Data.GetRussianTechTilesPermutation(grid, combination, target, permutation)
                if russian ~= nil then russians:add(russian) end
            end
        end
    end
    return russians
end

function Data.SampleCard(room, flags)
    if type(room) == "string" then room = Data.room(room) end
    return { isMedallion = false, room = room, flags = flags or 0 }
end

function Data.SampleMedallion(medallion, room)
    if type(medallion) == "string" then medallion = Data.medallion(medallion) end
    if type(room) == "string" then room = Data.room(room) end
    return { medallion = medallion, room = room or Data.Rooms.Nothing }
end

function Data.CardAtTile(pos, card)
    return { tier = 1, x = pos.x, y = pos.y, room = card.room, flags = card.flags }
end

function Data.Placement(pos, card, reason)
    return { type = "Placement", x = pos.x, y = pos.y, card = card, reason = reason }
end

function Data.InstantMedallion(medallion, reason)
    return { type = "InstantMedallion", medallion = medallion, reason = reason }
end

function Data.TileMedallion(pos, medallion, reason)
    return { type = "TileMedallion", x = pos.x, y = pos.y, medallion = medallion, reason = reason }
end

function Data.ReadGameState_Cards(t)
    return Set(function(set)
        for _, c in ipairs(t and t.cards or {}) do
            local id = c.room or (c.row and Data.RoomsByIndex[c.row] and Data.RoomsByIndex[c.row].Id)
            if id then
                local flags = c.connections and Data.flags_of(c.connections) or band(c.doors or 0, Data.ALL)
                set:add({ isMedallion = false, room = Data.room(id), flags = flags, slot = c.slot })
            end
        end
        for _, h in ipairs(t and t.hand or {}) do
            local id = h.room or (h.room_row and h.room_row ~= 0 and Data.RoomsByIndex[h.room_row] and Data.RoomsByIndex[h.room_row].Id)
            if id and id ~= "Nothing" then
                set:add({ flags = 0, isMedallion = true, room = Data.room(id), hand_id = h.id })
            end
        end
    end)
end

function Data.ReadGameState_Medallions(t)
    return Set(function(set)
        for _, h in ipairs(t and t.hand or {}) do
            if h.medallion then
                local rid = h.room or (h.room_row and h.room_row ~= 0 and Data.RoomsByIndex[h.room_row] and Data.RoomsByIndex[h.room_row].Id)
                set:add({
                    medallion = Data.medallion(h.medallion, h.instant_use), room = rid and Data.room(rid) or nil,
                    hand_id = h.id, can_activate = h.can_activate,
                })
            end
        end
    end)
end

function Data.medallion_count(t)
    local n = 0
    for _, h in ipairs(t and t.hand or {}) do
        if h.medallion then n += 1 end
    end
    return n
end

return Data
