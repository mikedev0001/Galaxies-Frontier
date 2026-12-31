extends Node

signal territories_changed
signal territory_captured(region_id: String, previous_owner: String, new_owner: String)
signal territory_expansion_requested(region_id: String, requested_influence: float)

const TerritoryGeometryGenerator = preload("res://Scripts/Regions/TerritoryGeometryGenerator.gd")
const REGION_SAVE_VERSION: int = 1
const ENEMY_FACTION_ID: StringName = &"enemy"
const PLAYER_FACTION_ID: StringName = &"player"
const REGIONAL_UNIT_GROUP: StringName = &"regional_enemy_units"

@export_group("Region Configuration")
@export var region_definitions: Array[RegionDefinition] = []
@export_range(1, 10, 1) var maximum_active_regions: int = 2
@export_range(0.0, 30000.0, 100.0) var activation_margin: float = 3600.0

@export_group("Territory Geometry")
@export var territory_generation_seed: int = 6419
@export_range(50.0, 2000.0, 10.0) var territory_cell_size: float = 120.0
@export_range(10000, 500000, 10000) var territory_maximum_samples: int = 300000
@export_range(0.0, 15000.0, 100.0) var territory_map_margin: float = 2400.0
@export_range(0.0, 5000.0, 50.0) var neutral_border_width: float = 650.0
@export_range(0.0, 10000.0, 100.0) var large_domain_warp_strength: float = 2200.0
@export_range(0.0, 5000.0, 100.0) var medium_domain_warp_strength: float = 650.0

@export_group("Active Ship Budget")
@export_range(1, 120, 1) var maximum_active_ships_galaxy: int = 36
@export_range(1, 40, 1) var maximum_active_ships_region: int = 18

@export_group("Regional Defense")
@export_range(0.0, 600.0, 1.0) var reinforcement_interval: float = 45.0
@export_range(1, 12, 1) var reinforcement_group_size: int = 3
@export_range(0.5, 3.0, 0.1) var regional_intelligence_update_interval: float = 1.5
@export_range(500.0, 5000.0, 100.0) var regional_activity_cell_size: float = 2200.0
@export_range(100.0, 10000.0, 100.0) var minimum_spawn_distance: float = 900.0
@export_range(100.0, 20000.0, 100.0) var maximum_spawn_distance: float = 7000.0
@export_range(100.0, 20000.0, 100.0) var enemy_response_radius: float = 4200.0
@export_range(0.0, 50000.0, 100.0) var regional_communication_range: float = 9000.0
@export_range(10.0, 900.0, 10.0) var regional_alert_duration: float = 120.0
@export_range(0.1, 1.0, 0.05) var alerted_reinforcement_interval_multiplier: float = 0.65
@export_range(0, 5, 1) var alerted_extra_patrol_groups: int = 1

@export_group("Expansion Extension")
@export var territory_expansion_extension_enabled: bool = false

@export_group("Debug")
@export var debug_regions: bool = false

var _states: Dictionary = {}
var _invalid_region_ids: Dictionary = {}
var _active_motherships: Dictionary = {}
var _territory_geometry: Dictionary = {}
var _territory_geometry_attempted: bool = false
var _territory_generator: TerritoryGeometryGenerator = TerritoryGeometryGenerator.new()
var _border_spatial_index: Dictionary = {}
var _border_bucket_size: float = 1200.0
var _update_timer: float = 0.0
var _intelligence_timer: float = 0.0
var _debug_timer: float = 0.0
var _dispatching_contact: bool = false
var _rng := RandomNumberGenerator.new()
var _enemy_director: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_initialize_states()
	call_deferred("_validate_configured_regions")


func _process(delta: float) -> void:
	if get_tree().paused or bool(get_tree().root.get_meta("chapter_one_mode", false)):
		return

	_update_timer += delta
	if _update_timer >= 1.0:
		_update_timer = fposmod(_update_timer, 1.0)
		_update_alert_expiry()
		_update_regions()

		if debug_regions:
			_debug_timer += 1.0
			if _debug_timer >= 5.0:
				_debug_timer = 0.0
				print_debug_status()

	_intelligence_timer += delta
	if _intelligence_timer >= regional_intelligence_update_interval:
		_intelligence_timer = 0.0
		_update_regional_intelligence()


func get_regions() -> Array[Dictionary]:
	_ensure_territory_geometry()
	var result: Array[Dictionary] = []
	for definition in region_definitions:
		if not is_instance_valid(definition):
			continue
		var region_id := str(definition.region_id)
		if _invalid_region_ids.has(region_id):
			continue
		var state: Dictionary = _states.get(region_id, {})
		var center := _get_anchor_position(definition)
		var generated_regions: Dictionary = _territory_geometry.get("regions", {})
		var geometry: Dictionary = generated_regions.get(region_id, {})
		var owner := str(state.get("owner_faction", definition.faction_id))
		var mothership: Node2D = _active_motherships.get(region_id)
		var mothership_is_active := (
			is_instance_valid(mothership)
			and not bool(mothership.get("is_destroyed"))
		)
		var mothership_health := float(state.get("mothership_health", -1.0))
		var mothership_armor := float(state.get("mothership_armor", -1.0))
		var mothership_maximum_health := float(
			state.get("mothership_maximum_health", -1.0)
		)
		var mothership_maximum_armor := float(
			state.get("mothership_maximum_armor", -1.0)
		)
		var mothership_position: Vector2 = state.get(
			"mothership_position",
			center + definition.mothership_position_offset
			if center != Vector2.INF
			else Vector2.INF
		)
		if mothership_position == Vector2.INF and center != Vector2.INF:
			mothership_position = center + definition.mothership_position_offset
		if is_instance_valid(mothership) and not bool(mothership.get("is_destroyed")):
			mothership_health = float(mothership.get("current_health"))
			mothership_armor = float(mothership.get("current_armor"))
			mothership_maximum_health = float(mothership.get("maximum_health"))
			mothership_maximum_armor = float(mothership.get("maximum_armor"))
			mothership_position = mothership.global_position
		elif is_instance_valid(mothership):
			mothership_position = mothership.global_position
		var installations := _get_region_installations(
			definition,
			region_id,
			mothership_position,
			bool(state.get("mothership_destroyed", false)),
			mothership_is_active
		)
		result.append({
			"region_id": region_id,
			"name": definition.region_name,
			"faction_id": str(definition.faction_id),
			"owner_faction": owner,
			"control_state": _control_state_for(owner),
			"center": center,
			"mesh": geometry.get("mesh", null),
			"bounds": geometry.get("bounds", Rect2()),
			"label_position": geometry.get("label_position", center),
			"anchors": geometry.get("anchors", []),
			"mothership_position": mothership_position,
			"mothership_destroyed": bool(state.get("mothership_destroyed", false)),
			"mothership_active": mothership_is_active,
			"reinforcement_enabled": _can_reinforce(definition, state),
			"region_discovered": bool(state.get("region_discovered", false)),
			"active_enemy_count": _get_active_region_ship_count(region_id),
			"virtual_garrison": int(state.get("virtual_garrison", 0)),
			"alert_level": _get_alert_level(state),
			"mothership_health": mothership_health,
			"mothership_armor": mothership_armor,
			"mothership_maximum_health": mothership_maximum_health,
			"mothership_maximum_armor": mothership_maximum_armor,
			"mothership_status": _mothership_status(
				state,
				owner,
				mothership_is_active
			),
			"actual_active_ship_count": int(state.get("actual_active_ship_count", 0)),
			"military_strength_estimate": int(state.get("military_strength_estimate", 0)),
			"military_activity": state.get("military_activity", []),
			"activity_cell_size": regional_activity_cell_size,
			"reinforcement_activity": (
				int(state.get("reinforcement_activity_until", 0))
				> Time.get_ticks_msec()
			),
			"threat_level": str(state.get("threat_level", "LOW")),
			"threat_score": float(state.get("threat_score", 0.0)),
			"threat_is_estimate": not bool(state.get("active", false)),
			"alert_state": str(state.get("alert_state", "NORMAL")),
			"strategic_importance": definition.strategic_importance,
			"installations": installations,
			"active": bool(state.get("active", false))
		})
	return result


