local Set = require("bot.vaaltemple.set")
local Data = require("bot.vaaltemple.data")

local W, H = Data.GRID_WIDTH, Data.GRID_HEIGHT
local DIRS = Data.DIRS
local band, bor, bnot = bit32.band, bit32.bor, bit32.bnot
local ALL = Data.ALL

local Grid = {}
Grid.__index = Grid

local function new(empty)
    local self = setmetatable({ tiles = {} }, Grid)
    if not empty then
        for y = 0, H - 1 do
            for x = 0, W - 1 do
                self.tiles[y * W + x] = { tier = 0, flags = 0, x = x, y = y, room = Data.Rooms.Nothing }
            end
        end
        self.tiles[Data.TileIndex(Data.ENTRANCE_X, Data.ENTRANCE_Y)] = {
            tier = 0, x = Data.ENTRANCE_X, y = Data.ENTRANCE_Y, room = Data.Rooms.Entrance, flags = ALL,
        }
    end
    return self
end

setmetatable(Grid, { __call = function(_, empty) return new(empty) end })

function Grid:clone()
    local c = new(true)
    for i, t in pairs(self.tiles) do
        c.tiles[i] = { x = t.x, y = t.y, room = t.room, tier = t.tier, flags = t.flags }
    end
    return c
end

function Grid:get(x, y)
    assert(x >= 0 and x < W and y >= 0 and y < H, "tile out of bounds")
    return assert(self.tiles[y * W + x])
end

function Grid:entrance()
    return self:get(Data.ENTRANCE_X, Data.ENTRANCE_Y)
end

function Grid:adjacent(pos)
    local i = 0
    return function()
        while true do
            i += 1
            local d = DIRS[i]
            if not d then return nil end
            local x, y = pos.x + d.x, pos.y + d.y
            if x >= 0 and x < W and y >= 0 and y < H then return d.flag, d, self:get(x, y) end
        end
    end
end

function Grid:connected(pos)
    local it = self:adjacent(pos)
    local me = self:get(pos.x, pos.y)
    return function()
        while true do
            local flag, d, adj = it()
            if flag == nil then return nil end
            if band(me.flags, flag) ~= 0 and band(adj.flags, d.opposite) ~= 0 and adj.room.Id ~= "Nothing" then
                return flag, d, adj
            end
        end
    end
end

function Grid:mutate(pos, mutator)
    local c = self:clone()
    local tile = c:get(pos.x, pos.y)
    mutator(c, tile)
    return c
end

function Grid:place(pos, card)
    return self:mutate(pos, function(grid, tile)
        tile.room = card.room
        tile.flags = card.flags
        for flag, d, adj in grid:adjacent(pos) do
            if tile.room.Id == "Nothing" then
                if not adj.room.IsPath then adj.flags = band(adj.flags, bnot(d.opposite)) end
            else
                if Data.WouldConnect(adj, tile) then
                    adj.flags = bor(adj.flags, d.opposite)
                    tile.flags = bor(tile.flags, flag)
                end
                if adj.room.ConvertedBy:contains(tile.room.Id) and adj.room.Conversions[tile.room.Id] then
                    adj.room = Data.room(adj.room.Conversions[tile.room.Id])
                end
                if tile.room.ConvertedBy:contains(adj.room.Id) and tile.room.Conversions[adj.room.Id] then
                    tile.room = Data.room(tile.room.Conversions[adj.room.Id])
                end
            end
        end
    end)
end

function Grid:fillConnections()
    for _, tile in pairs(self.tiles) do
        if tile.room.Id == "Nothing" then
            tile.flags = band(tile.flags, bnot(ALL))
        else
            if tile.room.IsPath then tile.flags = bor(tile.flags, ALL) end
            for flag, d, adj in self:adjacent(tile) do
                if Data.WouldConnect(adj, tile) then
                    adj.flags = bor(adj.flags, d.opposite)
                    tile.flags = bor(tile.flags, flag)
                end
            end
        end
    end
    return self
end

