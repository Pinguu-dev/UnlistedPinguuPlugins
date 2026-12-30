local ui = core.ui
local kit = core.ui.kit
local Poe = require("poe")
local BuffBook = require("buffbook")
local Travel = require("travel")
local Registry = require("handlers.registry")
local Bot = require("bot.init")
local BotUI = require("bot.ui")
local Picker = require("bot.picker")

for _, err in ipairs(Registry.Errors) do core.log_warning("Co-Pilot: handler failed to load: " .. err) end
core.log("Co-Pilot: " .. #Registry.List .. " skill handlers loaded")

local P_GENERAL = "General"
local P_KEYS = "Hotkeys"
local P_TARGET = "Targeting"
local P_FLASKS = "Flasks"
local P_OVERLAY = "Overlay"
local P_ORB = "Orbwalker"

local LOS_CHECKS = 8
local FLASK_COOLDOWN_MS = 250
local CATALOG_REFRESH_MS = 2000
local PATH_REFRESH_MS = 200
local SERVER_CONFIRM_TIMEOUT_MS = 600
local GRID_TO_WORLD = 250 / 23
local RANK = { normal = 1, magic = 2, rare = 3, unique = 4 }
local MODES = { "Hold", "Toggle", "Always on", "Off" }
local RARITY_NAMES = { "Normal", "Magic", "Rare", "Unique" }
local TARGET_OPTIONS = { "Handler decides", "Myself", "Enemy position", "In front", "Away", "My cursor" }
local AWAY_DISTANCE = 25
local FRONT_DISTANCE = 3
local KEY_OPTIONS = { "No key", "Left mouse", "Middle mouse", "Right mouse", "Q", "W", "E", "R", "T", "F", "1", "2", "3", "4", "5" }
local KEY_VK = { 0, 0x01, 0x04, 0x02, 0x51, 0x57, 0x45, 0x52, 0x54, 0x46, 0x31, 0x32, 0x33, 0x34, 0x35 }
local MOUSE_BUTTONS = { [1] = "left", [2] = "right", [4] = "middle" }

local s = {
    hideout = ui.checkbox{ id = "hideout", label = "Also active in hideout", panel = P_GENERAL, default = true },
    background = ui.checkbox{ id = "background", label = "Keep fighting while the game is in the background or the overlay is open", panel = P_GENERAL, default = true,
        tooltip = "Direct casting works without focus. Fallback keys still need the game in front" },
    key_fallback = ui.checkbox{ id = "key_fallback", label = "Press the skill's key when direct casting is blocked", panel = P_GENERAL, default = true,
        tooltip = "Direct casting (core.combat.use_skill) needs the game's context. While it is refused, a skill or step with a key set is pressed with the mouse on the enemy" },
    hud = ui.checkbox{ id = "hud", label = "Show HUD panel", panel = P_GENERAL, default = true },
    hide_paused_ui = ui.checkbox{ id = "hide_paused_ui", label = "Hide Co-Pilot and Map Bot overlays while paused or stopped", panel = P_GENERAL, default = true,
        tooltip = "Hides both game HUDs, rotation and navigation markers while stopped, panic-paused, game-paused, on a break or paused by loss of focus. Settings and inventory locks stay available." },
    range_circle = ui.checkbox{ id = "range_circle", label = "Draw attack range around character", panel = P_GENERAL, default = false },
    target_circle = ui.checkbox{ id = "target_circle", label = "Mark current target", panel = P_GENERAL, default = true },

    use_combos = ui.checkbox{ id = "use_combos", label = "Use combos", panel = P_GENERAL, default = false },
    combat_key = ui.keybind{ id = "combat_key", label = "Combat key", panel = P_KEYS, default = 0x06 },
    combat_mode = ui.dropdown{ id = "combat_mode", label = "Combat mode", panel = P_KEYS, options = MODES, default = 0 },
    travel_key = ui.keybind{ id = "travel_key", label = "Travel key (movement skills to the cursor)", panel = P_KEYS, default = 0 },
    orb_key = ui.keybind{ id = "orb_key", label = "Orbwalker (hold: walk to the cursor)", panel = P_ORB, default = 0,
        tooltip = "While held the character keeps walking to the cursor; your rotation keeps casting when the combat key is on" },
    orb_link_combat = ui.checkbox{ id="orb_link_combat", label="Combat uses Orbwalker key", panel=P_ORB, default=true },
    orb_link_travel = ui.checkbox{ id="orb_link_travel", label="Travel uses Orbwalker key", panel=P_ORB, default=true },
    orb_roll = ui.checkbox{ id = "orb_roll", label = "Orbwalker: keep dodge rolling", panel = P_ORB, default = false },
    orb_roll_to = ui.dropdown{ id = "orb_roll_to", label = "Orbwalker: roll towards", panel = P_ORB, options = { "Cursor", "Nearest attackable enemy" }, default = 0 },
    orb_stop = ui.slider_int{ id = "orb_stop", label = "Orbwalker: stop within (cells of the cursor)", panel = P_ORB, default = 4, min = 0, max = 30 },
    travel_mode = ui.dropdown{ id = "travel_mode", label = "Travel mode", panel = P_KEYS, options = MODES, default = 0 },
    flask_key = ui.keybind{ id = "flask_key", label = "Flask key", panel = P_FLASKS, default = 0x06 },
    rotation_key = ui.keybind{ id = "rotation_key", label = "Next rotation key", panel = P_KEYS, default = 0 },
    flask_mode = ui.dropdown{ id = "flask_mode", label = "Flask mode", panel = P_FLASKS, options = MODES, default = 2 },

    rotation_mode = ui.dropdown{ id = "rotation_mode", label = "Rotation order", panel = P_TARGET,
        options = { "Cycle: continue after the last used skill", "Priority: always start at the top" }, default = 0 },
    range = ui.slider_int{ id = "range", label = "Target search range (cells)", panel = P_TARGET, default = 80, min = 5, max = 150 },
    target_mode = ui.dropdown{ id = "target_mode", label = "Target priority", panel = P_TARGET,
        options = { "Rarity first", "Nearest to player", "Nearest to cursor" }, default = 0 },
    pack = ui.checkbox{ id = "pack", label = "Prefer targets in bigger packs", panel = P_TARGET, default = false },
    pack_radius = ui.slider_int{ id = "pack_radius", label = "Pack radius (cells)", panel = P_TARGET, default = 20, min = 5, max = 50 },
    pack_mode = ui.dropdown{ id = "pack_mode", label = "Pack size vs. rarity", panel = P_TARGET,
        options = { "Only decides between targets of the same rarity", "A big enough pack beats a higher rarity" }, default = 0 },
    pack_beats = ui.slider_int{ id = "pack_beats", label = "Extra monsters that outweigh one rarity step", panel = P_TARGET, default = 8, min = 2, max = 30 },
    sticky = ui.checkbox{ id = "sticky", label = "Keep target while it is reachable", panel = P_TARGET, default = true },
    los = ui.checkbox{ id = "los", label = "Only targets in line of sight", panel = P_TARGET, default = true },
    auto_swap = ui.checkbox{ id = "auto_swap", label = "Swap weapon set for skills that belong to the other set", panel = P_GENERAL, default = true },
    debug_log = ui.checkbox{ id = "debug_log", label = "Log every cast to the runtime log (debugging)", panel = P_GENERAL, default = false },
    attackable = ui.checkbox{ id = "attackable", label = "Skip known no-damage targets (extra filter)", panel = P_TARGET, default = true },
    boss_ready = ui.checkbox{ id = "boss_ready", label = "Wait for a hittable boss and visible life bar", panel = P_TARGET, default = true },
    pause_no_target = ui.checkbox{ id = "pause_no_target", label = "Pause combat and automatic travel in boss rooms until the boss is ready", panel = P_TARGET, default = true },

    grace = ui.checkbox{ id = "grace", label = "Not during grace period after loading", panel = P_FLASKS, default = true },
    life_on = ui.checkbox{ id = "life_on", label = "Use life flask", panel = P_FLASKS, default = true },
    life_pct = ui.slider_int{ id = "life_pct", label = "Drink below % life", panel = P_FLASKS, default = 70, min = 1, max = 99 },
    use_es = ui.checkbox{ id = "use_es", label = "Check energy shield instead of life (Eternal Youth)", panel = P_FLASKS, default = false },
    mana_on = ui.checkbox{ id = "mana_on", label = "Use mana flask", panel = P_FLASKS, default = true },
    mana_pct = ui.slider_int{ id = "mana_pct", label = "Drink below % mana", panel = P_FLASKS, default = 50, min = 1, max = 99 },
    life_spam = ui.checkbox{ id = "life_spam", label = "Spam life flask (ignore % threshold)", panel = P_FLASKS, default = false },
    mana_spam = ui.checkbox{ id = "mana_spam", label = "Spam mana flask (ignore % threshold)", panel = P_FLASKS, default = false },
    spam_when = ui.dropdown{ id = "spam_when", label = "Spam only when", panel = P_FLASKS,
        options = { "Always", "Any enemy nearby", "Magic or better nearby", "Rare or better nearby", "Unique or boss nearby" }, default = 0 },
    spam_range = ui.slider_int{ id = "spam_range", label = "Spam: enemy within (cells)", panel = P_FLASKS, default = 60, min = 1, max = 200,
        tooltip = "Spamming only starts when an attackable enemy is this close. Needs 'Spam only when' set to something other than Always" },
    spam_ms = ui.slider_int{ id = "spam_ms", label = "Spam every (ms)", panel = P_FLASKS, default = 1000, min = 0, max = 10000, tooltip = "How often a spammed flask is used while it has charges (0 = every tick)" },
    check_buff = ui.checkbox{ id = "check_buff", label = "Wait until the flask effect has ended", panel = P_FLASKS, default = true },

    overlay = ui.checkbox{ id = "overlay", label = "Show rotation overlay", panel = P_OVERLAY, default = true },
    overlay_combat = ui.checkbox{ id = "overlay_combat", label = "Only while combat is on", panel = P_OVERLAY, default = false },
    overlay_x = ui.slider_int{ id = "overlay_x", label = "Position X", panel = P_OVERLAY, default = 24, min = 0, max = 3840 },
    overlay_y = ui.slider_int{ id = "overlay_y", label = "Position Y", panel = P_OVERLAY, default = 420, min = 0, max = 2160 },
    overlay_width = ui.slider_int{ id = "overlay_width", label = "Width", panel = P_OVERLAY, default = 300, min = 220, max = 520 },
}

if PLUGIN_ID ~= "copilot" and core.storage.get("settings_migrated") ~= true then
    local moved = 0
    for key, el in pairs(s) do
        local okG, old = pcall(core.get_setting, "lua.copilot." .. key)
        if okG and old ~= nil then
            if pcall(el.set, el, old) then moved = moved + 1 end
        end
    end
    if moved > 0 then
        core.storage.set("settings_migrated", true)
        core.log("Co-Pilot: moved " .. moved .. " settings from the old plugin id")
    end
end

local config = core.storage.get("config")
if type(config) ~= "table" then config = {} end
config.combos = config.combos or {}
config.next_uid = config.next_uid or 1
if type(config.rotations) ~= "table" or #config.rotations == 0 then
    local first = config.next_uid
    config.next_uid = first + 1
    config.rotations = { { uid = first, name = "Default", skills = config.skills or {}, auto = 0 } }
end
config.skills = nil
config.active_rotation = config.active_rotation or config.rotations[1].uid
local dirty = false

local Share = require("copilot_share")

local function publish_values()
    local snapshot = {}
    for k, el in pairs(s) do snapshot[k] = el:get() end
    Share.set("values", snapshot)
end

local function migrate(item)
    if item.handler == 2 and item.handlerName == nil then
        item.handlerName = "SnipeSkillHandler2"
        item.settings = item.settings or {}
        item.settings.releaseLeadMs = item.lead or 120
    end
    item.handler = nil
    item.lead = nil
    if item.target == nil then item.target = 1 end
end

local PRESETS = {
    {
        id = "shadow_impale_v1",
        rotations = {
            { name = "Map Clear", auto = 0, active = true, skills = {
                { id = "shroud", name = "Shroud", conditions = { { label = "I don't have buff", value = "shroud_stealth" } } },
                { id = "whirling_blades", name = "Whirling Blades", conditions = { { label = "Enemy doesn't have buff", value = "impaled_debuff" } } },
                { id = "viper_strike", name = "Viper Strike", conditions = { { label = "Enemy rarity >=", value = 3 }, { label = "Enemy has buff", value = "impaled_debuff" } } },
                { id = "blade_vortex", name = "Blade Vortex", conditions = { { label = "Enemy has buff", value = "impaled_debuff" } } },
            } },
            { name = "Boss", auto = 1, skills = {
                { id = "whirling_blades", name = "Whirling Blades", count = 3, conditions = {} },
                { id = "eclipse", name = "Eclipse", conditions = { { label = "I don't have buff", value = "eclipse" } } },
                { id = "shroud", name = "Shroud", conditions = {} },
                { id = "viper_strike", name = "Viper Strike", conditions = {} },
            } },
        },
    },
}

PRESETS[#PRESETS + 1] = {
    id = "soul_eater_boss_v1",
    apply = function(cfg)
        local function step(id, name, target, conds)
            local uid = cfg.next_uid
            cfg.next_uid = uid + 1
            return { enabled = true, uid = uid, id = id, name = name, count = 1, target = target or 1, key = 1, settings = {}, conditions = conds or {} }
        end
        local boss = nil
        for _, r in ipairs(cfg.rotations) do
            if r.name == "Boss" then boss = r end
        end
        if not boss then
            boss = { uid = cfg.next_uid, name = "Boss", auto = 1, skills = {} }
            cfg.next_uid = cfg.next_uid + 1
            cfg.rotations[#cfg.rotations + 1] = boss
        end
        boss.skills = {
            step("whirling_blades", "Whirling Blades", 1, { { label = "I have buff with stacks <=", value = "soul_eater", count = 49 } }),
        }
        if type(cfg.combos) ~= "table" or cfg.combos[1] == nil then cfg.combos = {} end
        local combo = { uid = cfg.next_uid, name = "Soul Eater burst", enabled = true, steps = {} }
        cfg.next_uid = cfg.next_uid + 1
        combo.steps = {
            step("eclipse", "Eclipse", 1, {
                { label = "I have buff with stacks >=", value = "soul_eater", count = 50 },
                { label = "Enemy rarity >=", value = 4 },
            }),
            step("shroud", "Shroud", 5, {}),
            step("viper_strike", "Viper Strike", 1, {}),
        }
        cfg.combos[#cfg.combos + 1] = combo
    end,
}

PRESETS[#PRESETS + 1] = {
    id = "eclipse_self_v1",
    apply = function(cfg)
        local function fix(list)
            for _, it in ipairs(list or {}) do
                if it.id == "eclipse" then it.target = 2 end
            end
        end
        for _, r in ipairs(cfg.rotations or {}) do fix(r.skills) end
        for _, c in ipairs(cfg.combos or {}) do fix(c.steps) end
    end,
}

PRESETS[#PRESETS + 1] = {
    id = "ready_stance_v1",
    apply = function(cfg)
        for _, r in ipairs(cfg.rotations or {}) do
            local blade = nil
            for _, it in ipairs(r.skills or {}) do
                if it.id == "channelled_bloodied_blade" then blade = it end
            end
            for _, it in ipairs(r.skills or {}) do
                if blade and it.id == "charged_slash" and it.during == nil then it.during = blade.uid end
            end
        end
    end,
}

PRESETS[#PRESETS + 1] = {
    id = "dreamer_decay_burst_v1",
    apply = function(cfg)
        for _, r in ipairs(cfg.rotations or {}) do
            local is_boss = (r.auto or 0) == 1
            local map_clear = tostring(r.name or ""):lower() == "map clear"
            if is_boss or map_clear then
                for _, it in ipairs(r.skills or {}) do
                    if it.id == "herald_of_chayula_active" then
                        local list, present, rarity, nonboss = {}, false, false, false
                        for _, cond in ipairs(it.conditions or {}) do
                            local obsolete = map_clear and not is_boss and (
                                (cond.label == "Enemy has buff" and cond.value == "decay_tracker")
                                or cond.label == "Enemy life <= %")
                            if not obsolete then list[#list + 1] = cond end
                            if cond.label == "Estimated Decay burst >= % remaining life" or cond.label == "Enemy Decay >=" then present = true end
                            if cond.label == "Enemy rarity >=" then rarity = true end
                            if cond.label == "Target is not boss" then nonboss = true end
                        end
                        if not is_boss then
                            if not rarity then list[#list + 1] = { label = "Enemy rarity >=", value = 3 } end
                            if not nonboss then list[#list + 1] = { label = "Target is not boss", value = true } end
                        end
                        if not present then list[#list + 1] = { label = "Estimated Decay burst >= % remaining life", value = 85, multiplier = 12 } end
                        it.conditions = list
                    end
                end
            end
        end
    end,
}

PRESETS[#PRESETS + 1] = {
    id = "sand_cyclone_sequence_v1",
    apply = function(cfg)
        local function item(id, name, target, range, key)
            local uid = cfg.next_uid
            cfg.next_uid += 1
            return {uid=uid, id=id, name=name, enabled=true, handlerName="SandRotationSkillHandler",
                target=target, key=key, count=1, conditions={}, settings={range=range}, live_ready=true}
        end
        local function replace(name, boss)
            local r
            for _, candidate in ipairs(cfg.rotations) do if candidate.name == name then r=candidate; break end end
            if not r then
                r={name=name,uid=cfg.next_uid}; cfg.next_uid+=1; cfg.rotations[#cfg.rotations+1]=r
            end
            r.auto=boss and 1 or 0
            r.set=0
            r.boss_impale_sequence=nil
            r.sand_sequence=true
            r.skills={
                item("snipers_mark","Sniper's Mark",1,80,8),
                item("cyclone","Cyclone",3,55,4),
                item("ancestral_cry","Ancestral Cry",2,30,9),
                item("sandblast","Sandblast",2,30,5),
                item("channelled_sand_scour","Sand Scour",3,24,6),
            }
            if not boss then r.skills[#r.skills+1]=item("rending_dash","Rending Dash",1,60,7) end
            return r
        end
        local map=replace("Map Clear",false)
        local boss=replace("Boss",true)
        for _, r in ipairs(cfg.rotations) do if r~=map and r~=boss then r.auto=0 end end
        cfg.active_rotation=map.uid
    end,
}

PRESETS[#PRESETS + 1] = {
    id="separate_mapbot_controls_v1",
    apply=function(cfg)
        local function clone(v)
            if type(v)~="table" then return v end
            local out={}; for k,x in pairs(v) do out[k]=clone(x) end; return out
        end
        local function copy_rotation(name,label,boss)
            local source
            for _, r in ipairs(cfg.rotations) do if r.name==name then source=r; break end end
            if not source then return nil end
            local r=clone(source)
            r.uid=cfg.next_uid; cfg.next_uid+=1
            r.name=label; r.mapbot_only=true; r.auto=boss and 1 or 0
            for _, it in ipairs(r.skills or {}) do it.uid=cfg.next_uid; cfg.next_uid+=1 end
            cfg.rotations[#cfg.rotations+1]=r
            return r.uid
        end
        cfg.mapbot_rotation=copy_rotation("Map Clear","Mapbot - Mapping",false)
        cfg.mapbot_boss_rotation=copy_rotation("Boss","Mapbot - Rare / Boss",true)
        local travel={uid=cfg.next_uid,name="Orbwalker - Travel",auto=0,travel_only=true,skills={}}
        cfg.next_uid+=1
        travel.skills[1]={uid=cfg.next_uid,id="rending_dash",name="Rending Dash",enabled=true,
            handlerName="TravelSkillHandler",key=7,target=1,count=1,conditions={},live_ready=true,
            settings={maxRange=45,minRange=22,minGain=10,canFly=false,notNearEnemies=true,notNearEnemiesRange=20}}
        cfg.next_uid+=1
        cfg.rotations[#cfg.rotations+1]=travel
        cfg.travel_rotation=travel.uid
        s.combat_mode:set(0); s.travel_mode:set(0)
        local orb=s.orb_key:get()
        if orb~=0 then s.combat_key:set(orb); s.travel_key:set(orb) end
    end,
}

config.presets = config.presets or {}
for _, preset in ipairs(PRESETS) do
    if not config.presets[preset.id] and preset.apply then
        config.presets[preset.id] = true
        preset.apply(config)
        core.storage.set("config", config)
        core.log("Co-Pilot: applied preset " .. preset.id)
    elseif not config.presets[preset.id] then
        config.presets[preset.id] = true
        for _, r in ipairs(preset.rotations) do
            local rot = { uid = config.next_uid, name = r.name, auto = r.auto, skills = {} }
            config.next_uid = config.next_uid + 1
            for _, sk in ipairs(r.skills) do
                rot.skills[#rot.skills + 1] = {
                    enabled = true, id = sk.id, name = sk.name, uid = config.next_uid, settings = {}, target = 1,
                    key = 1, count = sk.count, conditions = sk.conditions,
                }
                config.next_uid = config.next_uid + 1
            end
            config.rotations[#config.rotations + 1] = rot
            if r.active then config.active_rotation = rot.uid end
        end
        core.storage.set("config", config)
        core.log("Co-Pilot: added preset rotations " .. preset.id)
    end
end

for _, rot in ipairs(config.rotations) do
    rot.skills = rot.skills or {}
    for _, item in ipairs(rot.skills) do migrate(item) end
end
for _, combo in ipairs(config.combos) do
    for _, step in ipairs(combo.steps or {}) do migrate(step) end
end

local function new_uid()
    local uid = config.next_uid
    config.next_uid = uid + 1
    return uid
end

local function save()
    dirty = false
    core.storage.set("config", config)
    Share.set("config", config)
end

Share.set("config", config)
publish_values()

local current_rotation = nil
local edit_rotation_uid = nil

local function find_rotation(uid)
    for _, r in ipairs(config.rotations) do
        if r.uid == uid then return r end
    end
    return nil
end

local function manual_rotation()
    local r=find_rotation(config.active_rotation)
    if r and not r.mapbot_only and not r.travel_only then return r end
    for _, candidate in ipairs(config.rotations) do
        if not candidate.mapbot_only and not candidate.travel_only then return candidate end
    end
    return config.rotations[1]
end

local own_skills = nil

local function SK()
    local rot = current_rotation or manual_rotation()
    return own_skills and own_skills(rot) or rot.skills
end

local function edited_rotation()
    return find_rotation(edit_rotation_uid) or manual_rotation()
end

local function rotation_matches(r, row)
    local auto = r.auto or 0
    if not row or auto == 0 then return false end
    if auto == 1 then return row.boss == true end
    if auto == 2 then return row.rarity == "unique" end
    if auto == 4 then return row.rarity == "magic" or row.rarity == "rare" or row.rarity == "unique" end
    if auto == 5 then return row.rarity == "normal" end
    return row.rarity == "rare" or row.rarity == "unique"
end

local function effective_rotation(row)
    local elite=row and (row.boss==true or row.rarity=="rare" or row.rarity=="unique")
    if Bot.running then
        local r=find_rotation(elite and config.mapbot_boss_rotation or config.mapbot_rotation)
        if r then return r end
    end
    for _, r in ipairs(config.rotations) do
        if not r.mapbot_only and not r.travel_only and
            (rotation_matches(r,row) or (r.sand_sequence and r.auto==1 and elite)) then return r end
    end
    return manual_rotation()
end

local state = {
    status = "Ready",
    area_block = nil,
    area_checked = false,
    target_id = nil,
    target_name = nil,
    target_hp = nil,
    last_skill = nil,
    last_flask = nil,
    last_flask_use = {},
    last_error = nil,
    cast_note = "not tried yet",
}

local trace_last = nil

local function trace(text)
    if trace_last ~= text then
        trace_last = text
        core.log("Co-Pilot: " .. text)
    end
end

local function report(reason)
    if state.last_error ~= reason then
        state.last_error = reason
        core.log_warning("Co-Pilot: " .. tostring(reason))
    end
end

local function clean(text)
    return (text or ""):lower():match("^%s*(.-)%s*$")
end

local function new_hotkey(key, mode)
    return { key = key, mode = mode, on = false, prev = false }
end

local combat_key = new_hotkey(s.combat_key, s.combat_mode)
local travel_key = new_hotkey(s.travel_key, s.travel_mode)
local flask_key = new_hotkey(s.flask_key, s.flask_mode)

do
    local okH, saved = pcall(core.storage.get, "hotkey_resume")
    if okH and type(saved) == "table" then
        pcall(core.storage.set, "hotkey_resume", nil)
        if os.time() - (tonumber(saved.at) or 0) < 60 then
            combat_key.user = saved.combat == true
            travel_key.user = saved.travel == true
            flask_key.user = saved.flask == true
        end
    end
end

local function update_hotkey(h, focused, override_key)
    local mode = h.mode:get()
    if mode == 2 then
        h.user = true
    elseif mode == 3 then
        h.user = false
    else
        local vk = override_key or h.key:get()
        local down = focused and vk ~= 0 and core.input.is_key_down(vk)
        if mode == 0 then
            h.user = down
        else
            if down and not h.prev then h.user = not h.user end
            h.prev = down
        end
    end
    h.on = h.user == true or h.forced == true
end

local function check_area(area)
    state.area_checked = true
    state.area_block = nil
    if not area then return end
    if area:is_town() then
        state.area_block = "In town"
    elseif area:is_hideout() and not s.hideout:get() then
        state.area_block = "In hideout"
    end
end

local function blocked(input)
    local bg = (Bot.running and Bot.cfg().movement.background or not Bot.running and s.background:get()) and not s.key_fallback_only
    if not input.game_focused and not bg then return "Game not in focus" end
    if input.ui_open and not bg then return "Overlay open" end
    if input.paused then return "Paused (panic key)" end
    if input.game_paused then return "Game paused" end
    if core.game_ui.is_open("chat") == true then return "Chat open" end
    if not state.area_checked then check_area(core.object_manager.get_current_area()) end
    return state.area_block
end

local function reset_target()
    state.target_id = nil
    state.target_name = nil
    state.target_hp = nil
end

local function percent(pool)
    if not pool or not pool.max or pool.max <= 0 then return 100 end
    local usable = pool.max - (pool.reserved or 0)
    if usable <= 0 then return 100 end
    return pool.current * 100 / usable
end

local function is_instant(flask)
    local stats = flask.local_stats
    return stats ~= nil and (stats.local_flask_recovers_instantly or 0) > 0
end

local SPAM_MIN = { nil, "normal", "magic", "rare", "unique" }
local spam_gate = { at = -math.huge, ok = true }

local function spam_allowed()
    local mode = s.spam_when:get()
    if mode == 0 then return true end
    local now = core.get_update_time()
    if now - spam_gate.at < 250 then return spam_gate.ok end
    spam_gate.at = now
    local rows = require("snapshot").threats({ range = s.spam_range:get(), min_rarity = SPAM_MIN[mode + 1], limit = 10 }) or {}
    local ok = false
    for _, r in ipairs(rows) do
        local e = r.entity
        local hittable = e ~= nil and r.targetable ~= false
            and not tostring(e:get_path() or ""):find("TormentedSpirits", 1, true)
            and e:is_alive() ~= false and e:is_hostile() ~= false
            and e:is_targetable() == true and e:cannot_be_damaged() ~= true
        if hittable and (r.health_percent == nil or r.health_percent > 0) and (mode ~= 4 or r.rarity == "unique" or r.boss) then
            ok = true
            break
        end
    end
    spam_gate.ok = ok
    return ok
end

local function flask_wanted(flask, life, mana, life_running, mana_running, since)
    local check = s.check_buff:get()
    local instant = is_instant(flask)
    local spam_due = since >= s.spam_ms:get() and spam_allowed()
    if spam_due and (flask.type == "life" or flask.type == "hybrid") and s.life_spam:get() then return true end
    if spam_due and (flask.type == "mana" or flask.type == "hybrid") and s.mana_spam:get() then return true end
    if flask.type == "life" or flask.type == "hybrid" then
        if s.life_on:get() and life <= s.life_pct:get() and (instant or not check or not life_running) then return true end
    end
    if flask.type == "mana" or flask.type == "hybrid" then
        if s.mana_on:get() and mana <= s.mana_pct:get() and (instant or not check or not mana_running) then return true end
    end
    return false
end

local function has_charges(flask)
    if flask.charges == nil or flask.per_use == nil then return flask.ready ~= false end
    return flask.charges >= flask.per_use
end

local FLASK_READ_MS = 150

local function do_flasks(me, now)
    if s.grace:get() and me:has_buff("grace_period") then return end
    local vitals = me:get_vitals()
    if not vitals then return end
    if not state.flasks or now - state.flasks_at >= FLASK_READ_MS then
        state.flasks, state.flasks_at = core.flasks.get(), now
    end
    local flasks = state.flasks
    if not flasks then return end
    local life = s.use_es:get() and percent(vitals.energy_shield) or percent(vitals.life)
    local mana = percent(vitals.mana)
    local life_running = me:has_buff("flask_effect_life") == true
    local mana_running = me:has_buff("flask_effect_mana") == true
    for _, flask in ipairs(flasks) do
        local since = now - (state.last_flask_use[flask.slot] or -math.huge)
        if has_charges(flask)
            and since >= FLASK_COOLDOWN_MS
            and flask_wanted(flask, life, mana, life_running, mana_running, since) then
            local fctx = core.combat.get_context({ unattended = true })
            local okA, r, reason
            if fctx then
                okA, r, reason = pcall(core.flasks.activate, flask.slot, fctx)
            else
                okA, r, reason = true, nil, "no context"
            end
            state.flasks = nil
            local ok = okA and r ~= nil and (r.ret == nil or r.ret == 1)
            if not okA then reason = tostring(r) end
            if okA and r == nil and tostring(reason):find("unbound", 1, true) then
                ok, reason = core.flasks.use(flask.slot)
            elseif okA and r ~= nil and not ok then
                reason = "flask refused by the client"
            end
            if ok then
                state.last_flask_use[flask.slot] = now
                state.last_flask = flask.name
            else
                report(reason)
            end
            return
        end
    end
end

local function has_sight(from, row)
    if not s.los:get() then return true end
    local ray = core.nav.raycast(from, { x = row.x, y = row.y }, { layer = "projectile" })
    if not ray or not ray.blocked then return true end
    local body = row.entity and row.entity:get_object_size()
    local size = body and (body.footprint or body.size) or 0
    if size < 8 then return false end
    local x, y = Poe.edge(from.x, from.y, row.x, row.y, size)
    ray = core.nav.raycast(from, { x = x, y = y }, { layer = "projectile" })
    return not ray or not ray.blocked
end

local function scorer()
    local mode = s.target_mode:get()
    if mode == 0 then
        return function(row)
            local rank = RANK[row.rarity] or 1
            return rank * 1000 - row.distance
        end
    end
    if mode == 2 then
        local cursor = core.input.get_cursor_world()
        if cursor and cursor.grid then
            local cx, cy = cursor.grid.x, cursor.grid.y
            return function(row)
                local dx, dy = row.x - cx, row.y - cy
                return -math.sqrt(dx * dx + dy * dy)
            end
        end
    end
    return function(row) return -row.distance end
end

local function attackable(row)
    local e = row.entity
    if Bot.encounter_blocked(row) then return false end
    if e and tostring(e:get_path() or ""):find("TormentedSpirits", 1, true) then return false end
    if not require("snapshot").attackable_row(row) then return false end
    if s.attackable:get() and require("bot.immune").skip(row) then return false end
    return true
end

local function boss_ready(row)
    if not row or row.boss ~= true or not row.entity then return false end
    local e = row.entity
    if e:is_alive() ~= true or e:is_hostile() ~= true or e:is_targetable() ~= true or e:cannot_be_damaged() ~= false then return false end
    if row.health_percent ~= nil and row.health_percent <= 0 then return false end
    local info = core.game_ui.get_boss_bar()
    if not info or info.visible ~= true then return false end
    for _, bar in ipairs(info.bars or {}) do
        local other = bar.entity
        local ok, id = pcall(function() return type(other) == "number" and other or (other and other:get_id()) end)
        if ok and id ~= nil and id == row.id and bar.shown ~= false and (bar.life or 0) > 0 then return true end
    end
    return false
end

-- Zar Vali's centre can be reported behind arena geometry although the
-- live boss is hittable from its edge. Keep the normal range and HP gate.
function state.zar_vali_contact(row)
    if not row or not row.entity or not boss_ready(row) then return false end
    local name=tostring(row.entity:get_name() or ""):lower():gsub("[^%w]", "")
    if not name:find("zarvali",1,true) then return false end
    local b=row.entity:get_object_size()
    local size=type(b)=="table" and (b.footprint or b.size) or 0
    return type(row.distance)=="number" and row.distance <= 22+math.max(0,tonumber(size) or 0)
end

local boss_room_cache = { at = -math.huge, rooms = {}, completed = {} }
local function in_boss_room(me, pos, now)
    local ok, arena = pcall(me.get_stat, me, "in_active_boss_arena")
    local active = ok and arena == 1
    local cache = boss_room_cache
    if not cache.loaded and now - cache.at >= 1000 then
        cache.at = now
        local area = core.object_manager.get_current_area()
        local rooms = area and area:get_rooms()
        local points = area and area:get_room_points()
        if type(rooms) == "table" and #rooms > 0 and type(points) == "table" then
            cache.rooms = {}
            for _, room in ipairs(rooms) do
                local path = tostring(room.path or ""):lower()
                local named = path:find("bossarena", 1, true) or path:find("boss_arena", 1, true) or path:find("bossroom", 1, true) or path:find("boss_room", 1, true)
                if not named then
                    for _, point in ipairs(points) do
                        if tostring(point.name or ""):lower():match("^mapboss%d*$") and point.x >= room.x0 and point.x < room.x1 and point.y >= room.y0 and point.y < room.y1 then named = true; break end
                    end
                end
                if named then cache.rooms[#cache.rooms + 1] = room end
            end
            cache.loaded = true
        end
    end
    for _, room in ipairs(cache.rooms) do
        if pos.x >= room.x0 and pos.x < room.x1 and pos.y >= room.y0 and pos.y < room.y1 then
            local key = tostring(room.x0) .. ":" .. tostring(room.y0)
            return active or not cache.completed[key], key
        end
    end
    return active, active and "arena" or nil
end

local OrbMove = require("bot.move")
local orb = { held = false, move_at = -math.huge, roll_at = -math.huge }

local function orb_enemy(me)
    local best, bd = nil, math.huge
    for _, r in ipairs(require("snapshot").threats({ range = 80, limit = 20 }) or {}) do
        if (r.health_percent == nil or r.health_percent > 0) and attackable(r) and r.distance < bd then best, bd = r, r.distance end
    end
    return best and { x = best.x, y = best.y } or nil
end

local function orbwalk(now, focused)
    local vk = s.orb_key:get()
    local down = not Bot.running and focused and vk ~= 0 and core.input.is_key_down(vk)
    if not down then
        if orb.held then
            orb.held = false
            OrbMove.stop_roll()
            OrbMove.stop_moving()
            orb.stop_again = nil
        end
        return false
    end
    orb.held = true
    local me = core.object_manager.get_local_player()
    if not me or not me:is_valid() or not me:is_alive() then return true end
    local pos = me:get_position()
    local cur = core.input.get_cursor_world()
    local cell = cur and cur.grid
    if not pos or not cell then return true end
    local ctx = { now = now, pos = pos }
    if s.orb_roll:get() then
        local dr = core.movement.get_dodge_roll()
        if dr and dr.ready and now - orb.roll_at > 60 then
            local to = cell
            if s.orb_roll_to:get() == 1 then to = orb_enemy(me) or cell end
            if OrbMove.roll(ctx, to, 60) then
                orb.roll_at = now
                return true
            end
        end
    end
    local dx, dy = cell.x - pos.x, cell.y - pos.y
    if dx * dx + dy * dy <= s.orb_stop:get() ^ 2 then return true end
    if orb.casting and orb.casting(now) then return true end
    if now - orb.move_at > 90 then
        orb.move_at = now
        OrbMove.urgent(ctx, cell)
    end
    return true
end

local function pick_target(from, range, keep, boss_only, marked_id, sand_startup, sand_primed)
    local rows = require("snapshot").threats{ range = range, limit = 30 }
    if not rows then return nil end
    local score = scorer()
    local pack_bonus = nil
    if s.pack:get() then
        local r2 = s.pack_radius:get() ^ 2
        local beats = s.pack_mode:get() == 1
        local per = beats and (1000 / s.pack_beats:get()) or 40
        pack_bonus = function(row)
            local n = 0
            for _, other in ipairs(rows) do
                if other ~= row and other.targetable ~= false and (other.health_percent == nil or other.health_percent > 0) then
                    local dx, dy = other.x - row.x, other.y - row.y
                    if dx * dx + dy * dy <= r2 then n = n + 1 end
                end
            end
            row.pack = n
            local bonus = n * per
            if not beats then bonus = math.min(bonus, 900) end
            return bonus
        end
    end
    local candidates = {}
    local why = { untargetable = 0, dead = 0, bot = 0, cannot_hit = 0, no_sight = 0, not_ready = 0 }
    for _, row in ipairs(rows) do
        if row.targetable == false then why.untargetable += 1
        elseif row.health_percent ~= nil and row.health_percent <= 0 then why.dead += 1
        elseif not Bot.filter(row) then why.bot += 1
        elseif not attackable(row) then why.cannot_hit += 1 end
        -- A boss-room marker also covers walkable map tiles. Never discard actual packs just because the marker overlaps.
        if row.targetable ~= false and (row.health_percent == nil or row.health_percent > 0) and Bot.filter(row) and attackable(row) then
            local value = score(row)
            if row.boss == true and (boss_only or s.boss_ready:get()) then
                if boss_ready(row) then
                    if boss_only then value = value + 100000 end
                else
                    -- Prefer hittable packs while keeping the dormant boss as a wait-only fallback.
                    value = value - 100000
                    why.not_ready += 1
                end
            elseif boss_only and (not row.entity or row.entity:is_alive() ~= true or row.entity:is_hostile() ~= true or row.entity:is_targetable() ~= true or row.entity:cannot_be_damaged() == true) then
                value = nil
                why.cannot_hit += 1
            end
            if value ~= nil then
                if pack_bonus then value = value + pack_bonus(row) end
                if keep and row.id == keep then value = value + 500 end
                -- Finish the marked-target setup before ordinary pack scoring can change targets.
                if sand_startup then
                    -- At startup, a nearby hittable enemy is more useful
                    -- than chasing a distant marked enemy through a pack.
                    value=-1000*(row.distance or 999)
                    if (row.distance or 999)<=22 and row.id==marked_id then value+=100000 end
                    if row.boss and boss_ready(row) then value+=20000 end
                elseif marked_id and row.id==marked_id then value=value+250000 end
                if sand_primed and not sand_startup and (row.rarity=="magic" or row.rarity=="rare" or row.rarity=="unique" or row.boss==true) then value=value+10000 end
                if not sand_startup and Bot.running and Bot.phase=="map" and row.id==Bot.interaction_guard_id then value=value+100000 end
                candidates[#candidates + 1] = { row = row, value = value }
            end
        end
    end
    table.sort(candidates, function(a, b) return a.value > b.value end)
    local checked = 0
    for i = 1, #candidates do
        if checked >= LOS_CHECKS then break end
        checked += 1
        local row = candidates[i].row
        if not has_sight(from, row) and not state.zar_vali_contact(row) and not (sand_startup and (row.distance or 999)<=18) then
            why.no_sight += 1
        else
            state.no_target_why = nil
            return row
        end
    end
    if #rows > 0 then
        local parts = {}
        for k, n in pairs(why) do
            if n > 0 then parts[#parts + 1] = k .. " " .. n end
        end
        table.sort(parts)
        state.no_target_why = #rows .. " in range: " .. table.concat(parts, ", ")
        trace("no target: " .. state.no_target_why)
    else
        state.no_target_why = nil
    end
    return nil
end

local function remember_target(target)
    if state.target_id ~= target.id then
        state.target_id = target.id
        state.target_name = target.entity and target.entity:get_name() or target.variety_name or "Enemy"
        state.target_rarity = target.rarity
        local e = target.entity
        trace(string.format("target %s (%s) dist %.0f hp %s alive %s hostile %s targetable %s path %s", tostring(state.target_name), tostring(target.rarity),
            target.distance or -1, tostring(target.health_percent), tostring(e and e:is_alive()), tostring(e and e:is_hostile()),
            tostring(e and e:is_targetable()), tostring(e and e:get_path())))
    end
    state.target_hp = target.health_percent
end

local catalog = { by_id = {}, choices = {}, bar = {}, at = -math.huge }
local info_cache = {}

local bar = { keys = {}, set = nil, parity_set = nil, text = nil }
local SET_NAMES = { "I", "II" }

local function set_name(set)
    return SET_NAMES[set or 0]
end

local function key_set(key)
    if type(key) ~= "number" then return nil end
    return key % 2 == 0 and 1 or 2
end

local function refresh_bar()
    local keys, names = {}, {}
    local votes = { 0, 0 }
    catalog.bar = {}
    for _, row in ipairs(core.skill_book.get_bar() or {}) do
        if not row.empty and row.instance_id then
            keys[row.instance_id] = true
            local ks = key_set(row.instance_id)
            local skill = tostring(row.skill or row.name)
            catalog.bar[skill] = true
            if ks and not skill:find("melee", 1, true) then votes[ks] = votes[ks] + 1 end
            names[#names + 1] = skill .. "=" .. tostring(row.instance_id) .. "<" .. tostring(set_name(ks)) .. ">"
        end
    end
    bar.keys = keys
    bar.set = Poe.rawWeaponSet()
    if votes[1] > votes[2] then
        bar.parity_set = 1
    elseif votes[2] > votes[1] then
        bar.parity_set = 2
    end

    local text = table.concat(names, ", ")
    if text ~= bar.text then
        bar.text = text
        core.log("Co-Pilot: skill bar (weapon set " .. tostring(set_name(bar.set)) .. "): " .. text)
    end
end

local function active_set()
    return Poe.rawWeaponSet()
end

local function refresh_catalog(now, force)
    if force or now - (bar.at or -math.huge) >= CATALOG_REFRESH_MS then
        bar.at = now
        refresh_bar()
        if not force and catalog.at > 0 then return end
    end
    if not force and now - catalog.at < CATALOG_REFRESH_MS then return end
    catalog.at = now
    local list = require("snapshot").skills()
    if not list then return end
    local by_id, choices, seen = {}, {}, {}
    for _, row in ipairs(list) do
        if row.id and row.name then
            local entry = by_id[row.id]
            if not entry then
                entry = { id = row.id, name = row.name, rows = {} }
                by_id[row.id] = entry
            end
            entry.rows[#entry.rows + 1] = row
            local tag = row.id
            if not seen[tag] and row.name:find("%w") and row.name:sub(1, 1) ~= "[" then
                seen[tag] = true
                choices[#choices + 1] = { id = row.id, name = row.name }
            end
        end
    end
    local same = not force and #choices == #catalog.choices
    for id in pairs(same and by_id or {}) do
        if not catalog.by_id[id] then
            same = false
            break
        end
    end
    if same then
        catalog.by_id = by_id
        return
    end
    table.sort(choices, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return (a.set or 0) < (b.set or 0)
    end)
    catalog.by_id = by_id
    catalog.choices = choices
    if force then info_cache = {} end
end

local good_key = {}
local bad_key = {}
local bad_count = {}

local function row_key(row)
    return row.skill_key or row.instance_id
end

local function row_score(row, set, id)
    local key = row_key(row)
    if not key then return -1000 end
    local score = 0
    if set and key_set(key) == set then score = score + 64 end
    if bar.keys[key] then score = score + 8 end
    if good_key[id .. "#" .. tostring(set)] == key then score = score + 128 end
    if bad_key[key .. "#" .. tostring(set)] then score = score - 256 end
    if row.can_use ~= false then score = score + 2 end
    return score
end

local function pick_row(entry, want)
    local set = want or Poe.rawWeaponSet()
    local best, best_score = nil, -math.huge
    for _, row in ipairs(entry.rows) do
        local sc = row_score(row, set, entry.id)
        if sc > best_score then best, best_score = row, sc end
    end
    return best
end

local function row_of(id, want)
    local entry = catalog.by_id[id]
    return entry and pick_row(entry, want) or nil
end

local function key_of(id, want)
    local row = row_of(id, want)
    return row and (row.skill_key or row.instance_id) or 0
end

local NO_ATTACK = { "townportal", "interact", "^move", "dodge", "sprint", "^melee", "^walk", "swap", "resurrect" }
local own = { text = nil, list = nil, at = -math.huge, use = false }

local function is_attack(id)
    local low = id:lower()
    for _, word in ipairs(NO_ATTACK) do
        if low:find(word) then return false end
    end
    return true
end

own_skills = function(rot)
    if not Bot.story_on() or not Bot.running or next(catalog.by_id) == nil then return nil end
    local now = core.get_update_time()
    if now - own.at < 500 then return own.use and own.list or nil end
    own.at = now
    own.use = true
    for _, item in ipairs(rot.skills) do
        if item.enabled and catalog.by_id[item.id] then
            own.use = false
            return nil
        end
    end
    local ids, basic = {}, {}
    for id, entry in pairs(catalog.by_id) do
        local row = pick_row(entry)
        if row and bar.keys[row_key(row)] then
            local list = is_attack(id) and ids or id:lower():find("^melee") and basic or nil
            if list then list[#list + 1] = id end
        end
    end
    table.sort(ids)
    table.sort(basic)
    for _, id in ipairs(basic) do ids[#ids + 1] = id end
    local text = table.concat(ids, ", ")
    if text ~= own.text then
        own.text, own.list = text, {}
        for i, id in ipairs(ids) do
            own.list[i] = { uid = "own:" .. id, id = id, name = catalog.by_id[id].name, enabled = true, target = 1, count = 1, conditions = {} }
        end
        core.log("Co-Pilot: story: none of your rotation skills are known here, using the skill bar: " .. text)
    end
    return own.list
end

local cds = { now = {} }

local function read_cds(me)
    cds.now = me:get_cooldowns() or {}
end

local function cd_entry(id, key, list)
    local by_id = nil
    for _, e in ipairs(list or cds.now) do
        if key and key ~= 0 and (e.skill_id == key or e.instance_id == key) then return e end
        if not by_id and (e.active_skill_id == id or e.id == id or e.skill == id) then by_id = e end
    end
    return by_id
end

local function cd_ready(e)
    if not e then return true end
    if e.uses_left ~= nil then return e.uses_left > 0 end
    return e.on_cooldown ~= true
end

local function skill_ready(id, key)
    -- Shroud resets can leave another weapon-set instance on cooldown.
    -- Prefer the actual current skill key over a same-name inactive instance.
    if id == "shroud" and key and key ~= 0 then
        for _, e in ipairs(cds.now) do
            if e.skill_id == key or e.instance_id == key then return cd_ready(e) end
        end
    end
    if not cd_ready(cd_entry(id, key or key_of(id))) then return false end
    for _, e in ipairs(cds.now) do
        if (e.active_skill_id == id or e.id == id) and not cd_ready(e) then return false end
    end
    return true
end

local function cd_text(id, want)
    local me = core.object_manager.get_local_player()
    local list = me and me:get_cooldowns() or nil
    local e = cd_entry(id, key_of(id, want), list)
    if not e then return "Cooldown: none active" end
    return string.format("Cooldown: %d/%d ready, next in %.1f s", e.uses_left or (e.on_cooldown and 0 or 1), e.max_uses or 1, (e.remaining_ms or 0) / 1000)
end

local NO_TARGET = { distance = math.huge }
local last_used = {}

local function mark_used(id)
    if id then last_used[id] = core.get_update_time() end
end

local function seconds_since_use(c)
    local t = c.item and last_used[c.item.id]
    if not t then return math.huge end
    return (core.get_update_time() - t) / 1000
end

local function known_buff_stacks(e, name)
    if not e or not name or name == "" then return nil end
    if name == "impaled_debuff" then
        local ok, impales = pcall(function() return e:get_impales() end)
        if ok and type(impales)=="table" then
            if impales.total_complete==true and type(impales.total)=="number" then return impales.total end
            return nil
        end
        -- Older SDKs may not expose the authoritative impale reader.
    end
    local buffs = e:get_buffs()
    if type(buffs) ~= "table" then return nil end
    local entries, charges = 0, 0
    for _, b in ipairs(buffs) do
        if b.name == name then
            entries = entries + 1
            charges = math.max(charges, tonumber(b.charges) or 0)
        end
    end
    return math.max(entries, charges)
end

local function buff_stacks(e, name)
    return known_buff_stacks(e, name) or 0
end

-- One authoritative target stat read per evaluation context. Missing reads
-- are not interpreted as zero, and never authorize a detonation.
function state.target_decay(c)
    if c.decay_read ~= true then
        c.decay_read = true
        local e = c.target and c.target.entity
        if e then
            local ok, n = pcall(e.get_stat, e, "current_decay")
            if ok and type(n) == "number" and n == n and n >= 0 and n < math.huge then c.decay = n end
        end
    end
    return c.decay
end

-- User-calibrated estimate, not a promise of a kill. Factor is pre-resistance
-- damage per Decay, which deliberately can be tuned for each rotation.
function state.decay_burst_ok(v, c, cond)
    local n = state.target_decay(c)
    local threshold, factor = tonumber(v), tonumber(cond.multiplier) or 12
    if not n or n <= 0 or not threshold or threshold <= 0 or factor <= 0 then return false end
    if not c.decay_defence_read then
        c.decay_defence_read = true
        local e = c.target.entity
        local okV, vitals = pcall(e.get_vitals, e)
        local okR, res = pcall(e.get_stat, e, "chaos_damage_resistance_%")
        if okV and type(vitals) == "table" and type(vitals.life) == "table"
            and type(vitals.life.current) == "number" and type(vitals.energy_shield) == "table"
            and type(vitals.energy_shield.current) == "number" and okR and type(res) == "number"
            and res == res and res < 100 then
            c.decay_remaining = vitals.life.current + math.max(0, vitals.energy_shield.current)
            c.decay_resistance = res
        end
    end
    if not c.decay_remaining or c.decay_remaining <= 0 then return false end
    return n * factor * (1 - c.decay_resistance / 100) >= c.decay_remaining * threshold / 100
end

local CONDITIONS = {
    { label = "My life <= %", kind = "num", default = 50, eval = function(v, c) return c.life <= v end },
    { label = "My life >= %", kind = "num", default = 50, eval = function(v, c) return c.life >= v end },
    { label = "My mana <= %", kind = "num", default = 50, eval = function(v, c) return c.mana <= v end },
    { label = "My mana >= %", kind = "num", default = 50, eval = function(v, c) return c.mana >= v end },
    { label = "My energy shield <= %", kind = "num", default = 50, max = 100, eval = function(v, c) return c.es ~= nil and c.es <= v end },
    { label = "My energy shield >= %", kind = "num", default = 50, max = 100, eval = function(v, c) return c.es ~= nil and c.es >= v end },
    { label = "I have buff", kind = "text", default = "", eval = function(v, c) return c.me:has_buff(v) == true end },
    { label = "I don't have buff", kind = "text", default = "", eval = function(v, c) return c.me:has_buff(v) ~= true end },
    { label = "Enemy has buff", enemy = true, kind = "text", default = "", eval = function(v, c) return c.target.entity ~= nil and c.target.entity:has_buff(v) == true end },
    { label = "Enemy doesn't have buff", enemy = true, kind = "text", default = "", eval = function(v, c) return c.target.entity == nil or c.target.entity:has_buff(v) ~= true end },
    { label = "Enemy rarity >=", enemy = true, kind = "rarity", default = 1, eval = function(v, c) return (RANK[c.target.rarity] or 1) >= v end },
    { label = "Enemy distance <=", enemy = true, kind = "num", default = 30, eval = function(v, c) return c.target.distance <= v end },
    { label = "Enemy distance >=", enemy = true, kind = "num", default = 10, eval = function(v, c) return c.target.distance >= v end },
    { label = "Enemy life <= %", enemy = true, kind = "num", default = 50, eval = function(v, c) return (c.target.health_percent or 100) <= v end },
    { label = "Enemy Decay >=", enemy = true, kind = "num", default = 1500, max = 10000000, eval = function(v, c)
        local n, threshold = state.target_decay(c), tonumber(v)
        return threshold ~= nil and n ~= nil and n > 0 and n >= threshold
    end },
    { label = "Estimated Decay burst >= % remaining life", enemy = true, kind = "decay_burst", default = 85, eval = state.decay_burst_ok },
    { label = "Target is not boss", enemy = true, kind = "flag", default = true, eval = function(v, c)
        local row = c.target
        return row.boss == false or (row.boss == nil and (row.rarity == "normal" or row.rarity == "magic" or row.rarity == "rare"))
    end },
    { label = "Target is hittable boss", enemy = true, kind = "flag", default = true, eval = function(v, c) return boss_ready(c.target) end },
    { label = "Enemies around enemy >=", enemy = true, kind = "num", default = 3, eval = function(v, c) return c.enemies_around_target() >= v end },
    { label = "Enemies around me >=", kind = "num", default = 3, eval = function(v, c) return c.enemies_around_me() >= v end },
    { label = "I have buff with stacks >=", kind = "stacks", default = "", eval = function(v, c, cond) return buff_stacks(c.me, v) >= (tonumber(cond.count) or 1) end },
    { label = "I have buff with stacks <=", kind = "stacks", default = "", eval = function(v, c, cond) return buff_stacks(c.me, v) <= (tonumber(cond.count) or 1) end },
    { label = "Enemy has buff with stacks >=", enemy = true, kind = "stacks", default = "", eval = function(v, c, cond) local n=known_buff_stacks(c.target.entity,v); return n~=nil and n >= (tonumber(cond.count) or 1) end },
    { label = "Enemy has buff with stacks <=", enemy = true, kind = "stacks", default = "", eval = function(v, c, cond) local n=known_buff_stacks(c.target.entity,v); return n~=nil and n <= (tonumber(cond.count) or 1) end },
    { label = "Time since last use >= s", kind = "sec", default = 2, eval = function(v, c) return seconds_since_use(c) >= v end },
    { label = "Time since last use <= s", kind = "sec", default = 2, eval = function(v, c) return seconds_since_use(c) <= v end },
}
local CONDITION_BY_LABEL, CONDITION_LABELS, CONDITION_INDEX = {}, {}, {}
for i, cond in ipairs(CONDITIONS) do
    CONDITION_BY_LABEL[cond.label] = cond
    CONDITION_LABELS[i] = cond.label
    CONDITION_INDEX[cond.label] = i
end

local function make_context(me, target, vitals)
    local c = { me = me, target = target or NO_TARGET, life = 100, mana = 100 }
    if vitals then
        c.life = percent(vitals.life)
        c.mana = percent(vitals.mana)
        local es = vitals.energy_shield
        if es and type(es.current) == "number" and type(es.max) == "number"
            and es.max - (es.reserved or 0) > 0 then
            c.es = percent(es)
        end
    end
    local around_target, around_me = nil, nil
    c.enemies_around_target = function()
        if not target then return 0 end
        if around_target == nil then around_target = core.combat.count_enemies({ x = target.x, y = target.y }, 20) or 0 end
        return around_target
    end
    c.enemies_around_me = function()
        if around_me == nil then
            local cell = me:get_position()
            around_me = cell and core.combat.count_enemies(cell, 20) or 0
        end
        return around_me
    end
    return c
end

local function conditions_met(list, c)
    if not c then return true, nil end
    for _, cond in ipairs(list or {}) do
        local def = CONDITION_BY_LABEL[cond.label]
        if def and not (c.close and cond.label == "Enemy distance >=") then
            local value = cond.value
            if def.kind == "text" or def.kind == "stacks" then
                value = clean(value)
                if value == "" then value = nil end
            end
            if value ~= nil and def.enemy and c.target == NO_TARGET then return false, "no target" end
            if value ~= nil and not def.eval(value, c, cond) then
                return false, cond.label .. " " .. tostring(cond.value) .. (def.kind == "stacks" and (" " .. tostring(cond.count or 1)) or "")
            end
        end
    end
    return true, nil
end

local aim = { screen = nil, aimed_at = nil }

local function press_key_on(vk, target, self_cast)
    local button = MOUSE_BUTTONS[vk]
    if self_cast then
        if button then return core.input.click(button) end
        return core.input.press_key(vk)
    end
    local screen = aim.screen
    if not target or not screen or screen.id ~= target.id or not screen.on then return false, "target_off_screen" end
    local hovered = core.object_manager.get_hovered_entity()
    local hovered_id = hovered and hovered:get_id()
    if hovered_id ~= target.id and aim.aimed_at ~= target.id then
        local moved, why = core.input.mouse_move(screen.x, screen.y)
        if not moved then return false, why end
        aim.aimed_at = target.id
        aim.ready_at = core.get_update_time()+math.random(30,60)
        return false, "aiming"
    end
    if aim.aimed_at==target.id and core.get_update_time()<(aim.ready_at or 0) then return false,"aiming" end
    aim.aimed_at = nil
    aim.ready_at=nil
    if hovered_id ~= target.id then
        local moved, why = core.input.mouse_move(screen.x, screen.y)
        if not moved then return false, why end
    end
    if button then return core.input.click(button) end
    return core.input.press_key(vk)
end

local cast = { waiting = nil, blocked = nil }
orb.casting = function(now) return cast.waiting ~= nil and now - (cast.waiting.at or 0) < 350 end
local direct_disabled = nil

local function current_action(me)
    local action = me:get_action_state()
    if not action then return nil, nil, false end
    local sk = action.skill
    local name = sk and (sk.active_skill_id or sk.granted_effect or sk.display_name) or action.action
    return action.sequence, name, action.busy
end

local function action_is(action_name, id, name)
    if not action_name then return false end
    local a = clean(action_name)
    local i, n = clean(id), clean(name)
    return (i ~= "" and (a == i or a:find(i, 1, true) ~= nil)) or (n ~= "" and a == n)
end

local tick = { seq = nil, action_name = nil, target_row = nil, cond_ctx = nil }
local aims = {}

local function is_actor(v)
    return type(v) == "table" and v.e ~= nil
end

local function world_of(loc)
    if not loc then return nil end
    return core.nav.grid_to_world(loc.X or loc.x, loc.Y or loc.y)
end

local aim_at_ground = {}
local rejected = {}
local held = {}

local function release_key(key)
    if not key or key == true then return end
    held[key] = nil
    pcall(core.combat.release_skill, key, { queued = true })
end

local function release_all_held()
    for key in pairs(held) do release_key(key) end
end
local key_only = {}

local function front_point(target, location)
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local pLoc = me:getLocation()
    local aim = location
    if not aim and is_actor(target) then aim = target:getLocation() end
    if not aim then aim = Poe.getCursorLocation() end
    if not aim or pLoc:getDistanceXY(aim) < 0.5 then return world_of(pLoc) end
    return world_of(pLoc:towards(aim, FRONT_DISTANCE))
end

local function away_point(target, location)
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local p = me:getLocation()
    local from = location
    if not from and is_actor(target) then from = target:getLocation() end
    if not from then return world_of(p) end
    local dx, dy = p.X - from.X, p.Y - from.Y
    local d = math.sqrt(dx * dx + dy * dy)
    if d < 0.5 then dx, dy, d = 1, 0, 1 end
    local x, y = p.X + dx / d * AWAY_DISTANCE, p.Y + dy / d * AWAY_DISTANCE
    local cell = core.nav.find_walkable_cell(x, y, 12, { reachable = true })
    if cell then x, y = cell.x, cell.y end
    return core.nav.grid_to_world(x, y)
end

local function resolve_target(h, target, location)
    if tick.boss_recovery_item == h.item then return "self" end
    if tick.shroud_setup_item == h.item and location then return world_of(location) end
    local mode = h.item.target or 1
    if mode == 4 then return front_point(is_actor(target) and target or nil, location) end
    if mode == 5 then return away_point(is_actor(target) and target or nil, location) end
    if mode == 6 then
        local c = core.input.get_cursor_world()
        if c then return { x = c.x, y = c.y, z = c.z } end
        return nil
    end
    if target == "self" or mode == 2 then return "self" end
    if is_actor(target) then
        if mode == 3 or aim_at_ground[h.item.id] then
            local p = target.e:get_world_position()
            if p then return { x = p.x, y = p.y, z = p.z } end
        end
        return target.e
    end
    if location then return world_of(location) end
    return nil
end

local runner = {}

function runner.row(h)
    return row_of(h.item.id, h.item.set)
end

local rotation_hold = false

local swap = { at = -math.huge, from = nil }
local swap_failed = {}
local swap_unused = {}

local function set_sources()
    local ctx = core.combat.get_context({ unattended = true })
    local gate = core.combat.get_input_gate()
    return string.format("get_active=%s inventory=%s ctx=%s gate=%s bar=%s", tostring(core.weapon_sets.get_active()), tostring(core.inventory.get_weapon_set()),
        tostring(ctx and ctx.weapon_set), tostring(gate and gate.weapon_set), tostring(set_name(bar.parity_set)))
end


local function swap_pending()
    if swap.from == nil then return false end
    if swap.ticket then
        local res, why = core.combat.poll_action(swap.ticket)
        if res or why ~= "pending" then
            if not res or res.sent == false then trace("weapon swap action: " .. tostring(why or (res and res.message))) end
            swap.ticket = nil
        end
    end
    if active_set() ~= swap.from then
        swap.from = nil
        swap.misses = 0
        swap.done_at, swap.done_seq = core.get_update_time(), tick.seq
        return false
    end
    if core.get_update_time() - swap.at > 1500 then
        swap.misses = (swap.misses or 0) + 1
        trace("weapon swap not detected after 1.5 s (" .. set_sources() .. "), miss " .. swap.misses)
        if swap.misses >= 3 then
            swap_failed[swap.want or 0] = core.get_update_time()
            swap.misses = 0
        end
        swap.from = nil
        return false
    end
    return true
end

local function swap_to(want, uid)
    if swap_pending() then return false end
    if swap_failed[want] and core.get_update_time() - swap_failed[want] < 3000 then return false end
    swap_failed[want] = nil
    if tick.busy == true then
        state.status = "Waiting for the current action before swapping"
        return false
    end
    local r, why = core.weapon_sets.swap(nil, { queued = true })
    if not r and tostring(why):find("bad_arg", 1, true) then
        local ctx, cwhy = core.combat.get_context({ unattended = true })
        if ctx then
            r, why = core.combat.swap_weapons(ctx)
            swap.ticket = r and r.ticket or nil
        else
            why = cwhy
        end
    end
    if not r then
        report("weapon swap refused: " .. tostring(why))
        return false
    end
    swap.at, swap.from, swap.want, swap.for_uid = core.get_update_time(), active_set(), want, uid
    trace("swap sources before: " .. set_sources())
    state.status = "Swapping to weapon set " .. tostring(set_name(want))
    trace("swapping weapon set " .. tostring(set_name(swap.from)) .. " -> " .. tostring(set_name(want)))
    return true
end

function runner.set_ok(h)
    local want = h.item.set
    if want == nil then return true, nil end
    local active = active_set()
    local unused = swap_unused[h.item.uid]
    if active ~= nil and active ~= want and unused and core.get_update_time() - unused < 3000 then return false, "not usable after the last weapon swap" end
    if active ~= nil and active ~= want and s.auto_swap:get() and not (swap_failed[want] and core.get_update_time() - swap_failed[want] < 3000) then return true, nil end
    if active ~= nil and active ~= want then return false, "weapon set " .. tostring(set_name(want)) .. " not active" end
    return true, nil
end

-- The client's skill verdict can say true even with zero Glory. Read the
-- exact live instance and the separate Glory tracker before each cast.
function runner.live_ready(h)
    local entry=catalog.by_id[h.item.id]
    if not entry then return false,"skill missing" end
    local ids={}
    for _, row in ipairs(entry.rows) do if row.instance_id then ids[#ids+1]=row.instance_id end end
    if #ids==0 then return false,"skill instance missing" end
    local rows, why=core.skill_book.get_instances(ids)
    if type(rows)~="table" then return false,"live skill read: "..tostring(why) end
    local best, score, reason
    local me=core.object_manager.get_local_player()
    local vitals=me and me:get_vitals()
    for _, row in ipairs(rows) do
        local key=row.instance_id
        local available=row.can_use==true and row.weapon_ok~=false and
            (row.uses_left==nil and (row.cooldown_ms or 0)<=0 or row.uses_left~=nil and row.uses_left>0)
        local mana=row.cost and row.cost.mana or 0
        if available and mana>0 and vitals and vitals.mana and vitals.mana.current<mana then
            available=false; reason="not enough mana ("..math.floor(vitals.mana.current).."/"..mana..")"
        end
        if available then
            local points=(bar.keys[key] and 8 or 0)+(key_set(key)==active_set() and 4 or 0)+(h.item.set and key_set(key)==h.item.set and 32 or 0)
            if not best or points>score then best,score=row,points end
        else reason=row.reason or (row.weapon_ok==false and "wrong weapon" or reason or "cooldown / unavailable") end
    end
    if not best then return false,reason or "not usable" end
    h.skillId=best.instance_id
    h.live_observation={uses=best.uses_left,cd=best.cooldown_ms}
    if h.item.id=="ancestral_cry" or h.item.id=="sandblast" then
        local g=core.skill_book.get_glory(h.skillId)
        h.live_observation.glory=g and g.amount
        if not g or g.ready~=true then
            return false,g and string.format("Glory %d/%d",g.amount or 0,g.required or 0) or "Glory unreadable"
        end
    end
    return true
end

function runner.sand_approach()
    return Bot.running and Bot.phase=="map" and Bot.pilot.sand_unbuffed and Bot.pilot.sand_unbuffed()
end

function runner.ready(h)
    return skill_ready(h.item.id, h.skillId)
end

function tick.loot_blocks(h, target, location)
    local now = core.get_update_time()
    if not Bot.running or Bot.phase ~= "map" or now >= (Bot.loot_wait_until or 0) then return false end
    local id = h.item.id
    if id == "shroud" then return true end
    local types = h:getSkillTypes()
    if id ~= "whirling_blades" and not (types and types.Movement) then return false end
    -- A close attack remains available in an emergency, but don't dash
    -- towards distant enemies while the loot needs time to appear.
    local me = Poe.getLocalPlayer()
    local origin = me and me:getLocation()
    local at = location or (is_actor(target) and target:getLocation())
    if not at and tick.target_row and tick.target_row.entity then
        local p = tick.target_row.entity:get_position()
        if p then at = Poe.Loc(p.x,p.y) end
    end
    if not origin or not at or origin:getDistanceXY(at) > 10 then return true end
    if Bot.loot_origin then
        local chest = Poe.Loc(Bot.loot_origin.x,Bot.loot_origin.y)
        if chest:getDistanceXY(at) > 14 then return true end
    end
    return false
end

function tick.prison_blocks(target, location)
    if not Bot.running or Bot.phase~="map" then return false end
    if is_actor(target) and Bot.encounter_blocked({id=target.e:get_id(),entity=target.e}) then return true end
    if location and not is_actor(target) then
        local p={x=location.X or location.x,y=location.Y or location.y}
        if p.x and p.y and require("bot.crystals").position_blocked(p) then return true end
    end
    return false
end

function tick.essence_blocks(h,target,location)
    if not Bot.running or Bot.phase~="map" or not Bot.essence_focus then return false end
    if h.item.id=="shroud" then return true end
    local types=h:getSkillTypes()
    if h.item.id~="whirling_blades" and not (types and types.Movement) then return false end
    -- Let a real nearby attacker be fought, but do not dash away from
    -- the interaction towards distant enemies or an anonymous ground aim.
    local me=Poe.getLocalPlayer()
    if not me or not is_actor(target) or tick.prison_blocks(target,location) then return true end
    local at=location or target:getLocation()
    return not at or me:getLocation():getDistanceXY(at)>12
end

-- Keep the second recovery charge in reserve until ES has recovered.
function tick.conval_ready(item, now)
    local es = tick.cond_ctx and tick.cond_ctx.es
    local threshold
    for _, cond in ipairs(item.conditions or {}) do
        if cond.label == "My energy shield <= %" and type(cond.value) == "number" then
            threshold = math.max(threshold or 0, cond.value)
        end
    end
    if not threshold then return true end
    if tick.conval_latched and es and es > threshold then tick.conval_latched = nil end
    return not tick.conval_latched and now >= (tick.conval_pending_until or 0)
end

function runner.conditions_ok(h, target)
    if h.item.id == "convalescence_active" and not tick.conval_ready(h.item, core.get_update_time()) then
        return false, "recovery charge reserved until ES recovers"
    end
    if tick.prison_blocks(target,nil) or tick.essence_blocks(h,target,nil) then return false,"opening Essence" end
    if tick.loot_blocks(h,target,nil) then return false, "waiting for container loot" end
    if h.item.id == "whirling_blades" and core.get_update_time() < (tick.shroud_reserved_until or 0) then
        return false, "Shroud has priority"
    end
    if h.item.id == "blade_vortex" and tick.target_row and tick.target_row.boss
        and core.get_update_time() < (tick.vortex_retry_until or 0)
        and tick.boss_sequence_item ~= h.item then return false, "rebuilding after channel release" end
    if tick.boss_sequence_item == h.item then return true, nil end
    if tick.cond_ctx then tick.cond_ctx.item = h.item end
    return conditions_met(h.item.conditions, tick.cond_ctx)
end

function runner.boss_contact(h, target)
    local row = tick.target_row
    return row and type(target)=="table" and target.e and target.e:get_id()==row.id and state.zar_vali_contact(row)
end

function runner.is_current(h)
    return tick.busy ~= false and action_is(tick.action_name, h.item.id, h.item.name)
end

function runner.cast(h, target, location, opts)
    local item = h.item
    if item.id=="rending_dash" and not (tick.sand_dash_ready and tick.sand_dash_ready()) then return false end
    -- Final send guard: even if selection happened earlier or a weapon swap
    -- was needed, never cast the Sand build's Blast without the real Cry buff.
    if item.id=="sandblast" and item.handlerName=="SandRotationSkillHandler" then
        local me=core.object_manager.get_local_player()
        local left=tick.sand_cry_buff and tick.sand_cry_buff(me)
        if not left or left<1.0 then
            state.cast_note="Sandblast blocked: Ancestral Cry buff missing or expiring"
            return false
        end
    end
    if item.live_ready and not runner.live_ready(h) then return false end
    if item.id=="convalescence_active" and not tick.conval_ready(item,core.get_update_time()) then return false end
    if tick.prison_blocks(target,location) or tick.essence_blocks(h,target,location) then return false end
    if tick.loot_blocks(h,target,location) then return false end
    if item.id == "whirling_blades" and tick.shroud_gate and tick.shroud_gate() then return false end
    local key = h.skillId
    if item.set and active_set() ~= nil and active_set() ~= item.set then
        if s.auto_swap:get() then
            swap_to(item.set, item.uid)
            rotation_hold = true
        end
        return false
    end
    local tgt = resolve_target(h, target, location)
    local ctx, why = core.combat.get_context({ unattended = true })
    if key_only[item.id] and (item.key or 1) > 1 then
        ctx, why = nil, "the server ignored direct casts of this skill"
    end
    if direct_disabled then ctx, why = nil, direct_disabled end
    if ctx and key and key ~= 0 then
        local o = {}
        if opts and opts.instant then o.path = "instant" end
        local okf, flags = pcall(h.getActionFlag, h)
        if okf and type(flags) == "number" then o.flags = flags end
        if opts and type(opts.flags) == "number" then o.flags = opts.flags end
        local ok_call, r, err = pcall(core.combat.use_skill, key, tgt, ctx, o)
        if not ok_call then
            err = "bad_arg: " .. tostring(r)
            r = nil
        end
        if r then
            if s.debug_log:get() then trace("cast " .. tostring(item.id) .. " [" .. tostring(h.shortName) .. "] key " .. tostring(key) .. " flags " .. string.format("0x%04X", o.flags or 0) .. " -> queued, mode " .. tostring(r.mode)) end
            cast.blocked = nil
            state.cast_note = "direct"
            mark_used(item.id)
            h.channel_target_id = tick.target_row and tick.target_row.id or nil
            h.channel_release_at = nil
            h.channel_release_try = nil
            h.channel_started_at = core.get_update_time()
            h.channel_key = r.instance_id or key
            local okc, chan = pcall(h.isChannelingSkill, h)
            if not (okc and chan) then held[key] = true end
            if location then
                h.lastCastLoc = location
            elseif is_actor(target) then
                h.lastCastLoc = target:getLocation()
            elseif target == "self" then
                local me = Poe.getLocalPlayer()
                h.lastCastLoc = me and me:getLocation() or nil
            end
            aims[item.uid] = nil
            cast.waiting = { key = key, set = active_set(), id = item.id, name = item.name, item = item, ticket = r.ticket, seq = tick.seq, grace = false, lockstep = r.mode == "lockstep", at = core.get_update_time(), on_entity = type(tgt) ~= "table" and tgt ~= "self" and tgt ~= nil, auto_aim = (item.target or 1) == 1 }
            if item.live_ready then cast.waiting.sand_observation=h.live_observation end
            if item.id=="convalescence_active" then
                local cd=cd_entry(item.id,key)
                cast.waiting.recovery_charges=cd and cd.uses_left
                tick.conval_pending_until=core.get_update_time()+2000
            end
            if item.id == "shroud" and tick.shroud_setup_item == item then
                cast.waiting.shroud_setup = true
                cast.waiting.shroud_ready_before = skill_ready(item.id,key)
            end
            state.last_skill = (item.name or item.id) .. " [" .. tostring(h.shortName) .. "]"
            state.last_uid, state.last_at = item.uid, core.get_update_time()
            return true
        end
        why = err
        trace("cast " .. tostring(item.id) .. " key " .. tostring(key) .. " -> refused: " .. tostring(err))
    elseif not key or key == 0 then
        why = "skill not on the skill bar"
    end
    cast.blocked = why
    local k = item.key or 1
    if s.key_fallback:get() and k > 1 then
        local self_cast = tgt == "self" or (tgt == nil and location == nil)
        local row = tick.target_row
        if not self_cast and is_actor(target) and row and target.id ~= row.id then
            state.cast_note = "key " .. KEY_OPTIONS[k] .. ": only the current target can be aimed"
            return false
        end
        local ok, kwhy = press_key_on(KEY_VK[k], row, self_cast)
        if ok then
            state.cast_note = "key " .. KEY_OPTIONS[k] .. " (direct: " .. tostring(why) .. ")"
            mark_used(item.id)
            h.channel_target_id = tick.target_row and tick.target_row.id or nil
            h.channel_release_at = nil
            h.channel_release_try = nil
            h.channel_started_at = core.get_update_time()
            h.channel_key = key
            cast.waiting = { id = item.id, name = item.name, item = item, pressed = true, seq = tick.seq }
            state.last_skill = (item.name or item.id) .. " (" .. KEY_OPTIONS[k] .. ")"
            return true
        end
        if kwhy ~= "aiming" then report(kwhy) end
        state.cast_note = "key " .. KEY_OPTIONS[k] .. ": " .. tostring(kwhy)
        return false
    end
    state.cast_note = "direct blocked: " .. tostring(why)
    return false
end

function runner.cast_key(key, target, location)
    local recovery
    if key and key ~= 0 then
        for _, item in ipairs(SK()) do
            if item.enabled and item.id == "convalescence_active" and key == key_of(item.id, item.set) then
                recovery = item
                if not tick.conval_ready(item, core.get_update_time()) then return false end
                break
            end
        end
    end
    if tick.prison_blocks(target,location) then return false end
    if Bot.running and Bot.phase=="map" and Bot.essence_focus and key and key~=0
        and (key==key_of("whirling_blades") or key==key_of("shroud")) then return false end
    if key and key ~= 0 and key == key_of("whirling_blades") and tick.shroud_gate and tick.shroud_gate() then return false end
    if Bot.running and Bot.phase == "map" and core.get_update_time() < (Bot.loot_wait_until or 0)
        and key and key ~= 0 and (key == key_of("whirling_blades") or key == key_of("shroud")) then return false end
    local ctx = core.combat.get_context({ unattended = true })
    if not ctx or not key then return false end
    local tgt = nil
    if target == "self" then
        tgt = "self"
    elseif is_actor(target) then
        tgt = target.e
    elseif location then
        tgt = world_of(location)
    end
    local ok_call, r = pcall(core.combat.use_skill, key, tgt, ctx)
    if recovery and ok_call and r ~= nil then
        tick.conval_pending_until = core.get_update_time() + 2000
    end
    return ok_call and r ~= nil
end

function runner.update_aim(h, target, location)
    if tick.prison_blocks(target,location) or tick.essence_blocks(h,target,location) then return false end
    local p
    if is_actor(target) then
        p = target.e:get_world_position()
    elseif location then
        p = world_of(location)
    end
    if not p then return false end
    local a = aims[h.item.uid]
    if not a then
        a = {}
        aims[h.item.uid] = a
    end
    if a.ticket then
        local receipt, why = core.combat.poll_action(a.ticket)
        if receipt or why ~= "pending" then a.ticket = nil end
    end
    if a.ticket then return false end
    local cyclone=h.item.id=="cyclone"
    local now=core.get_update_time()
    if cyclone then
        -- Cyclone keeps moving while held. Reassert the live enemy centre even
        -- when it hasn't moved; a cached destination alone allows drift.
        if a.at and now-a.at<120 then return true end
        local target_id=is_actor(target) and target.e:get_id() or nil
        if a.p and a.target_id==target_id and now-(a.at or 0)<350 and (a.p.x-p.x)^2+(a.p.y-p.y)^2<=25 then return true end
        a.target_id=target_id
    elseif a.p and (a.p.x - p.x) ^ 2 + (a.p.y - p.y) ^ 2 <= 400 then return true end
    local ctx = core.combat.get_context({ unattended = true })
    if not ctx then return false end
    local r = core.combat.update_action(h.item.id=="cyclone" and (h.channel_key or h.skillId) or h.skillId, { x = p.x, y = p.y, z = p.z }, ctx)
    if not r then return false end
    a.p = p
    a.at = now
    a.ticket = r.ticket
    return true
end

function runner.stop(h)
    core.combat.stop_action({ skill = h.skillId })
end

function runner.release(h)
    local key = h.channel_key or h.skillId
    local r = core.combat.release_skill(key)
    if not r or r.sent == false then core.combat.stop_action({ skill = key, queued = true }) end
end

function runner.note(h, text)
    state.cast_note = tostring(h.shortName) .. ": " .. tostring(text)
end

function runner.interact(h, actor)
    if not is_actor(actor) then return false end
    local ctx = core.combat.get_context({ unattended = true })
    if not ctx then return false end
    local r = core.combat.interact(actor.e, ctx)
    return r ~= nil
end

local function skill_info(id)
    local entry = catalog.by_id[id]
    if not entry then return nil end
    local row = pick_row(entry)
    local key = row and (row.skill_key or row.instance_id)
    local stats = key and core.skill_book.get_skill_stats(key) or nil
    local types = {}
    for _, t in ipairs((row and row.types) or {}) do types[t] = true end
    return {
        id = id,
        name = entry.name,
        row = row,
        types = types,
        has = function(name) return Poe.read_stat(stats, name) ~= nil end,
        stat = function(name)
            local v = Poe.read_stat(stats, name)
            return type(v) == "number" and v or 0
        end,
        type = function(name) return types[name] == true end,
    }
end

local function default_handler(id)
    local d = info_cache[id]
    if d then return d end
    local info = skill_info(id)
    if not info then return "OffensiveSkillHandler" end
    local ok, name = pcall(Registry.GetDefault, info)
    d = ok and name or "OffensiveSkillHandler"
    info_cache[id] = d
    return d
end

local instances = {}

local function handler_name(item)
    if item.handlerName and Registry.ByName(item.handlerName) then return item.handlerName end
    return default_handler(item.id)
end

local function instance_for(item)
    local name = handler_name(item)
    local slot = instances[item.uid]
    if slot and slot.name == name and slot.item == item then return slot.inst end
    local cls = Registry.ByName(name) or Registry.ByName("OffensiveSkillHandler")
    local ok, inst = pcall(cls.new, cls, item, runner)
    if not ok then
        report("handler " .. name .. " failed to start: " .. tostring(inst))
        return nil
    end
    instances[item.uid] = { name = name, item = item, inst = inst }
    return inst
end

local function safe(inst, method, ...)
    local f = inst[method]
    if type(f) ~= "function" then return nil end
    local r = table.pack(pcall(f, inst, ...))
    if not r[1] then
        report(tostring(inst.shortName) .. ":" .. method .. " - " .. tostring(r[2]))
        return nil, "error: " .. tostring(r[2])
    end
    return table.unpack(r, 2, r.n)
end

local NO_COMBOS = {}

local function active_combos()
    if (current_rotation or manual_rotation()).sand_sequence then return NO_COMBOS end
    return s.use_combos:get() and config.combos or NO_COMBOS
end

local function active_items()
    local out = {}
    for _, item in ipairs(SK()) do
        if item.enabled and item.id then out[#out + 1] = item end
    end
    for _, combo in ipairs(active_combos()) do
        if combo.enabled then
            for _, step in ipairs(combo.steps or {}) do
                if step.id then out[#out + 1] = step end
            end
        end
    end
    return out
end

local function each_instance(items, fn)
    for _, item in ipairs(items) do
        local inst = instance_for(item)
        if inst then fn(inst, item) end
    end
end

local readied = require("readied").new({
    skills = function() return SK() end,
    now = function() return core.get_update_time() end,
    release = function(key) release_key(key) end,
    stance = function()
        local me = Poe.getLocalPlayer()
        return me ~= nil and (me.e:has_buff("readied_stance") == true or me.e:has_buff("blood_stance") == true)
    end,
    current = function(item) return action_is(tick.action_name, item.id, item.name) end,
    duration = function(item)
        local inst = instance_for(item)
        return inst and tonumber(safe(inst, "calculateAnimationDuration")) or 0
    end,
    use = function(item, target)
        local inst = instance_for(item)
        if not inst or rejected[item.id] then return false end
        local ok, why = safe(inst, "canUse", target)
        inst.lastReason = ok and "ready" or tostring(why)
        if not ok then return false end
        safe(inst, "use", target, nil)
        return cast.waiting ~= nil
    end,
})

local function update_waiting(seq, action_name)
    local w = cast.waiting
    if not w then return "idle" end
    local seq_moved = seq ~= nil and w.seq ~= nil and seq ~= w.seq
    local started = (seq_moved or (w.id == "blade_vortex" and w.at and core.get_update_time() - w.at >= 200))
        and action_is(action_name, w.id, w.name)
    if not started and w.shroud_setup and w.shroud_ready_before then
        -- Shroud is short enough to finish between receipt samples. The
        -- actual charge consumption or newly acquired stealth is evidence
        -- of a cast even when the action sequence has already moved on.
        for _, e in ipairs(cds.now) do
            if (e.skill_id == w.key or e.instance_id == w.key) and not cd_ready(e) then started=true; break end
        end
        if not started and tick.cond_ctx and tick.cond_ctx.me then
            local me=tick.cond_ctx.me
            started=(known_buff_stacks(me,"stealth") or 0)>0 or (known_buff_stacks(me,"shroud_stealth") or 0)>0
        end
    end
    if not started and w.id=="convalescence_active" and w.recovery_charges~=nil then
        local cd=cd_entry(w.id,w.key)
        if cd and cd.uses_left~=nil and cd.uses_left<w.recovery_charges then started=true end
    end
    if not started and w.sand_observation and w.key then
        local before=w.sand_observation
        local live=core.skill_book.get_instances({w.key})
        for _, row in ipairs(live or {}) do
            if row.instance_id==w.key then
                if before.uses~=nil and row.uses_left~=nil and row.uses_left<before.uses then started=true end
                if (before.cd or 0)<=0 and (row.cooldown_ms or 0)>0 then started=true end
            end
        end
        if not started and before.glory and before.glory>0 then
            local g=core.skill_book.get_glory(w.key)
            if g and g.amount~=nil and g.amount<before.glory then started=true end
        end
    end
    if w.server_wait and not started then
        if seq_moved then
            if w.sand_observation and core.get_update_time()-(w.at or 0)<650 then return "waiting" end
            -- Short Shroud animations sometimes end between samples. Give
            -- the live charge/stealth reading a short confirmation window.
            if w.id=="shroud" and core.get_update_time()-(w.at or 0)<450 then return "waiting" end
            trace("receipt " .. tostring(w.id) .. " replaced by " .. tostring(action_name))
            cast.waiting = nil
            release_key(w.key)
        return "retry", w.id
        end
        if core.get_update_time() - w.at < SERVER_CONFIRM_TIMEOUT_MS then return "waiting" end
        trace("receipt " .. tostring(w.id) .. " never confirmed by the server (" .. tostring(w.receipt_text) .. ")")
        rejected[w.id] = true
        local parts = {}
        for _, e in ipairs(cds.now) do
            parts[#parts + 1] = string.format("{skill_id=%s inst=%s id=%s asid=%s uses=%s/%s on=%s rem=%s}", tostring(e.skill_id), tostring(e.instance_id), tostring(e.id), tostring(e.active_skill_id), tostring(e.uses_left), tostring(e.max_uses), tostring(e.on_cooldown), tostring(e.remaining_ms))
        end
        local row = row_of(w.id)
        trace("cooldowns at rejection of " .. tostring(w.id) .. " (key " .. tostring(w.key) .. ", row can_use=" .. tostring(row and row.can_use) .. " reason=" .. tostring(row and row.reason) .. " cd=" .. tostring(row and row.cooldown_ms) .. " uses=" .. tostring(row and row.uses_left) .. "): " .. table.concat(parts, " "))
        local wset = tostring(w.set)
        local bk = tostring(w.key) .. "#" .. wset
        bad_count[bk] = (bad_count[bk] or 0) + 1
        if w.key and good_key[w.id .. "#" .. wset] ~= w.key and bad_count[bk] >= 2 then
            bad_key[w.key .. "#" .. wset] = true
            local entry = catalog.by_id[w.id]
            local keys = {}
            for _, r in ipairs((entry and entry.rows) or {}) do keys[#keys + 1] = tostring(row_key(r)) end
            trace(tostring(w.id) .. ": instance " .. tostring(w.key) .. " ignored on weapon set " .. wset .. ", instances " .. table.concat(keys, ", "))
        end
        cast.waiting = nil
        release_key(w.key)
        return "retry", w.id
    end
    if not started and w.ticket then
        local receipt, why = core.combat.poll_action(w.ticket)
        if receipt then
            w.ticket = nil
            if receipt.started == true then
                started = true
            elseif w.lockstep and receipt.sent ~= false then
                local parts = {}
                for k, v in pairs(receipt) do
                    if type(v) ~= "table" then parts[#parts + 1] = tostring(k) .. "=" .. tostring(v) end
                end
                table.sort(parts)
                w.receipt_text = table.concat(parts, " ")
                w.server_wait = true
                return "waiting"
            else
                w.grace = true
            end
        elseif why ~= "pending" then
            w.ticket = nil
            w.failed = tostring(why)
        end
        if not started and w.ticket then return "waiting" end
    end
    if started then
        if s.debug_log:get() then trace("started " .. tostring(w.id) .. " via " .. tostring(w.key)) end
        if w.key then
            good_key[w.id .. "#" .. tostring(w.set)] = w.key
            bad_key[w.key .. "#" .. tostring(w.set)] = nil
            bad_count[tostring(w.key) .. "#" .. tostring(w.set)] = nil
        end
        aim_at_ground[w.id .. "#miss"] = 0
        if w.key and held[w.key] and not readied:started(w.item, w.key) then release_key(w.key) end
        cast.waiting = nil
        return "started", w.id, w.item, w
    end
    if w.failed then
        if w.failed:find("^disabled") or w.failed:find("^inproc_disabled") then
            if not direct_disabled then core.log_warning("Co-Pilot: direct actions are off until PoE restarts (" .. w.failed .. "), using the fallback keys") end
            direct_disabled = w.failed
        end
        trace("receipt " .. tostring(w.id) .. " failed: " .. w.failed)
        state.cast_note = "refused: " .. w.failed
        cast.waiting = nil
        release_key(w.key)
        return "retry", w.id
    end
    if w.grace then
        w.grace = false
        return "waiting"
    end
    release_key(w.key)
    rejected[w.id] = true
    trace("receipt " .. tostring(w.id) .. " did not start (action now " .. tostring(action_name) .. ")")
    cast.waiting = nil
    return "retry", w.id
end

local last_seq = nil

local function detect_execute(items)
    if tick.seq == nil or tick.seq == last_seq then return end
    last_seq = tick.seq
    each_instance(items, function(inst, item)
        if action_is(tick.action_name, item.id, item.name) then
            mark_used(item.id)
            safe(inst, "onSkillExecute")
        end
    end)
end

local run = { combo = nil, step = 1, count = 0, idle_ticks = 0, target_id = nil }

local function reset_run()
    run.combo = nil
    run.step = 1
    run.count = 0
    run.idle_ticks = 0
    run.target_id = nil
end

local function find_combo(uid)
    for _, c in ipairs(active_combos()) do
        if c.uid == uid then return c end
    end
    return nil
end

local function try_start_combo(tw, target)
    for _, combo in ipairs(active_combos()) do
        local first = combo.enabled and combo.steps and combo.steps[1]
        if first and first.id then
            local inst = instance_for(first)
            local ok, why = false, nil
            if inst then ok, why = safe(inst, "canUse", tw) end
            if inst then inst.lastReason = ok and "ready" or tostring(why) end
            if not ok then
                local me = core.object_manager.get_local_player()
                local soul = me and buff_stacks(me, "soul_eater") or 0
                local g = inst and core.skill_book.get_glory(inst.skillId)
                trace("combo " .. tostring(combo.name) .. " waits: " .. tostring(why) .. " (soul_eater " .. soul .. ", glory " .. tostring(g and g.amount) .. ")")
            end
            if ok then
                run.combo = combo.uid
                run.step = 1
                run.count = 0
                run.idle_ticks = 0
                run.target_id = target.id
                return combo
            end
        end
    end
    return nil
end

local function combo_tick(tw, busy)
    local combo = find_combo(run.combo)
    if not combo or not combo.enabled then
        reset_run()
        return false
    end
    local step = combo.steps[run.step]
    local inst = step and instance_for(step)
    if not inst then
        reset_run()
        return false
    end
    local label = combo.name .. " " .. run.step .. "/" .. #combo.steps .. ": " .. (step.name or step.id or "?")
    local ok, why = safe(inst, "canUse", tw)
    inst.lastReason = ok and "ready" or tostring(why)
    if not ok then
        if busy then
            run.idle_ticks = 0
        else
            run.idle_ticks += 1
        end
        state.status = label .. " waiting (" .. tostring(why) .. ")"
        if run.idle_ticks >= 2 then
            core.log("Co-Pilot: " .. combo.name .. " stopped at step " .. run.step .. " (" .. tostring(why) .. ")")
            reset_run()
            return false
        end
        return true
    end
    run.idle_ticks = 0
    safe(inst, "use", tw, nil)
    state.status = label
    return true
end

local rotation = { last = 0 }

local function rotation_order()
    local n = #SK()
    local order = {}
    local start = 1
    if s.rotation_mode:get() == 0 and rotation.last >= 1 and rotation.last <= n then start = rotation.last + 1 end
    for k = 0, n - 1 do order[#order + 1] = ((start - 1 + k) % n) + 1 end
    return order
end

local CLOSE_CELLS = 12
local CLOSE_MS = 1500
local close = { at = -math.huge, basics = {} }

local function basic_insts()
    local out = {}
    for id, entry in pairs(catalog.by_id) do
        local row = id:find("^player_melee") and pick_row(entry)
        if row and row.can_use ~= false and row.weapon_ok ~= false then
            local item = close.basics[id]
            if not item then
                item = { uid = "basic:" .. id, id = id, name = entry.name or id, enabled = true, target = 1, count = 1, conditions = {}, settings = { range = CLOSE_CELLS } }
                close.basics[id] = item
            end
            out[#out + 1] = instance_for(item)
        end
    end
    return out
end

local function basic_attack(tw)
    for _, inst in ipairs(basic_insts()) do
        if not rejected[inst.item.id] then
            if safe(inst, "canUse", tw) then
                safe(inst, "use", tw, nil)
                if cast.waiting then
                    state.status = "Nothing else ready: normal attack"
                    return true
                end
            end
        end
    end
    return false
end

local function attack_anyway(tw)
    if not tw or tw:getDistanceToPlayer() - tw:getObjectSize() > CLOSE_CELLS then return false end
    close.at = core.get_update_time()
    if tick.cond_ctx and tick.cond_ctx.close then return basic_attack(tw) end
    return false
end

local function rotation_tick(tw)
    if swap_pending() then
        state.status = "Swapping weapon set"
        return
    end
    if tick.cond_ctx then tick.cond_ctx.close = tw ~= nil and core.get_update_time() - close.at < CLOSE_MS and tw:getDistanceToPlayer() - tw:getObjectSize() <= CLOSE_CELLS end
    if swap.for_uid and active_set() == swap.want then
        local uid = swap.for_uid
        swap.for_uid = nil
        swap.stay = true
        for index, item in ipairs(SK()) do
            if item.uid == uid and item.enabled then
                local inst = instance_for(item)
                local ok, why = false, nil
                if inst then ok, why = safe(inst, "canUse", tw) end
                if inst then inst.lastReason = ok and "ready" or tostring(why) end
                if not ok then
                    swap_unused[uid] = core.get_update_time()
                    trace((item.name or item.id) .. " not usable right after the weapon swap: " .. tostring(why))
                end
                if ok then
                    swap.stay = false
                    safe(inst, "use", tw, nil)
                    if not cast.waiting then swap_unused[uid] = core.get_update_time() end
                    rotation.last = index
                    state.status = "Rotation: " .. (item.name or item.id) .. " [" .. tostring(inst.shortName) .. "] after weapon swap"
                    return
                end
            end
        end
    end
    local Circle = require("bot.circle")
    local circling = Bot.running and Circle.active()
    if circling and Circle.walking() and not Bot.striking() then
        state.status = "Walking around the target"
        return
    end
    local order = rotation_order()
    for pos, index in ipairs(order) do
        local item = SK()[index]
        local holder = readied:holder_of(item)
        if holder and instances[item.uid] then instances[item.uid].inst.lastReason = "waits for " .. (holder.name or holder.id) .. " to be held" end
        if item.enabled and item.id and not holder then
            local inst = instance_for(item)
            if inst then
                local setup = item.id == "shroud" and tw ~= nil
                local ok, why
                if setup then
                    if core.get_update_time() < math.max(tick.shroud_retry or 0,tick.shroud_defer_until or 0) then ok, why = false, "Shroud retry delay"
                    else ok, why = tick.shroud_setup(inst, tw) end
                else ok, why = safe(inst, "canUse", tw) end
                if ok and rejected[item.id] then ok, why = false, "ignored by the server, trying the next skill" end
                if ok and swap.stay and item.set and item.set ~= active_set() then ok, why = false, "staying on the current weapon set" end
                if ok and Bot.striking() then
                    local types = safe(inst, "getSkillTypes")
                    if type(types) == "table" and (types.AppliesCurse or types.Mark) then ok, why = false, "only damage between dodges" end
                end
                if ok and circling then
                    local types = safe(inst, "getSkillTypes")
                    if type(types) == "table" and (types.AppliesCurse or types.Mark) then
                        if Circle.cursed(tw, item.id) then ok, why = false, "the target is already cursed" else Circle.note_curse(tw, item.id) end
                    end
                end
                inst.lastReason = ok and "ready" or tostring(why)
                if ok then
                    swap.stay = false
                    if setup then
                        tick.shroud_retry = core.get_update_time() + 350
                        tick.cast_shroud(inst)
                    else safe(inst, "use", tw, nil) end
                    if rotation_hold then
                        rotation_hold = false
                        return
                    end
                    if rotation.last_item ~= item then rotation.done = 0 end
                    rotation.last = index
                    rotation.last_item = item
                    state.status = "Rotation: " .. (item.name or item.id) .. " [" .. tostring(inst.shortName) .. "]" .. (((item.count or 1) > 1) and string.format(" %d/%d", (rotation.done or 0) + 1, item.count) or "")
                    for later = pos + 1, #order do
                        local slot = instances[SK()[order[later]].uid]
                        if slot then slot.inst.lastReason = "queued" end
                    end
                    return
                end
            end
        end
    end
    if tw then
        local out = 0
        local total = 0
        for _, item in ipairs(SK()) do
            local slot = item.enabled and instances[item.uid]
            if slot then
                total += 1
                if slot.inst.lastReason == "target out of range" then out += 1 end
            end
        end
        if total > 0 and out == total then
            state.out_at = core.get_update_time()
            trace(string.format("every skill says target out of range: distance %.1f, size %.1f, search range %d", tw:getDistanceToPlayer(), tw:getObjectSize(), s.range:get()))
        end
    end
    if attack_anyway(tw) then return end
    if next(rejected) ~= nil then rejected = {} end
    swap.stay = false
    state.status = tw and "No skill can be used" or ("No target" .. (state.no_target_why and (" (" .. state.no_target_why .. ")") or ""))
end

local function on_started(id)
    if not run.combo then return end
    local combo = find_combo(run.combo)
    local step = combo and combo.steps[run.step]
    if not step or step.id ~= id then return end
    run.count += 1
    if run.count >= (step.count or 1) then
        run.step += 1
        run.count = 0
        if run.step > #combo.steps then reset_run() end
    end
end

local path = { at = -math.huge, dest = nil, from = nil, locs = nil, costs = nil }

local function do_travel(now)
    if Bot.running then return false end
    local dest = Poe.getCursorLocation()
    local me = Poe.getLocalPlayer()
    if not dest or not me then return false end
    local pLoc = me:getLocation()
    if not path.locs or now - path.at > PATH_REFRESH_MS or path.dest:getDistanceXY(dest) > 5 or path.from:getDistanceXY(pLoc) > 10 then
        path.locs, path.costs = Travel.buildPath(dest)
        path.at, path.dest, path.from = now, dest, pLoc
    end
    local travel=find_rotation(config.travel_rotation)
    for _, item in ipairs(travel and travel.skills or SK()) do
        if item.enabled and item.id then
            local inst = instance_for(item)
            if inst then inst.skillId=key_of(item.id,item.set) end
            if inst and safe(inst, "needsPathfinding") then
                if safe(inst, "travel", dest, path.locs or { dest }, path.costs or { 0 }) and cast.waiting then
                    state.status = "Travel: " .. (item.name or item.id) .. " [" .. tostring(inst.shortName) .. "]"
                    return true
                end
            end
        end
    end
    return false
end

local was = { combat = false, travel = false }

local function stop_all(method)
    each_instance(active_items(), function(inst) safe(inst, method) end)
end

local function channeling(items)
    for _, item in ipairs(items) do
        local inst = instance_for(item)
        if inst then
            local current = safe(inst, "isCurrentAction")
            if current and ((inst.thisActionInitiatedByThis and safe(inst, "isChannelingSkill"))
                or ((item.id == "blade_vortex" or item.id == "cyclone") and inst.channel_started_at)) then
                return item, inst
            end
            if not current and inst.channel_started_at and core.get_update_time() - inst.channel_started_at > 1500 then
                inst.channel_started_at = nil
            end
        end
    end
    return nil
end

local ImpaleBoss = require("impale_boss")
local boss_seq = nil

-- Defensive recovery must not be hidden by the dedicated boss sequence or
-- by the normal rotation's channel lock. Only a configured ES rule opts in.
local function boss_recovery_ready(target, eff, now)
    if not combat_key.on or not target or target.boss ~= true or (eff.auto or 0) ~= 1
        or not tick.cond_ctx or tick.cond_ctx.es == nil
        or now < (tick.boss_recovery_retry_at or 0) then return nil end
    for _, item in ipairs(SK()) do
        if item.enabled and item.id == "convalescence_active" and not rejected[item.id] and tick.conval_ready(item, now) then
            local has_es_rule = false
            for _, cond in ipairs(item.conditions or {}) do
                if cond.label == "My energy shield <= %" and type(cond.value) == "number"
                    and tick.cond_ctx.es <= cond.value then has_es_rule = true; break end
            end
            if has_es_rule then
                local inst = instance_for(item)
                if inst then
                    -- Self skill: honour resource/cooldown/all configured conditions,
                    -- but don't require an enemy in the offensive handler's range.
                    local ok, why = safe(inst, "baseCanUse", nil)
                    inst.lastReason = ok and "ready (boss recovery)" or tostring(why)
                    if ok then return item, inst end
                end
            end
        end
    end
    return nil
end

function tick.shroud_candidate(me, tw, now)
    if not tw then return nil end
    if Bot.running and Bot.phase=="map" and Bot.essence_focus then return nil end
    if Bot.running and Bot.phase == "map" and now < (Bot.loot_wait_until or 0) then return nil end
    local a,b=known_buff_stacks(me,"stealth"),known_buff_stacks(me,"shroud_stealth")
    if a==nil or b==nil or a>0 or b>0 then
        tick.shroud_window_at=nil
        return nil
    end
    local whirling=false
    for _,item in ipairs(SK()) do if item.enabled and item.id=="whirling_blades" then whirling=true; break end end
    if not whirling then return nil end
    for _,item in ipairs(SK()) do
        if item.enabled and item.id=="shroud" then
            local inst=instance_for(item)
            -- Reserve the cast slot from actual readiness first. A failed
            -- landing search must not give Whirling Blades a new slot
            -- immediately; try another safe setup in the bounded window.
            if inst then inst.skillId=key_of(item.id,item.set) end
            local ready=inst and inst.skillId and inst.skillId~=0 and skill_ready(item.id,inst.skillId)
            -- A newly available charge (including a reset) cancels any
            -- leftover bounded retry delay from the preceding cast.
            if tick.shroud_was_ready==false and ready then
                tick.shroud_defer_until=nil
                tick.shroud_retry=nil
                tick.shroud_window_at=nil
            end
            tick.shroud_was_ready=ready==true
            if now < (tick.shroud_defer_until or 0) then return nil end
            local ok, why=false,"handler unavailable"
            if inst and inst.skillId and inst.skillId~=0 then ok,why=safe(inst,"baseCanUse",tw) end
            if ok then
                return inst
            else
                if inst then inst.lastReason=tostring(why) end
                if inst and inst.skillId and inst.skillId~=0 and skill_ready(item.id,inst.skillId) then
                    tick.shroud_note(now,why or "not usable")
                end
            end
        end
    end
    tick.shroud_window_at=nil
    return nil
end

function tick.shroud_note(now,why)
    if now-(tick.shroud_logged_at or -math.huge)>=2000 then
        tick.shroud_logged_at=now
        core.log("Co-Pilot: Shroud priority: "..tostring(why))
    end
end

function tick.shroud_priority(me, tw, now)
    local inst = tick.shroud_candidate(me, tw, now)
    if not inst then tick.shroud_reserved_until=nil; tick.shroud_window_at=nil; return false end
    -- Give Shroud a short exclusive retry window starting at the first
    -- available cast slot. Never hold combat indefinitely for a refusal.
    tick.shroud_window_at=tick.shroud_window_at or now
    if now-tick.shroud_window_at>=1000 then
        tick.shroud_window_at=nil
        tick.shroud_reserved_until=nil
        tick.shroud_defer_until=now+300
        tick.shroud_note(now,"setup retry window expired; continuing rotation")
        return false
    end
    tick.shroud_reserved_until = now + 1200
    if now<(tick.shroud_retry or 0) then
        state.status="Priority: waiting for Shroud retry"
        return true
    end
    local ok,why=tick.shroud_setup(inst,tw)
    tick.shroud_retry = now + 100
    if ok and tick.cast_shroud(inst) then
        tick.shroud_retry = now + 150
        state.status = "Priority: Shroud before Whirling Blades"
        return true
    end
    tick.shroud_note(now,ok and (cast.blocked or "cast refused") or (why or "no safe setup"))
    state.status="Priority: retrying Shroud"
    return true
end

function tick.shroud_setup(inst, tw)
    if not inst then return false, "handler unavailable" end
    local H = require("handlers.custom.ShroudSkillHandler")
    local ok, ready, why = pcall(H.canUseSetup, inst, tw)
    if not ok then return false, tostring(ready) end
    return ready, why
end

function tick.cast_shroud(inst)
    local spot = inst.setupSpot
    inst.setupSpot = nil
    if not spot then return false end
    -- Explicit safe ground point, even if the generic handler would use the
    -- target's position. Use the dedicated Shroud action flags.
    tick.shroud_setup_item = inst.item
    local ok, sent = pcall(runner.cast, inst, nil, spot, { flags = 0x0400 })
    tick.shroud_setup_item = nil
    if ok and sent then safe(inst, "onUse"); return true end
    return false
end

function tick.shroud_gate()
    local now = core.get_update_time()
    if Bot.running and Bot.phase=="map" and (Bot.essence_focus or now<(Bot.loot_wait_until or 0)) then
        tick.shroud_reserved_until=nil
        tick.shroud_window_at=nil
        return false
    end
    if action_is(tick.action_name,"blade_vortex","Blade Vortex") then return false end
    if now < (tick.shroud_reserved_until or 0) then return true end
    -- The map bot runs before the combat rotation and can issue a strike
    -- directly. Check the live cooldown again at that last send boundary.
    if not combat_key.on or not tick.target_row or not tick.cond_ctx
        or now - (tick.context_at or -math.huge) > 500 then return false end
    local me = core.object_manager.get_local_player()
    local row = tick.target_row
    if not me or not row.entity or not row.entity:is_valid() or not row.entity:is_alive() then return false end
    read_cds(me)
    local tw = Poe.wrap(row.entity,row)
    if tick.shroud_candidate(me,tw,now) then
        tick.shroud_reserved_until = now + 1200
        return true
    end
    return false
end

function tick.boss_frame(me, target, eff)
    local own_stealth = known_buff_stacks(me, "stealth")
    local shroud_stealth = known_buff_stacks(me, "shroud_stealth")
    local despair = known_buff_stacks(target.entity, "curse_chaos_weakness")
    local decay_ready, shroud_ready = true, false
    for _, it in ipairs(SK()) do
        if it.enabled and it.id == "shroud" then
            local key = key_of(it.id,it.set)
            shroud_ready = key ~= 0 and skill_ready(it.id,key)
            break
        end
    end
    for _, it in ipairs(SK()) do
        if it.enabled and it.id == "herald_of_chayula_active" then
            for _, cond in ipairs(it.conditions or {}) do
                if cond.label == "Estimated Decay burst >= % remaining life" or cond.label == "Enemy Decay >=" then
                    local ok = conditions_met({ cond }, tick.cond_ctx)
                    decay_ready = decay_ready and ok
                end
            end
            break
        end
    end
    return {
        decay_ready = decay_ready,
        ready = boss_ready(target),
        impales = known_buff_stacks(target.entity, "impaled_debuff"),
        blades = known_buff_stacks(me, "blade_vortex_counter"),
        hp = target.health_percent,
        hp_goal = tonumber(eff.boss_hp_goal) or 95,
        blade_goal = tonumber(eff.boss_blade_goal) or 40,
        stealth = (own_stealth or 0) > 0 or (shroud_stealth or 0) > 0,
        despair = despair ~= nil and despair > 0,
        shroud_ready = shroud_ready,
    }
end

function tick.release_channel(inst, now)
    if not inst.channel_release_at then inst.channel_release_at = now end
    if now - (inst.channel_release_try or -math.huge) < 300 then return end
    inst.channel_release_try = now
    safe(inst, "releaseSkill")
    if now - inst.channel_release_at >= 650 then
        core.combat.stop_action({ skill = inst.channel_key or inst.skillId, queued = true })
    end
end

-- A confirmed action advances the setup. Unavailable conditional attacks
-- are remembered and retried once their actual resource gate opens.
tick.sand = {}
tick.sand_needs_open=true
tick.sand_setup={}
function tick.sand_state(eff,target,now)
    local q=tick.sand
    local boss=(eff.auto or 0)==1 or (target~=nil and (target.boss==true or target.rarity=="rare" or target.rarity=="unique"))
    if q.uid~=eff.uid or q.boss~=boss or (boss and target and q.target~=target.id)
        or (q.last and now-q.last>12000) then
        q={uid=eff.uid,target=target and target.id,step=1,pending={},retry={},boss=boss}
        local me=core.object_manager.get_local_player()
        local remaining=me and tick.sand_buff and tick.sand_buff(me)
        if remaining and remaining>=5 then q.step=6 end
        if tick.sand_setup.blast_due and (not remaining or remaining<5) then q.pending.sandblast=true end
        tick.sand=q
    end
    q.magic=Bot.running and Bot.phase=="map" and target~=nil and target.rarity=="magic"
    if target then
        q.target=target.id; q.last=now
        local s=tick.sand_setup
        if s.mark_confirmed and s.mark_id==target.id and now<(s.mark_until or 0) then
            q.mark_target=target.id
            if q.step==1 then q.step=2 end
        end
    end
    return q
end

function tick.sand_buff(me)
    local buffs=me:get_buffs()
    if type(buffs)~="table" then return nil end
    local remaining=0
    for _, b in ipairs(buffs) do
        local label=tostring(b.name or ""):lower()
        local visual=tostring(b.buff_visual or ""):lower()
        local display=tostring(b.display_name or b.definition_name or ""):lower()
        local linked=b.skill_instance_id
        local blast=catalog.by_id.sandblast
        local by_skill=false
        for _, row in ipairs(blast and blast.rows or {}) do
            if linked and linked==row.instance_id then by_skill=true; break end
        end
        if by_skill or label=="sand_vortex" or visual=="sand_vortex" or label=="sandblast" or label:find("sand_disk",1,true) or label:find("sandblast",1,true)
            or visual:find("sandblast",1,true) or visual:find("sand_disk",1,true)
            or display:find("sand disk",1,true) or display:find("sandblast",1,true) then
            local t=tonumber(b.time_left)
            if t and t<math.huge then remaining=math.max(remaining,t) end
        end
    end
    return remaining
end

-- Check actual self buff links and labels, not merely the previous cast.
function tick.sand_cry_buff(me)
    if not me then return nil,"player missing" end
    local buffs=me:get_buffs()
    if type(buffs)~="table" then return nil,"buffs unreadable" end
    local cry=catalog.by_id.ancestral_cry
    local best,label=0,nil
    for _,b in ipairs(buffs) do
        local name=tostring(b.name or ""):lower()
        local visual=tostring(b.buff_visual or ""):lower()
        local display=tostring(b.display_name or b.definition_name or ""):lower()
        local linked=false
        for _,row in ipairs(cry and cry.rows or {}) do
            if b.skill_instance_id and b.skill_instance_id==row.instance_id then linked=true; break end
        end
        -- The live client verified this exact buff definition. A skill-cost
        -- or other linked transient buff is not the warcry.
        if name=="ancestral_cry" or (linked and (visual=="ancestral_cry" or display=="ancestral cry")) then
            local left=tonumber(b.time_left)
            if left and left>best and left<math.huge then best,label=left,b.name or b.display_name end
        end
    end
    return best,label
end
function tick.sand_cry_snapshot(me)
    local left,name=tick.sand_cry_buff(me)
    if left==nil then return "unreadable: "..tostring(name) end
    if left>0 then return string.format("active %.2fs (%s)",left,tostring(name)) end
    return "not active"
end

-- This is a shared disk lifecycle, not tied to a particular target or rotation.
function tick.sand_frenzy(me)
    local n=0
    for _, b in ipairs(me and me:get_buffs() or {}) do
        if tostring(b.name or ""):lower()=="frenzy_charge" then
            n+=tonumber(b.stacks or b.stack_count or b.count or b.charges) or 1
        end
    end
    return n
end

function tick.sand_monitor(me,now)
    local s=tick.sand_setup
    local remaining=tick.sand_buff(me)
    if remaining==nil then return nil end
    if remaining<5 and (not s.blast_at or now-s.blast_at>1600) then
        s.primed=false; s.scour_confirmed=false; s.scour_due=false
    elseif remaining>=5 then
        s.blast_due=false
        if s.scour_confirmed and remaining>=68 and not s.primed then
            s.primed=true; s.scour_due=false; s.mark_id=nil; s.mark_until=nil; s.mark_confirmed=nil
            core.log("Co-Pilot: Sandblast + Scour ready for mobility ("..string.format("%.1fs",remaining)..")")
        elseif not s.primed and now-(s.scour_at or -math.huge)>1500 then
            s.scour_due=true
        end
    end
    return remaining
end

function tick.sand_dash_ready()
    local me=core.object_manager.get_local_player()
    local r=me and tick.sand_monitor(me,core.get_update_time())
    return tick.sand_setup.primed==true and r~=nil and r>=5
end

-- Glory counters are readable even while holding the other weapon set.
-- Bank Cry until Blast has its own full Glory instead of spending Cry
-- prematurely and letting its eight-second buff expire while building Blast.
function tick.sand_glory_ready(id)
    local c=catalog.by_id[id]
    local readable=false
    for _,row in ipairs(c and c.rows or {}) do
        local g=core.skill_book.get_glory(row.instance_id)
        if g then
            readable=true
            if g.ready==true then return true end
        end
    end
    if readable then return false end
    return nil
end

-- Resource readiness is independent of whether the other weapon is held or
-- the current Channel owns the action queue.
function tick.sand_priority(me)
    local left=tick.sand_buff(me)
    if left==nil then return nil end
    if left<5 and tick.sand_glory_ready("sandblast")==true then
        local cry=tick.sand_cry_buff(me)
        if cry and cry>=1.5 then return "sandblast" end
        if tick.sand_glory_ready("ancestral_cry")==true and core.get_update_time()-(tick.sand_setup.cry_at or -math.huge)>=250 then return "ancestral_cry" end
    end
    if left>=5 and tick.sand_setup.scour_due then
        local charges=tick.sand_frenzy(me)
        if charges>=3 or (charges>=1 and left<12) then return "channelled_sand_scour" end
    end
    return nil
end

function tick.sand_priority_swap(id,now)
    if not id then return false end
    for _,item in ipairs(SK()) do
        if item.enabled and item.id==id then
            local key=key_of(id,item.set)
            local want=item.set or (key~=0 and key_set(key))
            if (want==1 or want==2) and active_set() and active_set()~=want and s.auto_swap:get() then
                tick.sand_swap_until=now+400
                if tick.busy and tostring(tick.action_name or ""):lower():find("move",1,true) then OrbMove.stop_moving()
                else swap_to(want,item.uid) end
                state.status="Preparing weapon set for "..item.name
                return true
            end
            return false
        end
    end
    return false
end

function tick.sand_item(id,tw,now,q)
    for _, item in ipairs(SK()) do
        if item.enabled and item.id==id then
            local h=instance_for(item)
            if not h then return nil end
            if now<(q.retry[id] or 0) then return nil,"retry delay" end
            if id=="sandblast" then
                local me=core.object_manager.get_local_player()
                local remaining=me and tick.sand_buff(me)
                if remaining and remaining>=5 then h.lastReason="Sand Disk "..string.format("%.1fs",remaining); return nil end
                local cry=tick.sand_cry_buff(me)
                if not cry or cry<1.5 then
                    h.lastReason="Waiting for active Ancestral Cry"
                    return nil,"waiting for active Ancestral Cry"
                end
            end
            if id=="ancestral_cry" then
                local me=core.object_manager.get_local_player()
                local cry=tick.sand_cry_buff(me)
                if cry and cry>=1.5 then return nil,"Ancestral Cry already active" end
                if now-(tick.sand_setup.cry_at or -math.huge)<250 then return nil,"waiting for Cry buff receipt" end
                if tick.sand_glory_ready("sandblast")~=true then return nil,"banking Cry until Sandblast Glory is full" end
            end
            if id=="channelled_sand_scour" then
                local me=core.object_manager.get_local_player()
                local remaining=me and tick.sand_buff(me)
                if not remaining or remaining<5 then return nil,"Sandblast not active" end
                local charges=tick.sand_frenzy(me)
                if charges<1 or (charges<3 and remaining>=12) then return nil,"waiting for full Frenzy charges" end
                if not tick.sand_setup.scour_due then return nil,"Scour already applied" end
            end
            local ok,why=safe(h,"canUse",tw)
            h.lastReason=ok and "ready" or tostring(why)
            if ok then return h end
            return nil,why
        end
    end
end

function tick.sand_started(q,item,now,receipt)
    if not item then return end
    local s=tick.sand_setup
    if item.handlerName=="SandRotationSkillHandler" then
        if item.id=="snipers_mark" then
            local id=receipt and receipt.sand_mark_target or (q and q.pending_target)
            if id then
                s.mark_id=id; s.mark_until=now+6000; s.mark_confirmed=true
                if q then q.mark_target=id end
                core.log("Co-Pilot: automated Sniper\'s Mark confirmed; locking target "..tostring(id).." for Cyclone")
            end
        elseif item.id=="cyclone" then
            if receipt and receipt.sand_cyclone_target==s.mark_id then
                s.mark_until=now+6000
                if now-(s.cyclone_log or -math.huge)>1200 then
                    s.cyclone_log=now; core.log("Co-Pilot: Cyclone started on marked target "..tostring(s.mark_id))
                end
            end
        elseif item.id=="ancestral_cry" then
            s.cry_at=now
            core.log("Co-Pilot: Ancestral Cry cast confirmed; live Cry buff "..tick.sand_cry_snapshot(core.object_manager.get_local_player()))
        elseif item.id=="sandblast" then
            s.blast_at=now; s.blast_due=false; s.scour_due=true; s.primed=false; s.scour_confirmed=false
            core.log("Co-Pilot: Sandblast confirmed; Cry before cast: "..tostring(receipt and receipt.sand_cry_before or "not sampled").."; Scour queued")
        elseif item.id=="channelled_sand_scour" then
            s.scour_at=now; s.scour_confirmed=true; s.scour_due=false
            tick.sand_scour_until=now+1100
            core.log("Co-Pilot: Sand Scour confirmed; checking actual disk duration")
        end
    end
    if not q or q.pending_uid~=item.uid then return end
    q.pending_uid=nil
    q.retry[item.id]=nil
    if item.id=="snipers_mark" then
        q.mark_target=s.mark_id or q.pending_target; tick.sand_needs_open=false
    end
    q.pending_target=nil
    if q.setup_step==q.step then
        q.pending[item.id]=nil
        q.step+=1
    elseif q.pending[item.id] then q.pending[item.id]=nil end
    q.setup_step=nil
    if item.id=="sandblast" then q.blast_at=now; q.refreshed=false end
    if item.id=="channelled_sand_scour" then q.scour_at=now end
end

function tick.sand_prepare(q,me,tw,now)
    local remaining=tick.sand_monitor(me,now)
    if not tw or remaining==nil then return end
    local s=tick.sand_setup
    if remaining>=5 then
        q.step=6; q.pending.sandblast=nil; q.pending.ancestral_cry=nil; q.pending.snipers_mark=nil; q.pending.cyclone=nil
    elseif q.step>=6 and not q.refreshed and now-(s.blast_at or -math.huge)>1600 then
        q.refreshed=true
        s.blast_due=true
        if q.boss then
            q.pending.sandblast=true
        else
            q.step=1; q.pending={}
        end
    end
end

function tick.sand_sustain_set(q,now)
    if active_set()==1 then
        tick.sand_swap_until=nil
        if swap.for_uid=="sand:sustain" then swap.for_uid=nil end
        return true
    end
    if not active_set() then return false end
    tick.sand_swap_until=now+850
    if swap_pending() then return false end
    if tick.busy and tostring(tick.action_name or ""):lower():find("move",1,true) then
        OrbMove.stop_moving()
        state.status="Stopping movement to switch to weapon set I"
        return false
    end
    if swap_to(1,"sand:sustain") then core.log("Co-Pilot: Sand setup complete; switching to weapon set I") end
    return false
end

-- Spend banked Glory and Frenzy before entering the next pack.
function tick.sand_idle(q,me,now)
    if cast.waiting or swap_pending() or now<(tick.sand_scour_until or 0) then return false end
    local remaining=tick.sand_monitor(me,now)
    if remaining==nil then return false end
    local s=tick.sand_setup
    local function send(id)
        local h=tick.sand_item(id,nil,now,q)
        if not h then return false end
        local pos=me:get_position()
        if not pos then return false end
        local cry_before=id=="sandblast" and tick.sand_cry_snapshot(me) or nil
        safe(h,"use",nil,Poe.Loc(pos.x,pos.y))
        if cast.waiting then
            if cry_before then cast.waiting.sand_cry_before=cry_before end
            q.pending_uid=h.item.uid; q.setup_step=nil; q.pending_target=nil
            state.status="Pre-buff: "..h.item.name
            core.log("Co-Pilot: pre-buff "..h.item.name.." without a target")
            return true
        end
        if swap_pending() then return true end
        q.retry[id]=now+150
        return false
    end
    local priority=tick.sand_priority(me)
    if priority and (tick.sand_priority_swap(priority,now) or send(priority)) then return true end
    if remaining<5 then
        if send("ancestral_cry") then return true end
        if send("sandblast") then return true end
    elseif s.scour_due and send("channelled_sand_scour") then return true end
    return false
end

function tick.sand_tick(q,me,tw,now)
    if not tw then return end
    tick.sand_prepare(q,me,tw,now)
    local order={"snipers_mark","cyclone","ancestral_cry","sandblast","channelled_sand_scour"}
    local function send(h,step)
        if not h then return false end
        local id=h.item.id
        local target_id=tw.e:get_id()
        if Bot.running and (id=="snipers_mark" or id=="cyclone") then
            if OrbMove.sprint_holding() then
                OrbMove.sprint_stop("marked-target combat")
                tick.sand_cast_hold=now+350
                state.status="Ending sprint before "..h.item.name
                return true
            end
            if now<(tick.sand_cast_hold or 0) then return true end
        end
        local cry_before=id=="sandblast" and tick.sand_cry_snapshot(me) or nil
        safe(h,"use",tw,nil)
        if cast.waiting then
            if cry_before then cast.waiting.sand_cry_before=cry_before end
            q.pending_uid=h.item.uid; q.setup_step=step; q.pending_target=target_id
            if id=="snipers_mark" then
                tick.sand_setup.mark_id=target_id; tick.sand_setup.mark_until=now+2500; tick.sand_setup.mark_confirmed=false
                cast.waiting.sand_mark_target=target_id
            elseif id=="cyclone" then
                cast.waiting.sand_cyclone_target=target_id
                tick.sand_setup.retry_cyclone=nil
            end
            state.status=(q.boss and "Boss" or "Mapping")..": "..h.item.name
            return true
        end
        if swap_pending() then return true end
        q.retry[h.item.id]=now+((h.item.id=="cyclone" or h.item.id=="sandblast" or h.item.id=="ancestral_cry") and 120 or 300)
        return false
    end
    local setup=tick.sand_setup
    if now<(tick.sand_scour_until or 0) then return end
    local priority=tick.sand_priority(me)
    if priority then
        if tick.sand_priority_swap(priority,now) then return end
        local h,why=tick.sand_item(priority,tw,now,q)
        if send(h,nil) then return end
        if priority=="sandblast" and now-(setup.priority_log or -math.huge)>1000 then
            setup.priority_log=now
            core.log("Co-Pilot: Cry active / Blast Glory ready; Blast blocked by "..tostring(why or "cast receipt"))
        end
    end
    if setup.scour_due and send(tick.sand_item("channelled_sand_scour",tw,now,q),nil) then return end
    if setup.blast_due and q.step>=3 then
        -- Cry is now mandatory, not optional. If the client says that the
        -- buff is absent, keep Cycloning the locked target to build Glory.
        if send(tick.sand_item("ancestral_cry",tw,now,q),nil) then return end
        if send(tick.sand_item("sandblast",tw,now,q),nil) then return end
        if now-(setup.cry_wait_log or -math.huge)>=3500 and tick.sand_glory_ready("sandblast")==true then
            setup.cry_wait_log=now
            local _,why=tick.sand_item("ancestral_cry",tw,now,q)
            local left=tick.sand_cry_buff(me)
            if not left or left<1.5 then core.log("Co-Pilot: holding Sandblast until Cry buff; "..tostring(why or "Cry ready, awaiting cast")) end
        end
    end
    while q.step<=5 do
        local id=order[q.step]
        if id=="snipers_mark" and Bot.running and Bot.pilot.sand_unbuffed() and tw:getDistanceToPlayer()-tw:getObjectSize()>50 then
            state.out_at=now; state.status="Approaching Cyclone range before Mark"; return
        end
        local h,why=tick.sand_item(id,tw,now,q)
        if id=="snipers_mark" and tw:hasBuff("snipers_mark") then
            q.mark_target=tw.e:get_id(); tick.sand_needs_open=false; q.step+=1
            setup.mark_id=q.mark_target; setup.mark_until=now+6000; setup.mark_confirmed=true
        elseif id=="cyclone" and not q.boss and q.mark_target~=tw.e:get_id() then
            if not (Bot.running and Bot.pilot.sand_unbuffed()) then q.step=1; break end
            if send(h,nil) then return end
            q.step=1; break
        elseif send(h,q.step) then return
        elseif id=="snipers_mark" and not q.boss and (h or why=="retry delay" or why=="target out of range") then
            if why=="target out of range" then state.out_at=now end
            state.status="Opening with Sniper's Mark: "..tostring(why or "waiting for cast")
            if Bot.running and Bot.pilot.sand_unbuffed() and send(tick.sand_item("cyclone",tw,now,q),nil) then return end
            return
        elseif id=="cyclone" or (id=="snipers_mark" and not q.boss) then
            if why=="target out of range" then state.out_at=now end
            if id=="cyclone" then
                -- Mark range is much larger than Cyclone range. Force a
                -- short, non-sprinting approach to the actual locked target.
                if Bot.running and why=="target out of range" and now-(setup.close_at or -math.huge)>250 then
                    local pos=me:get_position()
                    local tp=tw.e:get_position()
                    if pos and tp then
                        local gap=OrbMove.dist(pos,tp)
                        local reach=math.max(4,math.min(10,gap-2))
                        local f=math.max(0,(gap-reach)/math.max(1,gap))
                        local cell=OrbMove.spot(pos.x+(tp.x-pos.x)*f,pos.y+(tp.y-pos.y)*f,3)
                        if cell and not require("bot.crystals").position_blocked(cell) then
                            setup.close_at=now
                            OrbMove.sprint_stop("closing on marked target")
                            OrbMove.urgent({now=now,pos=pos},cell)
                            state.status="Closing on Sniper's Mark target"
                            return
                        end
                    end
                end
                if q.mark_target==tw.e:get_id() and tw:getDistanceToPlayer()-tw:getObjectSize()<=CLOSE_CELLS and why~="retry delay" then
                    if basic_attack(tw) then return end
                end
            end
            if id=="cyclone" and now-(setup.wait_cyclone_log or -math.huge)>2000 then
                setup.wait_cyclone_log=now; core.log("Co-Pilot: Cyclone waiting on marked target: "..tostring(why or "cast unavailable"))
            end
            break
        else
            if id=="sandblast" then
                local remaining=tick.sand_buff(me)
                if remaining and remaining<5 then
                    setup.blast_due=true
                    if now-(setup.wait_log or -math.huge)>4000 then
                        setup.wait_log=now; core.log("Co-Pilot: Sandblast deferred: "..tostring(why or "not ready"))
                    end
                end
            end
            if id~="snipers_mark" or not tw:hasBuff("snipers_mark") then q.pending[id]=true end
            q.step+=1
        end
    end
    if q.step>=6 then
        -- Retry a skipped resource-gated setup in the original order.
        for i=1,5 do
            local id=order[i]
            if q.pending[id] and send(tick.sand_item(id,tw,now,q),nil) then return end
        end
    end
    if (Bot.running and Bot.pilot.sand_unbuffed()) or q.boss or (q.magic and setup.primed) or ((setup.blast_due or setup.scour_due or q.step==2) and (q.mark_target==tw.e:get_id() or tw:hasBuff("snipers_mark"))) then
        local h,why=tick.sand_item("cyclone",tw,now,q)
        if send(h,nil) then return end
        if why=="target out of range" then state.out_at=now end
    elseif (setup.blast_due or setup.scour_due) and not q.boss then
        if send(tick.sand_item("snipers_mark",tw,now,q),nil) then return end
    end
    if not setup.blast_due and not setup.scour_due and (q.step>=6 or not q.boss) and not tick.sand_sustain_set(q,now) then return end
    if tw:getDistanceToPlayer()-tw:getObjectSize()<=CLOSE_CELLS then
        if basic_attack(tw) then return end
    else
        -- Do not wait motionless at Mark range when Cyclone cannot begin.
        state.out_at=now
    end
    state.status="Sand rotation: closing in or waiting for mana / Glory"
end

local function impale_boss_tick(me, tw, target, eff)
    if not boss_seq or boss_seq.id ~= target.id then boss_seq = ImpaleBoss.new(target.id) end
    local id, note = ImpaleBoss.next(boss_seq, tick.boss_frame(me, target, eff))
    state.status = note
    if not id then return end
    if id == "whirling_blades" and tick.shroud_priority(me,tw,core.get_update_time()) then return end
    for _, item in ipairs(SK()) do
        if item.id == id and item.enabled then
            local inst = instance_for(item)
            if not inst then state.status = note .. " (handler unavailable)"; return end
            tick.boss_sequence_item = item
            local ok, why
            if id == "shroud" then ok, why = tick.shroud_setup(inst, tw)
            else ok, why = safe(inst, "canUse", tw) end
            inst.lastReason = ok and "ready" or tostring(why)
            if ok then
                if id == "shroud" then tick.cast_shroud(inst) else safe(inst, "use", tw, nil) end
                if cast.waiting then boss_seq.pending_uid = item.uid end
            else
                state.status = note .. " (" .. tostring(why) .. ")"
                if id == "shroud" and boss_seq.phase == "shroud" then
                    -- If no safe setup point is available, keep building Impales;
                    -- retry Shroud before another Whirling Blades when usable.
                    boss_seq.phase = "impale"
                    tick.shroud_retry = core.get_update_time() + 350
                end
            end
            tick.boss_sequence_item = nil
            return
        end
    end
    state.status = note .. " (missing or disabled skill: " .. id .. ")"
end

local function do_skills(me, now)
    local from = me:get_position()
    if not from then return end
    read_cds(me)
    Poe.begin_tick(me, now)
    local inside, room_key = false, nil
    if combat_key.on and s.pause_no_target:get() then inside, room_key = in_boss_room(me, from, now) end
    local target = nil
    if combat_key.on then
        local keep = run.combo and run.target_id or (s.sticky:get() and state.target_id or nil)
        local reach = 0
        each_instance(active_items(), function(inst)
            local ok, r = pcall(inst.getCurrentMaxSkillDistance, inst)
            if ok and type(r) == "number" and r > reach then reach = r end
        end)
        local range = s.range:get()
        if reach > 0 then range = math.min(range, reach) end
        state.reach = range
        local setup=tick.sand_setup
        local locked=setup and now<(setup.mark_until or 0) and setup.mark_id or nil
        local startup=Bot.running and Bot.phase=="map" and Bot.pilot.sand_active and Bot.pilot.sand_active()
            and Bot.pilot.sand_unbuffed()
        target = pick_target(from, range, keep, inside, locked, startup, Bot.running and Bot.phase=="map" and Bot.pilot.sand_primed())
        if startup and locked and target and target.id~=locked and (target.distance or 999)<=18 then
            setup.mark_id,setup.mark_until,setup.mark_confirmed=nil,nil,nil
            tick.sand.step=1; tick.sand.mark_target=nil; tick.sand.pending={}
            core.log("Co-Pilot: released distant/unreachable Mark lock for nearby target "..tostring(target.id))
        end
    end
    if target then
        remember_target(target)
    else
        reset_target()
    end
    if run.combo and (not target or run.target_id ~= target.id) then reset_run() end

    local seq, action_name, busy = current_action(me)
    tick.seq, tick.action_name, tick.target_row, tick.busy = seq, action_name, target, busy
    if not target then tick.context_at=nil; tick.shroud_reserved_until=nil; tick.shroud_window_at=nil end
    if Bot.running and Bot.phase == "map" and not target and (Bot.essence_focus or now < math.max(Bot.encounter_wait_until or 0, Bot.loot_wait_until or 0)) then
        local _, old_inst = channeling(active_items())
        if old_inst then safe(old_inst, "stopAttacking") end
        if next(held) ~= nil then release_all_held() end
        if cast.waiting then release_key(cast.waiting.key); cast.waiting = nil end
        reset_run()
        state.status = now < (Bot.loot_wait_until or 0) and "Waiting for container loot" or "Waiting for encounter to activate"
        return
    end
    local eff = effective_rotation(target)
    local waiting_boss = combat_key.on and target and target.boss == true and s.boss_ready:get() and not boss_ready(target)
    local waiting_target = combat_key.on and inside and (not target or (target.boss == true and not boss_ready(target)))
    if target and target.boss == true and boss_ready(target) then
        boss_room_cache.last_id, boss_room_cache.last_room = target.id, room_key
    end
    if (waiting_boss or waiting_target) and eff.sand_sequence then
        target=nil; reset_target()
    elseif waiting_boss or waiting_target then
        local _, old_inst = channeling(active_items())
        if old_inst then safe(old_inst, "stopAttacking") end
        if next(held) ~= nil then release_all_held() end
        if cast.waiting then release_key(cast.waiting.key); cast.waiting = nil end
        reset_run()
        if waiting_target and travel_key.on and s.travel_mode:get() ~= 2 and not old_inst then
            if do_travel(now) then return end
        end
        state.status = "Waiting for hittable boss / life bar"
        return
    end
    if eff ~= current_rotation then
        if current_rotation and current_rotation.sand_sequence then
            local old_item, old_inst=channeling(active_items())
            if old_item and old_item.id=="cyclone" and eff.sand_sequence and Bot.running and Bot.pilot.sand_unbuffed() then
                eff=current_rotation -- retain channel across changing normal/rare targets
            end
            if old_item and old_item.id=="cyclone" and eff~=current_rotation then
                tick.release_channel(old_inst,now)
                state.status="Releasing Cyclone before rotation switch"
                return
            end
        end
        if current_rotation then trace("rotation switched to " .. tostring(eff.name)) end
        current_rotation = eff
        rotation.last = 0
        rotation.done = 0
        rotation.last_item = nil
        rotation.repeat_uid = nil
    end

    local want_set = tonumber(eff.set) or 0
    if not (combat_key.on and target) and swap.from == nil then swap.for_uid = nil end
    local for_skill = type(swap.for_uid) == "number" and active_set() == swap.want
    if want_set > 0 and target and not for_skill and not cast.waiting and active_set() ~= nil and active_set() ~= want_set and not swap_pending() then
        swap_to(want_set, "rotation:" .. tostring(eff.uid))
    end
    tick.cond_ctx = make_context(me, target, me:get_vitals())
    for _, item in ipairs(SK()) do
        if item.enabled and item.id == "convalescence_active" then tick.conval_ready(item, now) end
    end
    tick.context_at = now
    local tw = target and Poe.wrap(target.entity, target) or nil
    if not tw and next(held) ~= nil then release_all_held() end

    local items = active_items()
    each_instance(items, function(inst, item)
        inst.skillId = key_of(item.id, item.set)
        safe(inst, "onPulse")
    end)
    detect_execute(items)
    local result, id, started_item, receipt = update_waiting(seq, action_name)
    local sand = eff.sand_sequence and tick.sand_state(eff,target,now) or nil
    if sand and result=="retry" and id then
        sand.retry[id]=now+((id=="cyclone" or id=="sandblast" or id=="ancestral_cry") and 120 or 300); sand.pending_uid=nil; sand.pending_target=nil; rejected[id]=nil
        if id=="cyclone" then
            tick.sand_setup.retry_cyclone=true
            core.log("Co-Pilot: Cyclone did not start; retaining marked target and retrying")
        elseif id=="snipers_mark" and not tick.sand_setup.mark_confirmed then
            tick.sand_setup.mark_id=nil; tick.sand_setup.mark_until=nil
        end
        if id=="rending_dash" then aim_at_ground[id]=true end
    end
    if result == "started" then
        if sand then tick.sand_started(sand,started_item,now,receipt) end
        if id=="shroud" then
            tick.shroud_was_ready=false
            tick.shroud_defer_until=nil
            tick.shroud_window_at=nil
        end
        if id == "convalescence_active" or (started_item and started_item.id == "convalescence_active") then
            tick.conval_latched = true
            tick.conval_pending_until = now + 2000
        end
        on_started(id)
        if boss_seq and started_item and boss_seq.pending_uid == started_item.uid then
            ImpaleBoss.started(boss_seq, id)
            boss_seq.pending_uid = nil
        end
        if started_item and rotation.last_item == started_item then
            rotation.done = (rotation.done or 0) + 1
            if rotation.done < (started_item.count or 1) then
                rotation.last = rotation.last - 1
                if rotation.last < 1 then rotation.last = #SK() end
                rotation.repeat_uid = started_item.uid
            else
                rotation.done = 0
                rotation.repeat_uid = nil
            end
        end
    end
    if seq ~= nil and seq ~= tick.rejected_seq then
        tick.rejected_seq = seq
        if result ~= "retry" then rejected = {} end
    end

    if tick.boss_recovery_resume and (not combat_key.on or not target or
        target.id ~= tick.boss_recovery_resume.target_id or (eff.auto or 0) ~= 1) then
        tick.boss_recovery_resume = nil
    end
    local recovery_item, recovery_inst
    if result ~= "waiting" then recovery_item, recovery_inst = boss_recovery_ready(target, eff, now) end

    -- Entry conditions and release conditions are separate: 20 impales to start,
    -- zero to release. A failed buff read must never be interpreted as zero.
    if result ~= "waiting" then
        local ch_item, ch_inst = channeling(items)
        if recovery_item and ch_item and ch_item.id == "blade_vortex" then
            tick.boss_recovery_resume = { target_id = target.id, uid = ch_item.uid }
            tick.release_channel(ch_inst, now)
            state.status = "Releasing Blade Vortex for Convalescence"
            return
        end
        local rule = ch_item and ch_item.channel_stop
        local boss_vortex = ch_item and ch_item.id == "blade_vortex" and target and target.boss
        if boss_vortex then
            local limit = rule and tonumber(rule.max_seconds) or 0
            rule = { enabled = true, buff = "impaled_debuff", count = 0, max_seconds = limit > 0 and limit or 8 }
        end
        if type(rule) == "table" and rule.enabled == true then
            local stop_reason = nil
            if ch_inst.channel_target_id and (not target or target.id ~= ch_inst.channel_target_id) then
                stop_reason = "channel target lost"
            elseif target and target.entity and target.id == ch_inst.channel_target_id then
                local name = clean(rule.buff)
                local threshold = math.max(0, tonumber(rule.count) or 0)
                local stacks = name ~= "" and known_buff_stacks(target.entity, name) or nil
                if stacks ~= nil and stacks <= threshold then stop_reason = name .. " at " .. stacks .. " stacks" end
            end
            local max_seconds = tonumber(rule.max_seconds) or 0
            local elapsed = math.max(safe(ch_inst, "getChannelDurationMs") or 0, now - (ch_inst.channel_started_at or now))
            if boss_vortex and eff.boss_impale_sequence == true and not ch_inst.channel_release_at then
                if not boss_seq or boss_seq.id ~= target.id then boss_seq = ImpaleBoss.new(target.id); boss_seq.phase = "channel" end
                local frame = tick.boss_frame(me, target, eff)
                local end_reason = ImpaleBoss.channel_stop(boss_seq, frame, now, elapsed, max_seconds * 1000)
                if end_reason then
                    stop_reason = end_reason
                    ImpaleBoss.channel_end(boss_seq, frame, end_reason)
                end
            end
            if not stop_reason and max_seconds > 0 and elapsed >= max_seconds * 1000 then
                stop_reason = "channel time limit"
            end
            if stop_reason or ch_inst.channel_release_at then
                if boss_vortex and stop_reason and not ch_inst.channel_release_at then tick.vortex_retry_until = now + 1200 end
                tick.release_channel(ch_inst, now)
                state.status = "Releasing " .. (ch_item.name or ch_item.id) .. ": " .. (stop_reason or "waiting for release")
                return
            end
        end
    end
    -- Reserve even while Whirling Blades is executing, but never cancel
    -- a channel, an emergency recovery, or a legitimate in-flight cast.
    local scripted = combat_key.on and tw and target.boss == true and eff.boss_impale_sequence == true and (eff.auto or 0) == 1
    local _, active_channel = channeling(items)
    if combat_key.on and tw and not scripted and not active_channel and not recovery_item
        and tick.shroud_candidate(me,tw,now) then
        tick.shroud_reserved_until = now + 1200
    elseif cast.waiting and cast.waiting.id == "shroud" and now - (cast.waiting.at or now) < 1500 then
        tick.shroud_reserved_until = now + 200
    else
        tick.shroud_reserved_until = nil
    end
    if combat_key.on then
        each_instance(items, function(inst)
            -- The Sand channel branch below retargets only after checking
            -- priority casts and danger releases, including receipt fallback.
            if not (sand and inst.item.id=="cyclone") then safe(inst, "updateTarget", tw) end
        end)
    end
    if result == "waiting" then return end

    local moving = action_name ~= nil and tostring(action_name):lower():find("move", 1, true) ~= nil
    local boss_mode = combat_key.on and tw and target.boss == true and eff.boss_impale_sequence == true and (eff.auto or 0) == 1
    -- Reserve the very first free combat slot before new readied skills or
    -- combos can claim it. Active channels/holds and survival still win.
    local early_shroud_checked=false
    if combat_key.on and tw and not boss_mode and not recovery_item and not active_channel
        and not readied:holding() and (busy~=true or moving) then
        early_shroud_checked=true
        if tick.shroud_priority(me,tw,now) then return end
    end
    local holding, hold_note = readied:tick(not boss_mode and combat_key.on and tw or nil, busy == true and not moving)
    if holding then
        state.status = hold_note
        return
    end

    local ch_item, ch_inst = channeling(items)
    if sand and ch_item and ch_item.id=="cyclone" then
        tick.sand_prepare(sand,me,tw,now)
        local elapsed=now-(ch_inst.channel_started_at or now)
        local left=tick.sand_buff(me)
        local opening=left~=nil and left<5
        local priority=tick.sand_priority(me)
        local release=not tw or not combat_key.on or ch_inst.channel_release_at~=nil or priority~=nil
        -- Keep spinning through normal packs during Glory generation. Only
        -- release for actual setup availability, a confirmed danger, or no mobs.
        if not release and tw and elapsed>=1000 then
            if not opening and not sand.boss and not (sand.magic and tick.sand_setup.primed) and not tick.sand_setup.scour_due then release=true end
            if opening and (not tick.sand_setup.mark_confirmed or now>=(tick.sand_setup.mark_until or 0)) and sand.step==1 and
                now-(tick.sand_setup.mark_probe or -math.huge)>2500 and tick.sand_item("snipers_mark",tw,now,sand) then
                tick.sand_setup.mark_probe=now; release=true
            end
        end
        if priority and now-(tick.sand_setup.release_log or -math.huge)>250 then
            tick.sand_setup.release_log=now
            core.log("Co-Pilot: releasing Cyclone immediately for "..priority)
        end
        if release then tick.release_channel(ch_inst,now); state.status="Releasing Cyclone for next step"; return end
        if tw then runner.update_aim(ch_inst,tw,nil) end
    end
    if ch_item then
        trace("blocked by channel " .. tostring(ch_item.id) .. " (action " .. tostring(action_name) .. ")")
        state.status = "Channeling " .. (ch_item.name or ch_item.id) .. " [" .. tostring(ch_inst.shortName) .. "]"
        return
    end

    if busy == true and action_name and not tostring(action_name):lower():find("move", 1, true) then
        state.status = "Waiting for " .. tostring(action_name) .. " to finish"
        return
    end

    if recovery_item then
        -- A confirmed self-cast uses the saved ES threshold and doesn't advance
        -- the damage sequence. Throttle refusals so a failed cast can't stall it.
        tick.boss_recovery_item = recovery_item
        safe(recovery_inst, "use", "self", nil)
        tick.boss_recovery_item = nil
        tick.boss_recovery_retry_at = now + (cast.waiting and 1500 or 750)
        if cast.waiting then
            state.status = string.format("Boss recovery: Convalescence (ES %.0f%%)", tick.cond_ctx.es)
            return
        end
    end
    local resume = tick.boss_recovery_resume
    if resume then
        tick.boss_recovery_resume = nil
        -- The scripted boss state already resumes a partially consumed stack.
        -- For the ordinary Boss rotation resume the interrupted channel once,
        -- even though the original 20-stack entry rule is no longer true.
        if not boss_mode and target and target.id == resume.target_id then
            local stacks = known_buff_stacks(target.entity, "impaled_debuff")
            if stacks ~= nil and stacks > 0 then
                for _, item in ipairs(SK()) do
                    if item.uid == resume.uid and item.id == "blade_vortex" and item.enabled then
                        local inst = instance_for(item)
                        if inst then
                            tick.boss_sequence_item = item
                            local ok = safe(inst, "canUse", tw)
                            if ok then safe(inst, "use", tw, nil) end
                            tick.boss_sequence_item = nil
                            if cast.waiting then
                                state.status = "Resuming Blade Vortex after Convalescence"
                                return
                            end
                        end
                        break
                    end
                end
            end
        end
    end

    if sand and combat_key.on and not tw then
        if tick.sand_idle(sand,me,now) then return end
        if Bot.running and tick.sand_dash_ready() and not tick.sand_sustain_set(sand,now) then return end
    end
    if sand and combat_key.on and tw then
        reset_run()
        if not swap_pending() then tick.sand_tick(sand,me,tw,now) end
        return
    end
    if boss_mode then
        reset_run()
        impale_boss_tick(me, tw, target, eff)
        return
    end

    if combat_key.on and tw then
        if not early_shroud_checked and tick.shroud_priority(me,tw,now) then return end
        if not run.combo then try_start_combo(tw, target) end
        if run.combo and combo_tick(tw, busy) then return end
    end
    if travel_key.on and (not combat_key.on or not tw) then
        if do_travel(now) then return end
    end
    if combat_key.on and not sand then rotation_tick(tw) end
end

Bot.pilot.interrupt_channel = function(reason)
    local me=core.object_manager.get_local_player()
    if not me then return false end
    local _,action,busy=current_action(me)
    if not busy or not action_is(action,"cyclone","Cyclone") then return false end
    local now=core.get_update_time()
    Bot.hold_combat_until=math.max(Bot.hold_combat_until or 0,now+450)
    local key
    for _, slot in pairs(instances) do
        local inst=slot.inst
        if inst and inst.item.id=="cyclone" and inst.channel_started_at then
            if not key or inst.channel_started_at>key.at then key={id=inst.channel_key or inst.skillId,at=inst.channel_started_at,inst=inst} end
        end
    end
    if now-(tick.sand_interrupt_at or -math.huge)<150 then return true end
    tick.sand_interrupt_at=now
    local k=key and key.id or key_of("cyclone",1)
    if key then key.inst.channel_release_at=now; key.inst.channel_release_try=now end
    if k and k~=0 then
        pcall(core.combat.release_skill,k,{queued=true})
        pcall(core.combat.stop_action,{skill=k,queued=true})
    else pcall(core.combat.stop_action) end
    if cast.waiting and cast.waiting.id=="cyclone" then cast.waiting=nil end
    core.log("Co-Pilot: released Cyclone for "..tostring(reason or "dodge"))
    return true
end

Bot.pilot.casting = function()
    if state.area_block or Bot.phase ~= "map" or not combat_key.on then return false end
    if core.get_update_time() < math.max(tick.shroud_reserved_until or 0,tick.sand_swap_until or 0,tick.sand_scour_until or 0,tick.sand_cast_hold or 0) then return true end
    if cast.waiting and core.get_update_time() - (cast.waiting.at or 0) < (cast.waiting.sand_observation and 850 or 350) then return true end
    if readied:holding() then return true end
    local item, inst = channeling(active_items())
    if inst and (item.id=="cyclone" or safe(inst, "shouldPreventMovement", nil)) then return true end
    return false
end
-- Rending Dash is path mobility only; never a combat filler.
Bot.pilot.travel_dash = function(ctx,p)
    if not Bot.running or Bot.phase~="map" or not combat_key.on or state.area_block or cast.waiting
        or Bot.essence_focus or not tick.sand_dash_ready() or ctx.now<(tick.sand_dash_at or 0) then return false end
    if Bot.pilot.sand_defensive_ready and not Bot.pilot.sand_defensive_ready() then return false end
    if tick.target_row and (tick.target_row.boss or tick.target_row.rarity=="magic" or tick.target_row.rarity=="rare" or tick.target_row.rarity=="unique") then return false end
    if active_set()~=1 or Bot.pilot.casting() then return false end
    local r=find_rotation(config.mapbot_rotation)
    for _,item in ipairs(r and r.skills or {}) do
        if item.enabled and item.id=="rending_dash" then
            local h=instance_for(item)
            if h and runner.live_ready(h) then
                tick.sand_dash_at=ctx.now+700
                safe(h,"useAt",Poe.Loc(p.x,p.y))
                if cast.waiting then
                    core.log("Co-Pilot: Rending Dash (path mobility; extended Sandblast active)")
                    return true
                end
            end
        end
    end
    return false
end
Bot.pilot.target_id = function()
    local id = state.target_id
    if id and require("snapshot").attackable(core.object_manager.get_entity(id)) then
        local row = tick.target_row
        if row and row.id == id and row.boss == true and s.boss_ready:get() and not boss_ready(row) then return nil end
        return id
    end
    return nil
end
Bot.pilot.boss_contact = function(id) return tick.target_row and tick.target_row.id==id and state.zar_vali_contact(tick.target_row) end
Bot.pilot.strike = function(p)
    if cast.waiting or state.area_block then return false end
    if Bot.running and Bot.phase=="map" and (Bot.essence_focus or require("bot.crystals").position_blocked(p)) then return false end
    if tick.shroud_gate() then return false end
    local at = Poe.Loc(p.x, p.y)
    for _, inst in ipairs(basic_insts()) do
        safe(inst, "useAt", at)
        if cast.waiting then return true end
    end
    for _, item in ipairs(SK()) do
        local inst = item.enabled and item.id and not readied:holder_of(item) and instance_for(item)
        local types = inst and safe(inst, "getSkillObject") and safe(inst, "getSkillTypes")
        if type(types) == "table" and types.Attack and not types.Mark and not safe(inst, "missingCharge") then
            safe(inst, "useAt", at)
            if cast.waiting then return true end
        end
    end
    return false
end
Bot.pilot.sand_active = function()
    local rot=current_rotation or (Bot.running and find_rotation(config.mapbot_rotation))
    return rot and rot.sand_sequence==true
end
Bot.pilot.sand_marked = function(id)
    local setup=tick.sand_setup
    return setup.mark_confirmed and setup.mark_id==id and core.get_update_time()<(setup.mark_until or 0)
end
Bot.pilot.sand_unbuffed = function()
    if not Bot.pilot.sand_active() then return false end
    local me=core.object_manager.get_local_player()
    local left=me and tick.sand_buff(me)
    return left~=nil and left<5
end
Bot.pilot.sand_opening_target = function()
    if not Bot.pilot.sand_unbuffed() then return nil end
    local row=tick.target_row
    local id=row and row.id
    if not id or not row.entity or not require("snapshot").attackable_row(row) then return nil end
    local p=row.entity:get_position()
    if not p then return nil end
    local s=row.entity:get_object_size()
    local radius=type(s)=="table" and tonumber(s.footprint or s.size) or tonumber(s)
    return {id=id,x=p.x,y=p.y,near=math.max(6,math.min(24,(radius or 0)+7))}
end
Bot.pilot.sand_primed = function()
    if not Bot.pilot.sand_active() then return false end
    local me=core.object_manager.get_local_player()
    local left=me and tick.sand_buff(me)
    return tick.sand_setup.primed==true and left~=nil and left>=5
end
Bot.pilot.sand_low_shield = function(v)
    if not Bot.running or Bot.phase~="map" or not Bot.pilot.sand_active() then tick.sand_low_es=nil; return false end
    local me=core.object_manager.get_local_player()
    v=v or (me and require("bot.vitals").read(me))
    if not v or v.es_max<=0 then tick.sand_low_es=nil; return false end
    local fraction=v.es/v.es_max
    -- Hysteresis: don't oscillate between tanking and evading while ES recharges.
    tick.sand_low_es=fraction<(tick.sand_low_es and 0.50 or 0.25)
    return tick.sand_low_es
end
Bot.pilot.sand_defensive_ready = function()
    if not Bot.pilot.sand_active() then return false end
    local me=core.object_manager.get_local_player()
    local v=me and require("bot.vitals").read(me)
    return v~=nil and not Bot.pilot.sand_low_shield(v) and v.body>=0.65 and v.share>=0.38 and not me:has_buff("bleeding") and not me:has_buff("poison")
end
Bot.pilot.out_of_reach = function() return state.out_at ~= nil and core.get_update_time() - state.out_at < 300 end
Bot.pilot.reach = function()
    local r = state.reach or s.range:get()
    if Bot.running and Bot.pilot.sand_active() and not Bot.pilot.sand_primed() then r=math.min(r,55) end
    local okC, cfg = pcall(Bot.cfg)
    local fd = okC and type(cfg) == "table" and Bot.fight_distance() or 0
    if fd > 0 then r = math.min(r, fd / 0.8) end
    return r
end

local Profiles = require("profiles")
Profiles.attach({
    config = config, elements = s, migrate = Bot.migrate,
    changed = function()
        release_all_held()
        pcall(core.combat.stop_action)
        cast.waiting = nil
        instances, current_rotation, edit_rotation_uid = {}, nil, nil
        rotation.last, rotation.done, rotation.last_item, rotation.repeat_uid = 0, 0, nil, nil
        reset_run()
        for _, rot in ipairs(config.rotations) do
            rot.skills = rot.skills or {}
            for _, item in ipairs(rot.skills) do migrate(item) end
        end
        save()
        publish_values()
        Bot.configure_evade()
    end,
})

local Trace = require("bot.trace")

local bot_errors = {}
local function bot_call(name, fn, ...)
    if name ~= "render" and name ~= "page" then Trace.log("bot " .. name) end
    local ok, err = pcall(fn, ...)
    if not ok and bot_errors[name] ~= err then
        bot_errors[name] = err
        core.log_warning("Co-Pilot bot " .. name .. ": " .. tostring(err))
    end
end

function on_tick(stage)
    require("snapshot").begin()
    Trace.log("tick")
    local in_game = stage == core.stage.IN_GAME
    local input = core.input.get_state()
    local focused = in_game and input.game_focused
    local orb_vk=s.orb_key:get()
    update_hotkey(combat_key,focused,s.orb_link_combat:get() and orb_vk~=0 and orb_vk or nil)
    update_hotkey(travel_key,focused,s.orb_link_travel:get() and orb_vk~=0 and orb_vk or nil)
    local bot_fight=Bot.combat_wanted()
    combat_key.on=Bot.running and bot_fight or (not Bot.running and combat_key.user==true)
    travel_key.on=not Bot.running and travel_key.user==true
    flask_key.forced=bot_fight
    update_hotkey(flask_key, focused)
    if in_game then
        local me0 = core.object_manager.get_local_player()
        if me0 and me0:is_valid() then
            bot_call("character", Profiles.on_character, me0:get_name())
            local te = state.target_id and core.object_manager.get_entity(state.target_id)
            if not te then
                local okT, t = pcall(core.object_manager.get_target)
                te = okT and t or nil
            end
            Trace.log("buffbook")
            local okB, err = pcall(BuffBook.scan, me0, te, core.get_update_time())
            if not okB then state.buffbook_err = tostring(err) end
        end
    end
    local rk = s.rotation_key:get()
    local rdown = focused and rk ~= 0 and core.input.is_key_down(rk)
    if rdown and not state.rot_key_prev and #config.rotations > 1 then
        local choices={}
        local idx=1
        for _, r in ipairs(config.rotations) do
            if not r.mapbot_only and not r.travel_only then
                choices[#choices+1]=r
                if r.uid==config.active_rotation then idx=#choices end
            end
        end
        local nxt=choices[idx % math.max(1,#choices)+1] or manual_rotation()
        config.active_rotation = nxt.uid
        save()
        core.log("Co-Pilot: active rotation is now " .. tostring(nxt.name))
    end
    state.rot_key_prev = rdown
    local now = core.get_update_time()
    bot_call("hotkey", Bot.poll_hotkey, focused)
    bot_call("remote", Bot.poll_remote, core.get_update_time())
    -- A changed Mapbot state owns movement immediately, not on the next frame.
    if Bot.running and orb.held then pcall(orbwalk,now,false) end
    bot_call("tick", Bot.tick, now)
    bot_call("profiles", Profiles.tick, now)
    local wants=Bot.combat_wanted()
    combat_key.on=Bot.running and wants or (not Bot.running and combat_key.user==true)
    travel_key.on=not Bot.running and travel_key.user==true
    flask_key.forced=wants; flask_key.on=flask_key.user==true or wants
    local okO,errO=pcall(orbwalk,now,focused and not input.paused and not input.game_paused and not input.ui_open)
    if not okO then trace("orbwalker error: "..tostring(errO)) end
    if in_game and not Bot.running then bot_call("pickup", Picker.tick, now, focused) end
    Share.set("alive_at", now)
    Share.set("combat_on", combat_key.on)
    if Share.get("want_values") then
        Share.set("want_values", nil)
        publish_values()
    end
    if not in_game then
        reset_target()
        reset_run()
        state.status = "Not in game"
        return
    end
    Trace.log("combat")
    refresh_catalog(now, false)
    if Poe.rawWeaponSet() ~= bar.set then
        refresh_bar()
        trace("weapon set changed: " .. set_sources())
    elseif swap.from ~= nil then
        refresh_bar()
    end
    local why = blocked(input)
    if why then
        reset_target()
        reset_run()
        if cast.waiting then
            release_key(cast.waiting.key)
            cast.waiting = nil
        end
        state.status = why
        return
    end
    local me = core.object_manager.get_local_player()
    if not me or not me:is_valid() or not me:is_alive() then
        reset_target()
        reset_run()
        state.status = "No character"
        return
    end
    if s.debug_log:get() then
        local function names(e)
            local out = {}
            for _, b in ipairs((e and e:get_buffs()) or {}) do out[#out + 1] = tostring(b.name) end
            table.sort(out)
            return table.concat(out, ", ")
        end
        local mine = names(me)
        if mine ~= state.buff_log_me then
            state.buff_log_me = mine
            core.log("Co-Pilot: my buffs: " .. mine)
        end
        local te = state.target_id and core.object_manager.get_entity(state.target_id)
        local theirs = te and names(te) or ""
        if theirs ~= state.buff_log_target then
            state.buff_log_target = theirs
            if theirs ~= "" then core.log("Co-Pilot: target buffs: " .. theirs) end
        end
    end
    if flask_key.on then do_flasks(me, now) end
    if was.combat and not combat_key.on then
        if Bot.running then Bot.pilot.interrupt_channel("evasion") end
        if not Bot.running then tick.sand={} end
        Poe.begin_tick(me, now)
        release_all_held()
        stop_all("stopAttacking")
        cast.waiting = nil
        reset_run()
    end
    if was.travel and not travel_key.on then
        Poe.begin_tick(me, now)
        stop_all("stopTravel")
    end
    was.combat, was.travel = combat_key.on, travel_key.on
    if combat_key.on or travel_key.on then
        do_skills(me, now)
    else
        reset_target()
        state.status = "Combat off"
    end
end

function on_area_change(area)
    tick.sand={}; tick.sand_setup={}; tick.sand_needs_open=true; tick.sand_swap_until=nil; tick.sand_scour_until=nil
    boss_room_cache = { at = -math.huge, rooms = {}, completed = {} }
    boss_seq = nil
    tick.busy, tick.action_name = nil, nil
    tick.context_at, tick.shroud_reserved_until, tick.shroud_retry = nil, nil, nil
    tick.shroud_window_at,tick.shroud_defer_until=nil,nil
    bot_call("area", Bot.area_change, area)
    bot_call("pickup area", Picker.on_area)
    check_area(area)
    reset_target()
    reset_run()
    cast.waiting = nil
    cds.now = {}
    last_used = {}
    aims = {}
    key_only = {}
    swap_failed = {}
    swap_unused = {}
    bad_key = {}
    instances = {}
    info_cache = {}
    path.locs = nil
    state.last_flask_use = {}
end

function on_death()
    bot_call("death", Bot.on_death)
end

function on_entity_died(e, killer)
    if e and boss_room_cache.last_id and e:get_id() == boss_room_cache.last_id then
        if boss_room_cache.last_room then boss_room_cache.completed[boss_room_cache.last_room] = true end
        boss_room_cache.last_id, boss_room_cache.last_room = nil, nil
        boss_seq = nil
    end
    bot_call("died", Bot.on_entity_died, e)
end

function on_teleport(at)
    bot_call("teleport", Bot.on_teleport, at)
end

function on_entity_added(e)
    bot_call("added", Bot.on_entity_added, e)
end

local panel = core.hud.panel{ id = "copilot", title = "Co-Pilot", x = 24, y = 220, width = 260 }

local RARITY_COLORS = {
    normal = { 210, 210, 210, 255 },
    magic = { 120, 150, 255, 255 },
    rare = { 255, 222, 90, 255 },
    unique = { 225, 145, 60, 255 },
}

local function tint(c, a)
    return { c[1] or c.r or 255, c[2] or c.g or 255, c[3] or c.b or 255, a }
end

local function clip(text, n)
    if #text > n then return text:sub(1, n - 1) .. ".." end
    return text
end

local function short_reason(reason)
    if reason == nil then return "-" end
    if reason == "ready" then return "Ready" end
    if reason == "on cooldown" then return "Cooldown" end
    if reason == "no target" then return "No target" end
    if reason == "queued" then return "Queued" end
    if reason:find("out of range", 1, true) then return "Out of range" end
    local cond = reason:match("^condition failed %((.*)%)$")
    if cond then return clip(cond, 22) end
    return clip(reason:sub(1, 1):upper() .. reason:sub(2), 22)
end

local function row_state(item, now)
    local w = cast.waiting
    if w and w.item == item then return "casting" end
    if state.last_uid == item.uid and tick.busy ~= false and action_is(tick.action_name, item.id, item.name) then return "running" end
    if state.last_uid == item.uid and now - (state.last_at or -math.huge) < 350 then return "running" end
    return nil
end

local function draw_overlay(theme)
    if not s.overlay:get() then return end
    if s.overlay_combat:get() and not combat_key.on then return end
    local p = core.render.painter()
    local now = core.get_update_time()
    local pulse = 0.5 + 0.5 * math.sin(p:time() * 6)
    local items = SK()
    local combo = run.combo and find_combo(run.combo)
    local W = s.overlay_width:get()
    local ROW = 32
    local HEAD = 54
    local x, y = s.overlay_x:get(), s.overlay_y:get()
    local h = HEAD + math.max(#items, 1) * ROW + 10
    if combo then h = h + 34 + #(combo.steps or {}) * 22 end
    local accent, accent2 = theme.accent, theme.accent2 or theme.accent
    local text, muted = theme.text, theme.muted

    p:glow(x, y, W, h, { color = tint(accent, 70), size = 18, rounding = 14 })
    p:glass(x, y, W, h, { rounding = 14, ink = 0.62 })
    p:rect(x, y, W, h, { color = { 0, 0, 0, 0 }, rounding = 14, border = tint(accent, 80), border_width = 1 })
    p:rect(x + 14, y + 1, W - 28, 2, { gradient = { tint(accent, 220), tint(accent2, 60) }, rounding = 1 })

    p:icon(x + 16, y + 12, "crosshair", { size = 16, color = accent })
    p:text(x + 38, y + 11, "CO-PILOT", { size = 14, font = "bold", color = text, shadow = true })
    local rot = current_rotation or manual_rotation()
    if #config.rotations > 1 and rot then
        p:text(x + 46 + p:measure("CO-PILOT", { size = 14, font = "bold" }), y + 13, clip(rot.name or "", 14), { size = 11, font = "semibold", color = accent, shadow = true })
    end
    local on = combat_key.on
    local pill = on and "COMBAT ON" or "COMBAT OFF"
    local pw = p:measure(pill, { size = 10, font = "bold" }) + 16
    local pc = on and theme.success or muted
    p:rect(x + W - pw - 12, y + 11, pw, 18, { color = tint(pc, on and 60 or 35), rounding = 9, border = tint(pc, 160), border_width = 1 })
    p:text(x + W - 12 - pw / 2, y + 14, pill, { size = 10, font = "bold", color = tint(pc, 255), align = "center" })
    if state.target_name then
        local rc = RARITY_COLORS[state.target_rarity or "normal"] or text
        p:icon(x + 16, y + 34, "target", { size = 12, color = rc })
        p:text(x + 34, y + 32, clip(state.target_name, 26), { size = 12, font = "semibold", color = rc, shadow = true })
        if state.target_hp then
            local bw = 70
            p:bar(x + W - bw - 14, y + 37, bw, 5, math.max(0, math.min(1, state.target_hp / 100)), { gradient = { theme.error, tint(theme.error, 160) }, track = { 255, 255, 255, 25 }, rounding = 3 })
        end
    else
        p:text(x + 16, y + 32, clip(state.status or "", 40), { size = 11, color = muted, shadow = true })
    end

    if #items == 0 then
        p:text(x + W / 2, y + HEAD + 8, "No skills in the rotation", { size = 12, color = muted, align = "center" })
    end
    for i, item in ipairs(items) do
        local ry = y + HEAD + (i - 1) * ROW
        local st = row_state(item, now)
        local slot = instances[item.uid]
        local reason = slot and slot.inst.lastReason or nil
        local enabled = item.enabled ~= false
        local e = cd_entry(item.id, key_of(item.id, item.set))
        local cooling = e ~= nil and not cd_ready(e)
        if st then
            p:glow(x + 8, ry + 2, W - 16, ROW - 4, { color = tint(accent, math.floor(60 + 60 * pulse)), size = 10, rounding = 9 })
            p:rect(x + 8, ry + 2, W - 16, ROW - 4, { gradient = { tint(accent, 120), tint(accent2, 40) }, rounding = 9 })
        elseif i % 2 == 0 then
            p:rect(x + 8, ry + 2, W - 16, ROW - 4, { color = { 255, 255, 255, 8 }, rounding = 9 })
        end
        local dot
        if not enabled then
            dot = tint(muted, 120)
        elseif st then
            dot = text
        elseif reason == "ready" then
            dot = theme.success
        elseif cooling or reason == "on cooldown" then
            dot = theme.warning
        else
            dot = tint(muted, 200)
        end
        p:circle(x + 24, ry + ROW / 2, 10, { color = st and tint(text, 40) or { 255, 255, 255, 14 }, border = dot, border_width = 1.5 })
        p:text(x + 24, ry + ROW / 2 - 7, tostring(i), { size = 11, font = "bold", color = dot, align = "center" })
        if item.set then
            local tag = set_name(item.set)
            local tw2 = p:measure(tag, { size = 9, font = "bold" }) + 8
            local nx = x + 42 + p:measure(clip((item.name or item.id or "?") .. (((item.count or 1) > 1) and (" x" .. item.count) or ""), 22), { size = 13, font = st and "bold" or "semibold" }) + 6
            local on_set = active_set() == item.set
            p:rect(nx, ry + 8, tw2, 14, { color = tint(on_set and accent or muted, 45), rounding = 4, border = tint(on_set and accent or muted, 150), border_width = 1 })
            p:text(nx + tw2 / 2, ry + 9, tag, { size = 9, font = "bold", color = on_set and text or muted, align = "center" })
        end
        p:text(x + 42, ry + 6, clip((item.name or item.id or "?") .. (((item.count or 1) > 1) and (" x" .. item.count) or ""), 22), { size = 13, font = st and "bold" or "semibold", color = enabled and text or tint(muted, 140), shadow = true })
        local right
        local rcol = muted
        if not enabled then
            right = "Off"
        elseif st == "casting" then
            right, rcol = "Casting", text
        elseif st == "running" then
            right, rcol = "Active", text
        elseif cooling then
            right, rcol = string.format("%.1fs", (e.remaining_ms or 0) / 1000), theme.warning
        else
            right = short_reason(reason)
            if reason == "ready" then rcol = theme.success end
        end
        if st then
            p:icon(x + W - 18, ry + 8, st == "casting" and "hourglass" or "zap", { size = 14, color = text, align = "right" })
            p:text(x + W - 38, ry + 9, right, { size = 11, font = "semibold", color = rcol, align = "right", shadow = true })
        else
            p:text(x + W - 16, ry + 9, right, { size = 11, color = rcol, align = "right", shadow = true })
        end
        if cooling and e.total_ms and e.total_ms > 0 then
            local frac = 1 - math.max(0, math.min(1, (e.remaining_ms or 0) / e.total_ms))
            p:bar(x + 42, ry + ROW - 8, W - 62, 3, frac, { gradient = { tint(theme.warning, 200), tint(theme.warning, 90) }, track = { 255, 255, 255, 18 }, rounding = 2 })
        end
    end

    if combo then
        local cy = y + HEAD + math.max(#items, 1) * ROW + 6
        p:line(x + 14, cy, x + W - 14, cy, { thickness = 1, color = tint(accent, 60) })
        p:icon(x + 16, cy + 9, "list", { size = 13, color = accent })
        p:text(x + 36, cy + 8, (combo.name or "Combo") .. "  " .. run.step .. "/" .. #(combo.steps or {}), { size = 12, font = "bold", color = text, shadow = true })
        for j, step in ipairs(combo.steps or {}) do
            local sy = cy + 30 + (j - 1) * 22
            local done, current = j < run.step, j == run.step
            local col = done and theme.success or (current and accent or tint(muted, 180))
            p:icon(x + 24, sy, done and "check" or (current and "chevron-right" or "minus"), { size = 13, color = col, align = "center" })
            local nm = step.name or step.id or "?"
            if (step.count or 1) > 1 then nm = nm .. "  x" .. step.count end
            p:text(x + 38, sy - 1, nm, { size = 12, font = current and "bold" or "regular", color = current and text or col, shadow = true })
        end
    end
end

function state.hide_automation_ui(input, running, phase, background)
    return not running or phase == "break" or input.paused == true
        or input.game_paused == true or (input.game_focused == false and not background)
end

local function draw_pinguu_overlay()
    if core.get_stage() ~= core.stage.IN_GAME then return end
    local theme = core.ui.theme()
    aim.screen = nil
    if state.target_id then
        local e = core.object_manager.get_entity(state.target_id)
        local p = e and e:get_world_position()
        if p then
            local sx, sy, on_screen = core.render.world_to_screen(p.x, p.y, p.z)
            aim.screen = { id = state.target_id, x = sx, y = sy, on = on_screen }
        end
    end
    -- Keep the aim projection above this guard: fallback casting depends on it,
    -- and hiding a HUD must never alter how combat or navigation works.
    if s.hide_paused_ui:get() then
        local input = core.input.get_state()
        local cfg = require("bot.store").cfg()
        if state.hide_automation_ui(input, Bot.running, Bot.phase, cfg.movement.background) then
            bot_call("render", BotUI.render, theme, true)
            return
        end
    end
    local rings = s.range_circle:get() and combat_key.on or s.target_circle:get() and state.target_id
    local world = rings and core.render.world()
    if world then
        if s.range_circle:get() and combat_key.on then
            local me = core.object_manager.get_local_player()
            local p = me and me:get_world_position()
            if p then world:ring(p.x, p.y, s.range:get() * GRID_TO_WORLD, { width = 3, color = { 255, 220, 0, 140 } }) end
        end
        if s.target_circle:get() and state.target_id then
            local e = core.object_manager.get_entity(state.target_id)
            local p = Bot.pilot.target_id() == state.target_id and e and e:get_world_position()
            if p then world:ring(p.x, p.y, 60, { width = 6, glow = 10, gradient = { theme.accent, theme.accent2 } }) end
        end
    end
    draw_overlay(theme)
    bot_call("render", BotUI.render, theme)
    if not s.hud:get() then return end
    panel:value("Combat", combat_key.on and "ON" or "OFF", { color = combat_key.on and theme.success or theme.error })
    if s.travel_key:get() ~= 0 or s.travel_mode:get() == 2 then
        panel:value("Travel", travel_key.on and "ON" or "OFF", { color = travel_key.on and theme.success or theme.muted })
    end
    panel:value("Flasks", flask_key.on and "ON" or "OFF", { color = flask_key.on and theme.success or theme.error })
    if not Bot.running and Picker.status ~= "off" then
        panel:value("Auto pickup", Picker.status == "on" and (Picker.count > 0 and Picker.count .. " picked up" or "ON") or Picker.status, { color = Picker.status == "inventory full" and theme.warning or theme.success })
    end
    panel:text(state.status)
    if state.target_name then
        panel:value("Target", state.target_name)
        if tick.cond_ctx and tick.cond_ctx.target and tick.cond_ctx.target.id == state.target_id
            and tick.cond_ctx.decay ~= nil then
            panel:value("Target Decay", tostring(math.floor(tick.cond_ctx.decay)))
        end
        if state.target_hp then
            panel:meter("Life", state.target_hp / 100, { text = string.format("%d%%", math.floor(state.target_hp)) })
        end
    end
    if state.last_skill then panel:value("Last skill", state.last_skill) end
    if state.last_flask then panel:value("Last flask", state.last_flask) end
    panel:text("Cast: " .. state.cast_note, { color = cast.blocked and theme.warning or theme.muted })
end

local function draw_conditions(prefix, list)
    for i, cond in ipairs(list) do
        local def = CONDITION_BY_LABEL[cond.label] or CONDITIONS[1]
        local removed = false
        kit.field("If", function()
            local changed, index = kit.dropdown(prefix .. "l" .. i, CONDITION_LABELS, CONDITION_INDEX[def.label] or 1, { width = 210 })
            if changed then
                cond.label = CONDITION_LABELS[index]
                cond.value = CONDITION_BY_LABEL[cond.label].default
                dirty = true
                def = CONDITION_BY_LABEL[cond.label]
            end
            kit.same_line()
            if def.kind == "flag" then
                kit.text("Required", { muted = true })
            elseif def.kind == "num" then
                local c2, v = kit.number(prefix .. "v" .. i, tonumber(cond.value) or def.default, { min = 0, max = def.max or 500, width = 120 })
                if c2 then
                    cond.value = v
                    dirty = true
                end
            elseif def.kind == "decay_burst" then
                local c2, v = kit.number(prefix .. "v" .. i, tonumber(cond.value) or def.default, { min = 1, max = 200, unit = "%", width = 100 })
                if c2 then cond.value = v; dirty = true end
                kit.same_line()
                local c3, factor = kit.number(prefix .. "factor" .. i, tonumber(cond.multiplier) or 12, { min = 0.1, max = 1000, step = 0.1, decimals = 1, width = 100 })
                if c3 then cond.multiplier = factor; dirty = true end
                kit.tooltip("Estimated percent of remaining life + ES; second number is pre-resistance damage per Decay. Tune after testing.")
            elseif def.kind == "sec" then
                local c2, v = kit.number(prefix .. "v" .. i, tonumber(cond.value) or def.default, { min = 0, max = 600, step = 0.1, decimals = 1, unit = "s", width = 120 })
                if c2 then
                    cond.value = v
                    dirty = true
                end
            elseif def.kind == "stacks" then
                local c2, v = BuffBook.picker(kit, prefix .. "v" .. i, def.enemy and "enemy" or "me", cond.value, 190)
                if c2 then
                    cond.value = v
                    dirty = true
                end
                kit.same_line()
                local c3, n = kit.number(prefix .. "n" .. i, tonumber(cond.count) or 1, { min = 0, max = 100, width = 100 })
                if c3 then
                    cond.count = n
                    dirty = true
                end
            elseif def.kind == "rarity" then
                local c2, v = kit.dropdown(prefix .. "v" .. i, RARITY_NAMES, tonumber(cond.value) or 1, { width = 120 })
                if c2 then
                    cond.value = v
                    dirty = true
                end
            else
                local c2, v = BuffBook.picker(kit, prefix .. "v" .. i, def.enemy and "enemy" or "me", cond.value, 260)
                if c2 then
                    cond.value = v
                    dirty = true
                end
            end
            kit.same_line()
            if kit.button("", { kind = "ghost", icon = "x" }) then removed = true end
        end, { wide = true })
        if removed then
            table.remove(list, i)
            dirty = true
            return
        end
    end
    if kit.button("Add condition", { kind = "ghost", icon = "plus" }) then
        list[#list + 1] = { label = "I have buff", value = "" }
        dirty = true
    end
end

local function humanize(key)
    local text = key:gsub("(%l)(%u)", "%1 %2"):gsub("_", " ")
    return text:sub(1, 1):upper() .. text:sub(2)
end

local function setting_order(a, b)
    if a == "range" then return b ~= "range" end
    if b == "range" then return false end
    return a < b
end

local function draw_settings(prefix, inst)
    local cls = getmetatable(inst)
    local defaults = (cls and cls.settings) or {}
    local options = (cls and cls.settingOptions) or {}
    local labels = (cls and cls.settingLabels) or {}
    local keys = {}
    for k, v in pairs(defaults) do
        if type(v) ~= "table" then keys[#keys + 1] = k end
    end
    table.sort(keys, setting_order)
    for _, k in ipairs(keys) do
        local d = defaults[k]
        local v = inst.settings[k]
        local id = prefix .. "set_" .. k
        kit.field(labels[k] or humanize(k), function()
            if type(d) == "boolean" then
                local c, nv = kit.switch(id, v == true)
                if c then
                    inst.settings[k] = nv
                    dirty = true
                end
            elseif type(d) == "number" and k:find("Rarity") then
                local c, idx = kit.dropdown(id, Poe.RarityNames, math.floor(tonumber(v) or 0) + 1)
                if c then
                    inst.settings[k] = idx - 1
                    dirty = true
                end
            elseif type(d) == "number" then
                local frac = math.floor(d) ~= d
                local c, nv = kit.number(id, tonumber(v) or d, { step = frac and 0.05 or 1, decimals = frac and 2 or 0 })
                if c then
                    inst.settings[k] = nv
                    dirty = true
                end
            elseif options[k] then
                local list = options[k]
                local cur = 1
                for i, o in ipairs(list) do
                    if o == v then cur = i end
                end
                local c, idx = kit.dropdown(id, list, cur)
                if c then
                    inst.settings[k] = list[idx]
                    dirty = true
                end
            else
                local c, nv = kit.input(id, tostring(v or ""))
                if c then
                    inst.settings[k] = nv
                    dirty = true
                end
            end
        end)
    end
end

local function handler_labels(item)
    local def = Registry.ByName(default_handler(item.id))
    local labels = { "Auto (" .. tostring(def and def.shortName or "Offensive") .. ")" }
    for i, l in ipairs(Registry.Labels) do labels[i + 1] = l end
    return labels
end

local function draw_handler(prefix, item)
    local index = 1
    if item.handlerName then index = (Registry.IndexOf(item.handlerName) or 0) + 1 end
    kit.field("Handler", function()
        local changed, picked = kit.dropdown(prefix .. "h", handler_labels(item), index, { search = true })
        if changed then
            item.handlerName = picked > 1 and Registry.NameOf(Registry.List[picked - 1]) or nil
            item.settings = {}
            instances[item.uid] = nil
            dirty = true
        end
    end, { detail = "Auto picks the handler made for this skill" })
    local inst = instance_for(item)
    if not inst then
        kit.callout("error", "The handler could not be created, see the log.")
        return
    end
    if inst.description and inst.description ~= "" then kit.text(inst.description, { muted = true }) end
    draw_settings(prefix, inst)
    kit.text("State: " .. tostring(inst.lastReason or "not checked yet"), { muted = true, mono = true })
    if inst.debugText then
        local ok, text = pcall(inst.debugText, inst)
        if ok and text then kit.text(text, { muted = true, mono = true }) end
    end
end

local function draw_cast_options(prefix, item, in_rotation)
    kit.field("Cast on", function()
        local changed, index = kit.dropdown(prefix .. "tg", TARGET_OPTIONS, item.target or 1)
        if changed then
            item.target = index
            dirty = true
        end
        kit.tooltip("Handler decides: enemy, position or self, whatever fits the skill\nIn front: just in front of you, towards the target\nAway: " .. AWAY_DISTANCE .. " cells away from the target\nMy cursor: the ground under your mouse")
    end)
    kit.field(in_rotation and "Casts in a row" or "Times", function()
        local changed, v = kit.number(prefix .. "cnt", item.count or 1, { min = 1, max = 10 })
        if changed then
            item.count = v
            dirty = true
        end
        kit.tooltip(in_rotation and "Then the rotation moves on" or "How often the game must start it before the next step")
    end)
    kit.field("Weapon set", function()
        local changed, index = kit.segmented(prefix .. "ws", { "Any", "I", "II" }, (item.set or 0) + 1)
        if changed then
            item.set = index > 1 and (index - 1) or nil
            dirty = true
        end
    end)
    kit.field("Backup key", function()
        local changed, index = kit.dropdown(prefix .. "key", KEY_OPTIONS, item.key or 1)
        if changed then
            item.key = index
            dirty = true
        end
        kit.tooltip("Only pressed while direct casting is blocked")
    end)
    kit.text(cd_text(item.id, item.set), { muted = true })
end

local function draw_hold_option(prefix, item)
    local ids, labels, index = { false }, { "Any time" }, 1
    for _, other in ipairs(edited_rotation().skills) do
        if other.uid ~= item.uid and other.during ~= item.uid then
            ids[#ids + 1], labels[#labels + 1] = other.uid, "While holding " .. (other.name or other.id or "?")
            if other.uid == item.during then index = #ids end
        end
    end
    kit.field("Use it", function()
        local changed, picked = kit.dropdown(prefix .. "during", labels, index)
        if changed then
            item.during = ids[picked] or nil
            dirty = true
        end
        kit.tooltip("Holds the other skill until you are in Ready or Blood Stance, then uses this one from the stance")
    end, { detail = "For sword skills that are stronger from a stance" })
end

local function draw_item_options(prefix, item, in_rotation)
    item.conditions = item.conditions or {}
    draw_conditions(prefix .. "c", item.conditions)
    local inst = instance_for(item)
    if item.channel_stop or (inst and safe(inst, "isChannelingSkill")) then
        local rule = item.channel_stop or { enabled = false, buff = "", count = 0, max_seconds = 0 }
        kit.field("Release channel automatically", function()
            local changed, v = kit.switch(prefix .. "channel_stop", rule.enabled == true)
            if changed then rule.enabled = v; item.channel_stop = rule; dirty = true end
        end, { detail = "Releases the channel before the next rotation skill" })
        if rule.enabled then
            kit.field("Release when enemy buff", function()
                local changed, v = BuffBook.picker(kit, prefix .. "channel_buff", "enemy", rule.buff or "", 190)
                if changed then rule.buff = v; dirty = true end
            end)
            kit.field("Buff stacks at most", function()
                local changed, v = kit.number(prefix .. "channel_count", tonumber(rule.count) or 0, { min = 0, max = 100 })
                if changed then rule.count = v; dirty = true end
            end)
            kit.field("Maximum channel time (s)", function()
                local changed, v = kit.number(prefix .. "channel_max", tonumber(rule.max_seconds) or 0, { min = 0, max = 120, step = 0.5, decimals = 1 })
                if changed then rule.max_seconds = v; dirty = true end
            end, { detail = "0 = no time limit" })
        end
    end
    kit.separator()
    kit.grid(2, function(i)
        if i == 1 then
            draw_cast_options(prefix, item, in_rotation)
            if in_rotation then draw_hold_option(prefix, item) end
        else
            draw_handler(prefix, item)
        end
    end, { min = 320 })
end

local open_combo, open_step = nil, nil

local function handler_badge(item)
    local slot = instances[item.uid]
    local name = slot and slot.inst.shortName
    if not name then
        local cls = Registry.ByName(handler_name(item))
        name = cls and cls.shortName
    end
    return name
end

local page_ctx = {
    config = config,
    catalog = catalog,
    keys = {},
    edited = edited_rotation,
    select = function(uid) edit_rotation_uid = uid end,
    touch = function() dirty = true end,
    detect = function() refresh_catalog(core.get_update_time(), true) end,
    options = function(prefix, item) draw_item_options(prefix, item, true) end,
    reason = function(item)
        local slot = instances[item.uid]
        return slot and slot.inst.lastReason
    end,
    add_rotation = function()
        local r = { uid = new_uid(), name = "Rotation " .. (#config.rotations + 1), skills = {}, auto = 0 }
        config.rotations[#config.rotations + 1] = r
        edit_rotation_uid = r.uid
        dirty = true
    end,
    remove_rotation = function(cur)
        for _, it in ipairs(cur.skills) do instances[it.uid] = nil end
        table.remove(config.rotations, table.find(config.rotations, cur))
        if config.active_rotation == cur.uid then config.active_rotation = config.rotations[1].uid end
        if current_rotation == cur then current_rotation = nil end
        edit_rotation_uid = nil
        dirty = true
    end,
    add_skill = function(cur, choice)
        local item = { uid = new_uid(), id = choice.id, name = choice.name, set = choice.set, enabled = true, target = 1, key = 1, conditions = {} }
        cur.skills[#cur.skills + 1] = item
        dirty = true
        return item
    end,
    forget = function(item) instances[item.uid] = nil end,
}

local function draw_steps(combo)
    combo.steps = combo.steps or {}
    local rows = {}
    for j, step in ipairs(combo.steps) do
        local n = #(step.conditions or {})
        rows[#rows + 1] = { key = tostring(step.uid), title = (step.name or step.id or "?") .. (((step.count or 1) > 1) and ("  x" .. step.count) or ""),
            detail = tostring(handler_badge(step)) .. (n > 0 and ("  -  waits for " .. n .. " condition(s)") or ""), number = j, switch = false }
    end
    if #rows > 0 then
        local ev = kit.sortable("steps" .. combo.uid, rows, { open = open_step, removable = true, body = function(j)
            draw_item_options("st" .. combo.steps[j].uid, combo.steps[j])
        end })
        if ev then
            if ev.kind == "move" then
                local st = table.remove(combo.steps, ev.from)
                table.insert(combo.steps, ev.to, st)
            elseif ev.kind == "open" then
                open_step = (open_step ~= ev.key) and ev.key or nil
            elseif ev.kind == "remove" then
                local st = table.remove(combo.steps, ev.index)
                if st then instances[st.uid] = nil end
            end
            dirty = true
        end
    end
    local choice = require("combatpage").picker("combo" .. combo.uid, "Add step", combo.name or "Combo", catalog, combo.steps, page_ctx.detect)
    if choice then
        combo.steps[#combo.steps + 1] = { uid = new_uid(), id = choice.id, name = choice.name, set = choice.set, count = 1, target = 1, key = 1, conditions = {} }
        dirty = true
    end
end

local function draw_combos()
    if kit.button("New combo", { kind = "primary", icon = "plus" }) then
        local combo = { uid = new_uid(), name = "Combo " .. (#config.combos + 1), enabled = true, steps = {} }
        config.combos[#config.combos + 1] = combo
        open_combo = tostring(combo.uid)
        dirty = true
    end
    if #config.combos == 0 then
        kit.empty("list", "No combos yet", "A combo casts its steps strictly in order. Each step uses its handler and waits for its conditions, e.g. 'I have buff: stealth'")
        return
    end
    local rows = {}
    for _, combo in ipairs(config.combos) do
        local first = combo.steps and combo.steps[1]
        rows[#rows + 1] = { key = tostring(combo.uid), title = combo.name or "Combo",
            detail = #(combo.steps or {}) .. " steps" .. (first and (", starts with " .. (first.name or first.id)) or ""),
            enabled = combo.enabled, status = (run.combo == combo.uid) and { 90, 220, 130, 255 } or nil }
    end
    local ev = kit.sortable("combos", rows, { open = open_combo, toggle = true, removable = true, body = function(i)
        local combo = config.combos[i]
        kit.field("Name", function()
            local changed, v = kit.input("cname" .. combo.uid, combo.name or "")
            if changed then
                combo.name = v
                dirty = true
            end
        end)
        draw_steps(combo)
    end })
    if ev then
        if ev.kind == "move" then
            local it = table.remove(config.combos, ev.from)
            table.insert(config.combos, ev.to, it)
        elseif ev.kind == "toggle" then
            config.combos[ev.index].enabled = ev.value
        elseif ev.kind == "open" then
            open_combo = (open_combo ~= ev.key) and ev.key or nil
            open_step = nil
        elseif ev.kind == "remove" then
            table.remove(config.combos, ev.index)
        end
        dirty = true
    end
end

local tab = "Rotation"
local page = 1
local settings_hidden = false

local function hide_standard_settings()
    if settings_hidden then return end
    settings_hidden = true
    for _, el in pairs(s) do el:set_visible(false) end
end

function on_workspace()
    if Bot.ui_page then page = 2 end
    local pch, pi = kit.segmented("copilot_page", { "Combat", "Map Bot", "Profile: " .. Profiles.current() }, page)
    if pch then page = pi end
    kit.space(6)
    hide_standard_settings()
    if page == 2 then
        bot_call("page", BotUI.workspace)
        return
    end
    if page == 3 then
        bot_call("page", require("profilespage").draw)
        return
    end
    local CombatPage = require("combatpage")
    page_ctx.keys[1] = { name = "Combat", on = combat_key.on }
    page_ctx.keys[2] = { name = "Travel", on = travel_key.on }
    page_ctx.keys[3] = { name = "Flasks", on = flask_key.on }
    page_ctx.status = tostring(state.status)
    CombatPage.header(page_ctx)
    if cast.blocked then
        kit.callout("warning", "Direct casting is refused right now: " .. tostring(cast.blocked) .. ". Skills and steps with a fallback key are pressed instead.", { title = "Direct casting blocked" })
    end
    local tabs = { "Rotation", "Flasks", "Orbwalker", "Settings" }
    if s.use_combos:get() then table.insert(tabs, 2, "Combos") end
    local _, t = kit.tabs("tabs", tabs, table.find(tabs, tab) or 1)
    tab = tabs[t]
    if tab == "Flasks" then
        require("flaskpage").draw(s)
        if dirty then save() end
        return
    end
    if tab == "Orbwalker" then
        require("orbpage").draw(s, orb.held, combat_key.on)
        if dirty then save() end
        return
    end
    if tab == "Settings" then
        require("settingspage").draw(s,config,function() dirty=true end)
        if dirty then save() end
        return
    end
    if tab == "Rotation" then
        if #Registry.Errors > 0 then
            kit.callout("error", table.concat(Registry.Errors, "\n"), { title = "Skill handlers that failed to load" })
        end
        page_ctx.combat_on = combat_key.on
        page_ctx.running = current_rotation or manual_rotation()
        page_ctx.order = s.rotation_mode:get() == 0 and "Goes through the list from top to bottom, then starts over. Drag to reorder."
            or "The highest ready skill is always cast first. Drag to reorder."
        CombatPage.rotation(page_ctx)
    else
        kit.card("Combos: checked before the rotation, steps run strictly in order", draw_combos)
    end
    if dirty then save() end
end

function on_unload(reason)
    pcall(BuffBook.flush)
    pcall(Profiles.flush)
    pcall(require("bot.store").flush)
    pcall(OrbMove.sprint_stop, "unloaded")
    if reason == "reload" then
        pcall(core.storage.set, "hotkey_resume", { at = os.time(), combat = combat_key.user == true, travel = travel_key.user == true, flask = flask_key.user == true })
    end
    if reason == "reload" and Bot.running then
        if Bot.by_id.clear then pcall(Bot.by_id.clear.save_explored) end
        pcall(core.storage.set, "bot_resume", { at = os.time(), stop_after = Bot.stop_after_map == true })
    end
end

-- SDK 36: use the foreground layer for this plugin only. Restore the default
-- even if drawing returns early or raises an error, so other plugins are unaffected.
function on_render()
    local set_depth = core.render.set_depth
    if type(set_depth) ~= "function" then
        draw_pinguu_overlay()
        return
    end
    set_depth("top")
    local ok, err = pcall(draw_pinguu_overlay)
    set_depth()
    if not ok then error(err, 0) end
end
