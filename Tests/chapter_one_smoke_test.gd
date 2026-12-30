extends Node

class FakeMissionTarget:
	extends Node2D

	signal health_changed(health: float, maximum_health: float, armor: float, maximum_armor: float)

	var is_destroyed: bool = false

	func destroy() -> void:
		is_destroyed = true
		health_changed.emit(0.0, 100.0, 0.0, 0.0)


const PLAYER_SCENE: PackedScene = preload("res://Scenes/Player/PlayerShip.tscn")
const CHAPTER_SCENE: PackedScene = preload("res://Scenes/Campaign/ChapterOne.tscn")
const PLAYER_BULLET_SCENE: PackedScene = preload("res://Scenes/Player/bullet.tscn")
const ENEMY_FIGHTER_AI: Script = preload("res://Scripts/Enemies/Fighter/enemy_fighter_ai.gd")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var passed: bool = await _test_intro_text_layout()
	if passed:
		passed = _test_navigation_arrow_geometry()
	if passed:
		passed = await _test_mission_progression()
	if passed:
		passed = await _test_campaign_friendly_targeting()
	if passed:
		passed = await _test_campaign_player_safety()
	if passed:
		passed = await _test_audio_fallback_and_subtitles()
	if passed:
		passed = await _test_chapter_world_isolation()

	for child: Node in get_children():
		child.queue_free()
	await get_tree().process_frame
	if passed:
		print("CHAPTER ONE TEST PASSED")
		get_tree().quit()
	else:
		get_tree().quit(1)


func _test_intro_text_layout() -> bool:
	var hud := ChapterOneHUD.new()
	hud.size = Vector2(1130.0, 720.0)
	add_child(hud)
	await get_tree().process_frame

	var text_area: Rect2 = hud._get_centered_text_area(hud.size)
	if not _require(
		text_area.position.x < hud.size.x * 0.5 and text_area.end.x <= hud.size.x,
		"Intro text area is not centered within the viewport."
	):
		return false

	var font: Font = ThemeDB.fallback_font
	var lines: PackedStringArray = hud._wrap_text_to_width(
		font,
		"THE VARKON EMPIRE, THE LARGEST MILITARY POWER, CONTINUES ITS BRUTAL ADVANCE TO DEVOUR INDEPENDENT SYSTEMS AND SEIZE THEIR RESOURCES.",
		text_area.size.x,
		16
	)
	for line: String in lines:
		if not _require(
			font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 16).x <= text_area.size.x,
			"An intro paragraph line exceeds its available text width."
		):
			return false

	hud.queue_free()
	await get_tree().process_frame
	return true


func _test_navigation_arrow_geometry() -> bool:
	var hud := ChapterOneHUD.new()
	var viewport_size := Vector2(800.0, 600.0)
	var left_target := Vector2(-100.0, 250.0)
	var left_arrow: Dictionary = hud._get_navigation_arrow_geometry(
		left_target,
		viewport_size
	)
	if not _require(
		bool(left_arrow.get("visible", false))
		and is_equal_approx(
			Vector2(left_arrow["position"]).x,
			ChapterOneHUD.NAVIGATION_EDGE_MARGIN
		)
		and Vector2(left_arrow["direction"]).dot(
			(left_target - viewport_size * 0.5).normalized()
		) > 0.99,
		"Off-screen objective arrow did not move to the correct screen edge."
	):
		hud.free()
		return false

	var on_screen_target := Vector2(600.0, 300.0)
	var on_screen_arrow: Dictionary = hud._get_navigation_arrow_geometry(
		on_screen_target,
		viewport_size
	)
	hud.free()
	return _require(
		not bool(on_screen_arrow.get("visible", true)),
		"Navigation arrow remained visible while the objective was on screen."
	)


