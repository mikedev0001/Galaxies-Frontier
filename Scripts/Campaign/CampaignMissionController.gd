extends Node
class_name CampaignMissionController

signal objective_changed(number: int, title: String, description: String, urgent: bool)
signal mission_one_waypoint_reached
signal mission_two_enemy_destroyed(kills: int, total: int, position: Vector2)
signal mission_two_completed
signal escape_approach_reached
signal escape_waypoint_reached

enum Phase {
	IDLE,
	MISSION_ONE,
	MISSION_ONE_COMPLETE,
	MISSION_TWO,
	MISSION_TWO_COMPLETE,
	MISSION_THREE,
	COMPLETE
}

@export_range(50.0, 2000.0, 10.0) var mission_one_arrival_radius: float = 550.0
@export_range(50.0, 2000.0, 10.0) var escape_arrival_radius: float = 650.0
@export_range(100.0, 5000.0, 10.0) var escape_approach_radius: float = 1800.0

var phase: Phase = Phase.IDLE
var player: Node2D
var objective_marker: CampaignObjectiveMarker
var mission_two_kills: int = 0
var mission_two_total: int = 5

var _counted_target_ids: Dictionary = {}
var _mission_one_completed: bool = false
var _escape_approach_emitted: bool = false
var _escape_completed: bool = false


func _process(_delta: float) -> void:
	if not is_instance_valid(player):
		return

	if phase == Phase.MISSION_ONE and is_instance_valid(objective_marker):
		if player.global_position.distance_squared_to(objective_marker.global_position) <= mission_one_arrival_radius * mission_one_arrival_radius:
			_complete_mission_one_waypoint()
	elif phase == Phase.MISSION_THREE and is_instance_valid(objective_marker):
		_update_escape_waypoint()


func begin_mission_one(player_ship: Node2D, marker: CampaignObjectiveMarker) -> bool:
	if phase != Phase.IDLE or not is_instance_valid(player_ship) or not is_instance_valid(marker):
		return false
	player = player_ship
	objective_marker = marker
	phase = Phase.MISSION_ONE
	objective_changed.emit(
		1,
		"Reach the forward waypoint",
		"Hold Shift to accelerate; hold X to boost.",
		false
	)
	return true


func begin_mission_two(targets: Array[Node]) -> bool:
	if phase != Phase.MISSION_ONE_COMPLETE or targets.size() != mission_two_total:
		push_error("CAMPAIGN MISSION: Mission Two requires exactly five designated targets.")
		return false

	for target: Node in targets:
		if not is_instance_valid(target) or not target is Node2D or not target.has_signal("health_changed"):
			push_error("CAMPAIGN MISSION: Every target must be a valid Node2D with health_changed.")
			return false

	var connected_callbacks: Array[Dictionary] = []
	for target: Node in targets:
		var callback: Callable = Callable(self, "_on_target_health_changed").bind(target)
		if target.is_connected("health_changed", callback):
			continue
		var error: Error = target.connect("health_changed", callback)
		if error != OK:
			for connection: Dictionary in connected_callbacks:
				(connection["target"] as Node).disconnect(
					"health_changed",
					connection["callback"] as Callable
				)
			push_error("CAMPAIGN MISSION: Could not track a designated fighter (error %d)." % error)
			return false
		connected_callbacks.append({"target": target, "callback": callback})

	phase = Phase.MISSION_TWO
	mission_two_kills = 0
	_counted_target_ids.clear()
	objective_marker = null
	objective_changed.emit(2, "Clear the Varkon fighters", "Destroy designated hostiles: 0/5", false)
	return true


func begin_mission_three(player_ship: Node2D, marker: CampaignObjectiveMarker) -> bool:
	if (
		phase != Phase.MISSION_TWO_COMPLETE
		or not is_instance_valid(player_ship)
		or not is_instance_valid(marker)
	):
		return false
	player = player_ship
	objective_marker = marker
	phase = Phase.MISSION_THREE
	_escape_approach_emitted = false
	_escape_completed = false
	objective_changed.emit(
		3,
		"Escape through the wormhole",
		"Enter the extraction wormhole. Boost and evade the fighters pursuing you.",
		true
	)
	return true


func clear_objective() -> void:
	if is_instance_valid(objective_marker):
		objective_marker.queue_free()
	objective_marker = null


func get_objective_distance() -> float:
	if not is_instance_valid(player) or not is_instance_valid(objective_marker):
		return INF
	return player.global_position.distance_to(objective_marker.global_position)


func _complete_mission_one_waypoint() -> void:
	if _mission_one_completed or phase != Phase.MISSION_ONE:
		return
	_mission_one_completed = true
	phase = Phase.MISSION_ONE_COMPLETE
	mission_one_waypoint_reached.emit()


func _on_target_health_changed(
	_health: float,
	_maximum_health: float,
	_armor: float,
	_maximum_armor: float,
	target: Node
) -> void:
	if phase != Phase.MISSION_TWO or not is_instance_valid(target):
		return
	if not bool(target.get("is_destroyed")):
		return

	var target_id: int = target.get_instance_id()
	if _counted_target_ids.has(target_id):
		return
	_counted_target_ids[target_id] = true
	mission_two_kills += 1
	var destroyed_position: Vector2 = (target as Node2D).global_position
	mission_two_enemy_destroyed.emit(mission_two_kills, mission_two_total, destroyed_position)
	objective_changed.emit(
		2,
		"Clear the Varkon fighters",
		"Destroy designated hostiles: %d/5" % mission_two_kills,
		false
	)

	if mission_two_kills == mission_two_total:
		phase = Phase.MISSION_TWO_COMPLETE
		mission_two_completed.emit()


func _update_escape_waypoint() -> void:
	var distance: float = get_objective_distance()
	if distance <= escape_approach_radius and not _escape_approach_emitted:
		_escape_approach_emitted = true
		escape_approach_reached.emit()
	if distance <= escape_arrival_radius and not _escape_completed:
		_escape_completed = true
		phase = Phase.COMPLETE
		escape_waypoint_reached.emit()
