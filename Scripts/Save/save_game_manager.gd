extends Node

signal profile_initialized(success: bool, message: String)

const SAVE_VERSION: int = 1
const SAVE_PATH_TEMPLATE: String = "user://save_slot_%d.cfg"
const SAVE_SLOT_COUNT: int = 3


func _ready() -> void:
	if bool(get_tree().root.get_meta("chapter_one_mode", false)):
		set_process(false)
		set_process_input(false)
		return

	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_initialize_selected_profile")


func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return

	var key_event: InputEventKey = event as InputEventKey
	if not key_event.pressed or key_event.echo or key_event.keycode != KEY_F4:
		return

	get_viewport().set_input_as_handled()
	save_active_slot()


func save_active_slot() -> bool:
	var slot_index: int = _get_active_slot()
	var save_path: String = _get_slot_path(slot_index)
	if save_path.is_empty():
		push_warning("SAVE GAME: No profile is selected and all save slots are occupied.")
		_show_save_message("NO FREE SAVE PROFILE // SELECT A SLOT FROM THE MENU")
		return false

	var player: CharacterBody2D = _get_player()
	if player == null:
		push_error("SAVE GAME: Could not find the player ship.")
		return false

	if bool(player.get("is_destroyed")):
		push_warning("SAVE GAME: Cannot save a destroyed ship.")
		return false

	var save_transform: Transform2D = player.global_transform
	var saved_velocity: Vector2 = player.velocity
	var saved_ship_velocity: Vector2 = player.get("ship_velocity")
	var saved_throttle: float = float(player.get("throttle"))
	var saved_angular_velocity: float = float(player.get("angular_velocity"))
	var current_scene: Node = get_tree().current_scene
	if is_instance_valid(current_scene) and current_scene.has_method("leave_planet"):
		var departure_value: Variant = current_scene.get("departure_transform")
		if departure_value is Transform2D:
			save_transform = departure_value
			saved_velocity = Vector2.ZERO
			saved_ship_velocity = Vector2.ZERO
			saved_throttle = 0.0
			saved_angular_velocity = 0.0

	var config := ConfigFile.new()
	config.set_value("save", "version", SAVE_VERSION)
	config.set_value("save", "saved_at", Time.get_datetime_string_from_system())
	config.set_value("player", "position", save_transform.origin)
	config.set_value("player", "rotation", save_transform.get_rotation())
	config.set_value("player", "velocity", saved_velocity)
	config.set_value("player", "ship_velocity", saved_ship_velocity)
	config.set_value("player", "throttle", saved_throttle)
	config.set_value("player", "angular_velocity", saved_angular_velocity)
	config.set_value("player", "current_health", player.get("current_health"))
	config.set_value("player", "maximum_health", player.get("maximum_health"))
	config.set_value("player", "current_impact_integrity", player.get("current_impact_integrity"))
	config.set_value("player", "maximum_impact_integrity", player.get("maximum_impact_integrity"))
	config.set_value("player", "active_weapon", player.get("active_weapon"))

	config.set_value("economy", "credits", Economy.credits)
	config.set_value("economy", "ammunition", Economy.ammunition)
	config.set_value("economy", "maximum_ammunition", Economy.maximum_ammunition)
	config.set_value("economy", "rockets", Economy.rockets)
	config.set_value("economy", "maximum_rockets", Economy.maximum_rockets)
	config.set_value("economy", "repair_kits", Economy.repair_kits)
	config.set_value("economy", "purchased_powerups", Economy.purchased_powerups)
	config.set_value("economy", "unlocked_upgrades", Economy.unlocked_upgrades)

	config.set_value("exploration", "discovered_planets", ExplorationDatabase.discovered_planets)
	config.set_value("exploration", "waypoints", ExplorationDatabase.waypoints)
	config.set_value("exploration", "next_waypoint_number", ExplorationDatabase.next_waypoint_number)
	var region_manager := get_node_or_null("/root/RegionManager")
	if not is_instance_valid(region_manager) or not region_manager.has_method("get_persistent_state"):
		push_error("SAVE GAME: RegionManager is unavailable; profile was not written.")
		return false
	config.set_value(
		"regions",
		"regional_control",
		region_manager.call("get_persistent_state")
	)

	var error: Error = config.save(save_path)
	if error != OK:
		push_error("SAVE GAME: Could not write profile %02d (error %d)." % [slot_index, error])
		return false

	print("GAME SAVED TO SLOT %02d" % slot_index)
	_show_save_notice(slot_index)
	return true


