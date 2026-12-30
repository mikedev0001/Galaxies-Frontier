extends Node

const CHAPTER_SCENE: PackedScene = preload("res://Scenes/Campaign/ChapterOne.tscn")
const PLAYER_BULLET_SCENE: PackedScene = preload("res://Scenes/Player/bullet.tscn")
const MAX_RUNTIME_SECONDS: float = 180.0

var chapter: Node2D
var story: ChapterOneController
var mission_controller: CampaignMissionController
var _elapsed: float = 0.0
var _mission_one_driven: bool = false
var _mission_two_driven: bool = false
var _mission_three_driven: bool = false
var _saw_armada_pursuit: bool = false
var _saw_armada_reverse_orbit: bool = false
var _armada_start_positions: Array[Vector2] = []
var _armada_start_rotations: Array[float] = []
var _armada_observation_time: float = 0.0
var _saw_armada_cinematic_flight: bool = false
var _saw_armada_sprite_alignment: bool = false
var _saw_flagship_facing_resistance_ship: bool = false
var _saw_flagship_engine_thrust: bool = false
var _saw_navigation_target: bool = false
var _saw_wormhole_warp: bool = false
var _saw_wormhole_entered: bool = false
var _wormhole_start_position: Vector2 = Vector2.ZERO
var _saw_flagship_reveal_start: bool = false
var _saw_flagship_reveal_complete: bool = false
var _saw_battleship_camera_focus: bool = false
var _saw_battleship_focus_during_radio: bool = false
var _saw_cutscene_hud_hidden: bool = false
var _saw_camera_return_to_player: bool = false
var _saw_opening_hostiles_targeting_fleet: bool = false
var _opening_hostiles_cleared: bool = false
var _mission_kill_events: Array[int] = []
var _finished: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	chapter = CHAPTER_SCENE.instantiate() as Node2D
	story = chapter.get_node("StoryController") as ChapterOneController
	mission_controller = chapter.get_node("StoryController/MissionController") as CampaignMissionController
	story.intro_page_duration = 1.0
	story.chapter_one_completed.connect(_on_chapter_completed)
	story.anomaly_entered.connect(func() -> void: _saw_wormhole_entered = true)
	story.flagship_reveal_started.connect(func() -> void: _saw_flagship_reveal_start = true)
	story.flagship_reveal_completed.connect(func() -> void: _saw_flagship_reveal_complete = true)
	mission_controller.mission_two_enemy_destroyed.connect(
		func(kills: int, _total: int, _position: Vector2) -> void: _mission_kill_events.append(kills)
	)
	call_deferred("_add_chapter_to_scene_tree")


func _add_chapter_to_scene_tree() -> void:
	get_tree().root.add_child(chapter)
	get_tree().current_scene = chapter


func _drive_mission_two_targets() -> void:
	if not _require(story.mission_targets.size() == 5, "Mission Two did not deploy exactly five targets."):
		_finish_test(false, "Mission Two target count was invalid.")
		return
	if not _require(story.spawned_hostiles.size() == 5, "Mission Two included leftover opening fighters."):
		_finish_test(false, "Mission Two had untracked fighters.")
		return

	var targets: Array[Node2D] = story.mission_targets.duplicate()
	for target: Node2D in targets:
		if not is_instance_valid(target):
			_finish_test(false, "A designated fighter disappeared before the test could destroy it.")
			return
		var bullet: Area2D = PLAYER_BULLET_SCENE.instantiate() as Area2D
		bullet.set("damage", 100000.0)
		story.world.add_child(bullet)
		bullet.call("_on_body_entered", target)
		await get_tree().process_frame


