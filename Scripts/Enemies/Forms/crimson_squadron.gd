extends Node2D

# ============================================================
# GALACTIC FRONTIER - CRIMSON SQUADRON
# Squadron movement, combat AI, radar, durability, morale,
# communications, tactical orders, retreat and regrouping.
#
# Fighters: crimson_fighters
# Interceptors: interception_ships
#
# The controller is the only movement authority for its ships.
# Combat formation orientation is captured once on combat entry.
# Player rotation never rotates the squadron formation.
# ============================================================

signal ship_damaged(ship: Node2D, health: float, armor: float, damage: float)
signal ship_destroyed_signal(ship: Node2D, ship_name: String)
signal squadron_communication(sender: Node2D, message: String, event_type: StringName, target_position: Vector2)
signal squadron_state_changed(previous_state: int, new_state: int)
signal ship_morale_changed(ship: Node2D, morale: float, fear: float)
signal squad_order_issued(ship: Node2D, order: StringName, target_position: Vector2)

# ------------------------------------------------------------
# REFERENCES
# ------------------------------------------------------------

@export_group("References")
@export var player_path: NodePath = NodePath("../PlayerShip")
@export var fighter_lead_path: NodePath = NodePath("FighterLead")
@export var fighter_left_path: NodePath = NodePath("FighterLeft")
@export var fighter_right_path: NodePath = NodePath("FighterRight")
@export var interceptor_left_path: NodePath = NodePath("InterceptorLeft")
@export var interceptor_right_path: NodePath = NodePath("InterceptorRight")

# ------------------------------------------------------------
# STATES AND CORE DATA
# ------------------------------------------------------------

enum SquadronState { PATROL, COMBAT, REGROUP, FEAR }
enum SquadTactic { WIDE_FLANK, CROSSING_ATTACK, DEFENSIVE_SCREEN, REAR_INTERCEPT }
enum ShipAIState { APPROACH, ATTACK_RUN, REPOSITION, ORBIT, BREAK_AWAY, EVADE, SCREEN, SUPPORT, SEARCH, RETURN_TO_FORMATION }

var current_state: int = SquadronState.PATROL
var player: Node2D
var ships: Array[Node2D] = []
var ship_velocities: Array[Vector2] = []
var ship_angular_velocities: Array[float] = []
var ship_destroyed_flags: Array[bool] = []
var ship_health: Array[float] = []
var ship_armor: Array[float] = []
var ship_max_health: Array[float] = []
var ship_max_armor: Array[float] = []
var ship_morale: Array[float] = []
var ship_fear: Array[float] = []
var ship_orders: Array[StringName] = []
var ship_order_targets: Array[Vector2] = []
var ship_comms_cooldowns: Array[float] = []
var ship_maneuver_phases: Array[float] = []

var lost_ship_count: int = 0
var leader_index: int = 0
var last_known_player_position: Vector2 = Vector2.ZERO
var has_last_known_player_position: bool = false
var has_announced_contact: bool = false
var has_announced_lost_contact: bool = false
var combat_elapsed_time: float = 0.0
var tactical_timer: float = 0.0
var current_tactic: int = SquadTactic.WIDE_FLANK
var previous_tactic: int = SquadTactic.WIDE_FLANK
var tactic_blend: float = 1.0
var radio_history: Array[Dictionary] = []
const MAX_RADIO_HISTORY: int = 20

const SQUADRON_CONTROLLER_GROUP: StringName = &"crimson_squadron_controller"
const FIGHTER_RADAR_GROUP: StringName = &"crimson_fighters"
const INTERCEPTOR_RADAR_GROUP: StringName = &"interception_ships"

# ------------------------------------------------------------
# DURABILITY
# ------------------------------------------------------------

@export_group("Fighter Durability")
@export var fighter_max_health: float = 220.0
@export var fighter_max_armor: float = 160.0

@export_group("Interceptor Durability")
@export var interceptor_max_health: float = 120.0
@export var interceptor_max_armor: float = 80.0

# ------------------------------------------------------------
# FORMATIONS
# ------------------------------------------------------------

var patrol_offsets: Array[Vector2] = [
	Vector2(0.0, -200.0),
	Vector2(-180.0, 0.0),
	Vector2(180.0, 0.0),
	Vector2(-110.0, 210.0),
	Vector2(110.0, 210.0)
]

var combat_slot_offsets: Array[Vector2] = [
	Vector2(0.0, -700.0),
	Vector2(-560.0, -250.0),
	Vector2(560.0, -250.0),
	Vector2(-460.0, 460.0),
	Vector2(460.0, 460.0)
]

var combat_formation_rotation: float = 0.0

# ------------------------------------------------------------
# PATROL
# ------------------------------------------------------------

@export_group("Patrol")
@export var patrol_min_speed: float = 145.0
@export var patrol_max_speed: float = 195.0
@export var patrol_acceleration: float = 100.0
@export var patrol_turn_speed: float = 0.42
@export var patrol_direction_change_min: float = 4.0
@export var patrol_direction_change_max: float = 8.0

var patrol_velocity: Vector2 = Vector2.ZERO
var patrol_heading: Vector2 = Vector2.UP
var patrol_target_heading: Vector2 = Vector2.UP
var patrol_target_speed: float = 170.0
var patrol_direction_timer: float = 0.0
var patrol_angular_velocity: float = 0.0

# ------------------------------------------------------------
# DETECTION AND TRACKING
# ------------------------------------------------------------

@export_group("Detection")
@export var detection_range: float = 900.0
@export var tracking_range: float = 1800.0
@export var detection_update_interval: float = 0.20
@export var lost_player_grace_time: float = 7.0

var detection_timer: float = 0.0
var lost_player_timer: float = 0.0

@export_group("Player Tracking")
@export var player_velocity_smoothing: float = 8.0
var player_velocity: Vector2 = Vector2.ZERO
var previous_player_position: Vector2 = Vector2.ZERO
var has_player_sample: bool = false

# ------------------------------------------------------------
# GENERAL COMBAT MOVEMENT
# ------------------------------------------------------------

@export_group("Combat Movement")
@export var formation_response: float = 1.9
@export var maximum_formation_speed: float = 520.0
@export var formation_acceleration: float = 480.0
@export var formation_deceleration: float = 650.0
@export var minimum_enemy_separation: float = 220.0
@export var enemy_separation_strength: float = 0.35

# ------------------------------------------------------------
# INDIVIDUAL COMBAT FLIGHT
# Ships use coordinated role slots around the player with small
# synchronized movement so the squad attacks as a unit.
# ------------------------------------------------------------

@export_group("Individual Combat Flight")
@export var fighter_combat_distance_min: float = 570.0
@export var fighter_combat_distance_max: float = 740.0
@export var interceptor_combat_distance_min: float = 900.0
@export var interceptor_combat_distance_max: float = 1120.0
@export var fighter_orbit_speed: float = 0.19
@export var interceptor_orbit_speed: float = 0.13
@export var combat_distance_variation: float = 65.0
@export var combat_prediction_time: float = 0.32
@export var combat_arrival_radius: float = 90.0
@export var combat_braking_strength: float = 620.0
@export var combat_minimum_speed: float = 35.0
@export var combat_turning_speed_multiplier: float = 0.18
@export var combat_velocity_response: float = 0.30
@export var combat_separation_radius: float = 270.0
@export var combat_separation_force: float = 260.0
@export var combat_player_avoidance_radius: float = 760.0
@export var combat_player_avoidance_force: float = 430.0
@export var combat_emergency_escape_distance: float = 450.0

@export_group("Coordinated Attack Formation")
@export var fighter_lead_forward_offset: float = 640.0
@export var fighter_flank_forward_offset: float = -190.0
@export var fighter_flank_side_offset: float = 590.0
@export var interceptor_rear_forward_offset: float = -430.0
@export var interceptor_rear_side_offset: float = 880.0
@export var combat_slot_breathing: float = 22.0
@export var attack_pass_sweep_distance: float = 58.0
@export var formation_facing_blend_near_target: float = 0.72

var ship_combat_orbit_angles: Array[float] = []
var ship_combat_orbit_directions: Array[float] = []
var ship_combat_orbit_radii: Array[float] = []
var ship_combat_target_positions: Array[Vector2] = []

# ------------------------------------------------------------
# ADVANCED INDIVIDUAL COMBAT BRAIN
# ------------------------------------------------------------
# Each ship owns a small tactical state machine. The squadron
# controller remains the sole movement authority; these brains
# decide intent and provide a goal to the shared flight model.

@export_group("Advanced Combat Brain")
@export var combat_brain_update_interval: float = 0.18
@export var combat_state_minimum_duration: float = 1.2
@export var combat_state_maximum_duration: float = 4.5
@export var target_prediction_maximum_time: float = 1.65
@export var target_acceleration_smoothing: float = 5.5
@export var target_acceleration_limit: float = 420.0
@export var contact_confidence_gain: float = 1.9
@export var contact_confidence_loss: float = 0.22
@export var contact_confidence_threshold: float = 0.32
@export var contact_memory_duration: float = 7.0
@export var search_radius: float = 850.0
@export var search_orbit_speed: float = 0.16

@export_group("Attack Run Behavior")
@export var attack_run_distance: float = 780.0
@export var attack_run_min_distance: float = 500.0
@export var attack_run_max_duration: float = 3.4
@export var attack_run_reposition_duration: float = 1.7
@export_range(0.0, 5.0, 0.1) var attack_run_stagger_interval: float = 0.9
@export var attack_run_speed: float = 455.0
@export var attack_run_entry_angle: float = 0.70
@export var attack_run_angle_variation: float = 0.55
@export var attack_run_lateral_spacing: float = 280.0
@export var attack_run_break_angle: float = 1.15

@export_group("Evasive Maneuvers")
@export var evasive_trigger_distance: float = 495.0
@export var evasive_duration_min: float = 1.1
@export var evasive_duration_max: float = 2.3
@export var evasive_cooldown: float = 3.8
@export var evasive_lateral_strength: float = 1.25
@export var evasive_forward_strength: float = 0.78
@export var evasive_speed_multiplier: float = 1.12
@export var evasive_reaction_damage: float = 28.0
@export var evasive_randomness: float = 0.38

@export_group("Advanced Flight Dynamics")
@export var flight_forward_acceleration: float = 430.0
@export var flight_reverse_braking: float = 590.0
@export var flight_lateral_damping: float = 7.0
@export var flight_max_lateral_speed: float = 125.0
@export var flight_max_forward_speed: float = 520.0
@export var flight_turn_rate: float = 3.35
@export var flight_turn_acceleration: float = 9.5
@export var flight_turn_slowdown: float = 0.18
@export var flight_alignment_thrust_threshold: float = 0.06
@export var flight_arrival_radius: float = 115.0
@export var flight_arrival_speed: float = 95.0
@export var flight_velocity_prediction: float = 0.14
@export var flight_player_velocity_influence: float = 0.12

@export_group("Wingman Coordination")
@export var wingman_support_distance: float = 1250.0
@export var wingman_support_offset: float = 330.0
@export var wingman_intercept_response: float = 2.2
@export var wingman_cover_duration: float = 4.0
@export var wingman_assist_health_ratio: float = 0.58
@export var wingman_rejoin_distance: float = 1450.0
@export var wingman_pair_separation: float = 310.0

@export_group("Interception Screen")
@export var interceptor_screen_radius: float = 1030.0
@export var interceptor_screen_width: float = 620.0
@export var interceptor_scan_radius: float = 1500.0
@export var interceptor_screen_orbit: float = 0.105
@export var interceptor_engage_distance: float = 820.0
@export var interceptor_disengage_distance: float = 360.0
@export var interceptor_patrol_lookahead: float = 1100.0

@export_group("Adaptive Tactics")
@export var adaptive_tactics_enabled: bool = true
@export var tactic_score_randomness: float = 0.18
@export var tactic_switch_advantage: float = 0.14
@export var low_morale_tactical_penalty: float = 0.40
@export var damaged_wing_tactical_penalty: float = 0.30
@export var tactic_reconsider_interval: float = 9.0
@export var defensive_tactic_health_threshold: float = 0.48

@export_group("AI Diagnostics")
@export var ai_debug_enabled: bool = false
@export var ai_debug_interval: float = 2.0
@export var ai_debug_draw_targets: bool = false

var ship_ai_states: Array[int] = []
var ship_ai_state_timers: Array[float] = []
var ship_ai_decision_timers: Array[float] = []
var ship_ai_attack_timers: Array[float] = []
var ship_ai_evasion_timers: Array[float] = []
var ship_ai_evasion_cooldowns: Array[float] = []
var ship_ai_reposition_timers: Array[float] = []
var ship_ai_contact_confidence: Array[float] = []
var ship_ai_threat_scores: Array[float] = []
var ship_ai_damage_pressure: Array[float] = []
var ship_ai_orbit_bias: Array[float] = []
var ship_ai_evasion_directions: Array[float] = []
var ship_ai_last_seen_positions: Array[Vector2] = []
var ship_ai_last_seen_velocities: Array[Vector2] = []
var ship_ai_target_positions: Array[Vector2] = []
var ship_ai_role_offsets: Array[Vector2] = []
var ship_ai_memory: Array[Dictionary] = []

var player_acceleration: Vector2 = Vector2.ZERO
var previous_player_velocity: Vector2 = Vector2.ZERO
var has_player_velocity_sample: bool = false
var player_contact_confidence: float = 0.0
var player_contact_age: float = 0.0
var brain_update_timer: float = 0.0
var squad_attack_launch_cooldown: float = 0.0
var ai_debug_timer: float = 0.0
var current_tactic_score: float = 0.0
var last_tactic_evaluation: Dictionary = {}

# ------------------------------------------------------------
# PLAYER COLLISION PROTECTION
# ------------------------------------------------------------

@export_group("Player Collision Protection")
@export var minimum_player_distance: float = 560.0
@export var emergency_escape_speed: float = 260.0
@export var patrol_player_margin: float = 40.0
@export var collision_audit_interval: float = 1.0
var collision_audit_timer: float = 0.0

# ------------------------------------------------------------
# SHIP ROTATION
# Sprite art is assumed to face UP at local rotation zero.
# ------------------------------------------------------------

@export_group("Ship Rotation")
# UP-facing sprite: PI/2. RIGHT-facing sprite: 0.0.
@export var ship_forward_angle_offset: float = PI / 2.0
@export var maximum_turn_speed: float = 2.4
@export var turn_acceleration: float = 5.0
@export var turn_response: float = 3.0

# ------------------------------------------------------------
# REGROUPING
# ------------------------------------------------------------

@export_group("Regrouping")
@export var regroup_speed: float = 320.0
@export var regroup_acceleration: float = 380.0
@export var regroup_response: float = 2.0
@export var regroup_arrival_distance: float = 55.0
@export var regroup_velocity_tolerance: float = 90.0

# ------------------------------------------------------------
# MORALE, FEAR AND COMMUNICATION
# ------------------------------------------------------------

@export_group("Squad Morale and Fear")
@export_range(1, 5, 1) var fear_trigger_destroyed_count: int = 2
@export_range(0.0, 1.0) var first_loss_morale_penalty: float = 0.18
@export_range(0.0, 1.0) var second_loss_morale_penalty: float = 0.38
@export_range(0.0, 1.0) var damage_fear_gain: float = 0.12
@export var fear_retreat_distance_multiplier: float = 2.2
@export var fear_retreat_speed_multiplier: float = 1.18
@export var fear_movement_response: float = 2.2
@export var morale_recovery_rate: float = 0.035
@export var fear_recovery_rate: float = 0.018
@export var fear_reaction_min_duration: float = 2.0

@export_group("Squad Communications")
@export var communication_cooldown: float = 1.1
@export var damage_callout_threshold: float = 20.0
@export var support_request_health_ratio: float = 0.55
@export var support_request_range: float = 1400.0
@export var communication_debug: bool = false

@export_group("Combat Tactics")
@export var tactical_change_min: float = 8.0
@export var tactical_change_max: float = 14.0
@export var tactical_flank_width: float = 230.0
@export var tactical_motion_amplitude: float = 85.0
@export var tactical_motion_frequency: float = 0.42
@export var tactical_blend_duration: float = 2.0
@export var search_last_position_duration: float = 4.0

var fear_reaction_timer: float = 0.0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

# ============================================================
# INITIALIZATION
# ============================================================

func _ready() -> void:
	rng.randomize()
	add_to_group(SQUADRON_CONTROLLER_GROUP)
	player = resolve_player()
	ships.clear()
	ships.append(get_node_or_null(fighter_lead_path) as Node2D)
	ships.append(get_node_or_null(fighter_left_path) as Node2D)
	ships.append(get_node_or_null(fighter_right_path) as Node2D)
	ships.append(get_node_or_null(interceptor_left_path) as Node2D)
	ships.append(get_node_or_null(interceptor_right_path) as Node2D)

	if not validate_ships():
		set_physics_process(false)
		return

	for i in range(ships.size()):
		var ship: Node2D = ships[i]
		ship.position = patrol_offsets[i]
		ship.rotation = 0.0
		# The squadron controller owns movement. Child weapon nodes
		# remain enabled and can continue their own processing.
		ship.set_physics_process(false)
		if ship is RigidBody2D:
			var rigid_ship := ship as RigidBody2D
			rigid_ship.freeze = true
			rigid_ship.sleeping = true

		ship_velocities.append(Vector2.ZERO)
		ship_angular_velocities.append(0.0)
		ship_destroyed_flags.append(false)
		ship_morale.append(1.0)
		ship_fear.append(0.0)
		ship_orders.append(&"PATROL")
		ship_order_targets.append(Vector2.ZERO)
		ship_comms_cooldowns.append(0.0)
		ship_maneuver_phases.append(rng.randf_range(0.0, TAU))
		ship_combat_orbit_angles.append(rng.randf_range(-PI, PI))
		ship_combat_orbit_directions.append(-1.0 if i == 1 or i == 3 else 1.0)
		ship_combat_orbit_radii.append(
			rng.randf_range(fighter_combat_distance_min, fighter_combat_distance_max)
			if i <= 2
			else rng.randf_range(interceptor_combat_distance_min, interceptor_combat_distance_max)
		)
		ship_combat_target_positions.append(ship.global_position)
		ship_ai_states.append(ShipAIState.ORBIT)
		ship_ai_state_timers.append(0.0)
		ship_ai_decision_timers.append(rng.randf_range(0.0, combat_brain_update_interval))
		ship_ai_attack_timers.append(0.0)
		ship_ai_evasion_timers.append(0.0)
		ship_ai_evasion_cooldowns.append(0.0)
		ship_ai_reposition_timers.append(0.0)
		ship_ai_contact_confidence.append(0.0)
		ship_ai_threat_scores.append(0.0)
		ship_ai_damage_pressure.append(0.0)
		ship_ai_orbit_bias.append(rng.randf_range(-0.24, 0.24))
		ship_ai_evasion_directions.append(-1.0 if i % 2 == 0 else 1.0)
		ship_ai_last_seen_positions.append(Vector2.ZERO)
		ship_ai_last_seen_velocities.append(Vector2.ZERO)
		ship_ai_target_positions.append(ship.global_position)
		ship_ai_role_offsets.append(_get_default_role_offset(i))
		ship_ai_memory.append({
			"last_state": ShipAIState.ORBIT,
			"last_state_change": 0.0,
			"last_contact_time": 0.0,
			"last_evasive_time": -999.0,
			"last_attack_time": -999.0,
			"last_damage_time": -999.0,
			"last_goal": ship.global_position,
			"intent": &"PATROL",
			"target_confidence": 0.0,
			"break_reason": &"NONE"
		})

		register_ship(i)
		initialize_ship_durability(i)

	patrol_heading = Vector2.UP.rotated(global_rotation)
	patrol_target_heading = patrol_heading
	patrol_target_speed = rng.randf_range(patrol_min_speed, patrol_max_speed)
	patrol_direction_timer = 3.0
	enforce_player_collision_exceptions()
	collision_audit_timer = collision_audit_interval
	leader_index = 0

	for i in range(ships.size()):
		if ship_is_alive(i):
			_set_ship_order(i, &"PATROL_FORMATION", ships[i].global_position)
			_update_ship_brain_metadata(i)

	validate_all_ship_ai_states()
	if ai_debug_enabled:
		print_combat_ai_configuration()
	broadcast_communication(
		-1,
		"Crimson Squadron online. All wings, maintain patrol formation.",
		&"SQUADRON_READY",
		global_position
	)

# ============================================================
# VALIDATION AND REFERENCES
# ============================================================

func validate_ships() -> bool:
	if ships.size() != 5:
		push_error("CRIMSON SQUADRON: Expected exactly five ships.")
		return false
	for i in range(ships.size()):
		if ships[i] == null:
			push_error("CRIMSON SQUADRON: Missing ship at index %d." % i)
			return false
	return true