func get_territory_borders() -> Array[Dictionary]:
	_ensure_territory_geometry()
	var result: Array[Dictionary] = []
	for border in _territory_geometry.get("borders", []):
		if border is Dictionary:
			result.append(border)
	return result


func get_region_at_world_position(world_position: Vector2) -> String:
	_ensure_territory_geometry()
	return _territory_generator.get_owner_at(_territory_geometry, world_position)


func get_region(region_id: String) -> Dictionary:
	for region in get_regions():
		if str(region.get("region_id", "")) == region_id:
			return region
	return {}


func _control_state_for(owner_faction: String) -> String:
	if owner_faction == str(PLAYER_FACTION_ID):
		return "PLAYER_CONTROLLED"
	if owner_faction == str(ENEMY_FACTION_ID):
		return "ENEMY_CONTROLLED"
	return owner_faction.to_upper() + "_CONTROLLED"


func _mothership_status(
	state: Dictionary,
	owner_faction: String,
	is_active: bool
) -> String:
	if bool(state.get("mothership_destroyed", false)):
		return "DESTROYED"
	if owner_faction != str(ENEMY_FACTION_ID):
		return "NOT_ASSIGNED"
	if int(state.get("command_threat_until", 0)) > Time.get_ticks_msec():
		return "THREATENED"
	var maximum_health := float(state.get("mothership_maximum_health", -1.0))
	var maximum_armor := float(state.get("mothership_maximum_armor", -1.0))
	if (
		maximum_health > 0.0
		and float(state.get("mothership_health", -1.0)) < maximum_health
	):
		return "DAMAGED"
	if (
		maximum_armor > 0.0
		and float(state.get("mothership_armor", -1.0)) < maximum_armor
	):
		return "DAMAGED"
	return "ONLINE" if is_active else "VIRTUAL"


func _get_region_installations(
	definition: RegionDefinition,
	region_id: String,
	command_position: Vector2,
	command_destroyed: bool,
	command_active: bool
) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if is_instance_valid(definition.mothership_scene) and command_position != Vector2.INF:
		result.append({
			"installation_id": region_id + "_command",
			"region_id": region_id,
			"display_name": definition.region_name + " COMMAND",
			"installation_type": "mothership_command",
			"world_position": command_position,
			"controlling_faction": str(definition.faction_id),
			"operational_status": (
				"destroyed"
				if command_destroyed
				else "operational"
				if command_active
				else "virtual"
			),
			"military_importance": 5
		})

	for installation in definition.military_installations:
		if not is_instance_valid(installation):
			continue
		if (
			not installation.region_id.is_empty()
			and str(installation.region_id) != region_id
		):
			push_warning(
				"[REGION] Installation %s is configured for a different region."
				% installation.installation_id
			)
			continue
		var type_names: Array = MilitaryInstallationDefinition.InstallationType.keys()
		var type_index := int(installation.installation_type)
		var type_name: String = (
			str(type_names[type_index]).to_lower()
			if type_index >= 0 and type_index < type_names.size()
			else "military_outpost"
		)
		result.append({
			"installation_id": str(installation.installation_id),
			"region_id": region_id,
			"display_name": installation.display_name,
			"installation_type": type_name,
			"world_position": installation.world_position,
			"controlling_faction": str(installation.controlling_faction),
			"operational_status": installation.operational_status.to_lower(),
			"military_importance": installation.military_importance
		})
	return result


func get_persistent_state() -> Dictionary:
	var saved_regions: Dictionary = {}
	for definition in region_definitions:
		if not is_instance_valid(definition):
			continue
		var region_id := str(definition.region_id)
		if _invalid_region_ids.has(region_id):
			continue
		var state: Dictionary = _states.get(region_id, {})
		var mothership: Node2D = _active_motherships.get(region_id)
		var mothership_health := float(state.get("mothership_health", -1.0))
		var mothership_armor := float(state.get("mothership_armor", -1.0))
		var mothership_maximum_health := float(
			state.get("mothership_maximum_health", -1.0)
		)
		var mothership_maximum_armor := float(
			state.get("mothership_maximum_armor", -1.0)
		)
		var mothership_position: Variant = state.get("mothership_position", Vector2.INF)
		if is_instance_valid(mothership) and not bool(mothership.get("is_destroyed")):
			mothership_health = float(mothership.get("current_health"))
			mothership_armor = float(mothership.get("current_armor"))
			mothership_maximum_health = float(mothership.get("maximum_health"))
			mothership_maximum_armor = float(mothership.get("maximum_armor"))
			mothership_position = mothership.global_position
		elif is_instance_valid(mothership):
			mothership_position = mothership.global_position
		saved_regions[region_id] = {
			"owner_faction": str(state.get("owner_faction", definition.faction_id)),
			"mothership_destroyed": bool(state.get("mothership_destroyed", false)),
			"reinforcement_enabled": _can_reinforce(definition, state),
			"region_discovered": bool(state.get("region_discovered", false)),
			"last_capture_time": int(state.get("last_capture_time", 0)),
			"virtual_garrison": int(state.get("virtual_garrison", 0)),
			"mothership_health": mothership_health,
			"mothership_armor": mothership_armor,
			"mothership_maximum_health": mothership_maximum_health,
			"mothership_maximum_armor": mothership_maximum_armor,
			"mothership_position": mothership_position
		}
	return {
		"version": REGION_SAVE_VERSION,
		"regions": saved_regions
	}


