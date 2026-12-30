local Shim = require("bot.evade.shim")
local CustomPatterns, PolygonsXY, Vector3, Infinity = Shim.CustomPatterns, Shim.PolygonsXY, Shim.Vector3, Shim.Infinity

local CustomPatterns_Bosses = CustomPatterns("Bosses")

local function duplicate(original, copy)
	CustomPatterns_Bosses:add(copy, CustomPatterns_Bosses.aoMapping[original])
end

CustomPatterns_Bosses:add("Metadata/Monsters/SwollenMiller/SwollenMiller.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "slam_01" and animation.position >= 1.5 then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 20, 12))
	end

	if animation.name == "charge_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getDestination(), 20, 12))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/League_Azmeri/monsters/ScreecherMiniboss/teleport_cold_degen.ao", function(cold, query)
	query.addCircle(false, cold:getActorId(), 100, cold:getLocation(), 20)
end)
CustomPatterns_Bosses:add("Metadata/Monsters/RustKing/TheRustKing.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "claw_cascade_01" then
		query.addPolygon(animation.position >= 1.6052600145339966, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -40, 0):getRotatedZ(boss:getRotation()), 30))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act1_FOUR/RustKing/spike_proj.ao", function(spike, query)
	query.addPolygon(true, spike:getActorId(), 100, PolygonsXY.Rectangle(spike:getLocation(), spike:getLocation() + Vector3(0, -200, 0):getRotatedZ(spike:getRotation()), 15))
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Baron/Phase2/BaronPhase2.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "ice_stab_01" then
		query.addBox(animation.position >= 1.228, boss:getActorId(), 100, boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 10)
	end

	if animation.name == "charge_loop_01" then
		local action = boss:getCurrentAction()

		if action ~= nil then
			query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), action:getDestinationLocation(), 15, 20))
		end
	end

	if animation.name == "ice_lacerate_01" then
		query.addPolygon(animation.position >= 0.762, boss:getActorId(), 100, PolygonsXY.ConeMinWidth(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 45, 20, 15))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Baron/Phase2/BaronPhase2Wolf.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "leap_attack_01" then
		local action = boss:getCurrentAction()

		if action ~= nil then
			query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), action:getDestinationLocation(), 20, 20))
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Baron/Phase3/BaronPhase3.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "breath_full_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 45, 20))
	end

	if animation.name == "blood_dash_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 20, 20))
	end

	if animation.name == "ice_stab_01" then
		query.addBox(animation.position >= 1.228, boss:getActorId(), 100, boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 10)
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Baron/Phase3/BaronPhase3FogClone.ao", function(clone, query)
	query.addPolygon(true, clone:getActorId(), 100, PolygonsXY.Rectangle(clone:getLocation(), clone:getLocation() + Vector3(0, -200, 0):getRotatedZ(clone:getRotation()), 20))
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act1_FOUR/Baron/fog_border.ao", function(center, query)
	local animation = center:getCurrentAnimationName()

	if animation == "fadein" or animation == "idle" then
		query.addPolygon(false, center:getActorId(), 100, PolygonsXY.Donut(center:getLocation(), 50, 100, 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act1_FOUR/Baron/blood_dash_orb.ao", function(orb, query)
	local location = orb:getLocation()

	query.addPolygon(true, orb:getActorId(), 100, PolygonsXY.Rectangle(location + Vector3(100, 0, 0):getRotatedZ(orb:getRotation()), location + Vector3(-100, 0, 0):getRotatedZ(orb:getRotation()), 25))
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act1_FOUR/Baron/blood_dash_detonate.ao", function(detonate, query)
	query.addCircle(true, detonate:getActorId(), 100, detonate:getLocation(), 60)
end)
CustomPatterns_Bosses:add("Metadata/Monsters/HyenaMonster/Rathbreaker.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "axe_slam_01" then
		if animation.position >= 2.488 and animation.position <= 2.617 or animation.position >= 3.195 and animation.position <= 3.503 or animation.position >= 5.36 then
			query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 20))
		else
			query.addPolygon(false, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 120, 20))
		end
	end

	if animation.name == "enraged_overhead_chop_01" and animation.position >= 1.025 then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 30))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Quadrilla/QuadrillaW.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "sweep_slam_pillar_left_01" then
		local direction = (Vector3(293.4079895019531, -374.4309997558594, 0) / 10.869565217391305):getRotatedZ(boss:getRotation())

		query.addPolygon(animation.position >= 2.0656689643859862, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + direction, 25))
	elseif animation.name == "sweep_slam_pillar_right_01" then
		local direction = (Vector3(-391.1650085449219, -305.31298828125, 0) / 10.869565217391305):getRotatedZ(boss:getRotation())

		query.addPolygon(animation.position >= 1.841101312637329, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + direction, 25))
	elseif animation.name == "heavy_slam_pillar_01" then
		query.addPolygon(animation.position >= 0.8426788091659546, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 25))
	elseif animation.name == "spin_slam_pillar_01" then
		query.addPolygon(animation.position >= 3.521109962463379, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 25))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/ForsakenSon/ForsakenSon.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "groundslam_01" then
		query.addPolygon(animation.position >= 1.362, boss:getActorId(), 100, PolygonsXY.ConeMinWidth(boss:getLocation(), boss:getLocation() + Vector3(0, -70, 0):getRotatedZ(boss:getRotation()), 45, 10, 12))
	end

	if animation.name == "cyclone_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getDestination(), 30, 12))
	end

	if animation.name == "throw_quad_01" then
		query.addPolygon(animation.position >= 1.2, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 40))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act2_FOUR/SerpentClanBoss/ao/vulnerabilityRune/rune.ao", function(rune, query)
	local animation = rune:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "explosion" or animation.name == "open" then
		query.addCircle(true, rune:getActorId(), 100, rune:getLocation(), 60)
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act2_FOUR/PerennialKing/ao/ground_slam.ao", function(slam, query)
	query.addPolygon(true, slam:getActorId(), 100, PolygonsXY.Donut(slam:getLocation(), 20, 70, 12))
end)
CustomPatterns_Bosses:add("Metadata/Monsters/PerennialKingStage2/PerennialKingStage2.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "obsidian_sword_large_01" then
		local location = boss:getLocation()

		query.addPolygon(animation.position >= 2.2, boss:getActorId(), 100, PolygonsXY.Rectangle(location, location + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 20))
	elseif animation.name == "obsidian_axe_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(boss:getLocation(), 60, 20))
	end
end)
local JAMANRA = "Metadata/Monsters/PerennialKingStage2/PerennialKingStage2.ao"
local JAMANRA_BEACON = "Metadata/Monsters/PerennialKingStage2/PerennialKingBeacon.ao"
local JAMANRA_BEAM = "Metadata/Effects/Spells/monsters_effects/Act2_FOUR/PerennialKing/ao/beacon_control_beam.ao"
local JAMANRA_FENCE = "Metadata/Effects/Spells/monsters_effects/Act2_FOUR/PerennialKing/ao/electric_fence_border.ao"

local function jamanraThrowsSpear()
	for _, boss in ipairs(Infinity.PoE2.getActorsByAnimatedMetaPath(JAMANRA)) do
		local animation = boss:getCurrentAnimation()

		if animation ~= nil and (animation.name == "beacon_spear_throw_01" or animation.name == "beacon_spear_throw_02") and animation.position > 0.6 then
			return true
		end
	end

	return false
end

