extends CharacterBody2D

signal health_changed(health: float, maximum_health: float, armor: float, maximum_armor: float)
signal state_changed(previous_state: int, new_state: int)

enum State {
	PATROL,
	APPROACH,
	ATTACK_RUN,
	BREAK_AWAY,
	EVADE,
	SEARCH
}

enum CombatStyle {
	RANDOM,
	HUNTER,
	SKIRMISHER,
	BRUISER
}

@export_group("Durability")
@export var maximum_health: float = 170.0
@export var maximum_armor: float = 90.0

@export_group("Flight")
@export var maximum_speed: float = 390.0
@export var acceleration: float = 230.0
@export var rotation_speed: float = 2.8
@export var preferred_distance: float = 570.0
@export var minimum_distance: float = 330.0
@export var separation_radius: float = 300.0
@export var separation_strength: float = 360.0

@export_group("Awareness")
@export var detection_range: float = 2400.0
@export var tracking_range: float = 3600.0
@export var search_duration: float = 6.0
@export var decision_interval: float = 0.25

@export_group("Combat")
@export var combat_style: CombatStyle = CombatStyle.RANDOM
@export var attack_run_distance: float = 1150.0
@export var attack_run_duration: float = 2.2
@export var break_away_duration: float = 1.5
@export var break_away_distance: float = 1050.0
@export var evade_duration: float = 1.3
@export var evade_cooldown: float = 3.5
@export var projectile_speed: float = 1400.0
@export var firing_range: float = 900.0
@export var maximum_aim_lead: float = 1.6

var current_state: State = State.PATROL
var current_health: float = 0.0
var current_armor: float = 0.0
var is_destroyed: bool = false

var target: Node2D
var last_known_target_position: Vector2 = Vector2.ZERO
var has_last_known_target_position: bool = false

var _style: int = CombatStyle.HUNTER
var _preferred_distance: float = 570.0
var _state_timer: float = 0.0
var _scan_timer: float = 0.0
var _search_timer: float = 0.0
var _evade_cooldown_timer: float = 0.0
var _patrol_timer: float = 0.0
var _patrol_center: Vector2 = Vector2.ZERO
var _patrol_goal: Vector2 = Vector2.ZERO
var _attack_direction: Vector2 = Vector2.UP
var _maneuver_side: float = 1.0
var _campaign_targeting_enabled: bool = false
var _campaign_player_priority: bool = false
var _engine_flame: Polygon2D
var _engine_core: Polygon2D
var _engine_effect_time: float = 0.0
var _scripted_engine_thrust: float = -1.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	current_health = maximum_health
	current_armor = maximum_armor
	_patrol_center = global_position
	_rng.randomize()
	_engine_flame = get_node_or_null("EngineFlame") as Polygon2D
	_engine_core = get_node_or_null("EngineCore") as Polygon2D

	add_to_group("enemy_ships")
	_choose_combat_style()
	_choose_patrol_goal()


func _physics_process(delta: float) -> void:
	if is_destroyed:
		return

	_scan_timer -= delta
	_state_timer = maxf(_state_timer - delta, 0.0)
	_evade_cooldown_timer = maxf(_evade_cooldown_timer - delta, 0.0)
	if not is_instance_valid(target):
		_search_timer = maxf(_search_timer - delta, 0.0)
	_update_targeting()
	_update_decisions()

	var movement_goal := _get_movement_goal(delta)
	_steer_toward(movement_goal, delta)
	_face_combat_target(delta)
	move_and_slide()


func _process(delta: float) -> void:
	var thrust_speed: float = (
		_scripted_engine_thrust
		if _scripted_engine_thrust >= 0.0
		else velocity.length()
	)
	_update_engine_effects(delta, thrust_speed)


func take_damage(amount: float) -> void:
	if is_destroyed or amount <= 0.0:
		return

	var remaining_damage := amount
	var absorbed_damage := minf(current_armor, remaining_damage)
	current_armor -= absorbed_damage
	remaining_damage -= absorbed_damage
	current_health = maxf(current_health - remaining_damage, 0.0)
	health_changed.emit(current_health, maximum_health, current_armor, maximum_armor)

	if is_instance_valid(target) and _evade_cooldown_timer <= 0.0:
		_start_evasion()

	if current_health <= 0.0:
		destroy()