func _initialize_selected_profile() -> void:
	var slot_index: int = _get_active_slot()
	var save_path: String = _get_slot_path(slot_index)
	if save_path.is_empty():
		profile_initialized.emit(false, "NO SAVE PROFILE SELECTED")
		return

	if not FileAccess.file_exists(save_path):
		Economy.reset_for_new_game()
		ExplorationDatabase.reset_for_new_game()
		var region_manager := get_node_or_null("/root/RegionManager")
		if is_instance_valid(region_manager) and region_manager.has_method("reset_for_new_game"):
			region_manager.call("reset_for_new_game")
		else:
			push_error("SAVE GAME: RegionManager is unavailable for new profile initialization.")
			profile_initialized.emit(false, "REGIONAL CONTROL COULD NOT BE INITIALIZED")
			return
		profile_initialized.emit(true, "NEW PILOT PROFILE READY")
		return

	var config := ConfigFile.new()
	var error: Error = config.load(save_path)
	if error != OK or not _is_valid_save(config):
		push_error("SAVE GAME: Profile %02d is unreadable or has an unsupported format." % slot_index)
		profile_initialized.emit(false, "SAVE PROFILE COULD NOT BE LOADED")
		return

	var player: CharacterBody2D = _get_player()
	if player == null:
		push_error("SAVE GAME: Could not restore profile; player ship was not found.")
		profile_initialized.emit(false, "PLAYER SHIP COULD NOT BE INITIALIZED")
		return

	_restore_economy(config)
	_restore_exploration(config)
	_restore_player(config, player)
	var region_manager := get_node_or_null("/root/RegionManager")
	if is_instance_valid(region_manager) and region_manager.has_method("restore_persistent_state"):
		region_manager.call(
			"restore_persistent_state",
			config.get_value("regions", "regional_control", {})
		)
	else:
		push_error("SAVE GAME: RegionManager is unavailable; regional state could not be restored.")
		profile_initialized.emit(false, "REGIONAL CONTROL COULD NOT BE RESTORED")
		return
	print("GAME LOADED FROM SLOT %02d" % slot_index)
	profile_initialized.emit(true, "SAVE PROFILE LOADED")


func _restore_economy(config: ConfigFile) -> void:
	Economy.maximum_ammunition = maxi(
		int(config.get_value("economy", "maximum_ammunition")),
		0
	)
	Economy.maximum_rockets = maxi(
		int(config.get_value("economy", "maximum_rockets")),
		0
	)
	Economy.credits = maxi(int(config.get_value("economy", "credits")), 0)
	Economy.ammunition = clampi(
		int(config.get_value("economy", "ammunition")),
		0,
		Economy.maximum_ammunition
	)
	Economy.rockets = clampi(
		int(config.get_value("economy", "rockets")),
		0,
		Economy.maximum_rockets
	)
	Economy.repair_kits = maxi(int(config.get_value("economy", "repair_kits")), 0)
	Economy.purchased_powerups = _string_array(config.get_value("economy", "purchased_powerups"))
	Economy.unlocked_upgrades = _string_array(config.get_value("economy", "unlocked_upgrades"))

	Economy.credits_changed.emit(Economy.credits)
	Economy.ammunition_changed.emit(Economy.ammunition)
	Economy.rockets_changed.emit(Economy.rockets)
	Economy.repair_kits_changed.emit(Economy.repair_kits)
	Economy.inventory_changed.emit()


func _restore_exploration(config: ConfigFile) -> void:
	ExplorationDatabase.discovered_planets = config.get_value(
		"exploration",
		"discovered_planets"
	)
	ExplorationDatabase.waypoints = config.get_value("exploration", "waypoints")
	ExplorationDatabase.next_waypoint_number = int(
		config.get_value("exploration", "next_waypoint_number")
	)
	ExplorationDatabase.discoveries_changed.emit()
	ExplorationDatabase.waypoints_changed.emit()


