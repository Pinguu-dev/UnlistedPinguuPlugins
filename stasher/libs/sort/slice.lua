local Slice = {}

local deadline = nil

function Slice.tick()
    if deadline and os.clock() >= deadline then coroutine.yield() end
end

function Slice.resume(co, ms)
    deadline = os.clock() + ms / 1000
    local ok, result = coroutine.resume(co)
    deadline = nil
    if not ok then return true, nil, tostring(result) end
    if coroutine.status(co) ~= "dead" then return false end
    return true, result
end

return Slice
