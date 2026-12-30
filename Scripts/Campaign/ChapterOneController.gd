extends Node
class_name ChapterOneController

signal story_state_changed(state: int)
signal flagship_reveal_started
signal flagship_reveal_completed
signal player_flagship_hit
signal player_systems_failed
signal anomaly_entered
signal chapter_one_completed

enum StoryState {
	INTRO,
	OPENING_CINEMATIC,
	MISSION_ONE,
	MISSION_TWO,
	FLAGSHIP_CINEMATIC,
	MISSION_THREE,
	FINAL_ATTACK,
	SHIP_FAILURE,
	SPATIAL_ANOMALY,
	CHAPTER_COMPLETE
}

const FRIENDLY_SHIP_SCENE: PackedScene = preload("res://Scenes/Campaign/CampaignFleetShip.tscn")
const CAPITAL_SHIP_SCENE: PackedScene = preload("res://Scenes/Campaign/CampaignCapitalShip.tscn")
const VARKON_MOTHERSHIP_SCENE: PackedScene = preload("res://Scenes/Enemies/Mothership/enemy_mothership.tscn")
const FLAGSHIP_ARMADA_FIGHTER_COUNT: int = 16
const FLAGSHIP_ARMADA_ORBIT_SPEED: float = 0.22
const FLAGSHIP_ARMADA_ORBIT_DIRECTION: float = -1.0

const INTRO_PARAGRAPHS: PackedStringArray = [
	"IN A DISTANT SECTOR OF THE GALAXY, THE FRAGILE BALANCE IS COLLAPSING UNDER THE WEIGHT OF WAR...",
	"THE VARKON EMPIRE, THE LARGEST MILITARY POWER, CONTINUES ITS BRUTAL ADVANCE TO DEVOUR INDEPENDENT SYSTEMS AND SEIZE THEIR RESOURCES.",
	"STANDING AGAINST IT IS THE FREE STARS FRONT, AN ALLIANCE OF REBELS AND INHABITANTS OF OCCUPIED PLANETS WHO FIGHT FIERCELY TO RECLAIM THEIR FREEDOM.",
	"BETWEEN THEM STANDS THE TECHNOLOGICALLY ADVANCED ORION UNION, A NATION THAT RAISES THE BANNER OF NEUTRALITY BEFORE THE WORLD, YET SECRETLY PROVIDES ASSISTANCE TO THE RESISTANCE IN THE SHADOWS.",
	"TODAY, THE BALANCE OF POWER HAS REACHED ITS BREAKING POINT...",
	"TOTAL WAR HAS BEGUN."
]

@export var auto_start: bool = true
@export_range(1.0, 10.0, 0.5) var intro_page_duration: float = 3.5
@export_range(1000.0, 12000.0, 100.0) var waypoint_distance: float = 5200.0
@export_range(1000.0, 12000.0, 100.0) var escape_distance: float = 7200.0
@export_range(400.0, 4000.0, 50.0) var final_attack_trigger_distance: float = 1800.0
@export_group("Wormhole Transit")
@export var wormhole_exit_planet_path: NodePath = NodePath("Exodise")
@export var wormhole_exit_offset: Vector2 = Vector2(0.0, -6000.0)
@export_range(3.0, 12.0, 0.5) var wormhole_transit_duration: float = 6.0

@onready var world: Node2D = get_node("../World")
@onready var mission_controller: CampaignMissionController = $MissionController
@onready var radio: RadioDialogueController = $RadioDialogueController
@onready var audio: ChapterOneAudioDirector = $AudioDirector
@onready var hud: ChapterOneHUD = get_node("../CampaignDisplay/Control")

var story_state: StoryState = StoryState.INTRO
var player: CharacterBody2D
var camera: Camera2D
var enemy_director: Node2D
var root_controller: Node
var friendly_battleship: CampaignCapitalShip
var resistance_destroyer: CampaignCapitalShip
var tarik_ship: CampaignFleetShip
var varkon_flagship: Node2D
var anomaly: SpatialAnomaly
var exit_anomaly: SpatialAnomaly

var wingmen: Array[CampaignFleetShip] = []
var mission_targets: Array[Node2D] = []
var spawned_hostiles: Array[Node2D] = []
var normal_hud_nodes: Array[Node] = []

var _camera_base_position: Vector2 = Vector2.ZERO
var _camera_base_zoom: Vector2 = Vector2.ONE
var _engine_audio_thrusting: bool = false
var _engine_audio_state_initialized: bool = false
var _flagship_attack_started: bool = false
var _final_attack_started: bool = false
var _chapter_completion_emitted: bool = false
var _opening_fleet_spawned: bool = false


func _ready() -> void:
	root_controller = get_parent()
	player = world.get_node_or_null("PlayerShip") as CharacterBody2D
	enemy_director = world.get_node_or_null("EnemyDirector") as Node2D
	if not is_instance_valid(player):
		push_error("CHAPTER ONE: PlayerShip is missing from the world scene.")
		set_process(false)
		return

	camera = player.get_node_or_null("Camera2D") as Camera2D
	if not is_instance_valid(camera):
		push_error("CHAPTER ONE: Player Camera2D is missing.")
		set_process(false)
		return
	_camera_base_position = camera.position
	_camera_base_zoom = camera.zoom

	if is_instance_valid(enemy_director):
		enemy_director.set_process(false)
		enemy_director.set("maximum_enemies", 24)
	else:
		push_error("CHAPTER ONE: EnemyDirector is missing from the world scene.")

	var developer_hud: Node = world.get_node_or_null("DeveloperHUD")
	if developer_hud is CanvasLayer or developer_hud is CanvasItem:
		normal_hud_nodes.append(developer_hud)
	var player_hud: Node = player.get_node_or_null("HUD")
	if player_hud is CanvasLayer or player_hud is CanvasItem:
		normal_hud_nodes.append(player_hud)
	_set_normal_hud_visible(false)

	radio.hud = hud
	radio.audio = audio
	if not hud.return_requested.is_connected(_on_return_requested):
		hud.return_requested.connect(_on_return_requested)

	_connect_mission_signals()
	_connect_player_audio()
	mission_controller.escape_approach_radius = final_attack_trigger_distance
	hud.blackout_alpha = 1.0
	player.call("set_campaign_survival_enabled", true)
	player.call("set_campaign_controls_enabled", false)
	player.call("set_weapons_enabled", false)

	if auto_start:
		call_deferred("_begin_chapter")