func resolve_player() -> Node2D:
	var found: Node = get_node_or_null(player_path)
	if found is Node2D:
		return found as Node2D
	var group_player: Node = get_tree().get_first_node_in_group("player")
	if group_player is Node2D:
		return group_player as Node2D
	return null

func player_is_valid() -> bool:
	return player != null and is_instance_valid(player)

func ship_is_alive(index: int) -> bool:
	if index < 0 or index >= ships.size():
		return false
	if index >= ship_destroyed_flags.size() or ship_destroyed_flags[index]:
		return false
	return is_instance_valid(ships[index])

# ============================================================
# RADAR REGISTRATION
# ============================================================

func register_ship(index: int) -> void:
	if index < 0 or index >= ships.size():
		return
	var ship: Node2D = ships[index]
	if not is_instance_valid(ship):
		return
	if index <= 2:
		ship.remove_from_group(INTERCEPTOR_RADAR_GROUP)
		if not ship.is_in_group(FIGHTER_RADAR_GROUP):
			ship.add_to_group(FIGHTER_RADAR_GROUP)
	else:
		ship.remove_from_group(FIGHTER_RADAR_GROUP)
		if not ship.is_in_group(INTERCEPTOR_RADAR_GROUP):
			ship.add_to_group(INTERCEPTOR_RADAR_GROUP)
	ship.set_meta("squadron_ship_index", index)
	ship.set_meta("squadron_controller_group", SQUADRON_CONTROLLER_GROUP)
	ship.set_meta("squad_role", _role_name(index))
	ship.set_meta("squad_is_leader", index == leader_index)

func refresh_radar_registration() -> void:
	for i in range(ships.size()):
		if ship_is_alive(i):
			register_ship(i)

# ============================================================
# DURABILITY INITIALIZATION AND VITALS
# ============================================================

func initialize_ship_durability(index: int) -> void:
	var max_health: float
	var max_armor: float
	if index <= 2:
		max_health = fighter_max_health
		max_armor = fighter_max_armor
	else:
		max_health = interceptor_max_health
		max_armor = interceptor_max_armor
	ship_max_health.append(max_health)
	ship_max_armor.append(max_armor)
	ship_health.append(max_health)
	ship_armor.append(max_armor)
	update_ship_vitals_metadata(index)

func update_ship_vitals_metadata(index: int) -> void:
	if not ship_is_alive(index):
		return
	var ship: Node2D = ships[index]
	ship.set_meta("health", ship_health[index])
	ship.set_meta("armor", ship_armor[index])
	ship.set_meta("max_health", ship_max_health[index])
	ship.set_meta("max_armor", ship_max_armor[index])
	ship.set_meta("is_destroyed", false)
	if index < ship_morale.size():
		ship.set_meta("squad_morale", ship_morale[index])
		ship.set_meta("squad_fear", ship_fear[index])
		ship.set_meta("squad_order", ship_orders[index])
		ship.set_meta("squad_order_target", ship_order_targets[index])
		ship.set_meta("squad_leader_index", leader_index)
		ship.set_meta("squad_last_known_player_position", last_known_player_position)
		ship.set_meta("squad_attack_authorized", current_state == SquadronState.COMBAT)

# ============================================================
# DAMAGE SYSTEM
# Call apply_damage_to_ship() from projectile hit code.
# Target can be the ship root or a descendant collision node.
# Armor absorbs damage before health.
# ============================================================

func apply_damage_to_ship(target: Node, damage_amount: float) -> bool:
	if target == null or damage_amount <= 0.0:
		return false
	var index: int = find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return false
	var remaining_damage: float = damage_amount
	var absorbed_damage: float = minf(ship_armor[index], remaining_damage)
	ship_armor[index] -= absorbed_damage
	remaining_damage -= absorbed_damage
	if remaining_damage > 0.0:
		ship_health[index] = maxf(0.0, ship_health[index] - remaining_damage)
	update_ship_vitals_metadata(index)
	ship_damaged.emit(ships[index], ship_health[index], ship_armor[index], damage_amount)
	_react_to_ship_damage(index, damage_amount)
	_on_ship_took_heavy_damage(index, damage_amount)
	if ship_health[index] <= 0.0:
		destroy_ship(index)
	return true

func damage_ship(target: Node, damage_amount: float) -> bool:
	return apply_damage_to_ship(target, damage_amount)

func find_ship_index(target: Node) -> int:
	var current: Node = target
	while current != null:
		for i in range(ships.size()):
			if current == ships[i]:
				return i
		current = current.get_parent()
	return -1

func get_ship_vitals(target: Node) -> Dictionary:
	var index: int = find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return {}
	return {
		"health": ship_health[index],
		"max_health": ship_max_health[index],
		"armor": ship_armor[index],
		"max_armor": ship_max_armor[index],
		"destroyed": ship_destroyed_flags[index]
	}

func get_ship_vitals_by_index(index: int) -> Dictionary:
	if not ship_is_alive(index):
		return {}
	return {
		"health": ship_health[index],
		"max_health": ship_max_health[index],
		"armor": ship_armor[index],
		"max_armor": ship_max_armor[index],
		"destroyed": ship_destroyed_flags[index]
	}

# ============================================================
# SHIP DESTRUCTION
# ============================================================

func destroy_ship(index: int) -> void:
	if index < 0 or index >= ships.size() or not ship_is_alive(index):
		return
	var ship: Node2D = ships[index]
	ship_destroyed_flags[index] = true
	ship_health[index] = 0.0
	_cleanup_destroyed_ship_ai(index)
	_on_squad_member_destroyed(index)
	ship.remove_from_group(FIGHTER_RADAR_GROUP)
	ship.remove_from_group(INTERCEPTOR_RADAR_GROUP)
	ship.set_meta("health", 0.0)
	ship.set_meta("armor", ship_armor[index])
	ship.set_meta("is_destroyed", true)
	ship_destroyed_signal.emit(ship, ship.name)
	disable_ship_collisions(ship)
	ship.hide()
	ship.queue_free()

func disable_ship_collisions(node: Node) -> void:
	if node is CollisionShape2D:
		(node as CollisionShape2D).set_deferred("disabled", true)
	if node is CollisionPolygon2D:
		(node as CollisionPolygon2D).set_deferred("disabled", true)
	if node is CollisionObject2D:
		var collision_object := node as CollisionObject2D
		collision_object.set_deferred("collision_layer", 0)
		collision_object.set_deferred("collision_mask", 0)
	for child in node.get_children():
		disable_ship_collisions(child)

# ============================================================
# MAIN PHYSICS LOOP
# ============================================================

func _physics_process(delta: float) -> void:
	if not player_is_valid():
		player = resolve_player()
	update_player_motion(delta)
	update_squadron_awareness(delta)
	update_morale_and_communications(delta)
	_update_advanced_ai_timers(delta)
	collision_audit_timer -= delta
	if collision_audit_timer <= 0.0:
		enforce_player_collision_exceptions()
		refresh_radar_registration()
		collision_audit_timer = collision_audit_interval
	match current_state:
		SquadronState.PATROL:
			if should_enter_combat():
				enter_combat()
			else:
				update_patrol(delta)
		SquadronState.COMBAT:
			update_combat_tracking(delta)
			if current_state == SquadronState.COMBAT:
				_run_ship_ai_pre_movement_checks()
				update_combat_movement(delta)
		SquadronState.REGROUP:
			if should_enter_combat() and lost_ship_count < fear_trigger_destroyed_count:
				enter_combat()
			else:
				update_regroup(delta)
		SquadronState.FEAR:
			update_fear(delta)

	if current_state == SquadronState.COMBAT:
		_run_post_decision_ai_updates(delta)
		_run_ship_ai_post_movement_checks()

# ============================================================
# SQUADRON INTELLIGENCE, STATE AND ORDERS
# ============================================================

func _set_squadron_state(new_state: int) -> void:
	if current_state == new_state:
		return
	var previous_state := current_state
	current_state = new_state
	for i in range(ships.size()):
		if ship_is_alive(i):
			_update_ship_brain_metadata(i)
	squadron_state_changed.emit(previous_state, new_state)

func _role_name(index: int) -> StringName:
	match index:
		0:
			return &"FIGHTER_LEAD"
		1:
			return &"FIGHTER_LEFT"
		2:
			return &"FIGHTER_RIGHT"
		3:
			return &"INTERCEPTOR_LEFT"
		4:
			return &"INTERCEPTOR_RIGHT"
	return &"UNKNOWN"

func _update_ship_brain_metadata(index: int) -> void:
	if not ship_is_alive(index):
		return
	var ship := ships[index]
	ship.set_meta("squad_role", _role_name(index))
	ship.set_meta("squad_is_leader", index == leader_index)
	ship.set_meta("squad_leader_index", leader_index)
	ship.set_meta("squad_morale", ship_morale[index])
	ship.set_meta("squad_fear", ship_fear[index])
	ship.set_meta("squad_order", ship_orders[index])
	ship.set_meta("squad_order_target", ship_order_targets[index])
	ship.set_meta("squad_last_known_player_position", last_known_player_position)
	ship.set_meta("squad_player_contact", current_state == SquadronState.COMBAT)
	ship.set_meta("squad_fear_state", current_state == SquadronState.FEAR)
	ship.set_meta("squad_attack_authorized", current_state == SquadronState.COMBAT)
	ship.set_meta("squad_fire_mode", &"CONTROLLED_BURSTS")
	if index < ship_ai_states.size():
		ship.set_meta("squad_ai_state", _ship_ai_state_name(ship_ai_states[index]))
		ship.set_meta("squad_ai_confidence", ship_ai_contact_confidence[index])
		ship.set_meta("squad_ai_threat", ship_ai_threat_scores[index])
		ship.set_meta("squad_ai_target", ship_ai_target_positions[index])


func _set_ship_order(index: int, order: StringName, target_position: Vector2) -> void:
	if not ship_is_alive(index):
		return
	if ship_orders[index] == order and ship_order_targets[index].distance_squared_to(target_position) < 4.0:
		return
	ship_orders[index] = order
	ship_order_targets[index] = target_position
	var ship := ships[index]
	ship.set_meta("squad_order", order)
	ship.set_meta("squad_order_target", target_position)
	ship.set_meta("squad_attack_authorized", current_state == SquadronState.COMBAT)
	ship.set_meta("squad_fire_mode", &"CONTROLLED_BURSTS")
	squad_order_issued.emit(ship, order, target_position)

func broadcast_communication(sender_index: int, message: String, event_type: StringName, target_position: Vector2 = Vector2.ZERO) -> void:
	var sender: Node2D = null
	if ship_is_alive(sender_index):
		sender = ships[sender_index]
	var shared_position := target_position
	if shared_position == Vector2.ZERO and has_last_known_player_position:
		shared_position = last_known_player_position
	var record := {
		"time": Time.get_ticks_msec() / 1000.0,
		"sender": sender.name if sender != null else "SQUADRON",
		"message": message,
		"type": event_type,
		"position": shared_position
	}
	radio_history.append(record)
	while radio_history.size() > MAX_RADIO_HISTORY:
		radio_history.pop_front()
	squadron_communication.emit(sender, message, event_type, shared_position)
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		ships[i].set_meta("squad_last_message", message)
		ships[i].set_meta("squad_last_message_type", event_type)
		ships[i].set_meta("squad_shared_player_position", shared_position)
		ships[i].set_meta("squad_message_timestamp", record["time"])
	if communication_debug:
		print("[CRIMSON RADIO] ", record["sender"], ": ", message)

func get_radio_history() -> Array[Dictionary]:
	return radio_history.duplicate(true)

func get_squad_directive(target: Node) -> Dictionary:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return {}
	return {
		"index": index,
		"role": _role_name(index),
		"order": ship_orders[index],
		"order_target": ship_order_targets[index],
		"morale": ship_morale[index],
		"fear": ship_fear[index],
		"is_leader": index == leader_index,
		"leader_index": leader_index,
		"state": current_state,
		"player_known": has_last_known_player_position,
		"last_known_player_position": last_known_player_position,
		"attack_authorized": current_state == SquadronState.COMBAT,
		"fire_mode": &"CONTROLLED_BURSTS"
	}

# ============================================================
# DAMAGE REACTION, SUPPORT REQUESTS AND SQUAD MORALE
# ============================================================

func _react_to_ship_damage(index: int, damage_amount: float) -> void:
	if not ship_is_alive(index):
		return
	var durability := maxf(ship_max_health[index] + ship_max_armor[index], 1.0)
	var fear_gain := clampf((damage_amount / durability) * damage_fear_gain, 0.01, 0.16)
	ship_fear[index] = minf(1.0, ship_fear[index] + fear_gain)
	ship_morale[index] = maxf(0.0, ship_morale[index] - fear_gain * 0.25)
	_update_ship_brain_metadata(index)
	ship_morale_changed.emit(ships[index], ship_morale[index], ship_fear[index])
	for other_index in range(ships.size()):
		if other_index == index or not ship_is_alive(other_index):
			continue
		var distance := ships[other_index].global_position.distance_to(ships[index].global_position)
		if distance <= support_request_range:
			ship_fear[other_index] = minf(1.0, ship_fear[other_index] + fear_gain * 0.12)
			_update_ship_brain_metadata(other_index)
	var health_ratio := ship_health[index] / maxf(ship_max_health[index], 1.0)
	if current_state == SquadronState.COMBAT:
		_assign_emergency_wingman_support(index)
	if health_ratio <= support_request_health_ratio:
		var support_index := _find_nearest_support_ship(index)
		if support_index >= 0:
			_set_ship_order(support_index, &"SUPPORT_WINGMAN", ships[index].global_position)
	if damage_amount >= damage_callout_threshold and ship_comms_cooldowns[index] <= 0.0:
		broadcast_communication(index, "Taking fire! Requesting wing cover.", &"WINGMAN_UNDER_FIRE", ships[index].global_position)
		ship_comms_cooldowns[index] = communication_cooldown * 2.0

func _find_nearest_support_ship(damaged_index: int) -> int:
	var best_index := -1
	var best_distance := INF
	if not ship_is_alive(damaged_index):
		return -1
	for i in range(ships.size()):
		if i == damaged_index or not ship_is_alive(i):
			continue
		var distance := ships[i].global_position.distance_to(ships[damaged_index].global_position)
		if distance < best_distance:
			best_distance = distance
			best_index = i
	if best_distance > support_request_range:
		return -1
	return best_index

func _find_support_target(support_index: int) -> Node2D:
	var best_index := -1
	var best_distance := INF
	for i in range(ships.size()):
		if i == support_index or not ship_is_alive(i):
			continue
		var health_ratio := ship_health[i] / maxf(ship_max_health[i], 1.0)
		if health_ratio > support_request_health_ratio:
			continue
		var distance := ships[support_index].global_position.distance_to(ships[i].global_position)
		if distance < best_distance:
			best_distance = distance
			best_index = i
	if best_index >= 0:
		return ships[best_index]
	return null

func _get_average_squad_morale() -> float:
	var total := 0.0
	var count := 0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		total += ship_morale[i]
		count += 1
	if count == 0:
		return 0.0
	return total / float(count)

func _on_squad_member_destroyed(index: int) -> void:
	lost_ship_count += 1
	var destroyed_name := "Wingman"
	if index >= 0 and index < ships.size() and is_instance_valid(ships[index]):
		destroyed_name = ships[index].name
	broadcast_communication(-1, destroyed_name + " has been destroyed! All wings, report status.", &"WINGMAN_DESTROYED", last_known_player_position)
	var morale_penalty := first_loss_morale_penalty
	if lost_ship_count >= fear_trigger_destroyed_count:
		morale_penalty = second_loss_morale_penalty
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		ship_morale[i] = maxf(0.0, ship_morale[i] - morale_penalty)
		ship_fear[i] = minf(1.0, ship_fear[i] + morale_penalty * 0.85)
		_update_ship_brain_metadata(i)
		ship_morale_changed.emit(ships[i], ship_morale[i], ship_fear[i])
	if index == leader_index:
		_assign_new_leader()
	if lost_ship_count >= fear_trigger_destroyed_count:
		_activate_squad_fear()
	else:
		broadcast_communication(leader_index, "Formation damaged. Maintain spacing and cover each other.", &"FORMATION_DAMAGED", last_known_player_position)

func _assign_new_leader() -> void:
	var new_leader := -1
	for i in [1, 2, 0, 3, 4]:
		if ship_is_alive(i):
			new_leader = i
			break
	if new_leader < 0:
		return
	leader_index = new_leader
	for i in range(ships.size()):
		if ship_is_alive(i):
			_update_ship_brain_metadata(i)
	broadcast_communication(leader_index, ships[leader_index].name + " assumes squadron command.", &"LEADER_REPLACED", last_known_player_position)

func _activate_squad_fear() -> void:
	if current_state == SquadronState.FEAR:
		return
	_set_squadron_state(SquadronState.FEAR)
	fear_reaction_timer = fear_reaction_min_duration
	lost_player_timer = 0.0
	broadcast_communication(leader_index, "Two ships lost! Break attack pattern. Defensive withdrawal. Stay together!", &"SQUADRON_FEAR_RESPONSE", last_known_player_position)
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		ship_morale[i] = minf(ship_morale[i], 0.42)
		ship_fear[i] = maxf(ship_fear[i], 0.78)
		_set_ship_order(i, &"EVASIVE_WITHDRAW", last_known_player_position)
		_update_ship_brain_metadata(i)

func update_morale_and_communications(delta: float) -> void:
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		ship_comms_cooldowns[i] = maxf(0.0, ship_comms_cooldowns[i] - delta)
		if current_state == SquadronState.PATROL:
			ship_morale[i] = minf(1.0, ship_morale[i] + morale_recovery_rate * delta)
			ship_fear[i] = maxf(0.0, ship_fear[i] - fear_recovery_rate * delta)
		elif current_state == SquadronState.REGROUP:
			ship_morale[i] = minf(1.0, ship_morale[i] + morale_recovery_rate * delta * 1.5)
			ship_fear[i] = maxf(0.0, ship_fear[i] - fear_recovery_rate * delta * 2.0)
		_update_ship_brain_metadata(i)

# ============================================================
# TACTICAL COMBAT BEHAVIOR
# ============================================================

func _is_player_trackable_by_squad() -> bool:
	if not player_is_valid():
		return false
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		if ships[i].global_position.distance_to(player.global_position) <= tracking_range:
			return true
	return false

func _get_combat_tracking_position() -> Vector2:
	if _is_player_trackable_by_squad():
		last_known_player_position = player.global_position
		has_last_known_player_position = true
	if has_last_known_player_position:
		return last_known_player_position
	if player_is_valid():
		return player.global_position
	return global_position

func _update_tactical_cycle(delta: float) -> void:
	tactical_timer -= delta
	if tactical_timer > 0.0:
		return

	tactical_timer = rng.randf_range(tactical_change_min, tactical_change_max)
	if adaptive_tactics_enabled:
		tactical_timer = minf(tactical_timer, tactic_reconsider_interval)
	var selected_tactic := _choose_adaptive_tactic()
	if selected_tactic == current_tactic:
		return

	previous_tactic = current_tactic
	current_tactic = selected_tactic
	tactic_blend = 0.0
	_assign_combat_orders()
	var tactic_message := _get_tactic_communication(current_tactic)
	broadcast_communication(
		leader_index,
		tactic_message,
		&"TACTICAL_CHANGE",
		_get_combat_tracking_position()
	)

func _choose_alternative_tactic() -> int:
	var options: Array[int] = [
		SquadTactic.WIDE_FLANK,
		SquadTactic.CROSSING_ATTACK,
		SquadTactic.DEFENSIVE_SCREEN,
		SquadTactic.REAR_INTERCEPT
	]
	options.erase(current_tactic)
	return options[rng.randi_range(0, options.size() - 1)]

func _get_tactic_communication(tactic: int) -> String:
	match tactic:
		SquadTactic.WIDE_FLANK:
			return "Wings spread out. Execute wide flank."
		SquadTactic.CROSSING_ATTACK:
			return "Crossing maneuver. Change attack vector."
		SquadTactic.DEFENSIVE_SCREEN:
			return "Defensive screen. Protect damaged wings."
		SquadTactic.REAR_INTERCEPT:
			return "Interceptors widen and screen the hostile rear."
	return "Adjusting attack vectors."


func _assign_combat_orders() -> void:
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		var order: StringName
		if i == leader_index:
			order = &"COORDINATE_ATTACK"
		elif i == 1:
			order = &"FLANK_PORT"
		elif i == 2:
			order = &"FLANK_STARBOARD"
		elif i == 3:
			order = &"SCOUT_AND_MARK"
		else:
			order = &"SCREEN_AND_SUPPORT"
		if current_tactic == SquadTactic.DEFENSIVE_SCREEN and i >= 3:
			order = &"DEFEND_WING"
		if ship_fear[i] >= 0.75:
			order = &"EVASIVE_WITHDRAW"
		_set_ship_order(i, order, _get_combat_tracking_position())
		_update_ship_brain_metadata(i)