local OrphaningCombinations = {
    { Orphaning = "Armoury", Adjacent = "Garrison", Placing = "SynthfleshLab" },
    { Orphaning = "ViperSpymaster", Adjacent = "ViperLegionBarracks", Placing = "SynthfleshLab" },
    { Orphaning = "Commander", Adjacent = "Garrison", Placing = "ViperSpymaster" },
}

function Grid:placeable(pos, card)
    if pos.x < 0 or pos.x >= W or pos.y < 0 or pos.y >= H then return false end
    if self:get(pos.x, pos.y).room.Id ~= "Nothing" then return false end
    local extending = false
    for _, _, adj in self:adjacent(pos) do
        if self:extends(adj, pos, card) then
            extending = true
            break
        end
    end
    if not extending then return false end
    for _, _, adj in self:adjacent(pos) do
        for _, combo in ipairs(OrphaningCombinations) do
            if card.room.Id == combo.Placing and adj.room.Id == combo.Adjacent then
                if not self:connecting(adj, self:entrance(), nil, function(t) return t.room.Id ~= combo.Orphaning end) then
                    return false
                end
                for _, _, con in self:connected(adj) do
                    if con.room.Id == combo.Orphaning and not self:connecting(con, self:entrance(), Set({ adj }), nil) then
                        return false
                    end
                end
            end
        end
    end
    if not self:candidates():contains(self:get(pos.x, pos.y)) then return false end
    return true
end

function Grid:extends(tile, pos, card)
    local dx, dy = tile.x - pos.x, tile.y - pos.y
    assert(math.abs(dx) + math.abs(dy) == 1, "tile and pos are not adjacent")
    if card.room.Id == "SacrificeRoom" then return false end
    if card.room.Id == "Path" then
        if not tile.room.IsPath then return false end
        local flag = Data.GetDirection(pos, tile)
        return flag ~= nil and band(card.flags, flag) ~= 0
    end
    if tile.room.IsPath then
        if card.room.Id == "Generator" then
            local _, d = Data.GetDirection(pos, tile)
            return d ~= nil and band(tile.flags, d.opposite) ~= 0
        end
        return true
    end
    if tile.room.Id == "Architect" then return false end
    if card.room.Id == "Generator" then return tile.room.IsPath end
    local limit = tile.room.Limits[card.room.Id]
    if limit ~= nil and limit >= 1 then
        local count = 0
        for _, _, adj in self:adjacent(tile) do
            if adj.room.Id == card.room.Id then
                count += 1
                if limit <= count then return false end
            end
        end
    end
    if tile.room.UpgradedBy:contains(card.room.Id) or tile.room.ConvertedBy:contains(card.room.Id)
        or card.room.UpgradedBy:contains(tile.room.Id) or card.room.ConvertedBy:contains(tile.room.Id) then
        return true
    end
    return false
end

function Grid:find(predicate)
    for i = 0, W * H - 1 do
        local t = self.tiles[i]
        if t and predicate(t) then return t end
    end
    return nil
end

