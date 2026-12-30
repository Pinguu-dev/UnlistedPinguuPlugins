local Move = require("bot.move")

local Act = {}

local INTERACT_RANGE = 8
local RETRY_MS = 700
local ENTITY_SHIFT = 3
local DIRECT_RANGE = 25
local NO_PROGRESS_MS = 5000
local SETTLE_MS = 1000
local CLOSE_AFTER_SENDS = 2

local last = {}
local pace_offset = {}
local approach = {}
local containers = {}
local zone_wait = {}
local essence_aim = {}
function Act.reset_essence_aim(id)
    essence_aim[id]=nil
end
local LOOT_WAIT_MS = 1800 -- empty/unreadable chest fallback, not a mandatory delay
local LOOT_RADIUS = 28
local LOOT_SCAN_MS = 100
local OPEN_CONFIRM_MS = 2500
local CHEST_CONFIRM_MS = 1100

function Act.every(key, ms, now)
    local t = last[key]
    -- Vary only ordinary interaction pacing. No waits on defensive actions,
    -- key-up, loot detection, cooldown reads or safety checks.
    local prefix=tostring(key)
    local varied=prefix:find("^interact:") or prefix:find("^essence%-aim:")
        or prefix:find("^pickup:") or prefix:find("^craft:") or prefix:find("^vaal:")
        or prefix:find("^device_apply") or prefix:find("^device_withdraw")
        or prefix:find("^service:") or prefix:find("^service_pick:")
    local offset=varied and (pace_offset[key] or 0) or 0
    if t and now - t < ms+offset then return false end
    last[key] = now
    pace_offset[key]=varied and math.random(0,math.min(35,math.floor(ms*0.12))) or nil
    return true
end

function Act.reset()
    last = {}
    pace_offset = {}
    approach = {}
    Act.reset_loot()
end

function Act.reset_loot()
    containers = {}
    zone_wait = {}
    essence_aim = {}
end

local function container_state(e)
    local okK, kind = pcall(function() return e:get_kind() end)
    local okC, chest = pcall(function() return e:get_chest() end)
    local okP, path = pcall(function() return e:get_path() end)
    local c = okC and type(chest) == "table" and chest or nil
    if not ((okK and kind == "chest") or c or (okP and type(path) == "string" and path:find("/Chests/", 1, true))) then return nil end
    if c and c.open_on_damage then return nil end
    local okO, opened = pcall(function() return e:is_opened() end)
    if (okO and opened == true) or (c and c.opened == true) then return "opened" end
    if (okO and opened == false) or (c and c.opened == false) then return "closed" end
    return nil
end

function Act.needs_zone(e, essence)
    return essence == true or container_state(e) == "closed"
end

-- Rush ordinary map interactions without requiring a monster-free area.
function Act.rush_interactions(ctx)
    return ctx.bot and ctx.bot.phase=="map" and not ctx.bot.story_on()
        and ctx.cfg and ctx.cfg.evade and ctx.cfg.evade.rush_interactions ~= false
end

local rush_keys = { essence=true, ritual=true, chests=true, strongbox=true, shrines=true,
    monoliths=true, vaal_chest=true, vaal_beacon=true, abyss_chest=true, delirium_mirror=true, delirium_spawner=true, delirium_giga=true, ritual_rewards=true }

function Act.rush_target(ctx, e, key)
    if not Act.rush_interactions(ctx) then return false end
    return rush_keys[tostring(key):match("^([^:]+)")] == true or (e and container_state(e)=="closed")
end

function Act.zone_radius(ctx)
    return math.clamp(tonumber(ctx.cfg and ctx.cfg.evade and ctx.cfg.evade.interaction_clear_radius) or 45, 10, 120)
end