func _test_mission_progression() -> bool:
	var mission := CampaignMissionController.new()
	add_child(mission)
	var player := Node2D.new()
	add_child(player)
	var waypoint := CampaignObjectiveMarker.new()
	waypoint.global_position = Vector2(1200.0, 0.0)
	add_child(waypoint)

	var waypoint_events: Array[int] = []
	mission.mission_one_waypoint_reached.connect(func() -> void: waypoint_events.append(1))
	if not _require(mission.begin_mission_one(player, waypoint), "Mission One did not start."):
		return false
	player.global_position = waypoint.global_position
	mission._process(0.0)
	mission._process(0.0)
	if not _require(waypoint_events.size() == 1, "Waypoint arrival was not idempotent."):
		return false

	var targets: Array[Node] = []
	var fake_targets: Array[FakeMissionTarget] = []
	for _index: int in range(5):
		var target := FakeMissionTarget.new()
		add_child(target)
		targets.append(target)
		fake_targets.append(target)
	var untracked_target := FakeMissionTarget.new()
	add_child(untracked_target)

	var kill_counts: Array[int] = []
	var completion_events: Array[int] = []
	mission.mission_two_enemy_destroyed.connect(
		func(kills: int, _total: int, _position: Vector2) -> void: kill_counts.append(kills)
	)
	mission.mission_two_completed.connect(func() -> void: completion_events.append(1))
	if not _require(mission.begin_mission_two(targets), "Mission Two did not accept its five targets."):
		return false
	untracked_target.destroy()
	if not _require(mission.mission_two_kills == 0, "An undesignated fighter changed the kill counter."):
		return false

	for target: FakeMissionTarget in fake_targets:
		target.destroy()
		target.destroy()
	if not _require(kill_counts == [1, 2, 3, 4, 5], "Designated kills were missed or counted more than once."):
		return false
	if not _require(completion_events.size() == 1, "Destroying the fifth target did not complete Mission Two exactly once."):
		return false

	var escape_marker := CampaignObjectiveMarker.new()
	escape_marker.global_position = Vector2(7000.0, 0.0)
	add_child(escape_marker)
	var approach_events: Array[int] = []
	var escape_events: Array[int] = []
	mission.escape_approach_reached.connect(func() -> void: approach_events.append(1))
	mission.escape_waypoint_reached.connect(func() -> void: escape_events.append(1))
	if not _require(mission.begin_mission_three(player, escape_marker), "Extraction did not start after Mission Two."):
		return false
	if not _require(
		mission.phase == CampaignMissionController.Phase.MISSION_THREE,
		"Extraction did not become the active Mission Three objective."
	):
		return false
	player.global_position = escape_marker.global_position + Vector2(1000.0, 0.0)
	mission._process(0.0)
	mission._process(0.0)
	if not _require(approach_events.size() == 1 and escape_events.is_empty(), "Escape approach event fired at the wrong distance or repeated."):
		return false
	player.global_position = escape_marker.global_position + Vector2(400.0, 0.0)
	mission._process(0.0)
	mission._process(0.0)
	if not _require(
		escape_events.size() == 1 and mission.phase == CampaignMissionController.Phase.COMPLETE,
		"Extraction completion was not idempotent."
	):
		return false

	mission.queue_free()
	return true


