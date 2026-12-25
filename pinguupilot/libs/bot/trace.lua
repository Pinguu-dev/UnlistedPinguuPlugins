local T = { left = 0, on = false }

function T.arm(n)
    T.left = n
end

function T.log(label)
    if T.on then
        pcall(core.storage.append_export, "trace.log", string.format("%.0f %s\n", core.get_update_time(), label), { max_bytes = 2097152, keep = 2 })
    end
    if T.left <= 0 then return end
    T.left = T.left - 1
    core.log("TRACE " .. label)
end

return T
