extends Resource
class_name MilitaryInstallationDefinition

enum InstallationType {
	MOTHERSHIP_COMMAND,
	DEFENSE_STATION,
	MILITARY_OUTPOST,
	SHIPYARD,
	SUPPLY_DEPOT,
	SENSOR_INSTALLATION,
	STRATEGIC_DEFENSE
}

@export var installation_id: StringName
@export var region_id: StringName
@export var display_name: String = "Unnamed Installation"
@export var installation_type: InstallationType = InstallationType.MILITARY_OUTPOST
@export var world_position: Vector2 = Vector2.ZERO
@export var controlling_faction: StringName = &"enemy"
@export_enum("Operational", "Damaged", "Offline", "Destroyed")
var operational_status: String = "Operational"
@export_range(0, 5, 1) var military_importance: int = 1