func _test_campaign_friendly_targeting() -> bool:
	var player := Node2D.new()
	player.add_to_group("player")
	player.global_position = Vector2(40.0, 0.0)
	add_child(player)

	var friendly := CampaignFleetShip.new()
	friendly.global_position = Vector2(220.0, 0.0)
	add_child(friendly)
	await get_tree().process_frame

	var campaign_enemy: CharacterBody2D = ENEMY_FIGHTER_AI.new() as CharacterBody2D
	add_child(campaign_enemy)
	campaign_enemy.call("set_campaign_targeting_enabled", true)
	campaign_enemy.call("_update_targeting")
	if not _require(
		campaign_enemy.get("target") == friendly,
		"Campaign enemy chose the nearby player instead of a resistance ship."
	):
		return false
	campaign_enemy.call("set_campaign_player_priority", true)
	campaign_enemy.call("_update_targeting")
	if not _require(
		campaign_enemy.get("target") == player,
		"Campaign pursuit mode did not prioritize the player."
	):
		return false
	campaign_enemy.call("set_campaign_player_priority", false)
	campaign_enemy.call("_update_targeting")
	if not _require(
		campaign_enemy.get("target") == friendly,
		"Campaign enemies did not return to fleet-first targeting."
	):
		return false
	campaign_enemy.call("set_target", player)
	campaign_enemy.set("current_state", 0)
	campaign_enemy.velocity = Vector2.UP * 200.0
	campaign_enemy.rotation = 0.0
	campaign_enemy.call("_face_combat_target", 1.0)
	if not _require(
		absf(campaign_enemy.rotation) < 0.01,
		"Fighter turned toward its target instead of following its flight path."
	):
		return false
	campaign_enemy.set("current_state", 2)
	campaign_enemy.rotation = 0.0
	campaign_enemy.call("_face_combat_target", 1.0)
	if not _require(
		absf(angle_difference(campaign_enemy.rotation, PI * 0.5)) < 0.01,
		"Fighter did not face its target during an attack run."
	):
		return false
	var visible_fighter_scene: PackedScene = load("res://Scenes/Enemies/Fighter/enemy_fighter.tscn")
	if not _require(visible_fighter_scene != null, "Enemy fighter scene could not be loaded."):
		return false
	var visible_fighter: CharacterBody2D = visible_fighter_scene.instantiate() as CharacterBody2D
	add_child(visible_fighter)
	await get_tree().process_frame
	visible_fighter.set_physics_process(false)
	visible_fighter.call("set_target", player)
	visible_fighter.set("current_state", 0)
	visible_fighter.rotation = 0.0
	visible_fighter.velocity = Vector2.UP * float(visible_fighter.get("maximum_speed"))
	visible_fighter.call("_face_combat_target", 1.0)
	var visible_sprite: Sprite2D = visible_fighter.get_node("ShipSprite") as Sprite2D
	if not _require(
		absf(angle_difference(visible_sprite.global_rotation, 0.0)) < 0.01,
		"Rendered enemy sprite did not align with its flight direction."
	):
		visible_fighter.queue_free()
		return false
	visible_fighter.set("current_state", 2)
	visible_fighter.rotation = 0.0
	visible_fighter.call("_face_combat_target", 1.0)
	if not _require(
		absf(angle_difference(visible_sprite.global_rotation, PI * 0.5)) < 0.01,
		"Rendered enemy sprite did not face its target during an attack run."
	):
		visible_fighter.queue_free()
		return false
	var engine_flame: Polygon2D = visible_fighter.get_node("EngineFlame") as Polygon2D
	var engine_core: Polygon2D = visible_fighter.get_node("EngineCore") as Polygon2D
	visible_fighter.velocity = Vector2.RIGHT * float(visible_fighter.get("maximum_speed"))
	visible_fighter.call("_update_engine_effects", 0.1)
	if not _require(
		engine_flame.visible and engine_core.visible,
		"Moving enemy fighter did not show its engine thrust."
	):
		visible_fighter.queue_free()
		return false
	visible_fighter.queue_free()

	var sandbox_enemy: CharacterBody2D = ENEMY_FIGHTER_AI.new() as CharacterBody2D
	add_child(sandbox_enemy)
	sandbox_enemy.call("_update_targeting")
	if not _require(
		sandbox_enemy.get("target") == player,
		"Campaign targeting changed the normal sandbox target selection."
	):
		return false

	var bullet: Area2D = PLAYER_BULLET_SCENE.instantiate() as Area2D
	bullet.set("campaign_target", friendly)
	bullet.set("speed", 1000.0)
	bullet.global_position = Vector2.ZERO
	add_child(bullet)
	bullet.call("_physics_process", 0.25)
	if not _require(
		bullet.is_queued_for_deletion() and friendly.modulate == Color("#FF304F"),
		"Campaign fire did not visibly hit its resistance-ship target."
	):
		return false

	campaign_enemy.queue_free()
	sandbox_enemy.queue_free()
	bullet.queue_free()
	friendly.queue_free()
	player.queue_free()
	await get_tree().process_frame
	return true


func _test_campaign_player_safety() -> bool:
	var player: CharacterBody2D = PLAYER_SCENE.instantiate() as CharacterBody2D
	if not _require(is_instance_valid(player), "Player ship scene could not be instantiated."):
		return false
	add_child(player)
	await get_tree().process_frame
	player.call("set_campaign_survival_enabled", true)
	player.set("current_health", 5.0)
	var destroyed_events: Array[int] = []
	player.connect("ship_destroyed", func() -> void: destroyed_events.append(1))
	player.call("take_damage", 100.0)
	if not _require(float(player.get("current_health")) == 1.0, "Campaign survival did not leave the player ship alive."):
		return false
	if not _require(not bool(player.get("is_destroyed")) and destroyed_events.is_empty(), "Campaign damage invoked normal ship destruction."):
		return false
	player.call("set_campaign_controls_enabled", false)
	if not _require(not bool(player.get("campaign_controls_enabled")), "Cinematic controls were not locked."):
		return false
	player.call("set_campaign_controls_enabled", true)
	if not _require(bool(player.get("campaign_boost_enabled")), "Campaign boost was not enabled with normal controls."):
		return false
	if not _require(InputMap.has_action("campaign_boost"), "Campaign boost is missing its input mapping."):
		return false
	Input.action_press("campaign_boost")
	var boost_multiplier: float = float(player.call("_get_campaign_boost_multiplier"))
	Input.action_release("campaign_boost")
	if not _require(is_equal_approx(boost_multiplier, 1.85), "Holding X did not increase campaign thrust."):
		return false
	player.call("set_campaign_propulsion_enabled", false)
	if not _require(not bool(player.get("campaign_boost_enabled")), "Boost remained active after propulsion failed."):
		return false
	player.queue_free()
	await get_tree().process_frame
	return true