func _process(_delta: float) -> void:
	if not is_instance_valid(player):
		return
	if (
		bool(player.get("campaign_boost_enabled"))
		and bool(player.get("campaign_propulsion_enabled"))
		and float(player.get("throttle")) > 0.0
		and Input.is_action_just_pressed("campaign_boost")
	):
		audio.play_event("player_boost", player.global_position)
	if story_state == StoryState.MISSION_ONE or story_state == StoryState.MISSION_THREE:
		hud.set_objective_distance(mission_controller.get_objective_distance())
		var navigation_target: Node2D = mission_controller.objective_marker
		if is_instance_valid(navigation_target):
			hud.set_navigation_target(
				navigation_target,
				story_state == StoryState.MISSION_THREE
			)
		else:
			hud.clear_navigation_target()
	else:
		hud.clear_navigation_target()
	_update_engine_audio()


func _exit_tree() -> void:
	if is_instance_valid(radio):
		radio.cancel_sequence()
	if is_instance_valid(audio):
		audio.stop_all_audio()


func get_designated_target_count() -> int:
	return mission_targets.size()


func get_flagship_attack_started() -> bool:
	return _flagship_attack_started


func _connect_mission_signals() -> void:
	if not mission_controller.objective_changed.is_connected(_on_objective_changed):
		mission_controller.objective_changed.connect(_on_objective_changed)
	if not mission_controller.mission_one_waypoint_reached.is_connected(_on_mission_one_waypoint_reached):
		mission_controller.mission_one_waypoint_reached.connect(_on_mission_one_waypoint_reached)
	if not mission_controller.mission_two_enemy_destroyed.is_connected(_on_mission_two_enemy_destroyed):
		mission_controller.mission_two_enemy_destroyed.connect(_on_mission_two_enemy_destroyed)
	if not mission_controller.mission_two_completed.is_connected(_on_mission_two_completed):
		mission_controller.mission_two_completed.connect(_on_mission_two_completed)
	if not mission_controller.escape_approach_reached.is_connected(_on_escape_approach_reached):
		mission_controller.escape_approach_reached.connect(_on_escape_approach_reached)
	if not mission_controller.escape_waypoint_reached.is_connected(_on_escape_waypoint_reached):
		mission_controller.escape_waypoint_reached.connect(_on_escape_waypoint_reached)


func _connect_player_audio() -> void:
	var machine_gun: Node = player.get_node_or_null("WeaponMount/MachineGun")
	if is_instance_valid(machine_gun) and machine_gun.has_signal("shot_fired"):
		var callback := Callable(self, "_on_player_weapon_fired")
		if not machine_gun.is_connected("shot_fired", callback):
			machine_gun.connect("shot_fired", callback)

	var rocket_launcher: Node = player.get_node_or_null("MissileMountRight/RocketLauncher")
	if is_instance_valid(rocket_launcher) and rocket_launcher.has_signal("rocket_launched"):
		var callback := Callable(self, "_on_player_rocket_launched")
		if not rocket_launcher.is_connected("rocket_launched", callback):
			rocket_launcher.connect("rocket_launched", callback)


func _begin_chapter() -> void:
	if story_state != StoryState.INTRO or not is_instance_valid(player):
		return
	await get_tree().process_frame
	player.global_position = Vector2(-16000.0, -10000.0)
	player.global_rotation = 0.0
	player.set("throttle", 0.0)
	player.set("ship_velocity", Vector2(0.0, -55.0))
	player.velocity = Vector2(0.0, -55.0)
	camera.position = _camera_base_position
	camera.zoom = _camera_base_zoom
	camera.make_current()

	audio.start_loop("chapter_space_ambience")
	audio.play_music("chapter_intro_theme", true)
	hud.show_intro_page("IN A DISTANT SECTOR", INTRO_PARAGRAPHS[0])
	await hud.fade_black_to(0.56, 2.8)
	await get_tree().create_timer(maxf(intro_page_duration - 2.8, 0.2)).timeout
	for paragraph_index: int in range(1, INTRO_PARAGRAPHS.size()):
		hud.show_intro_page("THE BALANCE OF POWER", INTRO_PARAGRAPHS[paragraph_index])
		await get_tree().create_timer(intro_page_duration).timeout

	hud.show_intro_page("CHAPTER ONE", "A BATTLE WITHOUT RETURN")
	await get_tree().create_timer(3.2).timeout
	hud.clear_intro()
	await hud.fade_black_to(0.0, 2.6)
	await _run_opening_cinematic()


