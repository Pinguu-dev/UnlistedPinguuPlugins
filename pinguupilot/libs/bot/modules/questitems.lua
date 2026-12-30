local M = {
    id = "questitems",
    name = "Quest Items",
    icon = "book-open",
    scope = "town",
    text = "Reads Atlas skill books from your inventory so the Atlas passive points are granted.",
    defaults = { enabled = true, atlas_books = true },
}

local PREFIX = "Metadata/Items/QuestItems/SkillBooks/AtlasSkillBook"
local tries = {}

local function books()
    local out = {}
    for _, row in ipairs(core.inventory.get_items("main") or {}) do
        local k = tostring(row.item_id or row.id)
        if tostring(row.id or ""):sub(1, #PREFIX) == PREFIX and (tries[k] or 0) < 5 then out[#out + 1] = row end
    end
    return out
end

function M.need(ctx)
    return ctx.mcfg(M.id).atlas_books ~= false and #books() > 0
end

function M.run(ctx)
    local list = books()
    if #list == 0 then return "done" end
    local row = list[1]
    if ctx.act.every("questitems_use", 800, ctx.now) then
        local k = tostring(row.item_id or row.id)
        tries[k] = (tries[k] or 0) + 1
        local r, why = core.inventory.use("main", row)
        if r then
            ctx.event("read " .. tostring(row.name))
        else
            return "running", "use refused: " .. tostring(why)
        end
    end
    return "running", "reading " .. tostring(row.name)
end

function M.settings(mc, W)
    W.toggle(mc, "atlas_books", "Atlas books", "For points in the Atlas tree")
end

return M
