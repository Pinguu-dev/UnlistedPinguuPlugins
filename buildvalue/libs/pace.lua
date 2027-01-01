local RULES = { { 14, 62 }, { 56, 305 } }
local LONGEST = 305

local Pace = {}
local sent, save = {}, nil

function Pace.setup(list, on_save)
    sent, save = list, on_save
end

function Pace.wait()
    local now, wait = os.time(), 0
    while sent[1] and (now - sent[1] > LONGEST or sent[1] > now) do table.remove(sent, 1) end
    for _, r in ipairs(RULES) do
        local oldest = sent[#sent - r[1] + 1]
        if oldest then wait = math.max(wait, oldest + r[2] - now) end
    end
    return wait
end

function Pace.used()
    sent[#sent + 1] = os.time()
    save()
end

return Pace