func restore_persistent_state(saved_state: Variant) -> void:
	_unload_all_active_regions()
	_initialize_states()
	if not saved_state is Dictionary:
		territories_changed.emit()
		return

	var root_data: Dictionary = saved_state
	if int(root_data.get("version", -1)) != REGION_SAVE_VERSION:
		push_warning("REGION: Unsupported regional save version; using default ownership.")
		territories_changed.emit()
		return

	var saved_regions: Variant = root_data.get("regions", {})
	if not saved_regions is Dictionary:
		push_warning("REGION: Invalid regional save data; using default ownership.")
		territories_changed.emit()
		return

	for saved_id_value in (saved_regions as Dictionary).keys():
		var region_id := str(saved_id_value)
		var definition := _find_definition(region_id)
		if not is_instance_valid(definition):
			continue
		if definition.faction_id != ENEMY_FACTION_ID:
			continue
		var saved_region: Variant = saved_regions[ saved_id_value ]
		if not saved_region is Dictionary:
			continue

		var saved_data: Dictionary = saved_region
		var owner := str(saved_data.get("owner_faction", ENEMY_FACTION_ID))
		if owner != str(ENEMY_FACTION_ID) and owner != str(PLAYER_FACTION_ID):
			continue
		var destroyed := bool(saved_data.get("mothership_destroyed", false))
		if owner == str(PLAYER_FACTION_ID) or destroyed:
			owner = str(PLAYER_FACTION_ID)
			destroyed = true
		var state: Dictionary = _states[region_id]
		state["owner_faction"] = owner
		state["mothership_destroyed"] = destroyed
		state["region_discovered"] = bool(saved_data.get("region_discovered", false))
		state["last_capture_time"] = maxi(int(saved_data.get("last_capture_time", 0)), 0)
		state["mothership_health"] = float(saved_data.get("mothership_health", -1.0))
		state["mothership_armor"] = float(saved_data.get("mothership_armor", -1.0))
		state["mothership_maximum_health"] = float(
			saved_data.get("mothership_maximum_health", -1.0)
		)
		state["mothership_maximum_armor"] = float(
			saved_data.get("mothership_maximum_armor", -1.0)
		)
		var saved_position: Variant = saved_data.get("mothership_position", Vector2.INF)
		if saved_position is Vector2:
			state["mothership_position"] = saved_position
		if destroyed:
			state["alert_state"] = "COMMAND_DESTROYED"
			state["mothership_position"] = saved_position if saved_position is Vector2 else (
				_get_anchor_position(definition) + definition.mothership_position_offset
			)
		state["virtual_garrison"] = maxi(
			int(saved_data.get("virtual_garrison", definition.initial_virtual_garrison)),
			0
		)
		_states[region_id] = state

	_update_regional_intelligence()
	territories_changed.emit()


func reset_for_new_game() -> void:
	_unload_all_active_regions()
	_initialize_states()
	territories_changed.emit()


func _alert_neighboring_regions(source_region_id: String) -> void:
	var source_definition := _find_definition(source_region_id)
	if not is_instance_valid(source_definition):
		return
	var source_center := _get_anchor_position(source_definition)
	if source_center == Vector2.INF:
		return
	var now := Time.get_ticks_msec()
	for definition in region_definitions:
		if not is_instance_valid(definition):
			continue
		var region_id := str(definition.region_id)
		if region_id == source_region_id or not _is_enemy_controlled(region_id):
			continue
		var neighbor_center := _get_anchor_position(definition)
		if neighbor_center == Vector2.INF:
			continue
		if source_center.distance_to(neighbor_center) > regional_communication_range:
			continue
		var state: Dictionary = _states[region_id]
		if int(state.get("alert_until", 0)) > now:
			continue
		state["alert_until"] = now + roundi(regional_alert_duration * 1000.0)
		state["alert_state"] = "SUSPICIOUS"
		var alert_interval := reinforcement_interval * alerted_reinforcement_interval_multiplier
		state["reinforcement_timer"] = minf(
			float(state.get("reinforcement_timer", alert_interval)),
			alert_interval
		)
		_states[region_id] = state
		print("[REGION] Neighboring command network alerted: %s" % region_id)
	territories_changed.emit()


func _get_alert_level(state: Dictionary) -> int:
	return 1 if int(state.get("alert_until", 0)) > Time.get_ticks_msec() else 0


func _update_regional_intelligence() -> void:
	var changed := false
	for definition in region_definitions:
		if not is_instance_valid(definition):
			continue
		var region_id := str(definition.region_id)
		var state: Dictionary = _states.get(region_id, {})
		if state.is_empty():
			continue
		var owner := str(state.get("owner_faction", definition.faction_id))
		var active_count := _get_active_region_fighter_count(region_id)
		var virtual_garrison := int(state.get("virtual_garrison", 0))
		var threat_score := float(active_count)
		var military_strength := active_count
		if owner == str(ENEMY_FACTION_ID):
			military_strength += virtual_garrison
			threat_score += float(virtual_garrison) * 0.25
			if not bool(state.get("mothership_destroyed", false)):
				threat_score += 3.0
			for installation in definition.military_installations:
				if (
					is_instance_valid(installation)
					and installation.controlling_faction == ENEMY_FACTION_ID
					and installation.operational_status.to_lower() == "operational"
				):
					threat_score += float(installation.military_importance) * 0.5
		match str(state.get("alert_state", "NORMAL")):
			"SUSPICIOUS":
				threat_score += 1.0
			"ALERT":
				threat_score += 2.0
			"UNDER_ATTACK":
				threat_score += 4.0
			"COMMAND_THREATENED":
				threat_score += 6.0

		var activity := _build_regional_activity(
			region_id,
			state.get("military_activity", [])
		)
		var threat_level := _get_threat_level(threat_score)
		if (
			int(state.get("actual_active_ship_count", -1)) != active_count
			or int(state.get("military_strength_estimate", -1)) != military_strength
			or not is_equal_approx(float(state.get("threat_score", -1.0)), threat_score)
			or str(state.get("threat_level", "")) != threat_level
			or state.get("military_activity", []) != activity
		):
			state["actual_active_ship_count"] = active_count
			state["military_strength_estimate"] = military_strength
			state["threat_score"] = threat_score
			state["threat_level"] = threat_level
			state["military_activity"] = activity
			_states[region_id] = state
			changed = true
	if changed:
		territories_changed.emit()