-- Check both the player's surroundings and the actual container, not only
-- the limited Co-Pilot target list. An unreadable scan never grants clearance.
function Act.zone_check(ctx, p)
    if not p or not ctx.pos then return false,nil,0 end
    local radius=Act.zone_radius(ctx)
    local ok, rows, info=pcall(core.object_manager.get_entities,{kind="monster",max_distance=math.ceil(radius+Move.dist(ctx.pos,p)),report=true})
    if not ok or type(rows)~="table" or type(info)~="table" or info.complete~=true then return false,nil,0 end
    local count,best,bd=0,nil,math.huge
    for _, e in ipairs(rows) do
        local read,id,at,alive,hostile,targetable,immune=pcall(function()
            return e:get_id(),e:get_position(),e:is_alive(),e:is_hostile(),e:is_targetable(),e:cannot_be_damaged()
        end)
        if not read or not at or not id then return false,nil,count end
        if Move.dist(ctx.pos,at)<=radius or Move.dist(p,at)<=radius then
            -- Non-hostile markers are not actors with Life. A confirmed
            -- non-hostile or dead entity cannot block a safe interaction.
            if hostile==false or alive==false then continue end
            if alive==nil or hostile==nil then return false,nil,count end
            if alive and hostile and not require("bot.crystals").blocks(id,e) then
                -- Dormant untargetable invulnerable entities are not active mobs.
                if not (targetable==false and immune==true) then
                    count+=1
                    local d=Move.dist(ctx.pos,at)
                    if targetable==true and immune~=true and d<bd and not ctx.bot.is_ignored(id) then
                        local okH,hp=pcall(e.get_health,e)
                        best,bd={id=id,x=at.x,y=at.y,hp=okH and tonumber(hp) or nil},d
                    end
                end
            end
        end
    end
    return count==0,best,count
end

function Act.clear_area(ctx,p,key)
    local clear, enemy, count=Act.zone_check(ctx,p)
    if clear then zone_wait[key]=nil; return true end
    ctx.bot.essence_focus=nil -- enable the normal Shroud/Whirling combat rotation
    ctx.bot.interaction_guard_id=enemy and enemy.id or nil
    ctx.bot.encounter_pause(ctx.now,350)
    local w=zone_wait[key]
    if not w or count<w.count or enemy and w.id==enemy.id and enemy.hp and w.hp and enemy.hp<w.hp then
        w={at=ctx.now,count=count};zone_wait[key]=w
    end
    w.id,w.hp=enemy and enemy.id,enemy and enemy.hp
    if ctx.now-w.at>=30000 then zone_wait[key]=nil;return false,"safe zone could not be cleared",true end
    if enemy then
        Move.sprint_stop("clearing interaction zone")
        local reach=math.max(5,ctx.pilot.reach()*0.75)
        if Move.dist(ctx.pos,enemy)>reach or ctx.pilot.target_id()~=enemy.id then
            Move.to(ctx,enemy,key..":guard:"..enemy.id,{near=math.min(8,reach),no_sprint=true})
        end
    end
    return false,count>0 and ("clearing safe zone ("..count.." mobs)") or "waiting for readable safe zone"
end

function Act.clear_zone(ctx,e,key)
    return Act.clear_area(ctx,Act.position(e),key)
end

local function nearby_loot(pos)
    if not pos then return nil end
    local ok, items, info = pcall(core.object_manager.get_entities, {kind="item", max_distance=80, report=true})
    if not ok or type(items)~="table" or type(info)~="table" or info.complete~=true then return nil end
    local ids={}
    for _, item in ipairs(items) do
        local p=Act.position(item)
        local id=item:get_id()
        if not p or not id then return nil end
        if Move.dist(pos,p)<=LOOT_RADIUS then ids[id]=true end
    end
    return ids
end

local function container_candidate(e)
    if container_state(e) ~= "closed" then return nil end
    local id = e:get_id()
    if type(id) ~= "number" or id <= 0 then return nil end
    local pos=Act.position(e)
    return { id = id, pos = pos, before=nearby_loot(pos) }
end

local function note_container(candidate, now, confirm_ms)
    if not candidate or containers[candidate.id] then return end
    containers[candidate.id] = { until_at = now + (confirm_ms or OPEN_CONFIRM_MS), pos = candidate.pos, before=candidate.before }
end

-- Wait for a real opening rather than counting from the queued click. A
-- failed click gets only a bounded confirmation window, then can retry.
function Act.poll_loot(now, pos)
    local pending_until, confirmed = 0, false
    for id, row in pairs(containers) do
        if not row.opened then
            local ok, e, why = pcall(core.object_manager.get_entity, id)
            local state = ok and e and container_state(e) or nil
            if state == "opened" or (ok and not e and why == "no_entity" and row.pos and pos
                and Move.dist(pos, row.pos) <= 25 and now <= row.until_at) then
                row.opened, row.until_at = true, now+LOOT_WAIT_MS
            end
        end
        if row.opened and row.before and now >= (row.scan_at or 0) then
            row.scan_at=now+LOOT_SCAN_MS
            local items=nearby_loot(row.pos)
            for item_id in pairs(items or {}) do
                if not row.before[item_id] then
                    row.dropped=true
                    core.log("Bot: new container loot detected; resuming pickup")
                    break
                end
            end
        end
        if row.dropped or now>=row.until_at then
            if row.opened and not row.dropped then core.log("Bot: container loot wait ended (no new drop observed)") end
            containers[id]=nil
        else
            if row.opened then confirmed=true end
            pending_until=math.max(pending_until,row.until_at)
        end
    end
    return pending_until, confirmed