func _restore_player(config: ConfigFile, player: CharacterBody2D) -> void:
	player.set(
		"maximum_health",
		maxf(float(config.get_value("player", "maximum_health")), 1.0)
	)
	player.set(
		"maximum_impact_integrity",
		maxf(float(config.get_value("player", "maximum_impact_integrity")), 1.0)
	)
	player.global_position = config.get_value("player", "position")
	player.global_rotation = float(config.get_value("player", "rotation"))
	player.velocity = config.get_value("player", "velocity")
	player.set("ship_velocity", config.get_value("player", "ship_velocity"))
	player.set(
		"throttle",
		clampf(
			float(config.get_value("player", "throttle")),
			0.0,
			float(player.get("maximum_throttle"))
		)
	)
	player.set("angular_velocity", float(config.get_value("player", "angular_velocity")))
	player.set(
		"current_health",
		clampf(
			float(config.get_value("player", "current_health")),
			0.0,
			float(player.get("maximum_health"))
		)
	)
	player.set(
		"current_impact_integrity",
		clampf(
			float(config.get_value("player", "current_impact_integrity")),
			0.0,
			float(player.get("maximum_impact_integrity"))
		)
	)
	player.set("active_weapon", int(config.get_value("player", "active_weapon")))
	player.set("is_destroyed", false)

	player.call("update_ship_upgrades")
	player.emit_signal(
		"health_changed",
		player.get("current_health"),
		player.get("maximum_health")
	)
	player.emit_signal(
		"impact_integrity_changed",
		player.get("current_impact_integrity"),
		player.get("maximum_impact_integrity")
	)


func _get_player() -> CharacterBody2D:
	var player_node: Node = get_tree().get_first_node_in_group("player")
	if player_node is CharacterBody2D:
		return player_node as CharacterBody2D
	return null


func _show_save_notice(slot_index: int) -> void:
	_show_save_message("GAME SAVED // SLOT %02d" % slot_index)


func _show_save_message(message: String) -> void:
	var notice_layer := CanvasLayer.new()
	notice_layer.layer = 120
	get_tree().root.add_child(notice_layer)

	var notice := Label.new()
	notice.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	notice.offset_top = 24.0
	notice.offset_bottom = 58.0
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice.text = message
	notice.add_theme_color_override("font_color", Color("#54D9EC"))
	notice.add_theme_font_size_override("font_size", 18)
	notice_layer.add_child(notice)

	var tween := notice_layer.create_tween()
	tween.tween_interval(1.5)
	tween.tween_property(notice, "modulate:a", 0.0, 0.5)
	tween.tween_callback(notice_layer.queue_free)


func _get_active_slot() -> int:
	var root_slot: int = int(get_tree().root.get_meta("active_save_slot", 0))
	if root_slot >= 1 and root_slot <= SAVE_SLOT_COUNT:
		return root_slot

	var settings_slot: int = int(SettingsManager.get_meta("active_save_slot", 0))
	if settings_slot >= 1 and settings_slot <= SAVE_SLOT_COUNT:
		return settings_slot

	for slot_index: int in range(1, SAVE_SLOT_COUNT + 1):
		if not FileAccess.file_exists(_get_slot_path(slot_index)):
			get_tree().root.set_meta("active_save_slot", slot_index)
			SettingsManager.set_meta("active_save_slot", slot_index)
			return slot_index

	return 0


static func get_slot_summary(slot_index: int) -> Dictionary:
	var save_path: String = _get_slot_path(slot_index)
	if save_path.is_empty() or not FileAccess.file_exists(save_path):
		return {"exists": false, "valid": false}

	var config := ConfigFile.new()
	var error: Error = config.load(save_path)
	if error != OK or not _is_valid_save(config):
		return {"exists": true, "valid": false}

	return {
		"exists": true,
		"valid": true,
		"saved_at": String(config.get_value("save", "saved_at")),
		"credits": int(config.get_value("economy", "credits"))
	}


