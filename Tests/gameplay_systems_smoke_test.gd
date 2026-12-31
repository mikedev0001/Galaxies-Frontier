extends Node


class FakeRegionSaveManager:
	extends Node

	var save_calls: int = 0

	func save_active_slot() -> bool:
		save_calls += 1
		return true


class FakePlanet:
	extends Node2D

	var planet_id: String = ""


class FakeRegionalFighter:
	extends Node2D

	var is_destroyed: bool = false
	var target: Node2D


class FakeFormationCarrier:
	extends Node2D

	var region_id: String = ""
	var faction_id: StringName = &"enemy"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var passed := await _test_region_control()
	if passed:
		passed = await _test_orbital_formation_motion()
	if passed:
		passed = await _test_squadron_fighter_flight_facing()
	if passed:
		passed = await _test_orbiting_squadron_fighter_faces_travel()
	if passed:
		passed = await _test_world_entry_gate()
	if passed:
		passed = await _test_player_health()
	if passed:
		passed = await _run_test()
	for child in get_children():
		child.queue_free()
	await get_tree().process_frame

	if passed:
		print("GAMEPLAY SYSTEMS TEST PASSED")
		get_tree().quit()
	else:
		get_tree().quit(1)


func _test_region_control() -> bool:
	var region_manager := get_node_or_null("/root/RegionManager")
	if not _require(
		is_instance_valid(region_manager)
		and region_manager.has_method("get_persistent_state"),
		"RegionManager autoload is unavailable."
	):
		return false

	var initial_state: Dictionary = region_manager.call("get_persistent_state")
	var capture_events: Array[Dictionary] = []
	var capture_callback := func(
		region_id: String,
		previous_owner: String,
		new_owner: String
	) -> void:
		capture_events.append({
			"region_id": region_id,
			"previous_owner": previous_owner,
			"new_owner": new_owner
		})
	region_manager.connect("territory_captured", capture_callback)
	var regions: Array = region_manager.call("get_regions")
	if not _require(regions.size() >= 2, "Enemy regions were not configured."):
		return false
	if not _test_territory_geometry(region_manager, regions):
		return false
	regions = region_manager.call("get_regions")
	var expansion_requests: Array[Dictionary] = []
	var expansion_callback := func(
		region_id: String,
		requested_influence: float
	) -> void:
		expansion_requests.append({
			"region_id": region_id,
			"requested_influence": requested_influence
		})
	region_manager.connect("territory_expansion_requested", expansion_callback)
	var geometry_before_expansion: Variant = region_manager.call(
		"get_region",
		"enemy_pleto"
	).get("mesh", null)
	var disabled_expansion := bool(region_manager.call(
		"request_territory_expansion",
		"enemy_pleto",
		500.0
	))
	region_manager.set("territory_expansion_extension_enabled", true)
	var enabled_expansion := bool(region_manager.call(
		"request_territory_expansion",
		"enemy_pleto",
		500.0
	))
	region_manager.set("territory_expansion_extension_enabled", false)
	region_manager.disconnect("territory_expansion_requested", expansion_callback)
	var geometry_after_expansion: Variant = region_manager.call(
		"get_region",
		"enemy_pleto"
	).get("mesh", null)
	if not _require(
		not disabled_expansion
		and enabled_expansion
		and expansion_requests.size() == 1
		and expansion_requests[0]["region_id"] == "enemy_pleto"
		and is_equal_approx(float(expansion_requests[0]["requested_influence"]), 500.0)
		and geometry_before_expansion == geometry_after_expansion,
		"Territory expansion was not a disabled-by-default, geometry-neutral extension point."
	):
		region_manager.call("restore_persistent_state", initial_state)
		return false
	var configured_definitions: Array[RegionDefinition] = region_manager.get(
		"region_definitions"
	)
	for region in regions:
		var region_id := str(region.get("region_id", ""))
		var definition: RegionDefinition = null
		for candidate in configured_definitions:
			if str(candidate.region_id) == region_id:
				definition = candidate
				break
		var installations: Variant = region.get("installations", [])
		if not _require(
			is_instance_valid(definition)
			and installations is Array
			and installations.size() == definition.military_installations.size() + 1,
			"Regional installation contract failed for %s (configured: %d, reported: %d)."
			% [
				region_id,
				definition.military_installations.size() if is_instance_valid(definition) else -1,
				installations.size() if installations is Array else -1
			]
		):
			region_manager.call("restore_persistent_state", initial_state)
			return false

	var initial_region: Dictionary = region_manager.call("get_region", "enemy_pleto")
	var initial_garrison := int(initial_region.get("virtual_garrison", 0))
	var regional_fighter := FakeRegionalFighter.new()
	regional_fighter.add_to_group("enemy_ships")
	regional_fighter.set_meta("region_id", "enemy_pleto")
	regional_fighter.global_position = initial_region.get("center", Vector2.ZERO)
	add_child(regional_fighter)
	region_manager.call("_update_regional_intelligence")
	var live_region: Dictionary = region_manager.call("get_region", "enemy_pleto")
	var live_activity: Array = live_region.get("military_activity", [])
	if not _require(
		int(live_region.get("actual_active_ship_count", 0)) == 1
		and int(live_region.get("virtual_garrison", -1)) == initial_garrison
		and int(live_region.get("military_strength_estimate", 0)) == initial_garrison + 1
		and live_activity.size() == 1
		and not bool(live_activity[0].get("estimated", true)),
		"Actual ship activity was mixed with or substituted for virtual garrison strength."
	):
		regional_fighter.remove_from_group("enemy_ships")
		regional_fighter.queue_free()
		region_manager.call("restore_persistent_state", initial_state)
		return false
	regional_fighter.remove_from_group("enemy_ships")
	regional_fighter.queue_free()
	region_manager.call("_update_regional_intelligence")
	var decayed_activity: Array = (
		region_manager.call("get_region", "enemy_pleto").get("military_activity", [])
	)
	if not _require(
		decayed_activity.size() == 1
		and bool(decayed_activity[0].get("estimated", false)),
		"Recent military activity did not decay into an explicitly estimated contact."
	):
		region_manager.call("restore_persistent_state", initial_state)
		return false

	var fake_save_manager := FakeRegionSaveManager.new()
	fake_save_manager.name = "SaveGameManager"
	add_child(fake_save_manager)

	var mothership := Node2D.new()
	mothership.set_script(load("res://Scripts/Enemies/Mothership/enemy_mothership.gd"))
	mothership.set("region_id", "enemy_pleto")
	mothership.set("faction_id", StringName("enemy"))
	mothership.set("is_region_command_ship", true)
	var ship_sprite := Sprite2D.new()
	ship_sprite.name = "ShipSprite"
	mothership.add_child(ship_sprite)
	var collision := CollisionShape2D.new()
	collision.name = "CollisionShape2D"
	mothership.add_child(collision)
	var formation := Node2D.new()
	formation.name = "OrbitalFormation"
	mothership.add_child(formation)
	var hangar := Node2D.new()
	hangar.name = "FighterHangar"
	mothership.add_child(hangar)
	add_child(mothership)
	mothership.call("take_damage", 100.0)
	var threatened_region: Dictionary = region_manager.call(
		"get_region",
		"enemy_pleto"
	)
	if not _require(
		str(threatened_region.get("mothership_status", "")) == "THREATENED"
		and float(threatened_region.get("mothership_armor", -1.0)) == 4900.0
		and str(threatened_region.get("alert_state", "")) == "COMMAND_THREATENED"
		and str(threatened_region.get("threat_level", "")) == "SEVERE",
		"Command mothership damage was not exposed as a live regional threat."
	):
		region_manager.call("restore_persistent_state", initial_state)
		return false
	var threatened_neighbor: Dictionary = region_manager.call(
		"get_region",
		"enemy_exodise"
	)
	if not _require(
		str(threatened_neighbor.get("alert_state", "")) == "SUSPICIOUS"
		and int(threatened_neighbor.get("alert_level", 0)) > 0,
		"Command damage did not alert a communication-range neighboring region."
	):
		region_manager.call("restore_persistent_state", initial_state)
		return false
	var geometry_before_capture: Variant = (
		region_manager.call("get_region", "enemy_pleto").get("mesh", null)
	)
	mothership.call("take_damage", 20000.0)
	var captured_region: Dictionary = region_manager.call("get_region", "enemy_pleto")
	if not _require(
		str(captured_region.get("owner_faction", "")) == "player"
		and bool(captured_region.get("mothership_destroyed", false))
		and not bool(captured_region.get("reinforcement_enabled", true)),
		"Destroying the registered command ship did not capture the region."
	):
		region_manager.call("restore_persistent_state", initial_state)
		return false
	if not _require(
		capture_events.size() == 1
		and capture_events[0]["region_id"] == "enemy_pleto"
		and capture_events[0]["previous_owner"] == "enemy"
		and capture_events[0]["new_owner"] == "player",
		"Confirmed occupation did not emit exactly one ownership-transition event."
	):
		region_manager.call("restore_persistent_state", initial_state)
		return false
	var geometry_after_capture: Variant = (
		region_manager.call("get_region", "enemy_pleto").get("mesh", null)
	)
	if not _require(
		geometry_before_capture == geometry_after_capture,
		"Capturing a region regenerated or replaced its territory geometry."
	):
		region_manager.call("restore_persistent_state", initial_state)
		return false
	if not _require(
		int(fake_save_manager.get("save_calls")) == 1,
		"Territorial capture did not immediately save the active profile."
	):
		region_manager.call("restore_persistent_state", initial_state)
		return false

	var duplicate_capture := bool(region_manager.call(
		"on_mothership_destroyed",
		"enemy_pleto",
		StringName("enemy"),
		true,
		false
	))
	var faction_capture := bool(region_manager.call(
		"on_mothership_destroyed",
		"enemy_exodise",
		StringName("revolution_army"),
		true,
		false
	))
	if not _require(
		not duplicate_capture
		and not faction_capture
		and str(region_manager.call(
			"get_region",
			"enemy_exodise"
		).get("owner_faction", "")) == "enemy",
		"Territorial capture was not idempotent or faction-safe."
	):
		region_manager.call("restore_persistent_state", initial_state)
		return false

	var saved_capture: Dictionary = region_manager.call("get_persistent_state")
	region_manager.call("restore_persistent_state", saved_capture)
	captured_region = region_manager.call("get_region", "enemy_pleto")
	if not _require(
		str(captured_region.get("owner_faction", "")) == "player"
		and bool(captured_region.get("mothership_destroyed", false))
		and capture_events.size() == 1,
		"Captured ownership did not survive regional state restoration."
	):
		region_manager.call("restore_persistent_state", initial_state)
		return false

	var unknown_region_state := {
		"version": 1,
		"regions": {
			"unknown_saved_region": {
				"owner_faction": "player",
				"mothership_destroyed": true
			}
		}
	}
	region_manager.call("restore_persistent_state", unknown_region_state)
	var ignored_unknown := (region_manager.call(
		"get_region",
		"unknown_saved_region"
	) as Dictionary).is_empty()
	region_manager.call("restore_persistent_state", initial_state)
	region_manager.disconnect("territory_captured", capture_callback)
	fake_save_manager.queue_free()
	await get_tree().process_frame
	return _require(
		ignored_unknown,
		"Unknown saved region IDs were not safely ignored."
	)