end

local function sane(p)
    return type(p) == "table" and p.x and p.y and math.abs(p.x) < 100000 and math.abs(p.y) < 100000 and (math.abs(p.x) > 2 or math.abs(p.y) > 2)
end

function Act.pool_share(me)
    return require("bot.vitals").share(me)
end

function Act.position(e)
    local ok, p = pcall(e.get_position, e)
    if ok and sane(p) then return p end
    local okW, w = pcall(e.get_world_position, e)
    if okW and type(w) == "table" and w.x and w.y then
        local okG, g = pcall(core.nav.world_to_grid, w.x, w.y)
        if okG and sane(g) then return g end
    end
    return nil
end

Act.holding = nil

function Act.release_due(now)
    local h = Act.holding
    if h and now >= h.until_at then
        Act.holding = nil
        core.combat.release_skill(h.instance_id, { queued = true })
    end
end

function Act.send_interact(entity, opts)
    local now = core.get_update_time()
    if Act.holding and now < Act.holding.until_at then return true end
    local candidate = container_candidate(entity)
    local ctx, cwhy = Move.context()
    local why = "no context: " .. tostring(cwhy)
    if ctx then
        local okI, it = pcall(entity.get_interaction, entity)
        local channelled = okI and type(it) == "table" and it.channelled == true
        local hold_s = channelled and math.max(1.5, (tonumber(it.duration_s) or 0) + 0.5) or 0
        core.log("Bot: sending interact with " .. tostring(entity:get_path()) .. (channelled and (" (hold " .. hold_s .. " s)") or ""))
        local r, w = core.combat.interact(entity, ctx, { queued = true })
        if r then
            note_container(candidate, now, opts and (opts.rush_interaction and 650 or opts.quick_chest and CHEST_CONFIRM_MS) or nil)
            Move.track(r.ticket, "interact")
            if r.instance_id then
                if channelled then
                    Act.holding = { instance_id = r.instance_id, until_at = now + hold_s * 1000 }
                else
                    core.combat.release_skill(r.instance_id, { queued = true })
                end
            end
            return true
        end
        why = w
    end
    if not Move.mouse_fallback then return false, "direct interaction refused: " .. tostring(why) end
    local ok, err = core.input.interact(entity)
    if ok then note_container(candidate, now, opts and (opts.rush_interaction and 650 or opts.quick_chest and CHEST_CONFIRM_MS) or nil) end
    return ok, err
end

