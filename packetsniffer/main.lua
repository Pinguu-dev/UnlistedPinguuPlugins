local MAX_ROWS = 2000
local POLL_MAX = 256

local cfg = {
    dir = "both",
    show_in = true,
    show_out = true,
    arm_send = false,
    keep = 600,
    page_rows = 12,
}

local capturing = false
local rows = {}
local blocked = {}
local selected = nil
local frozen_list = nil
local filter_text = ""
local edits = {}
local edited_for = nil
local note = nil
local note_kind = "info"
local note_at = 0
local schema_cache = {}
local sendable_cache = {}
local known_icons = nil

local function icon(name)
    if known_icons == nil then
        known_icons = {}
        local list = core.ui.icons()
        if type(list) == "table" then
            for _, n in ipairs(list) do known_icons[n] = true end
        end
    end
    if known_icons[name] then return name end
    return nil
end

local function now()
    return core.get_update_time() or 0
end

local function say(kind, text)
    note_kind = kind
    note = text
    note_at = now()
end

local function save()
    core.storage.set("config", cfg)
    local list = {}
    for op in pairs(blocked) do list[#list + 1] = op end
    core.storage.set("blocked", list)
end

local function load()
    local data = core.storage.get("config")
    if type(data) == "table" then
        for k, v in pairs(cfg) do
            local value = data[k]
            if type(value) == type(v) then cfg[k] = value end
        end
    end
    local list = core.storage.get("blocked")
    if type(list) == "table" then
        for _, op in ipairs(list) do
            if type(op) == "number" then blocked[op] = true end
        end
    end
end

local function schema_of(row)
    local key = row.direction .. ":" .. tostring(row.opcode)
    local hit = schema_cache[key]
    if hit ~= nil then
        if hit == false then return nil end
        return hit
    end
    local s = core.net.schema(row.opcode, { dir = row.direction, role = row.role })
    schema_cache[key] = s or false
    return s or nil
end

local function is_sendable(row)
    if row.direction ~= "outgoing" then
        return false, "Only outgoing messages can be sent; this one came from the server."
    end
    local key = tostring(row.opcode)
    local hit = sendable_cache[key]
    if hit == nil then
        local s = schema_of(row)
        if not s then
            hit = { false, "This opcode has no known schema, so the host cannot build it." }
        elseif s.sendable == false then
            hit = { false, s.not_sendable or "The host cannot fill every field of this message." }
        else
            hit = { true, nil }
        end
        sendable_cache[key] = hit
    end
    return hit[1], hit[2]
end

local function label_of(row)
    if row.name and row.name ~= "" then return row.name end
    return string.format("opcode %d", row.opcode)
end

local function hex_dump(bytes)
    if type(bytes) ~= "table" or #bytes == 0 then return "(empty)" end
    local lines = {}
    for off = 0, #bytes - 1, 16 do
        local hexp, ascp = {}, {}
        for j = 0, 15 do
            local b = bytes[off + j + 1]
            if b then
                hexp[#hexp + 1] = string.format("%02X", b)
                ascp[#ascp + 1] = (b >= 32 and b < 127) and string.char(b) or "."
            else
                hexp[#hexp + 1] = "  "
                ascp[#ascp + 1] = " "
            end
        end
        lines[#lines + 1] = string.format("%04X  %s  %s", off, table.concat(hexp, " "), table.concat(ascp))
    end
    return table.concat(lines, "\n")
end

local function visible(row)
    if blocked[row.opcode] then return false end
    if row.direction == "outgoing" and not cfg.show_out then return false end
    if row.direction ~= "outgoing" and not cfg.show_in then return false end

    if filter_text ~= "" then
        local wanted = tonumber(filter_text)
        if wanted then
            if row.opcode ~= wanted then return false end
        else
            local hay = (label_of(row) .. " " .. row.direction):lower()
            if not hay:find(filter_text:lower(), 1, true) then return false end
        end
    end
    return true
end

local function visible_rows()
    local out = {}
    for i = #rows, 1, -1 do
        local row = rows[i]
        if visible(row) then out[#out + 1] = row end
    end
    return out
end

local function drain()
    local batch = core.net.poll({ max = POLL_MAX })
    if type(batch) ~= "table" then return end
    for _, row in ipairs(batch) do
        rows[#rows + 1] = row
    end
    local cap = math.max(100, math.min(cfg.keep, MAX_ROWS))
    while #rows > cap do
        table.remove(rows, 1)
    end
end

local function start_capture()
    local ok, why = core.net.capture_start({ dir = cfg.dir })
    if ok then
        capturing = true
        say(why and "warning" or "success", why and ("Capture armed: " .. why) or "Capture running.")
    else
        capturing = false
        say("error", "Capture refused: " .. tostring(why))
    end
end

local function stop_capture()
    core.net.capture_stop()
    capturing = false
    say("info", "Capture stopped.")
end

local function u32_range(bytes, kind)
    local signed = type(kind) == "string" and kind:lower():find("i", 1, true) == 1
    local width = bytes or 4
    if width >= 4 then
        if signed then return -2147483648, 2147483647 end
        return 0, 4294967295
    end
    local span = 2 ^ (width * 8)
    if signed then return -(span / 2), (span / 2) - 1 end
    return 0, span - 1
end

local function editable_fields(row)
    local list = {}
    local seen = {}

    local schema = schema_of(row)
    local declared = {}
    if schema and type(schema.fields) == "table" then
        for _, sf in ipairs(schema.fields) do
            local offset = sf.message_offset
            if offset then
                declared[offset] = sf
            end
        end
    end

    if type(row.wire_fields) == "table" then
        for _, wf in ipairs(row.wire_fields) do
            local offset = wf.struct_offset
            local sf = offset and declared[offset] or nil
            if sf and not seen[offset] and type(wf.wire_value) == "number" then
                local value = wf.wire_value
                if type(wf.struct_value) == "number" then value = wf.struct_value end
                local bytes = sf.bytes or wf.wire_bytes
                local kind = sf.kind or wf.kind
                local lo, hi = u32_range(bytes, kind)
                seen[offset] = true
                list[#list + 1] = {
                    offset = offset,
                    name = sf.name or wf.name or string.format("off_0x%X", offset),
                    kind = kind,
                    value = value,
                    bytes = bytes,
                    min = lo,
                    max = hi,
                    sendable = true,
                }
            end
        end

        for _, wf in ipairs(row.wire_fields) do
            local offset = wf.struct_offset
            if type(wf.wire_value) == "number" and not (offset and seen[offset]) then
                local lo, hi = u32_range(wf.wire_bytes, wf.kind)
                list[#list + 1] = {
                    offset = offset,
                    name = wf.name or (offset and string.format("off_0x%X", offset)) or
                        string.format("wire @%d", wf.wire_offset or 0),
                    kind = wf.kind,
                    value = wf.wire_value,
                    bytes = wf.wire_bytes,
                    min = lo,
                    max = hi,
                    sendable = false,
                }
                if offset then seen[offset] = true end
            end
        end
    end

    return list
end

local function load_edits(row)
    edits = {}
    for _, f in ipairs(editable_fields(row)) do
        if f.sendable and f.offset then
            edits[f.offset] = f.value
        end
    end
    edited_for = row.seq
end

local function send_row(row, dry)
    local ok, why = is_sendable(row)
    if not ok then
        say("error", tostring(why))
        return
    end
    if not dry and not cfg.arm_send then
        say("warning", "Sending is locked. Turn on 'Allow sending' first.")
        return
    end

    local fields = {}
    local count = 0
    for offset, value in pairs(edits) do
        fields[offset] = value
        count = count + 1
    end

    local r, err = core.net.send(row.opcode, count > 0 and fields or nil, { dry_run = dry or nil })
    if not r then
        local reason = tostring(err)
        local hint = ""
        if reason:find("inproc", 1, true) or reason:find("allow_inproc", 1, true) then
            hint = "  The host setting host.allow_inproc is off, so nothing can be sent."
        elseif reason:find("not_in_game", 1, true) then
            hint = "  You have to be in game."
        elseif reason:find("bad_arg", 1, true) then
            hint = "  That field is not one this message takes; reset the edits."
        end
        say("error", (dry and "Dry run refused: " or "Send refused: ") .. reason .. hint)
        return
    end

    if dry then
        say("info", string.format("Dry run ok: %d bytes  %s", r.size or 0, tostring(r.hex)))
    else
        say("success", string.format("Sent %s (opcode %d)", label_of(row), row.opcode))
    end
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    if capturing then drain() end
end

function on_workspace()
    local kit = core.ui.kit
    local status = core.net.capture_status()

    local seen_in = (status and status.seen_in) or 0
    local seen_out = (status and status.seen_out) or 0

    local theme = core.ui.theme()
    kit.pill(capturing and "capturing" or "stopped", {
        color = capturing and theme.success or theme.muted,
    })
    kit.same_line()
    kit.text(string.format(
        "%d held  |  %d in / %d out seen  |  %d dropped  |  sending %s",
        #rows, seen_in, seen_out, (status and status.dropped) or 0,
        cfg.arm_send and "ARMED" or "locked"), { muted = true })

    if note and (now() - note_at) < 20000 then
        kit.text(note, { muted = note_kind == "info" })
    end

    kit.card("Packets", function()
        local list = frozen_list or visible_rows()

        if frozen_list then
            if kit.button("Resume live", { kind = "ghost", icon = icon("play") }) then
                frozen_list = nil
                selected = nil
            end
            kit.same_line()
            kit.text(string.format("held at %d rows", #list), { muted = true })
        elseif capturing then
            kit.text("Live. Click a row to hold the list still.", { muted = true })
        end

        if #list > 0 then
            kit.same_line()
            if kit.button("Hide these opcodes", { kind = "ghost", icon = icon("eye-off") }) then
                local n = 0
                for _, row in ipairs(list) do
                    if not blocked[row.opcode] then
                        blocked[row.opcode] = true
                        n = n + 1
                    end
                end
                frozen_list = nil
                selected = nil
                save()
                say("info", "Hid " .. n .. " more opcodes.")
            end
            kit.tooltip("Adds every opcode shown here to the hidden list")
            kit.same_line()
            if kit.button("Clear rows", { kind = "ghost", icon = icon("eraser") }) then
                rows = {}
                frozen_list = nil
                selected = nil
                edited_for = nil
                say("info", "Cleared the captured rows; filters kept.")
            end
            kit.tooltip("Drops what was captured and keeps the filter and hidden list")
        end

        kit.space(4)

        if #list == 0 then
            kit.empty(icon("inbox") or "activity", "Nothing captured",
                capturing and "Waiting for traffic." or "Press Start to arm the capture.")
            return
        end

        local clicked = kit.list("packets", #list, function(i)
            local row = list[i]
            local out = row.direction == "outgoing"
            return {
                title = label_of(row),
                detail = string.format("%s  opcode %d  %d B",
                    out and "OUT" or "IN", row.opcode, row.raw_len or 0),
                icon = icon(out and "arrow-up" or "arrow-down"),
                accent = row.name ~= nil,
            }
        end, { rows = cfg.page_rows, fill = true, selected = selected and selected.index or nil })

        if clicked and list[clicked] then
            frozen_list = list
            selected = { index = clicked, row = list[clicked] }
            load_edits(list[clicked])
        end
    end)

    kit.space(8)

    kit.columns({ 3, 2 }, function(col)
        if col == 1 then
            kit.card("Capture", function()
                if capturing then
                    if kit.button("Stop", { kind = "danger", icon = icon("square") }) then
                        stop_capture()
                    end
                else
                    if kit.button("Start", { kind = "primary", icon = icon("play") }) then
                        start_capture()
                    end
                end
                kit.same_line()
                if kit.button("Clear", { kind = "ghost", icon = icon("trash-2") }) then
                    rows = {}
                    selected = nil
                    frozen_list = nil
                    edited_for = nil
                end

                kit.space(6)
                kit.field("Direction", function()
                    local names = { "Both", "Incoming", "Outgoing" }
                    local keys = { "both", "in", "out" }
                    local index = 1
                    for i, k in ipairs(keys) do
                        if cfg.dir == k then index = i end
                    end
                    local ch, pick = kit.segmented("dir", names, index)
                    if ch then
                        cfg.dir = keys[pick]
                        save()
                        if capturing then
                            core.net.capture_stop()
                            start_capture()
                        end
                    end
                end)
                kit.field("Show incoming", function()
                    local ch, v = kit.toggle("showin", cfg.show_in)
                    if ch then
                        cfg.show_in = v
                        save()
                    end
                end)
                kit.field("Show outgoing", function()
                    local ch, v = kit.toggle("showout", cfg.show_out)
                    if ch then
                        cfg.show_out = v
                        save()
                    end
                end)
                kit.field("Keep", function()
                    local ch, v = kit.number("keep", cfg.keep, { min = 100, max = MAX_ROWS, step = 100 })
                    if ch then
                        cfg.keep = v
                        save()
                    end
                end, { detail = "Rows held before the oldest drop off" })
                kit.field("Rows per page", function()
                    local ch, v = kit.number("pagerows", cfg.page_rows, { min = 5, max = 30 })
                    if ch then
                        cfg.page_rows = v
                        save()
                    end
                end)
                kit.field("Filter", function()
                    local ch, v = kit.input("filter", filter_text, { hint = "name or opcode number" })
                    if ch then
                        filter_text = v
                        frozen_list = nil
                    end
                end)
            end)
        else
            local row = selected and selected.row or nil
            if not row then
                kit.card("Detail", function()
                    kit.empty(icon("file-search") or "activity", "No packet selected",
                        "Pick a row to see its fields and bytes.")
                end)
                return
            end

            if edited_for ~= row.seq then load_edits(row) end

            kit.card(label_of(row), function()
                kit.kv("Direction", row.direction)
                kit.kv("Opcode", string.format("%d  (0x%04X)", row.opcode, row.opcode))
                kit.kv("Size", (row.raw_len or 0) .. " B")
                if row.role then kit.kv("Role", row.role) end

                if not row.name then
                    kit.space(4)
                    kit.text("This opcode has no name in the SDK's tables.", { muted = true })
                end
                if row.truncated then
                    kit.space(4)
                    kit.callout("warning", "The capture truncated this packet, so its bytes are incomplete.")
                end

                kit.space(6)
                if kit.button("Hide this opcode", { kind = "ghost", icon = icon("eye-off") }) then
                    blocked[row.opcode] = true
                    selected = nil
                    frozen_list = nil
                    save()
                end
            end)

            if selected then
                kit.card("Fields", function()
                    local fields = editable_fields(row)
                    if #fields == 0 then
                        kit.text("Nothing decoded for this opcode; read the bytes below.", { muted = true })
                        return
                    end
                    for _, f in ipairs(fields) do
                        local where = f.offset and string.format("@0x%X", f.offset) or "wire only"
                        local detail = string.format("%s  %s  %d B%s",
                            f.kind or "?", where, f.bytes or 0,
                            f.sendable and "" or "  (not sent)")

                        if f.sendable then
                            kit.field(f.name, function()
                                local current = edits[f.offset]
                                if type(current) ~= "number" then current = f.value end
                                local ch, v = kit.number("f" .. row.seq .. "_" .. f.offset, current, {
                                    min = f.min,
                                    max = f.max,
                                })
                                if ch then edits[f.offset] = v end
                            end, { detail = detail, changed = edits[f.offset] ~= f.value })
                        else
                            kit.field(f.name, function()
                                kit.text(tostring(f.value), { mono = true, muted = true })
                            end, { detail = detail })
                        end
                    end

                    kit.space(6)
                    if kit.button("Reset edits", { kind = "ghost", icon = icon("rotate-ccw") }) then
                        load_edits(row)
                    end
                end)

                kit.card("Resend", function()
                    local ok, why = is_sendable(row)
                    if not ok then
                        kit.callout("info", tostring(why))
                        return
                    end

                    kit.callout("warning",
                        "A sent message reaches the real server on your account.")
                    kit.space(4)
                    kit.field("Allow sending", function()
                        local ch, v = kit.toggle("arm", cfg.arm_send)
                        if ch then
                            cfg.arm_send = v
                            save()
                        end
                    end, { detail = "While off every button stays a dry run", changed = cfg.arm_send })

                    kit.space(6)
                    if kit.button("Dry run", { icon = icon("beaker") }) then
                        send_row(row, true)
                    end
                    kit.same_line()
                    if kit.button("Send edited", { kind = "danger", icon = icon("send") }) then
                        send_row(row, false)
                    end
                    kit.same_line()
                    if kit.button("Resend original", { kind = "danger", icon = icon("repeat") }) then
                        load_edits(row)
                        send_row(row, false)
                    end
                end)

                kit.card("Bytes", function()
                    kit.text(hex_dump(row.bytes), { mono = true })
                end)
            end
        end
    end)

    if next(blocked) then
        kit.space(8)
        kit.card("Hidden opcodes", function()
            local ops = {}
            for op in pairs(blocked) do ops[#ops + 1] = op end
            table.sort(ops)

            local labels = {}
            for i, op in ipairs(ops) do labels[i] = tostring(op) end

            local removed = kit.chips("blocked", labels)
            if removed and ops[removed] then
                blocked[ops[removed]] = nil
                save()
            end
        end)
    end
end

function on_unload()
    if capturing then core.net.capture_stop() end
    save()
end

load()