func _test_territory_geometry(region_manager: Node, regions: Array) -> bool:
	var anchor_positions := {
		"planet_01": Vector2(124.0, -2721.0),
		"planet_exodise": Vector2(-6500.0, -1800.0),
		"planet_metch": Vector2(6800.0, 3600.0)
	}
	var definitions: Array[RegionDefinition] = region_manager.get("region_definitions")
	var available_planet_ids: Dictionary = {}
	for planet in get_tree().get_nodes_in_group("planets"):
		available_planet_ids[str(planet.get("planet_id"))] = true
	for definition in definitions:
		if not _require(
			definition.escort_facing_mode >= 0
			and definition.escort_facing_mode <= 2,
			"Region %s has an invalid escort facing mode." % str(definition.region_id)
		):
			return false
		var planet_id := definition.anchor_planet_id
		if available_planet_ids.has(planet_id):
			continue
		var planet := FakePlanet.new()
		planet.planet_id = planet_id
		planet.global_position = anchor_positions.get(planet_id, Vector2.ZERO)
		planet.add_to_group("planets")
		add_child(planet)
		available_planet_ids[planet_id] = true

	regions = region_manager.call("get_regions")
	var borders: Array = region_manager.call("get_territory_borders")
	if not _require(not borders.is_empty(), "Territory geometry did not produce shared frontier segments."):
		return false
	var has_region_frontier := false
	for border in borders:
		if not border is Dictionary:
			continue
		var points: Variant = border.get("points", PackedVector2Array())
		if not points is PackedVector2Array or points.size() < 2:
			continue
		if border.get("owner_a") != "__neutral__" and border.get("owner_b") != "__neutral__":
			has_region_frontier = true
			break
	if not _require(has_region_frontier, "Adjacent regions do not share a generated frontier."):
		return false

	var smallest_region_area := INF
	var largest_region_area := 0.0
	for region in regions:
		var region_id := str(region.get("region_id", ""))
		var center: Variant = region.get("center", Vector2.INF)
		var mesh: Variant = region.get("mesh", null)
		var bounds: Rect2 = region.get("bounds", Rect2())
		var bounds_area := bounds.size.x * bounds.size.y
		smallest_region_area = minf(smallest_region_area, bounds_area)
		largest_region_area = maxf(largest_region_area, bounds_area)
		if not _require(
			center is Vector2
			and center != Vector2.INF
			and mesh is ArrayMesh
			and mesh.get_surface_count() > 0
			and bounds_area > 50000000.0
			and str(region_manager.call("get_region_at_world_position", center)) == region_id,
			"Generated territory is missing a strategic anchor or fill mesh: %s" % region_id
		):
			return false
	if not _require(
		largest_region_area - smallest_region_area > 1000000.0,
		"Generated regions did not produce distinct large-scale footprints."
	):
		return false

	var generator_script := load("res://Scripts/Regions/TerritoryGeometryGenerator.gd") as Script
	if not _require(generator_script != null, "Territory geometry generator could not be loaded."):
		return false
	var anchors_by_region: Dictionary = {}
	for region in regions:
		anchors_by_region[str(region["region_id"])] = [region["center"]]
	var generator: Variant = generator_script.new()
	var first: Dictionary = generator.generate(
		definitions,
		anchors_by_region,
		4127,
		700.0,
		20000,
		1000.0,
		500.0,
		800.0,
		250.0
	)
	var second: Dictionary = generator.generate(
		definitions,
		anchors_by_region,
		4127,
		700.0,
		20000,
		1000.0,
		500.0,
		800.0,
		250.0
	)
	return _require(
		first.get("owner_grid", PackedInt32Array())
		== second.get("owner_grid", PackedInt32Array())
		and first.get("borders", []).size() == second.get("borders", []).size(),
		"Territory generation was not deterministic for the same seed and anchors."
	)