func _build_regional_activity(
	region_id: String,
	previous_activity: Variant
) -> Array[Dictionary]:
	var observed: Dictionary = {}
	for ship in get_tree().get_nodes_in_group("enemy_ships"):
		if not ship is Node2D or str(ship.get_meta("region_id", "")) != region_id:
			continue
		if bool(ship.get("is_destroyed")):
			continue
		var position := (ship as Node2D).global_position
		var cell := Vector2i(
			floori(position.x / regional_activity_cell_size),
			floori(position.y / regional_activity_cell_size)
		)
		var cell_key := "%d,%d" % [cell.x, cell.y]
		var record: Dictionary = observed.get(cell_key, {
			"cell_key": cell_key,
			"position": (
				Vector2(float(cell.x) + 0.5, float(cell.y) + 0.5)
				* regional_activity_cell_size
			),
			"count": 0,
			"combat_count": 0
		})
		record["count"] = int(record["count"]) + 1
		if is_instance_valid(ship.get("target")):
			record["combat_count"] = int(record["combat_count"]) + 1
		observed[cell_key] = record

	var now := Time.get_ticks_msec()
	var activity: Array[Dictionary] = []
	var observed_keys: Array = observed.keys()
	observed_keys.sort()
	for key in observed_keys:
		var record: Dictionary = observed[key]
		var count := int(record["count"])
		activity.append({
			"cell_key": str(key),
			"position": record["position"],
			"count": count,
			"intensity": clampf(float(count) / 4.0, 0.0, 1.0),
			"status": "ENGAGED" if int(record["combat_count"]) > 0 else "PATROL",
			"estimated": false,
			"last_seen_msec": now
		})

	if previous_activity is Array:
		for previous in previous_activity:
			if not previous is Dictionary:
				continue
			var cell_key := str(previous.get("cell_key", ""))
			if cell_key.is_empty() or observed.has(cell_key):
				continue
			var age := now - int(previous.get("last_seen_msec", 0))
			var intensity := float(previous.get("intensity", 0.0)) * 0.55
			if age > 5000 or intensity < 0.04:
				continue
			activity.append({
				"cell_key": cell_key,
				"position": previous.get("position", Vector2.ZERO),
				"count": 0,
				"last_observed_count": int(
					previous.get("last_observed_count", previous.get("count", 0))
				),
				"intensity": intensity,
				"status": "RECENT",
				"estimated": true,
				"last_seen_msec": int(previous.get("last_seen_msec", now))
			})
	return activity


func _get_threat_level(score: float) -> String:
	if score >= 15.0:
		return "CRITICAL"
	if score >= 11.0:
		return "SEVERE"
	if score >= 7.0:
		return "HIGH"
	if score >= 3.0:
		return "MODERATE"
	return "LOW"


func _update_alert_expiry() -> void:
	var now := Time.get_ticks_msec()
	var changed := false
	for region_id_value in _states.keys():
		var region_id := str(region_id_value)
		var state: Dictionary = _states[region_id]
		var next_state := "NORMAL"
		if bool(state.get("mothership_destroyed", false)):
			next_state = "COMMAND_DESTROYED"
		elif int(state.get("command_threat_until", 0)) > now:
			next_state = "COMMAND_THREATENED"
		elif int(state.get("under_attack_until", 0)) > now:
			next_state = "UNDER_ATTACK"
		elif int(state.get("alert_until", 0)) > now:
			next_state = str(state.get("alert_state", "ALERT"))
			if next_state not in ["SUSPICIOUS", "ALERT"]:
				next_state = "ALERT"
		if str(state.get("alert_state", "NORMAL")) != next_state:
			state["alert_state"] = next_state
			_states[region_id] = state
			changed = true
	if changed:
		territories_changed.emit()


func report_hostile_contact(region_id: String, target: Node2D) -> void:
	if (
		_dispatching_contact
		or not is_instance_valid(target)
		or not _is_enemy_controlled(region_id)
	):
		return
	var center := _get_anchor_position(_find_definition(region_id))
	var state: Dictionary = _states.get(region_id, {})
	state["alert_until"] = Time.get_ticks_msec() + roundi(regional_alert_duration * 1000.0)
	state["under_attack_until"] = state["alert_until"]
	state["alert_state"] = "UNDER_ATTACK"
	_states[region_id] = state
	_update_regional_intelligence()
	var responders := get_tree().get_nodes_in_group(REGIONAL_UNIT_GROUP)
	_dispatching_contact = true
	for responder in responders:
		if responder == target or not responder is Node2D:
			continue
		if str(responder.get_meta("region_id", "")) != region_id:
			continue
		var ship := responder as Node2D
		if ship.global_position.distance_to(target.global_position) > enemy_response_radius:
			continue
		if ship.has_method("set_target"):
			ship.call("set_target", target)
		elif ship.has_method("receive_target"):
			ship.call("receive_target", target)
	_dispatching_contact = false
	territories_changed.emit()
	_alert_neighboring_regions(region_id)
	if debug_regions:
		print("[REGION] Hostile contact reported: %s near %s" % [region_id, center])


func on_mothership_destroyed(
	region_id: String,
	faction_id: StringName,
	is_region_command_ship: bool,
	save_immediately: bool = true
) -> bool:
	if not is_region_command_ship or faction_id != ENEMY_FACTION_ID:
		return false
	var definition := _find_definition(region_id)
	if not is_instance_valid(definition) or definition.faction_id != ENEMY_FACTION_ID:
		return false
	var state: Dictionary = _states.get(region_id, {})
	if state.is_empty() or str(state.get("owner_faction", "")) != str(ENEMY_FACTION_ID):
		return false

	state["owner_faction"] = str(PLAYER_FACTION_ID)
	state["mothership_destroyed"] = true
	state["last_capture_time"] = int(Time.get_unix_time_from_system())
	state["reinforcement_timer"] = 0.0
	state["alert_state"] = "COMMAND_DESTROYED"
	_states[region_id] = state
	_update_regional_intelligence()

	print("[REGION] Mothership destroyed: %s" % region_id)
	print("[REGION] %s CAPTURED BY PLAYER" % region_id)
	print("[REGION] Regional reinforcements disabled: %s" % region_id)
	territory_captured.emit(
		region_id,
		str(ENEMY_FACTION_ID),
		str(PLAYER_FACTION_ID)
	)
	territories_changed.emit()
	_alert_neighboring_regions(region_id)

	if save_immediately:
		var current_scene := get_tree().current_scene
		var save_manager := (
			current_scene.find_child("SaveGameManager", true, false)
			if is_instance_valid(current_scene)
			else null
		)
		if is_instance_valid(save_manager) and save_manager.has_method("save_active_slot"):
			if not bool(save_manager.call("save_active_slot")):
				push_error("REGION: Capture succeeded, but the active save slot could not be written.")
		else:
			push_error("REGION: Capture succeeded, but SaveGameManager is unavailable.")
	return true