CustomPatterns_Bosses:add(JAMANRA_BEACON, function(beacon, query)
	local id = beacon:getActorId()
	local location = beacon:getLocation()
	local destination = beacon:getDestination()
	local state = beacon:getStateValueMap()

	if beacon.stateless then
		return
	end

	if state.tracking == 2 then
		query.addBox(true, id, 300, location, destination + location:getDirectionVector(destination) * 10, 20)
	elseif state.tracking == 1 then
		if jamanraThrowsSpear() then
			query.addBox(true, id, 300, location, location + Vector3(0, -100, 0):getRotatedZ(beacon:getRotation()), 20)
		end
	elseif state.orbiting == 1 then
		for _, other in ipairs(Infinity.PoE2.getActorsByAnimatedMetaPath(JAMANRA_BEACON)) do
			if other:getActorId() > id and other:getStateValue("orbiting") == 1 then
				local direction = location:getDirectionVector(other:getLocation())

				query.addBox(true, id, 300, location - direction * 10, other:getLocation() + direction * 10, 20)
			end
		end
	elseif #Infinity.PoE2.getActorsByAnimatedMetaPath(JAMANRA_BEAM) > 0 then
		local direction = location:getDirectionVector(destination)

		query.addBox(true, id, 300, location - direction * 10, destination + direction * 10, 20)
	else
		query.addCircle(true, id, 300, destination, 55)
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act2_FOUR/PerennialKing/ao/sand_storm_arena.ao", function(storm, query)
	for _, asala in ipairs(Infinity.PoE2.getActorsByAnimatedMetaPath("Metadata/NPC/Four_Act2/MarakethMatriarch.ao")) do
		local rotation = asala:getRotation()
		local origin = asala:getLocation() - Vector3(0, 10, 0):getRotatedZ(rotation)

		local function at(x, y)
			return origin + Vector3(x, y, 0):getRotatedZ(rotation)
		end

		query.addPolygon(true, storm:getActorId(), 300, { at(-20, 0), at(-20, 300), at(-320, 300), at(-320, -100), at(320, -100), at(320, 300), at(20, 300), at(20, 0) })

		return
	end
end)
CustomPatterns_Bosses:add(JAMANRA_FENCE, function(fence, query)
	local fences = {}

	for _, other in ipairs(Infinity.PoE2.getActorsByAnimatedMetaPath(JAMANRA_FENCE)) do
		if other:getCurrentAnimationName() ~= "" then
			table.insert(fences, other)
		end
	end

	table.sort(fences, function(a, b)
		return a:getActorId() < b:getActorId()
	end)

	for i = 1, #fences - 1, 2 do
		if fences[i]:getActorId() == fence:getActorId() then
			query.addBox(true, fence:getActorId(), 300, fences[i]:getLocation(), fences[i + 1]:getLocation(), 12)
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act2_FOUR/PerennialKing/ao/beacon_arcspray_beam.ao", function(arc, query)
	query.addPolygon(true, arc:getActorId(), 100, PolygonsXY.Circle(arc:getLocation(), 30, 20))
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act2_FOUR/PerennialKing/ao/sand_tornado.ao", function(tornado, query)
	if tornado:getCurrentAnimationName() == "fade_in" then
		local location = tornado:getLocation()

		query.addPolygon(true, tornado:getActorId(), 100, PolygonsXY.Circle(location, 25, 20))
		query.addPolygon(false, tornado:getActorId() + 100000, 100, PolygonsXY.Pill(location, location + Vector3(0, -20, 0):getRotatedZ(tornado:getRotation()), 30, 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act2_FOUR/PerennialKing/ao/sand_orb.ao", function(orb, query)
	query.addPolygon(true, orb:getActorId(), 100, PolygonsXY.Pill(orb:getLocation(), orb:getDestination(), 10, 20))
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act2_FOUR/PerennialKing/ao/multispike_proj_impact.ao", function(impact, query)
	query.addPolygon(true, impact:getActorId(), 100, PolygonsXY.Circle(impact:getLocation(), 15, 20))
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act2_FOUR/PerennialKing/ao/sand_portal.ao", function(portal, query)
	if portal:getCurrentAnimationName() ~= "portal_end" then
		local location = portal:getLocation()

		query.addPolygon(true, portal:getActorId(), 100, PolygonsXY.Pill(location, location + Vector3(0, -200, 0):getRotatedZ(portal:getRotation()), 20, 30))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act2_FOUR/MastadonBoss/ao/necromancer_meteor_marker.ao", function(marker, query)
	if marker:getStateValueMap().activated == 1 then
		query.addCircle(true, marker:getActorId(), 100, marker:getLocation(), 20)
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/GreatSnakeSkeletonBoss/GreatSnakeSkeletonBoss.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "flame_breathe_left_01" or animation.name == "flame_breathe_left_end_180_01" or animation.name == "flame_breathe_left_end_270_01" or animation.name == "flame_breathe_left_end_360_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(200, -200, 0):getRotatedZ(boss:getRotation()), 270, 20))
	end

	if animation.name == "flame_breathe_right_01" or animation.name == "flame_breathe_right_end_180_01" or animation.name == "flame_breathe_right_end_270_01" or animation.name == "flame_breathe_right_end_360_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(-200, -200, 0):getRotatedZ(boss:getRotation()), 270, 20))
	end

	for _, ground in pairs(Infinity.PoE2.getActorsByAnimatedMetaPath("Metadata/Effects/Spells/ground_effects/invisground/rig.ao")) do
		if ground:isCurrentlyLiveObject() then
			query.addCircle(false, ground:getActorId(), 300, ground:getLocation(), 30)
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act2_FOUR/GreatSnakeSkeletonBoss/fire_skull_mortar.ao", function(mortar, query)
	if mortar:isCurrentlyLiveObject() then
		query.addPolygon(true, mortar:getActorId(), 300, PolygonsXY.Pill(mortar:getLocation(), mortar:getDestination(), 15, 12))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/ChimeraWetlandsBoss/ChimeraWetlandsBoss.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "ground_cold_breath_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(boss:getLocation(), 60, 20))
	end

	if animation.name == "ground_melee_fire_breath_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -80, 0):getRotatedZ(boss:getRotation()), 120, 20))
	end

	if animation.name == "ground_rage_triggered_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(boss:getLocation(), 60, 18))
	end

	if animation.name == "ground_leap_slam_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(boss:getDestination(), 30, 18))
	end

	if animation.name == "ground_dragon_breath_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(boss:getLocation(), 30, 18))
	end

	if animation.name == "pillar_strafe_fwd_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -150, 0):getRotatedZ(boss:getRotation()), 10, 18))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/VaalBossStatue/VaalBossStatue.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "snake_barrage_01" then
		query.addBox(true, boss:getActorId(), 100, boss:getLocation(), boss:getLocation() + Vector3(0, -70, 0):getRotatedZ(boss:getRotation()), 40)
	end

	if animation.name == "triangle_slam_01" then
		local location = boss:getLocation()
		local rotation = boss:getRotation()
		local A = location + Vector3(0, -70, 0):getRotatedZ(rotation)
		local B = location + Vector3(0, -70, 0):getRotatedZ(rotation + math.rad(120))
		local C = location + Vector3(0, -70, 0):getRotatedZ(rotation + math.rad(240))

		query.addPolygon(true, boss:getActorId(), 100, {
			A,
			A + Vector3(0, -200, 0):getRotatedZ(rotation + math.rad(60)),
			B + Vector3(0, -200, 0):getRotatedZ(rotation + math.rad(60)),
			B,
			B + Vector3(0, -200, 0):getRotatedZ(rotation + math.rad(180)),
			C + Vector3(0, -200, 0):getRotatedZ(rotation + math.rad(180)),
			C,
			C + Vector3(0, -200, 0):getRotatedZ(rotation + math.rad(300)),
			A + Vector3(0, -200, 0):getRotatedZ(rotation + math.rad(300))
		})
	end

	for _, laser in pairs(Infinity.PoE2.getActorsByAnimatedMetaPath("Metadata/Monsters/InvisibleFire/InvisibleFire.ao")) do
		if laser:isCurrentlyLiveObject() then
			query.addPolygon(true, laser:getActorId(), 100, PolygonsXY.Pill(laser:getLocation(), laser:getDestination(), 10, 10))
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act4_FOUR/VaalStatue/wall_laser_telegraph_beam.ao", function(laser, query)
	query.addPolygon(true, laser:getActorId(), 100, PolygonsXY.Pill(laser:getLocation(), laser:getLocation() + Vector3(0, -200, 0):getRotatedZ(laser:getRotation()), 10, 10))
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act4_FOUR/VaalStatue/ball_lightning_connect_beam.ao", function(laser, query)
	query.addPolygon(true, laser:getActorId(), 100, PolygonsXY.Pill(laser:getLocation(), laser:getLocation() + Vector3(0, -60, 0):getRotatedZ(laser:getRotation()), 15, 10))
end)
duplicate("Metadata/Monsters/ChimeraWetlandsBoss/ChimeraWetlandsBoss.ao", "Metadata/Monsters/ChaosGodChimera/ChaosGodChimera.ao")
CustomPatterns_Bosses:add("Metadata/Monsters/ChaosGodOwlBoss/ChaosGodOwlBoss.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "tornado_loop_01" then
		query.addCircle(true, boss:getActorId(), 100, boss:getLocation(), 50)
	end

	if animation.name == "dash_up_01" and animation.position >= 1.2912399768829346 then
		query.addCircle(true, boss:getActorId(), 100, boss:getLocation(), 40)
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/BlackJawSuperunique/BlackJawSuperunique.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "emerge_statue_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -80, 0):getRotatedZ(boss:getRotation()), 180, 20))
	end

	if animation.name == "slam_phase01_01" and animation.position >= 0.7 then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -40, 0):getRotatedZ(boss:getRotation()), 20, 15))
	end

	if animation.name == "fire_breath_left_01" or animation.name == "fire_breath_right_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -80, 0):getRotatedZ(boss:getRotation()), 120, 15))
	end

	if animation.name == "slam_triple_phase01_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -200, 0):getRotatedZ(boss:getRotation()), 180, 10))
	end

	if animation.name == "leap_slam_phase02_01" and animation.position >= 0.86 then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(boss:getDestination(), 50, 18))
	end

	if animation.name == "fire_breath_spin_cleave_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(boss:getLocation(), 40, 18))
	end

	if animation.name == "fire_breath_lacerate_01" then
		if animation.position >= 5.643 then
			query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -30, 0):getRotatedZ(boss:getRotation()), 30, 10))
		elseif animation.position >= 2.332 then
			query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -200, 0):getRotatedZ(boss:getRotation()), 30))
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/VaalForgeMaster/VaalForgeMaster.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "underarm_waves_01" and animation.position >= 2.2 then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -200, 0):getRotatedZ(boss:getRotation()), 40))
	end

	if animation.name == "leap_slam_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -30, 0):getRotatedZ(boss:getRotation()), 20, 10))
	end

	local action = boss:getCurrentAction()

	if action == nil then
		return
	end

	if animation.name == "volcanic_fissure_01" then
		local location = boss:getLocation()

		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Rectangle(location, location + location:getDirectionVector(action:getDestinationLocation()) * 200, 30))
	end

	if animation.name == "hammer_attack_01" and animation.position >= 1 then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(action:getDestinationLocation(), 20, 10))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/VaalForgeMaster/Lava/lava_edge.ao", function(lava, query)
	local location = lava:getLocation()
	local rotation = lava:getRotation()

	query.addPolygon(true, lava:getActorId(), 100, PolygonsXY.Rectangle(location - Vector3(0, -200, 0):getRotatedZ(rotation), location + Vector3(0, -20, 0):getRotatedZ(rotation), 80))
	query.addPolygon(false, lava:getActorId() + 1000000, 100, PolygonsXY.Rectangle(location - Vector3(0, -210, 0):getRotatedZ(rotation), location + Vector3(0, -30, 0):getRotatedZ(rotation), 80))