func _test_orbital_formation_motion() -> bool:
	var formation_script: GDScript = load("res://Scripts/Enemies/Mothership/orbital_formation.gd")
	if not _require(formation_script != null, "Mothership orbital formation script could not be loaded."):
		return false

	var carrier := FakeFormationCarrier.new()
	add_child(carrier)
	var formation := Node2D.new()
	formation.set_script(formation_script)
	formation.set("ship_count", 4)
	formation.set("orbit_radius", 280.0)
	formation.set("orbit_speed", 0.42)
	formation.set("orbit_speed_variation", 0.0)
	carrier.add_child(formation)
	await get_tree().process_frame
	formation.set_process(false)

	var ships: Array = formation.get("orbiting_ships")
	if not _require(ships.size() == 4, "Orbital formation did not spawn four interceptors."):
		carrier.queue_free()
		return false

	var clockwise: bool = bool(formation.get("clockwise"))
	if not _require(
		not clockwise,
		"Mothership interceptors still orbit in the original direction."
	):
		carrier.queue_free()
		return false
	var rotation_direction: float = -1.0 if clockwise else 1.0
	var initial_rotations: Array[float] = []
	for ship_value: Variant in ships:
		if not ship_value is Node2D:
			carrier.queue_free()
			return _require(false, "Orbital formation contained a non-Node2D interceptor.")
		var ship: Node2D = ship_value as Node2D
		if not _require(
			not ship.is_physics_processing(),
			"Interceptor AI remained active while the orbital formation controlled its motion."
		):
			carrier.queue_free()
			return false
		var radial_direction: Vector2 = ship.position.normalized()
		var travel_direction: Vector2 = radial_direction.orthogonal() * rotation_direction
		var expected_rotation: float = travel_direction.angle() + PI * 0.5
		if not _require(
			absf(angle_difference(ship.rotation, expected_rotation)) < 0.02,
			"Interceptor nose was not aligned with its orbital travel direction."
		):
			carrier.queue_free()
			return false
		initial_rotations.append(ship.rotation)

	formation.call("_process", 0.5)
	for ship_index: int in range(ships.size()):
		var ship: Node2D = ships[ship_index] as Node2D
		var rotation_delta: float = angle_difference(initial_rotations[ship_index], ship.rotation)
		if not _require(
			rotation_delta * rotation_direction > 0.1,
			"Interceptor formation did not visibly turn as it moved."
		):
			carrier.queue_free()
			return false
		if not _require(
			absf(ship.position.length() - 280.0) < 0.1,
			"Interceptor orbital radius changed unexpectedly."
		):
			formation.queue_free()
			return false
		if not _require(
			is_instance_valid(ship.get_node_or_null("EngineFlame")),
			"Orbital interceptor is missing its engine plume."
		):
			carrier.queue_free()
			return false

	carrier.queue_free()
	await get_tree().process_frame
	return true