func _process(delta: float) -> void:
	if _finished or not is_instance_valid(story):
		return
	_elapsed += delta
	if _elapsed > MAX_RUNTIME_SECONDS:
		_finish_test(false, "Campaign did not reach its ending before the test timeout.")
		return

	if story.story_state == ChapterOneController.StoryState.FLAGSHIP_CINEMATIC:
		_track_flagship_armada_flight(delta)
		_track_flagship_facing()
	elif story.story_state == ChapterOneController.StoryState.SPATIAL_ANOMALY:
		var star_layer: Node = story.world.get_node_or_null("StarLayer")
		var material_value: Variant
		if is_instance_valid(star_layer):
			material_value = star_layer.get("star_material")
		if (
			material_value is ShaderMaterial
			and float((material_value as ShaderMaterial).get_shader_parameter("warp_strength")) > 0.2
			and story.player.global_position.distance_to(_wormhole_start_position) > 50.0
		):
			_saw_wormhole_warp = true
	elif (
		(
			story.story_state == ChapterOneController.StoryState.MISSION_ONE
			or story.story_state == ChapterOneController.StoryState.MISSION_THREE
		)
		and is_instance_valid(mission_controller.objective_marker)
		and story.hud.navigation_target == mission_controller.objective_marker
	):
		_saw_navigation_target = true

	if story.story_state == ChapterOneController.StoryState.MISSION_ONE and not _mission_one_driven:
		_opening_hostiles_cleared = story.spawned_hostiles.is_empty()
		if not _require(_opening_hostiles_cleared, "Opening fighters remained as untracked enemies after the cutscene."):
			_finish_test(false, "Opening fighters were not cleared.")
			return
		if not is_instance_valid(mission_controller.objective_marker):
			return
		_mission_one_driven = true
		_move_player_to(mission_controller.objective_marker.global_position)
	elif story.story_state == ChapterOneController.StoryState.MISSION_TWO and not _mission_two_driven:
		_mission_two_driven = true
		call_deferred("_drive_mission_two_targets")
	elif story.story_state == ChapterOneController.StoryState.MISSION_THREE and not _mission_three_driven:
		if not _require(
			_saw_armada_cinematic_flight,
			"Flagship armada remained frozen instead of orbiting and turning during the reveal."
		):
			_finish_test(false, "Flagship armada cinematic flight was not visible.")
			return
		if not _require(
			_saw_flagship_facing_resistance_ship,
			"Flagship did not turn toward the green resistance destroyer."
		):
			_finish_test(false, "Flagship did not face its intended target.")
			return
		if not _require(
			_saw_flagship_engine_thrust,
			"Flagship arrival did not show engine thrust."
		):
			_finish_test(false, "Flagship movement had no visible propulsion.")
			return
		if not is_instance_valid(mission_controller.objective_marker):
			return
		if not _require(
			story.spawned_hostiles.size() == 16,
			"Flagship reveal did not create the full 16-fighter armada."
		):
			_finish_test(false, "The flagship armada was incomplete.")
			return
		if not _require(
			mission_controller.objective_marker.objective_label == "EXTRACTION WORMHOLE",
			"Mission Three did not direct the player to the extraction wormhole."
		):
			_finish_test(false, "Wormhole objective was incorrect.")
			return
		var player_forward: Vector2 = Vector2.UP.rotated(story.player.global_rotation)
		var flagship_offset: Vector2 = story.varkon_flagship.global_position - story.player.global_position
		if not _require(
			flagship_offset.dot(player_forward) < 0.0,
			"The mothership did not remain behind the player on the extraction route."
		):
			_finish_test(false, "The armada was staged on the extraction route.")
			return
		var all_hostiles_pursue_player: bool = true
		for hostile: Node2D in story.spawned_hostiles:
			hostile.call("_update_targeting")
			if hostile.get("target") != story.player:
				all_hostiles_pursue_player = false
				break
		_saw_armada_pursuit = all_hostiles_pursue_player
		if not _require(_saw_armada_pursuit, "Armada fighters did not target the player during the escape."):
			_finish_test(false, "Player pursuit was not enabled.")
			return
		_mission_three_driven = true
		_wormhole_start_position = (
			mission_controller.objective_marker.global_position
			+ Vector2(400.0, 0.0)
		)
		_move_player_to(_wormhole_start_position)

	if story.story_state == ChapterOneController.StoryState.OPENING_CINEMATIC:
		if story.spawned_hostiles.size() == 2:
			var all_hostiles_target_fleet: bool = true
			for hostile: Node2D in story.spawned_hostiles:
				var hostile_target: Node2D = hostile.get("target") as Node2D
				if (
					not is_instance_valid(hostile_target)
					or not hostile_target.is_in_group("campaign_friendly_ships")
				):
					all_hostiles_target_fleet = false
					break
			if all_hostiles_target_fleet:
				_saw_opening_hostiles_targeting_fleet = true
		if (
			is_instance_valid(story.friendly_battleship)
			and story.camera.global_position.distance_to(story.friendly_battleship.global_position) < 500.0
		):
			_saw_battleship_camera_focus = true
			if (
				story.radio._sequence_active
				and story.camera.global_position.distance_to(story.friendly_battleship.global_position) < 500.0
			):
				_saw_battleship_focus_during_radio = true
			var hidden_huds: bool = true
			for hud_node: Node in story.normal_hud_nodes:
				if hud_node is CanvasLayer and (hud_node as CanvasLayer).visible:
					hidden_huds = false
				elif hud_node is CanvasItem and (hud_node as CanvasItem).visible:
					hidden_huds = false
			_saw_cutscene_hud_hidden = hidden_huds
	elif story.story_state == ChapterOneController.StoryState.MISSION_ONE and not _saw_camera_return_to_player:
		_saw_camera_return_to_player = true
		if not story.camera.position.is_equal_approx(story._camera_base_position):
			_finish_test(false, "Camera did not return to its player-centered position after the ship reveal.")
			return
		for hud_node: Node in story.normal_hud_nodes:
			if hud_node is CanvasLayer and not (hud_node as CanvasLayer).visible:
				_finish_test(false, "Player HUD remained hidden after the opening cutscene.")
				return
			if hud_node is CanvasItem and not (hud_node as CanvasItem).visible:
				_finish_test(false, "Player HUD remained hidden after the opening cutscene.")
				return


