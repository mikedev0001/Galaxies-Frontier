
extends Node2D

signal shot_fired(world_position: Vector2)

# ============================================================
# CRIMSON FIGHTER - INDEPENDENT WEAPON SYSTEM
# Uses the shared bullet scene for both player and campaign-friendly targets.
# ============================================================

@export_group("Projectile")
@export var bullet_scene: PackedScene = preload(
	"res://Scenes/Player/bullet.tscn"
)
@export var bullet_speed: float = 1400.0
@export var bullet_damage: float = 4.0
@export var bullet_lifetime: float = 2.0

@export_group("Firing")
@export var firing_range: float = 500.0
@export var shot_interval: float = 1.0
@export var shots_per_burst: int = 4
@export var reload_duration: float = 4.0
@export var initial_delay_max: float = 1.5

@export_group("Squad Fire Control")
@export_range(0.0, 1.0, 0.01) var firing_alignment_dot_threshold: float = 0.94
@export_range(1.0, 3.0, 0.05) var combat_damage_multiplier: float = 1.2
@export_range(1.0, 2.0, 0.05) var combat_fire_rate_multiplier: float = 1.15

@export_group("Muzzles")
@export var muzzle_left_front: Marker2D
@export var muzzle_left_rear: Marker2D
@export var muzzle_right_front: Marker2D
@export var muzzle_right_rear: Marker2D

var fighter: CharacterBody2D
var player: Node2D
var squadron_controller: Node

var muzzles: Array[Marker2D] = []

var shot_index: int = 0
var shot_timer: float = 0.0
var reload_timer: float = 0.0
var initial_delay: float = 0.0
var is_reloading: bool = false

var missing_controller_reported: bool = false


func _ready() -> void:
	fighter = get_parent() as CharacterBody2D

	if muzzle_left_front == null:
		muzzle_left_front = get_node_or_null("MuzzleLeftFront") as Marker2D
	if muzzle_left_rear == null:
		muzzle_left_rear = get_node_or_null("MuzzleLeftRear") as Marker2D
	if muzzle_right_front == null:
		muzzle_right_front = get_node_or_null("MuzzleRightFront") as Marker2D
	if muzzle_right_rear == null:
		muzzle_right_rear = get_node_or_null("MuzzleRightRear") as Marker2D

	muzzles = [
		muzzle_left_front,
		muzzle_left_rear,
		muzzle_right_front,
		muzzle_right_rear
	]

	if fighter == null:
		push_error("WEAPON: Fighter parent not found.")
		set_process(false)
		return

	if bullet_scene == null:
		push_error("WEAPON: Bullet scene missing.")
		set_process(false)
		return

	for i in range(muzzles.size()):
		if muzzles[i] == null:
			push_error("WEAPON: Missing muzzle index " + str(i))

	find_player()

	initial_delay = randf_range(0.0, initial_delay_max)

func _process(delta: float) -> void:
	if not is_instance_valid(fighter):
		return

	var fire_control := _get_fire_control_data()
	var squad_controlled := bool(fire_control.get("controlled", false))
	var aim_point: Vector2
	if squad_controlled:
		if is_reloading:
			_advance_reload(delta)
			return
		if not bool(fire_control.get("authorized", false)):
			return
		var target_value: Variant = fire_control.get("target")
		if not is_instance_valid(target_value) or not (target_value is Node2D):
			return
		player = target_value
		aim_point = player.global_position
		var requested_aim_point: Variant = fire_control.get("aim_point")
		if requested_aim_point is Vector2:
			aim_point = requested_aim_point
	else:
		if not is_instance_valid(player):
			find_player()
		if not is_instance_valid(player):
			return
		aim_point = player.global_position

	var distance: float = fighter.global_position.distance_to(
		player.global_position
	)

	if distance > firing_range:
		return

	if initial_delay > 0.0:
		initial_delay -= delta
		return

	if not squad_controlled and is_reloading:
		_advance_reload(delta)
		return

	if squad_controlled and not is_aim_aligned(aim_point):
		shot_timer = minf(shot_timer, 0.1)
		return

	shot_timer -= delta

	if shot_timer <= 0.0:
		fire_next_shot(aim_point, squad_controlled)


func _advance_reload(delta: float) -> void:
	reload_timer -= delta
	if reload_timer > 0.0:
		return
	is_reloading = false
	shot_index = 0
	shot_timer = 0.0


func _get_fire_control_data() -> Dictionary:
	if fighter.has_method("get_fire_control_data"):
		var result: Variant = fighter.call("get_fire_control_data", bullet_speed)
		if result is Dictionary and not result.is_empty():
			var fire_control: Dictionary = result
			fire_control["controlled"] = true
			return fire_control

	if not fighter.has_meta("squadron_controller_group"):
		return {}
	if is_instance_valid(squadron_controller):
		var cached_data := _query_squadron_controller(squadron_controller)
		if not cached_data.is_empty():
			return cached_data
		squadron_controller = null

	var controller_group := StringName(fighter.get_meta("squadron_controller_group"))
	for candidate in get_tree().get_nodes_in_group(controller_group):
		var fire_control := _query_squadron_controller(candidate)
		if fire_control.is_empty():
			continue
		squadron_controller = candidate
		return fire_control
	if not missing_controller_reported:
		push_warning(
			"WEAPON: Squad controller could not provide fire-control data for "
			+ fighter.name
		)
		missing_controller_reported = true
	return {"controlled": true, "authorized": false}