func _test_squadron_fighter_flight_facing() -> bool:
	var fighter_scene: PackedScene = load("res://Scenes/Enemies/Fighter/fighter.tscn")
	if not _require(fighter_scene != null, "Squadron fighter scene could not be loaded."):
		return false

	var fighter: CharacterBody2D = fighter_scene.instantiate() as CharacterBody2D
	var target := Node2D.new()
	if not _require(
		is_instance_valid(fighter),
		"Squadron fighter scene did not create a CharacterBody2D."
	):
		return false
	add_child(fighter)
	add_child(target)
	await get_tree().process_frame
	fighter.set_physics_process(false)
	fighter.global_position = Vector2.ZERO
	fighter.global_rotation = 0.0
	fighter.velocity = Vector2.ZERO
	target.global_position = Vector2(100.0, 0.0)
	fighter.call("receive_target", target)
	fighter.call("update_combat", 1.0)

	var sprite: Sprite2D = fighter.get_node("ShipSprite") as Sprite2D
	var retreat_heading: float = Vector2.LEFT.angle() + PI * 0.5
	if not _require(
		absf(angle_difference(fighter.global_rotation, retreat_heading)) < 0.02
		and absf(angle_difference(sprite.global_rotation, retreat_heading)) < 0.02,
		"Squadron fighter kept facing its target while flying backward."
	):
		fighter.queue_free()
		target.queue_free()
		return false

	fighter.queue_free()
	target.queue_free()
	await get_tree().process_frame
	return true


func _test_orbiting_squadron_fighter_faces_travel() -> bool:
	var player := CharacterBody2D.new()
	player.name = "PlayerShip"
	player.global_position = Vector2(-5000.0, -5000.0)
	add_child(player)

	var squadron_scene: PackedScene = load(
		"res://Scenes/Enemies/Forms/crimson_squadron.tscn"
	)
	if not _require(
		squadron_scene != null,
		"Crimson Squadron scene could not be loaded."
	):
		player.queue_free()
		return false
	var squadron: Node2D = squadron_scene.instantiate() as Node2D
	if not _require(
		is_instance_valid(squadron),
		"Crimson Squadron scene did not create a Node2D."
	):
		player.queue_free()
		return false
	add_child(squadron)
	squadron.set_physics_process(false)
	await get_tree().process_frame

	var ai_states: Array = squadron.get("ship_ai_states")
	var contact_confidence: Array = squadron.get("ship_ai_contact_confidence")
	if not _require(
		ai_states.size() >= 1 and contact_confidence.size() >= 1,
		"Crimson Squadron combat state was not initialized."
	):
		squadron.queue_free()
		player.queue_free()
		return false

	ai_states[0] = 3
	contact_confidence[0] = 1.0
	var ships: Array = squadron.get("ships")
	var fighter: Node2D = ships[0] as Node2D
	fighter.global_position = Vector2(200.0, 0.0)
	var desired_angle: float = squadron.call(
		"_get_desired_combat_facing_angle",
		0,
		Vector2.RIGHT,
		100.0
	)
	fighter.global_rotation = desired_angle
	var sprite: Sprite2D = fighter.get_node("ShipSprite") as Sprite2D
	var sprite_forward: Vector2 = Vector2.UP
	if sprite.flip_v:
		sprite_forward = Vector2.DOWN
	sprite_forward = sprite_forward.rotated(sprite.global_rotation)
	if not _require(
		sprite_forward.normalized().dot(Vector2.RIGHT) > 0.99,
		"Player-orbiting fighter turned toward the player instead of its flight direction."
	):
		squadron.queue_free()
		player.queue_free()
		return false

	squadron.queue_free()
	player.queue_free()
	await get_tree().process_frame
	return true


func _test_world_entry_gate() -> bool:
	var save_manager := Node.new()
	save_manager.name = "SaveGameManager"
	save_manager.add_user_signal(
		"profile_initialized",
		[
			{"name": "success", "type": TYPE_BOOL},
			{"name": "message", "type": TYPE_STRING}
		]
	)
	add_child(save_manager)

	var gate_script: GDScript = load("res://Scripts/UI/Loading/WorldEntryGate.gd")
	if not _require(gate_script != null, "World entry gate script could not be loaded."):
		save_manager.queue_free()
		return false

	get_tree().root.set_meta("pending_world_entry", true)
	var gate := CanvasLayer.new()
	gate.set_script(gate_script)
	add_child(gate)
	await get_tree().process_frame

	var passed := _require(
		get_tree().paused
		and not get_tree().root.has_meta("pending_world_entry"),
		"World entry did not pause the game while preparing the pilot profile."
	)
	var loading_screen := gate.get_node_or_null("WorldLoadingScreen") as Control
	if passed:
		passed = _require(
			is_instance_valid(loading_screen),
			"World entry did not create its themed loading screen."
		)
	if passed:
		loading_screen.call("entry_fade_finished")
		var status_label := loading_screen.get_node(
			"BottomPanel/Margin/Content/Row/Status"
		) as Label
		var detail_label := loading_screen.get_node(
			"BottomPanel/Margin/Content/Detail"
		) as Label
		var progress_bar := loading_screen.get_node(
			"BottomPanel/Margin/Content/Progress"
		) as ProgressBar
		passed = _require(
			status_label.text == "INITIALIZING PILOT PROFILE..."
			and detail_label.text == "THE WORLD WILL REMAIN PAUSED"
			and not progress_bar.visible,
			"World entry lost its waiting message before the profile was ready."
		)
		if passed:
			save_manager.emit_signal(
				"profile_initialized",
				true,
				"TEST PILOT PROFILE READY"
			)
			var action_button := loading_screen.get_node(
				"BottomPanel/Margin/Content/Action"
			) as Button
			var bottom_panel := loading_screen.get_node("BottomPanel") as PanelContainer
			passed = _require(
				status_label.text == "WORLD READY // PRESS ANY BUTTON TO ENTER"
				and action_button.visible
				and action_button.text == "ENTER WORLD",
				"World entry did not expose a usable enter action after profile initialization."
			)
			passed = _require(
				bottom_panel.offset_top <= -100.0,
				"Entry action button would overflow the loading panel."
			) and passed

		if passed:
			var mouse_click := InputEventMouseButton.new()
			mouse_click.button_index = MOUSE_BUTTON_LEFT
			mouse_click.pressed = true
			mouse_click.position = Vector2(10.0, 10.0)
			loading_screen.call("_input", mouse_click)
			await get_tree().process_frame
			passed = _require(
				not get_tree().paused,
				"Clicking outside the entry button did not enter the world."
			)

	get_tree().paused = false
	if is_instance_valid(gate):
		gate.queue_free()
	if is_instance_valid(save_manager):
		save_manager.queue_free()
	await get_tree().process_frame
	return passed