func _test_audio_fallback_and_subtitles() -> bool:
	var audio := ChapterOneAudioDirector.new()
	add_child(audio)
	await get_tree().process_frame
	if not _require(AudioServer.get_bus_index("ChapterRadio") >= 0, "Radio filtering bus was not created."):
		return false
	if not _require(not audio.play_event("player_galactic_shot"), "Missing audio was reported as successfully played."):
		return false

	var hud := ChapterOneHUD.new()
	hud.size = Vector2(1280.0, 720.0)
	add_child(hud)
	var radio := RadioDialogueController.new()
	radio.hud = hud
	radio.audio = audio
	add_child(radio)
	var displayed_subtitles: Array[String] = []
	var completed_transmissions: Array[int] = []
	radio.transmission_started.connect(
		func(_speaker: String, subtitle: String) -> void:
			if hud.radio_subtitle == subtitle:
				displayed_subtitles.append(subtitle)
	)
	radio.transmission_finished.connect(
		func(_speaker: String) -> void: completed_transmissions.append(1)
	)
	radio.play_sequence([
		{
			"speaker_id": "SUPPORT",
			"voice_id": "flagship_tarik",
			"subtitle": "Subtitle remains available without voice audio.",
			"duration": 0.25,
			"start_sound": false
		}
	])
	radio.play_sequence([
		{
			"speaker_id": "LOW PRIORITY",
			"subtitle": "Low priority transmission.",
			"duration": 0.25,
			"priority": 1,
			"start_sound": false
		}
	])
	radio.play_sequence([
		{
			"speaker_id": "HIGH PRIORITY",
			"subtitle": "High priority transmission.",
			"duration": 0.25,
			"priority": 5,
			"start_sound": false
		}
	])
	while completed_transmissions.size() < 3:
		await radio.transmission_finished
	await get_tree().create_timer(0.3).timeout
	if not _require(
		displayed_subtitles == [
			"Subtitle remains available without voice audio.",
			"High priority transmission.",
			"Low priority transmission."
		],
		"Radio priority order or subtitle fallback was incorrect."
	):
		return false

	radio.queue_free()
	hud.queue_free()
	audio.queue_free()
	await get_tree().process_frame
	if not _require(AudioServer.get_bus_index("ChapterRadio") == -1, "Temporary radio bus was not removed on cleanup."):
		return false
	return true


func _test_chapter_world_isolation() -> bool:
	var scene_root: Window = get_tree().root
	if scene_root.has_meta("active_save_slot"):
		scene_root.remove_meta("active_save_slot")
	var chapter: Node2D = CHAPTER_SCENE.instantiate() as Node2D
	var story: ChapterOneController = chapter.get_node("StoryController") as ChapterOneController
	story.auto_start = false
	scene_root.add_child(chapter)
	await get_tree().process_frame
	if not _require(bool(scene_root.get_meta("chapter_one_mode", false)), "Chapter mode was not established before world initialization."):
		return false
	if not _require(not scene_root.has_meta("active_save_slot"), "Campaign startup claimed a sandbox save slot."):
		return false
	if not _require(get_tree().get_nodes_in_group("regional_enemy_units").is_empty(), "Sandbox regional patrols spawned inside the campaign."):
		return false
	chapter.queue_free()
	await get_tree().process_frame
	if not _require(not scene_root.has_meta("chapter_one_mode"), "Chapter mode was not cleared on scene exit."):
		return false
	return true


func _require(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("CHAPTER ONE TEST: " + message)
	return false