end)
CustomPatterns_Bosses:add("Metadata/Monsters/QueenOfFilth/QueenOfFilth.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "emerge_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 25, 12))
	end

	if animation.name == "overhead_slam_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -30, 0):getRotatedZ(boss:getRotation()), 25, 12))
	end

	if animation.name == "roll_slam_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 25, 12))
	end

	if animation.name == "slap_slam_01" and animation.position >= 1 then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -30, 0):getRotatedZ(boss:getRotation()), 25, 12))
	end

	if animation.name == "double_slam_01" and animation.position >= 0.6 then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -50, 0):getRotatedZ(boss:getRotation()), 25, 12))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/VaalMonsters/ViperNapuatzi/ViperNapuatzi.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "spear_cyclone_start_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(boss:getLocation(), 30, 12))
	end

	if animation.name == "spear_serpent_strike_01" and animation.position >= 2.1 then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -200, 0):getRotatedZ(boss:getRotation()), 30))
	end

	if animation.name == "spear_combo_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -20, 0):getRotatedZ(boss:getRotation()), 15, 12))
	end

	if animation.name == "spear_throw_01" and animation.position >= 1.1 then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -200, 0):getRotatedZ(boss:getRotation()), 10))
	end

	if animation.name == "spear_attack_jump_move_01" then
		local location = boss:getLocation()
		local destination = boss:getDestination()

		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(location, destination + location:getDirectionVector(destination) * 20, 15, 12))
	end

	if animation.name == "spear_dash_fwd_02" then
		local location = boss:getLocation()
		local destination = boss:getDestination()

		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(location, destination + location:getDirectionVector(destination) * 20, 15, 12))
	end

	if animation.name == "caster_spinning_slam_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(boss:getLocation(), 40, 12))
	end
end)
local OVERLORD = "Metadata/Monsters/TwilightOrder/TwilightOrderExcavationOverlord/"
local OVERLORD_FX = "Metadata/Effects/Spells/monsters_effects/Act4_FOUR/TwilightOrderOverlord/ao/"
local CHIEF = "Metadata/Monsters/KaruiChieftain/KaruiChieftain"
local CHIEF_FX = "Metadata/Effects/Spells/monsters_effects/Act4_FOUR/Tavakai/"
local OVERLORD_BOLTS = { rock_attack_01 = 0.25, rock_attack_02 = 0.445, snake_attack_01 = 0.66, snake_attack_02 = 0.441 }

CustomPatterns_Bosses:add(OVERLORD .. "TwilightOrderExcavationOverlord.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	local id, location, rotation, position = boss:getActorId(), boss:getLocation(), boss:getRotation(), animation.position
	local bolt = OVERLORD_BOLTS[animation.name]

	if bolt ~= nil and position >= bolt then
		query.addBox(true, id, 100, location, location + Vector3(0, -200, 0):getRotatedZ(rotation), 20)
	end

	if animation.name == "retreat_combo_01" then
		query.addBox(position >= 1.27, id, 100, location, location + Vector3(0, -80, 0):getRotatedZ(rotation), 40)
	end

	if animation.name == "lightning_warp_01" and boss:getCurrentAction() ~= nil then
		query.addPolygon(true, id, 100, PolygonsXY.Pill(location, location + Vector3(0, -60, 0):getRotatedZ(rotation), 10, 20))
	end

	if animation.name == "lightning_snake_barrage_01" then
		if position >= 2.752 and position <= 4.169 or position >= 6.179 and position <= 7.596 or position >= 9.592 then
			query.addBox(true, id, 100, location, location + Vector3(0, -200, 0):getRotatedZ(rotation), 40)
		else
			query.addPolygon(false, id, 100, PolygonsXY.Cone(location, location + Vector3(0, -80, 0):getRotatedZ(rotation), 180, 20))
		end
	end
end)
duplicate(OVERLORD .. "TwilightOrderExcavationOverlord.ao", OVERLORD .. "TwilightOrderOverlordMAP.ao")

local function blast(first, last, radius)
	return function(effect, query)
		local animation = effect:getCurrentAnimation()

		if animation ~= nil and animation.position >= first and animation.position <= last then
			query.addCircle(false, effect:getActorId(), 100, effect:getLocation(), radius)
		end
	end
end

CustomPatterns_Bosses:add(OVERLORD_FX .. "maze_donut_blast.ao", blast(5, math.huge, 80))
CustomPatterns_Bosses:add(OVERLORD_FX .. "maze_detonation_blast.ao", blast(0, 5, 80))
CustomPatterns_Bosses:add(OVERLORD_FX .. "maze_detonation_blast_rect.ao", blast(0, 5, 170))
CustomPatterns_Bosses:add(OVERLORD_FX .. "rock_controller.ao", function(rock, query)
	if rock:getCurrentAnimationName() ~= "" then
		query.addCircle(true, rock:getActorId(), 100, rock:getLocation(), 25)
	end
end)
CustomPatterns_Bosses:add(OVERLORD_FX .. "rock_storm_lightning_rod.ao", function(rod, query)
	if rod:getCurrentAnimationName() == "Detonate" then
		query.addCircle(true, rod:getActorId(), 100, rod:getLocation(), 25)
	end
end)

local function tavakai(form)
	return function(boss, query)
		local animation = boss:getCurrentAnimation()

		if animation == nil then
			return
		end

		local id, location, rotation, name, position = boss:getActorId(), boss:getLocation(), boss:getRotation(), animation.name, animation.position
		local action = boss:getCurrentAction()
		local landing = action and action:getDestinationLocation()

		if name == "leap_slam_01" and (form ~= 2 or position >= 0.797) and (landing ~= nil or form == 3) then
			query.addCircle(true, id, 100, landing or location, form == 3 and 30 or 20)
		end

		if form == 1 and name == "hook_combo_slam_cleave_01" then
			query.addCircle(true, id, 100, location, 30)
		end

		if form == 3 and name == "inject_synthol_01" and (position >= 4.312 and position <= 4.937 or position >= 5.342 and position <= 5.901 or position >= 6.329 and position <= 6.836) then
			query.addPolygon(true, id, 100, PolygonsXY.Cone(location, location + Vector3(0, -200, 0):getRotatedZ(rotation), 60, 20))
		end

		if name == "slam_combo_01" then
			query.addCircle(true, id, 100, location, 60)
		end

		if name == "warcry_01" then
			query.addCircle(true, id, 100, location, 80)
		end

		if name == "unhinged_01" then
			query.addPolygon(true, id, 100, PolygonsXY.Pill(location, location + Vector3(0, -20, 0):getRotatedZ(rotation), 20, 20))
		end

		if name == "rolling_slam_combo_01" then
			query.addPolygon(true, id, 100, PolygonsXY.Pill(location, location + Vector3(0, -20, 0):getRotatedZ(rotation), 25, 20))
		end

		if name == "jade_sunder_01" and position >= 1.647 then
			query.addPolygon(true, id, 100, PolygonsXY.Cone(location, location + Vector3(0, -100, 0):getRotatedZ(rotation), 60, 20))
		end
	end
end

for form = 1, 3 do
	CustomPatterns_Bosses:add(CHIEF .. "T" .. form .. ".ao", tavakai(form))
end

CustomPatterns_Bosses:add(CHIEF_FX .. "spiral_spike.ao", function(spike, query)
	local name = spike:getCurrentAnimationName()

	if name == "idle_peaking" or name == "peaking_to_up" then
		query.addCircle(true, spike:getActorId(), 100, spike:getLocation(), 10)
	end
end)
CustomPatterns_Bosses:add(CHIEF_FX .. "unearth_mine.ao", function(mine, query)
	if mine:getCurrentAnimationName() ~= "" then
		query.addCircle(true, mine:getActorId(), 100, mine:getLocation(), 25)
	end
end)
CustomPatterns_Bosses:add(CHIEF_FX .. "mine_spike.ao", function(mine, query)
	local name = mine:getCurrentAnimationName()

	if name ~= "" then
		query.addCircle(true, mine:getActorId(), 100, mine:getLocation(), name == "explode" and 20 or name == "charge_infused" and 15 or 12)
	end
end)
CustomPatterns_Bosses:add(CHIEF_FX .. "ocean_skyfall.ao", function(ocean, query)
	query.addCircle(true, ocean:getActorId(), 100, ocean:getLocation(), 10)
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Doryani/TrueDoryani/TrueDoryani.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "epic_slam_01" then
		query.addCircle(true, boss:getActorId(), 100, boss:getLocation(), 60)
	end

	local action = boss:getCurrentAction()
	local skill = action and action:getSkill()
	local gepl = skill and skill:getGrantedEffectsPerLevel()
	local ge = gepl and gepl:getGrantedEffect()
	local geId = ge and ge:getId()

	if geId == "GSDoryaniHumanBossBeamBlast" then
		local location = boss:getLocation()
		local refract = location + Vector3(0, -25, 0):getRotatedZ(boss:getRotation())

		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(refract - Vector3(0, -10, 0):getRotatedZ(boss:getRotation()), refract + Vector3(0, -60, 0):getRotatedZ(boss:getRotation()), 120, 20))
		query.addPolygon(true, boss:getActorId() + 1000000, 100, PolygonsXY.Pill(location, refract, 10, 20))
	end
end)
local LAST_STAND_HEALTH = 10
local LAST_STAND_MS = 11500
local last_stand = { id = nil, at = 0, name = nil }

local function falling_mech(mech, animation, query)
	if mech:isAttackable() or mech:getHealthPercent() > LAST_STAND_HEALTH then
		if last_stand.id == mech:getActorId() then last_stand.id = nil end
		return false
	end
	local now = core.get_update_time()
	if last_stand.id ~= mech:getActorId() then last_stand = { id = mech:getActorId(), at = now, name = nil } end
	local name = animation and animation.name or "none"
	if last_stand.name ~= name and not Shim.asking then
		last_stand.name = name
		core.log(string.format("Bot: the machine is beaten and about to explode: %s after %.1f s", name, (now - last_stand.at) / 1000))
	end
	if now - last_stand.at > LAST_STAND_MS then return false end
	query.addCircle(false, mech:getActorId() + 2000000, 100, mech:getLocation(), 70)
	return true
end

