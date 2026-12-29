-- Pure decision state for the optional, target-specific Impale boss rotation.
local M = {}

function M.new(id)
    return { id = id, phase = "shroud" }
end

function M.burst_ready(f)
    return f.hp ~= nil and f.hp <= f.hp_goal and f.blades ~= nil
        and f.blades >= f.blade_goal and f.decay_ready == true
end

-- Called on deliberate channel completion, not on an emergency interruption.
function M.channel_end(s, f, reason)
    if M.burst_ready(f) then
        s.phase, s.refresh = "whispers", nil
    else
        s.phase, s.refresh = "shroud", reason ~= "depleted"
    end
end

function M.channel_stop(s, f, now, elapsed, max_ms)
    if f.impales == 0 then return "depleted" end
    if M.burst_ready(f) then return "burst ready" end
    if s.last_impales ~= f.impales or s.last_blades ~= f.blades or not s.progress_at then
        s.last_impales, s.last_blades, s.progress_at = f.impales, f.blades, now
    end
    if elapsed >= max_ms then return "time limit" end
    if elapsed >= 3000 and now - s.progress_at >= 3000 then return "no stack progress" end
    return nil
end

function M.next(s, f)
    if not f.ready then return nil, "Waiting for hittable boss" end
    if f.blades == nil or (f.impales == nil and (s.phase == "shroud" or s.phase == "impale" or s.phase == "channel") and not M.burst_ready(f)) then
        return nil, "Waiting for readable Impale / Blade Vortex stacks"
    end
    local phase = s.phase
    if phase == "channel" then
        if M.burst_ready(f) then
            M.channel_end(s, f, "burst ready")
            phase = s.phase
        elseif f.impales > 0 then return "blade_vortex", "Resume Blade Vortex until Impale is depleted"
        else
            M.channel_end(s, f, "depleted")
            phase = s.phase
        end
    end
    if phase == "shroud" or phase == "impale" then
        if f.impales == nil then return nil, "Waiting for readable Impale stacks" end
        if f.impales >= 20 and not s.refresh then return "blade_vortex", "20 Impales: channel Blade Vortex" end
        if phase == "shroud" then
            if not f.stealth and f.shroud_ready ~= false then return "shroud", "Enter stealth for Impale setup" end
            s.phase = "impale"
        end
        return "whirling_blades", "Build 20 Impales (" .. f.impales .. "/20)"
    end
    if phase == "whispers" then return "whispers_of_the_damned", "Burst: Whispers of the Damned" end
    if f.blades < f.blade_goal then s.phase = "shroud"; return nil, "Blade stacks dropped: rebuild before bursting" end
    if phase == "despair" then
        if f.despair ~= true then return nil, "Burst: waiting for automatically applied Despair" end
        s.phase = "banner"
        phase = "banner"
    end
    if phase == "banner" then
        if f.despair ~= true then return nil, "Burst: waiting for Despair" end
        return "war_banner", "Burst: War Banner"
    end
    if phase == "stealth" then
        if f.despair ~= true then return nil, "Burst: waiting for Despair" end
        if not f.stealth then return "shroud", "Burst: enter stealth" end
        s.phase = "herald"
        phase = "herald"
    end
    if phase == "herald" then
        if f.decay_ready == false then s.phase = "shroud"; return nil, "Decay below burst goal: rebuild" end
        if f.despair ~= true then return nil, "Burst: waiting for Despair" end
        if not f.stealth then s.phase = "stealth"; return "shroud", "Burst: restore stealth" end
        if f.blades < f.blade_goal then s.phase = "shroud"; return nil, "Blade stacks dropped: rebuild before bursting" end
        return "herald_of_chayula_active", "Burst: Dreamer's Wrath"
    end
    return nil, "Unknown boss phase"
end

function M.started(s, id)
    if id == "blade_vortex" then
        s.phase, s.progress_at, s.last_impales, s.last_blades = "channel", nil, nil, nil
    elseif id == "whirling_blades" then s.refresh = nil
    elseif id == "shroud" and s.phase == "shroud" then s.phase = "impale"
    elseif id == "whispers_of_the_damned" and s.phase == "whispers" then s.phase = "despair"
    elseif id == "war_banner" and s.phase == "banner" then s.phase = "stealth"
    elseif id == "herald_of_chayula_active" and s.phase == "herald" then s.phase = "shroud" end
end

return M