func _test_player_health() -> bool:
	var player_scene := load("res://Scenes/Player/PlayerShip.tscn") as PackedScene
	if not _require(player_scene != null, "Player ship scene could not be loaded."):
		return false

	var instance := player_scene.instantiate()
	if not instance is CharacterBody2D:
		instance.free()
		return _require(false, "Player ship scene root is not CharacterBody2D.")

	var ship := instance as CharacterBody2D
	add_child(ship)
	await get_tree().process_frame

	var hull_display := ship.get_node_or_null(
		"HUD/HullIntegrityHUD/HullDisplay"
	) as Control
	var passed := _require(
		is_instance_valid(hull_display)
		and hull_display.get("player") == ship,
		"Hull display did not connect to PlayerShip after initialization."
	)
	if passed:
		passed = _test_crt_overlay(ship)

	if passed:
		var initial_health := float(ship.get("current_health"))
		var maximum_health := float(ship.get("maximum_health"))
		var bullet_scene := load("res://Scenes/Player/bullet.tscn") as PackedScene
		var enemy_bullet := bullet_scene.instantiate() as Area2D
		enemy_bullet.set("damage", 35.0)
		add_child(enemy_bullet)

		var weapon_system := Node2D.new()
		weapon_system.set_script(load(
			"res://Scripts/Enemies/Fighter/fighter_weapon_system.gd"
		))
		weapon_system.call("_on_bullet_hit_player", ship, enemy_bullet)
		weapon_system.free()
		passed = _require(
			is_equal_approx(float(ship.get("current_health")), initial_health - 35.0),
			"Enemy projectile did not reduce player hull health."
		)
		if passed:
			passed = _require(
				is_equal_approx(float(hull_display.get("current_health")), initial_health - 35.0),
				"Hull display did not update after player damage."
			)

		if passed:
			ship.call("repair_ship", maximum_health * 2.0)
			passed = _require(
				is_equal_approx(float(ship.get("current_health")), maximum_health),
				"Player repair did not restore health up to its maximum."
			)
		if passed:
			passed = _require(
				is_equal_approx(float(hull_display.get("current_health")), maximum_health),
				"Hull display did not update after player repair."
			)

	if passed:
		var galaxy_map := ship.get_node_or_null("HUD/GalaxyMap")
		var map_display := (
			galaxy_map.get_node_or_null("MapDisplay")
			if is_instance_valid(galaxy_map)
			else null
		)
		passed = _require(
			is_instance_valid(galaxy_map) and is_instance_valid(map_display),
			"Galaxy Map was unavailable for territory rendering."
		)
		if passed:
			galaxy_map.call("open_map")
			await get_tree().process_frame
			var region_manager := get_node_or_null("/root/RegionManager")
			var map_region: Dictionary = region_manager.call(
				"get_region",
				"enemy_pleto"
			)
			var map_position: Vector2 = map_display.call(
				"_world_to_screen",
				map_region.get("center", Vector2.ZERO)
			)
			var hit_candidates: Array = map_display.call(
				"_hit_candidates",
				map_position
			)
			var region_was_selectable := false
			for candidate in hit_candidates:
				if (
					candidate is Dictionary
					and candidate.get("kind") == "region"
					and candidate.get("id") == "enemy_pleto"
				):
					region_was_selectable = true
					break
			passed = _require(
				region_was_selectable,
				"Galaxy Map could not select a region using generated territory geometry."
			)
			galaxy_map.call("close_map")

	ship.queue_free()
	await get_tree().process_frame
	return passed


func _test_crt_overlay(ship: CharacterBody2D) -> bool:
	if not _require(
		get_node_or_null("/root/CRTOverlay") == null,
		"CRT was applied as a whole-screen effect."
	):
		return false

	var widget_paths: Array[NodePath] = [
		"HUD/AmmunitionHUD/AmmoDisplay",
		"HUD/ExplorationHUD/MainPanel/Margin/Content/RadarContainer/Radar",
		"HUD/HullIntegrityHUD/HullDisplay"
	]
	for widget_path: NodePath in widget_paths:
		var widget := ship.get_node_or_null(widget_path) as Control
		if not _require(is_instance_valid(widget), "A target HUD widget was not found: %s." % widget_path):
			return false
		if not _require(
			widget.get_node_or_null("CRTScanlineOverlay") is ColorRect,
			"CRT scanlines were missing on a target HUD widget: %s." % widget_path
		):
			return false

	var galaxy_map := ship.get_node_or_null("HUD/GalaxyMap/MapDisplay")
	if not _require(
		is_instance_valid(galaxy_map) and galaxy_map.get("crt_effect_enabled") == true,
		"Galaxy map CRT treatment was not enabled."
	):
		return false

	return _require(
		ship.get_node_or_null("CRTScanlineOverlay") == null,
		"CRT scanlines were attached to the whole player scene."
	)