function Act.approach(ctx, entity, key, opts)
    opts = opts or {}
    local p = Act.position(entity)
    if not p then return "fail", "gone" end
    local d = Move.dist(ctx.pos, p)
    local id = entity:get_id()
    if approach.key ~= key or approach.id ~= id or ctx.now - approach.seen > 3000 or d < approach.best - 1 then
        local same = approach.key == key and approach.id == id and Move.dist(approach.at_cell, p) <= ENTITY_SHIFT
        approach = {
            key = key, id = id, best = d, at = ctx.now, nav = same and approach.nav or nil, at_cell = same and approach.at_cell or { x = p.x, y = p.y },
            sends = same and approach.sends or 0, sent_at = same and approach.sent_at or nil, spot = same and approach.spot or nil,
            chest_goal = same and approach.chest_goal or nil, chest_bad = same and approach.chest_bad or {},
            chest_missed = same and approach.chest_missed or nil, chest_started = same and approach.chest_started or ctx.now,
        }
    end
    approach.seen = ctx.now
    local function walking()
        if d > DIRECT_RANGE or ctx.now - approach.at <= NO_PROGRESS_MS then return "moving" end
        approach.at = ctx.now
        core.log(string.format("Bot: no progress %.0f cells from %s (%s), interacting from here", d, tostring(entity:get_path()), tostring(Move.status)))
        return "arrived"
    end
    -- Ordinary chests use a reachable interaction cell rather than a
    -- speculative click from the generic approach watchdog.
    if opts.quick_chest then
        local ok, ip = pcall(entity.get_interaction_point, entity, { radius = 30 })
        local readable=ok and type(ip)=="table"
        local point=readable and ip.distance_point or p
        if type(point)~="table" or not point.x or not point.y then point=p end
        local gap=Move.dist(ctx.pos,point)
        local ready=readable and ip.in_range==true and (not ip.requires_los or ip.sight_ok==true)
        if ready and not approach.chest_missed then return "arrived" end
        if not readable and gap<=5 and not approach.chest_missed then return "arrived" end
        local bad=approach.chest_bad
        local function sk(c) return math.floor(c.x+0.5)..":"..math.floor(c.y+0.5) end
        local dest=approach.chest_goal
        if approach.chest_missed then
            if dest then bad[sk(dest)]=true end
            bad[sk(ctx.pos)]=true;dest=nil
            approach.chest_missed=nil
        end
        if dest and Move.dist(ctx.pos,dest)<=2 then bad[sk(dest)]=true;dest=nil end
        if not dest and readable and ip.nav and (ip.status=="found" or ip.status=="center" or ip.status=="exact") and Move.dist(ctx.pos,ip.nav)>1 and not bad[sk(ip.nav)] then dest=ip.nav end
        if not dest then
            local best,bd=nil,math.huge
            for _,r in ipairs({4,6,8}) do
                for i=0,7 do
                    local a=math.rad(i*45)
                    local c=Move.spot(point.x+r*math.cos(a),point.y+r*math.sin(a),2,true)
                    if c and Move.dist(c,point)<=10 and Move.dist(ctx.pos,c)>2 and not bad[sk(c)] then
                        local dd=Move.dist(ctx.pos,c)
                        if dd<bd then best,bd=c,dd end
                    end
                end
                if best then break end
            end
            dest=best
        end
        if not dest and readable and ip.nav and not bad[sk(ip.nav)] and Move.dist(ctx.pos,ip.nav)>2 then dest=ip.nav end
        if not dest then
            if ready then return "arrived" end
            return "fail","no path to verified chest interaction range"
        end
        approach.chest_goal=dest
        if ctx.now-(approach.chest_started or ctx.now)>18000 or ctx.now-approach.at>8000 then
            core.log(string.format("Bot: chest approach timeout %s gap %.1f range %s status %s sight %s", tostring(entity:get_path()),gap,tostring(readable and ip.range),tostring(readable and ip.status),tostring(readable and ip.sight_ok)))
            return "fail","no chest approach progress"
        end
        local st,why=Move.to(ctx,dest,key..":chest:"..sk(dest),{near=1,urgent=opts.force,no_sprint=true})
        if st=="arrived" or st=="fail" then
            bad[sk(dest)]=true;approach.chest_goal=nil
            -- The path may end on the closest walkable cell, not in click range.
            -- Re-read the interaction point from the new location next tick.
            if st=="fail" then core.log("Bot: chest approach retry: "..tostring(why)) end
        end
        return "moving"
    end
    if approach.sends >= (opts.close_after or CLOSE_AFTER_SENDS) and entity:get_kind() ~= "portal" then
        if not approach.spot then
            approach.spot = Move.spot(p.x, p.y, 20) or p
            local okI, ip = pcall(entity.get_interaction_point, entity, { radius = 12 })
            ip = okI and type(ip) == "table" and ip or {}
            core.log(string.format("Bot: %s ignores the click from %.0f cells (%s, in range %s, sight %s), walking up to %d,%d", tostring(entity:get_path()), d, tostring(ip.status),
                tostring(ip.in_range), tostring(ip.sight_ok), approach.spot.x, approach.spot.y))
        end
        if Move.dist(ctx.pos, approach.spot) > 2 and ctx.now - approach.at <= NO_PROGRESS_MS then
            local st, why = Move.to(ctx, approach.spot, key .. ":close", { near = 2, urgent = opts.force })
            if st == "fail" and opts.close_after then
                approach.sends, approach.spot = 0, nil
                return "arrived"
            end
            if st == "fail" then return "fail", why end
            if st ~= "arrived" then return "moving" end
        end
        return "arrived"
    end
    local okP, ip = pcall(entity.get_interaction_point, entity, { radius = 12 })
    local usable = okP and type(ip) == "table" and ip.nav and ip.status ~= "unreachable" and ip.status ~= "no_grid"
    if usable or approach.nav then
        if not (usable and ip.in_range) then
            approach.nav = approach.nav or ip.nav
            local st, why = Move.to(ctx, approach.nav, key, { near = 1.5, urgent = opts.force })
            if st == "fail" then
                approach.nav = nil
                return "fail", why
            end
            if st ~= "arrived" then return walking() end
        end
    else
        local range = opts.range or INTERACT_RANGE
        if Move.dist(ctx.pos, p) > range then
            local st, why = Move.to(ctx, p, key, { near = range - 2, urgent = opts.force })
            if st == "fail" then return "fail", why end
            return walking()
        end
    end
    return "arrived"