func _run_opening_cinematic() -> void:
	_set_story_state(StoryState.OPENING_CINEMATIC)
	player.call("set_campaign_controls_enabled", false)
	player.call("set_weapons_enabled", false)
	_spawn_opening_fleet()
	audio.stop_loop("chapter_space_ambience")
	audio.start_loop("battlefield_ambience")
	audio.play_music("battlefield_music", true)

	await _focus_camera_on(friendly_battleship, 0.32, 4.5)
	for wingman_index: int in range(wingmen.size()):
		var wingman: CampaignFleetShip = wingmen[wingman_index]
		var side: float = 1.0 if wingman_index == 0 else -1.0
		wingman.move_to(player.global_position + Vector2(side * 2400.0, -500.0))
	await get_tree().create_timer(4.0).timeout
	for wingman: CampaignFleetShip in wingmen:
		if is_instance_valid(wingman):
			wingman.hold_position()

	_spawn_hostile_fighters(2, friendly_battleship.global_position, 1600.0, false)

	await radio.play_sequence([
		{
			"speaker_id": "SUPPORT SQUAD LEADER",
			"voice_id": "opening_support_leader",
			"subtitle": "Everyone, watch out! Varkon forces are attempting to break through the defensive line... Damn it, we need immediate support!",
			"duration": 6.2,
			"static_event": "radio_static_short",
			"priority": 3
		},
		{
			"speaker_id": "PLAYER — SQUADRON LEADER",
			"voice_id": "opening_player",
			"subtitle": "This is the support squadron leader. We've reached your position. The support team is now moving to cover the front!",
			"duration": 6.0,
			"priority": 3
		},
		{
			"speaker_id": "SECRET AGENT",
			"voice_id": "opening_secret_agent",
			"subtitle": "Keep the fighters away from the battleship! Don't let them cross!",
			"duration": 3.8,
			"priority": 4
		}
	])

	await _return_camera_to_player(1.6)
	_cleanup_campaign_hostiles()
	_cleanup_campaign_enemy_projectiles()
	_set_normal_hud_visible(true)
	player.call("set_campaign_controls_enabled", true)
	player.call("set_weapons_enabled", true)
	_set_story_state(StoryState.MISSION_ONE)
	var waypoint: CampaignObjectiveMarker = _create_objective_marker(
		player.global_position + Vector2.UP.rotated(player.global_rotation) * waypoint_distance,
		"FORWARD WAYPOINT",
		false,
		mission_controller.mission_one_arrival_radius
	)
	if not mission_controller.begin_mission_one(player, waypoint):
		push_error("CHAPTER ONE: Mission One could not be started.")
		return


func _spawn_opening_fleet() -> void:
	if _opening_fleet_spawned:
		return
	_opening_fleet_spawned = true

	for wingman_index: int in range(2):
		var wingman: CampaignFleetShip = _spawn_fleet_ship(
			"wingman",
			player.global_position + Vector2(-420.0 if wingman_index == 0 else 420.0, 380.0),
			Color("#76D9A7"),
			Color("#263A38"),
			Vector2.ONE
		)
		if is_instance_valid(wingman):
			wingmen.append(wingman)
			var side: float = -1.0 if wingman_index == 0 else 1.0
			wingman.set_follow_target(player, Vector2(side * 620.0, 390.0))

	friendly_battleship = _spawn_capital_ship(
		"resistance_battleship",
		player.global_position + Vector2(8500.0, -3200.0),
		Vector2(0.72, 0.72),
		Color("#32433D"),
		Color("#76D9A7")
	)
	for side: float in [-1.0, 1.0]:
		var escort_position: Vector2 = friendly_battleship.global_position + Vector2(side * 2300.0, 900.0)
		var escort: CampaignFleetShip = _spawn_fleet_ship(
			"escort",
			escort_position,
			Color("#AAA4C8"),
			Color("#343746"),
			Vector2(1.35, 1.35)
		)
		if is_instance_valid(escort):
			escort.set_follow_target(friendly_battleship, Vector2(side * 2400.0, 850.0))


func _on_mission_one_waypoint_reached() -> void:
	if story_state != StoryState.MISSION_ONE:
		return
	audio.stop_loop("objective_waypoint_beacon")
	mission_controller.clear_objective()
	audio.play_event("mission_objective_complete")
	hud.show_status("FORWARD POSITION REACHED", false)
	_set_story_state(StoryState.MISSION_TWO)

	var targets: Array[Node] = _spawn_hostile_fighters(
		5,
		player.global_position + Vector2(0.0, -600.0),
		1000.0,
		true
	)
	if targets.size() != 5:
		push_error("CHAPTER ONE: Could not deploy all five designated fighters.")
		hud.show_status("VARKON FORMATION COULD NOT BE DEPLOYED", true, 5.0)
		return
	if not mission_controller.begin_mission_two(targets):
		push_error("CHAPTER ONE: Mission Two could not be started.")
		return


func _on_mission_two_enemy_destroyed(kills: int, total: int, world_position: Vector2) -> void:
	audio.play_event("fighter_explosion", world_position)
	audio.play_event("mission_progress_update")
	hud.set_progress_text("%d/%d" % [kills, total])


func _on_mission_two_completed() -> void:
	if story_state != StoryState.MISSION_TWO:
		return
	mission_controller.clear_objective()
	audio.play_event("mission_objective_complete")
	_set_story_state(StoryState.FLAGSHIP_CINEMATIC)
	await _run_flagship_reveal()


