local Find = {}
Find.__index = Find

local MAX_DEPTH = 14
local MAX_TEXTS = 80

function Find.child(path, index)
    local out = table.clone(path)
    out[#out + 1] = index
    return out
end

function Find.read(path, children)
    return core.game_ui.get_element(#path == 0 and "" or path, children and { children = true } or nil)
end

function Find.new(match, opts)
    opts = opts or {}
    return setmetatable({
        match = match, first = opts.first == true, reads = opts.reads or 8, max_reads = opts.max_reads or 1500, max_children = opts.max_children or 200,
        queue = { {} }, head = 1, hits = {}, texts = {}, big = {},
    }, Find)
end

function Find:step()
    for _ = 1, self.reads do
        local path = self.queue[self.head]
        if not path or self.head > self.max_reads then return true end
        self.head += 1
        local el = Find.read(path, true)
        for _, c in ipairs(el and el.children or {}) do
            local text = type(c.text) == "string" and c.text or ""
            if c.on_screen == true and text ~= "" then
                if type(c.rect) == "table" and (c.rect.w or 0) > 0 and self.match(text) then
                    self.hits[#self.hits + 1] = { path = Find.child(path, c.index), rect = c.rect, text = text }
                    if self.first then return true end
                end
                if #self.texts < MAX_TEXTS then self.texts[#self.texts + 1] = table.concat(path, "/") .. "/" .. c.index .. "=" .. text:sub(1, 30):gsub("%c", " ") end
            end
            local n = c.child_count or 0
            if c.visible and n > self.max_children then self.big[#self.big + 1] = table.concat(path, "/") .. "/" .. c.index .. ":" .. n end
            if c.visible and n > 0 and n <= self.max_children and #path < MAX_DEPTH then self.queue[#self.queue + 1] = Find.child(path, c.index) end
        end
    end
    return false
end

function Find:report()
    return (self.head - 1) .. " elements read, too big: " .. table.concat(self.big, " ") .. ", texts: " .. table.concat(self.texts, " | ")
end

return Find
