
extends Node2D

# GALACTIC FRONTIER - MOTHERSHIP ORBITAL DEFENSE

enum FacingMode {
	ORBIT_TANGENT,
	TOWARD_MOTHERSHIP,
	AWAY_FROM_MOTHERSHIP
}

@export_group("Interceptor Loading")
@export_dir var interceptions_folder: String = "res://Scenes/Enemies/Interceptors"
@export_range(1, 30) var ship_count: int = 4
@export var enabled: bool = true

@export_group("Orbital Configuration")
@export var orbit_radius: float = 900.0
@export_range(0.05, 2.0, 0.05) var orbit_speed: float = 0.85
@export_range(0.0, 0.3, 0.01) var orbit_speed_variation: float = 0.08
@export var starting_angle: float = 0.0
@export var clockwise: bool = false

@export_group("Ship Orientation")
@export var facing_mode: FacingMode = FacingMode.ORBIT_TANGENT
# Adjust for interceptor sprites whose nose does not point upward.
@export var facing_offset_degrees: float = 0.0

var available_scenes: Array[PackedScene] = []
var orbiting_ships: Array[Node2D] = []
var ship_orbit_angles: Array[float] = []
var ship_orbit_speeds: Array[float] = []

var current_angle: float = 0.0
var _elapsed_time: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	current_angle = starting_angle
	_rng.randomize()
	if not enabled:
		set_process(false)
		return

	load_interception_scenes()
	spawn_interception_ships()


func _process(delta: float) -> void:
	_elapsed_time += delta
	var direction: float = -1.0 if clockwise else 1.0

	current_angle = wrapf(
		current_angle + orbit_speed * direction * delta,
		0.0,
		TAU
	)

	for ship_index: int in range(ship_orbit_angles.size()):
		ship_orbit_angles[ship_index] = wrapf(
			ship_orbit_angles[ship_index]
			+ ship_orbit_speeds[ship_index] * direction * delta,
			0.0,
			TAU
		)

	update_orbits()


func load_interception_scenes() -> void:
	available_scenes.clear()

	var directory: DirAccess = DirAccess.open(interceptions_folder)

	if directory == null:
		push_error(
			"Could not open interception folder: " +
			interceptions_folder
		)
		return

	directory.list_dir_begin()

	var file_name: String = directory.get_next()

	while file_name != "":
		if not directory.current_is_dir():
			if file_name.ends_with(".tscn"):
				var scene_path: String = interceptions_folder.path_join(file_name)
				var resource: Resource = load(scene_path)

				if resource is PackedScene:
					available_scenes.append(resource as PackedScene)

		file_name = directory.get_next()

	directory.list_dir_end()

	print(
		"ORBITAL DEFENSE: Loaded ",
		available_scenes.size(),
		" interceptor types."
	)


func spawn_interception_ships() -> void:
	if available_scenes.is_empty():
		push_error("ORBITAL DEFENSE: No interceptor scenes found.")
		return

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.randomize()

	for i: int in range(ship_count):
		var scene_index: int = rng.randi_range(
			0,
			available_scenes.size() - 1
		)

		var instance: Node = available_scenes[scene_index].instantiate()

		if not instance is Node2D:
			push_error("Interceptor scene root must inherit Node2D.")
			instance.queue_free()
			continue

		var ship: Node2D = instance as Node2D
		if not ship.has_method("set_orbital_formation_controlled"):
			push_error("Interceptor scene must support orbital formation control.")
			ship.free()
			continue

		var mothership := get_parent()
		var region_id := str(mothership.get("region_id"))
		if not region_id.is_empty() and StringName(mothership.get("faction_id")) == &"enemy":
			ship.add_to_group("regional_enemy_units")
			ship.set_meta("region_id", region_id)
			ship.set_meta("faction_id", "enemy")

		add_child(ship)
		ship.call("set_orbital_formation_controlled", true)
		orbiting_ships.append(ship)
		ship_orbit_angles.append(
			wrapf(
				starting_angle + TAU * float(i) / float(ship_count),
				0.0,
				TAU
			)
		)
		ship_orbit_speeds.append(
			orbit_speed * _rng.randf_range(
				1.0 - orbit_speed_variation,
				1.0 + orbit_speed_variation
			)
		)

	update_orbits()


func update_orbits() -> void:
	for i: int in range(orbiting_ships.size()):
		var ship: Node2D = orbiting_ships[i]

		if not is_instance_valid(ship):
			continue

		if i >= ship_orbit_angles.size():
			continue

		var angle: float = ship_orbit_angles[i]

		var orbital_direction: Vector2 = Vector2.RIGHT.rotated(angle)
		ship.position = orbital_direction * orbit_radius
		var travel_direction: Vector2 = (
			orbital_direction.orthogonal() * (-1.0 if clockwise else 1.0)
		)
		var facing_direction := _get_facing_direction(
			orbital_direction,
			travel_direction
		)
		var local_forward: Vector2 = Vector2.UP
		var ship_sprite: Sprite2D = ship.get_node_or_null("ShipSprite") as Sprite2D
		if is_instance_valid(ship_sprite):
			if ship_sprite.flip_v:
				local_forward = Vector2.DOWN
			local_forward = local_forward.rotated(ship_sprite.rotation)
		ship.rotation = facing_direction.angle() - local_forward.angle()
		ship.rotation += deg_to_rad(facing_offset_degrees)

		var engine_flame: Polygon2D = ship.get_node_or_null("EngineFlame") as Polygon2D
		if is_instance_valid(engine_flame):
			var pulse: float = 0.8 + 0.2 * sin(_elapsed_time * 15.0 + float(i) * 1.7)
			engine_flame.scale.y = pulse


func _get_facing_direction(
	orbital_direction: Vector2,
	travel_direction: Vector2
) -> Vector2:
	match facing_mode:
		FacingMode.TOWARD_MOTHERSHIP:
			return -orbital_direction
		FacingMode.AWAY_FROM_MOTHERSHIP:
			return orbital_direction
		_:
			return travel_direction
