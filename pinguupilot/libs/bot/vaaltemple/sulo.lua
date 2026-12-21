local Data = require("bot.vaaltemple.data")
local Grid = require("bot.vaaltemple.grid")

local Sulo = {}

Sulo.Url = "https://sulozor.github.io/"

local ROOM_IDS = {
    [0] = "Nothing", "Path", "Garrison", "TranscendentBarracks", "ViperLegionBarracks", "Commander", "Armoury", "Smithy",
    "Generator", "ViperSpymaster", "SynthfleshLab", "FleshSurgeon", "GolemWorks", "AlchemyLab", "Thaumaturge", "Corruption",
    "SacrificialChamber", "CurrencyReward", "Vault", "Architect", "SacrificeRoom",
}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local MAP = {}
for i = 1, #ALPHABET do MAP[ALPHABET:sub(i, i)] = i - 1 end

local band, bor, lshift, rshift = bit32.band, bit32.bor, bit32.lshift, bit32.rshift

local function from_base64url(data)
    local bytes = {}
    for i = 1, #data, 4 do
        local c0 = MAP[data:sub(i, i)] or 0
        local c1 = MAP[data:sub(i + 1, i + 1)] or 0
        local c2 = MAP[data:sub(i + 2, i + 2)] or 0
        local c3 = MAP[data:sub(i + 3, i + 3)] or 0
        bytes[#bytes + 1] = band(bor(lshift(c0, 2), rshift(c1, 4)), 255)
        if data:sub(i + 2, i + 2) ~= "" then bytes[#bytes + 1] = band(bor(lshift(c1, 4), rshift(c2, 2)), 255) end
        if data:sub(i + 3, i + 3) ~= "" then bytes[#bytes + 1] = band(bor(lshift(c2, 6), c3), 255) end
    end
    return bytes
end

local function pop_slice(t, at, len)
    local out = {}
    for _ = 1, len do out[#out + 1] = table.remove(t, at) end
    return out
end

function Sulo.Deserialize(data)
    local bytes = from_base64url(data)
    local version = table.remove(bytes, 1)
    if version == nil then return nil, "empty plan data" end
    local has_manual = band(version, 1) ~= 0
    local has_medallion = band(version, 2) ~= 0
    local cells = pop_slice(bytes, 1, Data.GRID_WIDTH * Data.GRID_HEIGHT)
    if has_manual then pop_slice(bytes, 1, 7) end
    if has_medallion then pop_slice(bytes, 1, 7) end
    local grid = Grid()
    local i = 0
    for x = Data.GRID_WIDTH - 1, 0, -1 do
        for y = 0, Data.GRID_HEIGHT - 1 do
            i += 1
            local tile = grid:get(x, y)
            local cell = cells[i]
            if cell == nil then return nil, "plan data too short at tile " .. i end
            local room_id = band(rshift(cell, 3), 31)
            local id = ROOM_IDS[room_id]
            if id == nil then return nil, "invalid room id " .. room_id .. " at tile index " .. i end
            tile.room = Data.room(id)
            tile.tier = band(cell, 7) + 1
        end
    end
    local entrance = grid:get(Data.ENTRANCE_X, (Data.GRID_HEIGHT - 1) / 2)
    if entrance and entrance.room.Id == "Path" then entrance.room = Data.Rooms.Entrance end
    grid:fillConnections()
    return grid, nil
end

function Sulo.DeserializeFromUrl(url)
    local data = tostring(url or ""):match("t=([A-Za-z0-9%-_]+)")
    if data == nil then return nil, "could not find the plan data (t=...) in the URL" end
    return Sulo.Deserialize(data)
end

return Sulo