func destroy() -> void:
	if is_destroyed:
		return
	is_destroyed = true
	current_health = 0.0
	remove_from_group("enemy_ships")
	health_changed.emit(current_health, maximum_health, current_armor, maximum_armor)
	set_physics_process(false)
	set_process(false)
	queue_free()


func set_target(new_target: Node2D) -> void:
	if not is_instance_valid(new_target):
		return
	var valid_player_target: bool = new_target.is_in_group("player")
	var valid_campaign_target: bool = (
		_campaign_targeting_enabled
		and new_target.is_in_group("campaign_friendly_ships")
	)
	if not valid_player_target and not valid_campaign_target:
		return
	if target == new_target:
		return
	target = new_target
	last_known_target_position = target.global_position
	has_last_known_target_position = true
	_search_timer = search_duration
	if valid_player_target and target is PhysicsBody2D:
		add_collision_exception_with(target as PhysicsBody2D)
	_set_state(State.APPROACH)
	var region_id := str(get_meta("region_id", ""))
	var region_manager := get_node_or_null("/root/RegionManager")
	if valid_player_target and not region_id.is_empty() and is_instance_valid(region_manager):
		region_manager.call("report_hostile_contact", region_id, new_target)


func set_campaign_targeting_enabled(enabled: bool) -> void:
	_campaign_targeting_enabled = enabled
	_campaign_player_priority = false
	target = null
	_scan_timer = 0.0


func set_campaign_player_priority(enabled: bool) -> void:
	_campaign_player_priority = enabled
	target = null
	_scan_timer = 0.0


func set_regional_patrol_center(center: Vector2) -> void:
	_patrol_center = center
	_choose_patrol_goal()


func get_fire_control_data(bullet_speed: float) -> Dictionary:
	var authorized := (
		is_instance_valid(target)
		and current_state == State.ATTACK_RUN
		and global_position.distance_to(target.global_position) <= firing_range
	)
	var aim_point := (
		_calculate_intercept_point(target, bullet_speed)
		if is_instance_valid(target)
		else last_known_target_position
	)
	return {
		"controlled": true,
		"authorized": authorized,
		"target": target,
		"aim_point": aim_point
	}


func _choose_combat_style() -> void:
	_style = combat_style
	if _style == CombatStyle.RANDOM:
		_style = _rng.randi_range(CombatStyle.HUNTER, CombatStyle.BRUISER)

	match _style:
		CombatStyle.HUNTER:
			_preferred_distance = preferred_distance * 0.82
			maximum_speed *= 1.08
		CombatStyle.SKIRMISHER:
			_preferred_distance = preferred_distance * 1.25
			maximum_speed *= 0.96
			_maneuver_side = -1.0 if _rng.randf() < 0.5 else 1.0
		CombatStyle.BRUISER:
			_preferred_distance = preferred_distance * 0.68
			maximum_speed *= 0.9
			maximum_armor *= 1.35
			current_armor = maximum_armor


func _update_targeting() -> void:
	if is_instance_valid(target) and not target.is_queued_for_deletion():
		var distance := global_position.distance_to(target.global_position)
		if distance <= tracking_range:
			last_known_target_position = target.global_position
			has_last_known_target_position = true
			_search_timer = search_duration
			return
		last_known_target_position = target.global_position
		target = null
		_search_timer = search_duration
		_set_state(State.SEARCH)
	elif target != null:
		target = null
		_search_timer = search_duration
		_set_state(State.SEARCH)

	if _scan_timer > 0.0:
		return
	_scan_timer = maxf(decision_interval, 0.05)

	var groups_to_scan: Array[StringName] = [&"player"]
	if _campaign_targeting_enabled and not _campaign_player_priority:
		groups_to_scan.insert(0, &"campaign_friendly_ships")

	for group_name: StringName in groups_to_scan:
		var closest_target: Node2D
		var closest_distance_squared: float = detection_range * detection_range
		for candidate: Node in get_tree().get_nodes_in_group(group_name):
			if not candidate is Node2D or candidate.is_queued_for_deletion():
				continue
			var candidate_ship: Node2D = candidate as Node2D
			var distance_squared: float = global_position.distance_squared_to(candidate_ship.global_position)
			if distance_squared <= closest_distance_squared:
				closest_distance_squared = distance_squared
				closest_target = candidate_ship
		if is_instance_valid(closest_target):
			set_target(closest_target)
			return


