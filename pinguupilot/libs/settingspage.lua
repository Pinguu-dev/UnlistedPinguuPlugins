local W = require("bot.widgets")

local S = {}

local kit = core.ui.kit

local MODES = { "Hold", "Toggle", "Always on", "Off" }
local TARGETS = { "Highest rarity", "Closest to me", "Closest to my mouse" }
local ORDER = { "One after the other", "Always the top skill first" }
local PACKS = { "Only when the rarity is equal", "Can beat a higher rarity" }
local KEYLESS_MODE = 2
local RESET = {
    "combat_key", "combat_mode", "travel_key", "travel_mode", "rotation_key",
    "target_mode", "range", "sticky", "los", "attackable", "boss_ready", "pause_no_target", "pack", "pack_radius", "pack_mode", "pack_beats",
    "rotation_mode", "auto_swap", "hideout", "background", "key_fallback", "use_combos", "debug_log",
    "overlay", "overlay_combat", "overlay_x", "overlay_y", "overlay_width", "hud", "range_circle", "target_circle",
}

local confirm = false

local function number(el, label, min, max, unit, detail)
    kit.field(label, function()
        local ch, v = kit.number(el:id(), el:get(), { min = min, max = max, unit = unit })
        if ch then el:set(v) end
    end, { detail = detail })
end

local function choice(el, label, options, detail)
    kit.field(label, function()
        local ch, i = kit.dropdown(el:id(), options, el:get() + 1)
        if ch then el:set(i - 1) end
    end, { detail = detail })
end

local function hotkey(key, mode, label, detail)
    kit.field(label, function()
        local ch, i = kit.dropdown(mode:id(), MODES, mode:get() + 1, { width = 120 })
        if ch then mode:set(i - 1) end
        if mode:get() < KEYLESS_MODE then
            kit.same_line()
            W.setting_key(key)
        end
    end, { detail = detail, wide = true })
end

local function keys_card(s)
    kit.card("Keys", function()
        hotkey(s.combat_key, s.combat_mode, "Manual combat", "Orbwalker / manual combat only")
        hotkey(s.travel_key, s.travel_mode, "Manual travel", "Cursor-directed travel only; Mapbot has its own navigation")
        kit.field("Next rotation", function() W.setting_key(s.rotation_key) end, { detail = "Switches the manual combat rotation only", wide = true })
        W.setting_toggle(s.orb_link_combat,"Combat follows Orbwalker key")
        W.setting_toggle(s.orb_link_travel,"Travel follows Orbwalker key")
    end)
end

local function routing_card(config,touch)
    if not config then return end
    kit.card("Independent rotations",function()
        local function pick(field,label,filter)
            local names,ids,index={}, {}, 1
            for _, r in ipairs(config.rotations) do
                if filter(r) then
                    names[#names+1]=r.name or "Rotation"; ids[#ids+1]=r.uid
                    if r.uid==config[field] then index=#ids end
                end
            end
            if #ids==0 then return end
            kit.field(label,function()
                local ch,i=kit.dropdown(field,names,index)
                if ch then config[field]=ids[i]; touch() end
            end)
        end
        pick("mapbot_rotation","Mapbot mapping",function(r) return not r.travel_only end)
        pick("mapbot_boss_rotation","Mapbot rares / bosses",function(r) return not r.travel_only end)
        pick("travel_rotation","Manual travel rotation",function(r) return not r.mapbot_only end)
    end)
end

local function target_card(s)
    kit.card("Who to attack", function()
        choice(s.target_mode, "Attack first", TARGETS)
        number(s.range, "Search range", 5, 150, "cells")
        W.setting_toggle(s.sticky, "Stay on the target", "Until it dies or gets out of reach")
        W.setting_toggle(s.los, "Only what I can see", "Nothing behind walls")
        W.setting_toggle(s.attackable, "Skip what cannot be hurt")
        W.setting_toggle(s.boss_ready, "Wait for a hittable boss", "Requires a visible boss life bar and a damageable target")
        W.setting_toggle(s.pause_no_target, "Wait inside boss rooms", "Pauses Combat and Always on Travel in recognized boss rooms until a hittable boss appears; explicit travel still works")
        W.setting_toggle(s.pack, "Prefer big packs")
        kit.reveal("pack_options", s.pack:get() == true, function()
            number(s.pack_radius, "Pack size", 5, 50, "cells", "Monsters this close together count as one pack")
            choice(s.pack_mode, "A big pack", PACKS)
            kit.reveal("pack_beats", s.pack_mode:get() == 1, function()
                number(s.pack_beats, "Extra monsters needed", 2, 30, nil, "To outweigh one step of rarity")
            end)
        end)
    end)
end

local function fight_card(s)
    kit.card("How to fight", function()
        choice(s.rotation_mode, "Skill order", ORDER)
        W.setting_toggle(s.auto_swap, "Swap weapons for a skill", "When it needs the other weapon set")
        W.setting_toggle(s.hideout, "Also in the hideout")
        W.setting_toggle(s.background, "Also in the background", "Keeps fighting while this window is open")
        W.setting_toggle(s.key_fallback, "Use backup keys", "When direct casting is blocked")
        W.setting_toggle(s.use_combos, "Use combos", "Skills in a fixed order, step by step. Adds a Combos tab")
        W.setting_toggle(s.debug_log, "Write every cast to the log", "Only for finding problems")
    end)
end

local function screen_card(s)
    kit.card("On the screen", function()
        W.setting_toggle(s.target_circle, "Mark my target")
        W.setting_toggle(s.range_circle, "Show my attack range")
        W.setting_toggle(s.hud, "Info panel")
        W.setting_toggle(s.overlay, "Rotation overlay", "Your skills next to the fight")
        kit.reveal("overlay_options", s.overlay:get() == true, function()
            W.setting_toggle(s.overlay_combat, "Only while Combat is on")
            number(s.overlay_x, "From the left", 0, 3840, "px")
            number(s.overlay_y, "From the top", 0, 2160, "px")
            number(s.overlay_width, "Width", 220, 520, "px")
        end)
    end)
end

local function reset_row(s)
    if not confirm then
        if kit.button("Reset these settings", { kind = "ghost", icon = "refresh-cw" }) then confirm = true end
        return
    end
    if kit.button("Really reset", { kind = "danger", icon = "refresh-cw" }) then
        for _, key in ipairs(RESET) do s[key]:set(s[key]:default()) end
        confirm = false
    end
    kit.same_line()
    if kit.button("Keep them", { kind = "ghost" }) then confirm = false end
end

function S.draw(s,config,touch)
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            keys_card(s)
            routing_card(config,touch)
            target_card(s)
        else
            fight_card(s)
            screen_card(s)
        end
    end)
    reset_row(s)
end

return S