end

local talk_cache = {}
local talks_by_path = {}
local talks_fresh_at = -math.huge

local talks_stored = nil

function Act.talks(npc)
    local okp, path = pcall(npc.get_path, npc)
    path = tostring(okp and path or "")
    local hit = talks_by_path[path]
    if hit ~= nil then return hit or nil end
    if talks_stored == nil then
        local okS, saved = pcall(core.storage.get, "npc_talks")
        talks_stored = okS and type(saved) == "table" and saved or {}
    end
    if type(talks_stored[path]) == "table" then
        talks_by_path[path] = talks_stored[path]
        return talks_stored[path]
    end
    local now = core.get_update_time()
    if now - talks_fresh_at < 300 then return nil, "busy" end
    talks_fresh_at = now
    local npc_id = path:gsub("@.*$", "")
    local ok, talks = pcall(core.npc.get_talks, npc_id ~= "" and npc_id or npc)
    if not ok or type(talks) ~= "table" then
        talks_by_path[path] = false
        return nil
    end
    local slim = {}
    for i, t in ipairs(talks) do
        slim[i] = { category = t.category, enabled = t.enabled, clicks = t.clicks, text = t.text }
    end
    talks_by_path[path] = slim
    talks_stored[path] = slim
    pcall(core.storage.set, "npc_talks", talks_stored)
    return slim
end

function Act.talk_mods(npc, category)
    local okp, path = pcall(npc.get_path, npc)
    local key = tostring(okp and path or "") .. "|" .. category
    local hit = talk_cache[key]
    if hit ~= nil then return hit or nil end
    local talks, busy = Act.talks(npc)
    if not talks then
        if busy then return nil end
        talk_cache[key] = false
        return nil
    end
    local found = false
    for _, t in ipairs(talks) do
        if t.category == category and t.enabled ~= false then
            for _, mask in ipairs(t.clicks or {}) do
                if type(mask) == "number" and mask ~= 0 then
                    found = { ctrl = bit32.band(mask, 1) ~= 0, alt = bit32.band(mask, 2) ~= 0 }
                    break
                end
            end
            if found then break end
        end
    end
    talk_cache[key] = found
    return found or nil
end

function Act.open_service(ctx, npc, category, key, pick)
    local st, why = Act.approach(ctx, npc, key)
    if st ~= "arrived" then return st, why end
    if pick and core.game_ui.is_open("npc_dialog") == true then
        if not Act.every("service_pick:" .. key, 800, ctx.now) then return "waiting" end
        local ok, w = pick()
        if not ok then return "waiting", tostring(w) end
        return "sent"
    end
    if ctx.pilot.casting() then return "waiting" end
    if not Act.every("service:" .. key, 1500, ctx.now) then return "waiting" end
    local mods = Act.talk_mods(npc, category)
    if mods then
        local c, cwhy = Move.context()
        if c then
            local r, w = core.npc.interact(npc, c, { ctrl = mods.ctrl, alt = mods.alt, queued = true })
            if r then
                Move.track(r.ticket, "service " .. category)
                if r.instance_id then core.combat.release_skill(r.instance_id, { queued = true }) end
                return "sent"
            end
            core.log_warning("Bot: modified click for " .. category .. " refused: " .. tostring(w))
        else
            core.log_warning("Bot: no context for " .. category .. ": " .. tostring(cwhy))
        end
    end
    local ok, w = Act.send_interact(npc)
    if not ok then return "waiting", tostring(w) end
    return "sent"
end