func _run_test() -> bool:
	if not _test_orbital_facing_modes():
		return false
	if not _test_campaign_hud_layout():
		return false

	var player := CharacterBody2D.new()
	player.add_to_group("player")
	add_child(player)

	var director := Node2D.new()
	director.set_script(load("res://Scripts/Enemies/Fighter/enemy_director.gd"))
	director.set("enemy_scene", load("res://Scenes/Enemies/Fighter/enemy_fighter.tscn"))
	director.set("initial_spawn_delay", 0.0)
	director.set("respawn_delay", 0.0)
	add_child(director)
	director._process(0.1)
	director._process(0.1)
	director._process(0.1)
	var active_enemies: Array = director.get("active_enemies")
	if not _require(active_enemies.size() == 2, "Director did not cap spawning at two independent fighters."):
		return false

	var enemy = active_enemies[0]
	for spawned_enemy in active_enemies:
		var spawn_distance: float = player.global_position.distance_to(spawned_enemy.global_position)
		if not _require(spawn_distance >= 1000.0 and spawn_distance <= 2000.0, "Fighter spawned outside the configured radius."):
			return false
	if not _require(enemy.is_in_group("enemy_ships"), "Spawned fighter is not targetable."):
		return false
	enemy.global_position = player.global_position + Vector2(700.0, 0.0)
	enemy.call("_update_targeting")
	if not _require(enemy.target == player, "Fighter did not detect the player."):
		return false

	var scanner := Node2D.new()
	scanner.set_script(load("res://Scripts/UI/HUD/passive_scanner.gd"))
	add_child(scanner)
	scanner.set("ship", player)
	scanner.call("update_detection")
	var enemy_detected := false
	for contact: Dictionary in scanner.call("get_detected_contacts"):
		if contact.get("target") == enemy and contact.get("type") == "fighter":
			enemy_detected = true
	if not _require(enemy_detected, "Enemy fighter did not appear as a red radar contact."):
		return false

	enemy.call("_update_decisions")
	var fire_control: Dictionary = enemy.get_fire_control_data(1400.0)
	if not _require(fire_control["authorized"], "Fighter did not authorize a close attack run."):
		return false
	enemy.rotation = -PI * 0.5
	var weapon = enemy.get_node("WeaponSystem")
	weapon.set("initial_delay", 0.0)
	weapon.set("shot_timer", 0.0)
	weapon.call("_process", 0.1)
	var fired_projectile := false
	for child in get_children():
		if child is Area2D and child.has_meta("enemy_projectile"):
			fired_projectile = true
	if not _require(fired_projectile, "Enemy weapon did not fire an aimed projectile."):
		return false

	var armor_before: float = enemy.current_armor
	enemy.take_damage(25.0)
	if not _require(enemy.current_armor == armor_before - 25.0, "Armor did not absorb damage."):
		return false
	if not _require(enemy.get("current_state") == 4, "Damage did not trigger an evasive maneuver."):
		return false

	var player_bullet_scene := load("res://Scenes/Player/bullet.tscn") as PackedScene
	var player_bullet := player_bullet_scene.instantiate()
	add_child(player_bullet)
	armor_before = enemy.current_armor
	player_bullet.call("_on_body_entered", enemy)
	if not _require(
		enemy.current_armor == armor_before - float(player_bullet.get("damage")),
		"Player bullets did not damage independent fighters."
	):
		return false

	var enemy_bullet := Area2D.new()
	enemy_bullet.set_script(load("res://Scripts/Player/player_bullet.gd"))
	enemy_bullet.set_meta("enemy_projectile", true)
	add_child(enemy_bullet)
	armor_before = enemy.current_armor
	enemy_bullet.call("_on_body_entered", enemy)
	if not _require(enemy.current_armor == armor_before, "Enemy projectiles caused friendly fire."):
		return false

	return await _test_planet_hud_visibility()


func _test_orbital_facing_modes() -> bool:
	var formation := Node2D.new()
	formation.set_script(load(
		"res://Scripts/Enemies/Mothership/orbital_formation.gd"
	))

	var radial := Vector2.RIGHT
	var counterclockwise_tangent := Vector2.DOWN
	var clockwise_tangent := Vector2.UP
	var facing_direction: Vector2 = formation.call(
		"_get_facing_direction",
		radial,
		counterclockwise_tangent
	)
	var passed := _require(
		facing_direction.is_equal_approx(counterclockwise_tangent),
		"Default fighter facing did not follow its orbit direction."
	)

	formation.set("facing_mode", 1)
	facing_direction = formation.call(
		"_get_facing_direction",
		radial,
		counterclockwise_tangent
	)
	if passed:
		passed = _require(
			facing_direction.is_equal_approx(Vector2.LEFT),
			"Fighter could not be configured to face toward its mothership."
		)

	formation.set("facing_mode", 2)
	facing_direction = formation.call(
		"_get_facing_direction",
		radial,
		clockwise_tangent
	)
	if passed:
		passed = _require(
			facing_direction.is_equal_approx(Vector2.RIGHT),
			"Fighter could not be configured to face away from its mothership."
		)
	formation.free()
	return passed


func _test_campaign_hud_layout() -> bool:
	var hud_script := load("res://Scripts/Campaign/ChapterOneHUD.gd") as Script
	if not _require(hud_script != null, "Campaign HUD script could not be loaded."):
		return false

	var hud := Control.new()
	hud.set_script(hud_script)
	hud.set("mission_number", 1)
	var viewport_size := Vector2(1280.0, 720.0)
	var mission_rect: Rect2 = hud.call("_get_mission_panel_rect", viewport_size)
	var radio_rect: Rect2 = hud.call("_get_radio_panel_rect", viewport_size)
	var passed := _require(
		mission_rect.position.x > viewport_size.x * 0.5
		and is_equal_approx(mission_rect.end.x, viewport_size.x - 24.0),
		"Mission objective panel was not placed in the top-right corner."
	)
	if passed:
		passed = _require(
			is_equal_approx(radio_rect.position.x, mission_rect.position.x)
			and is_equal_approx(radio_rect.end.x, mission_rect.end.x)
			and is_equal_approx(radio_rect.position.y, mission_rect.end.y + 10.0),
			"Radio voice/subtitle panel was not placed directly below the mission panel."
		)
	if passed:
		hud.set("mission_number", 0)
		radio_rect = hud.call("_get_radio_panel_rect", viewport_size)
		passed = _require(
			is_equal_approx(radio_rect.position.y, 24.0),
			"Radio panel did not anchor at the top when no mission is active."
		)
	hud.free()
	return passed