static func get_first_empty_slot() -> int:
	for slot_index: int in range(1, SAVE_SLOT_COUNT + 1):
		if not FileAccess.file_exists(_get_slot_path(slot_index)):
			return slot_index
	return 0


static func _get_slot_path(slot_index: int) -> String:
	if slot_index < 1 or slot_index > SAVE_SLOT_COUNT:
		return ""
	return SAVE_PATH_TEMPLATE % slot_index


static func _is_valid_save(config: ConfigFile) -> bool:
	if int(config.get_value("save", "version", -1)) != SAVE_VERSION:
		return false
	if typeof(config.get_value("save", "saved_at", null)) != TYPE_STRING:
		return false

	for key: String in ["position", "velocity", "ship_velocity"]:
		var vector_value: Variant = config.get_value("player", key, null)
		if typeof(vector_value) != TYPE_VECTOR2:
			return false
		if not is_finite(vector_value.x) or not is_finite(vector_value.y):
			return false

	for key: String in [
		"rotation", "throttle", "angular_velocity", "current_health",
		"maximum_health", "current_impact_integrity",
		"maximum_impact_integrity", "active_weapon"
	]:
		var numeric_value: Variant = config.get_value("player", key, null)
		if not _is_number(numeric_value) or not is_finite(float(numeric_value)):
			return false

	var max_health: float = float(config.get_value("player", "maximum_health"))
	var max_impact: float = float(config.get_value("player", "maximum_impact_integrity"))
	var current_health: float = float(config.get_value("player", "current_health"))
	var current_impact: float = float(config.get_value("player", "current_impact_integrity"))
	var active_weapon: int = int(config.get_value("player", "active_weapon"))
	if max_health <= 0.0 or current_health < 0.0 or current_health > max_health:
		return false
	if max_impact <= 0.0 or current_impact < 0.0 or current_impact > max_impact:
		return false
	if active_weapon < 0 or active_weapon > 1:
		return false

	for key: String in [
		"credits",
		"ammunition",
		"maximum_ammunition",
		"rockets",
		"maximum_rockets",
		"repair_kits"
	]:
		var economy_value: Variant = config.get_value("economy", key, null)
		if not _is_number(economy_value) or not is_finite(float(economy_value)):
			return false

	var maximum_ammunition: int = int(config.get_value("economy", "maximum_ammunition"))
	var maximum_rockets: int = int(config.get_value("economy", "maximum_rockets"))
	if maximum_ammunition < 0 or maximum_rockets < 0:
		return false
	if int(config.get_value("economy", "credits")) < 0:
		return false
	if int(config.get_value("economy", "ammunition")) < 0 or int(
		config.get_value("economy", "ammunition")
	) > maximum_ammunition:
		return false
	if int(config.get_value("economy", "rockets")) < 0 or int(
		config.get_value("economy", "rockets")
	) > maximum_rockets:
		return false
	if int(config.get_value("economy", "repair_kits")) < 0:
		return false

	var purchased_powerups: Variant = config.get_value("economy", "purchased_powerups", null)
	var unlocked_upgrades: Variant = config.get_value("economy", "unlocked_upgrades", null)
	if typeof(purchased_powerups) != TYPE_ARRAY:
		return false
	if typeof(unlocked_upgrades) != TYPE_ARRAY:
		return false
	for value: Variant in purchased_powerups:
		if not value is String:
			return false
	for value: Variant in unlocked_upgrades:
		if not value is String:
			return false

	if typeof(config.get_value("exploration", "discovered_planets", null)) != TYPE_DICTIONARY:
		return false
	if typeof(config.get_value("exploration", "waypoints", null)) != TYPE_DICTIONARY:
		return false
	var next_waypoint_number: Variant = config.get_value(
		"exploration",
		"next_waypoint_number",
		null
	)
	if not _is_number(next_waypoint_number) or not is_finite(float(next_waypoint_number)):
		return false
	if int(next_waypoint_number) < 1:
		return false

	return true


static func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT


func _string_array(values: Array) -> Array[String]:
	var result: Array[String] = []
	for value: Variant in values:
		if value is String:
			result.append(value)
	return result
