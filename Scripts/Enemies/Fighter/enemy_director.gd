extends Node2D

@export_group("References")
@export var enemy_scene: PackedScene
@export var player_path: NodePath

@export_group("Population")
@export var maximum_enemies: int = 2
@export var initial_spawn_delay: float = 3.0
@export var respawn_delay: float = 7.0

@export_group("Spawn Safety")
@export var minimum_spawn_distance: float = 1000.0
@export var maximum_spawn_distance: float = 2000.0
@export var minimum_enemy_separation: float = 850.0
@export var spawn_attempts: int = 20

var player: Node2D
var active_enemies: Array[Node2D] = []
var _spawn_timer: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("enemy_director")
	_rng.randomize()
	_spawn_timer = initial_spawn_delay
	if enemy_scene == null:
		push_error("ENEMY DIRECTOR: Enemy scene is not assigned.")
		set_process(false)
		return
	var region_manager := get_node_or_null("/root/RegionManager")
	if is_instance_valid(region_manager):
		var definitions: Variant = region_manager.get("region_definitions")
		if definitions is Array and not definitions.is_empty():
			set_process(false)
	_find_player()


func _process(delta: float) -> void:
	if not is_instance_valid(player):
		_find_player()
	if not is_instance_valid(player):
		return

	_remove_destroyed_enemies()
	if active_enemies.size() >= maximum_enemies:
		return

	_spawn_timer = maxf(_spawn_timer - delta, 0.0)
	if _spawn_timer > 0.0:
		return

	if _spawn_enemy():
		_spawn_timer = respawn_delay
	else:
		_spawn_timer = 2.0


func _find_player() -> void:
	if not player_path.is_empty():
		player = get_node_or_null(player_path) as Node2D
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Node2D


func _spawn_enemy() -> bool:
	var spawn_position := _get_spawn_position()
	if spawn_position == Vector2.INF:
		push_warning("ENEMY DIRECTOR: Could not find a safe spawn position.")
		return false
	return spawn_regional_enemy(spawn_position, "")


func spawn_regional_enemy(spawn_position: Vector2, region_id: String) -> bool:
	if not is_finite(spawn_position.x) or not is_finite(spawn_position.y):
		return false
	_remove_destroyed_enemies()
	if active_enemies.size() >= maximum_enemies:
		return false
	if not _is_spawn_position_clear(spawn_position):
		return false

	var instance := enemy_scene.instantiate()
	if not is_instance_valid(instance):
		push_error("ENEMY DIRECTOR: Could not instantiate the enemy scene.")
		return false
	if not instance is Node2D:
		instance.free()
		push_error("ENEMY DIRECTOR: Enemy scene root must be Node2D.")
		return false

	var enemy := instance as Node2D
	var current_scene := get_tree().current_scene
	if not is_instance_valid(current_scene):
		enemy.free()
		push_error("ENEMY DIRECTOR: Current scene is unavailable.")
		return false

	enemy.position = spawn_position
	if not region_id.is_empty():
		enemy.add_to_group("regional_enemy_units")
		enemy.set_meta("region_id", region_id)
		enemy.set_meta("faction_id", "enemy")
	current_scene.add_child(enemy)
	if enemy.has_method("set_regional_patrol_center"):
		enemy.call("set_regional_patrol_center", spawn_position)
	active_enemies.append(enemy)
	if region_id.is_empty():
		print("ENEMY DIRECTOR: Spawned independent hostile ", enemy.name)
	return true


func despawn_region_enemies(region_id: String) -> void:
	for index in range(active_enemies.size() - 1, -1, -1):
		var enemy := active_enemies[index]
		if not is_instance_valid(enemy):
			active_enemies.remove_at(index)
			continue
		if str(enemy.get_meta("region_id", "")) != region_id:
			continue
		enemy.remove_from_group("regional_enemy_units")
		active_enemies.remove_at(index)
		enemy.queue_free()


func _get_spawn_position() -> Vector2:
	for _attempt in range(spawn_attempts):
		var angle := _rng.randf_range(0.0, TAU)
		var distance := _rng.randf_range(minimum_spawn_distance, maximum_spawn_distance)
		var candidate := player.global_position + Vector2.RIGHT.rotated(angle) * distance
		if _is_spawn_position_clear(candidate):
			return candidate
	return Vector2.INF


func _is_spawn_position_clear(candidate: Vector2) -> bool:
	for enemy in active_enemies:
		if is_instance_valid(enemy) and enemy.global_position.distance_to(candidate) < minimum_enemy_separation:
			return false
	return true


func _remove_destroyed_enemies() -> void:
	for index in range(active_enemies.size() - 1, -1, -1):
		if not is_instance_valid(active_enemies[index]):
			active_enemies.remove_at(index)