func _update_decisions() -> void:
	if not is_instance_valid(target):
		if current_state != State.PATROL and current_state != State.SEARCH:
			_set_state(State.SEARCH)
		if current_state == State.SEARCH:
			if _search_timer <= 0.0:
				_patrol_center = global_position
				_choose_patrol_goal()
				_set_state(State.PATROL)
		return

	var distance := global_position.distance_to(target.global_position)
	match current_state:
		State.PATROL, State.SEARCH:
			_set_state(State.APPROACH)
		State.APPROACH:
			if distance < minimum_distance:
				_start_break_away()
			elif distance <= attack_run_distance:
				_start_attack_run()
		State.ATTACK_RUN:
			if distance < minimum_distance or _state_timer <= 0.0:
				_start_break_away()
		State.BREAK_AWAY:
			if _state_timer <= 0.0:
				_set_state(State.APPROACH)
		State.EVADE:
			if _state_timer <= 0.0:
				_set_state(State.APPROACH)


func _get_movement_goal(delta: float) -> Vector2:
	if not is_instance_valid(target):
		if current_state == State.SEARCH and has_last_known_target_position:
			var search_elapsed := search_duration - _search_timer
			var search_angle := search_elapsed * 0.9 * _maneuver_side
			return last_known_target_position + Vector2.RIGHT.rotated(search_angle) * 180.0
		_patrol_timer -= delta
		if _patrol_timer <= 0.0 or global_position.distance_to(_patrol_goal) < 120.0:
			_choose_patrol_goal()
		return _patrol_goal

	var target_position := target.global_position
	var direction_to_target := global_position.direction_to(target_position)
	var lateral := direction_to_target.orthogonal() * _maneuver_side

	match current_state:
		State.ATTACK_RUN:
			return target_position + _attack_direction * 500.0
		State.BREAK_AWAY:
			return target_position - _attack_direction * break_away_distance + lateral * 420.0
		State.EVADE:
			return target_position - direction_to_target * break_away_distance + lateral * 600.0
		_:
			return target_position - direction_to_target * _preferred_distance + lateral * _get_flank_offset()


func _steer_toward(goal: Vector2, delta: float) -> void:
	var region_id := str(get_meta("region_id", ""))
	if not region_id.is_empty():
		var region_manager := get_node_or_null("/root/RegionManager")
		if is_instance_valid(region_manager) and region_manager.has_method("constrain_to_region"):
			goal = region_manager.call("constrain_to_region", region_id, goal)
	var offset := goal - global_position
	if offset.length_squared() < 1.0:
		velocity = velocity.move_toward(Vector2.ZERO, acceleration * delta)
		return

	var desired_speed := maximum_speed * clampf(offset.length() / 460.0, 0.22, 1.0)
	var desired_velocity := offset.normalized() * desired_speed
	var separation_force := _get_separation_force()
	desired_velocity += separation_force.limit_length(separation_strength)
	velocity = velocity.move_toward(desired_velocity.limit_length(maximum_speed), acceleration * delta)


func _get_separation_force() -> Vector2:
	var force := Vector2.ZERO
	for other in get_tree().get_nodes_in_group("enemy_ships"):
		if other == self or not other is Node2D:
			continue
		var separation := global_position - (other as Node2D).global_position
		var distance := separation.length()
		if distance > 0.0 and distance < separation_radius:
			force += separation.normalized() * (1.0 - distance / separation_radius)
	return force.normalized()


func _face_combat_target(delta: float) -> void:
	var direction: Vector2
	if current_state == State.ATTACK_RUN and is_instance_valid(target):
		var intercept_point: Vector2 = _calculate_intercept_point(target, projectile_speed)
		direction = global_position.direction_to(intercept_point)
	else:
		direction = velocity.normalized()
		if direction.length_squared() < 0.001 and is_instance_valid(target):
			direction = global_position.direction_to(target.global_position)
	if direction.length_squared() < 0.001:
		return
	var target_angle := direction.angle() + PI * 0.5
	rotation = rotate_toward(rotation, target_angle, rotation_speed * delta)