func _run_flagship_reveal() -> void:
	if story_state != StoryState.FLAGSHIP_CINEMATIC:
		return
	flagship_reveal_started.emit()
	player.call("set_campaign_controls_enabled", false)
	player.call("set_weapons_enabled", false)
	_set_normal_hud_visible(false)
	_stop_player_engine_audio()
	audio.stop_music()
	audio.stop_loop("battlefield_ambience")
	audio.start_loop("flagship_ambience")
	audio.play_music("flagship_reveal_music", true)
	hud.show_status("VARKON ARMADA // MULTIPLE CAPITAL CONTACTS", true, 4.0)

	_cleanup_campaign_hostiles()
	_cleanup_campaign_enemy_projectiles()
	varkon_flagship = _spawn_varkon_flagship()
	if not is_instance_valid(varkon_flagship):
		return
	_spawn_retreating_fleet()
	if is_instance_valid(resistance_destroyer):
		varkon_flagship.call("set_facing_target", resistance_destroyer)
	var arrival_direction: Vector2 = Vector2.UP.rotated(player.global_rotation)
	var armada: Array[Node] = _spawn_hostile_fighters(
		FLAGSHIP_ARMADA_FIGHTER_COUNT,
		varkon_flagship.global_position,
		2400.0,
		false
	)
	if armada.size() != FLAGSHIP_ARMADA_FIGHTER_COUNT:
		return
	var armada_flight_tweens: Array[Tween] = []
	for fighter_index: int in range(armada.size()):
		var hostile: Node2D = armada[fighter_index] as Node2D
		if not is_instance_valid(hostile):
			continue
		hostile.set_physics_process(false)
		var radial_offset: Vector2 = hostile.global_position - varkon_flagship.global_position
		var orbit_speed: float = FLAGSHIP_ARMADA_ORBIT_SPEED * (
			1.0 + float(fighter_index % 5 - 2) * 0.01
		)
		var orbit_tween: Tween = create_tween().set_loops()
		orbit_tween.tween_method(
			Callable(self, "_update_flagship_armada_fighter").bind(
				hostile,
				varkon_flagship,
				radial_offset.angle(),
				radial_offset.length(),
				orbit_speed,
				FLAGSHIP_ARMADA_ORBIT_DIRECTION
			),
			0.0,
			TAU,
			TAU / orbit_speed
		)
		armada_flight_tweens.append(orbit_tween)

	await _focus_camera_on(varkon_flagship, 0.14, 4.0)
	var arrival_position: Vector2 = player.global_position - arrival_direction * 4500.0
	var arrival_offset: Vector2 = arrival_position - varkon_flagship.global_position
	var camera_parent: Node2D = camera.get_parent() as Node2D
	if not is_instance_valid(camera_parent):
		push_error("CHAPTER ONE: Camera2D must be parented to a Node2D.")
		for armada_tween: Tween in armada_flight_tweens:
			if is_instance_valid(armada_tween):
				armada_tween.kill()
		for hostile_value: Node in armada:
			if not is_instance_valid(hostile_value):
				continue
			var hostile: Node = hostile_value
			if hostile.has_method("clear_scripted_engine_thrust"):
				hostile.call("clear_scripted_engine_thrust")
			hostile.set_physics_process(true)
		return
	varkon_flagship.set_meta(
		"cinematic_arrival_velocity",
		arrival_offset / 4.5
	)
	varkon_flagship.call(
		"set_scripted_flight_speed",
		arrival_offset.length() / 4.5
	)
	var arrival_tween: Tween = create_tween().set_parallel(true)
	arrival_tween.tween_property(varkon_flagship, "global_position", arrival_position, 4.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	arrival_tween.tween_property(
		camera,
		"position",
		camera_parent.to_local(arrival_position),
		4.5
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	arrival_tween.tween_property(camera, "zoom", Vector2(0.18, 0.18), 4.5)
	await arrival_tween.finished
	if varkon_flagship.has_meta("cinematic_arrival_velocity"):
		varkon_flagship.remove_meta("cinematic_arrival_velocity")
	varkon_flagship.call("set_scripted_flight_speed", 0.0)

	await radio.play_sequence([
		{
			"speaker_id": "TARIK",
			"voice_id": "flagship_tarik",
			"subtitle": "The mothership is surrounded! My radar is filled with Varkon fighters!",
			"duration": 4.8,
			"static_event": "radio_static_short"
		},
		{
			"speaker_id": "SECRET AGENT",
			"voice_id": "flagship_secret_agent",
			"subtitle": "That's their mothership, with an entire armada behind it. Break off and run for extraction!",
			"duration": 7.0
		},
		{
			"speaker_id": "TARIK",
			"voice_id": "flagship_tarik_panic",
			"subtitle": "They're coming right for us! We can't take on that many ships!",
			"duration": 4.4,
			"static_event": "radio_static_short"
		},
		{
			"speaker_id": "PLAYER — SUPPORT SQUADRON LEADER",
			"voice_id": "flagship_player",
			"subtitle": "All ships, fall back to the extraction point. Boost and keep moving!",
			"duration": 4.4
		}
	])

	await _return_camera_to_player(2.0)
	for armada_tween: Tween in armada_flight_tweens:
		if is_instance_valid(armada_tween):
			armada_tween.kill()
	for hostile_value: Node in armada:
		if is_instance_valid(hostile_value):
			var hostile: Node = hostile_value
			if hostile.has_method("clear_scripted_engine_thrust"):
				hostile.call("clear_scripted_engine_thrust")
	_set_normal_hud_visible(true)
	player.call("set_campaign_controls_enabled", true)
	player.call("set_weapons_enabled", true)
	audio.stop_loop("flagship_ambience")
	audio.start_loop("battlefield_ambience")
	audio.play_music("escape_music", true)
	audio.play_event("enemy_laser_barrage", player.global_position)
	_activate_campaign_pursuit()
	var extraction_marker: CampaignObjectiveMarker = _create_objective_marker(
		player.global_position + arrival_direction * escape_distance,
		"EXTRACTION WORMHOLE",
		true,
		mission_controller.escape_arrival_radius
	)
	_set_story_state(StoryState.MISSION_THREE)
	if not mission_controller.begin_mission_three(player, extraction_marker):
		_set_story_state(StoryState.FLAGSHIP_CINEMATIC)
		extraction_marker.queue_free()
		push_error("CHAPTER ONE: Extraction objective could not be started.")
		return
	_create_extraction_wormhole(extraction_marker.global_position)
	flagship_reveal_completed.emit()


func _spawn_varkon_flagship() -> Node2D:
	var instance: Node = VARKON_MOTHERSHIP_SCENE.instantiate()
	if not instance is Node2D:
		instance.free()
		push_error("CHAPTER ONE: Existing Varkon mothership scene must have a Node2D root.")
		return null

	var flagship: Node2D = instance as Node2D
	flagship.name = "ChapterOneVarkonFlagship"
	flagship.set("mothership_name", "Varkon Flagship")
	flagship.set("faction_name", "Varkon Empire")
	flagship.set("faction_id", &"enemy")
	flagship.set("region_id", "")
	flagship.set("is_region_command_ship", false)
	flagship.set("regional_reinforcement_enabled", false)
	flagship.set("maximum_health", 1000000.0)
	flagship.set("maximum_armor", 1000000.0)
	flagship.scale = Vector2(2.0, 2.0)
	flagship.global_position = player.global_position - Vector2.UP.rotated(player.global_rotation) * 6500.0
	flagship.set_meta("campaign_story_ship", true)
	flagship.add_to_group("campaign_enemy_capital_ships")

	var formation: Node = flagship.get_node_or_null("OrbitalFormation")
	if is_instance_valid(formation):
		formation.set("enabled", false)
		formation.set("ship_count", 0)
		formation.set_process(false)
	var collision: CollisionShape2D = flagship.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if is_instance_valid(collision):
		collision.disabled = true
	world.add_child(flagship)
	return flagship


func _spawn_retreating_fleet() -> void:
	resistance_destroyer = _spawn_capital_ship(
		"resistance_destroyer",
		player.global_position + Vector2(1700.0, 1200.0),
		Vector2(0.78, 0.78),
		Color("#364840"),
		Color("#76D9A7")
	)
	if is_instance_valid(resistance_destroyer):
		resistance_destroyer.retreat_to(
			player.global_position + Vector2.UP.rotated(player.global_rotation) * (escape_distance + 1800.0)
		)

	tarik_ship = _spawn_fleet_ship(
		"escort",
		player.global_position + Vector2(-1500.0, 850.0),
		Color("#76D9A7"),
		Color("#293A35"),
		Vector2(1.3, 1.3)
	)
	if is_instance_valid(tarik_ship):
		tarik_ship.name = "TarikDamagedEscort"
		tarik_ship.set_meta("campaign_character", "TARIK_SHIP")
		tarik_ship.set_follow_target(player, Vector2(-1700.0, 900.0))


func _activate_campaign_pursuit() -> void:
	for hostile_value: Node in spawned_hostiles:
		if not is_instance_valid(hostile_value):
			continue
		var hostile: Node2D = hostile_value as Node2D
		if hostile.has_method("clear_scripted_engine_thrust"):
			hostile.call("clear_scripted_engine_thrust")
		hostile.set_physics_process(true)
		hostile.call("set_campaign_player_priority", true)


func _on_escape_approach_reached() -> void:
	if story_state != StoryState.MISSION_THREE or _flagship_attack_started:
		return
	_flagship_attack_started = true
	hud.show_status("FLAGSHIP TARGET LOCK // BREAK COURSE", true, 3.5)
	audio.play_event("missile_warning")
	if is_instance_valid(varkon_flagship):
		audio.play_event("capital_beam_charge", varkon_flagship.global_position)
		await get_tree().create_timer(2.2).timeout
		if story_state == StoryState.MISSION_THREE:
			hud.show_status("CAPITAL WEAPON FIRING", true, 2.0)


func _on_escape_waypoint_reached() -> void:
	if story_state != StoryState.MISSION_THREE or _final_attack_started:
		return
	_final_attack_started = true
	_set_story_state(StoryState.FINAL_ATTACK)
	audio.stop_loop("objective_waypoint_beacon")
	mission_controller.clear_objective()
	_cleanup_campaign_hostiles()
	_cleanup_campaign_enemy_projectiles()
	audio.play_event("mission_objective_complete")
	await _run_final_attack()


func _run_final_attack() -> void:
	if is_instance_valid(varkon_flagship):
		_spawn_energy_beam(varkon_flagship.global_position, player.global_position)
	audio.play_event("capital_beam_fire", player.global_position)
	audio.play_event("ship_impact_heavy", player.global_position)
	player_flagship_hit.emit()
	player.call("take_damage", 1000.0)
	hud.show_damage_flash()
	_shake_camera(28.0, 1.25)
	await get_tree().create_timer(0.55).timeout

	_set_story_state(StoryState.SHIP_FAILURE)
	player.call("set_weapons_enabled", false)
	player.call("set_campaign_controls_enabled", false)
	player.call("set_campaign_propulsion_enabled", false)
	player.call("set_campaign_survival_enabled", true)
	player.call("set_campaign_scripted_movement", true)
	player.set("throttle", 0.0)
	player.set("ship_velocity", Vector2.ZERO)
	player.velocity = Vector2.ZERO
	_set_normal_hud_visible(false)
	hud.set_navigation_failed(true)
	hud.show_status("CRITICAL JUMP SYSTEM FAILURE... EXITING INTO UNKNOWN SECTOR.", true, 5.0)
	audio.stop_loop("player_engine_idle")
	audio.stop_loop("player_engine_thrust")
	audio.play_event("player_engine_failure", player.global_position)
	audio.play_event("electrical_sparks", player.global_position)
	audio.play_event("critical_warning")
	player_systems_failed.emit()

	await _run_anomaly_sequence()


func _run_anomaly_sequence() -> void:
	if story_state != StoryState.SHIP_FAILURE:
		return
	_set_story_state(StoryState.SPATIAL_ANOMALY)
	var exit_planet: Node2D = world.get_node_or_null(
		wormhole_exit_planet_path
	) as Node2D
	if not is_instance_valid(anomaly) or not is_instance_valid(exit_planet):
		push_error("CHAPTER ONE: Extraction wormhole or destination planet is missing.")
		return
	if not star_layer_has_warp_support():
		return

	var entry_position: Vector2 = anomaly.global_position
	var exit_position: Vector2 = exit_planet.global_position + wormhole_exit_offset
	var route: Vector2 = exit_position - entry_position
	if route.length_squared() <= 1.0:
		push_error("CHAPTER ONE: Wormhole destination must differ from its entrance.")
		return
	var travel_direction: Vector2 = route.normalized()
	var star_layer: Node = world.get_node("StarLayer")
	star_layer.call("set_warp_effect", 0.0, -travel_direction)
	anomaly.set_distortion_strength(1.0)
	anomaly.radius = 1500.0

	exit_anomaly = SpatialAnomaly.new()
	exit_anomaly.name = "ChapterOneWormholeExit"
	exit_anomaly.radius = 1200.0
	exit_anomaly.global_position = exit_position
	exit_anomaly.set_distortion_strength(0.0)
	world.add_child(exit_anomaly)

	audio.play_music("chapter_ending_music", false)
	audio.play_event("spatial_anomaly_emergence", entry_position)
	audio.play_event("spatial_anomaly_pull", entry_position)
	player.set("throttle", player.get("maximum_throttle"))
	player.global_rotation = travel_direction.angle() + PI * 0.5

	var entry_tween: Tween = create_tween().set_parallel(true)
	entry_tween.tween_property(player, "global_position", entry_position, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	entry_tween.tween_property(camera, "zoom", Vector2(0.18, 0.18), 0.55)
	entry_tween.tween_method(
		Callable(star_layer, "set_warp_effect").bind(-travel_direction),
		0.0,
		1.0,
		0.9
	)
	await entry_tween.finished
	anomaly_entered.emit()

	var travel_tween: Tween = create_tween().set_parallel(true)
	travel_tween.tween_property(
		player,
		"global_position",
		exit_position,
		wormhole_transit_duration
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	travel_tween.tween_property(
		camera,
		"zoom",
		Vector2(0.12, 0.12),
		wormhole_transit_duration * 0.45
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	travel_tween.tween_property(
		anomaly,
		"distortion_strength",
		0.0,
		0.8
	)
	travel_tween.tween_property(
		anomaly,
		"radius",
		100.0,
		0.8
	)
	travel_tween.tween_property(
		exit_anomaly,
		"distortion_strength",
		1.0,
		1.1
	).set_delay(maxf(wormhole_transit_duration - 1.1, 0.0))
	travel_tween.tween_property(
		exit_anomaly,
		"radius",
		1500.0,
		1.1
	).set_delay(maxf(wormhole_transit_duration - 1.1, 0.0))
	await travel_tween.finished

	player.set("ship_velocity", Vector2.ZERO)
	player.velocity = Vector2.ZERO
	player.set("throttle", 0.0)
	star_layer.call("set_warp_effect", 1.0, -travel_direction)
	hud.show_status("ARRIVED // EXODISE OUTER ORBIT", false, 4.0)
	audio.play_event("spatial_anomaly_shutdown")

	var arrival_tween: Tween = create_tween().set_parallel(true)
	arrival_tween.tween_method(
		Callable(star_layer, "set_warp_effect").bind(-travel_direction),
		1.0,
		0.0,
		1.2
	)
	arrival_tween.tween_property(camera, "zoom", _camera_base_zoom, 1.2)
	arrival_tween.tween_property(exit_anomaly, "distortion_strength", 0.0, 1.2)
	await arrival_tween.finished
	if is_instance_valid(anomaly):
		anomaly.queue_free()
	if is_instance_valid(exit_anomaly):
		exit_anomaly.queue_free()
	anomaly = null
	exit_anomaly = null

	await get_tree().create_timer(0.8).timeout
	audio.stop_all_audio()
	audio.silence_master_output()
	await hud.fade_black_to(1.0, 1.8)
	await get_tree().create_timer(1.8).timeout
	hud.show_end_of_chapter()
	_set_story_state(StoryState.CHAPTER_COMPLETE)
	if not _chapter_completion_emitted:
		_chapter_completion_emitted = true
		chapter_one_completed.emit()


func _spawn_hostile_fighters(
	count: int,
	center: Vector2,
	spawn_radius: float,
	designated_targets: bool
) -> Array[Node]:
	var spawned: Array[Node] = []
	if not is_instance_valid(enemy_director):
		return spawned

	for fighter_index: int in range(count):
		var angle: float = TAU * float(fighter_index) / float(count)
		var spawn_position: Vector2 = center + Vector2.RIGHT.rotated(angle) * spawn_radius
		var spawn_success: bool = bool(enemy_director.call("spawn_regional_enemy", spawn_position, ""))
		if not spawn_success:
			_cleanup_hostile_batch(spawned)
			push_error("CHAPTER ONE: EnemyDirector refused a campaign fighter spawn.")
			return []

		var active_value: Variant = enemy_director.get("active_enemies")
		if not active_value is Array or active_value.is_empty():
			_cleanup_hostile_batch(spawned)
			push_error("CHAPTER ONE: Spawned fighter was not registered by EnemyDirector.")
			return []
		var enemy: Node2D = active_value[active_value.size() - 1] as Node2D
		if not is_instance_valid(enemy):
			_cleanup_hostile_batch(spawned)
			push_error("CHAPTER ONE: EnemyDirector registered an invalid campaign fighter.")
			return []

		enemy.name = "ChapterOneVarkonFighter_%02d" % (spawned_hostiles.size() + 1)
		enemy.set_meta("campaign_faction", "varkon")
		enemy.set("detection_range", 8500.0)
		enemy.set("tracking_range", 10000.0)
		enemy.call("set_campaign_targeting_enabled", true)
		if designated_targets:
			enemy.add_to_group("campaign_mission_targets")
			enemy.set_meta("campaign_mission_target", true)
			mission_targets.append(enemy)
		spawned_hostiles.append(enemy)
		spawned.append(enemy)
		_connect_enemy_weapon_audio(enemy)
	return spawned


func _update_flagship_armada_fighter(
	phase: float,
	fighter: Node2D,
	flagship: Node2D,
	start_angle: float,
	orbit_radius: float,
	orbit_speed: float,
	orbit_direction: float
) -> void:
	if not is_instance_valid(fighter) or not is_instance_valid(flagship):
		return

	var radial_direction: Vector2 = Vector2.RIGHT.rotated(
		start_angle + phase * orbit_direction
	)
	fighter.global_position = flagship.global_position + radial_direction * orbit_radius
	var flight_velocity: Vector2 = (
		radial_direction.orthogonal() * orbit_speed * orbit_radius * orbit_direction
	)
	var arrival_velocity: Variant = flagship.get_meta(
		"cinematic_arrival_velocity",
		Vector2.ZERO
	)
	if arrival_velocity is Vector2:
		flight_velocity += arrival_velocity
	if flight_velocity.length_squared() <= 0.001:
		return

	var sprite_forward: Vector2 = Vector2.UP
	var fighter_sprite: Sprite2D = fighter.get_node_or_null("ShipSprite") as Sprite2D
	if is_instance_valid(fighter_sprite):
		if fighter_sprite.flip_v:
			sprite_forward = Vector2.DOWN
		sprite_forward = sprite_forward.rotated(fighter_sprite.rotation)
	fighter.global_rotation = flight_velocity.angle() - sprite_forward.angle()
	if fighter is CharacterBody2D:
		(fighter as CharacterBody2D).velocity = flight_velocity
	if fighter.has_method("set_scripted_engine_thrust"):
		fighter.call("set_scripted_engine_thrust", flight_velocity.length())


func _create_extraction_wormhole(world_position: Vector2) -> void:
	if is_instance_valid(anomaly):
		anomaly.queue_free()
	anomaly = SpatialAnomaly.new()
	anomaly.name = "ChapterOneExtractionWormhole"
	anomaly.radius = 1250.0
	anomaly.global_position = world_position
	anomaly.set_distortion_strength(0.72)
	world.add_child(anomaly)


func star_layer_has_warp_support() -> bool:
	var star_layer: Node = world.get_node_or_null("StarLayer")
	if not is_instance_valid(star_layer) or not star_layer.has_method("set_warp_effect"):
		push_error("CHAPTER ONE: StarLayer does not support wormhole warp visuals.")
		return false
	return true


func _cleanup_campaign_hostiles() -> void:
	for hostile_value in spawned_hostiles.duplicate():
		if not is_instance_valid(hostile_value):
			continue
		var hostile: Node2D = hostile_value as Node2D
		if not is_instance_valid(hostile):
			continue
		_forget_director_enemy(hostile)
		if not hostile.is_queued_for_deletion():
			hostile.call_deferred("queue_free")
	spawned_hostiles.clear()
	mission_targets.clear()


func _cleanup_campaign_enemy_projectiles() -> void:
	for projectile: Node in get_tree().get_nodes_in_group("campaign_enemy_projectiles"):
		if is_instance_valid(projectile):
			projectile.queue_free()


func _cleanup_hostile_batch(hostiles: Array[Node]) -> void:
	for hostile: Node in hostiles:
		if not is_instance_valid(hostile):
			continue
		_forget_director_enemy(hostile)
		hostile.call_deferred("queue_free")
		spawned_hostiles.erase(hostile)
		mission_targets.erase(hostile as Node2D)


func _forget_director_enemy(hostile: Node) -> void:
	if not is_instance_valid(enemy_director):
		return
	var active_value: Variant = enemy_director.get("active_enemies")
	if active_value is Array:
		active_value.erase(hostile)


func _connect_enemy_weapon_audio(enemy: Node2D) -> void:
	var weapon: Node = enemy.get_node_or_null("WeaponSystem")
	if not is_instance_valid(weapon) or not weapon.has_signal("shot_fired"):
		return
	var callback := Callable(self, "_on_enemy_weapon_fired")
	if not weapon.is_connected("shot_fired", callback):
		weapon.connect("shot_fired", callback)


func _spawn_fleet_ship(
	role: String,
	world_position: Vector2,
	accent: Color,
	hull: Color,
	ship_scale: Vector2
) -> CampaignFleetShip:
	var instance: Node = FRIENDLY_SHIP_SCENE.instantiate()
	if not instance is CampaignFleetShip:
		instance.free()
		push_error("CHAPTER ONE: CampaignFleetShip scene root is invalid.")
		return null
	var ship: CampaignFleetShip = instance as CampaignFleetShip
	ship.ship_role = role
	ship.accent_color = accent
	ship.hull_color = hull
	ship.scale = ship_scale
	ship.global_position = world_position
	world.add_child(ship)
	return ship


func _spawn_capital_ship(
	role: String,
	world_position: Vector2,
	ship_scale: Vector2,
	hull: Color,
	accent: Color
) -> CampaignCapitalShip:
	var instance: Node = CAPITAL_SHIP_SCENE.instantiate()
	if not instance is CampaignCapitalShip:
		instance.free()
		push_error("CHAPTER ONE: CampaignCapitalShip scene root is invalid.")
		return null
	var ship: CampaignCapitalShip = instance as CampaignCapitalShip
	ship.ship_role = role
	ship.hull_color = hull
	ship.accent_color = accent
	ship.scale = ship_scale
	ship.global_position = world_position
	world.add_child(ship)
	return ship


func _create_objective_marker(
	world_position: Vector2,
	label: String,
	urgent: bool,
	approach_radius: float
) -> CampaignObjectiveMarker:
	var marker := CampaignObjectiveMarker.new()
	marker.objective_label = label
	marker.urgent = urgent
	marker.approach_radius = approach_radius
	marker.global_position = world_position
	world.add_child(marker)
	hud.set_navigation_target(marker, urgent)
	audio.start_loop("objective_waypoint_beacon", world_position)
	return marker


func _spawn_energy_beam(origin: Vector2, target: Vector2) -> void:
	var beam := CampaignEnergyBeam.new()
	beam.global_position = origin
	beam.beam_end = target - origin
	world.add_child(beam)


func _focus_camera_on(target: Node2D, zoom_value: float, duration: float) -> void:
	if not is_instance_valid(camera) or not is_instance_valid(target):
		return
	var camera_parent: Node2D = camera.get_parent() as Node2D
	if not is_instance_valid(camera_parent):
		push_error("CHAPTER ONE: Camera2D must be parented to a Node2D.")
		return
	var desired_offset: Vector2 = camera_parent.to_local(target.global_position)
	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(camera, "position", desired_offset, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(camera, "zoom", Vector2(zoom_value, zoom_value), duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished


func _return_camera_to_player(duration: float) -> void:
	if not is_instance_valid(camera):
		return
	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(camera, "position", _camera_base_position, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(camera, "zoom", _camera_base_zoom, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished


func _shake_camera(strength: float, duration: float) -> void:
	if not is_instance_valid(camera):
		return
	var tween: Tween = create_tween()
	var impulses: Array[Vector2] = [
		Vector2(strength, -strength * 0.45),
		Vector2(-strength * 0.7, strength * 0.65),
		Vector2(strength * 0.42, strength * 0.3),
		Vector2(-strength * 0.2, -strength * 0.25),
		Vector2.ZERO
	]
	for impulse: Vector2 in impulses:
		tween.tween_property(camera, "offset", impulse, duration / float(impulses.size())).set_trans(Tween.TRANS_SINE)
	await tween.finished


func _set_normal_hud_visible(visible: bool) -> void:
	for hud_node: Node in normal_hud_nodes:
		if not is_instance_valid(hud_node):
			continue
		if hud_node is CanvasLayer:
			(hud_node as CanvasLayer).visible = visible
		elif hud_node is CanvasItem:
			(hud_node as CanvasItem).visible = visible


func _set_story_state(new_state: StoryState) -> void:
	if story_state == new_state:
		return
	story_state = new_state
	story_state_changed.emit(story_state)


func _update_engine_audio() -> void:
	if (
		story_state != StoryState.MISSION_ONE
		and story_state != StoryState.MISSION_TWO
		and story_state != StoryState.MISSION_THREE
	):
		return
	if (
		not bool(player.get("campaign_controls_enabled"))
		or not bool(player.get("campaign_propulsion_enabled"))
	):
		_stop_player_engine_audio()
		return
	var thrusting: bool = float(player.get("throttle")) > 1.0
	var event_id: String = "player_engine_thrust" if thrusting else "player_engine_idle"
	if _engine_audio_state_initialized and thrusting == _engine_audio_thrusting:
		audio.update_loop_position(event_id, player.global_position)
		return
	_engine_audio_state_initialized = true
	_engine_audio_thrusting = thrusting
	if thrusting:
		audio.stop_loop("player_engine_idle")
		audio.start_loop("player_engine_thrust", player.global_position)
	else:
		audio.stop_loop("player_engine_thrust")
		audio.start_loop("player_engine_idle", player.global_position)
	audio.update_loop_position(event_id, player.global_position)


func _stop_player_engine_audio() -> void:
	audio.stop_loop("player_engine_idle")
	audio.stop_loop("player_engine_thrust")
	_engine_audio_state_initialized = false
	_engine_audio_thrusting = false


func _on_objective_changed(number: int, title: String, description: String, urgent: bool) -> void:
	if hud.mission_number != number:
		hud.set_mission(number, title, description, urgent)
		audio.play_event("mission_objective_appear")
	else:
		hud.set_objective_text(description)


func _on_player_weapon_fired(world_position: Vector2) -> void:
	audio.play_event("player_galactic_shot", world_position)


func _on_player_rocket_launched(world_position: Vector2) -> void:
	audio.play_event("missile_launch", world_position)


func _on_enemy_weapon_fired(world_position: Vector2) -> void:
	audio.play_event("enemy_fighter_shot", world_position)


func _on_return_requested() -> void:
	if is_instance_valid(root_controller) and root_controller.has_method("return_to_main_menu"):
		root_controller.call("return_to_main_menu")
