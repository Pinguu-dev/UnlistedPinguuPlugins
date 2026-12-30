local Profiles = require("profiles")
local Parts = require("bot.parts")
local W = require("bot.widgets")

local M = {}

local kit = require("kit")

local NONE = "No profile"

local new_name, other_name, other_of = "", "", nil
local note, confirm = nil, nil

local function done(where, ok, why)
    note = not ok and why and { where = where, text = why } or nil
    confirm = nil
    return ok
end

local function show_note(where)
    if note and note.where == where then kit.callout("warning", note.text) end
end

local function used_by(name)
    local who = {}
    for c, p in pairs(Profiles.settings().characters) do
        if p == name then who[#who + 1] = c end
    end
    table.sort(who)
    return #who > 0 and "For " .. table.concat(who, ", ") or "No character"
end

local function list_card(names, current)
    kit.card("Your profiles", function()
        kit.text("Click one to use it. It keeps every change you make.", { muted = true })
        local tiles = {}
        for i, name in ipairs(names) do
            local here = name == current
            tiles[i] = { icon = here and "check" or "user", title = name, text = here and "In use now" or used_by(name), selected = here }
        end
        local clicked = Parts.tiles(tiles, { min = 220, height = 56 })
        if clicked and names[clicked] ~= current then done("list", Profiles.select(names[clicked])) end
    end)
end

local function character_card(names)
    kit.card("Which character uses which profile?", function()
        local c = Profiles.settings()
        W.toggle(c, "auto", "Switch by character", "When you log in with another one")
        kit.reveal("own_new", c.auto == true, function()
            W.toggle(c, "own_new", "New characters get a copy", "Off = they use the profile in use")
        end)
        local who = {}
        for name in pairs(c.characters) do who[#who + 1] = name end
        if Profiles.character and not c.characters[Profiles.character] then who[#who + 1] = Profiles.character end
        table.sort(who)
        if #who == 0 then
            kit.empty("user", "No character yet", "Log in with one and it shows up here.")
            return
        end
        kit.section("Your characters")
        local options = { NONE }
        for _, n in ipairs(names) do options[#options + 1] = n end
        for _, name in ipairs(who) do
            kit.field(name, function()
                local ch, i = kit.dropdown("profile_of_" .. name, options, table.find(options, c.characters[name], 2) or 1)
                if ch then Profiles.link(name, i > 1 and options[i] or nil) end
            end, { detail = name == Profiles.character and "You are playing this one" or nil })
        end
    end)
end

local function new_card(current)
    kit.card("Add a profile", function()
        kit.field("Name", function()
            local _, v = kit.input("profile_name", new_name, { hint = "e.g. my second character" })
            new_name = v
        end)
        kit.space(4)
        if kit.button("Copy the one in use", { kind = "primary", icon = W.icon("copy") }) then
            local name = new_name ~= "" and new_name or Profiles.free_name(current .. " copy")
            if done("new", Profiles.duplicate(current, name)) then new_name = "" end
        end
        kit.tooltip("Copies " .. current .. " and goes on with the copy. Without a name it is called " .. current .. " copy")
        kit.same_line()
        if kit.button("Start empty", { kind = "secondary", icon = W.icon("plus") }) then
            if done("new", Profiles.fresh(new_name)) then new_name = "" end
        end
        kit.tooltip("A new profile with standard settings and no skills")
        show_note("new")
    end)
end

local function change_card(names, current)
    if other_of ~= current then other_name, other_of = "", current end
    kit.card("Change " .. current, function()
        kit.field("New name", function()
            local _, v = kit.input("profile_rename", other_name, { hint = current })
            other_name = v
        end)
        kit.space(4)
        if kit.button("Rename", { kind = "secondary", icon = W.icon("pencil") }) then done("change", Profiles.rename(current, other_name)) end
        if #names > 1 then
            kit.same_line()
            if confirm ~= current then
                if kit.button("Delete", { kind = "ghost", icon = W.icon("trash-2") }) then confirm = current end
            elseif kit.button("Really delete it", { kind = "danger", icon = W.icon("trash-2") }) then
                done("change", Profiles.delete(current))
            end
        end
        show_note("change")
    end)
end

local function trash_card()
    local trash = Profiles.settings().trash
    if #trash == 0 then return end
    kit.card("Deleted profiles", function()
        Parts.more("profile_trash", #trash == 1 and "Show the deleted profile" or "Show " .. #trash .. " deleted profiles", function()
            local back = nil
            for i, t in ipairs(trash) do
                kit.field(t.name, function()
                    core.imgui.push_id("trash_" .. i)
                    if kit.button("Bring back", { kind = "secondary", icon = W.icon("undo-2") }) then back = i end
                    core.imgui.pop_id()
                end, { detail = "Deleted " .. os.date("%d.%m. %H:%M", t.at) })
            end
            kit.text("The last 5 are kept.", { muted = true })
            if back then done("trash", Profiles.restore(back)) end
        end)
        show_note("trash")
    end)
end

function M.draw()
    local c = Profiles.settings()
    local auto, own = c.auto, c.own_new
    local names, current = Profiles.names(), Profiles.current()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            list_card(names, current)
        else
            new_card(current)
            change_card(names, current)
            character_card(names)
            trash_card()
        end
    end)
    if c.auto ~= auto or c.own_new ~= own then Profiles.touch() end
end

return M
