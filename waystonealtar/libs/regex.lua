local Regex = {}

local MAX_STEPS = 20000
local MAX_REPEAT = 1000
local SETS = {
    d = function(c) return c >= 48 and c <= 57 end,
    w = function(c) return c >= 48 and c <= 57 or c >= 97 and c <= 122 or c >= 65 and c <= 90 or c == 95 or c >= 128 end,
    s = function(c) return c == 32 or c >= 9 and c <= 13 end,
}
local CONTROL = { t = 9, n = 10, r = 13 }

local steps = 0

local function set_of(letter)
    local base = SETS[letter:lower()]
    if not base then return nil end
    if letter == letter:lower() then return base end
    return function(c) return not base(c) end
end

local function one(test)
    return function(text, i, after)
        local c = text:byte(i)
        return c ~= nil and test(c) and after(i + 1)
    end
end

local function literal(c)
    return one(function(x) return x == c end)
end

local function is_word(text, i)
    local c = text:byte(i)
    return c ~= nil and SETS.w(c)
end

local function sequence(parts)
    local function run(text, i, after, n)
        local part = parts[n]
        if not part then return after(i) end
        return part(text, i, function(j) return run(text, j, after, n + 1) end)
    end
    return function(text, i, after) return run(text, i, after, 1) end
end

local function either(options)
    if #options == 1 then return options[1] end
    return function(text, i, after)
        for _, o in ipairs(options) do
            if o(text, i, after) then return true end
        end
        return false
    end
end

local function repeated(part, min, max, lazy)
    local function run(text, i, after, n)
        steps += 1
        if steps > MAX_STEPS then error("too complex", 0) end
        local function more()
            return n < max and part(text, i, function(j) return (j > i or n < min) and run(text, j, after, n + 1) end)
        end
        if n < min then return more() end
        if lazy then return after(i) or more() end
        return more() or after(i)
    end
    return function(text, i, after) return run(text, i, after, 0) end
end