func register_mothership(mothership: Node2D) -> bool:
	if not is_instance_valid(mothership):
		return false
	var region_id := str(mothership.get("region_id"))
	var definition := _find_definition(region_id)
	if not is_instance_valid(definition) or definition.faction_id != ENEMY_FACTION_ID:
		return false
	var state: Dictionary = _states.get(region_id, {})
	if str(state.get("owner_faction", "")) != str(ENEMY_FACTION_ID):
		mothership.call("despawn_without_destruction")
		return false

	var current: Node2D = _active_motherships.get(region_id)
	if is_instance_valid(current) and current != mothership:
		push_error("[REGION] Duplicate command mothership rejected: %s" % region_id)
		mothership.call("despawn_without_destruction")
		return false

	_active_motherships[region_id] = mothership
	var destroyed_callback := Callable(self, "on_mothership_destroyed")
	if not mothership.is_connected("mothership_destroyed", destroyed_callback):
		mothership.connect("mothership_destroyed", destroyed_callback, CONNECT_ONE_SHOT)
	var status_callback := Callable(self, "report_mothership_status_changed")
	if (
		mothership.has_signal("mothership_status_changed")
		and not mothership.is_connected("mothership_status_changed", status_callback)
	):
		mothership.connect("mothership_status_changed", status_callback)
	print("[REGION] Enemy mothership registered: %s" % region_id)
	return true


func unregister_mothership(mothership: Node2D) -> void:
	if not is_instance_valid(mothership):
		return
	var region_id := str(mothership.get("region_id"))
	if _active_motherships.get(region_id) == mothership:
		_active_motherships.erase(region_id)
	var callback := Callable(self, "on_mothership_destroyed")
	if mothership.is_connected("mothership_destroyed", callback):
		mothership.disconnect("mothership_destroyed", callback)
	var status_callback := Callable(self, "report_mothership_status_changed")
	if (
		mothership.has_signal("mothership_status_changed")
		and mothership.is_connected("mothership_status_changed", status_callback)
	):
		mothership.disconnect("mothership_status_changed", status_callback)


func report_mothership_status_changed(
	region_id: String,
	current_health: float,
	maximum_health: float,
	current_armor: float,
	maximum_armor: float
) -> void:
	var definition := _find_definition(region_id)
	if not is_instance_valid(definition):
		return
	var state: Dictionary = _states.get(region_id, {})
	if state.is_empty():
		return
	state["mothership_health"] = maxf(current_health, 0.0)
	state["mothership_armor"] = maxf(current_armor, 0.0)
	state["mothership_maximum_health"] = maxf(maximum_health, 0.0)
	state["mothership_maximum_armor"] = maxf(maximum_armor, 0.0)
	if current_health <= 0.0:
		state["alert_state"] = "COMMAND_DESTROYED"
	elif str(state.get("owner_faction", "")) == str(ENEMY_FACTION_ID):
		state["alert_state"] = "COMMAND_THREATENED"
		state["command_threat_until"] = Time.get_ticks_msec() + 15000
		state["alert_until"] = state["command_threat_until"]
	_states[region_id] = state
	territories_changed.emit()
	if current_health > 0.0 and str(state.get("owner_faction", "")) == str(ENEMY_FACTION_ID):
		_alert_neighboring_regions(region_id)
	_update_regional_intelligence()


func get_active_enemy_count(region_id: String) -> int:
	return _get_active_region_ship_count(region_id)


func constrain_to_region(region_id: String, requested_position: Vector2) -> Vector2:
	if not is_instance_valid(_find_definition(region_id)):
		return requested_position
	if get_region_at_world_position(requested_position) == region_id:
		return requested_position
	return _closest_point_in_region(region_id, requested_position)


func is_enemy_controlled(region_id: String) -> bool:
	return _is_enemy_controlled(region_id)


# Expansion listeners may opt in without changing generated territory geometry.
func request_territory_expansion(
	region_id: String,
	requested_influence: float
) -> bool:
	if not territory_expansion_extension_enabled:
		return false
	if not is_instance_valid(_find_definition(region_id)):
		push_warning("[REGION] Expansion request references an unknown region: %s" % region_id)
		return false
	if not is_finite(requested_influence) or requested_influence <= 0.0:
		push_error("[REGION] Expansion influence must be a finite positive value.")
		return false
	territory_expansion_requested.emit(region_id, requested_influence)
	return true


func _initialize_states() -> void:
	_states.clear()
	_update_timer = 0.0
	_intelligence_timer = 0.0
	for definition in region_definitions:
		if not is_instance_valid(definition):
			continue
		var region_id := str(definition.region_id)
		if region_id.is_empty() or _states.has(region_id):
			continue
		_states[region_id] = {
			"owner_faction": str(definition.faction_id),
			"mothership_destroyed": false,
			"region_discovered": false,
			"virtual_garrison": definition.initial_virtual_garrison,
			"mothership_health": -1.0,
			"mothership_armor": -1.0,
			"mothership_maximum_health": -1.0,
			"mothership_maximum_armor": -1.0,
			"mothership_position": Vector2.INF,
			"actual_active_ship_count": 0,
			"military_strength_estimate": 0,
			"military_activity": [],
			"reinforcement_activity_until": 0,
			"threat_level": "LOW",
			"threat_score": 0.0,
			"alert_state": "NORMAL",
			"command_threat_until": 0,
			"under_attack_until": 0,
			"reinforcement_timer": _rng.randf_range(
				reinforcement_interval * 0.5,
				maxf(reinforcement_interval, 1.0)
			),
			"active": false,
			"alert_until": 0
		}
	_update_regional_intelligence()