CustomPatterns_Bosses:add("Metadata/Monsters/DoryaniMechSuit/CrabMech.ao", function(mech, query)
	local animation = mech:getCurrentAnimation()
	falling_mech(mech, animation, query)

	if animation == nil then
		return
	end

	if animation.name == "body_slam_01" then
		query.addCircle(true, mech:getActorId(), 100, mech:getLocation() + Vector3(0, -38.998799999999996, 0):getRotatedZ(mech:getRotation()), 40)
	end

	if animation.name == "combo_01" then
		query.addCircle(true, mech:getActorId(), 100, mech:getLocation() + Vector3(0, -27.599999999999998, 0):getRotatedZ(mech:getRotation()), 60)
	end

	if animation.name == "slam_01" then
		query.addPolygon(animation.position >= 1.46, mech:getActorId(), 100, PolygonsXY.Pill(mech:getLocation(), mech:getLocation() + (Vector3(60, -500, 0) / 10.869565217391305):getRotatedZ(mech:getRotation()), 35, 12))
	end

	if animation.name == "slam_02" then
		query.addCircle(true, mech:getActorId(), 100, mech:getLocation() + (Vector3(-153, -270, 0) / 10.869565217391305):getRotatedZ(mech:getRotation()), 70)
	end

	if animation.name == "floating_explode_mech_01" then
		local high = animation.position >= 2 and animation.position <= 2.45 or animation.position >= 9.8

		query.addCircle(high, mech:getActorId(), 100, mech:getLocation(), 70)
	end

	if animation.name == "crab_claw_laser_01" or animation.name == "crab_claw_laser_epic_01" then
		query.addBox(true, mech:getActorId(), 100, mech:getLocation(), mech:getLocation() + Vector3(0, -200, 0):getRotatedZ(mech:getRotation()), 80)
	end

	if animation.name == "crab_claw_laser_left_01" then
		query.addBox(true, mech:getActorId(), 100, mech:getLocation(), mech:getLocation() + Vector3(200, 0, 0):getRotatedZ(mech:getRotation()), 80)
	end

	if animation.name == "brazier_flamethrower_01" then
		query.addPolygon(true, mech:getActorId(), 100, PolygonsXY.Cone(mech:getLocation(), mech:getLocation() + Vector3(0, -200, 0):getRotatedZ(mech:getRotation()), 120, 12))
	end

	if animation.name == "brazier_flamethrower_right_01" then
		query.addPolygon(true, mech:getActorId(), 100, PolygonsXY.Cone(mech:getLocation(), mech:getLocation() + Vector3(0, -200, 0):getRotatedZ(mech:getRotation() - math.rad(90)), 120, 12))
	end

	if animation.name == "brazier_flamethrower_epic_01" then
		query.addPolygon(true, mech:getActorId(), 100, PolygonsXY.Cone(mech:getLocation() - Vector3(0, -20, 0):getRotatedZ(mech:getRotation()), mech:getLocation() + Vector3(0, -200, 0):getRotatedZ(mech:getRotation() + math.rad(45)), 270, 12))
	end

	if animation.name == "disco_lasers_01" then
		local t1 = 2.25651
		local t2 = 5.33177
		local dt = math.min(t2 - t1, math.max(0, animation.position - t1))
		local r = 360 * (dt / (t2 - t1))

		query.addPolygon(true, mech:getActorId(), 100, PolygonsXY.Cone(mech:getLocation(), mech:getLocation() + Vector3(0, 200, 0):getRotatedZ(mech:getRotation() - math.rad(r + 45)), 270, 12))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act3_FOUR/Doryani/refract_cone.ao", function(cone, query)
	query.addPolygon(true, cone:getActorId(), 100, PolygonsXY.Cone(cone:getLocation() - Vector3(0, -10, 0):getRotatedZ(cone:getRotation()), cone:getLocation() + Vector3(0, -60, 0):getRotatedZ(cone:getRotation()), 120, 12))

	for _, boss in pairs(Infinity.PoE2.getActorsByAnimatedMetaPath("Metadata/Monsters/Doryani/TrueDoryani/TrueDoryani.ao")) do
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), cone:getLocation(), 10, 12))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act3_FOUR/Doryani/laser_blast.ao", function(laser, query)
	local animation = laser:getCurrentAnimation()

	if animation ~= nil and animation.name == "animate" then
		local offset = (animation.position - 1) / 0.8

		if offset >= 0 and offset <= 1 then
			local remaining = 30 * (1 - offset)

			query.addPolygon(true, laser:getActorId(), 100, PolygonsXY.ConeMinWidth(laser:getLocation(), laser:getLocation() + Vector3(0, -200, 0):getRotatedZ(laser:getRotation() + math.rad(remaining / 2)), remaining + 20, 20, 10))
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Terrain/Jungle/Sanctum/DoryaniMechanism.ao", function(mechanism, query)
	local animation = mechanism:getCurrentAnimation()

	if animation ~= nil and animation.name ~= "deactivate" and animation.name ~= "" then
		query.addCircle(true, mechanism:getActorId(), 100, mechanism:getLocation(), 40)
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act3_FOUR/Doryani/flameblast_charge.ao", function(blast, query)
	query.addCircle(true, blast:getActorId(), 100, blast:getLocation(), 45)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act3_FOUR/Doryani/flameblast_ranged_charge.ao", function(blast, query)
	query.addCircle(true, blast:getActorId(), 100, blast:getLocation(), 45)
end)
CustomPatterns_Bosses:add("Metadata/Monsters/DoryaniMechSuit/attachments/CrabMechLegs.ao", function(railgun, query)
	local action = railgun:getCurrentAction()
	local animation = railgun:getCurrentAnimation()

	if action ~= nil and animation ~= nil and animation.name == "orbital_laser_fire" then
		local high = animation.position >= 2.8 and animation.position <= 3.5

		query.addCircle(high, railgun:getActorId(), 100, action:getDestinationLocation(), 20)
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act3_FOUR/Doryani/fire_skybeam.ao", function(skybeam, query)
	query.addCircle(true, skybeam:getActorId(), 100, skybeam:getLocation(), 20)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act3_FOUR/Doryani/lightningstorm_trackingbolt.ao", function(lightning, query)
	query.addCircle(true, lightning:getActorId(), 100, lightning:getLocation(), 10)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act3_FOUR/Doryani/solar_orb.ao", function(orb, query)
	if orb:getCurrentAnimationName() == "flameblast_ranged" then
		query.addCircle(true, orb:getActorId(), 100, orb:getLocation(), 30)
	else
		query.addCircle(false, orb:getActorId(), 100, orb:getLocation(), 20)
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act3_FOUR/Doryani/greater_fireball_proj.ao", function(fireball, query)
	query.addBox(true, fireball:getActorId(), 100, fireball:getLocation(), fireball:getLocation() + Vector3(0, -200, 0):getRotatedZ(fireball:getRotation()), 20)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act3_FOUR/Doryani/lightning_cage_proj.ao", function(proj, query)
	query.addPolygon(true, proj:getActorId(), 100, PolygonsXY.Pill(proj:getLocation(), proj:getLocation() + Vector3(0, -20, 0):getRotatedZ(proj:getRotation()), 5, 12))
end)
CustomPatterns_Bosses:add("Metadata/Terrain/Gallows/Act3/3_17/Objects/ArenaCrystal", function(crystal, query)
	if crystal:getStateValueMap().light == 1 and crystal:getCurrentAnimationName():find("idle_wall") == nil then
		local radius = crystal:getCurrentAnimationName() == "activate_loop" and 35 or 15

		query.addCircle(true, crystal:getActorId(), 100, crystal:getLocation(), radius)
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act3_FOUR/Doryani/bloodgem_mine.ao", function(mine, query)
	local animation = mine:getCurrentAnimation()

	if animation ~= nil and animation.name == "activate" and animation.position <= 2 then
		query.addCircle(true, mine:getActorId(), 100, mine:getLocation(), 10)
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Bird2/MutantBird2.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if (animation.name == "vomit_01" or animation.name == "vomit_02") and animation.position >= 1.457 then
		local location = boss:getLocation()

		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(location, location + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 120, 20))
	end

	if animation.name == "peck_01" then
		local action = boss:getCurrentAction()
		local actionDestination = action and action:getDestinationLocation()

		if actionDestination ~= nil then
			query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(actionDestination, 40, 20))
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Pirates/CaptainRoth.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "slam_01" then
		query.addPolygon(animation.position >= 0.775, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -40, 0):getRotatedZ(boss:getRotation()), 30, 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Pirates/ghostcannon.ao", function(cannon, query)
	local animation = cannon:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "buildfire_01" or animation.name == "buildfire_02" or animation.name == "buildfire_03" then
		query.addPolygon(animation.position >= 1.692, cannon:getActorId(), 100, PolygonsXY.Rectangle(cannon:getLocation(), cannon:getLocation() + Vector3(0, -80, 0):getRotatedZ(cannon:getRotation()), 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/FallenYamaTheWhite/FallenYamaTheWhite.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "staff_swipe_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -70, 0):getRotatedZ(boss:getRotation()), 180, 20))
	end

	if animation.name == "totems_end_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(boss:getLocation(), 30, 20))
	end

	local action = boss:getCurrentAction()

	if action ~= nil and (animation.name == "totems_end_ground_01" or animation.name == "totems_end_ground_02") and animation.position >= 1.45 then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(action:getDestinationLocation(), 30, 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/PrisonerMonsterBoss/PrisonerMonsterBoss.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "ice_punch_01" then
		query.addBox(animation.position >= 1.36, boss:getActorId(), 100, boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 25)
	end

	if animation.name == "spear_throw_01" then
		query.addBox(animation.position >= 0.754, boss:getActorId(), 100, boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 25)
	end

	if animation.name == "groundslam_01" then
		query.addPolygon(animation.position >= 1.158, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -10, 0):getRotatedZ(boss:getRotation()), 40, 20))
	end

	if animation.name == "spear_groundslam_01" then
		query.addPolygon(animation.position >= 1.396, boss:getActorId(), 100, PolygonsXY.Pill(boss:getLocation(), boss:getLocation() + Vector3(0, -10, 0):getRotatedZ(boss:getRotation()), 40, 20))
	end

	if animation.name == "leapslam_01" then
		local action = boss:getCurrentAction()

		if action ~= nil then
			query.addCircle(animation.position >= 0.728, boss:getActorId(), 100, action:getDestinationLocation(), 20)
		end
	end

	if animation.name == "spear_leapslam_01" then
		local action = boss:getCurrentAction()

		if action ~= nil then
			query.addCircle(true, boss:getActorId(), 100, action:getDestinationLocation(), 20)
		end
	end

	if animation.name == "spear_charge_cleave_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -60, 0):getRotatedZ(boss:getRotation()), 180, 20))
	end

	if animation.name == "spear_groundslam_charge_01" then
		query.addCircle(true, boss:getActorId(), 100, boss:getLocation(), 50)
	end

	if animation.name == "tendril_attack_01" then
		query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 180, 20))
	end

	if animation.name == "ice_groundpound_01" then
		query.addCircle(true, boss:getActorId(), 100, boss:getLocation(), 40)

		for _, iceCrysal in pairs(Infinity.PoE2.getActorsByAnimatedMetaPath("Metadata/Effects/Spells/monsters_effects/Act4_FOUR/PrisonerMonsterBoss/ice_crystal_01.ao")) do
			query.addCircle(true, iceCrysal:getActorId(), 100, iceCrysal:getLocation(), 12)
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/PrisonerMonsterBoss/PrisonerBossIceWall.ao", function(iceWall, query)
	query.addCircle(true, iceWall:getActorId(), 100, iceWall:getLocation(), 15)
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Pirates/CaptainSandstorm.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "slam_01" then
		local location = actor:getLocation()

		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(location, location + Vector3(0, -60, 0):getRotatedZ(actor:getRotation()), 30))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act4_FOUR/CaptainRoth/Sand/sand_arm.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "attack_02" then
		local location = actor:getLocation()

		query.addPolygon(animation.position >= 1.306, actor:getActorId(), 100, PolygonsXY.Pill(location, location + Vector3(0, -40, 0):getRotatedZ(actor:getRotation()), 15, 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act4_FOUR/CaptainRoth/Sand/sandmortar_proj.ao", function(actor, query)
	query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Pill(actor:getLocation(), actor:getDestination(), 10, 20))
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act4_FOUR/CaptainRoth/Sand/sand_tornado.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 25)
end)
local BLACK_PRINCE_DASHES = { dash_01 = 0.798, dash_02 = 0.783, chrono_dash_01 = 0.812, chrono_dash_02 = 0.826 }

