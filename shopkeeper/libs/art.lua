local Art = {}

local cache = {}
local frame, left = -1, 0

local function budget()
    local now = core.get_update_time()
    if now ~= frame then frame, left = now, 3 end
    left -= 1
    return left >= 0
end

local function get(id)
    local ok, v = pcall(core.data.get, id)
    return ok and type(v) == "table" and v or nil
end

function Art.item(visual_id)
    if visual_id == nil then return nil end
    local key = tostring(visual_id)
    if cache[key] == nil then
        if not budget() then return nil end
        local v = get("ItemVisualIdentity:" .. key)
        cache[key] = v and v.DDSFile or false
    end
    return cache[key] or nil
end

function Art.base(id)
    local key = "base " .. id
    if cache[key] == nil then
        if not budget() then return nil end
        local b = get("BaseItemTypes:" .. id)
        local vis = b and b.ItemVisualIdentity
        if type(vis) == "table" then vis = vis.Id or vis._row end
        local v = vis and get("ItemVisualIdentity" .. (tonumber(vis) and "#" or ":") .. tostring(vis))
        cache[key] = v and v.DDSFile or false
    end
    return cache[key] or nil
end

return Art