local function parse(source)
    local at = 1
    local alternatives

    local function peek()
        return source:sub(at, at)
    end

    local function escape_set()
        local letter = source:sub(at + 1, at + 1)
        if letter == "" then error("ends with a backslash", 0) end
        at += 2
        local set = set_of(letter)
        if set then return set end
        return nil, CONTROL[letter] or letter:lower():byte()
    end

    local function class()
        at += 1
        local negate = peek() == "^"
        if negate then at += 1 end
        local tests, start = {}, true
        while start or peek() ~= "]" do
            start = false
            if peek() == "" then error("a [ is never closed", 0) end
            local set, low = nil, nil
            if peek() == "\\" then
                set, low = escape_set()
            else
                low = peek():lower():byte()
                at += 1
            end
            if set then
                tests[#tests + 1] = set
            else
                local high = low
                local follow = source:sub(at + 1, at + 1)
                if peek() == "-" and follow ~= "]" and follow ~= "" then
                    at += 1
                    if peek() == "\\" then
                        local _
                        _, high = escape_set()
                    else
                        high = peek():lower():byte()
                        at += 1
                    end
                    if not high or high < low then error("a range in [ ] is the wrong way round", 0) end
                end
                tests[#tests + 1] = function(c) return c >= low and c <= high end
            end
        end
        at += 1
        return one(function(c)
            for _, t in ipairs(tests) do
                if t(c) then return not negate end
            end
            return negate
        end)
    end

    local function group()
        at += 1
        local look = nil
        if peek() == "?" then
            local kind = source:sub(at + 1, at + 1)
            if kind ~= ":" and kind ~= "=" and kind ~= "!" then error("(?" .. kind .. " is not supported", 0) end
            at += 2
            look = kind ~= ":" and kind or nil
        end
        local inner = alternatives()
        if peek() ~= ")" then error("a ( is never closed", 0) end
        at += 1
        if not look then return inner end
        return function(text, i, after)
            local found = inner(text, i, function() return true end)
            return found == (look == "=") and after(i)
        end
    end

    local function atom()
        local c = peek()
        if c == "(" then return group(), true end
        if c == "[" then return class(), true end
        if c == "\\" then
            local letter = source:sub(at + 1, at + 1)
            if letter == "b" or letter == "B" then
                at += 2
                return function(text, i, after) return ((is_word(text, i - 1) ~= is_word(text, i)) == (letter == "b")) and after(i) end, false
            end
            local set, byte = escape_set()
            return set and one(set) or literal(byte), true
        end
        at += 1
        if c == "." then return one(function() return true end), true end
        if c == "^" then return function(_, i, after) return i == 1 and after(i) end, false end
        if c == "$" then return function(text, i, after) return i == #text + 1 and after(i) end, false end
        if c == "*" or c == "+" or c == "?" then error("nothing to repeat before " .. c, 0) end
        return literal(c:lower():byte()), true
    end

    local function quantified()
        local part, can_repeat = atom()
        local c = peek()
        local min, max = nil, nil
        if c == "*" then
            min, max = 0, math.huge
        elseif c == "+" then
            min, max = 1, math.huge
        elseif c == "?" then
            min, max = 0, 1
        elseif c == "{" then
            local low, comma, high, stop = source:match("^{(%d+)(,?)(%d*)}()", at)
            if not low then return part end
            min = tonumber(low)
            max = high ~= "" and tonumber(high) or comma == "," and math.huge or min
            if max < min or min > MAX_REPEAT then error("the numbers in { } do not fit", 0) end
            at = stop - 1
        end
        if not min then return part end
        if not can_repeat then error("nothing to repeat before " .. c, 0) end
        at += 1
        local lazy = peek() == "?"
        if lazy then at += 1 end
        if peek() == "*" or peek() == "+" or peek() == "?" then error("two repeats in a row", 0) end
        return repeated(part, min, max, lazy)
    end

    function alternatives()
        local options, parts = {}, {}
        while at <= #source and peek() ~= ")" do
            if peek() == "|" then
                at += 1
                options[#options + 1] = sequence(parts)
                parts = {}
            else
                parts[#parts + 1] = quantified()
            end
        end
        options[#options + 1] = sequence(parts)
        return either(options)
    end

    local whole = alternatives()
    if at <= #source then error("a ) has no matching (", 0) end
    return whole
end

local function finds(part, line)
    steps = 0
    for i = 1, #line + 1 do
        if part(line, i, function() return true end) then return true end
    end
    return false
end

local function split(text)
    local out, at = {}, 1
    while true do
        at = text:find("%S", at)
        if not at then return out end
        local negate = false
        if text:sub(at, at + 1) == '!"' then
            negate = true
            at += 1
        end
        local term
        if text:sub(at, at) == '"' then
            local stop = text:find('"', at + 1, true) or #text + 1
            term = text:sub(at + 1, stop - 1)
            at = stop + 1
        else
            term = text:match('^[^%s"]+', at)
            at += #term
        end
        if term:sub(1, 1) == "!" then
            negate = not negate
            term = term:sub(2)
        end
        if term ~= "" then out[#out + 1] = { source = term, negate = negate } end
    end
end

function Regex.compile(text)
    local rx = { terms = {}, wanted = 0 }
    for _, t in ipairs(split(text)) do
        local ok, part = pcall(parse, t.source)
        if not ok then
            rx.error = '"' .. t.source .. '": ' .. tostring(part)
            return rx
        end
        t.part = part
        rx.terms[#rx.terms + 1] = t
        if not t.negate then rx.wanted += 1 end
    end
    return rx
end

function Regex.test(rx, lines)
    local hits, excluded = 0, false
    for _, t in ipairs(rx.terms) do
        local found = false
        for _, line in ipairs(lines) do
            local ok, hit = pcall(finds, t.part, line)
            if not ok then
                rx.error = '"' .. t.source .. '" is ' .. tostring(hit)
                return 0, false
            end
            if hit then
                found = true
                break
            end
        end
        if found and t.negate then excluded = true elseif found then hits += 1 end
    end
    return hits, excluded
end

function Regex.checker()
    local source, rx, cache = nil, nil, {}
    return function(text)
        if text ~= source then
            source, cache = text, {}
            rx = Regex.compile(text or "")
        end
        return rx, function(w)
            if #rx.terms == 0 then return 0, false end
            local key = w.base .. w.sig .. tostring(w.uses)
            local hit = cache[key]
            if not hit then
                local n, excluded = Regex.test(rx, w.lines)
                hit = { n, excluded }
                cache[key] = hit
            end
            return hit[1], hit[2]
        end
    end
end

return Regex