func _test_planet_hud_visibility() -> bool:
	var player := CharacterBody2D.new()
	var hud_root := Node.new()
	hud_root.name = "HUD"
	player.add_child(hud_root)

	var hud_names: Array[String] = [
		"ExplorationHUD",
		"AmmunitionHUD",
		"HullIntegrityHUD"
	]
	var huds: Array[CanvasLayer] = []
	for hud_name: String in hud_names:
		var hud := CanvasLayer.new()
		hud.name = hud_name
		hud_root.add_child(hud)
		huds.append(hud)
	huds[1].visible = false

	var planetary_system := Node2D.new()
	planetary_system.set_script(load("res://Scripts/Planets/planetary_system.gd"))
	planetary_system.call("_hide_space_huds", player)
	var passed := true
	for hud: CanvasLayer in huds:
		if not _require(not hud.visible, "%s remained visible on the planet." % hud.name):
			passed = false

	planetary_system.call("_restore_space_huds")
	for index in range(huds.size()):
		var expected_visibility: bool = index != 1
		if not _require(huds[index].visible == expected_visibility, "%s did not restore its previous visibility." % huds[index].name):
			passed = false

	planetary_system.free()
	player.free()
	if not passed:
		return false

	var planet_scene := load("res://Scenes/Planets/planetary_system.tscn") as PackedScene
	if not _require(planet_scene != null, "Planetary landing scene could not be loaded."):
		return false

	var planet_instance := planet_scene.instantiate()
	add_child(planet_instance)
	var planetary_hud := planet_instance.get_node("PlanetaryHUD")
	var landing_pad: Node2D = planet_instance.get_node("LandingPad")
	var landing_marker: Sprite2D = planet_instance.get_node("LandingPad/H")
	passed = _require(
		landing_pad.global_position.x < 0.0
		and landing_marker.global_position == landing_pad.global_position
		and planet_instance.get("ship_landing_offset") == Vector2.ZERO,
		"Ship landing marker is not positioned together on the left side of the screen."
	)
	if not passed:
		planet_instance.free()
		return false

	var command_deck: VBoxContainer = planetary_hud.get_node("MainPanel/PlanetCommandDeck")
	var planet_name_label := command_deck.find_child("PlanetName", true, false) as Label
	passed = _require(
		is_instance_valid(planet_name_label) and planet_name_label.text == "FROST FRONTIER",
		"Planet interface did not show the current planetary location."
	)
	if passed:
		passed = _require(
			command_deck.find_child("IntegrityBar", true, false) is ProgressBar,
			"Planet interface is missing the vessel integrity meter."
		)
	if passed:
		passed = _require(
			command_deck.find_child("RepairButton", true, false) is Button
			and command_deck.find_child("MarketButton", true, false) is Button
			and command_deck.find_child("DepartButton", true, false) is Button,
			"Planet port service actions are incomplete."
		)
	if passed:
		planetary_hud.call("create_market")
		var market_root := planetary_hud.get_node_or_null("MainPanel/MarketRoot") as VBoxContainer
		var category_rail := market_root.find_child("CategoryRail", true, false) as VBoxContainer if is_instance_valid(market_root) else null
		var product_list := market_root.find_child("ProductContainer", true, false) as VBoxContainer if is_instance_valid(market_root) else null
		passed = _require(
			is_instance_valid(market_root)
			and is_instance_valid(category_rail)
			and is_instance_valid(product_list)
			and market_root.find_child("BackToPortButton", true, false) is Button,
			"Planet market did not build its catalog, category rail, and return action."
		)
		if passed:
			planetary_hud.call("_on_category_selected", "SUPPLIES")
			passed = _require(
				product_list.get_child_count() == 3,
				"Market category selection did not load the matching supply items."
			)
		if passed:
			planetary_hud.call("create_terminal")
	planet_instance.free()
	if not passed:
		return false

	if not _test_galaxy_map_planet_positions():
		return false
	return await _test_planet_variants()