func _get_dynamic_combat_offset(index: int) -> Vector2:
	var time := combat_elapsed_time
	var phase := ship_maneuver_phases[index]
	var old_offset := _get_offset_for_tactic(index, previous_tactic, time, phase)
	var new_offset := _get_offset_for_tactic(index, current_tactic, time, phase)
	return old_offset.lerp(new_offset, smoothstep(0.0, 1.0, tactic_blend))

func _get_offset_for_tactic(index: int, tactic: int, time: float, phase: float) -> Vector2:
	var offset := combat_slot_offsets[index]
	var side := -1.0 if index == 1 or index == 3 else 1.0
	var sway := sin(time * tactical_motion_frequency + phase)
	var bob := cos(time * tactical_motion_frequency * 0.73 + phase)
	match tactic:
		SquadTactic.WIDE_FLANK:
			if index == 1 or index == 2:
				offset.x += side * tactical_flank_width
			elif index >= 3:
				offset.x += side * tactical_flank_width * 0.65
				offset.y += 100.0
		SquadTactic.CROSSING_ATTACK:
			if index == 1 or index == 2:
				offset.x += side * (180.0 + sway * 180.0)
				offset.y += 100.0 + bob * 110.0
			elif index >= 3:
				offset.x += side * 170.0
				offset.y += bob * 130.0
		SquadTactic.DEFENSIVE_SCREEN:
			if index <= 2:
				offset.y += 110.0
				offset.x += sway * 95.0
			else:
				offset.x += side * 120.0
				offset.y += 180.0 + bob * 65.0
		SquadTactic.REAR_INTERCEPT:
			if index <= 2:
				offset.x += side * 75.0
				offset.y += sway * 100.0
			else:
				offset.x += side * (tactical_flank_width + sway * 110.0)
				offset.y += 180.0 + bob * 90.0
	if index == 0:
		offset += Vector2(sway * 45.0, bob * 30.0)
	elif index == 1 or index == 2:
		offset += Vector2(side * sway * tactical_motion_amplitude, bob * tactical_motion_amplitude * 0.55)
	else:
		offset += Vector2(side * bob * tactical_motion_amplitude * 0.8, sway * tactical_motion_amplitude)
	return offset

# ============================================================
# COMBAT ENTRY AND TRACKING
# ============================================================

func enter_combat() -> void:
	if not player_is_valid():
		return
	if lost_ship_count >= fear_trigger_destroyed_count and _get_average_squad_morale() < 0.72:
		last_known_player_position = player.global_position
		has_last_known_player_position = true
		_set_squadron_state(SquadronState.FEAR)
		lost_player_timer = 0.0
		for i in range(ships.size()):
			if not ship_is_alive(i):
				continue
			ship_fear[i] = maxf(ship_fear[i], 0.65)
			_set_ship_order(i, &"EVASIVE_WITHDRAW", last_known_player_position)
			_update_ship_brain_metadata(i)
		broadcast_communication(leader_index, "Hostile reacquired. Maintain defensive distance. Do not re-engage.", &"FEARFUL_REACQUISITION", last_known_player_position)
		return

	_set_squadron_state(SquadronState.COMBAT)
	lost_player_timer = 0.0
	has_announced_lost_contact = false
	has_announced_contact = true
	last_known_player_position = player.global_position
	has_last_known_player_position = true
	player_contact_confidence = maxf(player_contact_confidence, 0.72)
	player_contact_age = 0.0
	combat_elapsed_time = 0.0
	brain_update_timer = 0.0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		ship_ai_contact_confidence[i] = maxf(ship_ai_contact_confidence[i], 0.72)
		ship_ai_last_seen_positions[i] = player.global_position
		ship_ai_last_seen_velocities[i] = player_velocity
		ship_ai_memory[i]["last_contact_time"] = combat_elapsed_time
		ship_ai_threat_scores[i] = 0.0
		ship_ai_damage_pressure[i] *= 0.5
		ship_ai_states[i] = ShipAIState.APPROACH if i <= 2 else ShipAIState.SCREEN
		ship_ai_state_timers[i] = 1.2
	squad_attack_launch_cooldown = 0.0
	current_tactic = SquadTactic.WIDE_FLANK
	previous_tactic = current_tactic
	tactic_blend = 1.0
	tactical_timer = rng.randf_range(tactical_change_min, tactical_change_max)
	# Capture orientation once. Do not rotate this frame with player rotation.
	combat_formation_rotation = player.global_rotation
	var world_parent: Node = get_parent()

	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		var ship: Node2D = ships[i]
		var orbit_difference := ship.global_position - player.global_position
		if orbit_difference.length_squared() > 100.0:
			ship_combat_orbit_angles[i] = orbit_difference.angle()
		else:
			ship_combat_orbit_angles[i] = combat_slot_offsets[i].rotated(combat_formation_rotation).angle()
		if i == 0:
			ship_combat_orbit_directions[i] = 1.0
		elif i == 1:
			ship_combat_orbit_directions[i] = -1.0
		elif i == 2:
			ship_combat_orbit_directions[i] = 1.0
		elif i == 3:
			ship_combat_orbit_directions[i] = -1.0
		else:
			ship_combat_orbit_directions[i] = 1.0
		if i <= 2:
			ship_combat_orbit_radii[i] = rng.randf_range(fighter_combat_distance_min, fighter_combat_distance_max)
		else:
			ship_combat_orbit_radii[i] = rng.randf_range(interceptor_combat_distance_min, interceptor_combat_distance_max)
		ship_combat_target_positions[i] = ship.global_position
		if ship.get_parent() != world_parent:
			ship.reparent(world_parent, true)
		var world_offset := ship.global_position - global_position
		var rotational_velocity := Vector2(-patrol_angular_velocity * world_offset.y, patrol_angular_velocity * world_offset.x)
		ship_velocities[i] = patrol_velocity + rotational_velocity
		ship_angular_velocities[i] = 0.0

	enforce_player_collision_exceptions()
	refresh_radar_registration()
	broadcast_communication(leader_index, "CONTACT! Hostile vessel detected. Wings, form combat positions.", &"PLAYER_DETECTED", last_known_player_position)
	_assign_combat_orders()

func update_combat_tracking(delta: float) -> void:
	if not player_is_valid():
		lost_player_timer += delta
	else:
		var nearest_distance := INF
		for i in range(ships.size()):
			if not ship_is_alive(i):
				continue
			nearest_distance = minf(nearest_distance, ships[i].global_position.distance_to(player.global_position))
		if nearest_distance <= tracking_range:
			last_known_player_position = player.global_position
			has_last_known_player_position = true
			if lost_player_timer > 0.0 or has_announced_lost_contact:
				broadcast_communication(leader_index, "Hostile reacquired. Updating shared targeting data.", &"PLAYER_REACQUIRED", last_known_player_position)
			lost_player_timer = 0.0
			has_announced_lost_contact = false
		else:
			lost_player_timer += delta
	if lost_player_timer >= lost_player_grace_time:
		if not has_announced_lost_contact:
			broadcast_communication(leader_index, "Contact lost. Search the last known hostile position.", &"PLAYER_LOST", last_known_player_position)
			has_announced_lost_contact = true
		begin_regroup()

# ============================================================
# INDIVIDUAL COMBAT MOVEMENT
# Fighters operate closer to the player. Interceptors operate
# farther out and screen the flanks. Each ship has its own orbit.
# Ship nose turns toward desired travel direction before thrust.
# ============================================================

func update_combat_movement(delta: float) -> void:
	if not player_is_valid() and not has_last_known_player_position:
		return

	combat_elapsed_time += delta
	tactic_blend = minf(
		tactic_blend + delta / maxf(tactical_blend_duration, 0.01),
		1.0
	)
	_update_tactical_cycle(delta)
	_update_combat_brains(delta)

	var tracked_position := _get_combat_tracking_position()
	var predicted_target := _get_predicted_player_position(combat_prediction_time)
	var reference_player_position := player.global_position if player_is_valid() else tracked_position

	# Calculate every goal from the same frame snapshot. This avoids
	# order-dependent corrections while earlier ships are being moved.
	var goals: Array[Vector2] = []
	goals.resize(ships.size())
	for i in range(ships.size()):
		if not ship_is_alive(i):
			goals[i] = Vector2.ZERO
			continue
		var goal := _get_individual_combat_goal(i, predicted_target)
		goals[i] = _apply_combat_goal_constraints(i, goal, reference_player_position)

	var next_positions: Array[Vector2] = []
	var next_velocities: Array[Vector2] = []
	next_positions.resize(ships.size())
	next_velocities.resize(ships.size())

	for i in range(ships.size()):
		if not ship_is_alive(i):
			next_positions[i] = Vector2.ZERO
			next_velocities[i] = Vector2.ZERO
			continue
		ship_combat_target_positions[i] = goals[i]
		ship_ai_target_positions[i] = goals[i]
		var velocity := _integrate_advanced_flight(i, goals[i], delta, reference_player_position)
		var candidate := ships[i].global_position + velocity * delta
		candidate = enforce_ship_player_distance(i, candidate, velocity, delta)
		velocity = ship_velocities[i]
		next_positions[i] = candidate
		next_velocities[i] = velocity

	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		ships[i].global_position = next_positions[i]
		ship_velocities[i] = next_velocities[i]
		_update_ship_combat_metadata(i)

func _get_combat_formation_axes() -> Dictionary:
	# Capture the squad's attack frame once. Player rotation cannot
	# continuously rotate the squad's positions during combat.
	var forward := Vector2.UP.rotated(combat_formation_rotation).normalized()
	var lateral := forward.orthogonal().normalized()
	return {"forward": forward, "lateral": lateral}


func _get_coordinated_slot_offset(index: int) -> Vector2:
	var axes := _get_combat_formation_axes()
	var forward: Vector2 = axes["forward"]
	var lateral: Vector2 = axes["lateral"]
	match index:
		0:
			return forward * fighter_lead_forward_offset
		1:
			return forward * fighter_flank_forward_offset - lateral * fighter_flank_side_offset
		2:
			return forward * fighter_flank_forward_offset + lateral * fighter_flank_side_offset
		3:
			return forward * interceptor_rear_forward_offset - lateral * interceptor_rear_side_offset
		4:
			return forward * interceptor_rear_forward_offset + lateral * interceptor_rear_side_offset
	return forward * 650.0


func _get_individual_combat_goal(index: int, predicted_target: Vector2) -> Vector2:
	if not ship_is_alive(index):
		return predicted_target

	var state := ship_ai_states[index]
	var axes := _get_combat_formation_axes()
	var forward: Vector2 = axes["forward"]
	var lateral: Vector2 = axes["lateral"]
	var slot_offset := _get_coordinated_slot_offset(index)
	var slot_direction := slot_offset.normalized()
	if slot_direction.length_squared() < 0.001:
		slot_direction = forward

	# Small synchronized breathing creates life without independent random
	# orbits. All five ships retain a clear and stable role in the attack.
	var phase := combat_elapsed_time * 0.34 + float(index) * 1.17
	var goal := predicted_target + slot_offset
	goal += forward * sin(phase) * combat_slot_breathing
	goal += lateral * cos(phase * 0.83) * combat_slot_breathing * 0.65

	match state:
		ShipAIState.APPROACH:
			pass
		ShipAIState.ATTACK_RUN:
			goal = _get_attack_run_goal(index, predicted_target)
		ShipAIState.REPOSITION:
			var lane := slot_direction.orthogonal()
			goal += lane * sin(combat_elapsed_time * 0.52 + float(index)) * 42.0
		ShipAIState.ORBIT:
			var orbit_lane := slot_direction.orthogonal()
			goal += orbit_lane * sin(combat_elapsed_time * 0.22 + float(index)) * 30.0
		ShipAIState.BREAK_AWAY, ShipAIState.EVADE:
			goal = _get_evasive_goal(index, predicted_target)
		ShipAIState.SCREEN:
			goal = _get_interceptor_screen_goal(index, predicted_target)
		ShipAIState.SUPPORT:
			goal = _get_wingman_support_goal(index, predicted_target)
		ShipAIState.SEARCH:
			goal = _get_search_goal(index)
		ShipAIState.RETURN_TO_FORMATION:
			goal = _get_regroup_goal_for_ship(index)

	# Tactical changes only nudge the role lane. They no longer replace
	# the destination with large continuously-changing offsets.
	if state != ShipAIState.EVADE and state != ShipAIState.BREAK_AWAY:
		var tactic_offset := _get_dynamic_combat_offset(index).rotated(combat_formation_rotation)
		goal += tactic_offset.limit_length(100.0) * 0.12
	return goal

func _apply_combat_goal_constraints(index: int, goal: Vector2, player_position: Vector2) -> Vector2:
	goal = keep_target_outside_player(goal, index, player_position)
	goal = _apply_role_player_distance(index, goal, player_position)
	goal = _apply_role_spacing(index, goal)
	goal = _apply_squadron_boundary_avoidance(index, goal)
	return goal

func _integrate_advanced_flight(
	index: int,
	goal: Vector2,
	delta: float,
	reference_player_position: Vector2
) -> Vector2:
	if not ship_is_alive(index):
		return Vector2.ZERO

	var ship := ships[index]
	var to_goal := goal - ship.global_position
	var distance := to_goal.length()
	var desired_direction := (
		to_goal / distance
		if distance > 0.001
		else Vector2.UP.rotated(ship.global_rotation)
	)

	# Avoidance affects the course the ship turns toward. It is not
	# injected as a large sideways velocity, which was causing visible
	# strafing/drifting even when no obstacle was nearby.
	var separation := calculate_combat_separation(index)
	var avoidance := calculate_player_avoidance(index, reference_player_position)
	var neighbor_avoidance := _calculate_neighbor_velocity_avoidance(index)
	var steering := desired_direction
	steering += separation / maxf(combat_separation_force, 1.0)
	steering += avoidance / maxf(combat_player_avoidance_force, 1.0)
	steering += neighbor_avoidance / maxf(combat_separation_force, 1.0)
	if steering.length_squared() < 0.0001:
		steering = desired_direction
	steering = steering.normalized()

	var current_velocity := ship_velocities[index]
	var desired_speed := _calculate_desired_flight_speed(
		index,
		distance,
		_get_ship_max_combat_speed(index)
	)

	# Player velocity is only used as a small forward-speed prediction.
	# Adding it as a world-space vector to the final velocity made ships
	# slide sideways whenever the player travelled across their heading.
	var target_velocity := Vector2.ZERO
	if player_is_valid() and ship_ai_contact_confidence[index] >= contact_confidence_threshold:
		target_velocity = player_velocity * clampf(
			flight_player_velocity_influence,
			0.0,
			0.22
		)

	# Keep the nose aligned with the actual flight course. Weapon-facing
	# bias is deliberately small; a large bias toward the player made the
	# hull point one way while its momentum carried it another way.
	var desired_angle := _get_desired_combat_facing_angle(index, steering, distance)
	_turn_ship_toward_flight_angle(index, desired_angle, delta)

	var forward := Vector2.UP.rotated(ship.global_rotation).normalized()
	var lateral_axis := forward.orthogonal()
	var forward_speed := current_velocity.dot(forward)
	var lateral_velocity := lateral_axis * current_velocity.dot(lateral_axis)
	var alignment := clampf(forward.dot(steering), -1.0, 1.0)

	# Thrust drops sharply while the nose is far from the flight path.
	# Braking remains fully active during a turn, so the ship sheds speed
	# instead of sweeping sideways through the turn at full velocity.
	var alignment_factor := smoothstep(-0.20, 0.98, alignment)
	var turn_factor := lerpf(
		maxf(flight_alignment_thrust_threshold, flight_turn_slowdown),
		1.0,
		alignment_factor
	)

	var max_speed := _get_ship_max_combat_speed(index)
	if ship_ai_states[index] == ShipAIState.EVADE or ship_ai_states[index] == ShipAIState.BREAK_AWAY:
		desired_speed = minf(max_speed, desired_speed * evasive_speed_multiplier)

	# Feed only the component of player motion along the ship's nose.
	# There is no sideways velocity inheritance from the player.
	var target_forward_speed := target_velocity.dot(forward)
	var desired_forward_speed := clampf(
		desired_speed + target_forward_speed,
		0.0,
		max_speed
	)

	var speed_error := desired_forward_speed - forward_speed
	var acceleration := flight_forward_acceleration
	if speed_error < 0.0:
		acceleration = maxf(flight_reverse_braking, combat_braking_strength)
	var forward_change := clampf(
		speed_error,
		-acceleration * delta,
		acceleration * delta
	)
	if speed_error > 0.0:
		forward_speed += forward_change * turn_factor
	else:
		# Never reduce braking because the ship is turning.
		forward_speed += forward_change

	if alignment < 0.25 and forward_speed > desired_forward_speed:
		forward_speed = move_toward(
			forward_speed,
			desired_forward_speed,
			flight_reverse_braking * delta
		)

	# Exponential lateral damping is frame-rate independent. Increase it
	# during a hard turn to keep the ship's nose and travel direction close.
	var turn_intensity := clampf(
		absf(ship_angular_velocities[index]) / maxf(flight_turn_rate, 0.1),
		0.0,
		1.0
	)
	var effective_lateral_damping := flight_lateral_damping * (1.0 + turn_intensity * 0.45)
	var lateral_decay := 1.0 - exp(-effective_lateral_damping * delta)
	lateral_velocity = lateral_velocity.lerp(Vector2.ZERO, lateral_decay)
	lateral_velocity = lateral_velocity.limit_length(flight_max_lateral_speed)

	# Side-separation is primarily achieved by steering. Retain only a
	# small correction for emergency neighbor clearance.
	var lateral_separation := lateral_axis * (separation + neighbor_avoidance).dot(lateral_axis)
	if lateral_separation.length_squared() > 1.0:
		lateral_velocity += lateral_separation.limit_length(90.0) * delta * 0.055
		lateral_velocity = lateral_velocity.limit_length(flight_max_lateral_speed)

	var result_velocity := forward * forward_speed + lateral_velocity
	return result_velocity.limit_length(max_speed)


func _get_desired_combat_facing_angle(
	index: int,
	desired_heading: Vector2,
	distance: float
) -> float:
	var desired_angle: float = desired_heading.angle() + ship_forward_angle_offset
	if (
		index < 0
		or index >= ship_ai_states.size()
		or ship_ai_states[index] == ShipAIState.ORBIT
	):
		return desired_angle

	var aim_blend: float = _get_role_weapon_facing_blend(index)
	if player_is_valid() and ship_ai_contact_confidence[index] >= contact_confidence_threshold:
		var to_player: Vector2 = player.global_position - ships[index].global_position
		if to_player.length_squared() > 1.0:
			var player_angle: float = to_player.angle() + ship_forward_angle_offset
			if index <= 2 and distance <= flight_arrival_radius * 1.8:
				aim_blend = maxf(aim_blend, formation_facing_blend_near_target)
			desired_angle = lerp_angle(desired_angle, player_angle, aim_blend)
	return desired_angle


func _calculate_desired_flight_speed(index: int, distance: float, max_speed: float) -> float:
	var arrival_radius := flight_arrival_radius
	var is_attack_run := ship_ai_states[index] == ShipAIState.ATTACK_RUN
	var is_evasive := (
		ship_ai_states[index] == ShipAIState.EVADE
		or ship_ai_states[index] == ShipAIState.BREAK_AWAY
	)

	if is_attack_run:
		# Start braking before reaching the lane point. The old 455-unit/s
		# minimum stayed active even at the destination, causing fighters
		# to overshoot and loop back repeatedly.
		arrival_radius *= 1.35
	elif is_evasive:
		return max_speed

	var remaining := maxf(distance - arrival_radius, 0.0)
	var braking_speed := sqrt(maxf(2.0 * flight_reverse_braking * remaining, 0.0))
	var desired := minf(max_speed, braking_speed)

	if is_attack_run:
		# Maintain enough speed to complete a pass when far away, then
		# progressively lower the minimum as the ship reaches its lane.
		var attack_speed_floor := 85.0
		if distance > 700.0:
			attack_speed_floor = attack_run_speed * 0.82
		elif distance > 500.0:
			attack_speed_floor = attack_run_speed * 0.68
		elif distance > 260.0:
			attack_speed_floor = attack_run_speed * 0.48
		desired = maxf(desired, attack_speed_floor)
	elif distance > arrival_radius * 1.4:
		desired = maxf(desired, maxf(flight_arrival_speed, combat_minimum_speed))

	return minf(desired, max_speed)

