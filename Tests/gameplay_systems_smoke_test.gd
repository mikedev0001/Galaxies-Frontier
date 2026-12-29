extends Node


func _ready() -> void:
	var passed := await _test_player_health()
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