CustomPatterns_Bosses:add("Metadata/Monsters/FaridunOlroth/FaridunBlackPrince.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	local dash = BLACK_PRINCE_DASHES[animation.name]
	local action = dash ~= nil and animation.position >= dash and actor:getCurrentAction() or nil

	if action ~= nil then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Pill(actor:getLocation(), action:getDestinationLocation(), 20, 20))
	end

	if animation.name == "slam_rupture_01" and animation.position >= 1.059 then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -150, 0):getRotatedZ(actor:getRotation()), 20))
	end

	if animation.name == "slam_rupture_03" and animation.position >= 3.4499999999999997 then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -150, 0):getRotatedZ(actor:getRotation()), 20))
	end

	if animation.name ~= "clone_strike_ultimate_01" or animation.position >= 7.2 then
	elseif animation.position >= 5.688 then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -150, 0):getRotatedZ(actor:getRotation()), 30))
	elseif animation.position >= 4.527 then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Pill(actor:getLocation(), actor:getLocation() + Vector3(0, -20, 0):getRotatedZ(actor:getRotation()), 20, 20))
	else
		query.addPolygon(false, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 60, 20))
	end

	if (animation.name == "triple_lacerate_01" or animation.name == "empowered_triple_lacerate_01") and animation.position >= 0.912 then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -150, 0):getRotatedZ(actor:getRotation()), 20))
	end

	if animation.name == "chrono_leap_slam_end_01" or animation.name == "chrono_leap_slam_loop_01" then
		query.addPolygon(animation.name == "chrono_leap_slam_end_01", actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 25))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act_Interlude/FaridunOlroth/domain_expansion.ao", function(actor, query)
	query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 60, 20))
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act_Interlude/FaridunOlroth/sword_spin.ao", function(actor, query)
	query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getDestination(), 20))
end)
CustomPatterns_Bosses:add("Metadata/Monsters/LeagueExpedition/ReaperBoss/EzomyteReaperBoss.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "dash_01" then
		query.addPolygon(animation.position >= 0.308, actor:getActorId(), 100, PolygonsXY.Pill(actor:getLocation(), actor:getLocation() + Vector3(0, -60, 0):getRotatedZ(actor:getRotation()), 30, 20))
	end

	if animation.name == "dualstrike_01" then
		for i, offset in ipairs({
			Vector3(0, -100, 0),
			Vector3(-100, -100, 0),
			Vector3(100, 0, 0),
			Vector3(100, -100, 0),
			Vector3(-100, 0, 0)
		}) do
			query.addPolygon(animation.position >= 0.25, actor:getActorId() + 100000 * i, 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + offset:getRotatedZ(actor:getRotation()), 20))
		end
	end
end)
duplicate("Metadata/Monsters/VaalMonsters/ViperNapuatzi/ViperNapuatzi.ao", "Metadata/Monsters/VaalMonsters/ViperNapuatzi/ViperNapuatziAzmeri.ao")
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Act_Interlude/AzmerianViper/mini_tornado.ao", function(actor, query)
	query.addPolygon(false, actor:getActorId(), 100, PolygonsXY.Pill(actor:getLocation(), actor:getLocation() + Vector3(0, -30, 0):getRotatedZ(actor:getRotation()), 15, 10))
end)
CustomPatterns_Bosses:add("Metadata/Monsters/ChaosGodOwlBoss/IceOwl/IceOwlBoss.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	local action = actor:getCurrentAction()

	if animation.name == "dash_up_01" and action ~= nil then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(action:getDestinationLocation(), 30, 20))
	end

	if animation.name == "dash_kick_combo_01" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -150, 0):getRotatedZ(actor:getRotation()), 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/ChaosGodOwlBoss/IceOwl/objects/SnowballBase.ao", function(actor, query)
	query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation(), 15, 20))
end)
duplicate("Metadata/Monsters/Quadrilla/QuadrillaW.ao", "Metadata/Monsters/Quadrilla/IcyQuadrilla/IcyQuadrillaBoss.ao")
duplicate("Metadata/Monsters/BlackJawSuperunique/BlackJawSuperunique.ao", "Metadata/Monsters/BlackJawSuperunique/BlackjawLightning/BlackJawLightningSuperunique.ao")
CustomPatterns_Bosses:add("Metadata/Monsters/VaalMonsters/Living/BloodPriests/BloodPriestFemale.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	local action = actor:getCurrentAction()

	if animation.name == "claw_whirling_blades_01" and animation.position >= 0.3 and action ~= nil then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Pill(actor:getLocation(), action:getDestinationLocation(), 20, 20))
	end

	if animation.name == "claw_flurry_move_02" and animation.position >= 5 then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Circle(actor:getLocation() + Vector3(0, -14.536, 0):getRotatedZ(actor:getRotation()), 40, 20))
	end

	if animation.name == "claw_combo_01" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Cone(actor:getLocation(), actor:getLocation() + Vector3(0, -80, 0):getRotatedZ(actor:getRotation()), 90, 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/VaalMonsters/Living/BloodPriests/BloodPriestMale.ao", function(actor, query)
	return
end)
CustomPatterns_Bosses:add("Metadata/Monsters/SaltGolem/SaltGolemRattlecage.ao", function(actor, query)
	if actor:getParent() ~= nil then
		return
	end

	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "boss_inert_activate_01" then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 60)
	end

	if animation.name == "groundslam_01" then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 30)
	end

	if animation.name == "groundslam_02" then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 30)
	end

	if animation.name == "barrage_01" then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 30)
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/League_Sanctum/Rattlecage/volcanoMortar_AoE.ao", function(actor, query)
	query.addCircle(false, actor:getActorId(), 100, actor:getLocation(), 30)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/League_Sanctum/Rattlecage/fissure_erupt_01.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 20)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/League_Sanctum/Rattlecage/rockfall.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 15)