func _turn_ship_toward_flight_angle(index: int, target_angle: float, delta: float) -> void:
	if not ship_is_alive(index):
		return
	var ship := ships[index]
	var angle_error := wrapf(target_angle - ship.global_rotation, -PI, PI)
	var role_turn_rate := flight_turn_rate * _get_role_turn_factor(index)
	var angular_acceleration := maxf(flight_turn_acceleration, 0.1)

	# Angular stopping-speed control: the ship starts slowing its rotation
	# before crossing the desired heading instead of overshooting and
	# constantly correcting back and forth.
	var stopping_speed := sqrt(2.0 * angular_acceleration * absf(angle_error))
	var response_speed := absf(angle_error) * maxf(turn_response, 1.0)
	var desired_angular_speed := minf(role_turn_rate, minf(stopping_speed, response_speed))
	var desired_angular_velocity := signf(angle_error) * desired_angular_speed
	var angular := ship_angular_velocities[index]
	angular = move_toward(angular, desired_angular_velocity, angular_acceleration * delta)
	ship_angular_velocities[index] = angular
	ship.global_rotation = wrapf(ship.global_rotation + angular * delta, -PI, PI)

func _get_role_weapon_facing_blend(index: int) -> float:
	# Fighters face the hostile when they are attacking, but follow their
	# actual travel path while closing in from long range.
	if index <= 2:
		match ship_ai_states[index]:
			ShipAIState.ATTACK_RUN:
				return 0.32
			ShipAIState.ORBIT:
				return 0.0
			ShipAIState.REPOSITION:
				return 0.28
			ShipAIState.APPROACH:
				return 0.12
		return 0.0
	if ship_ai_states[index] == ShipAIState.SCREEN:
		return 0.18
	return 0.08

func _get_ship_max_combat_speed(index: int) -> float:
	var role_modifier := 1.0
	if index >= 3:
		role_modifier = 1.08
	if ship_fear[index] > 0.65:
		role_modifier *= 1.06
	role_modifier *= _get_role_speed_factor(index)
	return minf(maximum_formation_speed, flight_max_forward_speed * role_modifier)


func calculate_combat_separation(ship_index: int) -> Vector2:
	var result := Vector2.ZERO
	if not ship_is_alive(ship_index):
		return result
	var ship := ships[ship_index]
	for other_index in range(ships.size()):
		if other_index == ship_index or not ship_is_alive(other_index):
			continue
		var difference := ship.global_position - ships[other_index].global_position
		var distance := difference.length()
		if distance <= 0.001 or distance >= combat_separation_radius:
			continue
		var strength := 1.0 - distance / combat_separation_radius
		result += difference / distance * strength * combat_separation_force
	return result.limit_length(combat_separation_force)

func calculate_player_avoidance(ship_index: int, reference_player_position: Vector2) -> Vector2:
	if not ship_is_alive(ship_index):
		return Vector2.ZERO

	var difference := ships[ship_index].global_position - reference_player_position
	var distance := difference.length()
	if distance <= 0.001:
		difference = get_safe_direction(difference, ship_index)
		distance = 0.001

	# Do not push fighters away throughout their normal combat ring.
	# The previous 760-unit avoidance radius overlapped almost the entire
	# 570-740-unit fighter engagement band, so the steering system was
	# constantly fighting its own attack goal.
	var effective_radius := minf(
		combat_player_avoidance_radius,
		minimum_player_distance + 80.0
	)
	if distance >= effective_radius:
		return Vector2.ZERO

	var strength := 1.0 - distance / maxf(effective_radius, 1.0)
	if distance < combat_emergency_escape_distance:
		strength = maxf(strength, 0.80)

	return difference.normalized() * strength * combat_player_avoidance_force

# ============================================================
# COMBAT TARGET DISTANCE AND SPACING
# ============================================================

func keep_target_outside_player(target_position: Vector2, ship_index: int, reference_player_position: Vector2) -> Vector2:
	var safe_distance := minimum_player_distance + 12.0
	var offset := target_position - reference_player_position
	if offset.length() >= safe_distance:
		return target_position
	var direction := get_safe_direction(offset, ship_index)
	return reference_player_position + direction * safe_distance

func apply_enemy_separation(ship_index: int, target_position: Vector2) -> Vector2:
	var correction := Vector2.ZERO
	for other_index in range(ships.size()):
		if other_index == ship_index or not ship_is_alive(other_index):
			continue
		var difference := target_position - ships[other_index].global_position
		var distance := difference.length()
		if distance <= 0.001 or distance >= minimum_enemy_separation:
			continue
		var strength := minimum_enemy_separation - distance
		correction += difference.normalized() * strength * enemy_separation_strength
	return target_position + correction

func enforce_ship_player_distance(ship_index: int, candidate_position: Vector2, ship_velocity: Vector2, delta: float) -> Vector2:
	if not player_is_valid():
		ship_velocities[ship_index] = ship_velocity
		return candidate_position
	var future_player_position := player.global_position + player_velocity * delta
	var difference := candidate_position - future_player_position
	var distance := difference.length()
	var safe_distance := minimum_player_distance + 12.0
	if distance >= safe_distance:
		ship_velocities[ship_index] = ship_velocity
		return candidate_position
	var direction := get_safe_direction(difference, ship_index)
	var safe_position := future_player_position + direction * safe_distance
	var relative_velocity := ship_velocity - player_velocity
	var inward_speed := relative_velocity.dot(direction)
	if inward_speed < 0.0:
		relative_velocity -= direction * inward_speed
	if distance < minimum_player_distance * 0.80:
		var outward_speed := relative_velocity.dot(direction)
		if outward_speed < emergency_escape_speed:
			relative_velocity += direction * (emergency_escape_speed - outward_speed)
	ship_velocity = player_velocity + relative_velocity
	ship_velocities[ship_index] = ship_velocity
	return safe_position

func get_safe_direction(difference: Vector2, ship_index: int) -> Vector2:
	if difference.length_squared() > 0.001:
		return difference.normalized()
	var fallback := combat_slot_offsets[ship_index]
	if fallback.length_squared() < 0.001:
		fallback = Vector2.RIGHT
	return fallback.normalized().rotated(combat_formation_rotation)

# ============================================================
# SHIP ROTATION
# ============================================================

func _turn_ship_for_combat_role(index: int, delta: float, is_tracking_live_player: bool, desired_heading: Vector2 = Vector2.ZERO) -> void:
	if not ship_is_alive(index):
		return
	var ship := ships[index]
	var movement_direction := desired_heading
	if movement_direction.length_squared() < 0.001:
		if ship_velocities[index].length() > 35.0:
			movement_direction = ship_velocities[index].normalized()
		elif index < ship_combat_target_positions.size():
			movement_direction = (ship_combat_target_positions[index] - ship.global_position).normalized()
	if movement_direction.length_squared() < 0.001:
		return
	movement_direction = movement_direction.normalized()
	var target_direction := movement_direction
	if is_tracking_live_player and player_is_valid():
		var to_player := player.global_position - ship.global_position
		if to_player.length_squared() > 1.0:
			var tracking_blend := 0.12 if index <= 2 else 0.08
			target_direction = movement_direction.lerp(to_player.normalized(), tracking_blend).normalized()
	var target_angle := target_direction.angle() + ship_forward_angle_offset
	turn_ship_toward_angle(index, target_angle, delta)

func turn_ship_toward_player(ship_index: int, delta: float) -> void:
	if not player_is_valid():
		return
	var direction := player.global_position - ships[ship_index].global_position
	if direction.length_squared() < 0.001:
		return
	turn_ship_toward_angle(ship_index, direction.angle() + ship_forward_angle_offset, delta)

func turn_ship_toward_angle(ship_index: int, target_angle: float, delta: float) -> void:
	if not ship_is_alive(ship_index):
		return
	_turn_ship_toward_flight_angle(ship_index, target_angle, delta)


# ============================================================
# PATROL
# ============================================================

func update_patrol(delta: float) -> void:
	patrol_direction_timer -= delta
	if patrol_direction_timer <= 0.0:
		var random_turn := rng.randf_range(-0.95, 0.95)
		patrol_target_heading = patrol_heading.rotated(random_turn).normalized()
		patrol_target_speed = rng.randf_range(patrol_min_speed, patrol_max_speed)
		patrol_direction_timer = rng.randf_range(patrol_direction_change_min, patrol_direction_change_max)
	var heading_error := wrapf(patrol_target_heading.angle() - patrol_heading.angle(), -PI, PI)
	var heading_step := clampf(heading_error, -patrol_turn_speed * delta, patrol_turn_speed * delta)
	patrol_heading = patrol_heading.rotated(heading_step).normalized()
	var desired_velocity := patrol_heading * patrol_target_speed
	patrol_velocity = patrol_velocity.move_toward(desired_velocity, patrol_acceleration * delta)
	var old_rotation := global_rotation
	var target_rotation := patrol_heading.angle() + ship_forward_angle_offset
	var new_rotation := rotate_toward(global_rotation, target_rotation, patrol_turn_speed * delta)
	var next_position := global_position + patrol_velocity * delta
	next_position = enforce_patrol_player_clearance(next_position, new_rotation, delta)
	global_rotation = new_rotation
	global_position = next_position
	patrol_angular_velocity = wrapf(new_rotation - old_rotation, -PI, PI) / maxf(delta, 0.0001)

func enforce_patrol_player_clearance(candidate_root_position: Vector2, candidate_root_rotation: float, delta: float) -> Vector2:
	if not player_is_valid():
		return candidate_root_position
	var future_player_position := player.global_position + player_velocity * delta
	var required_distance := minimum_player_distance + patrol_player_margin
	for _pass_index in range(5):
		for i in range(patrol_offsets.size()):
			if not ship_is_alive(i):
				continue
			var ship_offset := patrol_offsets[i].rotated(candidate_root_rotation)
			var predicted_ship_position := candidate_root_position + ship_offset
			var difference := predicted_ship_position - future_player_position
			var distance := difference.length()
			if distance >= required_distance:
				continue
			var direction := get_safe_direction(difference, i)
			candidate_root_position += direction * (required_distance - distance)
	return candidate_root_position

# ============================================================
# FEAR RESPONSE AND DEFENSIVE WITHDRAWAL
# ============================================================

func update_fear(delta: float) -> void:
	fear_reaction_timer = maxf(0.0, fear_reaction_timer - delta)
	if _is_player_trackable_by_squad():
		last_known_player_position = player.global_position
		has_last_known_player_position = true
		lost_player_timer = 0.0
	else:
		lost_player_timer += delta
	if lost_player_timer >= maxf(search_last_position_duration, lost_player_grace_time) and fear_reaction_timer <= 0.0:
		begin_regroup()
		return
	_update_fear_movement(delta)

func _update_fear_movement(delta: float) -> void:
	if not has_last_known_player_position:
		if player_is_valid():
			last_known_player_position = player.global_position
			has_last_known_player_position = true
		else:
			return
	var squad_center := Vector2.ZERO
	var alive_count := 0
	for i in range(ships.size()):
		if ship_is_alive(i):
			squad_center += ships[i].global_position
			alive_count += 1
	if alive_count <= 0:
		return
	squad_center /= float(alive_count)
	var away_direction := squad_center - last_known_player_position
	if away_direction.length_squared() < 1.0:
		away_direction = Vector2.UP.rotated(combat_formation_rotation)
	away_direction = away_direction.normalized()
	var lateral := away_direction.orthogonal()
	var retreat_distance := maxf(minimum_player_distance * fear_retreat_distance_multiplier, 1350.0)
	var retreat_center := last_known_player_position + away_direction * retreat_distance
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		var ship := ships[i]
		var slot := patrol_offsets[i]
		var target_position := retreat_center + away_direction * slot.y * 0.7 + lateral * slot.x * 1.35
		target_position = apply_enemy_separation(i, target_position)
		var safe_player_position := player.global_position + player_velocity * delta if player_is_valid() else last_known_player_position
		target_position = keep_target_outside_player(target_position, i, safe_player_position)
		var desired_velocity := ((target_position - ship.global_position) * fear_movement_response)
		desired_velocity = desired_velocity.limit_length(maximum_formation_speed * fear_retreat_speed_multiplier)
		var current_velocity := ship_velocities[i]
		current_velocity = current_velocity.move_toward(desired_velocity, formation_acceleration * 1.15 * delta)
		var next_position := ship.global_position + current_velocity * delta
		next_position = enforce_ship_player_distance(i, next_position, current_velocity, delta)
		current_velocity = ship_velocities[i]
		ship.global_position = next_position
		ship_velocities[i] = current_velocity
		if current_velocity.length() > 25.0:
			turn_ship_toward_angle(i, current_velocity.angle() + ship_forward_angle_offset, delta)
		_set_ship_order(i, &"EVASIVE_WITHDRAW", last_known_player_position)


# ============================================================
# ADVANCED AI: SENSORY AWARENESS AND CONTACT CONFIDENCE
# ============================================================

func update_squadron_awareness(delta: float) -> void:
	if ships.is_empty():
		return

	var strongest_confidence := 0.0
	var best_observer := -1
	var best_distance := INF

	# Every living ship updates its own sensor. The sensor call must be
	# outside the dead-ship branch; putting it after CONTINUE disables
	# the entire squadron's contact system.
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue

		_update_individual_sensor(i, delta)

		var confidence := ship_ai_contact_confidence[i]
		if confidence > strongest_confidence:
			strongest_confidence = confidence
			best_observer = i

		if player_is_valid():
			var distance := ships[i].global_position.distance_to(player.global_position)
			best_distance = minf(best_distance, distance)

	# A live squad track is shared with all five ships. Fighters should not
	# abandon an attack just because their shorter individual sensor range
	# differs from the interceptor's scan range.
	var direct_contact := (
		best_observer >= 0
		and strongest_confidence >= contact_confidence_threshold
	)
	var shared_track := (
		current_state == SquadronState.COMBAT
		and player_is_valid()
		and best_distance <= tracking_range
	)

	if direct_contact and player_is_valid():
		last_known_player_position = player.global_position
		has_last_known_player_position = true
		player_contact_age = 0.0
		player_contact_confidence = maxf(player_contact_confidence, strongest_confidence)

		for i in range(ships.size()):
			if not ship_is_alive(i):
				continue

			var shared_floor := strongest_confidence * 0.82
			ship_ai_contact_confidence[i] = maxf(
				ship_ai_contact_confidence[i],
				shared_floor
			)
			ship_ai_last_seen_positions[i] = last_known_player_position
			ship_ai_last_seen_velocities[i] = player_velocity
			ship_ai_memory[i]["last_contact_time"] = combat_elapsed_time
			ship_ai_memory[i]["target_confidence"] = ship_ai_contact_confidence[i]

	elif shared_track:
		# Tracking range is deliberately wider than initial detection range.
		# Once the squad has made contact, it can maintain a shared track
		# while the player remains inside this envelope.
		last_known_player_position = player.global_position
		has_last_known_player_position = true
		player_contact_age = 0.0
		player_contact_confidence = maxf(
			player_contact_confidence,
			contact_confidence_threshold + 0.20
		)

		for i in range(ships.size()):
			if not ship_is_alive(i):
				continue
			ship_ai_contact_confidence[i] = maxf(
				ship_ai_contact_confidence[i],
				contact_confidence_threshold + 0.12
			)
			ship_ai_last_seen_positions[i] = last_known_player_position
			ship_ai_last_seen_velocities[i] = player_velocity
			ship_ai_memory[i]["last_contact_time"] = combat_elapsed_time

	else:
		player_contact_age += delta
		player_contact_confidence = maxf(
			0.0,
			player_contact_confidence - contact_confidence_loss * delta
		)

	if player_contact_age > contact_memory_duration:
		player_contact_confidence = minf(player_contact_confidence, 0.12)
func _update_individual_sensor(index: int, delta: float) -> void:
	if not ship_is_alive(index):
		return
	if not player_is_valid():
		ship_ai_contact_confidence[index] = maxf(
			0.0,
			ship_ai_contact_confidence[index] - contact_confidence_loss * delta
		)
		return
	var distance := ships[index].global_position.distance_to(player.global_position)
	var sensor_range := detection_range
	if index >= 3:
		sensor_range = interceptor_scan_radius
	var quality := 0.0
	if distance <= sensor_range:
		quality = 1.0 - clampf(distance / maxf(sensor_range, 1.0), 0.0, 1.0)
		quality = clampf(0.42 + quality * 0.58, 0.0, 1.0)
		if index >= 3:
			quality = minf(1.0, quality * 1.12)
		ship_ai_contact_confidence[index] = move_toward(
			ship_ai_contact_confidence[index],
			quality,
			contact_confidence_gain * delta
		)
		ship_ai_last_seen_positions[index] = player.global_position
		ship_ai_last_seen_velocities[index] = player_velocity
		ship_ai_memory[index]["last_contact_time"] = combat_elapsed_time
		ship_ai_memory[index]["target_confidence"] = ship_ai_contact_confidence[index]
	else:
		ship_ai_contact_confidence[index] = maxf(
			0.0,
			ship_ai_contact_confidence[index] - contact_confidence_loss * delta
		)
		ship_ai_memory[index]["target_confidence"] = ship_ai_contact_confidence[index]

func get_player_contact_report() -> Dictionary:
	var observers: Array[int] = []
	var strongest := 0.0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		if ship_ai_contact_confidence[i] >= contact_confidence_threshold:
			observers.append(i)
		strongest = maxf(strongest, ship_ai_contact_confidence[i])
	return {
		"has_contact": strongest >= contact_confidence_threshold,
		"confidence": strongest,
		"observers": observers,
		"last_position": last_known_player_position,
		"last_velocity": player_velocity,
		"contact_age": player_contact_age,
		"tracking_live": _is_player_trackable_by_squad()
	}

func _get_predicted_player_position(lookahead: float) -> Vector2:
	var origin := _get_combat_tracking_position()
	if not player_is_valid() or not _is_player_trackable_by_squad():
		return origin
	var horizon := clampf(
		lookahead + flight_velocity_prediction,
		0.0,
		target_prediction_maximum_time
	)
	var predicted := origin + player_velocity * horizon
	predicted += player_acceleration * 0.5 * horizon * horizon
	return predicted

func _get_predicted_player_velocity(lookahead: float) -> Vector2:
	var horizon := clampf(lookahead, 0.0, target_prediction_maximum_time)
	return (player_velocity + player_acceleration * horizon).limit_length(1200.0)

func _get_player_heading() -> Vector2:
	if player_contact_confidence >= contact_confidence_threshold and player_velocity.length_squared() > 400.0:
		return player_velocity.normalized()
	# When the player is nearly stationary, retain the orientation
	# captured at combat entry. Player rotation must not rotate the squad.
	return Vector2.UP.rotated(combat_formation_rotation)

func _get_player_lateral_axis() -> Vector2:
	return _get_player_heading().orthogonal().normalized()


# ============================================================
# ADVANCED AI: DECISION TIMERS AND STATE MACHINES
# ============================================================

func _update_advanced_ai_timers(delta: float) -> void:
	ai_debug_timer = maxf(0.0, ai_debug_timer - delta)
	for i in range(ships.size()):
		if i >= ship_ai_state_timers.size():
			continue
		ship_ai_state_timers[i] = maxf(0.0, ship_ai_state_timers[i] - delta)
		ship_ai_attack_timers[i] = maxf(0.0, ship_ai_attack_timers[i] - delta)
		ship_ai_evasion_timers[i] = maxf(0.0, ship_ai_evasion_timers[i] - delta)
		ship_ai_evasion_cooldowns[i] = maxf(0.0, ship_ai_evasion_cooldowns[i] - delta)
		ship_ai_reposition_timers[i] = maxf(0.0, ship_ai_reposition_timers[i] - delta)
		ship_ai_threat_scores[i] = maxf(0.0, ship_ai_threat_scores[i] - delta * 0.035)
		ship_ai_damage_pressure[i] = maxf(0.0, ship_ai_damage_pressure[i] - delta * 0.08)
	squad_attack_launch_cooldown = maxf(0.0, squad_attack_launch_cooldown - delta)
	if ai_debug_enabled and ai_debug_timer <= 0.0:
		ai_debug_timer = maxf(ai_debug_interval, 0.25)
		_print_ai_diagnostics()

func _update_combat_brains(delta: float) -> void:
	brain_update_timer -= delta
	if brain_update_timer > 0.0:
		return
	brain_update_timer = maxf(combat_brain_update_interval, 0.04)
	if ships.is_empty():
		return
	var first_index := clampi(leader_index, 0, ships.size() - 1)
	for offset in range(ships.size()):
		var i := (first_index + offset) % ships.size()
		if not ship_is_alive(i):
			continue
		_update_ship_threat_assessment(i, delta)
		_decide_ship_combat_state(i)
		_update_ship_intent_metadata(i)