func _validate_configured_regions() -> void:
	if _territory_geometry_attempted or get_tree().get_nodes_in_group("planets").is_empty():
		return
	var ids: Dictionary = {}
	_invalid_region_ids.clear()
	var valid_definitions: Array[RegionDefinition] = []
	var anchors_by_region: Dictionary = {}
	for definition in region_definitions:
		if not is_instance_valid(definition):
			push_error("REGION: Region configuration contains an empty definition.")
			continue
		var region_id := str(definition.region_id)
		if not definition.has_valid_boundary():
			push_error("[REGION] Invalid identity or influence settings for region %s." % region_id)
			_invalid_region_ids[region_id] = true
			continue
		if ids.has(region_id):
			push_error("[REGION] Duplicate region ID rejected: %s" % region_id)
			_invalid_region_ids[region_id] = true
			continue
		ids[region_id] = definition
		var primary_anchor := _get_anchor_position(definition)
		if primary_anchor == Vector2.INF:
			push_error("[REGION] Anchor planet not found for %s." % region_id)
			_invalid_region_ids[region_id] = true
			continue
		var region_anchors: Array[Vector2] = [primary_anchor]
		for anchor_index in range(definition.secondary_anchor_planet_ids.size()):
			var secondary_id := definition.secondary_anchor_planet_ids[anchor_index]
			var secondary_position := _get_planet_position(secondary_id)
			if secondary_position == Vector2.INF:
				push_warning(
					"[REGION] Secondary strategic anchor not found for %s: %s"
					% [region_id, secondary_id]
				)
				continue
			var offset := (
				definition.secondary_anchor_offsets[anchor_index]
				if anchor_index < definition.secondary_anchor_offsets.size()
				else Vector2.ZERO
			)
			region_anchors.append(secondary_position + offset)
		valid_definitions.append(definition)
		anchors_by_region[region_id] = region_anchors
		print("[REGION] Region identified: %s" % region_id)

	_territory_geometry_attempted = true
	_territory_geometry = _territory_generator.generate(
		valid_definitions,
		anchors_by_region,
		territory_generation_seed,
		territory_cell_size,
		territory_maximum_samples,
		territory_map_margin,
		neutral_border_width,
		large_domain_warp_strength,
		medium_domain_warp_strength
	)
	_border_bucket_size = maxf(
		float(_territory_geometry.get("cell_size", territory_cell_size)) * 8.0,
		800.0
	)
	if _territory_geometry.is_empty():
		push_error("[REGION] Territory geometry generation failed.")
	else:
		_territory_geometry["definitions"] = valid_definitions
	_rebuild_border_spatial_index()
	territories_changed.emit()


func _update_regions() -> void:
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty() or not players[0] is Node2D:
		return
	var player := players[0] as Node2D
	var nearby: Array[Dictionary] = []
	for definition in region_definitions:
		if not is_instance_valid(definition):
			continue
		var center := _get_anchor_position(definition)
		if center == Vector2.INF:
			continue
		var generated_regions: Dictionary = _territory_geometry.get("regions", {})
		var geometry: Dictionary = generated_regions.get(str(definition.region_id), {})
		var anchors: Array = geometry.get("anchors", [center])
		var distance := INF
		for anchor in anchors:
			if anchor is Vector2:
				distance = minf(distance, player.global_position.distance_to(anchor))
		if get_region_at_world_position(player.global_position) == str(definition.region_id):
			distance = 0.0
		var radius := (
			definition.get_radius()
			+ definition.boundary_roughness * 1.5
			+ large_domain_warp_strength
			+ medium_domain_warp_strength
			+ activation_margin
		)
		if distance <= radius:
			nearby.append({
				"id": str(definition.region_id),
				"distance": distance
			})
	nearby.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["distance"]) < float(b["distance"])
	)

	var active_ids: Dictionary = {}
	for index in range(mini(nearby.size(), maximum_active_regions)):
		active_ids[str(nearby[index]["id"])] = true

	for definition in region_definitions:
		if not is_instance_valid(definition):
			continue
		var region_id := str(definition.region_id)
		var state: Dictionary = _states.get(region_id, {})
		var should_be_active := active_ids.has(region_id)
		if should_be_active and not bool(state.get("active", false)):
			_activate_region(definition, state, player)
		elif not should_be_active and bool(state.get("active", false)):
			_deactivate_region(region_id, state)
		elif should_be_active:
			_process_reinforcements(definition, state, player)


func _activate_region(
	definition: RegionDefinition,
	state: Dictionary,
	player: Node2D
) -> void:
	var region_id := str(definition.region_id)
	state["active"] = true
	state["region_discovered"] = true
	_states[region_id] = state

	if _is_enemy_controlled(region_id):
		_spawn_mothership(definition)
		var extra_groups := alerted_extra_patrol_groups if _get_alert_level(state) > 0 else 0
		var patrol_total := definition.initial_patrol_group_size * (
			definition.initial_patrol_group_count + extra_groups
		)
		var available := mini(int(state.get("virtual_garrison", 0)), patrol_total)
		var spawned := _spawn_fighter_group(region_id, definition, player, available)
		state["virtual_garrison"] = maxi(
			int(state.get("virtual_garrison", 0)) - spawned,
			0
		)
		_states[region_id] = state
		if spawned > 0:
			print("[REGION] Regional patrols deployed: %s (%d ships)" % [region_id, spawned])
	elif (
		str(state.get("owner_faction", "")) == str(PLAYER_FACTION_ID)
		and int(state.get("virtual_garrison", 0)) > 0
	):
		var remnants := mini(
			int(state.get("virtual_garrison", 0)),
			definition.initial_patrol_group_size
		)
		var spawned_remnants := _spawn_fighter_group(region_id, definition, player, remnants)
		state["virtual_garrison"] = maxi(
			int(state.get("virtual_garrison", 0)) - spawned_remnants,
			0
		)
		_states[region_id] = state

	territories_changed.emit()


func _deactivate_region(region_id: String, state: Dictionary) -> void:
	var survivors := _get_active_region_fighter_count(region_id)
	if str(state.get("owner_faction", "")) == str(PLAYER_FACTION_ID):
		survivors = _get_active_region_remnant_count(region_id)
	state["virtual_garrison"] = int(state.get("virtual_garrison", 0)) + survivors
	state["active"] = false
	_states[region_id] = state

	var director := _get_enemy_director()
	if is_instance_valid(director) and director.has_method("despawn_region_enemies"):
		director.call("despawn_region_enemies", region_id)

	var mothership: Node2D = _active_motherships.get(region_id)
	if is_instance_valid(mothership):
		state["mothership_health"] = float(mothership.get("current_health"))
		state["mothership_armor"] = float(mothership.get("current_armor"))
		state["mothership_maximum_health"] = float(mothership.get("maximum_health"))
		state["mothership_maximum_armor"] = float(mothership.get("maximum_armor"))
		state["mothership_position"] = mothership.global_position
		_states[region_id] = state
		unregister_mothership(mothership)
		mothership.call("despawn_without_destruction")
	territories_changed.emit()


func _unload_all_active_regions() -> void:
	for region_id_value in _states.keys():
		var region_id := str(region_id_value)
		var state: Dictionary = _states[region_id]
		if bool(state.get("active", false)):
			_deactivate_region(region_id, state)
	for mothership in _active_motherships.values():
		if is_instance_valid(mothership):
			unregister_mothership(mothership)
			mothership.call("despawn_without_destruction")
	_active_motherships.clear()