func _query_squadron_controller(controller: Node) -> Dictionary:
	if not is_instance_valid(controller) or not controller.has_method("get_ship_fire_control_data"):
		return {}
	var result: Variant = controller.call(
		"get_ship_fire_control_data",
		fighter,
		bullet_speed
	)
	if typeof(result) != TYPE_DICTIONARY:
		return {}
	var fire_control: Dictionary = result
	if fire_control.is_empty():
		return {}
	fire_control["controlled"] = true
	return fire_control


func is_aim_aligned(aim_point: Vector2) -> bool:
	var aim_direction := aim_point - fighter.global_position
	if aim_direction.length_squared() < 0.001:
		return false
	var forward := Vector2.UP.rotated(fighter.global_rotation)
	return forward.dot(aim_direction.normalized()) >= firing_alignment_dot_threshold


func find_player() -> void:
	player = get_tree().get_first_node_in_group("player") as Node2D

	if is_instance_valid(player):
		print("WEAPON PLAYER FOUND: ", player.name)


func fire_next_shot(aim_point: Vector2, squad_controlled: bool) -> void:
	if shot_index >= shots_per_burst:
		start_reload()
		return

	if shot_index >= muzzles.size():
		push_error("WEAPON: No muzzle available.")
		start_reload()
		return

	var muzzle: Marker2D = muzzles[shot_index]

	if not is_instance_valid(muzzle):
		push_error("WEAPON: Invalid muzzle: " + str(shot_index))
		shot_timer = _get_effective_shot_interval(squad_controlled)
		shot_index += 1
		return

	var direction := muzzle.global_position.direction_to(aim_point)
	if direction.length_squared() < 0.001:
		shot_timer = 0.1
		return
	var damage := bullet_damage
	if squad_controlled:
		damage *= maxf(combat_damage_multiplier, 1.0)

	if spawn_bullet(muzzle, direction, damage):
		shot_index += 1

		if shot_index >= shots_per_burst:
			start_reload()
		else:
			shot_timer = _get_effective_shot_interval(squad_controlled)
	else:
		shot_timer = 0.25


func _get_effective_shot_interval(squad_controlled: bool) -> float:
	var rate_multiplier := (
		maxf(combat_fire_rate_multiplier, 1.0)
		if squad_controlled
		else 1.0
	)
	return maxf(shot_interval / rate_multiplier, 0.01)


func spawn_bullet(
	muzzle: Marker2D,
	direction: Vector2,
	damage: float
) -> bool:
	var bullet_instance: Node = bullet_scene.instantiate()

	if not bullet_instance is Area2D:
		bullet_instance.free()
		push_error("WEAPON: Bullet root is not Area2D.")
		return false

	var bullet: Area2D = bullet_instance as Area2D

	# Use the existing bullet's exported variables.
	bullet.set("direction", direction)
	bullet.set("speed", bullet_speed)
	bullet.set("damage", damage)
	bullet.set("lifetime", bullet_lifetime)
	bullet.set_meta("enemy_projectile", true)

	# Physics collisions are used for the player. Campaign fleet ships are
	# visual targets without physics bodies, so their projectile resolves on arrival.
	if player is CollisionObject2D:
		var player_collision: CollisionObject2D = player as CollisionObject2D
		bullet.collision_mask = player_collision.collision_layer
	elif player is Node2D and player.is_in_group("campaign_friendly_ships"):
		bullet.set("campaign_target", player)
		bullet.collision_mask = 0
		bullet.modulate = Color("#FF304F")
		bullet.add_to_group("campaign_enemy_projectiles")
	else:
		bullet.free()
		return false

	var scene: Node = get_tree().current_scene

	if scene == null:
		bullet.free()
		return false

	scene.add_child(bullet)

	bullet.global_position = muzzle.global_position
	bullet.global_rotation = direction.angle()

	# The original bullet ignores the player.
	# This additional callback handles enemy damage.
	bullet.body_entered.connect(
		_on_bullet_hit_player.bind(bullet)
	)

	shot_fired.emit(muzzle.global_position)
	return true


func _on_bullet_hit_player(body: Node2D, bullet: Area2D) -> void:
	if not is_instance_valid(bullet):
		return

	if body.is_in_group("player"):
		if body.has_method("take_damage"):
			body.call("take_damage", float(bullet.get("damage")))

		print("ENEMY BULLET HIT PLAYER")
		bullet.queue_free()


func start_reload() -> void:
	is_reloading = true
	reload_timer = reload_duration
	shot_index = 0
	shot_timer = 0.0

	print("WEAPON RELOADING: ", fighter.name)