function Grid:filter(predicate)
    local out = {}
    for i = 0, W * H - 1 do
        local t = self.tiles[i]
        if t and predicate(t) then out[#out + 1] = t end
    end
    return out
end

function Grid:all()
    return Set(self.tiles)
end

function Grid:reachable()
    return self:flood(self:entrance(), nil, function() return true end)
end

function Grid:flood(start, ignored, callback)
    if not Set.IsSet(start) then start = Set({ start }) end
    local result = Set()
    local visited = start:clone()
    if ignored ~= nil then visited = visited + ignored end
    local queue = start:values()
    local head = 1
    while true do
        local tile = queue[head]
        if tile == nil then break end
        head += 1
        if tile.room.Id ~= "Nothing" and (callback == nil or callback(tile)) then
            result:add(tile)
            for _, _, con in self:connected(tile) do
                if not visited:contains(con) then
                    visited:add(con)
                    queue[#queue + 1] = con
                end
            end
        end
    end
    return result
end

function Grid:candidates()
    return Set(function(set)
        for r in self:reachable():iter() do
            for _, _, adj in self:adjacent(r) do
                if adj.room.Id == "Nothing" then set:add(adj) end
            end
        end
    end)
end

function Grid:connecting(start, finish, ignore, filter)
    local connecting = false
    self:flood(self:get(start.x, start.y), ignore, function(tile)
        if tile.x == finish.x and tile.y == finish.y then connecting = true end
        if connecting then return false end
        if filter ~= nil then return filter(tile) end
        return true
    end)
    return connecting
end

function Grid:orphaning(pos)
    return Set(function(set)
        local me = self:get(pos.x, pos.y)
        for _, _, con in self:connected(pos) do
            if con.room.Id ~= "Architect" and not con.room.IsRewardRoom then
                if con.room.IsPath or con.room.Id == "Generator" then
                    local reachable = false
                    local orphaned = self:flood(con, Set({ me }), function(t)
                        if t.room.Id == "Entrance" then reachable = true end
                        return not reachable and t.room.IsPath
                    end)
                    if not reachable then set = set + orphaned end
                end
                local reachable = false
                local orphaned = self:flood(con, Set({ me }), function(t)
                    if t.room.Id == "Entrance" then reachable = true end
                    return not reachable
                end)
                if not reachable then set = set + orphaned end
            end
        end
        return set
    end)
end

function Grid:serialize()
    local parts = {}
    for i = 0, W * H - 1 do
        local t = self.tiles[i]
        parts[#parts + 1] = string.format("%s:%d:%X", t.room.Id, t.tier or 0, t.flags or 0)
    end
    return table.concat(parts, ",")
end

local function resolve_conversions(grid)
    local base = {}
    for i, t in pairs(grid.tiles) do base[i] = t.room end
    for i, t in pairs(grid.tiles) do
        local room = base[i]
        if room.Id ~= "Nothing" then
            for _, d in ipairs(DIRS) do
                local x, y = t.x + d.x, t.y + d.y
                if Data.ValidCoords(x, y) then
                    local other = base[Data.TileIndex(x, y)]
                    if other and room.ConvertedBy:contains(other.Id) and room.Conversions[other.Id] then
                        t.room = Data.room(room.Conversions[other.Id])
                    end
                end
            end
        end
    end
end

function Grid.FromGameState(t)
    local grid = new(false)
    for _, tile in ipairs(t and t.tiles or {}) do
        local id = tile.room or (tile.room_row and Data.RoomsByIndex[tile.room_row] and Data.RoomsByIndex[tile.room_row].Id)
        if id and Data.ValidCoords(tile.x, tile.y) then
            if tile.x == Data.ENTRANCE_X and tile.y == Data.ENTRANCE_Y and id == "Path" then id = "Entrance" end
            local conn = tile.connections and Data.flags_of(tile.connections) or band(tile.flags or 0, ALL)
            local flags = bor(band(tile.flags or 0, bnot(ALL)), conn)
            if tile.medallion_upgrade ~= nil then
                flags = tile.medallion_upgrade and bor(flags, Data.MEDALLION_UPGRADE) or band(flags, bnot(Data.MEDALLION_UPGRADE))
            end
            if tile.destabilisation_prevented ~= nil then
                flags = tile.destabilisation_prevented and bor(flags, Data.DESTABILISATION_PREVENTED) or band(flags, bnot(Data.DESTABILISATION_PREVENTED))
            end
            grid.tiles[Data.TileIndex(tile.x, tile.y)] = {
                x = tile.x, y = tile.y, room = Data.room(id), tier = tonumber(tile.level) or (id == "Nothing" and 0 or 1), flags = flags,
            }
        end
    end
    resolve_conversions(grid)
    return grid
end

function Grid.IsLoaded(t)
    if type(t) ~= "table" then return false, { "no temple data" } end
    if not t.ready then return false, { "temple window not resolved" } end
    if not t.has_grid then return false, { "no grid data" } end
    local faults = {}
    local found = false
    for _, tile in ipairs(t.tiles or {}) do
        if tile.x == Data.ENTRANCE_X and tile.y == Data.ENTRANCE_Y then found = true end
    end
    if not found then faults[#faults + 1] = "entrance tile missing" end
    return #faults == 0, faults
end

return Grid