func _decide_ship_combat_state(index: int) -> void:
	if not ship_is_alive(index):
		return

	var current_ai_state := ship_ai_states[index]
	var distance_to_player := INF
	if player_is_valid():
		distance_to_player = ships[index].global_position.distance_to(player.global_position)

	# A valid squad-level track is authoritative. This prevents a fighter
	# outside its personal sensor radius from independently deciding that
	# the hostile has vanished while an interceptor still sees it.
	var confidence := maxf(
		ship_ai_contact_confidence[index],
		player_contact_confidence * 0.82
	)
	ship_ai_contact_confidence[index] = confidence

	var health_ratio := ship_health[index] / maxf(ship_max_health[index], 1.0)
	var new_state := current_ai_state

	if current_state == SquadronState.FEAR or ship_fear[index] >= 0.94:
		new_state = ShipAIState.BREAK_AWAY
	elif ship_orders[index] == &"SUPPORT_WINGMAN":
		new_state = ShipAIState.SUPPORT
	elif ship_orders[index] == &"EVASIVE_WITHDRAW":
		new_state = ShipAIState.BREAK_AWAY
	elif current_ai_state == ShipAIState.BREAK_AWAY and ship_ai_state_timers[index] > 0.0:
		new_state = ShipAIState.BREAK_AWAY
	elif current_ai_state == ShipAIState.EVADE and ship_ai_evasion_timers[index] > 0.0:
		new_state = ShipAIState.EVADE
	elif (
		distance_to_player < minf(evasive_trigger_distance, minimum_player_distance * 0.78)
		and ship_ai_evasion_cooldowns[index] <= 0.0
	):
		# Only actual close-range danger starts an evasive state.
		_start_evasive_maneuver(index, "PLAYER_TOO_CLOSE")
		new_state = ShipAIState.EVADE
	elif health_ratio < 0.28 or ship_ai_damage_pressure[index] > 0.88:
		new_state = ShipAIState.BREAK_AWAY
	elif confidence < contact_confidence_threshold:
		if current_ai_state == ShipAIState.ATTACK_RUN and ship_ai_attack_timers[index] > 0.0:
			# Finish a committed pass instead of cancelling it due to one
			# missed sensor update.
			new_state = ShipAIState.ATTACK_RUN
		elif player_contact_age < 1.5 and current_ai_state in [
			ShipAIState.APPROACH,
			ShipAIState.REPOSITION,
			ShipAIState.ORBIT,
			ShipAIState.SCREEN
		]:
			# Keep the current combat intent through a brief sensor flicker.
			new_state = current_ai_state
		elif has_last_known_player_position and player_contact_age <= contact_memory_duration:
			new_state = ShipAIState.SEARCH
		else:
			new_state = ShipAIState.RETURN_TO_FORMATION
	elif index >= 3:
		new_state = _decide_interceptor_state(index, distance_to_player)
	else:
		new_state = _decide_fighter_state(index, distance_to_player)

	if new_state != current_ai_state:
		_set_ship_ai_state(index, new_state, _get_ai_state_duration(new_state))

func _decide_fighter_state(index: int, distance_to_player: float) -> int:
	var current := ship_ai_states[index]
	var health_ratio := ship_health[index] / maxf(ship_max_health[index], 1.0)

	# Fighters remain committed unless hull condition is genuinely poor.
	# Proximity to the player is not itself a reason to disengage.
	if health_ratio < 0.28 and ship_ai_threat_scores[index] > 0.62:
		return ShipAIState.BREAK_AWAY

	if current == ShipAIState.ATTACK_RUN:
		if ship_ai_attack_timers[index] > 0.0:
			return ShipAIState.ATTACK_RUN
		_begin_attack_reposition(index)
		return ShipAIState.REPOSITION

	if current == ShipAIState.EVADE and ship_ai_evasion_timers[index] > 0.0:
		return ShipAIState.EVADE

	if current == ShipAIState.BREAK_AWAY and ship_ai_state_timers[index] > 0.0:
		return ShipAIState.BREAK_AWAY

	# At long range, close on the player's current/intercepted position.
	if distance_to_player > attack_run_distance * 1.55:
		return ShipAIState.APPROACH

	if current == ShipAIState.REPOSITION:
		if ship_ai_reposition_timers[index] > 0.0 or squad_attack_launch_cooldown > 0.0:
			return ShipAIState.REPOSITION
		if distance_to_player <= attack_run_distance * 1.30:
			_begin_attack_run(index)
			return ShipAIState.ATTACK_RUN
		return ShipAIState.APPROACH

	if current == ShipAIState.APPROACH:
		if distance_to_player <= attack_run_distance * 1.18:
			if squad_attack_launch_cooldown > 0.0:
				return ShipAIState.APPROACH
			_begin_attack_run(index)
			return ShipAIState.ATTACK_RUN
		return ShipAIState.APPROACH

	if current == ShipAIState.ORBIT and ship_ai_state_timers[index] <= 0.0:
		if distance_to_player <= attack_run_distance * 1.25:
			if squad_attack_launch_cooldown > 0.0:
				return ShipAIState.ORBIT
			_begin_attack_run(index)
			return ShipAIState.ATTACK_RUN

	# If a fighter drifts outside attack range while orbiting, it should
	# close again instead of continuing to orbit at a useless distance.
	if distance_to_player > attack_run_distance * 1.30:
		return ShipAIState.APPROACH

	return ShipAIState.ORBIT

func _begin_attack_reposition(index: int) -> void:
	if not ship_is_alive(index) or ship_ai_states[index] != ShipAIState.ATTACK_RUN:
		return
	_set_ship_ai_state(index, ShipAIState.REPOSITION, attack_run_reposition_duration)
	ship_ai_reposition_timers[index] = attack_run_reposition_duration

func _decide_interceptor_state(index: int, distance_to_player: float) -> int:
	# Interceptors screen the battle from the outside. Only disengage
	# when the player is dangerously close or the interceptor is under
	# genuinely critical threat; ordinary proximity is not a retreat order.
	if distance_to_player < interceptor_disengage_distance:
		return ShipAIState.EVADE
	if ship_ai_threat_scores[index] > 0.94:
		return ShipAIState.EVADE
	if ship_orders[index] == &"DEFEND_WING" or ship_orders[index] == &"SCREEN_AND_SUPPORT":
		return ShipAIState.SCREEN
	if distance_to_player > interceptor_scan_radius * 0.92:
		return ShipAIState.APPROACH
	return ShipAIState.SCREEN

func _get_ai_state_duration(state: int) -> float:
	match state:
		ShipAIState.APPROACH:
			return rng.randf_range(1.0, 2.5)
		ShipAIState.ATTACK_RUN:
			return attack_run_max_duration
		ShipAIState.REPOSITION:
			return attack_run_reposition_duration
		ShipAIState.ORBIT:
			return rng.randf_range(2.5, 5.5)
		ShipAIState.BREAK_AWAY:
			return rng.randf_range(1.6, 3.1)
		ShipAIState.EVADE:
			return rng.randf_range(evasive_duration_min, evasive_duration_max)
		ShipAIState.SCREEN:
			return rng.randf_range(3.0, 6.0)
		ShipAIState.SUPPORT:
			return wingman_cover_duration
		ShipAIState.SEARCH:
			return rng.randf_range(2.0, 4.0)
		ShipAIState.RETURN_TO_FORMATION:
			return 3.0
	return clampf(2.0, combat_state_minimum_duration, combat_state_maximum_duration)

func _set_ship_ai_state(index: int, new_state: int, duration: float = -1.0) -> void:
	if not ship_is_alive(index):
		return
	var old_state := ship_ai_states[index]
	if old_state == new_state:
		return
	ship_ai_states[index] = new_state
	var selected_duration := duration if duration >= 0.0 else _get_ai_state_duration(new_state)
	if new_state != ShipAIState.EVADE and new_state != ShipAIState.BREAK_AWAY:
		selected_duration = clampf(selected_duration, combat_state_minimum_duration, combat_state_maximum_duration)
	ship_ai_state_timers[index] = selected_duration
	ship_ai_memory[index]["last_state"] = old_state
	ship_ai_memory[index]["last_state_change"] = combat_elapsed_time
	ship_ai_memory[index]["intent"] = _ship_ai_state_name(new_state)
	if new_state == ShipAIState.ATTACK_RUN:
		ship_ai_attack_timers[index] = attack_run_max_duration
	if new_state == ShipAIState.REPOSITION:
		ship_ai_reposition_timers[index] = maxf(
			ship_ai_reposition_timers[index],
			selected_duration
		)
	if new_state == ShipAIState.EVADE or new_state == ShipAIState.BREAK_AWAY:
		ship_ai_evasion_timers[index] = maxf(ship_ai_evasion_timers[index], ship_ai_state_timers[index])
	_update_ship_intent_metadata(index)
	_broadcast_ai_state_change(index, old_state, new_state)
	if new_state == ShipAIState.EVADE or new_state == ShipAIState.BREAK_AWAY:
		_handle_ship_break_event(index)

func _ship_ai_state_name(state: int) -> StringName:
	match state:
		ShipAIState.APPROACH:
			return &"APPROACH"
		ShipAIState.ATTACK_RUN:
			return &"ATTACK_RUN"
		ShipAIState.REPOSITION:
			return &"REPOSITION"
		ShipAIState.ORBIT:
			return &"ORBIT"
		ShipAIState.BREAK_AWAY:
			return &"BREAK_AWAY"
		ShipAIState.EVADE:
			return &"EVADE"
		ShipAIState.SCREEN:
			return &"SCREEN"
		ShipAIState.SUPPORT:
			return &"SUPPORT"
		ShipAIState.SEARCH:
			return &"SEARCH"
		ShipAIState.RETURN_TO_FORMATION:
			return &"RETURN_TO_FORMATION"
	return &"UNKNOWN"

func _update_ship_intent_metadata(index: int) -> void:
	if not ship_is_alive(index):
		return
	var ship := ships[index]
	ship.set_meta("squad_ai_state", _ship_ai_state_name(ship_ai_states[index]))
	ship.set_meta("squad_ai_confidence", ship_ai_contact_confidence[index])
	ship.set_meta("squad_ai_threat", ship_ai_threat_scores[index])
	ship.set_meta("squad_ai_target", ship_ai_target_positions[index])
	ship.set_meta("squad_ai_attack_timer", ship_ai_attack_timers[index])
	ship.set_meta("squad_ai_evasion_timer", ship_ai_evasion_timers[index])
	ship.set_meta("squad_ai_intent", ship_ai_memory[index].get("intent", &"NONE"))

func _update_ship_combat_metadata(index: int) -> void:
	if not ship_is_alive(index):
		return
	_update_ship_intent_metadata(index)
	ships[index].set_meta("squad_combat_goal", ship_combat_target_positions[index])
	ships[index].set_meta("squad_combat_orbit_angle", ship_combat_orbit_angles[index])
	ships[index].set_meta("squad_combat_orbit_radius", ship_combat_orbit_radii[index])
	ships[index].set_meta("squad_combat_velocity", ship_velocities[index])


# ============================================================
# ADVANCED AI: ATTACK RUNS AND ANGLE MANAGEMENT
# ============================================================

func _begin_attack_run(index: int) -> void:
	if not ship_is_alive(index):
		return
	ship_ai_attack_timers[index] = attack_run_max_duration
	squad_attack_launch_cooldown = attack_run_stagger_interval
	ship_ai_memory[index]["last_attack_time"] = combat_elapsed_time
	ship_ai_orbit_bias[index] = rng.randf_range(-attack_run_angle_variation, attack_run_angle_variation)
	var lateral_sign := -1.0 if index == 1 or index == 3 else 1.0
	ship_ai_role_offsets[index] = Vector2(
		lateral_sign * attack_run_lateral_spacing,
		rng.randf_range(-90.0, 90.0)
	)
	_set_ship_order(index, &"ATTACK_RUN", _get_combat_tracking_position())

func _get_attack_run_goal(index: int, predicted_target: Vector2) -> Vector2:
	# Fighters make coordinated strafing passes through assigned lanes.
	# No random radial angle is selected on every attack cycle.
	var axes := _get_combat_formation_axes()
	var forward: Vector2 = axes["forward"]
	var slot_offset := _get_coordinated_slot_offset(index)
	var lane_direction := slot_offset.normalized().orthogonal()
	var pass_phase := combat_elapsed_time * 0.78 + float(index) * 1.85
	var sweep := sin(pass_phase) * attack_pass_sweep_distance
	var forward_sweep := cos(pass_phase * 0.63) * 24.0
	var attack_goal := predicted_target + slot_offset
	attack_goal += lane_direction * sweep
	attack_goal += forward * forward_sweep

	var offset := attack_goal - predicted_target
	var minimum_range := minimum_player_distance + 35.0
	if offset.length() < minimum_range:
		offset = slot_offset.normalized() * minimum_range
	return predicted_target + offset

func _get_role_lateral_offset(index: int) -> float:
	if index == 0:
		return 0.0
	if index == 1:
		return -attack_run_lateral_spacing
	if index == 2:
		return attack_run_lateral_spacing
	if index == 3:
		return -interceptor_screen_width * 0.55
	return interceptor_screen_width * 0.55

func _get_ship_preferred_combat_distance(index: int) -> float:
	if index <= 2:
		var variation := sin(combat_elapsed_time * 0.23 + ship_maneuver_phases[index]) * combat_distance_variation
		return clampf(
			ship_combat_orbit_radii[index] + variation,
			fighter_combat_distance_min,
			fighter_combat_distance_max
		)
	var interceptor_variation := sin(combat_elapsed_time * 0.17 + ship_maneuver_phases[index]) * combat_distance_variation * 1.5
	return clampf(
		ship_combat_orbit_radii[index] + interceptor_variation,
		interceptor_combat_distance_min,
		interceptor_combat_distance_max
	)

func _get_interceptor_screen_goal(index: int, predicted_target: Vector2) -> Vector2:
	# Interceptors hold mirrored rear-side screen positions. The small
	# shared sweep avoids a frozen formation without random wandering.
	var axes := _get_combat_formation_axes()
	var forward: Vector2 = axes["forward"]
	var lateral: Vector2 = axes["lateral"]
	var slot_offset := _get_coordinated_slot_offset(index)
	var phase := combat_elapsed_time * 0.18 + float(index) * 1.3
	var side_sign := -1.0 if index == 3 else 1.0
	return (
		predicted_target
		+ slot_offset
		+ lateral * side_sign * sin(phase) * 35.0
		+ forward * cos(phase * 0.8) * 22.0
	)

func _get_search_goal(index: int) -> Vector2:
	var memory_position := ship_ai_last_seen_positions[index]
	if memory_position == Vector2.ZERO:
		memory_position = last_known_player_position
	var phase := combat_elapsed_time * search_orbit_speed + ship_maneuver_phases[index]
	var radius := search_radius * (0.72 + 0.20 * sin(phase * 0.41))
	var direction := Vector2.RIGHT.rotated(phase + ship_ai_orbit_bias[index])
	var predicted_memory := memory_position + ship_ai_last_seen_velocities[index] * 0.35
	return predicted_memory + direction * radius

func _get_regroup_goal_for_ship(index: int) -> Vector2:
	var direction := _get_player_heading()
	var side := -1.0 if index % 2 == 1 else 1.0
	var slot := Vector2(side * 340.0, 760.0 + float(index) * 55.0)
	return _get_combat_tracking_position() - direction * slot.y + direction.orthogonal() * slot.x


# ============================================================
# ADVANCED AI: EVASION, BREAKS AND THREAT ASSESSMENT
# ============================================================

func _start_evasive_maneuver(index: int, reason: String) -> void:
	if not ship_is_alive(index):
		return
	if ship_ai_evasion_cooldowns[index] > 0.0 and reason != "PLAYER_TOO_CLOSE":
		return
	var side := -1.0 if index % 2 == 0 else 1.0
	if player_is_valid():
		var relative := ships[index].global_position - player.global_position
		var cross_value := relative.cross(player_velocity)
		if absf(cross_value) > 10.0:
			side = -1.0 if cross_value > 0.0 else 1.0
	ship_ai_evasion_directions[index] = side * rng.randf_range(
		maxf(0.1, 1.0 - evasive_randomness),
		1.0 + evasive_randomness
	)
	ship_ai_evasion_timers[index] = rng.randf_range(evasive_duration_min, evasive_duration_max)
	ship_ai_evasion_cooldowns[index] = evasive_cooldown
	ship_ai_memory[index]["last_evasive_time"] = combat_elapsed_time
	ship_ai_memory[index]["break_reason"] = StringName(reason)
	_set_ship_ai_state(index, ShipAIState.EVADE, ship_ai_evasion_timers[index])
	_set_ship_order(index, &"EVASIVE_BREAK", _get_combat_tracking_position())
	if ship_ai_threat_scores[index] > 0.66:
		broadcast_communication(
			index,
			"Breaking hard! Cover my turn!",
			&"EVASIVE_BREAK",
			ships[index].global_position
		)

func _get_evasive_goal(index: int, predicted_target: Vector2) -> Vector2:
	var ship_position := ships[index].global_position
	var away := ship_position - predicted_target
	if away.length_squared() < 1.0:
		away = Vector2.UP.rotated(combat_formation_rotation)
	away = away.normalized()
	var lateral := away.orthogonal() * ship_ai_evasion_directions[index]
	var velocity_direction := ship_velocities[index].normalized()
	if velocity_direction.length_squared() < 0.01:
		velocity_direction = away
	var break_direction := (
		away * evasive_forward_strength
		+ lateral * evasive_lateral_strength
		+ velocity_direction * 0.35
	).normalized()
	# This is a short defensive break, not a full retreat across the map.
	# After the brief evasive timer expires the combat brain can re-engage.
	var distance := maxf(minimum_player_distance + 180.0, evasive_trigger_distance + 170.0)
	var sweep := sin(combat_elapsed_time * 3.2 + ship_maneuver_phases[index]) * 85.0
	return predicted_target + break_direction * distance + lateral * sweep

func _update_ship_threat_assessment(index: int, delta: float) -> void:
	if not ship_is_alive(index):
		return
	var threat := ship_ai_threat_scores[index]
	var pressure := ship_ai_damage_pressure[index]
	var player_distance := INF
	if player_is_valid():
		player_distance = ships[index].global_position.distance_to(player.global_position)
	if player_distance < 1000.0:
		threat += (1.0 - player_distance / 1000.0) * delta * 0.10
	var squad_health_ratio := ship_health[index] / maxf(ship_max_health[index], 1.0)
	if squad_health_ratio < 0.5:
		threat += (0.5 - squad_health_ratio) * delta * 0.12
	if ship_fear[index] > 0.5:
		threat += ship_fear[index] * delta * 0.04
	ship_ai_threat_scores[index] = clampf(threat, 0.0, 1.0)
	ship_ai_damage_pressure[index] = clampf(pressure, 0.0, 1.0)

func register_incoming_threat(target: Node, severity: float = 0.5, attacker_position: Vector2 = Vector2.ZERO) -> bool:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return false
	var strength := clampf(severity, 0.0, 1.0)
	ship_ai_threat_scores[index] = minf(1.0, ship_ai_threat_scores[index] + strength * 0.42)
	ship_ai_damage_pressure[index] = minf(1.0, ship_ai_damage_pressure[index] + strength * 0.35)
	if attacker_position != Vector2.ZERO:
		ship_ai_memory[index]["last_threat_position"] = attacker_position
	if current_state == SquadronState.COMBAT:
		_start_evasive_maneuver(index, "INCOMING_THREAT")
	return true

func notify_ship_under_fire(target: Node, attacker_position: Vector2 = Vector2.ZERO) -> bool:
	return register_incoming_threat(target, 0.65, attacker_position)

func notify_ship_missile_warning(target: Node, missile_position: Vector2 = Vector2.ZERO) -> bool:
	return register_incoming_threat(target, 1.0, missile_position)

func _get_threat_level_name(index: int) -> StringName:
	if not ship_is_alive(index):
		return &"DESTROYED"
	var value := ship_ai_threat_scores[index]
	if value >= 0.82:
		return &"CRITICAL"
	if value >= 0.62:
		return &"HIGH"
	if value >= 0.32:
		return &"MODERATE"
	return &"LOW"


# ============================================================
# ADVANCED AI: WINGMAN PROTECTION AND SUPPORT BEHAVIOR
# ============================================================

func _get_wingman_support_goal(index: int, predicted_target: Vector2) -> Vector2:
	var support_target := _find_support_target(index)
	if support_target == null:
		return _get_interceptor_screen_goal(index, predicted_target) if index >= 3 else predicted_target + Vector2.UP * fighter_combat_distance_min
	var target_index := find_ship_index(support_target)
	if target_index < 0:
		return support_target.global_position
	var direction := support_target.global_position - predicted_target
	if direction.length_squared() < 1.0:
		direction = Vector2.UP.rotated(combat_formation_rotation)
	var lateral := direction.normalized().orthogonal()
	var side := -1.0 if index % 2 == 0 else 1.0
	var support_velocity := ship_velocities[target_index]
	var cover_position := (
		support_target.global_position
		+ support_velocity * wingman_intercept_response * 0.18
		+ lateral * side * wingman_support_offset
	)
	var threat_position: Vector2 = ship_ai_memory[target_index].get("last_threat_position", predicted_target)
	if threat_position != Vector2.ZERO:
		var threat_direction := (support_target.global_position - threat_position).normalized()
		if threat_direction.length_squared() > 0.01:
			cover_position += threat_direction * 150.0
	return cover_position