-- Mouse interaction needs an actual hit on the crystal, not just a
-- successful Move-slot input. Move the cursor, then verify on a later tick.
function Act.essence_interact(ctx, entity, key)
    local crystals = require("bot.crystals")
    local id = entity:get_id()
    local c = crystals.update(ctx.now, ctx.pos)[id]
    if not c or c.opened or not crystals.clickable(c) then return "waiting", "checking release" end
    local a = essence_aim[id]
    if not a then a = {tries=0, aim=1}; essence_aim[id]=a end
    local rush = Act.rush_target(ctx, entity, key)
    if not rush then
        local clear, note, timeout = Act.clear_zone(ctx, entity, key)
        if not clear then a.armed=nil; a.stationary=nil; return timeout and "fail" or "waiting", note end
    end
    local ok, ip = pcall(entity.get_interaction_point, entity, {radius=30})
    local readable=ok and type(ip)=="table"
    local point=readable and ip.distance_point or c
    if type(point)~="table" or not point.x or not point.y then point=c end
    local gap=Move.dist(ctx.pos,point)
    local ready=readable and ip.in_range==true and (not ip.requires_los or ip.sight_ok==true)
    if not ready then
        a.armed=nil; a.stationary=nil
        a.approach_at=a.approach_at or ctx.now
        a.bad=a.bad or {}
        -- The queued entity interaction may walk the last short distance itself.
        -- Do not let a blocked crystal nav cell prevent the first click.
        if rush and gap<=22 and ctx.now-(a.near_direct or -math.huge)>=2200 then
            Move.stop_moving()
            if ctx.pilot.interrupt_channel and ctx.pilot.interrupt_channel("opening Essence") then return "waiting","releasing Cyclone" end
            a.near_direct=ctx.now
            local sent,err=Act.send_interact(entity)
            if sent then a.tries+=1; return "sent" end
            core.log("Bot: Essence near click refused: "..tostring(err))
        end
        if ctx.now-(a.near_direct or -math.huge)<700 then return "waiting","confirming near Essence click" end
        local function sk(p) return math.floor(p.x+0.5)..":"..math.floor(p.y+0.5) end
        local function usable(p)
            return p and p.x and p.y and Move.dist(ctx.pos,p)>2 and not a.bad[sk(p)] and not crystals.position_blocked(p)
        end
        if a.goal and not usable(a.goal) then a.bad[sk(a.goal)]=true; a.goal=nil end
        if not a.goal and readable and usable(ip.nav) and (ip.status=="found" or ip.status=="center" or ip.status=="exact") then a.goal=ip.nav end
        if not a.goal then
            local best,bd=nil,math.huge
            for _,r in ipairs({5,8,11}) do
                for i=0,7 do
                    local angle=math.rad(i*45)
                    local spot=Move.spot(point.x+r*math.cos(angle),point.y+r*math.sin(angle),2)
                    if usable(spot) and Move.dist(spot,point)<=14 then
                        local d=Move.dist(ctx.pos,spot)
                        if d<bd then best,bd=spot,d end
                    end
                end
                if best then break end
            end
            a.goal=best
        end
        if ctx.now-a.approach_at>18000 then
            a.approach_at=nil; a.goal=nil; a.bad={}
            return "fail","Essence approach timed out; retrying later"
        end
        if not a.goal then return "waiting","finding an alternate Essence approach" end
        local st,why=Move.to(ctx,a.goal,key..":essence:"..sk(a.goal),{near=1,urgent=true,no_sprint=true})
        if st=="arrived" or st=="fail" then
            a.bad[sk(a.goal)]=true; a.goal=nil; Move.reset()
            if st=="fail" then core.log("Bot: Essence alternate approach: "..tostring(why)) end
        end
        return "moving",why
    end
    a.approach_at=nil; a.goal=nil; a.bad={}
    if not a.stationary or Move.dist(ctx.pos,a.stationary)>2 then
        Move.stop_moving(); a.stationary={x=ctx.pos.x,y=ctx.pos.y}; a.armed=nil; return "waiting"
    end
    if rush and ctx.pilot.interrupt_channel and ctx.pilot.interrupt_channel("opening Essence") then
        a.armed=nil; return "waiting", "releasing Cyclone for Essence"
    end
    if ctx.pilot.casting() and not rush then a.armed=nil; return "waiting","waiting for cast" end
    if not Act.every("essence-aim:"..key,120,ctx.now) then return "waiting" end
    -- Try the entity-directed interaction immediately, then retain the
    -- verified-hover click routine for crystals that reject direct sends.
    if rush and not a.armed and (a.tries<2 or a.aim>2) and ctx.now-(a.direct_at or -math.huge)>=700 then
        a.direct_at=ctx.now
        local sent, err=Act.send_interact(entity)
        if sent then
            a.tries+=1
            return "sent"
        end
        core.log("Bot: Essence direct click refused: "..tostring(err))
    end
    local context, why=core.combat.get_context({unattended=true})
    if not context then return "waiting", tostring(why) end
    if a.armed then
        a.armed=nil
        local hover=core.object_manager.get_hovered_entity()
        local hid=hover and hover:get_id()
        if hid==id or (c.monster and hid==c.monster) then
            local sent, err=core.input.click("left")
            core.log("Bot: Essence verified left click hover="..tostring(hid).." -> "..tostring(sent).." "..tostring(err or ""))
            if sent then
                a.tries+=1
                if a.tries%3==0 then a.aim+=1 end
                return "sent"
            end
        else
            core.log("Bot: Essence aim missed: expected "..tostring(id)..", hovered "..tostring(hid))
            a.aim+=1
        end
    end
    -- Scan a small set of model-relative points, then try the SDK's
    -- entity-directed interaction instead of blindly clicking other entities.
    local offsets={{0,0},{0,-18},{0,-36},{-16,-18},{16,-18},{0,-54},{-24,-36},{24,-36}}
    if a.aim>#offsets or (a.tries>0 and a.tries%6==0 and a.fallback~=a.tries) then
        if a.aim>#offsets then a.aim=1 end
        a.fallback=a.tries
        local sent, err=Act.send_interact(entity)
        core.log("Bot: Essence entity fallback -> "..tostring(sent).." "..tostring(err or ""))
        if sent then a.tries+=1; return "sent" end
        return "waiting",tostring(err)
    end
    local w=entity:get_world_position()
    if not w then return "waiting","crystal position unavailable" end
    local x,y,visible=core.render.world_to_screen(w.x,w.y,w.z)
    if not visible or not x or not y then return "waiting","crystal off screen" end
    local offset=offsets[a.aim]
    local moved=core.input.mouse_move(math.floor(x+offset[1]+0.5),math.floor(y+offset[2]+0.5))
    if moved then a.armed=true else a.aim+=1 end
    return "waiting"
