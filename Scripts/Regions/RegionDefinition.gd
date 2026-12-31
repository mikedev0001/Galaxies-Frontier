extends Resource
class_name RegionDefinition

@export_group("Identity")
@export var region_id: StringName
@export var region_name: String = "Unnamed Region"
@export var faction_id: StringName = &"enemy"

@export_group("Position and Boundary")
@export var anchor_planet_id: String = ""
@export var center_offset: Vector2 = Vector2.ZERO
@export var mothership_position_offset: Vector2 = Vector2(1400.0, 900.0)
@export var secondary_anchor_planet_ids: PackedStringArray = PackedStringArray()
@export var secondary_anchor_offsets: PackedVector2Array = PackedVector2Array()
@export_range(-10000.0, 10000.0, 100.0) var territorial_influence: float = 0.0
@export_range(1000.0, 50000.0, 100.0) var territory_expansion: float = 12000.0
@export_range(0.0, 12000.0, 100.0) var corridor_width: float = 0.0
@export_range(0.0, 5000.0, 50.0) var boundary_roughness: float = 1100.0
@export var territory_seed: int = 0
@export_range(0, 5, 1) var strategic_importance: int = 0
@export var boundary_offsets: PackedVector2Array = PackedVector2Array()
@export var allow_overlap: bool = false

@export_group("Military Installations")
@export var military_installations: Array[MilitaryInstallationDefinition] = []

@export_group("Command Ship")
@export var mothership_scene: PackedScene
@export_range(0, 30, 1) var escort_size: int = 7
@export_enum("Along orbit path", "Toward mothership", "Away from mothership")
var escort_facing_mode: int = 0
@export var reinforcement_enabled: bool = true

@export_group("Garrison")
@export_range(0, 60, 1) var initial_virtual_garrison: int = 12
@export_range(0, 30, 1) var initial_patrol_group_size: int = 3
@export_range(0, 10, 1) var initial_patrol_group_count: int = 2


func get_world_boundary(anchor_position: Vector2) -> PackedVector2Array:
	var world_points := PackedVector2Array()
	for offset in boundary_offsets:
		world_points.append(anchor_position + offset)
	return world_points


func get_radius() -> float:
	return territory_expansion + maxf(territorial_influence, 0.0) + corridor_width


func has_valid_boundary() -> bool:
	if region_id.is_empty() or anchor_planet_id.strip_edges().is_empty():
		return false
	if territory_expansion <= 0.0:
		return false
	return secondary_anchor_planet_ids.size() <= 32 \
		and secondary_anchor_offsets.size() <= 32