end)
CustomPatterns_Bosses:add("Metadata/Monsters/MarakethSanctumTrial/Boss/Sentinels/SentinelUnarmedBoss.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "fist_slam_01" then
		query.addPolygon(animation.position >= 0.813, actor:getActorId(), 100, PolygonsXY.Pill(actor:getLocation(), actor:getLocation() + Vector3(0, -100, 0):getRotatedZ(actor:getRotation()), 20, 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/MarakethSanctumTrial/Boss/Sentinels/SentinelMaceBoss.ao", function(actor, query)
	return
end)
duplicate("Metadata/Monsters/SwollenMiller/SwollenMiller.ao", "Metadata/Monsters/SwollenMiller/SwollenMillerMAP.ao")
duplicate("Metadata/Monsters/FaridunOlroth/FaridunBlackPrince.ao", "Metadata/Monsters/FaridunOlroth/FaridunOlrothMAP.ao")
CustomPatterns_Bosses:add("Metadata/Monsters/LeagueExpeditionNew/Olroth/Olroth.ao", function(actor, query)
	for _, laser in pairs(Infinity.PoE2.getActorsByAnimatedMetaPath("Metadata/Monsters/InvisibleFire/InvisibleFire.ao")) do
		query.addPolygon(true, laser:getActorId(), 100, PolygonsXY.Circle(laser:getLocation(), 20, 20))
	end

	local animation = actor:getCurrentAnimation()

	if animation ~= nil then
		if animation.name == "dash_01" or animation.name == "dash_02" then
			query.addPolygon(animation.position >= 0.6, actor:getActorId(), 100, PolygonsXY.Pill(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 20, 20))
		end

		if animation.name == "groundslam_01" then
			query.addPolygon(animation.position >= 0.653, actor:getActorId(), 100, PolygonsXY.Pill(actor:getLocation(), actor:getLocation() + Vector3(0, -20, 0):getRotatedZ(actor:getRotation()), 40, 20))
		end

		if animation.name == "sword_throw_01" then
			query.addPolygon(animation.position >= 0.848, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 20))
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/LeagueExpeditionNew/Vorana/Vorana.ao", function(boss, query)
	if not boss:isAttackable() then
		return
	end

	local states = boss:getStateValueMap()

	if states.first_aggro == 0 then
		return
	end

	for _, center in pairs(Infinity.PoE2.getActorsByMetaPath("Metadata/MiscellaneousObjects/ArenaMiddle")) do
		query.addPolygon(false, center:getActorId(), 100, PolygonsXY.Donut(center:getLocation(), 70, 120, 36))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/CyclopsSpiderBoss/CyclopsSpiderBoss.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "floating_idle_01" then
		return
	end

	if animation.name == "eye_beam_big_1" then
		local action = boss:getCurrentAction()
		local destination = action and action:getDestinationLocation()

		if destination ~= nil then
			query.addBox(true, boss:getActorId(), 100, boss:getLocation(), destination, 10)
			query.addCircle(true, boss:getActorId() + 1000000, 100, destination, 20)
		end
	end
end)
duplicate("Metadata/Monsters/Quadrilla/QuadrillaW.ao", "Metadata/Monsters/LeagueIncursionNew/MiniBosses/SoulCoreQuadrillaBoss/SoulCoreQuadrilla.ao")
CustomPatterns_Bosses:add("Metadata/Monsters/MarakethSanctumTrial/Boss/Shakari/ShakariRemake.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "tail_epic_end_01" then
		local action = actor:getCurrentAction()

		if action ~= nil then
			query.addCircle(true, actor:getActorId(), 100, action:getDestinationLocation(), 40)
		end
	end

	if animation.name == "burrow_leap_01" then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 30)
	end

	if animation.name == "attack_03" then
		query.addPolygon(animation.position >= 0.8, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -60, 0):getRotatedZ(actor:getRotation()), 40))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/AtlasBosses/DemonClawBoss/DemonClawBoss.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "emerge_01" then
		query.addPolygon(animation.position >= 8.976552963256836, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -300, 0):getRotatedZ(actor:getRotation()), 25))
	end

	if animation.name == "flame_vortex_beam_01" then
		query.addPolygon(animation.position >= 1.3909462690353394, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -300, 0):getRotatedZ(actor:getRotation()), 25))
	end

	if animation.name == "phase_two_beam_01" then
		query.addPolygon(animation.position >= 2.449488878250122, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -300, 0):getRotatedZ(actor:getRotation()), 50))
	end

	if animation.name == "ranged_01" and animation.position < 1.2473163604736328 then
		query.addPolygon(false, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 15))
	end

	if animation.name == "chasm_special_01" then
		if animation.position < 1.7300000190734863 then
			query.addPolygon(animation.position >= 1.6660000085830688, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 25))
		elseif animation.position >= 2.1333000659942627 and animation.position < 3.623300313949585 then
			query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 25))
		elseif animation.position >= 5.0102314949035645 and animation.position < 6.032949924468994 then
			query.addCircle(animation.position >= 5.832949924468994, actor:getActorId(), 100, actor:getLocation(), 40)
		end
	end

	if animation.name == "chasm_special_end_short_01" and animation.position < 0.9805099964141846 then
		local action = actor:getCurrentAction()

		if action ~= nil then
			query.addCircle(animation.position >= 0.819980800151825, actor:getActorId(), 100, action:getDestinationLocation(), 60)
		end
	end

	if animation.name == "chasm_special_end_medium_01" and animation.position < 1.0026899576187134 then
		local action = actor:getCurrentAction()

		if action ~= nil then
			query.addCircle(animation.position >= 0.8263819217681885, actor:getActorId(), 100, action:getDestinationLocation(), 60)
		end
	end

	if animation.name == "chasm_special_end_long_01" and animation.position < 1.0267575979232788 then
		local action = actor:getCurrentAction()

		if action ~= nil then
			query.addCircle(animation.position >= 0.8232415318489075, actor:getActorId(), 100, action:getDestinationLocation(), 60)
		end
	end

	if animation.name == "fly_slam_01" then
		local t = 0.8948438763618469

		if t > animation.position then
			local action = actor:getCurrentAction()

			if action ~= nil then
				query.addCircle(animation.position >= t - 0.2, actor:getActorId(), 100, action:getDestinationLocation(), 40)
			end
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/AtlasofWorldsBosses/BreachClawBoss/flame_seed.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	local inner = 25 + 10 * math.max(0, 4.22408 - animation.position)

	query.addPolygon(animation.position >= 4.22408, actor:getActorId(), 100, PolygonsXY.Donut(actor:getLocation(), inner, 400, 20))
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/AtlasofWorldsBosses/BreachClawBoss/flame_seed_multi.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "drop" and animation.position >= 4.5 then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Donut(actor:getLocation(), 25, 400, 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/AtlasBosses/ArbiterOfDivinityBoss/ArbiterOfDivinityBoss.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "arbiter_emerge_cine_02_emerge_subsequent" then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 30)
	end

	if animation.name == "spear_throw_01" then
		if animation.position < 1.9301798343658447 then
			local action = actor:getCurrentAction()

			if action ~= nil then
				query.addCircle(animation.position >= 1.2447073459625244, actor:getActorId(), 100, action:getDestinationLocation(), 40)
			end
		elseif animation.position < 4.266666889190674 then
			query.addPolygon(animation.position >= 3.69705867767334, actor:getActorId(), 100, PolygonsXY.Donut(actor:getLocation(), 30, 100, 20))
		elseif animation.position >= 4.702079772949219 then
			query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 45)
		end
	end

	if animation.name == "ascended_spear_throw_01" then
		if animation.position < 1.0666660070419312 then
			local action = actor:getCurrentAction()

			if action ~= nil then
				query.addCircle(animation.position >= 0.8101220726966858, actor:getActorId(), 100, action:getDestinationLocation(), 40)
			end
		elseif animation.position >= 1.5466599941253663 then
			query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 100)
		end
	end

	if animation.name == "swooping_dash_01" then
		if animation.position < 1.7000001668930054 then
			query.addPolygon(animation.position >= 1.2666666507720947, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 30))
		elseif animation.position <= 2.735051155090332 then
			query.addCircle(animation.position >= 2.585850238800049, actor:getActorId(), 100, actor:getLocation() + ((Vector3(80.25862884521484, 268.4730224609375, 0) + Vector3(-3.194999933242798, 230.30999755859375, 0) * 0.6838454954450196) * 0.092):getRotatedZ(actor:getRotation()), 60)
		end
	end

	if animation.name == "spellcast_01" then
		query.addPolygon(animation.position >= 0.6558938503265381 and animation.position < 1.0057870149612427 or animation.position >= 1.2078502655029297 and animation.position < 1.5601816177368164 or animation.position >= 2.0953553199768065 and animation.position < 2.8718910217285156, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 25))
	end

	if animation.name == "ascended_spellcast_01" then
		if animation.position < 1.7520099878311157 then
			query.addPolygon(animation.position >= 1.3437031984329224, actor:getActorId(), 100, PolygonsXY.Cone(actor:getLocation(), actor:getLocation() + Vector3(0, -40, 0):getRotatedZ(actor:getRotation()), 180, 20))
		else
			query.addPolygon(animation.position >= 1.8999999046325684, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 30))
		end
	end

	if animation.name == "extended_spear_combo_01" then
		if animation.position < 1.9816604852676392 then
			query.addPolygon(animation.position >= 1.7426503896713257, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 60))
		elseif animation.position >= 3.6036407947540283 and animation.position < 4.666666507720947 then
			local action = actor:getCurrentAction()

			if action ~= nil then
				query.addCircle(animation.position >= 4.303560733795166, actor:getActorId(), 100, actor:getLocation() + (Vector3(19.150999069213867, -471.00799560546875, 0) * 0.092):getRotatedZ(actor:getRotation()), 60)
			end
		elseif animation.position >= 9.023385047912598 and animation.position < 9.96750545501709 then
			local action = actor:getCurrentAction()

			if action ~= nil then
				local location = actor:getLocation()

				query.addPolygon(animation.position >= 9.76750545501709, actor:getActorId(), 100, PolygonsXY.Rectangle(location, location + location:getDirectionVector(action:getDestinationLocation()) * 200, 30))
			end
		elseif animation.position >= 10.475500106811523 then
			query.addCircle(animation.position >= 11.132273864746093, actor:getActorId(), 100, actor:getLocation() + (Vector3(-20.905399322509766, -501.6883850097656, 0) * 0.092):getRotatedZ(actor:getRotation()), 50)
		end
	end

	if animation.name ~= "ascended_spear_combo_01" or animation.position < 3.7453081607818604 then
	elseif animation.position < 4.779905319213867 then
		query.addPolygon(animation.position >= 4.130201816558838, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 30))
	elseif animation.position < 6.1660003662109375 then
		query.addCircle(animation.position >= 5.538625240325928, actor:getActorId(), 100, actor:getLocation(), 40)
	end

	if animation.name == "soul_release_01" then
		query.addPolygon(animation.position >= 2.4809999465942383, actor:getActorId(), 100, PolygonsXY.Cone(actor:getLocation(), actor:getLocation() + Vector3(0, -150, 0):getRotatedZ(actor:getRotation()), 150, 20))
	end

	if animation.name == "triangulate_end_01" and animation.position >= 2.06170392036438 then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -150, 0):getRotatedZ(actor:getRotation()), 200))
	end

	if actor:isAlive() then
		for _, bolt in pairs(Infinity.PoE2.getActorsByAnimatedMetaPath("Metadata/Effects/Spells/monsters_effects/AtlasofWorldsBosses/Arbiter_of_Divinity/stormcall_marker.ao")) do
			query.addCircle(false, bolt:getActorId(), 100, bolt:getLocation(), 15)
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/AtlasofWorldsBosses/Arbiter_of_Divinity/degen.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 50)
end)
CustomPatterns_Bosses:add("Metadata/Monsters/AtlasBosses/ArbiterOfDivinityBoss/ArbiterOfDivinityBoss_BoltClone.ao", function(actor, query)
	query.addCircle(false, actor:getActorId(), 100, actor:getLocation(), 40)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/AtlasofWorldsBosses/Arbiter_of_Divinity/volatile_debris.ao", function(actor, query)
	query.addCircle(actor:getCurrentAnimationName() == "explode", actor:getActorId(), 100, actor:getLocation(), 30)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/AtlasofWorldsBosses/Arbiter_of_Divinity/totem_spawner.ao", function(actor, query)
	query.addCircle(false, actor:getActorId(), 100, actor:getLocation(), 30)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/AtlasofWorldsBosses/Arbiter_of_Divinity/tele_marker.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 30)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/AtlasofWorldsBosses/Arbiter_of_Divinity/tele_surgedown.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 60)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/AtlasofWorldsBosses/Arbiter_of_Divinity/basic_proj.ao", function(actor, query)
	query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Pill(actor:getLocation(), actor:getLocation() + Vector3(0, -20, 0):getRotatedZ(actor:getRotation()), 15, 12))
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/AtlasofWorldsBosses/Arbiter_of_Divinity/stormcall_bolt.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 15)
end)
CustomPatterns_Bosses:add("Metadata/Monsters/AtlasBosses/ArbiterOfDivinityBoss/ArbiterOfDivinityTriangulateClone.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "triangulate_clone_01" then
		query.addPolygon(animation.position >= 1.2673343896865845, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 30))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/PrecursorReactorGuardians/CorruptionProcessors/PrecursorCorruptionProcessor2.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "boss_charged_rectangle_attack_01" then
		query.addPolygon(animation.position >= 1.9000000000000001, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -100, 0):getRotatedZ(actor:getRotation()), 40))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Endgame_FOUR/Precursor_Corruption_Processor_02/cascade_degen.ao", function(actor, query)
	query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation() - Vector3(0, -30, 0):getRotatedZ(actor:getRotation()), actor:getLocation() + Vector3(0, -60, 0):getRotatedZ(actor:getRotation()), 40))
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Endgame_FOUR/Precursor_Corruption_Processor_02/muzzle_blast.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 35)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Endgame_FOUR/Precursor_Corruption_Processor_02/chaos_stormcall_marker.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "once_01" then
		query.addCircle(animation.position >= 0.15, actor:getActorId(), 100, actor:getLocation(), 15)
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Endgame_FOUR/Precursor_Corruption_Processor_02/chaos_stormcall_degen.ao", function(actor, query)
	query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 15)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Endgame_FOUR/Precursor_Corruption_Processor_02/expanding_nova.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "animate" then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 80)
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/LeagueAbyss/Blackblood/DoomBoss/DoomBoss.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "vomit_01" or animation.name == "vomit_start_01" or animation.name == "vomit_end_01" or animation.name == "vomit_complete_01" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Cone(actor:getLocation(), actor:getLocation() + Vector3(0, -80, 0):getRotatedZ(actor:getRotation()), 90, 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Pet/CurrencyOrbCompainion/ChaosOrb.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -60, 0):getRotatedZ(actor:getRotation()), 30))
end)
CustomPatterns_Bosses:add("Metadata/Monsters/LeagueAbyss/LichBoss/LichBoss.ao", function(actor, query)
	if actor:getParent() ~= nil then
		return
	end

	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "teleport_slam_01_01" and animation.position >= 2.1271579265594482 then
		query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 30)
	end

	if animation.name == "eyebeam_blast_01" then
		query.addPolygon(animation.position >= 3.149296998977661, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 30))
	end

	if animation.name == "centipede_barage_01" then
		local width = 40
		local extend = 200
		local transform = animation.position >= 3.6 and -1 or 1

		query.addPolygon(animation.position >= 3 and animation.position < 3.5 or animation.position >= 4, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation() + Vector3(extend / 2 * transform, 200, 0):getRotatedZ(actor:getRotation()), actor:getLocation() + Vector3(extend / 2 * transform, -200, 0):getRotatedZ(actor:getRotation()), width + extend))
	end