func _assign_emergency_wingman_support(damaged_index: int) -> void:
	if not ship_is_alive(damaged_index):
		return
	var target_position := ships[damaged_index].global_position
	var selected: Array[int] = []
	for i in range(ships.size()):
		if i == damaged_index or not ship_is_alive(i):
			continue
		if ships[i].global_position.distance_to(target_position) > wingman_support_distance:
			continue
		if ship_health[i] / maxf(ship_max_health[i], 1.0) < 0.30:
			continue
		selected.append(i)
	selected.sort_custom(func(a: int, b: int) -> bool:
		return ships[a].global_position.distance_squared_to(target_position) < ships[b].global_position.distance_squared_to(target_position)
	)
	var support_limit := 2 if lost_ship_count == 0 else 1
	for j in range(mini(support_limit, selected.size())):
		var support_index := selected[j]
		_set_ship_order(support_index, &"SUPPORT_WINGMAN", target_position)
		_set_ship_ai_state(support_index, ShipAIState.SUPPORT, wingman_cover_duration)

func _release_expired_support_orders() -> void:
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		if ship_orders[i] != &"SUPPORT_WINGMAN":
			continue
		if ship_ai_state_timers[i] > 0.0:
			continue
		_set_ship_order(i, &"REJOIN_ATTACK", _get_combat_tracking_position())
		_set_ship_ai_state(i, ShipAIState.ORBIT)

func _find_nearest_damaged_wingman(index: int) -> int:
	var best := -1
	var best_score := INF
	for i in range(ships.size()):
		if i == index or not ship_is_alive(i):
			continue
		var health_ratio := ship_health[i] / maxf(ship_max_health[i], 1.0)
		if health_ratio >= wingman_assist_health_ratio:
			continue
		var distance := ships[index].global_position.distance_to(ships[i].global_position)
		var score := distance + health_ratio * 500.0
		if score < best_score:
			best_score = score
			best = i
	return best

func _update_support_network() -> void:
	for i in range(ships.size()):
		if not ship_is_alive(i) or i >= 3:
			continue
		var damaged_wingman := _find_nearest_damaged_wingman(i)
		if damaged_wingman >= 0 and ship_orders[i] != &"SUPPORT_WINGMAN":
			if ships[i].global_position.distance_to(ships[damaged_wingman].global_position) < wingman_support_distance:
				_set_ship_order(i, &"SUPPORT_WINGMAN", ships[damaged_wingman].global_position)


# ============================================================
# ADVANCED AI: FORMATION SPACING AND LOCAL AVOIDANCE
# ============================================================

func _apply_role_spacing(index: int, goal: Vector2) -> Vector2:
	var correction := Vector2.ZERO
	for other_index in range(ships.size()):
		if other_index == index or not ship_is_alive(other_index):
			continue
		var difference := goal - ships[other_index].global_position
		var distance := difference.length()
		# The role slots are already widely separated. Correct only a
		# genuine near-collision, not ships passing through neighboring lanes.
		var emergency_spacing := 185.0
		if distance < emergency_spacing and distance > 0.001:
			var factor := 1.0 - distance / emergency_spacing
			correction += difference.normalized() * factor * 65.0
	return goal + correction

func _calculate_neighbor_velocity_avoidance(index: int) -> Vector2:
	var result := Vector2.ZERO
	if not ship_is_alive(index):
		return result
	var my_position := ships[index].global_position
	var my_velocity := ship_velocities[index]
	for other_index in range(ships.size()):
		if other_index == index or not ship_is_alive(other_index):
			continue
		var relative_position := ships[other_index].global_position - my_position
		var relative_velocity := ship_velocities[other_index] - my_velocity
		var relative_speed_sq := relative_velocity.length_squared()
		var closest_time := 0.0
		if relative_speed_sq > 0.01:
			closest_time = clampf(-relative_position.dot(relative_velocity) / relative_speed_sq, 0.0, 1.7)
		var closest_vector := relative_position + relative_velocity * closest_time
		var closest_distance := closest_vector.length()
		if closest_distance >= combat_separation_radius or closest_distance <= 0.001:
			continue
		var strength := 1.0 - closest_distance / combat_separation_radius
		var away := -closest_vector.normalized()
		var urgency := 1.0 + (1.7 - closest_time) * 0.25
		result += away * combat_separation_force * strength * urgency
	return result.limit_length(combat_separation_force * 1.35)

func _apply_squadron_boundary_avoidance(index: int, goal: Vector2) -> Vector2:
	# The squad has no fixed world boundary. This helper instead
	# prevents one ship from drifting too far from its active group.
	var center := _get_alive_squad_center()
	if center == Vector2.ZERO:
		return goal
	var max_separation := 2400.0 if index >= 3 else 1900.0
	var offset := goal - center
	var distance := offset.length()
	if distance <= max_separation or distance <= 0.001:
		return goal
	var excess := distance - max_separation
	return goal - offset.normalized() * minf(excess * 0.55, 500.0)

func _get_alive_squad_center() -> Vector2:
	var center := Vector2.ZERO
	var count := 0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		center += ships[i].global_position
		count += 1
	if count == 0:
		return Vector2.ZERO
	return center / float(count)

func _get_squad_velocity_center() -> Vector2:
	var average := Vector2.ZERO
	var count := 0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		average += ship_velocities[i]
		count += 1
	if count == 0:
		return Vector2.ZERO
	return average / float(count)

func get_squadron_spread() -> float:
	var center := _get_alive_squad_center()
	var total := 0.0
	var count := 0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		total += ships[i].global_position.distance_to(center)
		count += 1
	return total / float(maxi(count, 1))


# ============================================================
# ADVANCED AI: ADAPTIVE TACTIC SCORING
# ============================================================

func _choose_adaptive_tactic() -> int:
	if not adaptive_tactics_enabled:
		return _choose_alternative_tactic()
	var scores: Dictionary = {}
	for tactic in [SquadTactic.WIDE_FLANK, SquadTactic.CROSSING_ATTACK, SquadTactic.DEFENSIVE_SCREEN, SquadTactic.REAR_INTERCEPT]:
		scores[tactic] = _evaluate_tactic(tactic)
	var best_tactic := current_tactic
	var best_score := -INF
	for tactic in scores.keys():
		var score: float = scores[tactic]
		if tactic == current_tactic:
			score += tactic_switch_advantage
		score += rng.randf_range(-tactic_score_randomness, tactic_score_randomness)
		if score > best_score:
			best_score = score
			best_tactic = int(tactic)
	last_tactic_evaluation = scores.duplicate(true)
	current_tactic_score = best_score
	return best_tactic

func _evaluate_tactic(tactic: int) -> float:
	var alive_fighters := 0
	var alive_interceptors := 0
	var average_health := 0.0
	var total_count := 0
	var average_threat := 0.0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		if i <= 2:
			alive_fighters += 1
		else:
			alive_interceptors += 1
		average_health += ship_health[i] / maxf(ship_max_health[i], 1.0)
		average_threat += ship_ai_threat_scores[i]
		total_count += 1
	if total_count == 0:
		return -1.0
	average_health /= float(total_count)
	average_threat /= float(total_count)
	var morale := _get_average_squad_morale()
	var player_speed := player_velocity.length()
	var score := 0.5
	match tactic:
		SquadTactic.WIDE_FLANK:
			score += 0.18 + float(alive_fighters) * 0.07
			score -= average_threat * 0.14
			if player_speed > 250.0:
				score += 0.08
		SquadTactic.CROSSING_ATTACK:
			score += 0.16 + float(alive_fighters) * 0.05
			score += clampf(player_speed / 1200.0, 0.0, 0.16)
			if average_health < defensive_tactic_health_threshold:
				score -= 0.20
		SquadTactic.DEFENSIVE_SCREEN:
			score += 0.10 + float(alive_interceptors) * 0.08
			score += (1.0 - average_health) * damaged_wing_tactical_penalty
			score += (1.0 - morale) * low_morale_tactical_penalty
			if average_threat > 0.5:
				score += 0.15
		SquadTactic.REAR_INTERCEPT:
			score += 0.12 + float(alive_interceptors) * 0.09
			score += clampf(player_speed / 1600.0, 0.0, 0.12)
			if alive_interceptors < 2:
				score -= 0.25
	return score

func get_tactic_evaluation() -> Dictionary:
	return last_tactic_evaluation.duplicate(true)

func force_tactic(tactic: int) -> bool:
	if tactic < SquadTactic.WIDE_FLANK or tactic > SquadTactic.REAR_INTERCEPT:
		return false
	previous_tactic = current_tactic
	current_tactic = tactic
	tactic_blend = 0.0
	tactical_timer = maxf(tactical_blend_duration, 0.5)
	_assign_combat_orders()
	broadcast_communication(leader_index, _get_tactic_communication(tactic), &"TACTIC_FORCED", _get_combat_tracking_position())
	return true


# ============================================================
# ADVANCED AI: INDIVIDUAL ORDER API AND SQUAD COMMANDS
# ============================================================

func issue_squad_order(order: StringName, target_position: Vector2 = Vector2.ZERO) -> void:
	var shared_target := target_position
	if shared_target == Vector2.ZERO:
		shared_target = _get_combat_tracking_position()
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		_set_ship_order(i, order, shared_target)
		_apply_order_to_ai_state(i, order)
	broadcast_communication(leader_index, "Squadron order received: " + String(order), &"SQUAD_ORDER", shared_target)

func issue_ship_order(target: Node, order: StringName, target_position: Vector2 = Vector2.ZERO) -> bool:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return false
	var destination := target_position
	if destination == Vector2.ZERO:
		destination = _get_combat_tracking_position()
	_set_ship_order(index, order, destination)
	_apply_order_to_ai_state(index, order)
	return true

func _apply_order_to_ai_state(index: int, order: StringName) -> void:
	match order:
		&"EVASIVE_WITHDRAW", &"DISENGAGE":
			_set_ship_ai_state(index, ShipAIState.BREAK_AWAY)
		&"SUPPORT_WINGMAN", &"DEFEND_WING":
			_set_ship_ai_state(index, ShipAIState.SUPPORT)
		&"SCOUT_AND_MARK", &"SCREEN_AND_SUPPORT":
			_set_ship_ai_state(index, ShipAIState.SCREEN)
		&"ATTACK_RUN", &"COORDINATE_ATTACK":
			_set_ship_ai_state(index, ShipAIState.ATTACK_RUN)
		&"REJOIN_ATTACK", &"PATROL_FORMATION":
			_set_ship_ai_state(index, ShipAIState.RETURN_TO_FORMATION)
		_:
			_set_ship_ai_state(index, ShipAIState.ORBIT)

func force_squadron_state(state: int) -> bool:
	if state < SquadronState.PATROL or state > SquadronState.FEAR:
		return false
	if state == SquadronState.COMBAT:
		if not player_is_valid() and not has_last_known_player_position:
			return false
		if player_is_valid():
			enter_combat()
		else:
			_set_squadron_state(SquadronState.COMBAT)
		return true
	if state == SquadronState.REGROUP:
		begin_regroup()
		return true
	if state == SquadronState.FEAR:
		_activate_squad_fear()
		return true
	if state == SquadronState.PATROL:
		if current_state == SquadronState.COMBAT or current_state == SquadronState.FEAR:
			begin_regroup()
		else:
			finish_regrouping()
		return true
	return false

func get_squadron_status() -> Dictionary:
	var alive := 0
	var fighters := 0
	var interceptors := 0
	var total_health := 0.0
	var total_armor := 0.0
	var total_threat := 0.0
	var ai_states: Array[StringName] = []
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		alive += 1
		if i <= 2:
			fighters += 1
		else:
			interceptors += 1
		total_health += ship_health[i]
		total_armor += ship_armor[i]
		total_threat += ship_ai_threat_scores[i]
		ai_states.append(_ship_ai_state_name(ship_ai_states[i]))
	return {
		"state": current_state,
		"state_name": _squadron_state_name(current_state),
		"alive_ships": alive,
		"fighters_alive": fighters,
		"interceptors_alive": interceptors,
		"lost_ships": lost_ship_count,
		"leader_index": leader_index,
		"morale": _get_average_squad_morale(),
		"average_threat": total_threat / float(maxi(alive, 1)),
		"health_total": total_health,
		"armor_total": total_armor,
		"tactic": current_tactic,
		"tactic_name": _tactic_name(current_tactic),
		"player_contact": get_player_contact_report(),
		"spread": get_squadron_spread(),
		"ship_ai_states": ai_states
	}

func get_ship_ai_status(target: Node) -> Dictionary:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return {}
	return {
		"index": index,
		"role": _role_name(index),
		"ai_state": _ship_ai_state_name(ship_ai_states[index]),
		"order": ship_orders[index],
		"health": ship_health[index],
		"armor": ship_armor[index],
		"morale": ship_morale[index],
		"fear": ship_fear[index],
		"threat": ship_ai_threat_scores[index],
		"threat_level": _get_threat_level_name(index),
		"contact_confidence": ship_ai_contact_confidence[index],
		"velocity": ship_velocities[index],
		"target_position": ship_ai_target_positions[index],
		"state_timer": ship_ai_state_timers[index],
		"attack_timer": ship_ai_attack_timers[index],
		"evasion_timer": ship_ai_evasion_timers[index]
	}

func _squadron_state_name(state: int) -> StringName:
	match state:
		SquadronState.PATROL:
			return &"PATROL"
		SquadronState.COMBAT:
			return &"COMBAT"
		SquadronState.REGROUP:
			return &"REGROUP"
		SquadronState.FEAR:
			return &"FEAR"
	return &"UNKNOWN"

func _tactic_name(tactic: int) -> StringName:
	match tactic:
		SquadTactic.WIDE_FLANK:
			return &"WIDE_FLANK"
		SquadTactic.CROSSING_ATTACK:
			return &"CROSSING_ATTACK"
		SquadTactic.DEFENSIVE_SCREEN:
			return &"DEFENSIVE_SCREEN"
		SquadTactic.REAR_INTERCEPT:
			return &"REAR_INTERCEPT"
	return &"UNKNOWN"


# ============================================================
# ADVANCED AI: DEBUG AND STATE INSPECTION
# ============================================================

func _print_ai_diagnostics() -> void:
	var status := get_squadron_status()
	print("[CRIMSON AI] State=", status.get("state_name", &"UNKNOWN"),
		" Tactic=", status.get("tactic_name", &"UNKNOWN"),
		" Alive=", status.get("alive_ships", 0),
		" Spread=", snappedf(float(status.get("spread", 0.0)), 1),
		" Contact=", snappedf(player_contact_confidence, 0.01))
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		print("  [", _role_name(i), "] AI=", _ship_ai_state_name(ship_ai_states[i]),
			" Threat=", snappedf(ship_ai_threat_scores[i], 0.01),
			" Confidence=", snappedf(ship_ai_contact_confidence[i], 0.01),
			" Speed=", snappedf(ship_velocities[i].length(), 0.1))

func get_ai_debug_snapshot() -> Array[Dictionary]:
	var snapshot: Array[Dictionary] = []
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		snapshot.append({
			"index": i,
			"name": ships[i].name,
			"role": _role_name(i),
			"position": ships[i].global_position,
			"velocity": ship_velocities[i],
			"rotation": ships[i].global_rotation,
			"goal": ship_ai_target_positions[i],
			"state": _ship_ai_state_name(ship_ai_states[i]),
			"order": ship_orders[i],
			"threat": ship_ai_threat_scores[i],
			"confidence": ship_ai_contact_confidence[i],
			"morale": ship_morale[i],
			"fear": ship_fear[i]
		})
	return snapshot

func reset_ai_memory() -> void:
	for i in range(ships.size()):
		if i >= ship_ai_memory.size():
			continue
		ship_ai_contact_confidence[i] = 0.0
		ship_ai_threat_scores[i] = 0.0
		ship_ai_damage_pressure[i] = 0.0
		ship_ai_last_seen_positions[i] = Vector2.ZERO
		ship_ai_last_seen_velocities[i] = Vector2.ZERO
		ship_ai_memory[i]["target_confidence"] = 0.0
		ship_ai_memory[i]["break_reason"] = &"NONE"
	player_contact_confidence = 0.0
	player_contact_age = 0.0


# ============================================================
# ADVANCED AI: PATROL DISCIPLINE AND CONTACT HANDOFF
# ============================================================

func _get_default_role_offset(index: int) -> Vector2:
	if index == 0:
		return Vector2(0.0, -120.0)
	if index == 1:
		return Vector2(-220.0, 20.0)
	if index == 2:
		return Vector2(220.0, 20.0)
	if index == 3:
		return Vector2(-420.0, 250.0)
	return Vector2(420.0, 250.0)

func _update_patrol_ship_sensors(delta: float) -> void:
	if not player_is_valid():
		return
	for i in [3, 4]:
		if not ship_is_alive(i):
			continue
		var distance := ships[i].global_position.distance_to(player.global_position)
		if distance <= interceptor_scan_radius:
			ship_ai_contact_confidence[i] = move_toward(
				ship_ai_contact_confidence[i],
				1.0 - distance / interceptor_scan_radius * 0.35,
				contact_confidence_gain * delta
			)

func share_contact_from_interceptor(interceptor: Node, contact_position: Vector2, confidence: float = 1.0) -> bool:
	var index := find_ship_index(interceptor)
	if index < 3 or index > 4 or not ship_is_alive(index):
		return false
	last_known_player_position = contact_position
	has_last_known_player_position = true
	player_contact_confidence = maxf(player_contact_confidence, clampf(confidence, 0.0, 1.0))
	player_contact_age = 0.0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		ship_ai_last_seen_positions[i] = contact_position
		ship_ai_contact_confidence[i] = maxf(ship_ai_contact_confidence[i], confidence * 0.8)
		ship_ai_memory[i]["last_contact_time"] = combat_elapsed_time
	broadcast_communication(index, "Interceptor has marked hostile position. Sharing target data.", &"CONTACT_SHARED", contact_position)
	return true

func update_shared_contact_memory(delta: float) -> void:
	if player_is_valid() and _is_player_trackable_by_squad():
		last_known_player_position = player.global_position
		has_last_known_player_position = true
		player_contact_age = 0.0
		return
	player_contact_age += delta
	if player_contact_age > contact_memory_duration:
		for i in range(ships.size()):
			if ship_is_alive(i):
				ship_ai_contact_confidence[i] = maxf(0.0, ship_ai_contact_confidence[i] - delta * 0.12)

func mark_hostile_contact(contact_position: Vector2, estimated_velocity: Vector2 = Vector2.ZERO) -> void:
	last_known_player_position = contact_position
	has_last_known_player_position = true
	player_velocity = estimated_velocity
	player_contact_confidence = 1.0
	player_contact_age = 0.0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		ship_ai_last_seen_positions[i] = contact_position
		ship_ai_last_seen_velocities[i] = estimated_velocity
		ship_ai_contact_confidence[i] = maxf(ship_ai_contact_confidence[i], 0.85)

func forget_hostile_contact() -> void:
	has_last_known_player_position = false
	last_known_player_position = Vector2.ZERO
	player_contact_confidence = 0.0
	player_contact_age = 0.0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		ship_ai_contact_confidence[i] = 0.0
		ship_ai_last_seen_positions[i] = Vector2.ZERO
		ship_ai_last_seen_velocities[i] = Vector2.ZERO


# ============================================================
# ADVANCED AI: TACTICAL GEOMETRY AND INTERCEPT SOLUTIONS
# ============================================================

func calculate_intercept_point(
	shooter_position: Vector2,
	target_position: Vector2,
	target_velocity: Vector2,
	projectile_speed: float
) -> Vector2:
	var relative_position := target_position - shooter_position
	var speed := maxf(projectile_speed, 1.0)
	var a := target_velocity.length_squared() - speed * speed
	var b := 2.0 * relative_position.dot(target_velocity)
	var c := relative_position.length_squared()
	var time_to_intercept := -1.0
	if absf(a) < 0.001:
		if absf(b) > 0.001:
			time_to_intercept = -c / b
	else:
		var discriminant := b * b - 4.0 * a * c
		if discriminant >= 0.0:
			var root := sqrt(discriminant)
			var t1 := (-b - root) / (2.0 * a)
			var t2 := (-b + root) / (2.0 * a)
			if t1 > 0.0 and t2 > 0.0:
				time_to_intercept = minf(t1, t2)
			elif t1 > 0.0:
				time_to_intercept = t1
			elif t2 > 0.0:
				time_to_intercept = t2
	if time_to_intercept < 0.0:
		time_to_intercept = relative_position.length() / speed
	time_to_intercept = clampf(time_to_intercept, 0.0, target_prediction_maximum_time * 2.0)
	return target_position + target_velocity * time_to_intercept

func get_ship_intercept_solution(target: Node, projectile_speed: float) -> Dictionary:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index) or not player_is_valid():
		return {}
	var point := calculate_intercept_point(
		ships[index].global_position,
		player.global_position,
		player_velocity,
		projectile_speed
	)
	return {
		"point": point,
		"direction": (point - ships[index].global_position).normalized(),
		"distance": ships[index].global_position.distance_to(point)
	}

