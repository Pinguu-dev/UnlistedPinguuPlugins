local Recovery = {}

local LAST_CLIP_S = { eviscerate = 1.0, killzone = 1.0 }

function Recovery.over(me, name)
    local least = name and LAST_CLIP_S[tostring(name):lower()]
    if not least then return false end
    local ok, p = pcall(me.get_action_progress, me)
    return ok and type(p) == "table" and p.active == true and (tonumber(p.clip_duration_s) or 0) >= least
end

return Recovery
