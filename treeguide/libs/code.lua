local Graph = require("graph")

local Code = { ANY = -1 }

local ENTITY = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'" }
local FILE = "import.bin"
local CODE_MIN = 40
local WISH = { str = "strength", dex = "dexterity", int = "intelligence" }

local digits = {}
for i, c in ipairs({ ("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"):byte(1, -1) }) do digits[c] = i - 1 end
digits[("+"):byte()], digits[("-"):byte()], digits[("/"):byte()], digits[("_"):byte()] = 62, 62, 63, 63

local function attrs(tag)
    local out = {}
    for k, v in tag:gmatch('([%w_]+)="([^"]*)"') do out[k] = v:gsub("&(%a+);", ENTITY) end
    return out
end

local function bytes_of(code)
    local n = #code
    local out = buffer.create(n * 3 // 4 + 3)
    local bits, have, at = 0, 0, 0
    for i = 1, n do
        local d = digits[code:byte(i)]
        if not d then return nil end
        bits, have = bits * 64 + d, have + 6
        if have >= 8 then
            have -= 8
            local unit = 2 ^ have
            local byte = bits // unit
            buffer.writeu8(out, at, byte)
            bits -= byte * unit
            at += 1
        end
    end
    return buffer.readstring(out, 0, at)
end

function Code.xml(text)
    local code = tostring(text or ""):gsub("%s+", "")
    if code == "" then return nil, "The clipboard is empty. Copy the code in Path of Building first." end
    if code:find("^https?:") or code:find("^pobb%.in") then return nil, "That is a link. I need the long code itself." end
    code = code:gsub("=+$", "")
    local packed = #code >= CODE_MIN and bytes_of(code) or nil
    if not packed then return nil, "This is not a Path of Building code." end
    local ok, why = core.storage.export_file(FILE, packed, { binary = true })
    if not ok then return nil, "The code could not be unpacked: " .. tostring(why) end
    local xml = core.storage.read_export(FILE, { compressed = true })
    if type(xml) ~= "string" then return nil, "This code is damaged. Copy it again, all of it." end
    if not xml:find("<PathOfBuilding2", 1, true) then return nil, xml:find("<PathOfBuilding", 1, true) and "This is a Path of Exile 1 build." or "This is not a Path of Building code." end
    return xml
end

local function plain(title)
    return (title:gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", ""):match("^%s*(.-)%s*$"))
end

local function each(list, fn)
    for id in (list or ""):gmatch("%d+") do fn(Graph.base(tonumber(id))) end
end

function Code.read(xml)
    local head = attrs(xml:match("<Build ([^>]*)>") or "")
    local from = xml:find("<Tree[ >]")
    local _, to = xml:find("</Tree>", from or 1, true)
    if not from or not to then return nil, "This build has no passive tree in it." end
    local tree = xml:sub(from, to)
    local build = { class = head.className or "?", level = tonumber(head.level) or 1, specs = {} }
    local active = tonumber(attrs(tree:match("^<Tree([^>]*)>") or "").activeSpec) or 1
    for tag, body in tree:gmatch("<Spec([^>]*)>(.-)</Spec>") do
        local a = attrs(tag)
        local set, attr, unknown, size = {}, {}, 0, 0
        each(a.nodes, function(id)
            local n = Graph.node[id]
            if not n then unknown += 1 elseif not n.start and not set[id] then set[id] = 0 size += 1 end
        end)
        for n, inner in body:gmatch("<WeaponSet(%d)([^>]*)>") do
            each(attrs(inner).nodes, function(id)
                if Graph.node[id] and not Graph.node[id].start then
                    if not set[id] then size += 1 end
                    set[id] = tonumber(n)
                end
            end)
        end
        local picks = attrs(body:match("<AttributeOverride([^>]*)>") or "")
        for short, full in pairs(WISH) do each(picks[short .. "Nodes"], function(id) if set[id] then attr[id] = full end end) end
        build.specs[#build.specs + 1] = { title = a.title and plain(a.title) ~= "" and plain(a.title) or "Tree " .. #build.specs + 1, set = set, attr = attr, unknown = unknown, size = size }
    end
    local best = build.specs[active] and active or 1
    if build.specs[best] and build.specs[best].size == 0 then
        for i, s in ipairs(build.specs) do
            if s.size > build.specs[best].size then best = i end
        end
    end
    build.active = best
    if not build.specs[best] or build.specs[best].size == 0 then return nil, "The passive tree in this build is empty." end
    return build
end

function Code.is_planner(text)
    return type(text) == "string" and text:find("^%s*{") ~= nil
end

function Code.planner(text)
    local ok, d = pcall(core.http.json_decode, text)
    if not ok or type(d) ~= "table" then return nil, "This build text is damaged. Copy it again, all of it." end
    if type(d.passives) ~= "table" or #d.passives == 0 then return nil, "This build has no passive tree in it." end
    local class = Graph.asc_class[tostring(d.ascendancy or "")]
    if not class then return nil, "This build does not name its ascendancy, so I cannot tell the class." end
    local seen, order, attr, unknown, doubled = {}, {}, {}, 0, false
    for _, p in ipairs(d.passives) do
        local id = type(p) == "table" and Graph.by_key[p.id or ""]
        if not id then unknown += 1
        elseif not Graph.node[id].start then
            local s = seen[id]
            if not s then
                s = { shared = 0, sets = 0 }
                seen[id] = s
                order[#order + 1] = id
            end
            local tag = tonumber(p.weapon_set) or 0
            if tag == 0 then
                s.shared += 1
                doubled = doubled or s.shared > 1
            elseif s.tag ~= tag then
                s.tag = tag
                s.sets += 1
            end
            local wish = type(p.additional_text) == "string" and p.additional_text:lower():match("allocate (%a+)")
            if wish == "strength" or wish == "dexterity" or wish == "intelligence" then attr[id] = wish end
        end
    end
    local set = {}
    for _, id in ipairs(order) do
        local s = seen[id]
        local listed = s.shared
        if doubled and Graph.node[id].attribute then listed -= 1 end
        set[id] = (listed > 0 or s.sets > 1) and 0 or s.tag or Code.ANY
    end
    local title = type(d.name) == "string" and plain(d.name) or ""
    return { class = class, active = 1, specs = { { title = title ~= "" and title or "Build", set = set, attr = attr, unknown = unknown, size = #order } } }
end

function Code.pack(build)
    local out = { class = build.class, level = build.level, active = build.active, specs = {} }
    for i, s in ipairs(build.specs) do
        local parts = {}
        for id, tag in pairs(s.set) do parts[#parts + 1] = id .. ":" .. tag .. ":" .. (s.attr[id] or "-") end
        out.specs[i] = { title = s.title, nodes = table.concat(parts, " "), unknown = s.unknown }
    end
    return out
end

function Code.unpack(saved)
    if type(saved) ~= "table" or type(saved.specs) ~= "table" or #saved.specs == 0 then return nil end
    local build = { class = saved.class, level = saved.level, active = saved.active, specs = {} }
    for i, s in ipairs(saved.specs) do
        local spec = { title = s.title, set = {}, attr = {}, unknown = s.unknown or 0, size = 0 }
        for id, tag, pick in s.nodes:gmatch("(%d+):(%-?%d):(%S+)") do
            id = tonumber(id)
            if Graph.node[id] then
                spec.set[id], spec.attr[id] = tonumber(tag), pick ~= "-" and pick or nil
                spec.size += 1
            end
        end
        build.specs[i] = spec
    end
    return build.specs[build.active] and build or nil
end

return Code
