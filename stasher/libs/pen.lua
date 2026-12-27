local Surface = require("surface")

local Pen = {}
Pen.__index = Pen

local CACHE = 3000
local fits, kept = {}, 0

function Pen.alpha(c, a)
    return { c[1], c[2], c[3], math.floor(math.clamp(a, 0, 255)) }
end

function Pen.mix(a, b, t)
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, 255 }
end

function Pen.new(p, k, x, y)
    return setmetatable({ p = p, k = k, x = x, y = y }, Pen)
end

function Pen:rect(x, y, w, h, o)
    local k = self.k
    o.rounding = (o.rounding or 0) * k
    if o.border_width then o.border_width = math.max(1, o.border_width * k) end
    self.p:rect(self.x + x * k, self.y + y * k, w * k, h * k, o)
end

function Pen:glow(x, y, w, h, color, size, rounding)
    local k = self.k
    self.p:glow(self.x + x * k, self.y + y * k, w * k, h * k, { color = color, size = size * k, rounding = (rounding or 0) * k })
end

function Pen:circle(x, y, r, o)
    local k = self.k
    if o.border_width then o.border_width = math.max(1, o.border_width * k) end
    self.p:circle(self.x + x * k, self.y + y * k, r * k, o)
end

function Pen:arc(x, y, r, a, b, thickness, color)
    local k = self.k
    self.p:arc(self.x + x * k, self.y + y * k, r * k, a, b, { thickness = thickness * k, color = color })
end

function Pen:line(a, b, c, d, thickness, color)
    local k = self.k
    self.p:line(self.x + a * k, self.y + b * k, self.x + c * k, self.y + d * k, { thickness = math.max(1, thickness * k), color = color })
end

function Pen:poly(points, o)
    local k, out = self.k, {}
    for i, q in ipairs(points) do out[i] = { self.x + q[1] * k, self.y + q[2] * k } end
    o.thickness = (o.thickness or 0) * k
    self.p:polyline(out, o)
end

function Pen:text(x, y, text, size, color, align, font)
    local k = self.k
    self.p:text(self.x + x * k, self.y + y * k, text, { size = size * k, color = color, align = align, font = font })
end

function Pen:icon(x, y, name, size, color)
    local k = self.k
    self.p:icon(self.x + x * k, self.y + y * k, name, { size = size * k, color = color })
end

function Pen:image(x, y, path, size, a)
    local k = self.k
    self.p:image(self.x + x * k, self.y + y * k, path, { width = size * k, height = size * k, tint = { 255, 255, 255, math.floor(a or 255) } })
end

local function keep(id, value)
    if kept >= CACHE then fits, kept = {}, 0 end
    fits[id] = value
    kept += 1
    return value
end

function Pen:width(text, size, font)
    local id = "w|" .. text .. "|" .. size .. "|" .. self.k .. (font or "")
    return fits[id] or keep(id, (self.p:measure(text, { size = size * self.k, font = font })) / self.k)
end

function Pen:fit(text, limit, size, font)
    local id = text .. "|" .. limit .. "|" .. size .. "|" .. self.k .. (font or "")
    local hit = fits[id]
    if hit then return hit end
    local out = text
    if self:width(text, size, font) > limit then
        local n = utf8.len(text) or 0
        repeat
            n -= 1
            out = text:sub(1, utf8.offset(text, n + 1) - 1):gsub("%s+$", "") .. "…"
        until n <= 1 or self:width(out, size, font) <= limit
    end
    return keep(id, out)
end

function Pen:wrap(text, limit, size, font)
    local id = "2|" .. text .. "|" .. limit .. "|" .. size .. "|" .. self.k .. (font or "")
    local hit = fits[id]
    if hit then return hit end
    local first, rest = "", text
    while rest ~= "" do
        local word, after = rest:match("^(%S+)%s*(.*)$")
        local try = first == "" and word or first .. " " .. word
        if first ~= "" and self:width(try, size, font) > limit then break end
        first, rest = try, after
    end
    return keep(id, { self:fit(first, limit, size, font), rest ~= "" and self:fit(rest, limit, size, font) or nil })
end

function Pen:hit(x, y, w, h)
    local k = self.k
    return Surface.hit(self.x + x * k, self.y + y * k, w * k, h * k)
end

function Pen:repeats(x, y, w, h, now)
    local k = self.k
    return Surface.repeats(self.x + x * k, self.y + y * k, w * k, h * k, now)
end

function Pen:scroll(x, y, w, h)
    local k = self.k
    return Surface.scroll(self.x + x * k, self.y + y * k, w * k, h * k)
end

return Pen