end

function Act.interact(ctx, entity, key, opts)
    opts = opts or {}
    if opts.essence_click then return Act.essence_interact(ctx, entity, key) end
    local rush=Act.rush_target(ctx,entity,key)
    if rush then opts.force=true; opts.rush_interaction=true end
    if rush and container_state(entity)=="closed" then opts.quick_chest=true end
    if approach.sent_at and approach.key == key and approach.id == entity:get_id() and ctx.now - approach.sent_at < (opts.quick_chest and 650 or rush and 350 or SETTLE_MS) then
        approach.seen = ctx.now
        return "waiting"
    end
    local ast, awhy = Act.approach(ctx, entity, key, opts)
    if ast ~= "arrived" then return ast, awhy end
    if not rush and ctx.bot and ctx.bot.phase=="map" and Act.needs_zone(entity,false) then
        local clear,note,timeout=Act.clear_zone(ctx,entity,key)
        if not clear then return timeout and "fail" or "waiting",note end
    end
    if rush and ctx.pilot.interrupt_channel and ctx.pilot.interrupt_channel("opening map encounter") then
        return "waiting", "releasing Cyclone for interaction"
    end
    if ctx.pilot.casting() and not opts.force then return "waiting" end
    local retry=opts.retry_ms or RETRY_MS
    if rush then retry=math.min(retry,400) end
    if Act.every("interact:" .. key, retry, ctx.now) then
        if opts.quick_chest or rush then Move.stop_moving() end
        local ok, why = Act.send_interact(entity, opts)
        if not ok then
            if opts.quick_chest then approach.chest_missed=true end
            return "waiting", tostring(why)
        end
        approach.sent_at = ctx.now
        approach.sends += 1
        if opts.quick_chest then approach.chest_missed=true end
        return "sent"
    end
    return "waiting"
end

local PICK_RANGE = 14
local PICK_FROM_EDGE = 30

function Act.pickup(ctx, entity, key)
    local p = Act.position(entity)
    if not p then return "fail", "gone" end
    local d = Move.dist(ctx.pos, p)
    if d > PICK_RANGE then
        local st, why = Move.to(ctx, p, key, { near = 10 })
        if st == "fail" then return "fail", why end
        if st ~= "arrived" then return "moving" end
        if d > PICK_FROM_EDGE then return "fail", string.format("no_way, the way ends %.0f cells before it", d) end
    end
    if Act.every("pickup:" .. key, 450, ctx.now) then
        local ok = Act.send_interact(entity)
        if not ok and Move.mouse_fallback then core.input.pick_up(entity) end
        return "sent"
    end
    return "waiting"