func _spawn_mothership(definition: RegionDefinition) -> void:
	var region_id := str(definition.region_id)
	if not _is_enemy_controlled(region_id):
		return
	var existing: Node2D = _active_motherships.get(region_id)
	if is_instance_valid(existing):
		return
	if not is_instance_valid(definition.mothership_scene):
		push_error("[REGION] No mothership scene configured for %s." % region_id)
		return
	if _get_active_unit_count() >= maximum_active_ships_galaxy:
		return

	var instance := definition.mothership_scene.instantiate()
	if not instance is Node2D:
		instance.free()
		push_error("[REGION] Mothership scene root must be Node2D: %s" % region_id)
		return
	var mothership := instance as Node2D
	mothership.set("region_id", region_id)
	mothership.set("faction_id", definition.faction_id)
	mothership.set("mothership_name", definition.region_name)
	mothership.set("faction_name", "Enemy")
	mothership.set("is_region_command_ship", true)
	mothership.set("regional_reinforcement_enabled", definition.reinforcement_enabled)
	var formation := mothership.get_node_or_null("OrbitalFormation")
	if is_instance_valid(formation):
		var escort_budget := mini(
			maximum_active_ships_galaxy - _get_active_unit_count() - 1,
			maximum_active_ships_region - _get_active_region_unit_count(region_id) - 1
		)
		formation.set("ship_count", mini(definition.escort_size, maxi(escort_budget, 0)))
		formation.set("orbit_radius", minf(definition.get_radius() * 0.65, 1800.0))
		formation.set("facing_mode", definition.escort_facing_mode)
	var desired_position := _get_anchor_position(definition) + definition.mothership_position_offset
	mothership.global_position = constrain_to_region(region_id, desired_position)
	mothership.add_to_group(REGIONAL_UNIT_GROUP)
	mothership.set_meta("region_id", region_id)
	mothership.set_meta("faction_id", str(definition.faction_id))
	mothership.set_meta("is_region_command_ship", true)
	_active_motherships[region_id] = mothership

	var scene := get_tree().current_scene
	if not is_instance_valid(scene):
		_active_motherships.erase(region_id)
		mothership.free()
		push_error("[REGION] Cannot deploy mothership without an active scene.")
		return
	scene.add_child(mothership)
	var state: Dictionary = _states.get(region_id, {})
	state["mothership_position"] = mothership.global_position
	state["mothership_maximum_health"] = float(mothership.get("maximum_health"))
	state["mothership_maximum_armor"] = float(mothership.get("maximum_armor"))
	var saved_health := float(state.get("mothership_health", -1.0))
	var saved_armor := float(state.get("mothership_armor", -1.0))
	if saved_health >= 0.0:
		mothership.set("current_health", minf(
			saved_health,
			float(mothership.get("maximum_health"))
		))
	if saved_armor >= 0.0:
		mothership.set("current_armor", minf(
			saved_armor,
			float(mothership.get("maximum_armor"))
		))
	state["mothership_health"] = float(mothership.get("current_health"))
	state["mothership_armor"] = float(mothership.get("current_armor"))
	_states[region_id] = state


func _spawn_fighter_group(
	region_id: String,
	definition: RegionDefinition,
	player: Node2D,
	requested_count: int
) -> int:
	var director := _get_enemy_director()
	if not is_instance_valid(director) or not director.has_method("spawn_regional_enemy"):
		return 0
	var spawned := 0
	for _index in range(requested_count):
		if _get_active_unit_count() >= maximum_active_ships_galaxy:
			break
		if _get_active_region_unit_count(region_id) >= maximum_active_ships_region:
			break
		var spawn_position := _pick_spawn_position(definition, player)
		if spawn_position == Vector2.INF:
			break
		if bool(director.call("spawn_regional_enemy", spawn_position, region_id)):
			spawned += 1
	return spawned


func _process_reinforcements(
	definition: RegionDefinition,
	state: Dictionary,
	player: Node2D
) -> void:
	var region_id := str(definition.region_id)
	if not _can_reinforce(definition, state):
		return
	var timer := maxf(float(state.get("reinforcement_timer", reinforcement_interval)), 0.0)
	timer -= 1.0
	if timer > 0.0:
		state["reinforcement_timer"] = timer
		_states[region_id] = state
		return

	var capacity := mini(
		maximum_active_ships_region - _get_active_region_unit_count(region_id),
		maximum_active_ships_galaxy - _get_active_unit_count()
	)
	var desired_size := reinforcement_group_size
	if _get_alert_level(state) > 0:
		desired_size += 1
	var group_size := mini(desired_size, maxi(capacity, 0))
	var spawned := _spawn_fighter_group(region_id, definition, player, group_size)
	state["reinforcement_timer"] = reinforcement_interval
	if spawned > 0:
		state["reinforcement_activity_until"] = (
			Time.get_ticks_msec() + roundi(regional_intelligence_update_interval * 2000.0)
		)
	_states[region_id] = state
	if spawned > 0:
		print("[REGION] Enemy reinforcement dispatched: %s" % region_id)


func _pick_spawn_position(
	definition: RegionDefinition,
	player: Node2D
) -> Vector2:
	var generated_regions: Dictionary = _territory_geometry.get("regions", {})
	var geometry: Dictionary = generated_regions.get(str(definition.region_id), {})
	var bounds: Rect2 = geometry.get("bounds", Rect2())
	if not bounds.has_area():
		return Vector2.INF
	for _attempt in range(120):
		var candidate := Vector2(
			_rng.randf_range(bounds.position.x, bounds.end.x),
			_rng.randf_range(bounds.position.y, bounds.end.y)
		)
		if get_region_at_world_position(candidate) != str(definition.region_id):
			continue
		var distance_to_player := candidate.distance_to(player.global_position)
		if distance_to_player < minimum_spawn_distance:
			continue
		if distance_to_player > maximum_spawn_distance:
			continue
		return candidate
	return Vector2.INF


func _ensure_territory_geometry() -> void:
	if (
		_territory_geometry_attempted
		or get_tree().get_nodes_in_group("planets").is_empty()
	):
		return
	_validate_configured_regions()