func set_scripted_engine_thrust(speed: float) -> void:
	_scripted_engine_thrust = maxf(speed, 0.0)


func clear_scripted_engine_thrust() -> void:
	_scripted_engine_thrust = -1.0


func _update_engine_effects(delta: float, requested_speed: float = -1.0) -> void:
	if not is_instance_valid(_engine_flame) or not is_instance_valid(_engine_core):
		return

	_engine_effect_time += delta
	var thrust_speed: float = requested_speed
	if thrust_speed < 0.0:
		thrust_speed = (
			_scripted_engine_thrust
			if _scripted_engine_thrust >= 0.0
			else velocity.length()
		)
	var thrust: float = clampf(thrust_speed / maxf(maximum_speed, 1.0), 0.0, 1.0)
	_engine_flame.visible = thrust > 0.03
	_engine_core.visible = thrust > 0.03
	if thrust <= 0.03:
		return

	var pulse: float = 0.72 + 0.28 * sin(_engine_effect_time * 19.0)
	_engine_flame.scale.y = lerpf(0.35, 1.0, pulse * thrust)
	_engine_flame.modulate.a = 0.45 + 0.55 * thrust
	_engine_core.scale.y = 0.65 + 0.35 * pulse


func _start_attack_run() -> void:
	if not is_instance_valid(target):
		return
	_attack_direction = global_position.direction_to(target.global_position)
	if _attack_direction.length_squared() < 0.001:
		_attack_direction = Vector2.UP.rotated(global_rotation)
	_state_timer = attack_run_duration * _get_attack_duration_multiplier()
	_set_state(State.ATTACK_RUN)


func _start_break_away() -> void:
	if is_instance_valid(target):
		_attack_direction = global_position.direction_to(target.global_position)
	_state_timer = break_away_duration
	_set_state(State.BREAK_AWAY)


func _start_evasion() -> void:
	_state_timer = evade_duration
	_evade_cooldown_timer = evade_cooldown
	_maneuver_side *= -1.0 if _rng.randf() < 0.5 else 1.0
	_set_state(State.EVADE)


func _choose_patrol_goal() -> void:
	_patrol_timer = _rng.randf_range(3.0, 6.0)
	_patrol_goal = _patrol_center + Vector2.RIGHT.rotated(_rng.randf_range(0.0, TAU)) * _rng.randf_range(250.0, 620.0)


func _set_state(new_state: State) -> void:
	if current_state == new_state:
		return
	var previous_state := current_state
	current_state = new_state
	state_changed.emit(previous_state, current_state)


func _get_flank_offset() -> float:
	match _style:
		CombatStyle.SKIRMISHER:
			return 390.0
		CombatStyle.BRUISER:
			return 80.0
		_:
			return 210.0


func _get_attack_duration_multiplier() -> float:
	if _style == CombatStyle.SKIRMISHER:
		return 0.8
	if _style == CombatStyle.BRUISER:
		return 1.2
	return 1.0


func _calculate_intercept_point(target_node: Node2D, bullet_speed: float) -> Vector2:
	if not is_instance_valid(target_node):
		return last_known_target_position

	var target_velocity := Vector2.ZERO
	if target_node is CharacterBody2D:
		target_velocity = (target_node as CharacterBody2D).velocity

	var relative_position := target_node.global_position - global_position
	var speed := maxf(bullet_speed, 1.0)
	var a := target_velocity.length_squared() - speed * speed
	var b := 2.0 * relative_position.dot(target_velocity)
	var c := relative_position.length_squared()
	var intercept_time := -1.0

	if absf(a) < 0.001:
		if absf(b) > 0.001:
			intercept_time = -c / b
	elif b * b - 4.0 * a * c >= 0.0:
		var root := sqrt(b * b - 4.0 * a * c)
		var first_time := (-b - root) / (2.0 * a)
		var second_time := (-b + root) / (2.0 * a)
		if first_time > 0.0:
			intercept_time = first_time
		if second_time > 0.0 and (intercept_time <= 0.0 or second_time < intercept_time):
			intercept_time = second_time

	if intercept_time <= 0.0:
		intercept_time = relative_position.length() / speed
	intercept_time = minf(intercept_time, maximum_aim_lead)
	return target_node.global_position + target_velocity * intercept_time