end)

local LevelStat = assert(Infinity.PoE2.Files.Stats:getByKey("level")).Id

CustomPatterns_Bosses:add("Metadata/Monsters/DeliriumTangmazu/TangmazuBoss.ao", function(actor, query)
	local level = actor:getStatValue(LevelStat) or 0

	for _, spam in pairs(Infinity.PoE2.getActorsByMetaPath(("Metadata/Monsters/InvisibleFire/MDTangmazuSpammableSpell@%d"):format(level))) do
		query.addPolygon(true, spam:getActorId(), 100, PolygonsXY.Rectangle(spam:getLocation(), spam:getLocation() + Vector3(0, -40, 0):getRotatedZ(spam:getRotation()), 15))
	end

	for _, vomit in pairs(Infinity.PoE2.getActorsByMetaPath(("Metadata/Monsters/InvisibleFire/MDTangmazuSpiteMinionSpell@%d"):format(level))) do
		query.addCircle(true, vomit:getActorId(), 100, vomit:getLocation(), 12)
		query.addPolygon(false, vomit:getActorId(), 100, PolygonsXY.Pill(vomit:getLocation(), vomit:getLocation() + Vector3(0, -20, 0):getRotatedZ(vomit:getRotation()), 12, 20))
	end

	do
		local rages = {}

		for _, rage in pairs(Infinity.PoE2.getActorsByAnimatedMetaPath("Metadata/Monsters/DeliriumTangmazu/Minions/DeliriumMinionRage.ao")) do
			if rage:isCurrentlyLiveObject() then
				table.insert(rages, rage)
			end
		end

		local lasers = {}

		for _, laser in pairs(Infinity.PoE2.getActorsByMetaPath("Metadata/Monsters/DeliriumTangmazu/Objects/TangmazuMinionLaserOffset")) do
			if laser:isCurrentlyLiveObject() then
				table.insert(lasers, laser)
			end
		end

		for i, rage in ipairs(rages) do
			local animation = rage:getCurrentAnimation()

			if animation ~= nil and animation.name == "rage_01" and animation.position < 5.197431564331055 then
				local laser = lasers[i]

				if laser ~= nil then
					local r = rage:getLocation()
					local l = laser:getLocation()

					query.addPolygon(true, laser:getActorId(), 100, PolygonsXY.Pill(r, l + r:getDirectionVector(l) * 20, 10, 20))
				end
			end
		end
	end

	local animation = actor:getCurrentAnimation()

	if animation ~= nil then
		if animation.name == "phase02_emerge_01" then
			query.addCircle(animation.position >= 2.6830849170684816, actor:getActorId(), 100, actor:getLocation(), 70)
		elseif animation.name == "phase02_floating_explosion_01" then
			query.addCircle(false, actor:getActorId(), 100, actor:getLocation(), 60)
		elseif animation.name == "phase02_floating_explosion_end_01" then
			query.addCircle(true, actor:getActorId(), 100, actor:getLocation(), 60)
		elseif animation.name == "fire_spammable_01" or animation.name == "phase02_fire_spammable_01" or animation.name == "spellcast_right_01" or animation.name == "spellcast_left_01" then
			query.addPolygon(false, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 20))
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/storm_call_strike.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation ~= nil and animation.name == "strike" and animation.position < 1.2 then
		query.addCircle(animation.position >= 0.8, actor:getActorId(), 100, actor:getLocation(), 25)
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/frostwall_meteor.ao", function(actor, query)
	query.addCircle(actor:getCurrentAnimationName() == "close", actor:getActorId(), 100, actor:getLocation(), 25)
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/frost_shards_test.ao", function(actor, query)
	query.addCircle(false, actor:getActorId(), 100, actor:getLocation(), 15)
end)
CustomPatterns_Bosses:duplicate("Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/frost_shards_test.ao", "Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/frost_shards_test_02.ao")
CustomPatterns_Bosses:add("Metadata/Monsters/DeliriumTangmazu/Objects/TangmazuMindEntrance.ao", function(actor, query)
	local beam = 4
	local finish = beam + 0.6499999761581421
	local animation = actor:getCurrentAnimation()

	if animation ~= nil and animation.name == "phase02_big_boy_beam_arena_01" and finish > animation.position then
		query.addPolygon(animation.position >= beam - 0.3, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 30))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/DeliriumTangmazu/Minions/DeliriumMinionMalice.ao", function(actor, query)
	return
end)
CustomPatterns_Bosses:add("Metadata/Monsters/DeliriumTangmazu/Minions/DeliriumMinionDisgust.ao", function(actor, query)
	return
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/ms_disgust_tenticle.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	query.addPolygon(animation ~= nil and animation.position >= 0.5599999547004699, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -40, 0):getRotatedZ(actor:getRotation()), 20))
end)
CustomPatterns_Bosses:add("Metadata/Monsters/DeliriumTangmazu/Minions/DeliriumMinionSpite.ao", function(actor, query)
	query.addCircle(false, actor:getActorId(), 100, actor:getLocation(), 30)
end)
CustomPatterns_Bosses:add("Metadata/Monsters/DeliriumTangmazu/Minions/DeliriumMinionRage.ao", function(actor, query)
	query.addCircle(false, actor:getActorId(), 100, actor:getLocation(), 30)
end)
CustomPatterns_Bosses:add("Metadata/Monsters/DeliriumTangmazu/Minions/DeliriumMinionFury.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation ~= nil and animation.name == "cascade_slam_01" then
		query.addPolygon(animation.position >= 1.8001081943511963, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -120, 0):getRotatedZ(actor:getRotation()), 35))
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/FloatingMirror_Obj.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation ~= nil and (animation.name == "charge" or animation.name == "charge_end") then
		query.addPolygon(animation.name == "charge_end", actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 15))
	end