func _track_flagship_armada_flight(delta: float) -> void:
	if story.spawned_hostiles.size() != 16:
		return
	if _armada_start_positions.is_empty():
		for hostile: Node2D in story.spawned_hostiles:
			_armada_start_positions.append(hostile.global_position)
			_armada_start_rotations.append(hostile.global_rotation)
		return
	if _saw_armada_cinematic_flight:
		return

	_armada_observation_time += delta
	if _armada_observation_time < 0.75:
		return

	var moved_and_turned: bool = false
	var engine_flame_visible: bool = false
	var sprites_follow_flight: bool = false
	var orbit_reversed: bool = false
	for index: int in range(story.spawned_hostiles.size()):
		var hostile: Node2D = story.spawned_hostiles[index]
		if not is_instance_valid(hostile):
			continue
		var position_changed: bool = (
			hostile.global_position.distance_to(_armada_start_positions[index]) > 60.0
		)
		var rotation_changed: bool = (
			absf(angle_difference(hostile.global_rotation, _armada_start_rotations[index])) > 0.06
		)
		if position_changed and rotation_changed:
			moved_and_turned = true
		var initial_radial: Vector2 = (
			_armada_start_positions[index]
			- story.varkon_flagship.global_position
		)
		var current_radial: Vector2 = (
			hostile.global_position
			- story.varkon_flagship.global_position
		)
		if (
			initial_radial.length_squared() > 1.0
			and current_radial.length_squared() > 1.0
			and angle_difference(initial_radial.angle(), current_radial.angle()) < -0.02
		):
			orbit_reversed = true
		if hostile is CharacterBody2D and (hostile as CharacterBody2D).velocity.length_squared() > 1.0:
			var fighter_sprite: Sprite2D = hostile.get_node_or_null("ShipSprite") as Sprite2D
			var sprite_forward: Vector2 = Vector2.UP
			if is_instance_valid(fighter_sprite):
				if fighter_sprite.flip_v:
					sprite_forward = Vector2.DOWN
				sprite_forward = sprite_forward.rotated(
					hostile.global_rotation + fighter_sprite.rotation
				)
			var flight_direction: Vector2 = (hostile as CharacterBody2D).velocity.normalized()
			if sprite_forward.normalized().dot(flight_direction) > 0.95:
				sprites_follow_flight = true
		var flame: Polygon2D = hostile.get_node_or_null("EngineFlame") as Polygon2D
		if is_instance_valid(flame) and flame.visible:
			engine_flame_visible = true

	_saw_armada_sprite_alignment = sprites_follow_flight
	_saw_armada_reverse_orbit = orbit_reversed
	_saw_armada_cinematic_flight = (
		moved_and_turned
		and engine_flame_visible
		and _saw_armada_sprite_alignment
	)


func _track_flagship_facing() -> void:
	if not is_instance_valid(story.varkon_flagship):
		return
	var engine_flame: Polygon2D = story.varkon_flagship.get_node_or_null(
		"EngineFlameUpper"
	) as Polygon2D
	if is_instance_valid(engine_flame) and engine_flame.visible:
		_saw_flagship_engine_thrust = true
	if not is_instance_valid(story.resistance_destroyer):
		return
	var to_resistance_ship: Vector2 = story.varkon_flagship.global_position.direction_to(
		story.resistance_destroyer.global_position
	)
	var mothership_forward: Vector2 = Vector2.LEFT.rotated(
		story.varkon_flagship.global_rotation
	)
	if mothership_forward.dot(to_resistance_ship) > 0.85:
		_saw_flagship_facing_resistance_ship = true