func _test_planet_variants() -> bool:
	var variants: Array[Dictionary] = [
		{
			"scene": "res://Scenes/Planets/planet_exodise.tscn",
			"destination": "res://Scenes/Planets/planetary_exodise.tscn",
			"planet_id": "planet_exodise",
			"name": "Exodise",
			"planet_texture": "res://Sprites/Planets/Exodise/Exodise.png",
			"background_texture": "res://Sprites/Planets/Exodise/ExodiesBG.png"
		},
		{
			"scene": "res://Scenes/Planets/planet_metch.tscn",
			"destination": "res://Scenes/Planets/planetary_metch.tscn",
			"planet_id": "planet_metch",
			"name": "Metch",
			"planet_texture": "res://Sprites/Planets/Metch/Metch.png",
			"background_texture": "res://Sprites/Planets/Metch/MetchBG.png"
		}
	]

	for variant: Dictionary in variants:
		var planet_scene := load(str(variant["scene"])) as PackedScene
		if not _require(planet_scene != null, "A new planet scene could not be loaded."):
			return false
		var planet := planet_scene.instantiate() as Node2D
		if not _require(is_instance_valid(planet), "A new planet scene root was invalid."):
			return false

		var planet_sprite := planet.get_node("PlanetSprite") as Sprite2D
		var destination_scene := planet.get("destination_scene") as PackedScene
		var passed := _require(
			planet.get("planet_id") == variant["planet_id"]
			and planet.get("planet_name") == variant["name"]
			and is_instance_valid(planet_sprite)
			and planet_sprite.texture.resource_path == variant["planet_texture"]
			and is_instance_valid(destination_scene)
			and destination_scene.resource_path == variant["destination"],
			"Planet identity, space artwork, or landing destination did not match its variant."
		)
		planet.free()
		if not passed:
			return false

		var landing_scene := destination_scene.instantiate() as Node2D
		add_child(landing_scene)
		await get_tree().process_frame

		var background := landing_scene.get_node("PlanetBackground") as Sprite2D
		var landing_pad := landing_scene.get_node("LandingPad") as Node2D
		var marker := landing_scene.get_node("LandingPad/H") as Sprite2D
		var camera := landing_scene.get_node("PlanetaryCamera") as Camera2D
		var viewport_size := get_viewport().get_visible_rect().size
		var camera_center := camera.get_screen_center_position()
		var expected_landing := Vector2(
			camera_center.x
			+ (float(landing_scene.get("landing_screen_x")) - 0.5)
			* viewport_size.x / camera.zoom.x,
			camera_center.y
			+ (float(landing_scene.get("landing_screen_y")) - 0.5)
			* viewport_size.y / camera.zoom.y
		)
		passed = _require(
			background.texture.resource_path == variant["background_texture"]
			and landing_pad.global_position.is_equal_approx(expected_landing)
			and marker.global_position.is_equal_approx(landing_pad.global_position)
			and landing_scene.get("ship_landing_offset") == Vector2.ZERO
			and marker.scale.x <= 0.1
			and marker.scale.y <= 0.1,
			"Planet background, landing marker, or parked ship position was incorrect."
		)
		landing_scene.free()
		if not passed:
			return false

	var world_scene := load("res://Scenes/World/node_2d.tscn") as PackedScene
	if not _require(world_scene != null, "The active world scene could not be loaded."):
		return false
	var world := world_scene.instantiate()
	for planet_name: String in ["Exodise", "Metch"]:
		var world_planet := world.get_node_or_null(planet_name) as Node2D
		if not _require(
			is_instance_valid(world_planet)
			and str(world_planet.get("planet_id")) == "planet_" + planet_name.to_lower(),
			"The new planet %s was not added to the active world." % planet_name
		):
			world.free()
			return false
	world.free()
	return true


func _test_galaxy_map_planet_positions() -> bool:
	var planet_scene := load("res://Scenes/Planets/planet1.tscn") as PackedScene
	var map_scene := load("res://Scenes/UI/HUD/GalaxyMap.tscn") as PackedScene
	if not _require(
		planet_scene != null and map_scene != null,
		"Planet or galaxy map scene could not be loaded."
	):
		return false

	var live_planet := planet_scene.instantiate() as Node2D
	live_planet.set("planet_id", "map_position_regression")
	live_planet.global_position = Vector2(1234.0, -5678.0)
	add_child(live_planet)

	var map_instance := map_scene.instantiate()
	add_child(map_instance)
	var map_display := map_instance.get_node("MapDisplay")
	var database := Node.new()
	database.set_script(load("res://Scripts/Exploration/exploration_database.gd"))
	database.set("discovered_planets", {"map_position_regression": {}})
	var normalized_records: Array = database.call("get_discovered_planets")
	var normalized_record: Dictionary = normalized_records[0] if not normalized_records.is_empty() else {}
	var test_planets: Array[Dictionary] = [normalized_record]
	map_display.set("planets", test_planets)
	var passed := _require(
		normalized_record.get("id", "") == "map_position_regression"
		and normalized_record.has("class"),
		"Legacy empty planet records did not recover their ID and planet type."
	)
	if passed:
		var recovered_position: Vector2 = map_display.call(
			"_record_position",
			normalized_record
		)
		passed = _require(
			recovered_position.is_equal_approx(live_planet.global_position),
			"Legacy empty planet record did not resolve to the live planet position."
		)
	if passed:
		var planet_sprite := live_planet.get_node("PlanetSprite") as Sprite2D
		var map_zoom := float(map_display.get("zoom"))
		var expected_planet_size := (
			Vector2(planet_sprite.texture.get_size())
			* planet_sprite.global_scale.abs()
			* map_zoom
		)
		var rendered_planet_size: Vector2 = map_display.call(
			"_planet_display_size",
			normalized_record
		)
		passed = _require(
			rendered_planet_size.is_equal_approx(expected_planet_size),
			"Planet map artwork did not scale with its world sprite size and map zoom."
		)

	var discovered_record := {
		"id": "map_position_regression",
		"class": "Terrestrial",
		"x": 0.0,
		"y": 0.0
	}
	var mapped_position: Vector2 = map_display.call("_record_position", discovered_record)
	if passed:
		passed = _require(
			mapped_position.is_equal_approx(live_planet.global_position),
			"Discovered planet did not use its actual world position on the map."
		)

	var waypoint_record := {"id": "test_waypoint", "x": 12.0, "y": 34.0}
	var waypoint_position: Vector2 = map_display.call("_record_position", waypoint_record)
	if passed:
		passed = _require(
			waypoint_position == Vector2(12.0, 34.0),
			"Planet location correction changed saved waypoint coordinates."
		)
	if passed:
		map_display.set("zoom", 0.05)
		map_display.set("map_center", live_planet.global_position)
		map_display.call("_layout", map_display.get_viewport_rect().size)
		var planet_screen_position: Vector2 = map_display.call(
			"_planet_screen_position",
			normalized_record
		)
		var hits: Array = map_display.call(
			"_hit_candidates",
			planet_screen_position + Vector2(20.0, 0.0)
		)
		passed = _require(
			not hits.is_empty() and hits[0].get("kind", "") == "planet",
			"Scaled planet artwork could not be selected away from its center."
		)

	map_instance.free()
	database.free()
	live_planet.free()
	return passed


func _require(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("GAMEPLAY SYSTEMS TEST FAILED: " + message)
	return false
