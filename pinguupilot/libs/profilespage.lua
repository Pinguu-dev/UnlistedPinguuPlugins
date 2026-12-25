local Profiles = require("profiles")
local W = require("bot.widgets")

local M = {}

local kit = core.ui.kit

local NONE = "No profile"

local name_box, note, confirm = "", nil, nil

local function done(ok, why, clear)
    note, confirm = not ok and why or nil, nil
    if ok and clear then name_box = "" end
end

local function used_by(name)
    local who = {}
    for c, p in pairs(Profiles.settings().characters) do
        if p == name then who[#who + 1] = c end
    end
    table.sort(who)
    return #who > 0 and table.concat(who, ", ") or "nobody"
end

local function profile_card()
    kit.card("Your profiles", function()
        local names, current = Profiles.names(), Profiles.current()
        kit.text("A profile keeps everything: Map Bot, rotations, combos, flasks, keys and overlay. Changes are saved in the one in use.", { muted = true })
        kit.field("In use", function()
            local ch, i = kit.dropdown("profile_in_use", names, table.find(names, current) or 1)
            if ch then done(Profiles.select(names[i])) end
        end, { detail = "Picked for " .. used_by(current) })
        kit.separator()
        kit.field("Name", function()
            local _, v = kit.input("profile_name", name_box, { hint = "For a new or renamed profile" })
            name_box = v
        end)
        if kit.button("Duplicate", { kind = "primary", icon = W.icon("copy") }) then
            local name = name_box ~= "" and name_box or Profiles.free_name(current .. " copy")
            local ok, why = Profiles.duplicate(current, name)
            done(ok, why, true)
        end
        kit.tooltip("Makes a copy of " .. current .. " and goes on with the copy. Without a name it is called " .. current .. " copy")
        kit.same_line()
        if kit.button("Rename", { kind = "secondary", icon = W.icon("pencil") }) then
            local ok, why = Profiles.rename(current, name_box)
            done(ok, why, true)
        end
        kit.same_line()
        if kit.button("Start fresh", { kind = "secondary", icon = W.icon("plus") }) then
            local ok, why = Profiles.fresh(name_box)
            done(ok, why, true)
        end
        kit.tooltip("A new profile with standard settings and an empty rotation")
        if #names > 1 then
            kit.same_line()
            if confirm ~= current then
                if kit.button("Delete", { kind = "ghost", icon = W.icon("trash-2") }) then confirm = current end
            elseif kit.button("Really delete " .. current, { kind = "danger", icon = W.icon("trash-2") }) then
                done(Profiles.delete(current))
            end
        end
        if note then kit.callout("warning", note) end
    end)
end

local function trash_card()
    local trash = Profiles.settings().trash
    if #trash == 0 then return end
    kit.card("Deleted profiles", function()
        for i, t in ipairs(trash) do
            local back = false
            kit.field(i .. ". " .. t.name, function()
                back = kit.button("Bring back " .. i, { kind = "secondary", icon = W.icon("undo-2") })
            end, { detail = "Deleted " .. os.date("%d.%m. %H:%M", t.at) })
            if back then
                done(Profiles.restore(i))
                return
            end
        end
        kit.text("The last 5 are kept.", { muted = true })
    end)
end

local function character_card()
    kit.card("Characters", function()
        local c = Profiles.settings()
        W.toggle(c, "auto", "Pick the profile by character", "When you log in with another character")
        kit.reveal("own_new", c.auto == true, function()
            W.toggle(c, "own_new", "New characters get their own copy", "Off = they use the profile that is in use")
        end)
        kit.separator()
        local who = {}
        for name in pairs(c.characters) do who[#who + 1] = name end
        if Profiles.character and not c.characters[Profiles.character] then who[#who + 1] = Profiles.character end
        table.sort(who)
        if #who == 0 then kit.empty("user", "No character yet", "Log in with one and it shows up here.") end
        local options = { NONE }
        for _, n in ipairs(Profiles.names()) do options[#options + 1] = n end
        for _, name in ipairs(who) do
            kit.field(name, function()
                local ch, i = kit.dropdown("profile_of_" .. name, options, table.find(options, c.characters[name], 2) or 1)
                if ch then Profiles.link(name, i > 1 and options[i] or nil) end
            end, { detail = name == Profiles.character and "You are playing this one" or nil })
        end
    end)
end

function M.draw()
    local c = Profiles.settings()
    local auto, own = c.auto, c.own_new
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            profile_card()
            trash_card()
        else
            character_card()
        end
    end)
    if c.auto ~= auto or c.own_new ~= own then Profiles.touch() end
end

return M