end)
CustomPatterns_Bosses:duplicate("Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/FloatingMirror_Obj.ao", "Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/FloatingMirror_Obj_cold.ao")
CustomPatterns_Bosses:duplicate("Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/FloatingMirror_Obj.ao", "Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/FloatingMirror_Obj_fire.ao")
CustomPatterns_Bosses:duplicate("Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/FloatingMirror_Obj.ao", "Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/FloatingMirror_Obj_lightning.ao")
CustomPatterns_Bosses:duplicate("Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/FloatingMirror_Obj.ao", "Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/FloatingMirror_Obj_chaos.ao")
CustomPatterns_Bosses:duplicate("Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/FloatingMirror_Obj.ao", "Metadata/Effects/Spells/monsters_effects/League_Delirium/Tangmazu/FloatingMirror_Obj_poison.ao")
CustomPatterns_Bosses:add("Metadata/Monsters/BreachBossHandMage/BreachBossHandMage.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation ~= nil and animation.name == "spider_dash_01" then
		query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -100, 0):getRotatedZ(actor:getRotation()), 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/BreachBossFallenKnight/BreachBossFallenKnight.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation ~= nil then
		if animation.name == "shield_stab_01" then
			query.addPolygon(animation.position >= 2, actor:getActorId(), 100, PolygonsXY.Cone(actor:getLocation(), actor:getLocation() + Vector3(0, -100, 0):getRotatedZ(actor:getRotation()), 60, 20))
		elseif animation.name == "slam_01" then
			local action = actor:getCurrentAction()

			if action ~= nil then
				query.addCircle(animation.position >= 1.2575520992279052, actor:getActorId(), 100, action:getDestinationLocation(), 30)
			end
		elseif animation.name == "portal_in_charge_01" or animation.name == "emerge_charge_01" then
			query.addPolygon(true, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -100, 0):getRotatedZ(actor:getRotation()), 20))
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Breach/BreachOverseerBoss/ItThatReturned.ao", function(actor, query)
	if actor:getParent() ~= nil then
		return
	end

	local animation = actor:getCurrentAnimation()

	if animation ~= nil then
		if animation.name == "pistol_flick_01" then
			query.addPolygon(animation.position >= 3, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 30))
		elseif animation.name == "barrage_flick_01" then
			local high = animation.position >= 3.9026308059692383 and animation.position < 4.510122299194336 or animation.position >= 4.7270355224609375 and animation.position < 5.393731594085693 or animation.position >= 5.702686786651611

			if high then
				query.addPolygon(high, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation() + Vector3(0, 20, 0):getRotatedZ(actor:getRotation()), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 30))
			end
		elseif animation.name == "charge_end_01" and animation.position < 1 then
			query.addPolygon(animation.position >= 0.41649456024169923, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation() + Vector3(0, 60, 0):getRotatedZ(actor:getRotation()), actor:getLocation() + Vector3(0, -60, 0):getRotatedZ(actor:getRotation()), 20))
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Breach/BreachOverseerBoss/ao/handprint_slam/Hand_R.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation ~= nil and animation.name ~= "" and animation.position >= 3 then
		query.addCircle(animation.position >= 4.7, actor:getActorId(), 100, actor:getLocation(), 30)
	end
end)
CustomPatterns_Bosses:duplicate("Metadata/Effects/Spells/monsters_effects/Breach/BreachOverseerBoss/ao/handprint_slam/Hand_R.ao", "Metadata/Effects/Spells/monsters_effects/Breach/BreachOverseerBoss/ao/handprint_slam/Hand_L.ao")
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/Breach/BreachOverseerBoss/ao/head_fireball/head_fireball_proj.ao", function(actor, query)
	query.addPolygon(actor:isMoving(), actor:getActorId(), 100, PolygonsXY.Pill(actor:getLocation(), actor:getDestination(), 30, 20))
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Breach/BreachOverseerBoss/Corpses/EshCorpse.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation ~= nil and animation.name == "summon_esh_01" and animation.position < 8.324203491210938 then
		query.addCircle(animation.position >= 6.052211952209473, actor:getActorId(), 100, actor:getLocation(), 80)
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Breach/BreachOverseerBoss/Corpses/TulCorpse.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation ~= nil and animation.name == "summon_tul_01" and animation.position < 8.390220642089844 then
		query.addPolygon(false, actor:getActorId(), 100, PolygonsXY.Cone(actor:getLocation(), actor:getLocation() + Vector3(0, -200, 0):getRotatedZ(actor:getRotation()), 90, 20))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Breach/BreachOverseerBoss/Hands/BreachArm.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation ~= nil then
		if animation.name == "attack_01" or animation.name == "attack_02" then
			query.addPolygon(animation.position >= 1, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -60, 0):getRotatedZ(actor:getRotation()), 30))
		elseif animation.name == "attack_03" then
			query.addPolygon(animation.position >= 2, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -60, 0):getRotatedZ(actor:getRotation()), 30))
		end
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/Goblins/Beast/FireBeastBoss/FireBeastBoss.ao", function(actor, query)
	local animation = actor:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "multislam_01" then
		query.addPolygon(animation.position >= 1.5, actor:getActorId(), 100, PolygonsXY.Cone(actor:getLocation(), actor:getLocation() + Vector3(0, -90, 0):getRotatedZ(actor:getRotation()), 90, 20))
	elseif animation.name == "enrage_01" then
		query.addPolygon(animation.position >= 3, actor:getActorId(), 100, PolygonsXY.Cone(actor:getLocation(), actor:getLocation() + Vector3(0, -90, 0):getRotatedZ(actor:getRotation()), 90, 20))
	elseif animation.name == "leapslam_01" then
		query.addPolygon(animation.position >= 1.4731205701828003, actor:getActorId(), 100, PolygonsXY.Rectangle(actor:getLocation(), actor:getLocation() + Vector3(0, -50, 0):getRotatedZ(actor:getRotation()), 30))
	end
end)
duplicate("Metadata/Monsters/Goblins/Beast/FireBeastBoss/FireBeastBoss.ao", "Metadata/Monsters/Goblins/Beast/FireBeastBoss/FireBeastBossMAP.ao")
CustomPatterns_Bosses:add("Metadata/Monsters/TrialMaster/TrialMasterBoss.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "melee_groundslam_01" then
		query.addPolygon(animation.position >= 1.4366849660873413, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 90, 20))
	elseif animation.name == "melee_spearthrow_01" then
		if animation.position >= 0.516221821308136 then
			query.addPolygon(animation.position >= 1, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -150, 0):getRotatedZ(boss:getRotation()), 30))
		end
	elseif animation.name == "melee_spear_slam_01" then
		if animation.position >= 2.279278039932251 then
			query.addCircle(animation.position >= 4, boss:getActorId(), 100, boss:getLocation() + Vector3(0, -10, 0):getRotatedZ(boss:getRotation()), 60)
		end
	elseif animation.name == "melee_combo_01" then
		if animation.position >= 2.5 then
			query.addPolygon(animation.position >= 3, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -75, 0):getRotatedZ(boss:getRotation()), 25))
		end
	elseif animation.name == "caster_lob_orb_01" or animation.name == "caster_attack_01" or animation.name == "caster_attack_02" then
		query.addPolygon(animation.position >= 0.5, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -150, 0):getRotatedZ(boss:getRotation()), 40))
	elseif animation.name == "caster_omega_projectile_01" then
		query.addPolygon(animation.position >= 1.5, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -150, 0):getRotatedZ(boss:getRotation()), 30))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/LeagueDelirium/Demons/DeliriumDemonPhysicalBoss.ao", function(boss, query)
	local animation = boss:getCurrentAnimation()

	if animation == nil then
		return
	end

	if animation.name == "leap_slam_01" then
		query.addPolygon(animation.position >= 1, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -60, 0):getRotatedZ(boss:getRotation()), 90, 20))
	elseif animation.name == "lacerate_01" then
		query.addPolygon(animation.position >= 1, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 40))
	elseif animation.name == "ground_slam_01" then
		query.addPolygon(animation.position >= 0.7, boss:getActorId(), 100, PolygonsXY.Rectangle(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 25))
	end
end)
CustomPatterns_Bosses:add("Metadata/Monsters/GreatWhiteOne/GreatWhiteOne_FinTracker.ao", function(boss, query)
	query.addPolygon(true, boss:getActorId(), 100, PolygonsXY.Circle(boss:getLocation(), 20, 10))
end)
for _, ao in ipairs({ "Metadata/Monsters/VoodooKing/VoodooKingBoss3.ao", "Metadata/Monsters/VoodooKing/VoodooKingBoss2.ao", "Metadata/Monsters/VoodooKing/VoodooKingBoss.ao" }) do
	CustomPatterns_Bosses:add(ao, function(boss, query)
		local animation = boss:getCurrentAnimation()

		if animation == nil then
			return
		end

		if animation.name == "vine_cascade_01" then
			query.addPolygon(animation.position >= 0.5, boss:getActorId(), 100, PolygonsXY.Cone(boss:getLocation(), boss:getLocation() + Vector3(0, -100, 0):getRotatedZ(boss:getRotation()), 45, 20))
		end

		if animation.name == "vine_nova_01" then
			query.addCircle(animation.position >= 1.459, boss:getActorId(), 100, boss:getLocation(), 45)
		end
	end)
end
CustomPatterns_Bosses:add("Metadata/Effects/Spells/monsters_effects/League_Azmeri/monster_fx/vodoo_king_boss/basic_proj.ao", function(proj, query)
	query.addBox(true, proj:getActorId(), 100, proj:getLocation(), proj:getDestination(), 10)
end)

return CustomPatterns_Bosses
