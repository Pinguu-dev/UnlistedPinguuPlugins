local Reels = {}

Reels.LINES = {
    { 2, 2, 2, 2, 2 }, { 1, 1, 1, 1, 1 }, { 3, 3, 3, 3, 3 }, { 1, 2, 3, 2, 1 }, { 3, 2, 1, 2, 3 }, { 1, 1, 2, 3, 3 }, { 3, 3, 2, 1, 1 }, { 2, 1, 1, 1, 2 }, { 2, 3, 3, 3, 2 }, { 1, 2, 2, 2, 1 },
}

local CARDS = { "10", "J", "Q", "K", "A" }
local ORBS = { "alch", "chaos", "vaal", "exalt" }
local BAG = {}
for _, s in ipairs(CARDS) do
    for _ = 1, 3 do BAG[#BAG + 1] = s end
end
for _, s in ipairs(ORBS) do
    for _ = 1, 2 do BAG[#BAG + 1] = s end
end

local TRIES = 300

function Reels.any()
    return BAG[math.random(#BAG)]
end

function Reels.wins(grid)
    local out = {}
    for i, line in ipairs(Reels.LINES) do
        local symbol, n = grid[1][line[1]], 1
        while n < 5 and symbol ~= "book" and grid[n + 1][line[n + 1]] == symbol do n += 1 end
        if n >= 3 then out[#out + 1] = { line = i, symbol = symbol, n = n } end
    end
    return out
end

local function fill()
    local grid = {}
    for c = 1, 5 do grid[c] = { Reels.any(), Reels.any(), Reels.any() } end
    return grid
end

local function losing(books)
    local grid = nil
    for _ = 1, TRIES do
        grid = fill()
        for _, c in ipairs(books) do grid[c][math.random(3)] = "book" end
        if #Reels.wins(grid) == 0 then return grid end
    end
    return grid
end

function Reels.miss(near)
    if not near then return losing(math.random(3) == 1 and { math.random(5) } or {}) end
    return losing({ 1, math.random(2, 3) })
end

function Reels.books()
    return losing({ 1, 3, 5 })
end

function Reels.win(symbol, n)
    for _ = 1, TRIES do
        local grid, i = losing({}), math.random(#Reels.LINES)
        for c = 1, n do grid[c][Reels.LINES[i][c]] = symbol end
        local wins = Reels.wins(grid)
        if #wins == 1 and wins[1].line == i and wins[1].n == n then return grid, wins[1] end
    end
    local grid = {}
    for c = 1, 5 do grid[c] = { CARDS[c], c <= n and symbol or "book", CARDS[c % 5 + 1] } end
    return grid, { line = 1, symbol = symbol, n = n }
end

function Reels.card()
    return CARDS[math.random(#CARDS)]
end

function Reels.orb()
    return ORBS[math.random(#ORBS - 1)]
end

return Reels