func _move_player_to(world_position: Vector2) -> void:
	if not is_instance_valid(story.player):
		_finish_test(false, "Player ship disappeared during the campaign.")
		return
	story.player.global_position = world_position
	story.player.velocity = Vector2.ZERO
	story.player.set("ship_velocity", Vector2.ZERO)


func _on_chapter_completed() -> void:
	var passed: bool = true
	passed = _require(_mission_one_driven, "Mission One was not reached.") and passed
	passed = _require(_mission_two_driven and mission_controller.mission_two_kills == 5, "Mission Two did not complete with exactly five kills.") and passed
	passed = _require(_mission_kill_events == [1, 2, 3, 4, 5], "Player projectile kills did not advance the counter from 1/5 through 5/5.") and passed
	passed = _require(_opening_hostiles_cleared, "Opening hostiles were not cleared before player control.") and passed
	passed = _require(_saw_opening_hostiles_targeting_fleet, "Opening hostiles targeted the player instead of the resistance fleet.") and passed
	passed = _require(_saw_flagship_reveal_start and _saw_flagship_reveal_complete, "Flagship reveal did not run to completion.") and passed
	var orbital_formation: Node = story.varkon_flagship.get_node("OrbitalFormation")
	var orbiting_ships: Array = orbital_formation.get("orbiting_ships")
	passed = _require(
		not bool(orbital_formation.get("enabled"))
		and int(orbital_formation.get("ship_count")) == 0
		and orbiting_ships.is_empty(),
		"Campaign flagship unexpectedly spawned sandbox interceptors."
	) and passed
	passed = _require(_saw_battleship_camera_focus, "Opening cutscene camera did not show the resistance battleship.") and passed
	passed = _require(_saw_battleship_focus_during_radio, "Opening cutscene camera left the battleship before its radio dialogue ended.") and passed
	passed = _require(_saw_cutscene_hud_hidden, "Sandbox HUD layers remained visible during the ship reveal.") and passed
	passed = _require(_saw_camera_return_to_player, "Opening cutscene camera did not return to the player.") and passed
	passed = _require(_mission_three_driven and _saw_armada_pursuit, "Mission Three did not start an active armada pursuit.") and passed
	passed = _require(_saw_armada_cinematic_flight, "Flagship armada did not move and turn during the reveal.") and passed
	passed = _require(_saw_armada_reverse_orbit, "Flagship fighters did not orbit in the reversed direction.") and passed
	passed = _require(_saw_armada_sprite_alignment, "Flagship fighters did not face their actual travel direction.") and passed
	passed = _require(_saw_flagship_facing_resistance_ship, "Flagship did not face the green resistance ship.") and passed
	passed = _require(_saw_flagship_engine_thrust, "Flagship engine thrust was not visible.") and passed
	passed = _require(_saw_navigation_target, "HUD did not track an active campaign objective.") and passed
	passed = _require(_saw_wormhole_warp, "Wormhole transit did not stretch the starfield while moving the player.") and passed
	passed = _require(_saw_wormhole_entered, "Player did not enter the extraction wormhole.") and passed
	var exit_planet: Node2D = story.world.get_node("Exodise") as Node2D
	var expected_exit: Vector2 = exit_planet.global_position + story.wormhole_exit_offset
	passed = _require(
		story.player.global_position.distance_to(expected_exit) < 1.0,
		"Player did not arrive at the configured Exodise orbital exit."
	) and passed
	passed = _require(story.get_flagship_attack_started(), "Extraction approach did not trigger the flagship attack.") and passed
	passed = _require(
		story.world.get_node_or_null("VarkonHangarGate") == null,
		"The removed hangar reveal is still present."
	) and passed
	passed = _require(story.story_state == ChapterOneController.StoryState.CHAPTER_COMPLETE, "Chapter did not reach its completed state.") and passed
	_finish_test(passed, "Campaign completion assertions failed.")


func _require(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("CHAPTER ONE STORY TEST: " + message)
	return false


func _finish_test(passed: bool, failure_message: String) -> void:
	if _finished:
		return
	_finished = true
	if passed:
		print("CHAPTER ONE STORY TEST PASSED")
	else:
		push_error("CHAPTER ONE STORY TEST FAILED: " + failure_message)
	if is_instance_valid(chapter):
		chapter.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if passed else 1)