func _get_predicted_collision_point(index: int, other_index: int, horizon: float) -> Vector2:
	if not ship_is_alive(index) or not ship_is_alive(other_index):
		return Vector2.ZERO
	var my_future := ships[index].global_position + ship_velocities[index] * horizon
	var other_future := ships[other_index].global_position + ship_velocities[other_index] * horizon
	return (my_future + other_future) * 0.5

func _estimate_closing_speed(relative_position: Vector2, relative_velocity: Vector2) -> float:
	var distance := relative_position.length()
	if distance <= 0.001:
		return 0.0
	return -relative_velocity.dot(relative_position / distance)

func _estimate_time_to_closest_approach(relative_position: Vector2, relative_velocity: Vector2) -> float:
	var speed_sq := relative_velocity.length_squared()
	if speed_sq <= 0.001:
		return INF
	return maxf(0.0, -relative_position.dot(relative_velocity) / speed_sq)

func _get_tactical_attack_axis() -> Vector2:
	var heading := _get_player_heading()
	if heading.length_squared() < 0.001:
		heading = Vector2.UP.rotated(combat_formation_rotation)
	return heading.normalized()

func _get_flank_attack_point(index: int, target_position: Vector2, radius: float) -> Vector2:
	var axis := _get_tactical_attack_axis()
	var lateral := axis.orthogonal()
	var side := -1.0 if index == 1 or index == 3 else 1.0
	if current_tactic == SquadTactic.CROSSING_ATTACK:
		side *= -1.0 if sin(combat_elapsed_time * 0.55 + float(index)) > 0.0 else 1.0
	if current_tactic == SquadTactic.REAR_INTERCEPT:
		return target_position - axis * radius + lateral * side * radius * 0.52
	if current_tactic == SquadTactic.DEFENSIVE_SCREEN:
		return target_position - axis * radius * 0.72 + lateral * side * radius * 0.8
	return target_position + axis * radius * 0.25 + lateral * side * radius * 0.95

func _calculate_attack_geometry(index: int, target_position: Vector2) -> Dictionary:
	var radius := _get_ship_preferred_combat_distance(index)
	var point := _get_flank_attack_point(index, target_position, radius)
	var approach := (target_position - point).normalized()
	return {
		"approach_point": point,
		"attack_direction": approach,
		"break_direction": -approach,
		"range": radius,
		"side": -1 if index == 1 or index == 3 else 1
	}

func get_ship_attack_geometry(target: Node) -> Dictionary:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return {}
	return _calculate_attack_geometry(index, _get_predicted_player_position(0.7))


# ============================================================
# ADVANCED AI: SHIP ROLE DOCTRINES
# ============================================================

func _get_ship_role_doctrine(index: int) -> Dictionary:
	match index:
		0:
			return {
				"name": &"LEAD_INTERCEPTOR",
				"preferred_range": 650.0,
				"orbit_rate": 0.20,
				"aggression": 0.95,
				"support_priority": 0.55,
				"screen_priority": 0.25
			}
		1:
			return {
				"name": &"PORT_FLANKER",
				"preferred_range": 690.0,
				"orbit_rate": 0.22,
				"aggression": 0.86,
				"support_priority": 0.60,
				"screen_priority": 0.32
			}
		2:
			return {
				"name": &"STARBOARD_FLANKER",
				"preferred_range": 690.0,
				"orbit_rate": 0.22,
				"aggression": 0.86,
				"support_priority": 0.60,
				"screen_priority": 0.32
			}
		3:
			return {
				"name": &"PORT_INTERCEPTOR_SCREEN",
				"preferred_range": interceptor_screen_radius,
				"orbit_rate": interceptor_screen_orbit,
				"aggression": 0.48,
				"support_priority": 0.90,
				"screen_priority": 1.0
			}
		4:
			return {
				"name": &"STARBOARD_INTERCEPTOR_SCREEN",
				"preferred_range": interceptor_screen_radius,
				"orbit_rate": interceptor_screen_orbit,
				"aggression": 0.48,
				"support_priority": 0.90,
				"screen_priority": 1.0
			}
	return {"name": &"UNKNOWN"}

func get_ship_role_doctrine(target: Node) -> Dictionary:
	var index := find_ship_index(target)
	if index < 0:
		return {}
	return _get_ship_role_doctrine(index)

func _get_role_patrol_target(index: int) -> Vector2:
	var doctrine := _get_ship_role_doctrine(index)
	var offset := ship_ai_role_offsets[index]
	return global_position + offset.rotated(global_rotation) + patrol_velocity * 0.8

func _get_role_screen_target(index: int, target_position: Vector2) -> Vector2:
	if index < 3:
		return _get_flank_attack_point(index, target_position, fighter_combat_distance_min)
	return _get_interceptor_screen_goal(index, target_position)


# ============================================================
# ADVANCED AI: FORMATION RECOVERY AND COHESION MONITORING
# ============================================================

func _get_squad_cohesion_score() -> float:
	var center := _get_alive_squad_center()
	var total := 0.0
	var count := 0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		var distance := ships[i].global_position.distance_to(center)
		total += 1.0 - clampf(distance / 2400.0, 0.0, 1.0)
		count += 1
	if count == 0:
		return 0.0
	return total / float(count)

func _should_ship_rejoin_squad(index: int) -> bool:
	if not ship_is_alive(index):
		return false
	var center := _get_alive_squad_center()
	return ships[index].global_position.distance_to(center) > wingman_rejoin_distance

func _update_cohesion_orders() -> void:
	if current_state != SquadronState.COMBAT:
		return
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		if ship_ai_states[i] == ShipAIState.EVADE or ship_ai_states[i] == ShipAIState.BREAK_AWAY:
			continue
		if _should_ship_rejoin_squad(i) and ship_ai_states[i] != ShipAIState.SUPPORT:
			_set_ship_ai_state(i, ShipAIState.RETURN_TO_FORMATION)

func _get_rejoin_target(index: int) -> Vector2:
	var center := _get_alive_squad_center()
	var angle := combat_formation_rotation + float(index) * TAU / 5.0
	return center + Vector2.RIGHT.rotated(angle) * 520.0

func _get_regroup_arrival_velocity(index: int, target_position: Vector2) -> Vector2:
	var distance := ships[index].global_position.distance_to(target_position)
	var speed := minf(regroup_speed, sqrt(maxf(distance * regroup_acceleration * 1.4, 0.0)))
	return (target_position - ships[index].global_position).normalized() * speed

func _update_formation_health_balance() -> void:
	var weakest_index := -1
	var weakest_ratio := 1.0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		var ratio := ship_health[i] / maxf(ship_max_health[i], 1.0)
		if ratio < weakest_ratio:
			weakest_ratio = ratio
			weakest_index = i
	if weakest_index >= 0:
		for i in range(ships.size()):
			if i == weakest_index or not ship_is_alive(i):
				continue
			ships[i].set_meta("squad_weakest_ship_index", weakest_index)
			ships[i].set_meta("squad_weakest_health_ratio", weakest_ratio)

func get_formation_health_report() -> Dictionary:
	var rows: Array[Dictionary] = []
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		rows.append({
			"index": i,
			"role": _role_name(i),
			"health_ratio": ship_health[i] / maxf(ship_max_health[i], 1.0),
			"armor_ratio": ship_armor[i] / maxf(ship_max_armor[i], 1.0),
			"morale": ship_morale[i]
		})
	return {"ships": rows, "cohesion": _get_squad_cohesion_score(), "average_morale": _get_average_squad_morale()}


# ============================================================
# ADVANCED AI: COMBAT STATE TRANSITIONS AND RECOVERY
# ============================================================

func _update_combat_state_recovery(delta: float) -> void:
	if current_state != SquadronState.COMBAT:
		return
	_release_expired_support_orders()
	_update_support_network()
	_update_cohesion_orders()
	_update_formation_health_balance()
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		if ship_ai_states[i] == ShipAIState.ATTACK_RUN and ship_ai_attack_timers[i] <= 0.0:
			_begin_attack_reposition(i)
		if ship_ai_states[i] == ShipAIState.SUPPORT and ship_ai_state_timers[i] <= 0.0:
			_set_ship_order(i, &"REJOIN_ATTACK", _get_combat_tracking_position())
			_set_ship_ai_state(i, ShipAIState.ORBIT)
		if ship_ai_states[i] == ShipAIState.RETURN_TO_FORMATION:
			if not _should_ship_rejoin_squad(i):
				_set_ship_ai_state(i, ShipAIState.ORBIT)

func _on_combat_contact_quality_lost() -> void:
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		if ship_ai_contact_confidence[i] < contact_confidence_threshold:
			_set_ship_ai_state(i, ShipAIState.SEARCH)

func _on_combat_contact_reacquired() -> void:
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		if ship_ai_states[i] == ShipAIState.SEARCH or ship_ai_states[i] == ShipAIState.RETURN_TO_FORMATION:
			_set_ship_ai_state(i, ShipAIState.APPROACH)

func _update_lost_contact_search(delta: float) -> void:
	if current_state != SquadronState.COMBAT:
		return

	if player_contact_confidence >= contact_confidence_threshold:
		return

	# A short sensor gap is not a lost hostile. Preserve the squad's current
	# action while it coasts on its last shared contact solution.
	if player_contact_age < 1.5:
		return

	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue

		if ship_ai_states[i] == ShipAIState.EVADE or ship_ai_states[i] == ShipAIState.BREAK_AWAY:
			continue
		if ship_ai_states[i] == ShipAIState.SUPPORT:
			continue
		if ship_ai_states[i] == ShipAIState.ATTACK_RUN and ship_ai_attack_timers[i] > 0.0:
			continue

		if ship_ai_states[i] != ShipAIState.SEARCH:
			_set_ship_ai_state(i, ShipAIState.SEARCH)
		ship_combat_orbit_angles[i] = wrapf(
			ship_combat_orbit_angles[i] + delta * search_orbit_speed,
			-PI,
			PI
		)
# ============================================================
# ADVANCED AI: PLAYER-RANGE MANAGEMENT AND SAFE APPROACH
# ============================================================

func _get_player_safety_radius(index: int) -> float:
	var safe_radius := minimum_player_distance
	if index >= 3:
		safe_radius = maxf(safe_radius, interceptor_disengage_distance)
	if ship_ai_states[index] == ShipAIState.EVADE or ship_ai_states[index] == ShipAIState.BREAK_AWAY:
		safe_radius *= 1.18
	return safe_radius

func _apply_role_player_distance(index: int, goal: Vector2, reference_player_position: Vector2) -> Vector2:
	var offset := goal - reference_player_position
	var required := _get_player_safety_radius(index)
	if offset.length() >= required:
		return goal
	if offset.length_squared() < 0.001:
		offset = get_safe_direction(offset, index)
	return reference_player_position + offset.normalized() * required

func _predict_ship_player_distance(index: int, future_time: float) -> float:
	if not ship_is_alive(index) or not player_is_valid():
		return INF
	var ship_future := ships[index].global_position + ship_velocities[index] * future_time
	var player_future := player.global_position + player_velocity * future_time + player_acceleration * 0.5 * future_time * future_time
	return ship_future.distance_to(player_future)

func _calculate_player_collision_risk(index: int) -> float:
	var present_distance := ships[index].global_position.distance_to(player.global_position) if player_is_valid() else INF
	var future_distance := _predict_ship_player_distance(index, 0.8)
	var minimum_distance := minf(present_distance, future_distance)
	var safe_distance := _get_player_safety_radius(index)
	if minimum_distance >= safe_distance * 1.5:
		return 0.0
	return clampf(1.0 - minimum_distance / (safe_distance * 1.5), 0.0, 1.0)

func _apply_collision_risk_response(index: int) -> void:
	if not player_is_valid() or not ship_is_alive(index):
		return
	var risk := _calculate_player_collision_risk(index)
	if risk > 0.78 and ship_ai_evasion_cooldowns[index] <= 0.0:
		_start_evasive_maneuver(index, "PREDICTED_COLLISION")



# ============================================================
# ADVANCED AI: PATTERN VARIATION AND NON-REPETITIVE MANEUVERS
# ============================================================

func _update_orbit_phase(index: int, delta: float) -> void:
	# Normal combat no longer uses independently rotating orbit goals.
	# Keep the phase bounded for SEARCH compatibility; the search state
	# advances it explicitly when contact is actually lost.
	if index < 0 or index >= ship_combat_orbit_angles.size():
		return
	ship_combat_orbit_angles[index] = wrapf(ship_combat_orbit_angles[index], -PI, PI)

func _get_broken_pattern_offset(index: int) -> Vector2:
	var phase := combat_elapsed_time * tactical_motion_frequency + ship_maneuver_phases[index]
	var amplitude := tactical_motion_amplitude
	if ship_ai_threat_scores[index] > 0.65:
		amplitude *= 1.35
	var lateral := sin(phase) * amplitude
	var longitudinal := cos(phase * 0.73) * amplitude * 0.55
	if index == 0:
		return Vector2(lateral * 0.35, longitudinal)
	if index == 1 or index == 3:
		return Vector2(-absf(lateral), longitudinal)
	return Vector2(absf(lateral), longitudinal)

func _get_individual_personality(index: int) -> Dictionary:
	var phase := ship_maneuver_phases[index]
	var aggression := 0.8 + sin(phase * 1.31) * 0.12
	var caution := 0.5 + cos(phase * 0.77) * 0.18
	if index >= 3:
		aggression *= 0.72
		caution *= 1.22
	return {
		"aggression": clampf(aggression, 0.2, 1.0),
		"caution": clampf(caution, 0.2, 1.0),
		"orbit_bias": ship_ai_orbit_bias[index],
		"evasion_bias": ship_ai_evasion_directions[index]
	}

func _apply_personality_to_goal(index: int, goal: Vector2) -> Vector2:
	var personality := _get_individual_personality(index)
	var side := (goal - ships[index].global_position).normalized().orthogonal()
	var variation := float(personality["orbit_bias"]) * 90.0
	return goal + side * variation

func refresh_ship_personality(target: Node) -> bool:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return false
	ship_maneuver_phases[index] = rng.randf_range(0.0, TAU)
	ship_ai_orbit_bias[index] = rng.randf_range(-0.28, 0.28)
	ship_ai_evasion_directions[index] = -1.0 if rng.randf() < 0.5 else 1.0
	return true


# ============================================================
# ADVANCED AI: COMBAT INTELLIGENCE UTILITY FUNCTIONS
# ============================================================

func _get_closest_living_ship_to(position: Vector2, except_index: int = -1) -> int:
	var best := -1
	var best_distance := INF
	for i in range(ships.size()):
		if i == except_index or not ship_is_alive(i):
			continue
		var distance := ships[i].global_position.distance_squared_to(position)
		if distance < best_distance:
			best_distance = distance
			best = i
	return best

func _get_farthest_living_ship_from(position: Vector2, except_index: int = -1) -> int:
	var best := -1
	var best_distance := -1.0
	for i in range(ships.size()):
		if i == except_index or not ship_is_alive(i):
			continue
		var distance := ships[i].global_position.distance_squared_to(position)
		if distance > best_distance:
			best_distance = distance
			best = i
	return best

func _get_alive_ship_indices() -> Array[int]:
	var result: Array[int] = []
	for i in range(ships.size()):
		if ship_is_alive(i):
			result.append(i)
	return result

func _count_alive_role(role: StringName) -> int:
	var count := 0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		if role == &"FIGHTER" and i <= 2:
			count += 1
		elif role == &"INTERCEPTOR" and i >= 3:
			count += 1
	return count

func _get_average_ship_speed() -> float:
	var total := 0.0
	var count := 0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		total += ship_velocities[i].length()
		count += 1
	return total / float(maxi(count, 1))

func _get_most_threatened_ship_index() -> int:
	var best := -1
	var highest := -1.0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		var score := ship_ai_threat_scores[i] + (1.0 - ship_health[i] / maxf(ship_max_health[i], 1.0)) * 0.55
		if score > highest:
			highest = score
			best = i
	return best

func _get_weakest_ship_index() -> int:
	var best := -1
	var ratio := INF
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		var current := ship_health[i] / maxf(ship_max_health[i], 1.0)
		if current < ratio:
			ratio = current
			best = i
	return best

func _get_health_ratio(index: int) -> float:
	if not ship_is_alive(index):
		return 0.0
	return clampf(ship_health[index] / maxf(ship_max_health[index], 1.0), 0.0, 1.0)

func _get_armor_ratio(index: int) -> float:
	if not ship_is_alive(index):
		return 0.0
	return clampf(ship_armor[index] / maxf(ship_max_armor[index], 1.0), 0.0, 1.0)

func _is_ship_combat_capable(index: int) -> bool:
	if not ship_is_alive(index):
		return false
	if _get_health_ratio(index) < 0.22:
		return false
	if ship_fear[index] > 0.94:
		return false
	return true

func _can_ship_continue_attack(index: int) -> bool:
	if not _is_ship_combat_capable(index):
		return false
	if ship_ai_threat_scores[index] > 0.92:
		return false
	if _get_health_ratio(index) < 0.36 and ship_ai_damage_pressure[index] > 0.7:
		return false
	return true

func _get_attack_capability_ratio() -> float:
	var total := 0.0
	var count := 0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		total += _get_health_ratio(i) * (1.0 - ship_fear[i] * 0.4)
		count += 1
	return total / float(maxi(count, 1))

func _get_defensive_posture() -> bool:
	return _get_attack_capability_ratio() < defensive_tactic_health_threshold or _get_average_squad_morale() < 0.4

func _get_role_speed_factor(index: int) -> float:
	if index == 0:
		return 1.0
	if index <= 2:
		return 0.96
	return 1.08

func _get_role_turn_factor(index: int) -> float:
	if index == 0:
		return 1.0
	if index <= 2:
		return 1.06
	return 1.18

func _get_combat_urgency(index: int) -> float:
	var urgency := 0.45
	urgency += ship_ai_threat_scores[index] * 0.25
	urgency += (1.0 - _get_health_ratio(index)) * 0.2
	urgency += ship_fear[index] * 0.1
	return clampf(urgency, 0.0, 1.0)


# ============================================================
# ADVANCED AI: ROBUSTNESS AND LIFECYCLE CHECKS
# ============================================================

func _repair_ai_array_lengths() -> void:
	# This is intentionally defensive. It can recover from a ship
	# being inserted into the scene before _ready has completed.
	while ship_ai_states.size() < ships.size():
		var index := ship_ai_states.size()
		ship_ai_states.append(ShipAIState.ORBIT)
		ship_ai_state_timers.append(0.0)
		ship_ai_decision_timers.append(0.0)
		ship_ai_attack_timers.append(0.0)
		ship_ai_evasion_timers.append(0.0)
		ship_ai_evasion_cooldowns.append(0.0)
		ship_ai_reposition_timers.append(0.0)
		ship_ai_contact_confidence.append(0.0)
		ship_ai_threat_scores.append(0.0)
		ship_ai_damage_pressure.append(0.0)
		ship_ai_orbit_bias.append(0.0)
		ship_ai_evasion_directions.append(1.0)
		ship_ai_last_seen_positions.append(Vector2.ZERO)
		ship_ai_last_seen_velocities.append(Vector2.ZERO)
		ship_ai_target_positions.append(ships[index].global_position if is_instance_valid(ships[index]) else Vector2.ZERO)
		ship_ai_role_offsets.append(_get_default_role_offset(index))
		ship_ai_memory.append({"intent": &"RECOVERED"})

func _validate_ai_runtime() -> bool:
	if ships.size() != 5:
		return false
	if ship_ai_states.size() != ships.size():
		_repair_ai_array_lengths()
	if ship_velocities.size() != ships.size():
		return false
	if ship_angular_velocities.size() != ships.size():
		return false
	return true

func _cleanup_destroyed_ship_ai(index: int) -> void:
	if index < 0 or index >= ship_ai_states.size():
		return
	ship_ai_states[index] = ShipAIState.RETURN_TO_FORMATION
	ship_ai_contact_confidence[index] = 0.0
	ship_ai_threat_scores[index] = 0.0
	ship_ai_evasion_timers[index] = 0.0
	ship_ai_attack_timers[index] = 0.0
	ship_ai_target_positions[index] = Vector2.ZERO
	ship_combat_target_positions[index] = Vector2.ZERO

func reset_ship_combat_brain(target: Node) -> bool:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return false
	ship_ai_states[index] = ShipAIState.ORBIT
	ship_ai_state_timers[index] = 0.0
	ship_ai_attack_timers[index] = 0.0
	ship_ai_reposition_timers[index] = 0.0
	ship_ai_evasion_timers[index] = 0.0
	ship_ai_evasion_cooldowns[index] = 0.0
	ship_ai_threat_scores[index] = 0.0
	ship_ai_damage_pressure[index] = 0.0
	ship_ai_contact_confidence[index] = player_contact_confidence
	ship_ai_memory[index]["intent"] = &"RESET"
	return true

