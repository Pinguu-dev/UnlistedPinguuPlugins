local Art = {}

local cache = {}
local loaded_at = nil

function Art.path(item)
    local key = item.visual_id
    if key == nil then return nil end
    if cache[key] == nil then
        local now = core.get_update_time()
        if now == loaded_at then return nil end
        loaded_at = now
        local ok, v = pcall(core.data.get, "ItemVisualIdentity:" .. tostring(key))
        cache[key] = ok and type(v) == "table" and v.DDSFile or false
    end
    return cache[key] or nil
end

return Art
