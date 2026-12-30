extends Node2D

signal mothership_destroyed(region_id: String, faction_id: StringName, is_region_command_ship: bool)
signal mothership_status_changed(
	region_id: String,
	current_health: float,
	maximum_health: float,
	current_armor: float,
	maximum_armor: float
)

# GALACTIC FRONTIER - ENEMY MOTHERSHIP

@export_group("Identity")
@export var mothership_name: String = "Unknown Carrier"
@export var faction_name: String = "Hostile"
@export var faction_id: StringName = &"enemy"
@export var region_id: String = ""
@export var is_region_command_ship: bool = false
@export var regional_reinforcement_enabled: bool = true

@export_group("Physical Properties")
@export var maximum_health: float = 10000.0
@export var maximum_armor: float = 5000.0

@export_group("Status")
@export var is_stationary: bool = true

var current_health: float = 0.0
var current_armor: float = 0.0

var is_destroyed: bool = false
var is_alerted: bool = false
var _facing_target: Node2D
var _scripted_flight_speed: float = 0.0
var _engine_effect_time: float = 0.0
var _engine_flames: Array[Polygon2D] = []

@onready var ship_sprite: Sprite2D = $ShipSprite
@onready var collision_shape: CollisionShape2D = $CollisionShape2D
@onready var orbital_formation: Node2D = $OrbitalFormation
@onready var fighter_hangar: Node2D = $FighterHangar


func _ready() -> void:
	current_health = maximum_health
	current_armor = maximum_armor
	for flame_name: String in [
		"EngineFlameUpper",
		"EngineFlameLower",
		"EngineCoreUpper",
		"EngineCoreLower"
	]:
		var flame: Polygon2D = get_node_or_null(flame_name) as Polygon2D
		if is_instance_valid(flame):
			_engine_flames.append(flame)

	add_to_group("enemy_motherships")
	if is_region_command_ship:
		add_to_group("regional_enemy_units")
		set_meta("region_id", region_id)
		var region_manager := get_node_or_null("/root/RegionManager")
		if is_instance_valid(region_manager) and region_manager.has_method("register_mothership"):
			region_manager.call("register_mothership", self)

	print("MOTHERSHIP INITIALIZED: ", mothership_name)
	print("Faction: ", faction_name)
	print("Health: ", current_health)
	print("Armor: ", current_armor)
	if is_region_command_ship:
		print("[REGION] Regional command ship deployed: ", region_id)


func _physics_process(delta: float) -> void:
	if is_destroyed:
		return
	if not is_instance_valid(_facing_target) or _facing_target.is_queued_for_deletion():
		return

	var direction: Vector2 = global_position.direction_to(_facing_target.global_position)
	if direction.length_squared() <= 0.001:
		return
	var desired_rotation: float = direction.angle() - PI
	global_rotation = rotate_toward(global_rotation, desired_rotation, 1.5 * delta)


func _process(delta: float) -> void:
	if _engine_flames.is_empty():
		return
	if _scripted_flight_speed <= 1.0:
		for flame: Polygon2D in _engine_flames:
			flame.visible = false
		return

	_engine_effect_time += delta
	var thrust: float = clampf(_scripted_flight_speed / 1200.0, 0.25, 1.0)
	var pulse: float = 0.82 + 0.18 * sin(_engine_effect_time * 13.0)
	for flame_index: int in range(_engine_flames.size()):
		var flame: Polygon2D = _engine_flames[flame_index]
		flame.visible = true
		flame.scale.x = lerpf(0.55, 1.0, pulse * thrust)
		flame.modulate.a = 0.5 + 0.5 * thrust


func set_facing_target(target: Node2D) -> void:
	_facing_target = target


func set_scripted_flight_speed(speed: float) -> void:
	_scripted_flight_speed = maxf(speed, 0.0)


func take_damage(damage: float) -> void:
	if is_destroyed or damage <= 0.0:
		return

	var remaining_damage: float = damage

	# Armor absorbs damage first.
	if current_armor > 0.0:
		var absorbed: float = minf(current_armor, remaining_damage)
		current_armor -= absorbed
		remaining_damage -= absorbed

	# Remaining damage affects hull.
	if remaining_damage > 0.0:
		current_health -= remaining_damage

	current_health = maxf(current_health, 0.0)

	print(
		"MOTHERSHIP HIT | ",
		mothership_name,
		" | Hull: ",
		current_health,
		" | Armor: ",
		current_armor
	)

	if current_health <= 0.0:
		destroy_mothership()
	else:
		mothership_status_changed.emit(
			region_id,
			current_health,
			maximum_health,
			current_armor,
			maximum_armor
		)


func destroy_mothership() -> void:
	if is_destroyed:
		return

	is_destroyed = true

	print("MOTHERSHIP DESTROYED: ", mothership_name)
	mothership_status_changed.emit(
		region_id,
		0.0,
		maximum_health,
		current_armor,
		maximum_armor
	)

	# Stop the orbital formation and hangar systems.
	orbital_formation.process_mode = Node.PROCESS_MODE_DISABLED
	fighter_hangar.process_mode = Node.PROCESS_MODE_DISABLED

	# Disable its collision shape.
	if collision_shape != null:
		collision_shape.set_deferred("disabled", true)

	# Hide the mothership.
	ship_sprite.visible = false
	remove_from_group("enemy_motherships")
	remove_from_group("regional_enemy_units")
	mothership_destroyed.emit(region_id, faction_id, is_region_command_ship)


func despawn_without_destruction() -> void:
	var region_manager := get_node_or_null("/root/RegionManager")
	if is_instance_valid(region_manager) and region_manager.has_method("unregister_mothership"):
		region_manager.call("unregister_mothership", self)
	queue_free()


func get_health_percentage() -> float:
	if maximum_health <= 0.0:
		return 0.0

	return current_health / maximum_health * 100.0


func get_armor_percentage() -> float:
	if maximum_armor <= 0.0:
		return 0.0

	return current_armor / maximum_armor * 100.0