func validate_combat_ai_configuration() -> Array[String]:
	var warnings: Array[String] = []
	if fighter_combat_distance_min < minimum_player_distance:
		warnings.append("Fighter minimum range is below minimum player safety distance.")
	if interceptor_combat_distance_min < fighter_combat_distance_max:
		warnings.append("Interceptor range overlaps fighter engagement range.")
	if flight_max_forward_speed < maximum_formation_speed * 0.5:
		warnings.append("Flight speed cap may be too low for the configured formation speed.")
	if combat_brain_update_interval <= 0.0:
		warnings.append("Combat brain update interval must be positive.")
	if flight_turn_rate <= 0.0:
		warnings.append("Flight turn rate must be positive.")
	return warnings

func print_combat_ai_configuration() -> void:
	var warnings := validate_combat_ai_configuration()
	print("[CRIMSON AI CONFIG] Fighters: ", fighter_combat_distance_min, "-", fighter_combat_distance_max)
	print("[CRIMSON AI CONFIG] Interceptors: ", interceptor_combat_distance_min, "-", interceptor_combat_distance_max)
	print("[CRIMSON AI CONFIG] Turn rate: ", flight_turn_rate, " / Acceleration: ", flight_forward_acceleration)
	if warnings.is_empty():
		print("[CRIMSON AI CONFIG] No configuration warnings.")
	else:
		for warning in warnings:
			push_warning("CRIMSON AI: " + warning)


# ============================================================
# ADVANCED AI: INTERNAL EVENT HANDLERS
# ============================================================

func _on_ship_took_heavy_damage(index: int, damage_amount: float) -> void:
	if not ship_is_alive(index):
		return
	ship_ai_damage_pressure[index] = minf(1.0, ship_ai_damage_pressure[index] + damage_amount / maxf(ship_max_health[index] + ship_max_armor[index], 1.0))
	ship_ai_threat_scores[index] = minf(1.0, ship_ai_threat_scores[index] + 0.18)
	ship_ai_memory[index]["last_damage_time"] = combat_elapsed_time
	if current_state == SquadronState.COMBAT and damage_amount >= evasive_reaction_damage:
		_start_evasive_maneuver(index, "HEAVY_DAMAGE")

func _on_ship_health_critical(index: int) -> void:
	if not ship_is_alive(index):
		return
	if ship_ai_states[index] == ShipAIState.BREAK_AWAY:
		return
	_set_ship_order(index, &"DISENGAGE", _get_combat_tracking_position())
	_set_ship_ai_state(index, ShipAIState.BREAK_AWAY)
	broadcast_communication(
		index,
		"Hull critical. Breaking off attack and withdrawing.",
		&"HULL_CRITICAL",
		ships[index].global_position
	)

func _update_damage_based_retreat(index: int) -> void:
	if not ship_is_alive(index):
		return
	var health_ratio := _get_health_ratio(index)
	if health_ratio <= 0.22:
		_on_ship_health_critical(index)
	elif health_ratio <= 0.40 and ship_ai_threat_scores[index] > 0.58:
		_set_ship_ai_state(index, ShipAIState.BREAK_AWAY)

func _get_safe_break_vector(index: int) -> Vector2:
	var away := Vector2.UP.rotated(combat_formation_rotation)
	if player_is_valid():
		away = ships[index].global_position - player.global_position
	if away.length_squared() < 0.001:
		away = Vector2.UP.rotated(combat_formation_rotation)
	var tangent := away.normalized().orthogonal() * ship_ai_evasion_directions[index]
	return (away.normalized() * 0.8 + tangent * 0.6).normalized()

func _notify_nearby_wingmen_of_break(index: int) -> void:
	if not ship_is_alive(index):
		return
	for other in range(ships.size()):
		if other == index or not ship_is_alive(other):
			continue
		var distance := ships[index].global_position.distance_to(ships[other].global_position)
		if distance <= support_request_range:
			ships[other].set_meta("squad_covering_ship", index)
			ships[other].set_meta("squad_covering_until", combat_elapsed_time + wingman_cover_duration)

func _handle_ship_break_event(index: int) -> void:
	if not ship_is_alive(index):
		return
	_notify_nearby_wingmen_of_break(index)
	_set_ship_order(index, &"EVASIVE_BREAK", _get_combat_tracking_position())


# ============================================================
# ADVANCED AI: PUBLIC WEAPON / TARGETING INTEGRATION
# ============================================================

func get_ship_weapon_target(target: Node) -> Node2D:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return null
	if player_is_valid() and ship_ai_contact_confidence[index] >= contact_confidence_threshold:
		return player
	return null

func get_ship_weapon_aim_point(target: Node, projectile_speed: float = 900.0) -> Vector2:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return Vector2.ZERO
	if not player_is_valid():
		return last_known_player_position
	return calculate_intercept_point(
		ships[index].global_position,
		player.global_position,
		player_velocity,
		projectile_speed
	)

func is_ship_authorized_to_attack(target: Node) -> bool:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return false
	if current_state != SquadronState.COMBAT:
		return false
	if ship_ai_states[index] != ShipAIState.ATTACK_RUN:
		return false
	if ship_ai_contact_confidence[index] < contact_confidence_threshold:
		return false
	if ship_fear[index] > 0.92:
		return false
	return true

func get_ship_fire_control_data(target: Node, projectile_speed: float = 900.0) -> Dictionary:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return {}
	var aim_point := get_ship_weapon_aim_point(target, projectile_speed)
	return {
		"authorized": is_ship_authorized_to_attack(target),
		"target": get_ship_weapon_target(target),
		"aim_point": aim_point,
		"confidence": ship_ai_contact_confidence[index],
		"state": _ship_ai_state_name(ship_ai_states[index]),
		"fire_mode": &"CONTROLLED_BURSTS",
		"preferred_distance": _get_ship_preferred_combat_distance(index)
	}


# ============================================================
# ADVANCED AI: SQUADRON RADIO EVENTS
# ============================================================

func _broadcast_ai_state_change(index: int, old_state: int, new_state: int) -> void:
	if not ship_is_alive(index):
		return
	if new_state == ShipAIState.EVADE:
		broadcast_communication(index, "Executing evasive maneuver.", &"AI_EVADE", ships[index].global_position)
	elif new_state == ShipAIState.ATTACK_RUN:
		broadcast_communication(index, "Beginning attack run.", &"AI_ATTACK_RUN", _get_combat_tracking_position())
	elif new_state == ShipAIState.SUPPORT:
		broadcast_communication(index, "Moving to cover damaged wingman.", &"AI_SUPPORT", ship_order_targets[index])
	elif new_state == ShipAIState.SCREEN:
		broadcast_communication(index, "Maintaining interception screen.", &"AI_SCREEN", _get_combat_tracking_position())

func _broadcast_periodic_squad_status() -> void:
	var weakest := _get_weakest_ship_index()
	if weakest < 0:
		return
	if _get_health_ratio(weakest) < 0.42:
		broadcast_communication(leader_index, "One wing is heavily damaged. Defensive spacing recommended.", &"SQUAD_STATUS_DAMAGED", ships[weakest].global_position)

func _get_radio_callout_for_state(state: int) -> String:
	match state:
		ShipAIState.APPROACH:
			return "Closing on hostile contact."
		ShipAIState.ATTACK_RUN:
			return "Attack run initiated."
		ShipAIState.ORBIT:
			return "Maintaining combat orbit."
		ShipAIState.BREAK_AWAY:
			return "Breaking away from hostile."
		ShipAIState.EVADE:
			return "Taking evasive action."
		ShipAIState.SCREEN:
			return "Holding outer screen."
		ShipAIState.SUPPORT:
			return "Covering squadmate."
		ShipAIState.SEARCH:
			return "Searching last known position."
	return "Changing flight plan."


# ============================================================
# ADVANCED AI: STATE VALIDATION AND SNAPSHOT UTILITIES
# ============================================================

func _assert_ship_index(index: int) -> bool:
	if index < 0 or index >= ships.size():
		return false
	if index >= ship_ai_states.size():
		return false
	return ship_is_alive(index)

func _safe_array_float(values: Array[float], index: int, fallback: float = 0.0) -> float:
	if index < 0 or index >= values.size():
		return fallback
	return values[index]

func _safe_array_vector(values: Array[Vector2], index: int, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if index < 0 or index >= values.size():
		return fallback
	return values[index]

func _get_clamped_ship_position(index: int) -> Vector2:
	if not ship_is_alive(index):
		return global_position
	return ships[index].global_position

func _get_target_memory_age(index: int) -> float:
	if index < 0 or index >= ship_ai_memory.size():
		return INF
	var last_time := float(ship_ai_memory[index].get("last_contact_time", -999.0))
	return maxf(0.0, combat_elapsed_time - last_time)

func _is_ship_contact_memory_valid(index: int) -> bool:
	return _get_target_memory_age(index) <= contact_memory_duration and ship_ai_contact_confidence[index] > 0.05

func get_ship_contact_memory(target: Node) -> Dictionary:
	var index := find_ship_index(target)
	if index < 0 or not ship_is_alive(index):
		return {}
	return {
		"position": ship_ai_last_seen_positions[index],
		"velocity": ship_ai_last_seen_velocities[index],
		"age": _get_target_memory_age(index),
		"confidence": ship_ai_contact_confidence[index],
		"valid": _is_ship_contact_memory_valid(index)
	}

func _validate_ship_ai_state(index: int) -> void:
	if not ship_is_alive(index):
		return
	if ship_ai_states[index] < ShipAIState.APPROACH or ship_ai_states[index] > ShipAIState.RETURN_TO_FORMATION:
		ship_ai_states[index] = ShipAIState.ORBIT
	if not is_finite(ship_ai_state_timers[index]):
		ship_ai_state_timers[index] = 0.0
	if not is_finite(ship_ai_threat_scores[index]):
		ship_ai_threat_scores[index] = 0.0
	ship_ai_threat_scores[index] = clampf(ship_ai_threat_scores[index], 0.0, 1.0)
	ship_ai_contact_confidence[index] = clampf(ship_ai_contact_confidence[index], 0.0, 1.0)

func validate_all_ship_ai_states() -> void:
	_repair_ai_array_lengths()
	for i in range(ships.size()):
		_validate_ship_ai_state(i)

func get_ai_system_health() -> Dictionary:
	var warnings := validate_combat_ai_configuration()
	var arrays_valid := _validate_ai_runtime()
	return {
		"runtime_valid": arrays_valid,
		"configuration_warnings": warnings,
		"ship_count": ships.size(),
		"brain_count": ship_ai_states.size(),
		"tracking_sample_valid": has_player_sample,
		"player_reference_valid": player_is_valid(),
		"alive_count": _get_alive_ship_indices().size()
	}


# ============================================================
# ADVANCED AI: FINAL UPDATE HOOKS
# ============================================================

func _run_post_decision_ai_updates(delta: float) -> void:
	_update_combat_state_recovery(delta)
	_update_lost_contact_search(delta)
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		_validate_ship_ai_state(i)
		_apply_collision_risk_response(i)

func _get_formation_reference_position(index: int) -> Vector2:
	if current_state == SquadronState.COMBAT:
		return _get_rejoin_target(index)
	return to_global(patrol_offsets[index])

func _get_current_maneuver_name(index: int) -> StringName:
	if not ship_is_alive(index):
		return &"DESTROYED"
	return _ship_ai_state_name(ship_ai_states[index])

func _get_ship_engagement_range(index: int) -> float:
	if index >= 3:
		return interceptor_engage_distance
	return attack_run_distance

func _is_ship_in_engagement_range(index: int) -> bool:
	if not player_is_valid() or not ship_is_alive(index):
		return false
	return ships[index].global_position.distance_to(player.global_position) <= _get_ship_engagement_range(index)

func _get_ship_relative_bearing_to_player(index: int) -> float:
	if not player_is_valid() or not ship_is_alive(index):
		return 0.0
	var direction := player.global_position - ships[index].global_position
	return wrapf(direction.angle() - ships[index].global_rotation, -PI, PI)

func _is_player_behind_ship(index: int) -> bool:
	return absf(_get_ship_relative_bearing_to_player(index)) > PI * 0.62

func _should_ship_break_turn(index: int) -> bool:
	if not ship_is_alive(index) or not player_is_valid():
		return false

	# A player sitting behind the fighter is a normal dogfight condition,
	# not a retreat command. Evaluate only actual predicted closing geometry.
	var relative_position := ships[index].global_position - player.global_position
	var distance := relative_position.length()
	if distance <= 0.001:
		return true

	var relative_velocity := ship_velocities[index] - player_velocity
	var closing_speed := -relative_velocity.dot(relative_position / distance)
	if closing_speed <= 110.0:
		return false

	var speed_squared := relative_velocity.length_squared()
	if speed_squared <= 0.01:
		return false

	var closest_time := clampf(
		-relative_position.dot(relative_velocity) / speed_squared,
		0.0,
		0.85
	)
	if closest_time <= 0.01:
		return false

	var closest_distance := (
		relative_position + relative_velocity * closest_time
	).length()
	var emergency_distance := maxf(260.0, minimum_player_distance * 0.58)
	return closest_distance < emergency_distance

func _update_ship_break_conditions(index: int) -> void:
	if not ship_is_alive(index):
		return
	if _should_ship_break_turn(index) and ship_ai_evasion_cooldowns[index] <= 0.0:
		_start_evasive_maneuver(index, "BAD_INTERCEPT_ANGLE")

func _run_ship_ai_pre_movement_checks() -> void:
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		_update_ship_break_conditions(i)
		_update_damage_based_retreat(i)

func _run_ship_ai_post_movement_checks() -> void:
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		var distance := ships[i].global_position.distance_to(_get_combat_tracking_position())
		if ship_ai_states[i] != ShipAIState.ATTACK_RUN:
			continue
		# Do not interpret a temporary off-angle during a turn as a reason
		# to flee. Complete the pass, then reposition for another attack.
		var hard_collision_distance := maxf(280.0, minimum_player_distance * 0.70)
		if distance < hard_collision_distance:
			_start_evasive_maneuver(i, "ATTACK_PASS_TOO_CLOSE")
		elif ship_ai_attack_timers[i] <= 0.0:
			_set_ship_ai_state(i, ShipAIState.REPOSITION, attack_run_reposition_duration)

func _get_debug_ai_summary() -> String:
	var parts: Array[String] = []
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		parts.append(String(_role_name(i)) + ":" + String(_ship_ai_state_name(ship_ai_states[i])))
	return " | ".join(parts)

# ============================================================
# PLAYER COLLISION EXCEPTIONS
# ============================================================

func enforce_player_collision_exceptions() -> void:
	if not player_is_valid():
		return
	var player_bodies: Array[PhysicsBody2D] = []
	collect_physics_bodies(player, player_bodies)
	if player_bodies.is_empty():
		return
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		var enemy_bodies: Array[PhysicsBody2D] = []
		collect_physics_bodies(ships[i], enemy_bodies)
		for enemy_body in enemy_bodies:
			for player_body in player_bodies:
				if enemy_body == player_body:
					continue
				enemy_body.add_collision_exception_with(player_body)
				player_body.add_collision_exception_with(enemy_body)

func collect_physics_bodies(node: Node, output: Array[PhysicsBody2D]) -> void:
	if node is PhysicsBody2D:
		output.append(node as PhysicsBody2D)
	for child in node.get_children():
		collect_physics_bodies(child, output)

# ============================================================
# PLAYER POSITION AND VELOCITY TRACKING
# ============================================================

func update_player_motion(delta: float) -> void:
	if not player_is_valid():
		player_velocity = Vector2.ZERO
		player_acceleration = Vector2.ZERO
		has_player_sample = false
		has_player_velocity_sample = false
		return

	var safe_delta := maxf(delta, 0.0001)
	if not has_player_sample:
		previous_player_position = player.global_position
		previous_player_velocity = Vector2.ZERO
		player_velocity = Vector2.ZERO
		player_acceleration = Vector2.ZERO
		has_player_sample = true
		has_player_velocity_sample = true
		return

	var measured_velocity := (
		player.global_position - previous_player_position
	) / safe_delta
	var velocity_blend := clampf(delta * player_velocity_smoothing, 0.0, 1.0)
	var old_velocity := player_velocity
	player_velocity = player_velocity.lerp(measured_velocity, velocity_blend)

	var measured_acceleration := (
		player_velocity - old_velocity
	) / safe_delta
	var acceleration_blend := clampf(delta * target_acceleration_smoothing, 0.0, 1.0)
	player_acceleration = player_acceleration.lerp(
		measured_acceleration,
		acceleration_blend
	).limit_length(target_acceleration_limit)

	previous_player_position = player.global_position
	previous_player_velocity = player_velocity
	has_player_velocity_sample = true

# ============================================================
# PLAYER DETECTION
# Only interceptors initiate normal detection. Any ship can
# trigger the emergency proximity check.
# ============================================================

func should_enter_combat() -> bool:
	if not player_is_valid():
		return false
	detection_timer -= get_physics_process_delta_time()
	if detection_timer > 0.0:
		return emergency_proximity_check()
	detection_timer = detection_update_interval
	for i in [3, 4]:
		if not ship_is_alive(i):
			continue
		var distance := ships[i].global_position.distance_to(player.global_position)
		if distance <= detection_range:
			return true
	return emergency_proximity_check()

func emergency_proximity_check() -> bool:
	if not player_is_valid():
		return false
	var emergency_detection_distance := minimum_player_distance + 220.0
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		if ships[i].global_position.distance_to(player.global_position) <= emergency_detection_distance:
			return true
	return false

# ============================================================
# REGROUPING
# ============================================================

func begin_regroup() -> void:
	if current_state == SquadronState.REGROUP:
		return
	_set_squadron_state(SquadronState.REGROUP)
	lost_player_timer = 0.0
	has_announced_contact = false
	broadcast_communication(leader_index, "Disengage complete. Regroup and restore formation.", &"REGROUP", last_known_player_position)

func update_regroup(delta: float) -> void:
	var safe_root_position := enforce_patrol_player_clearance(global_position, global_rotation, delta)
	global_position = global_position.move_toward(safe_root_position, regroup_speed * delta)
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		var ship := ships[i]
		if ship.get_parent() == self:
			continue
		var target_position := to_global(patrol_offsets[i])
		var error := target_position - ship.global_position
		var desired_velocity := (error * regroup_response).limit_length(regroup_speed)
		var current_velocity := ship_velocities[i]
		var rate := regroup_acceleration
		if desired_velocity.length() < current_velocity.length():
			rate = formation_deceleration
		current_velocity = current_velocity.move_toward(desired_velocity, rate * delta)
		var next_position := ship.global_position + current_velocity * delta
		next_position = enforce_ship_player_distance(i, next_position, current_velocity, delta)
		current_velocity = ship_velocities[i]
		ship.global_position = next_position
		ship_velocities[i] = current_velocity
		if current_velocity.length() > 10.0:
			turn_ship_toward_angle(i, current_velocity.angle() + ship_forward_angle_offset, delta)
		var arrival_distance := ship.global_position.distance_to(target_position)
		var player_distance := INF
		if player_is_valid():
			player_distance = ship.global_position.distance_to(player.global_position)
		if arrival_distance <= regroup_arrival_distance and current_velocity.length() <= regroup_velocity_tolerance and player_distance > minimum_player_distance + patrol_player_margin:
			ship.reparent(self, true)
			ship.position = patrol_offsets[i]
			ship.rotation = 0.0
			ship_velocities[i] = Vector2.ZERO
			ship_angular_velocities[i] = 0.0
	if all_ships_regrouped():
		finish_regrouping()

func all_ships_regrouped() -> bool:
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		if ships[i].get_parent() != self:
			return false
	return true

func finish_regrouping() -> void:
	_set_squadron_state(SquadronState.PATROL)
	patrol_velocity = Vector2.ZERO
	patrol_angular_velocity = 0.0
	patrol_heading = Vector2.UP.rotated(global_rotation)
	patrol_target_heading = patrol_heading
	patrol_target_speed = rng.randf_range(patrol_min_speed, patrol_max_speed)
	patrol_direction_timer = 3.0
	lost_player_timer = 0.0
	has_last_known_player_position = false
	has_announced_lost_contact = false
	for i in range(ships.size()):
		if not ship_is_alive(i):
			continue
		ship_velocities[i] = Vector2.ZERO
		ship_angular_velocities[i] = 0.0
		ship_morale[i] = minf(1.0, ship_morale[i] + 0.25)
		ship_fear[i] = maxf(0.0, ship_fear[i] - 0.45)
		_set_ship_order(i, &"PATROL_FORMATION", ships[i].global_position)
		_update_ship_brain_metadata(i)
	enforce_player_collision_exceptions()
	refresh_radar_registration()
	broadcast_communication(leader_index, "Squadron regrouped. Resume patrol.", &"PATROL_RESUMED", global_position)