end

function Act.has_room(w, h)
    w, h = tonumber(w) or 1, tonumber(h) or 1
    local cell, why = core.inventory.find_space(w, h, "main")
    if cell or why ~= nil then return true end
    if w > 1 or h > 1 then return false end
    local free = core.inventory.get_free_cells("main")
    return type(free) ~= "number" or free > 0
end

local seen_portals = {}

function Act.own_portal(me, range)
    local name = me:get_name()
    local list = core.object_manager.get_entities({ kind = "portal", max_distance = range or 80 })
    if type(list) ~= "table" then return nil end
    local best, bd = nil, math.huge
    local pos = me:get_position()
    for _, e in ipairs(list) do
        local owner = e:get_portal_owner()
        local path = tostring(e:get_path() or "")
        local town = path:find("TownPortal", 1, true) ~= nil or path:find("MultiplexPortal", 1, true) ~= nil
        local pid = e:get_id()
        if pid and not seen_portals[pid] then
            seen_portals[pid] = true
            core.log("Bot: portal nearby " .. path .. " owner=" .. tostring(owner) .. " me=" .. tostring(name))
        end
        if owner == name or (town and (owner == nil or owner == "")) then
            local p = Act.position(e)
            local d = p and pos and Move.dist(p, pos) or 0
            if d < bd then best, bd = e, d end
        end
    end
    return best
end

function Act.open_portal(now, fallback_key)
    if not Act.every("portal_scroll", 3500, now) then return false, "wait" end
    local ctx = core.combat.get_context({ unattended = true })
    if ctx and core.travel and core.travel.open_portal then
        local r, why = core.travel.open_portal(ctx)
        if r and r.sent ~= false then
            core.log("Bot: portal requested")
            return true
        end
        core.log_warning("Bot: open_portal refused: " .. tostring(why or (r and r.reason)))
    end
    local me = core.object_manager.get_local_player()
    local wp = me and me:get_world_position()
    if ctx and wp then
        for _, s in ipairs(require("snapshot").skills() or {}) do
            if s.id == "BasicTownPortal" and s.skill_key then
                local r, why = core.combat.use_skill(s.skill_key, wp, ctx)
                if r then
                    if r.instance_id then core.combat.release_skill(r.instance_id, { queued = true }) end
                    core.log("Bot: portal skill used")
                    return true
                end
                core.log_warning("Bot: portal skill refused: " .. tostring(why))
                break
            end
        end
    end
    local ok, why = core.input.press_action("use_portal_scroll")
    if not ok and fallback_key and fallback_key ~= 0 then
        ok, why = core.input.press_key(fallback_key)
        if ok then core.log("Bot: pressed portal key " .. string.format("0x%02X", fallback_key)) end
    end
    if not ok then core.log_warning("Bot: portal key refused: " .. tostring(why)) end
    return ok, why
end

local stash_why = nil

local function stash_entity(me)
    local pos = me:get_position()
    local best, bd = nil, math.huge
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Stash", max_distance = 250 }) or {}) do
        local path = tostring(e:get_path() or "")
        if not path:find("Guild", 1, true) and e:is_targetable() ~= false then
            local p = Act.position(e)
            local d = p and pos and Move.dist(p, pos) or math.huge
            if d < bd then best, bd = e, d end
        end
    end
    return best
end

function Act.open_stash(ctx)
    if core.game_ui.is_open("stash") == true then return true end
    local chest = stash_entity(ctx.me)
    if chest then
        local st, why = Act.interact(ctx, chest, "stash", { retry_ms = 1500 })
        return false, "walking to the stash" .. (why and (" (" .. why .. ")") or "")
    end
    if Act.every("stash_open", 1500, ctx.now) then
        local ok, why = core.stash.open("stash")
        stash_why = not ok and tostring(why) or nil
        if not ok then ctx.log_once("stash_open", "Bot: stash.open refused: " .. tostring(why)) end
    end
    if stash_why then
        local e = stash_entity(ctx.me)
        if not e then return false, "no stash found (" .. stash_why .. ")" end
        local st = Act.interact(ctx, e, "stash", { retry_ms = 1500 })
        return false, "walking to the stash (" .. st .. ", " .. stash_why .. ")"
    end
    return false, "walking to the stash"
end

function Act.close_panels(now)
    if Act.every("close_panels", 800, now) then core.game_ui.close_panels() end
end

return Act