func _closest_point_in_region(region_id: String, requested_position: Vector2) -> Vector2:
	var best_position := Vector2.INF
	var best_distance_squared := INF
	var probe_distance := maxf(
		float(_territory_geometry.get("cell_size", territory_cell_size)) * 0.75,
		40.0
	)
	var region_index: Dictionary = _border_spatial_index.get(region_id, {})
	if region_index.is_empty():
		var fallback_definition := _find_definition(region_id)
		return (
			_get_anchor_position(fallback_definition)
			if is_instance_valid(fallback_definition)
			else requested_position
		)
	var bucket_x := floori(requested_position.x / _border_bucket_size)
	var bucket_y := floori(requested_position.y / _border_bucket_size)
	for ring in range(64):
		var minimum_x := bucket_x - ring
		var maximum_x := bucket_x + ring
		var minimum_y := bucket_y - ring
		var maximum_y := bucket_y + ring
		for x in range(minimum_x, maximum_x + 1):
			for y in range(minimum_y, maximum_y + 1):
				if ring > 0 and x > minimum_x and x < maximum_x and y > minimum_y and y < maximum_y:
					continue
				var bucket: Array = region_index.get("%d,%d" % [x, y], [])
				for segment_value in bucket:
					var segment: PackedVector2Array = segment_value
					var boundary_point := Geometry2D.get_closest_point_to_segment(
						requested_position,
						segment[0],
						segment[1]
					)
					var boundary_distance_squared := requested_position.distance_squared_to(
						boundary_point
					)
					if boundary_distance_squared > best_distance_squared:
						continue
					var direction := (segment[1] - segment[0]).normalized()
					if direction == Vector2.ZERO:
						continue
					var normal := direction.orthogonal() * probe_distance
					for candidate in [boundary_point + normal, boundary_point - normal]:
						if get_region_at_world_position(candidate) != region_id:
							continue
						var distance_squared := requested_position.distance_squared_to(candidate)
						if distance_squared < best_distance_squared:
							best_position = candidate
							best_distance_squared = distance_squared
		if ring > 0 and best_distance_squared < pow(float(ring) * _border_bucket_size, 2.0):
			break
	if best_position != Vector2.INF:
		return best_position
	var definition := _find_definition(region_id)
	return _get_anchor_position(definition) if is_instance_valid(definition) else requested_position


func _rebuild_border_spatial_index() -> void:
	_border_spatial_index.clear()
	for border in _territory_geometry.get("borders", []):
		if not border is Dictionary:
			continue
		var owner_a := str(border.get("owner_a", ""))
		var owner_b := str(border.get("owner_b", ""))
		var points: PackedVector2Array = border.get("points", PackedVector2Array())
		for owner_id in [owner_a, owner_b]:
			if owner_id.is_empty() or owner_id == "__neutral__":
				continue
			var region_index: Dictionary = _border_spatial_index.get(owner_id, {})
			for point_index in range(0, points.size(), 2):
				var first := points[point_index]
				var second := points[point_index + 1]
				var segment_bounds := Rect2(first, Vector2.ZERO).expand(second)
				var min_x := floori(segment_bounds.position.x / _border_bucket_size)
				var max_x := floori(segment_bounds.end.x / _border_bucket_size)
				var min_y := floori(segment_bounds.position.y / _border_bucket_size)
				var max_y := floori(segment_bounds.end.y / _border_bucket_size)
				for x in range(min_x, max_x + 1):
					for y in range(min_y, max_y + 1):
						var bucket_key := "%d,%d" % [x, y]
						var bucket: Array = region_index.get(bucket_key, [])
						bucket.append(PackedVector2Array([first, second]))
						region_index[bucket_key] = bucket
			_border_spatial_index[owner_id] = region_index


func _get_anchor_position(definition: RegionDefinition) -> Vector2:
	if not is_instance_valid(definition):
		return Vector2.INF
	var planet_position := _get_planet_position(definition.anchor_planet_id)
	if planet_position != Vector2.INF:
		return planet_position + definition.center_offset
	return Vector2.INF


func _get_planet_position(planet_id: String) -> Vector2:
	for planet in get_tree().get_nodes_in_group("planets"):
		if not planet is Node2D:
			continue
		if str(planet.get("planet_id")) == planet_id:
			return (planet as Node2D).global_position
	return Vector2.INF


func _find_definition(region_id: String) -> RegionDefinition:
	for definition in region_definitions:
		if is_instance_valid(definition) and str(definition.region_id) == region_id:
			return definition
	return null


func _get_enemy_director() -> Node:
	if is_instance_valid(_enemy_director):
		return _enemy_director
	_enemy_director = get_tree().get_first_node_in_group("enemy_director")
	return _enemy_director


func _get_active_unit_count() -> int:
	return get_tree().get_nodes_in_group(REGIONAL_UNIT_GROUP).size()


func _get_active_region_unit_count(region_id: String) -> int:
	var count := 0
	for unit in get_tree().get_nodes_in_group(REGIONAL_UNIT_GROUP):
		if str(unit.get_meta("region_id", "")) == region_id:
			count += 1
	return count


func _get_active_region_ship_count(region_id: String) -> int:
	var count := 0
	for unit in get_tree().get_nodes_in_group(REGIONAL_UNIT_GROUP):
		if str(unit.get_meta("region_id", "")) == region_id:
			count += 1
	return count


func _get_active_region_fighter_count(region_id: String) -> int:
	var count := 0
	for unit in get_tree().get_nodes_in_group("enemy_ships"):
		if (
			str(unit.get_meta("region_id", "")) == region_id
			and not bool(unit.get("is_destroyed"))
		):
			count += 1
	return count


func _get_active_region_remnant_count(region_id: String) -> int:
	var count := 0
	for unit in get_tree().get_nodes_in_group(REGIONAL_UNIT_GROUP):
		if str(unit.get_meta("region_id", "")) != region_id:
			continue
		if bool(unit.get_meta("is_region_command_ship", false)):
			continue
		count += 1
	return count


func _is_enemy_controlled(region_id: String) -> bool:
	var definition := _find_definition(region_id)
	if not is_instance_valid(definition) or definition.faction_id != ENEMY_FACTION_ID:
		return false
	var state: Dictionary = _states.get(region_id, {})
	return str(state.get("owner_faction", "")) == str(ENEMY_FACTION_ID)


func _can_reinforce(definition: RegionDefinition, state: Dictionary) -> bool:
	return (
		is_instance_valid(definition)
		and definition.faction_id == ENEMY_FACTION_ID
		and definition.reinforcement_enabled
		and str(state.get("owner_faction", "")) == str(ENEMY_FACTION_ID)
		and not bool(state.get("mothership_destroyed", false))
	)


func print_debug_status() -> void:
	for region in get_regions():
		print(
			"[REGION DEBUG] %s | owner=%s | active=%s | command=%s | active ships=%d | virtual garrison=%d | reinforcements=%s"
			% [
				region["region_id"],
				region["owner_faction"],
				region["active"],
				region["mothership_active"],
				region["active_enemy_count"],
				region["virtual_garrison"],
				region["reinforcement_enabled"]
			]
		)
