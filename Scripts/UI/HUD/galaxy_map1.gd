extends Control

# GALACTIC FRONTIER - GALAXY MAP REBUILT
# Godot 4.8
# Conventional star chart: map-first layout, restrained controls,
# selectable discovered planets, persistent named waypoints.
# Existing scene requirement: attach to GalaxyMap (Control).
# Optional child MapDisplay is not required; drawing is performed here.

signal map_opened
signal map_closed

const DB_PATH := "/root/ExplorationDatabase"
const BG := Color("#080614")
const MAP_BG := Color("#0B091A")
const PANEL := Color("#100D24")
const PANEL_HOVER := Color("#191536")
const LINE := Color("#393067")
const TEXT := Color("#E9E5FF")
const MUTED := Color("#AAA4C8")
const DIM := Color("#716B91")
const PURPLE := Color("#818CF8")
const ICE := Color("#55DDF2")
const GREEN := Color("#76D9A7")
const AMBER := Color("#F2C16F")
const RED := Color("#F07878")
const VIOLET := Color("#B39BEA")

@export var toggle_action: StringName = &"open_galaxy_map"
@export var start_open: bool = false
@export_range(0.0005, 0.1, 0.0005) var start_zoom: float = 0.012
@export_range(0.0005, 0.1, 0.0005) var min_zoom: float = 0.001
@export_range(0.01, 1.0, 0.005) var max_zoom: float = 0.18
@export var show_stars: bool = true
@export var show_grid: bool = false

@export_group("Territory Visuals")
@export_range(0.0, 0.35, 0.005) var territory_fill_opacity: float = 0.11
@export_range(0.5, 3.0, 0.1) var territory_border_width: float = 1.25
@export_range(0.0, 1.0, 0.01) var territory_glow_strength: float = 0.32
@export_range(0.0, 0.2, 0.005) var territory_texture_opacity: float = 0.035
@export var territory_scan_enabled: bool = true
@export_range(0.001, 0.2, 0.001) var territory_scan_speed: float = 0.035
@export_range(0.0, 0.2, 0.005) var territory_scan_opacity: float = 0.035

@export_group("Hologram / CRT Presentation")
@export var transparent_background: bool = true
@export_range(0.0, 1.0, 0.01) var backdrop_opacity: float = 0.20
@export_range(0.0, 1.0, 0.01) var map_opacity: float = 0.14
@export_range(0.1, 1.0, 0.01) var panel_opacity: float = 0.72
@export var crt_effect_enabled: bool = true
@export_range(2, 8, 1) var scanline_spacing: int = 4
@export_range(0.0, 0.15, 0.005) var scanline_strength: float = 0.035
@export_range(0.0, 0.2, 0.005) var sweep_strength: float = 0.055
@export_range(0.0, 0.15, 0.005) var phosphor_flicker_strength: float = 0.018
@export_range(1.0, 60.0, 1.0) var sweep_speed: float = 15.0
@export_range(0.0, 1.0, 0.01) var hologram_edge_strength: float = 0.32

@export_group("HUD Integration")
@export var hide_other_hud_when_open: bool = true
@export var hud_container_path: NodePath = NodePath("..")
@export var remove_waypoints_overlapping_player_on_open: bool = true
@export_range(0.0, 100.0, 0.5) var centered_waypoint_cleanup_radius: float = 2.0

var is_open := false
var database: Node
var player: Node2D
var player_spawn_position := Vector2.ZERO
var player_spawn_position_captured := false
var planets: Array[Dictionary] = []
var regions: Array[Dictionary] = []
var region_color_transitions: Dictionary = {}
var territory_borders: Array[Dictionary] = []
var contested_frontiers: Array[PackedVector2Array] = []
var region_texture_segments: Dictionary = {}
var region_scan_segments: Dictionary = {}
var live_planet_positions: Dictionary = {}
var live_planet_visuals: Dictionary = {}
var waypoints: Array[Dictionary] = []
var selected_type := ""
var selected_record: Dictionary = {}
var map_center := Vector2.ZERO
var zoom := 0.012
var dragging := false
var drag_origin := Vector2.ZERO
var center_origin := Vector2.ZERO
var last_pointer := Vector2.ZERO
var show_planets := true
var show_waypoints := true
var show_player := true
var show_route := true
var show_threat_heatmap := false
var show_military_markers := true
var left_panel_open := true
var right_panel_open := true
var create_dialog: ConfirmationDialog
var waypoint_name_edit: LineEdit
var rename_dialog: ConfirmationDialog
var rename_edit: LineEdit
var pending_world_position := Vector2.ZERO
var hovered_id := ""
var hit_cycle_signature := ""
var hit_cycle_index := 0
var hit_cycle_time := 0
var hovered_region_id := ""
var hovered_region_screen_position := Vector2.ZERO

# Hit regions are rebuilt during _draw and used by _gui_input.
var map_rect := Rect2()
var left_toggle_rect := Rect2()
var right_toggle_rect := Rect2()
var fit_rect := Rect2()
var center_rect := Rect2()
var layer_rects: Array[Rect2] = []
var planet_rows: Array[Rect2] = []
var waypoint_rows: Array[Rect2] = []
var rename_rect := Rect2()
var delete_rect := Rect2()
var clear_rect := Rect2()
var list_scroll := 0
var presentation_time := 0.0
var territory_scan_timer := 0.0
var capture_notification := ""
var capture_notification_until := 0

# Sibling HUD visibility is captured every time the map opens and restored
# exactly as it was when the map closes.
var sibling_hud_states: Array[Dictionary] = []

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	z_index = 100
	zoom = clampf(start_zoom, min_zoom, max_zoom)
	database = get_node_or_null(DB_PATH)
	_find_player()
	_build_dialogs()
	_connect_database()
	_refresh_data()
	_connect_region_manager()
	_refresh_region_data()
	visible = start_open
	is_open = start_open
	if is_open:
		_hide_sibling_hud()
		_remove_centered_waypoints()
		_refresh_data()
		_fit_planets_and_player()
	queue_redraw()

func _process(delta: float) -> void:
	if not is_instance_valid(player):
		_find_player()
	if is_open:
		_refresh_live_planet_positions()
		presentation_time += delta
		if territory_scan_enabled:
			territory_scan_timer -= delta
			if territory_scan_timer <= 0.0:
				territory_scan_timer = 0.14
				_update_territory_scan_segments()
	if is_open and not region_color_transitions.is_empty():
		var now := Time.get_ticks_msec()
		for region_id in region_color_transitions.keys():
			var transition: Dictionary = region_color_transitions[region_id]
			if now - int(transition["started_at"]) >= int(transition["duration"]):
				region_color_transitions.erase(region_id)
		queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return

	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return

	if key.keycode == KEY_ESCAPE and is_open:
		close_map()
		get_viewport().set_input_as_handled()
		return

	if key.is_action_pressed(toggle_action):
		if is_open:
			close_map()
		else:
			open_map()
		get_viewport().set_input_as_handled()
		return

	# Delete the selected waypoint directly from the keyboard as well as
	# through the DELETE WAYPOINT button in the information panel.
	# Ignore these shortcuts while a waypoint name dialog is being edited.
	if is_open and (key.keycode == KEY_DELETE or key.keycode == KEY_BACKSPACE):
		var dialog_open := (
			(is_instance_valid(create_dialog) and create_dialog.visible)
			or (is_instance_valid(rename_dialog) and rename_dialog.visible)
		)
		if dialog_open:
			return
		if selected_type == "waypoint" and not selected_record.is_empty():
			_delete_selected_waypoint()
			get_viewport().set_input_as_handled()

func open_map() -> void:
	if is_open:
		return
	is_open = true
	visible = true
	_refresh_data()
	_find_player()
	_hide_sibling_hud()
	_remove_centered_waypoints()
	_refresh_data()
	territory_scan_timer = 0.0
	show_planets = true
	_fit_planets_and_player()
	grab_focus()
	map_opened.emit()
	queue_redraw()

func close_map() -> void:
	if not is_open:
		return
	is_open = false
	dragging = false
	hovered_region_id = ""
	visible = false
	_restore_sibling_hud()
	map_closed.emit()

func _hide_sibling_hud() -> void:
	if not hide_other_hud_when_open:
		return

	# Restore a previous capture first, so repeated open/close cycles never
	# accumulate stale visibility states.
	_restore_sibling_hud()
	sibling_hud_states.clear()

	var hud_scope: Node = _resolve_hud_scope()
	if hud_scope == null:
		push_warning("GALAXY MAP: Could not find the HUD container. Set HUD Container Path to the node containing the map and other HUD elements.")
		return

	# Hide every visual sibling branch, including HUD scenes whose root is
	# a plain Node and whose CanvasLayer/Control is nested underneath it.
	_hide_hud_children_except_map(hud_scope)

	# Also search the PlayerShip subtree for separately-instanced HUD scenes.
	# This catches radar/ammo/health CanvasLayers placed beside the main HUD
	# container instead of inside it. The map and its ancestor chain are skipped.
	if is_instance_valid(player):
		_hide_known_hud_nodes(player)

	print("GALAXY MAP: Hid ", sibling_hud_states.size(), " other HUD visual branches.")
	if sibling_hud_states.is_empty():
		push_warning("GALAXY MAP: No other HUD visuals were found. Check HUD Container Path in the Inspector; it should point to the node containing GalaxyMap and the other HUDs (usually '..').")


func _resolve_hud_scope() -> Node:
	# Preferred: explicitly configured scope. In the usual hierarchy,
	# GalaxyMap is a child of PlayerShip/HUD, so ".." is the HUD container.
	if not hud_container_path.is_empty():
		var configured := get_node_or_null(hud_container_path)
		if configured != null and configured != self and configured.is_ancestor_of(self):
			var configured_name := configured.name.to_lower()
			if configured is CanvasLayer or configured is Control or configured_name.contains("hud"):
				return configured

	# Automatic lookup for common HUD root names.
	var node: Node = get_parent()
	while node != null:
		var normalized_name := node.name.to_lower()
		if normalized_name == "hud" or normalized_name == "playerhud" or normalized_name == "gamehud":
			return node
		node = node.get_parent()

	# A CanvasLayer ancestor is also a valid HUD scope.
	node = get_parent()
	while node != null:
		if node is CanvasLayer:
			return node
		node = node.get_parent()

	# Safe fallback: only use the direct parent if it is a GUI container.
	var parent_node := get_parent()
	if parent_node is CanvasLayer or parent_node is Control:
		return parent_node
	return null


func _is_known_hud_name(node_name: String) -> bool:
	var value := node_name.to_lower().replace("_", "").replace(" ", "")
	var tokens := [
		"explorationhud", "ammunitionhud", "inventoryhud",
		"hullintegrityhud", "healthhud", "radarhud", "radar",
		"ammohud", "weaponhud", "developerhud", "statushud",
		"crosshair", "targethud", "shipstatushud"
	]
	for token in tokens:
		if value.contains(token):
			return true
	return false


func _hide_known_hud_nodes(root: Node) -> void:
	for child in root.get_children():
		if child == self or child.is_ancestor_of(self):
			_hide_known_hud_nodes(child)
			continue
		if _is_known_hud_name(str(child.name)):
			_hide_visual_hud_branch(child)
		else:
			_hide_known_hud_nodes(child)


func _hide_hud_children_except_map(container: Node) -> void:
	for child in container.get_children():
		if child == self:
			continue

		# If this child contains the GalaxyMap, preserve that path and only
		# hide its other children.
		if child.is_ancestor_of(self):
			_hide_hud_children_except_map(child)
		else:
			_hide_visual_hud_branch(child)


func _hide_visual_hud_branch(node: Node) -> void:
	# CanvasLayer and CanvasItem are the actual renderable GUI roots.
	# Hiding the highest visual root hides all of its child controls.
	if node is CanvasLayer:
		var layer := node as CanvasLayer
		_capture_and_hide_visibility(layer, layer.visible)
		return

	if node is CanvasItem:
		var item := node as CanvasItem
		_capture_and_hide_visibility(item, item.visible)
		return

	# Some HUD scenes have a plain Node root. Search inside those wrappers.
	for child in node.get_children():
		_hide_visual_hud_branch(child)


func _capture_and_hide_visibility(node: Node, was_visible: bool) -> void:
	for state in sibling_hud_states:
		if state.get("node") == node:
			return

	sibling_hud_states.append({"node": node, "visible": was_visible})
	if node is CanvasLayer:
		(node as CanvasLayer).visible = false
	elif node is CanvasItem:
		(node as CanvasItem).visible = false


func _restore_sibling_hud() -> void:
	# Restore in reverse order in case visual roots are nested.
	for index in range(sibling_hud_states.size() - 1, -1, -1):
		var state: Dictionary = sibling_hud_states[index]
		var node: Variant = state.get("node", null)
		if not is_instance_valid(node):
			continue
		var was_visible: bool = bool(state.get("visible", true))
		if node is CanvasLayer:
			(node as CanvasLayer).visible = was_visible
		elif node is CanvasItem:
			(node as CanvasItem).visible = was_visible
	sibling_hud_states.clear()

func toggle_map() -> void:
	if is_open:
		close_map()
	else:
		open_map()

func _find_player() -> void:
	player = null
	for node in get_tree().get_nodes_in_group("player"):
		if node is Node2D:
			player = node as Node2D
			# Capture the actual starting position once. Spawn waypoints must be
			# cleaned against this position, not the ship's later moving position.
			if not player_spawn_position_captured:
				player_spawn_position = player.global_position
				player_spawn_position_captured = true
			return

func _connect_database() -> void:
	if not is_instance_valid(database):
		return
	if database.has_signal("discoveries_changed") and not database.is_connected("discoveries_changed", _on_database_changed):
		database.connect("discoveries_changed", _on_database_changed)
	if database.has_signal("waypoints_changed") and not database.is_connected("waypoints_changed", _on_database_changed):
		database.connect("waypoints_changed", _on_database_changed)

func _on_database_changed() -> void:
	_refresh_data()
	queue_redraw()

func _connect_region_manager() -> void:
	var region_manager := get_node_or_null("/root/RegionManager")
	if not is_instance_valid(region_manager):
		return
	if region_manager.has_signal("territories_changed"):
		var callback := Callable(self, "_on_territories_changed")
		if not region_manager.is_connected("territories_changed", callback):
			region_manager.connect("territories_changed", callback)
	if region_manager.has_signal("territory_captured"):
		var capture_callback := Callable(self, "_on_territory_captured")
		if not region_manager.is_connected("territory_captured", capture_callback):
			region_manager.connect("territory_captured", capture_callback)

func _on_territories_changed() -> void:
	_refresh_region_data()
	queue_redraw()

func _on_territory_captured(
	region_id: String,
	previous_owner: String,
	new_owner: String
) -> void:
	if previous_owner == new_owner:
		return
	region_color_transitions[region_id] = {
		"from": _region_owner_tint(previous_owner),
		"to": _region_owner_tint(new_owner),
		"started_at": Time.get_ticks_msec(),
		"duration": 3000
	}
	capture_notification = "%s // TERRITORY SECURED" % region_id.to_upper()
	capture_notification_until = Time.get_ticks_msec() + 3000
	queue_redraw()

func _refresh_region_data() -> void:
	var region_manager := get_node_or_null("/root/RegionManager")
	if not is_instance_valid(region_manager) or not region_manager.has_method("get_regions"):
		regions.clear()
		territory_borders.clear()
		contested_frontiers.clear()
		return
	var value: Variant = region_manager.call("get_regions")
	regions.clear()
	if value is Array:
		for region in value:
			if region is Dictionary:
				regions.append(region)
	if region_manager.has_method("get_territory_borders"):
		var border_value: Variant = region_manager.call("get_territory_borders")
		territory_borders.clear()
		if border_value is Array:
			for border in border_value:
				if border is Dictionary:
					territory_borders.append(border)
	_build_region_texture_cache()
	_build_contested_frontier_cache()
	for region in regions:
		var region_id := str(region.get("region_id", ""))
		region["texture_segments"] = region_texture_segments.get(
			region_id,
			PackedVector2Array()
		)
	if selected_type == "region":
		selected_record = _find_by_id(regions, str(selected_record.get("region_id", "")))
		if selected_record.is_empty():
			selected_type = ""
			selected_record.clear()

func _build_region_texture_cache() -> void:
	if not region_texture_segments.is_empty():
		return
	var region_manager := get_node_or_null("/root/RegionManager")
	if (
		not is_instance_valid(region_manager)
		or not region_manager.has_method("get_region_at_world_position")
	):
		return
	var sample_step := maxf(
		float(region_manager.get("territory_cell_size")) * 2.0,
		300.0
	)
	var grid_spacing := sample_step * 10.0
	for region in regions:
		var region_id := str(region.get("region_id", ""))
		var bounds: Rect2 = region.get("bounds", Rect2())
		if not bounds.has_area():
			continue
		var segments := PackedVector2Array()
		var first_y := ceilf(bounds.position.y / grid_spacing) * grid_spacing
		var y := first_y
		while y <= bounds.end.y:
			var previous := Vector2.ZERO
			var previous_inside := false
			var x := bounds.position.x
			while x <= bounds.end.x:
				var point := Vector2(x, y)
				var inside := str(region_manager.call(
					"get_region_at_world_position",
					point
				)) == region_id
				if inside and previous_inside:
					segments.append(previous)
					segments.append(point)
				previous = point
				previous_inside = inside
				x += sample_step
			y += grid_spacing

		var first_x := ceilf(bounds.position.x / grid_spacing) * grid_spacing
		var grid_x := first_x
		while grid_x <= bounds.end.x:
			var previous := Vector2.ZERO
			var previous_inside := false
			var grid_y := bounds.position.y
			while grid_y <= bounds.end.y:
				var point := Vector2(grid_x, grid_y)
				var inside := str(region_manager.call(
					"get_region_at_world_position",
					point
				)) == region_id
				if inside and previous_inside:
					segments.append(previous)
					segments.append(point)
				previous = point
				previous_inside = inside
				grid_y += sample_step
			grid_x += grid_spacing
		region_texture_segments[region_id] = segments


func _build_contested_frontier_cache() -> void:
	contested_frontiers.clear()
	var regions_by_id: Dictionary = {}
	for region in regions:
		regions_by_id[str(region.get("region_id", ""))] = region
	for border in territory_borders:
		var owner_a := str(border.get("owner_a", ""))
		var owner_b := str(border.get("owner_b", ""))
		if owner_a.is_empty() or owner_b.is_empty() or "__neutral__" in [owner_a, owner_b]:
			continue
		var region_a: Dictionary = regions_by_id.get(owner_a, {})
		var region_b: Dictionary = regions_by_id.get(owner_b, {})
		if region_a.is_empty() or region_b.is_empty():
			continue
		if str(region_a.get("owner_faction", "")) == str(region_b.get("owner_faction", "")):
			continue
		var points: Variant = border.get("points", PackedVector2Array())
		if not points is PackedVector2Array:
			continue
		var activity_a: Variant = region_a.get("military_activity", [])
		var activity_b: Variant = region_b.get("military_activity", [])
		var frontier_distance := maxf(
			float(region_a.get("activity_cell_size", 2200.0)),
			float(region_b.get("activity_cell_size", 2200.0))
		) * 1.5
		for index in range(0, points.size(), 2):
			var first: Vector2 = points[index]
			var second: Vector2 = points[index + 1]
			if (
				_has_actual_activity_near_frontier(
					activity_a,
					first,
					second,
					frontier_distance
				)
				or _has_actual_activity_near_frontier(
					activity_b,
					first,
					second,
					frontier_distance
				)
			):
				contested_frontiers.append(PackedVector2Array([first, second]))


func _has_actual_activity_near_frontier(
	activity: Variant,
	first: Vector2,
	second: Vector2,
	maximum_distance: float
) -> bool:
	if not activity is Array:
		return false
	for cell in activity:
		if not cell is Dictionary or bool(cell.get("estimated", false)):
			continue
		if int(cell.get("count", 0)) <= 0:
			continue
		var position: Variant = cell.get("position", null)
		if not position is Vector2:
			continue
		var nearest := Geometry2D.get_closest_point_to_segment(
			position,
			first,
			second
		)
		if position.distance_squared_to(nearest) <= maximum_distance * maximum_distance:
			return true
	return false

func _update_territory_scan_segments() -> void:
	region_scan_segments.clear()
	var region_manager := get_node_or_null("/root/RegionManager")
	if (
		not is_instance_valid(region_manager)
		or not region_manager.has_method("get_region_at_world_position")
	):
		return
	for region in regions:
		var region_id := str(region.get("region_id", ""))
		var bounds: Rect2 = region.get("bounds", Rect2())
		if not bounds.has_area():
			continue
		var scan_y := bounds.position.y + fposmod(
			presentation_time * territory_scan_speed,
			1.0
		) * bounds.size.y
		var sample_count := clampi(ceili(bounds.size.x / 250.0), 16, 160)
		var step := bounds.size.x / float(sample_count)
		var segments := PackedVector2Array()
		var previous := Vector2.ZERO
		var previous_inside := false
		for index in range(sample_count + 1):
			var point := Vector2(bounds.position.x + float(index) * step, scan_y)
			var inside := str(region_manager.call(
				"get_region_at_world_position",
				point
			)) == region_id
			if inside and previous_inside:
				segments.append(previous)
				segments.append(point)
			previous = point
			previous_inside = inside
		region_scan_segments[region_id] = segments

func _refresh_data() -> void:
	if not is_instance_valid(database):
		database = get_node_or_null(DB_PATH)
	if not is_instance_valid(database):
		return
	if database.has_method("get_discovered_planets"):
		var p: Variant = database.call("get_discovered_planets")
		if p is Array:
			planets.clear()
			for item in p:
				if item is Dictionary:
					planets.append(item)
	if database.has_method("get_waypoints"):
		var w: Variant = database.call("get_waypoints")
		waypoints.clear()
		if w is Array:
			for item in w:
				if item is Dictionary:
					waypoints.append(item)
		elif w is Dictionary:
			for item in w.values():
				if item is Dictionary:
					waypoints.append(item)
	_refresh_live_planet_positions()
	if selected_type == "planet":
		selected_record = _find_by_id(planets, str(selected_record.get("id", "")))
	elif selected_type == "waypoint":
		selected_record = _find_by_id(waypoints, str(selected_record.get("id", "")))
		if selected_record.is_empty():
			selected_type = ""
			selected_record.clear()
	elif selected_type == "region":
		_refresh_region_data()

func _refresh_live_planet_positions() -> void:
	live_planet_positions.clear()
	live_planet_visuals.clear()
	for planet: Node in get_tree().get_nodes_in_group("planets"):
		if not planet is Node2D:
			continue
		if not "planet_id" in planet:
			continue
		var planet_id := str(planet.get("planet_id"))
		if not planet_id.is_empty():
			var planet_node := planet as Node2D
			live_planet_positions[planet_id] = planet_node.global_position
			var sprite := planet_node.get_node_or_null("PlanetSprite") as Sprite2D
			if is_instance_valid(sprite) and sprite.texture != null:
				live_planet_visuals[planet_id] = {
					"texture": sprite.texture,
					"world_size": Vector2(sprite.texture.get_size()) * sprite.global_scale.abs()
				}

func _find_by_id(records: Array[Dictionary], item_id: String) -> Dictionary:
	for record in records:
		if str(record.get("id", record.get("region_id", ""))) == item_id:
			return record
	return {}

func _build_dialogs() -> void:
	create_dialog = ConfirmationDialog.new()
	create_dialog.title = "New navigation marker"
	create_dialog.dialog_text = "Name this waypoint"
	create_dialog.ok_button_text = "SAVE WAYPOINT"
	create_dialog.cancel_button_text = "CANCEL"
	waypoint_name_edit = LineEdit.new()
	waypoint_name_edit.placeholder_text = "Waypoint name"
	waypoint_name_edit.custom_minimum_size = Vector2(300, 38)
	create_dialog.add_child(waypoint_name_edit)
	add_child(create_dialog)
	create_dialog.confirmed.connect(_confirm_create_waypoint)

	rename_dialog = ConfirmationDialog.new()
	rename_dialog.title = "Rename waypoint"
	rename_dialog.ok_button_text = "SAVE"
	rename_dialog.cancel_button_text = "CANCEL"
	rename_edit = LineEdit.new()
	rename_edit.custom_minimum_size = Vector2(300, 38)
	rename_dialog.add_child(rename_edit)
	add_child(rename_dialog)
	rename_dialog.confirmed.connect(_confirm_rename_waypoint)

func _draw() -> void:
	if not is_open:
		return
	var s := get_viewport_rect().size
	# Keep the world visible behind the chart. Set transparent_background
	# to false in the Inspector for a fully opaque map screen.
	if transparent_background:
		draw_rect(Rect2(Vector2.ZERO, s), Color(BG, backdrop_opacity))
	else:
		draw_rect(Rect2(Vector2.ZERO, s), BG)
	_draw_header(s)
	_draw_map(s)
	_draw_left_panel(s)
	_draw_right_panel(s)
	_draw_footer(s)
	_draw_hologram_overlay(s)

func _draw_header(s: Vector2) -> void:
	draw_rect(Rect2(0, 0, s.x, 54), Color(Color("#100D24"), 0.82 if transparent_background else 1.0))
	draw_line(Vector2(0, 54), Vector2(s.x, 54), LINE, 1)
	draw_string(ThemeDB.fallback_font, Vector2(22, 23), "GALACTIC FRONTIER", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, TEXT)
	draw_string(ThemeDB.fallback_font, Vector2(22, 40), "STAR CHART", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, MUTED)
	draw_circle(Vector2(s.x - 166, 21), 3, GREEN)
	draw_string(ThemeDB.fallback_font, Vector2(s.x - 154, 24), "NAVIGATION ONLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, GREEN)
	draw_string(ThemeDB.fallback_font, Vector2(s.x - 22, 24), "M  CLOSE", HORIZONTAL_ALIGNMENT_RIGHT, -1, 9, MUTED)
	if Time.get_ticks_msec() < capture_notification_until:
		var notification_alpha := clampf(
			float(capture_notification_until - Time.get_ticks_msec()) / 450.0,
			0.0,
			1.0
		)
		draw_string(
			ThemeDB.fallback_font,
			Vector2(s.x * 0.5, 40),
			capture_notification,
			HORIZONTAL_ALIGNMENT_CENTER,
			420.0,
			9,
			Color(ICE, notification_alpha)
		)

func _layout(s: Vector2) -> void:
	var left_w := 218.0 if left_panel_open else 0.0
	var right_w := 248.0 if right_panel_open and not selected_record.is_empty() else 0.0
	var top := 54.0
	var bottom := 30.0
	map_rect = Rect2(Vector2(left_w, top), Vector2(maxf(100.0, s.x - left_w - right_w), maxf(100.0, s.y - top - bottom)))

func _draw_map(s: Vector2) -> void:
	_layout(s)
	draw_rect(map_rect, Color(MAP_BG, map_opacity if transparent_background else 1.0))
	_draw_stars(map_rect)
	if show_grid:
		_draw_grid(map_rect)
	_draw_sector_marks(map_rect)
	_draw_regions()
	if show_route:
		_draw_route(map_rect)
	if show_planets:
		for planet in planets:
			_draw_planet(planet)
	if show_waypoints:
		for waypoint in waypoints:
			_draw_waypoint(waypoint)
	if show_player and is_instance_valid(player):
		_draw_player(player.global_position, player.global_rotation)
	_draw_map_controls(s)
	_draw_region_legend()
	_draw_region_hover_tooltip()

func _world_to_screen(world: Vector2) -> Vector2:
	return map_rect.get_center() + (world - map_center) * zoom

func _screen_to_world(screen: Vector2) -> Vector2:
	return map_center + (screen - map_rect.get_center()) / zoom

func _record_position(record: Dictionary) -> Vector2:
	var center: Variant = record.get("center", null)
	if center is Vector2:
		return center
	if record.has("class"):
		var planet_position: Variant = live_planet_positions.get(
			str(record.get("id", "")),
			null
		)
		if planet_position is Vector2:
			return planet_position

	# Accept current and legacy waypoint coordinate layouts.
	var value: Variant = record.get(
		"position",
		record.get("galaxy_position", record.get("world_position", record.get("coordinates", null)))
	)
	if value is Vector2:
		return value
	if value is Vector2i:
		return Vector2(value)
	if value is Dictionary:
		var px: float = float(value.get("x", value.get("X", record.get("x", record.get("X", 0.0)))))
		var py: float = float(value.get("y", value.get("Y", record.get("y", record.get("Y", 0.0)))))
		return Vector2(px, py)
	if value is Array and value.size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	return Vector2(
		float(record.get("x", record.get("X", 0.0))),
		float(record.get("y", record.get("Y", 0.0)))
	)

func _planet_screen_position(record: Dictionary) -> Vector2:
	var actual := _world_to_screen(_record_position(record))
	# If a planet and the player's ship occupy the same point, offset only
	# the drawn marker so both remain visible. Its real coordinates are unchanged.
	if is_instance_valid(player):
		var ship_screen := _world_to_screen(player.global_position)
		if actual.distance_to(ship_screen) < 10.0:
			return actual + Vector2(17.0, -15.0)
	return actual

func _planet_display_size(record: Dictionary) -> Vector2:
	var visual: Variant = live_planet_visuals.get(str(record.get("id", "")), {})
	if visual is Dictionary:
		var world_size: Variant = visual.get("world_size", Vector2.ZERO)
		if world_size is Vector2:
			var screen_size: Vector2 = world_size * zoom
			return Vector2(maxf(screen_size.x, 12.0), maxf(screen_size.y, 12.0))
	return Vector2(16.0, 16.0)

func _remove_centered_waypoints() -> void:
	if not remove_waypoints_overlapping_player_on_open:
		return
	if not is_instance_valid(player) or not is_instance_valid(database):
		return

	# The reported unwanted markers are saved at the original ship spawn.
	# Use a practical cleanup radius so small spawn/physics offsets do not
	# leave those markers behind. This only runs when the map is opened.
	var cleanup_origin := player_spawn_position if player_spawn_position_captured else player.global_position
	var cleanup_radius := maxf(centered_waypoint_cleanup_radius, 120.0)
	var ids_to_remove: Array = []

	for waypoint in waypoints:
		var waypoint_position := _record_position(waypoint)
		if waypoint_position.distance_to(cleanup_origin) <= cleanup_radius:
			var waypoint_id: Variant = waypoint.get("id", null)
			if waypoint_id != null and not str(waypoint_id).strip_edges().is_empty():
				ids_to_remove.append(waypoint_id)

	var removed_count := 0
	for waypoint_id in ids_to_remove:
		if _delete_waypoint_id(waypoint_id):
			removed_count += 1

	if removed_count > 0:
		print("GALAXY MAP: Permanently removed %d saved waypoint(s) near the player spawn." % removed_count)
	else:
		_refresh_data()

func _fit_planets_and_player() -> void:
	# Opening the map frames known planets first instead of staring at the
	# player's position while distant discovered planets remain off-screen.
	var points: Array[Vector2] = []
	for planet in planets:
		points.append(_record_position(planet))
	if is_instance_valid(player):
		points.append(player.global_position)
	if points.is_empty():
		_center_on_player()
		return
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	map_center = bounds.get_center()
	_layout(get_viewport_rect().size)
	var usable := map_rect.size - Vector2(120.0, 120.0)
	var span := bounds.size + Vector2(1600.0, 1600.0)
	span.x = maxf(span.x, 1.0)
	span.y = maxf(span.y, 1.0)
	zoom = clampf(minf(usable.x / span.x, usable.y / span.y), min_zoom, max_zoom)
	queue_redraw()

func _draw_stars(rect: Rect2) -> void:
	if not show_stars:
		return
	var half := rect.size / (2.0 * zoom)
	var lo := map_center - half
	var hi := map_center + half
	var cell := maxf(450.0, maxf(rect.size.x, rect.size.y) / zoom / 16.0)
	for gx in range(floori(lo.x / cell) - 1, ceili(hi.x / cell) + 1):
		for gy in range(floori(lo.y / cell) - 1, ceili(hi.y / cell) + 1):
			var n := _noise(gx, gy, 11)
			if n < 0.38:
				continue
			var wp := Vector2((gx + _noise(gx, gy, 23)) * cell, (gy + _noise(gx, gy, 37)) * cell)
			var sp := _world_to_screen(wp)
			if rect.has_point(sp):
				var a := 0.16 + _noise(gx, gy, 49) * 0.42
				draw_circle(sp, 0.5 + _noise(gx, gy, 61) * 0.8, Color(0.72, 0.82, 0.92, a))

func _noise(x: int, y: int, seed: int) -> float:
	var n := sin(float(x) * 127.1 + float(y) * 311.7 + float(seed) * 74.7) * 43758.5453
	return n - floor(n)

func _draw_grid(rect: Rect2) -> void:
	var step := _nice_step(140.0 / zoom)
	var half := rect.size / (2.0 * zoom)
	var min_x := floorf((map_center.x - half.x) / step) * step
	var max_x := map_center.x + half.x
	var min_y := floorf((map_center.y - half.y) / step) * step
	var max_y := map_center.y + half.y
	var x := min_x
	while x <= max_x:
		var sx := _world_to_screen(Vector2(x, map_center.y)).x
		draw_line(Vector2(sx, rect.position.y), Vector2(sx, rect.end.y), Color(PURPLE, 0.075), 1)
		x += step
	var y := min_y
	while y <= max_y:
		var sy := _world_to_screen(Vector2(map_center.x, y)).y
		draw_line(Vector2(rect.position.x, sy), Vector2(rect.end.x, sy), Color(PURPLE, 0.075), 1)
		y += step

func _nice_step(value: float) -> float:
	var safe := maxf(value, 1.0)
	var power := pow(10.0, floor(log(safe) / log(10.0)))
	var n := safe / power
	if n < 1.5:
		return power
	if n < 3.5:
		return power * 2.0
	if n < 7.5:
		return power * 5.0
	return power * 10.0

func _draw_sector_marks(rect: Rect2) -> void:
	# Very light crosshair at the map origin; no dense tactical grid by default.
	var origin := _world_to_screen(Vector2.ZERO)
	if rect.has_point(origin):
		draw_line(Vector2(origin.x - 7, origin.y), Vector2(origin.x + 7, origin.y), Color(PURPLE, 0.16), 1)
		draw_line(Vector2(origin.x, origin.y - 7), Vector2(origin.x, origin.y + 7), Color(PURPLE, 0.16), 1)

func _draw_planet(record: Dictionary) -> void:
	var real_position := _world_to_screen(_record_position(record))
	var p := _planet_screen_position(record)
	var display_size := _planet_display_size(record)
	if not map_rect.grow(maxf(display_size.x, display_size.y) * 0.5).has_point(p):
		return
	var id := str(record.get("id", ""))
	var selected := selected_type == "planet" and str(selected_record.get("id", "")) == id
	var c := _planet_color(str(record.get("class", "")))
	var radius := maxf(display_size.x, display_size.y) * 0.5
	if p.distance_to(real_position) > 0.1:
		draw_line(real_position, p, Color(c, 0.55), 1.0)
	if selected:
		draw_circle(p, radius + 10.0, Color(c, 0.075))
		draw_arc(p, radius + 7.0, 0, TAU, 48, Color(c, 0.90), 1.5)
	var visual: Variant = live_planet_visuals.get(id, {})
	var texture: Texture2D
	if visual is Dictionary and visual.get("texture") is Texture2D:
		texture = visual.get("texture") as Texture2D
	if texture != null:
		draw_texture_rect(
			texture,
			Rect2(p - display_size * 0.5, display_size),
			false
		)
		draw_arc(p, radius, 0, TAU, 48, Color(c, 0.55), 1.0)
	else:
		draw_circle(p, radius, c)
		draw_circle(p, 1.8, Color("#EAF5FA"))
	if selected or zoom > 0.012:
		_draw_label(p + Vector2(9, -8), str(record.get("name", "Unnamed")), c, selected)

func _planet_color(kind: String) -> Color:
	var k := kind.to_lower()
	if "gas" in k or "giant" in k:
		return VIOLET
	if "ice" in k or "frozen" in k:
		return ICE
	if "volcan" in k or "lava" in k:
		return RED
	if "desert" in k or "arid" in k:
		return AMBER
	return Color("#A5B4FC")

func _draw_waypoint(record: Dictionary) -> void:
	var p := _world_to_screen(_record_position(record))
	if not map_rect.has_point(p):
		return
	var selected := selected_type == "waypoint" and str(selected_record.get("id", "")) == str(record.get("id", ""))
	var r := 5.0 if selected else 4.0
	var diamond := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
	draw_colored_polygon(diamond, AMBER)
	if selected:
		draw_arc(p, 12, 0, TAU, 32, AMBER, 1.2)
	if selected or zoom > 0.045:
		_draw_label(p + Vector2(9, 10), str(record.get("name", "Waypoint")), AMBER, selected)

func _draw_player(world: Vector2, rotation_value: float) -> void:
	var p := _world_to_screen(world)
	if not map_rect.has_point(p):
		return
	var forward := Vector2.UP.rotated(rotation_value)
	var side := forward.orthogonal()
	var pts := PackedVector2Array([p + forward * 9, p - forward * 6 + side * 5, p - forward * 3, p - forward * 6 - side * 5])
	draw_circle(p, 14, Color(GREEN, 0.045))
	draw_circle(p, 9, Color(GREEN, 0.055))
	draw_colored_polygon(pts, GREEN)

func _draw_regions() -> void:
	for region in regions:
		var mesh: Variant = region.get("mesh", null)
		var region_id := str(region.get("region_id", ""))
		var tint := _region_display_tint(region_id, str(region.get("owner_faction", "")))
		if mesh is ArrayMesh and mesh.get_surface_count() > 0:
			var map_transform := Transform2D(
				Vector2(zoom, 0.0),
				Vector2(0.0, zoom),
				map_rect.get_center() - map_center * zoom
			)
			draw_mesh(mesh, null, map_transform, Color(tint, territory_fill_opacity))
			if show_threat_heatmap:
				var threat_color := _threat_color(
					str(region.get("threat_level", "LOW"))
				)
				var threat_alpha := clampf(
					float(region.get("threat_score", 0.0)) / 30.0,
					0.025,
					0.19
				)
				draw_mesh(
					mesh,
					null,
					map_transform,
					Color(threat_color, threat_alpha)
				)

		if show_threat_heatmap:
			_draw_regional_activity_cells(region)

		var texture_segments: Variant = region.get("texture_segments", PackedVector2Array())
		if texture_segments is PackedVector2Array and territory_texture_opacity > 0.0:
			for index in range(0, texture_segments.size(), 2):
				var first := _world_to_screen(texture_segments[index])
				var second := _world_to_screen(texture_segments[index + 1])
				draw_line(
					first,
					second,
					Color(tint, territory_texture_opacity),
					0.75,
					true
				)

		var scan_segments: Variant = region_scan_segments.get(region_id, PackedVector2Array())
		if scan_segments is PackedVector2Array and territory_scan_opacity > 0.0:
			var scan_points := PackedVector2Array()
			for point in scan_segments:
				scan_points.append(_world_to_screen(point))
			if scan_points.size() >= 2:
				draw_multiline(
					scan_points,
					Color(tint.lightened(0.16), territory_scan_opacity),
					1.0,
					true
				)

	for border in territory_borders:
		var owner_a := str(border.get("owner_a", ""))
		var owner_b := str(border.get("owner_b", ""))
		var tint_a := _tint_for_region_id(owner_a)
		var tint_b := _tint_for_region_id(owner_b)
		var tint := tint_a.lerp(tint_b, 0.5)
		var selected := (
			selected_type == "region"
			and str(selected_record.get("region_id", "")) in [owner_a, owner_b]
		)
		var border_is_faction_frontier := tint_a != tint_b and owner_a != "__neutral__" and owner_b != "__neutral__"
		var capture_pulse := maxf(
			_capture_transition_strength(owner_a),
			_capture_transition_strength(owner_b)
		)
		var points: Variant = border.get("points", PackedVector2Array())
		if not points is PackedVector2Array:
			continue
		for index in range(0, points.size(), 2):
			var first := _world_to_screen(points[index])
			var second := _world_to_screen(points[index + 1])
			if not map_rect.grow(2.0).has_point(first) and not map_rect.grow(2.0).has_point(second):
				continue
			var frontier_emphasis := 1.45 if border_is_faction_frontier else 1.0
			var glow_alpha := territory_glow_strength * (
				0.08 + 0.05 * frontier_emphasis + capture_pulse * 0.16
			)
			if selected:
				glow_alpha *= 1.5
			draw_line(
				first,
				second,
				Color(tint, glow_alpha),
				territory_border_width + 4.0,
				true
			)
			draw_line(
				first,
				second,
				Color(tint.lightened(capture_pulse * 0.35), 0.78 + capture_pulse * 0.18 if selected else 0.62 + capture_pulse * 0.25),
				territory_border_width * (1.35 if selected or border_is_faction_frontier else 1.0),
				true
			)
			if capture_pulse > 0.0:
				draw_line(
					first,
					second,
					Color(ICE, capture_pulse * 0.52),
					territory_border_width + 0.7,
					true
				)

	for frontier in contested_frontiers:
		if frontier.size() < 2:
			continue
		var first := _world_to_screen(frontier[0])
		var second := _world_to_screen(frontier[1])
		if not map_rect.grow(4.0).has_point(first) and not map_rect.grow(4.0).has_point(second):
			continue
		var pulse := 0.55 + 0.35 * sin(presentation_time * 4.0)
		draw_line(first, second, Color(AMBER, pulse * 0.24), 4.0, true)
		draw_line(first, second, Color(AMBER, pulse), 1.7, true)

	_draw_region_labels()
	if show_military_markers:
		for region in regions:
			_draw_region_military_markers(region)


func _draw_region_labels() -> void:
	var ordered_regions := regions.duplicate()
	ordered_regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_id := str(a.get("region_id", ""))
		var b_id := str(b.get("region_id", ""))
		var a_priority := (
			2
			if a_id == hovered_region_id
			else 1
			if selected_type == "region"
			and a_id == str(selected_record.get("region_id", ""))
			else 0
		)
		var b_priority := (
			2
			if b_id == hovered_region_id
			else 1
			if selected_type == "region"
			and b_id == str(selected_record.get("region_id", ""))
			else 0
		)
		return a_priority > b_priority
	)
	var occupied_labels: Array[Rect2] = []
	for region in ordered_regions:
		var region_id := str(region.get("region_id", ""))
		var tint := _region_display_tint(region_id, str(region.get("owner_faction", "")))
		var label_position := _world_to_screen(
			region.get("label_position", region.get("center", Vector2.ZERO))
		)
		if not map_rect.grow(70.0).has_point(label_position):
			continue
		var region_name := str(region.get("name", "UNKNOWN REGION"))
		var owner_label := _region_control_label(
			str(region.get("owner_faction", ""))
		)
		var width := maxf(
			ThemeDB.fallback_font.get_string_size(
				region_name,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				9
			).x,
			ThemeDB.fallback_font.get_string_size(
				owner_label,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				7
			).x
		)
		var box_size := Vector2(width + 10.0, 25.0)
		var offsets := [
			Vector2(0.0, -20.0),
			Vector2(0.0, 26.0),
			Vector2(50.0, 0.0),
			Vector2(-50.0, 0.0)
		]
		var chosen_rect := Rect2()
		for offset in offsets:
			var candidate := Rect2(
				label_position + offset - Vector2(box_size.x * 0.5, 12.0),
				box_size
			)
			candidate = candidate.grow(2.0)
			if not map_rect.encloses(candidate):
				continue
			var overlaps := false
			for occupied in occupied_labels:
				if occupied.intersects(candidate):
					overlaps = true
					break
			if not overlaps:
				chosen_rect = candidate
				break
		if chosen_rect.size == Vector2.ZERO:
			continue
		occupied_labels.append(chosen_rect)
		var selected := (
			selected_type == "region"
			and region_id == str(selected_record.get("region_id", ""))
		)
		var hovered := region_id == hovered_region_id
		var label_origin := Vector2(
			chosen_rect.position.x + 2.0,
			chosen_rect.position.y + 12.0
		)
		draw_rect(chosen_rect, Color(BG, 0.55))
		draw_string(
			ThemeDB.fallback_font,
			label_origin,
			region_name,
			HORIZONTAL_ALIGNMENT_CENTER,
			chosen_rect.size.x - 4.0,
			9,
			Color(tint, 1.0 if selected or hovered else 0.88)
		)
		draw_string(
			ThemeDB.fallback_font,
			label_origin + Vector2(0.0, 11.0),
			owner_label,
			HORIZONTAL_ALIGNMENT_CENTER,
			chosen_rect.size.x - 4.0,
			7,
			Color(tint, 0.9 if selected or hovered else 0.7)
		)


func _draw_region_military_markers(region: Dictionary) -> void:
	var command_position: Variant = region.get(
		"mothership_position",
		region.get("center", null)
	)
	if command_position is Vector2:
		var marker := _world_to_screen(command_position)
		if map_rect.grow(12.0).has_point(marker):
			var command_status := str(region.get("mothership_status", "VIRTUAL"))
			if command_status == "DESTROYED":
				draw_line(marker + Vector2(-5, -5), marker + Vector2(5, 5), ICE, 1.8)
				draw_line(marker + Vector2(-5, 5), marker + Vector2(5, -5), ICE, 1.8)
			else:
				var status_color := RED if command_status == "ONLINE" else AMBER
				draw_circle(marker, 6.0, Color(status_color, 0.18))
				draw_arc(marker, 5.0, 0.0, TAU, 20, status_color, 1.5)
				draw_string(
					ThemeDB.fallback_font,
					marker + Vector2(-3.0, 3.0),
					"M",
					HORIZONTAL_ALIGNMENT_LEFT,
					-1.0,
					7,
					status_color
				)
			var alert_state := str(region.get("alert_state", "NORMAL"))
			if alert_state in ["UNDER_ATTACK", "COMMAND_THREATENED"]:
				var pulse := 0.6 + 0.4 * sin(presentation_time * 5.0)
				draw_arc(
					marker,
					10.0 + pulse * 2.0,
					0.0,
					TAU,
					24,
					Color(AMBER, pulse),
					1.5
				)

	var installations: Variant = region.get("installations", [])
	if not installations is Array:
		return
	for installation in installations:
		if not installation is Dictionary:
			continue
		if str(installation.get("installation_type", "")) == "mothership_command":
			continue
		var position: Variant = installation.get("world_position", null)
		if not position is Vector2:
			continue
		var point := _world_to_screen(position)
		if not map_rect.grow(10.0).has_point(point):
			continue
		var status := str(installation.get("operational_status", "offline")).to_lower()
		var color := (
			RED
			if status == "destroyed"
			else AMBER
			if status == "damaged"
			else ICE
			if status == "operational"
			else DIM
		)
		var diamond := PackedVector2Array([
			point + Vector2(0.0, -4.5),
			point + Vector2(4.5, 0.0),
			point + Vector2(0.0, 4.5),
			point + Vector2(-4.5, 0.0)
		])
		draw_colored_polygon(diamond, Color(color, 0.85))
		if hovered_region_id == str(region.get("region_id", "")) or (
			selected_type == "region"
			and str(selected_record.get("region_id", ""))
			== str(region.get("region_id", ""))
		):
			_draw_label(
				point + Vector2(7.0, 8.0),
				str(installation.get("display_name", "Installation")),
				color,
				false
			)


func _draw_regional_activity_cells(region: Dictionary) -> void:
	var activity: Variant = region.get("military_activity", [])
	if not activity is Array:
		return
	for cell in activity:
		if not cell is Dictionary:
			continue
		var position: Variant = cell.get("position", null)
		if not position is Vector2:
			continue
		var point := _world_to_screen(position)
		if not map_rect.has_point(point):
			continue
		var estimated := bool(cell.get("estimated", false))
		var status := str(cell.get("status", "PATROL"))
		var tint := (
			MUTED
			if estimated
			else RED
			if status == "ENGAGED"
			else AMBER
		)
		var intensity := clampf(float(cell.get("intensity", 0.0)), 0.0, 1.0)
		var pulse := 0.86 + 0.14 * sin(presentation_time * 3.0) if status == "ENGAGED" else 1.0
		var cell_size := float(region.get("activity_cell_size", 2200.0))
		var size := clampf(cell_size * zoom, 5.0, 28.0)
		var alpha := (0.24 + intensity * 0.52) * pulse
		if estimated:
			alpha *= 0.72
		draw_rect(
			Rect2(point - Vector2.ONE * size * 0.5, Vector2.ONE * size),
			Color(tint, alpha)
		)
		if estimated:
			draw_rect(
				Rect2(point - Vector2.ONE * size * 0.5, Vector2.ONE * size),
				Color(tint, 0.75),
				false,
				1.0
			)

func _capture_transition_strength(region_id: String) -> float:
	var transition: Variant = region_color_transitions.get(region_id, null)
	if not transition is Dictionary:
		return 0.0
	var duration := maxf(float(transition["duration"]), 1.0)
	var progress := clampf(
		float(Time.get_ticks_msec() - int(transition["started_at"])) / duration,
		0.0,
		1.0
	)
	return sin(progress * PI)

func _region_owner_tint(owner: String) -> Color:
	if owner == "enemy":
		return RED
	if owner == "player":
		return ICE
	return VIOLET

func _threat_color(threat_level: String) -> Color:
	match threat_level:
		"CRITICAL", "SEVERE":
			return RED
		"HIGH":
			return Color("#F08C62")
		"MODERATE":
			return AMBER
		_:
			return GREEN

func _region_display_tint(region_id: String, owner: String) -> Color:
	var transition: Variant = region_color_transitions.get(region_id, null)
	if not transition is Dictionary:
		return _region_owner_tint(owner)
	var duration := maxf(float(transition["duration"]), 1.0)
	var elapsed := float(Time.get_ticks_msec() - int(transition["started_at"]))
	var from_tint: Color = transition["from"]
	var to_tint: Color = transition["to"]
	return from_tint.lerp(to_tint, clampf(elapsed / duration, 0.0, 1.0))

func _tint_for_region_id(region_id: String) -> Color:
	if region_id == "__neutral__":
		return Color("#625D78")
	for region in regions:
		if str(region.get("region_id", "")) == region_id:
			return _region_display_tint(
				region_id,
				str(region.get("owner_faction", ""))
			)
	return Color("#625D78")

func _draw_region_legend() -> void:
	var legend_position := Vector2(map_rect.position.x + 12.0, map_rect.end.y - 56.0)
	draw_rect(Rect2(legend_position, Vector2(280.0, 46.0)), Color(PANEL, 0.82))
	draw_rect(Rect2(legend_position, Vector2(280.0, 46.0)), Color(LINE, 0.9), false, 1.0)
	draw_rect(Rect2(legend_position + Vector2(9.0, 9.0), Vector2(10.0, 10.0)), Color(RED, 0.8))
	draw_string(ThemeDB.fallback_font, legend_position + Vector2(24.0, 18.0), "ENEMY CONTROL", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 8, RED)
	draw_rect(Rect2(legend_position + Vector2(136.0, 9.0), Vector2(10.0, 10.0)), Color(ICE, 0.8))
	draw_string(ThemeDB.fallback_font, legend_position + Vector2(151.0, 18.0), "PLAYER CONTROL", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 8, ICE)
	draw_circle(legend_position + Vector2(14.0, 34.0), 3.0, RED)
	draw_string(ThemeDB.fallback_font, legend_position + Vector2(24.0, 37.0), "THREAT", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 7, MUTED)
	draw_rect(Rect2(legend_position + Vector2(88.0, 31.0), Vector2(7.0, 7.0)), Color(AMBER, 0.8))
	draw_string(ThemeDB.fallback_font, legend_position + Vector2(100.0, 37.0), "ACTIVE UNITS", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 7, MUTED)
	draw_rect(Rect2(legend_position + Vector2(192.0, 30.0), Vector2(8.0, 8.0)), Color(MUTED, 0.25), false, 1.0)
	draw_string(ThemeDB.fallback_font, legend_position + Vector2(205.0, 37.0), "ESTIMATED", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 7, MUTED)


func _draw_region_hover_tooltip() -> void:
	if hovered_region_id.is_empty():
		return
	var region := _find_by_id(regions, hovered_region_id)
	if region.is_empty():
		return
	var box_size := Vector2(minf(222.0, maxf(80.0, map_rect.size.x - 8.0)), 76.0)
	var box_position := hovered_region_screen_position + Vector2(14.0, 14.0)
	if box_position.x + box_size.x > map_rect.end.x:
		box_position.x = hovered_region_screen_position.x - box_size.x - 14.0
	if box_position.y + box_size.y > map_rect.end.y:
		box_position.y = hovered_region_screen_position.y - box_size.y - 14.0
	box_position.x = clampf(
		box_position.x,
		map_rect.position.x + 4.0,
		map_rect.end.x - box_size.x - 4.0
	)
	box_position.y = clampf(
		box_position.y,
		map_rect.position.y + 4.0,
		map_rect.end.y - box_size.y - 4.0
	)
	var box := Rect2(box_position, box_size)
	var threat_color := _threat_color(str(region.get("threat_level", "LOW")))
	draw_rect(box, Color(PANEL, 0.96))
	draw_rect(box, Color(threat_color, 0.72), false, 1.0)
	draw_string(
		ThemeDB.fallback_font,
		box_position + Vector2(10.0, 17.0),
		str(region.get("name", "UNKNOWN REGION")).to_upper().left(25),
		HORIZONTAL_ALIGNMENT_LEFT,
		box_size.x - 18.0,
		10,
		TEXT
	)
	var estimate_label := " EST." if bool(region.get("threat_is_estimate", true)) else ""
	draw_string(
		ThemeDB.fallback_font,
		box_position + Vector2(10.0, 37.0),
		"THREAT  %s%s" % [str(region.get("threat_level", "LOW")), estimate_label],
		HORIZONTAL_ALIGNMENT_LEFT,
		box_size.x - 18.0,
		8,
		threat_color
	)
	draw_string(
		ThemeDB.fallback_font,
		box_position + Vector2(10.0, 55.0),
		"ACTIVE SHIPS  %d   //   %s"
		% [
			int(region.get("actual_active_ship_count", 0)),
			str(region.get("alert_state", "NORMAL")).replace("_", " ")
		],
		HORIZONTAL_ALIGNMENT_LEFT,
		box_size.x - 18.0,
		8,
		MUTED
	)

func _draw_label(p: Vector2, label: String, color: Color, selected: bool) -> void:
	var text_value := label.left(22)
	var font_size := 11 if selected else 10
	var width := ThemeDB.fallback_font.get_string_size(text_value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var r := Rect2(p, Vector2(width + 8, 18))
	if r.end.x > map_rect.end.x:
		r.position.x = p.x - width - 12
	draw_rect(r, Color(BG, 0.52 if transparent_background else 0.90))
	if selected:
		draw_rect(Rect2(r.position, Vector2(2, r.size.y)), color)
	draw_string(ThemeDB.fallback_font, r.position + Vector2(5, 13), text_value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, TEXT if selected else color)

func _draw_route(rect: Rect2) -> void:
	if not is_instance_valid(player) or selected_record.is_empty():
		return
	var a := _world_to_screen(player.global_position)
	var b := _world_to_screen(_record_position(selected_record))
	if not rect.has_point(a):
		return
	var end := b
	if not rect.has_point(end):
		var d := b - a
		var t := INF
		if absf(d.x) > 0.001:
			t = minf(t, ((rect.end.x if d.x > 0 else rect.position.x) - a.x) / d.x)
		if absf(d.y) > 0.001:
			t = minf(t, ((rect.end.y if d.y > 0 else rect.position.y) - a.y) / d.y)
		end = a + d * maxf(t, 0.0)
	draw_line(a, end, Color(AMBER, 0.55), 1.4)
	var length := a.distance_to(end)
	if length > 8:
		var dir := (end - a).normalized()
		var dist := 0.0
		while dist < length:
			draw_circle(a + dir * dist, 1.2, AMBER)
			dist += 9.0

func _draw_map_controls(s: Vector2) -> void:
	fit_rect = Rect2(Vector2(map_rect.end.x - 88, 66), Vector2(72, 27))
	center_rect = Rect2(Vector2(map_rect.end.x - 88, 99), Vector2(72, 27))
	_draw_small_button(fit_rect, "FIT ALL")
	_draw_small_button(center_rect, "CENTER")

func _draw_small_button(r: Rect2, label: String) -> void:
	draw_rect(r, Color(PANEL, 0.48 if transparent_background else 0.96))
	draw_rect(r, LINE, false, 1)
	draw_string(ThemeDB.fallback_font, r.position + Vector2(10, 18), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, MUTED)

func _draw_left_panel(s: Vector2) -> void:
	if not left_panel_open:
		left_toggle_rect = Rect2(Vector2(8, 66), Vector2(32, 30))
		_draw_small_button(left_toggle_rect, "LIST")
		return
	var r := Rect2(Vector2.ZERO, Vector2(218, s.y))
	draw_rect(r, Color(PANEL, panel_opacity if transparent_background else 1.0))
	draw_line(Vector2(r.end.x, 54), Vector2(r.end.x, s.y - 30), LINE, 1)
	draw_string(ThemeDB.fallback_font, Vector2(18, 83), "CHART", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, TEXT)
	draw_string(ThemeDB.fallback_font, Vector2(18, 101), "%d DISCOVERED  ·  %d WAYPOINTS" % [planets.size(), waypoints.size()], HORIZONTAL_ALIGNMENT_LEFT, -1, 8, MUTED)
	left_toggle_rect = Rect2(Vector2(184, 62), Vector2(24, 28))
	_draw_small_button(left_toggle_rect, "‹")
	var layer_y := 130.0
	layer_rects.clear()
	var labels := [
		"Planets",
		"Waypoints",
		"Player position",
		"Route to selection",
		"Threat heatmap",
		"Military markers"
	]
	var states := [
		show_planets,
		show_waypoints,
		show_player,
		show_route,
		show_threat_heatmap,
		show_military_markers
	]
	var colors := [PURPLE, AMBER, GREEN, MUTED, RED, ICE]
	for i in range(labels.size()):
		var row := Rect2(Vector2(14, layer_y + i * 30), Vector2(190, 27))
		layer_rects.append(row)
		draw_rect(row, Color(PANEL_HOVER, 0.55) if states[i] else Color(BG, 0.22))
		draw_circle(row.position + Vector2(12, 13.5), 3, colors[i] if states[i] else DIM)
		draw_string(ThemeDB.fallback_font, row.position + Vector2(24, 18), labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, TEXT if states[i] else MUTED)
		draw_string(ThemeDB.fallback_font, row.position + Vector2(179, 18), "●" if states[i] else "○", HORIZONTAL_ALIGNMENT_RIGHT, -1, 9, colors[i] if states[i] else DIM)
	var py := 330.0
	draw_line(Vector2(14, py - 15), Vector2(204, py - 15), LINE, 1)
	draw_string(ThemeDB.fallback_font, Vector2(18, py), "DISCOVERED WORLDS", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, MUTED)
	planet_rows.clear()
	var visible_planets := mini(7, maxi(0, planets.size() - list_scroll))
	for i in range(visible_planets):
		var index := list_scroll + i
		var rec := planets[index]
		var row := Rect2(Vector2(12, py + 10 + i * 29), Vector2(194, 25))
		planet_rows.append(row)
		var chosen := selected_type == "planet" and str(selected_record.get("id", "")) == str(rec.get("id", ""))
		if chosen:
			draw_rect(row, Color(PURPLE, 0.10))
		draw_circle(row.position + Vector2(10, 12), 3.5, _planet_color(str(rec.get("class", ""))))
		draw_string(ThemeDB.fallback_font, row.position + Vector2(22, 16), str(rec.get("name", "Unknown" )).left(22), HORIZONTAL_ALIGNMENT_LEFT, 165, 9, TEXT if chosen else MUTED)
	var wy := py + 10 + visible_planets * 29 + 22
	draw_line(Vector2(14, wy - 10), Vector2(204, wy - 10), LINE, 1)
	draw_string(ThemeDB.fallback_font, Vector2(18, wy + 5), "SAVED WAYPOINTS", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, MUTED)
	waypoint_rows.clear()
	var remaining := maxf(0.0, s.y - wy - 92.0)
	var max_rows := mini(6, int(floor(float(remaining) / 28.0)))
	for i in range(mini(max_rows, waypoints.size())):
		var rec := waypoints[i]
		var row := Rect2(Vector2(12, wy + 13 + i * 28), Vector2(194, 24))
		waypoint_rows.append(row)
		var chosen := selected_type == "waypoint" and str(selected_record.get("id", "")) == str(rec.get("id", ""))
		if chosen:
			draw_rect(row, Color(AMBER, 0.10))
		draw_circle(row.position + Vector2(10, 12), 3.5, AMBER)
		draw_string(ThemeDB.fallback_font, row.position + Vector2(22, 16), str(rec.get("name", "Waypoint")).left(22), HORIZONTAL_ALIGNMENT_LEFT, 165, 9, TEXT if chosen else MUTED)

func _draw_right_panel(s: Vector2) -> void:
	if not right_panel_open or selected_record.is_empty():
		right_toggle_rect = Rect2()
		return
	var x := s.x - 250
	var r := Rect2(Vector2(x, 54), Vector2(250, s.y - 84))
	draw_rect(r, Color(PANEL, panel_opacity if transparent_background else 1.0))
	draw_line(Vector2(x, 54), Vector2(x, s.y - 30), LINE, 1)
	right_toggle_rect = Rect2(Vector2(x + 214, 62), Vector2(26, 28))
	_draw_small_button(right_toggle_rect, "×")
	if selected_type == "region":
		_draw_region_information_panel(x)
		return
	var kind := "PLANET" if selected_type == "planet" else "WAYPOINT"
	var accent := _planet_color(str(selected_record.get("class", ""))) if selected_type == "planet" else AMBER
	draw_string(ThemeDB.fallback_font, Vector2(x + 18, 91), kind, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, accent)
	draw_string(ThemeDB.fallback_font, Vector2(x + 18, 121), str(selected_record.get("name", "UNKNOWN")).to_upper().left(24), HORIZONTAL_ALIGNMENT_LEFT, 220, 16, TEXT)
	draw_line(Vector2(x + 18, 141), Vector2(x + 230, 141), LINE, 1)
	var pos := _record_position(selected_record)
	draw_string(ThemeDB.fallback_font, Vector2(x + 18, 166), "GALACTIC COORDINATES", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, MUTED)
	draw_string(ThemeDB.fallback_font, Vector2(x + 18, 190), "X   %.1f" % pos.x, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, TEXT)
	draw_string(ThemeDB.fallback_font, Vector2(x + 18, 212), "Y   %.1f" % pos.y, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, TEXT)
	if selected_type == "planet":
		draw_string(ThemeDB.fallback_font, Vector2(x + 18, 250), "CLASS", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, MUTED)
		draw_string(ThemeDB.fallback_font, Vector2(x + 18, 270), str(selected_record.get("class", "Unknown")).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, accent)
	if is_instance_valid(player):
		var distance := player.global_position.distance_to(pos)
		draw_string(ThemeDB.fallback_font, Vector2(x + 18, 310), "DISTANCE FROM VESSEL", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, MUTED)
		draw_string(ThemeDB.fallback_font, Vector2(x + 18, 335), _format_distance(distance), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, accent)
	var by := s.y - 132
	if selected_type == "waypoint":
		rename_rect = Rect2(Vector2(x + 16, by), Vector2(218, 30))
		delete_rect = Rect2(Vector2(x + 16, by + 38), Vector2(218, 30))
		_draw_action(rename_rect, "RENAME WAYPOINT", PURPLE)
		_draw_action(delete_rect, "DELETE WAYPOINT", RED)
	else:
		clear_rect = Rect2(Vector2(x + 16, by), Vector2(218, 30))
		_draw_action(clear_rect, "CLEAR SELECTION", MUTED)

func _draw_region_information_panel(x: float) -> void:
	rename_rect = Rect2()
	delete_rect = Rect2()
	clear_rect = Rect2()
	var region_id := str(selected_record.get("region_id", "UNKNOWN"))
	var region_name := str(selected_record.get("name", "UNKNOWN REGION")).to_upper()
	var owner := str(selected_record.get("owner_faction", "enemy"))
	var is_player_controlled := owner == "player"
	var is_enemy_controlled := owner == "enemy"
	var accent := ICE if is_player_controlled else RED if is_enemy_controlled else VIOLET
	var command_status := str(
		selected_record.get("mothership_status", "NOT_ASSIGNED")
	).replace("_", " ")
	var threat_level := str(selected_record.get("threat_level", "LOW"))
	var threat_suffix := " / ESTIMATE" if bool(
		selected_record.get("threat_is_estimate", true)
	) else ""
	var maximum_health := float(
		selected_record.get("mothership_maximum_health", -1.0)
	)
	var health_status := "UNAVAILABLE"
	if maximum_health > 0.0:
		health_status = "%.0f / %.0f" % [
			float(selected_record.get("mothership_health", 0.0)),
			maximum_health
		]
	var installations: Variant = selected_record.get("installations", [])
	var installation_count: int = installations.size() if installations is Array else 0
	var activity: Variant = selected_record.get("military_activity", [])
	var hotspot_count: int = activity.size() if activity is Array else 0
	draw_string(ThemeDB.fallback_font, Vector2(x + 18, 91), "REGIONAL COMMAND", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, accent)
	draw_string(ThemeDB.fallback_font, Vector2(x + 18, 121), region_name.left(26), HORIZONTAL_ALIGNMENT_LEFT, 220, 14, TEXT)
	draw_line(Vector2(x + 18, 141), Vector2(x + 230, 141), LINE, 1)

	var details: Array[String] = [
		"ID  " + region_id,
		"CONTROL  " + _region_control_label(owner),
		"COMMAND  " + command_status,
		"REINFORCEMENTS  " + ("ACTIVE" if bool(selected_record.get("reinforcement_enabled", false)) else "DISABLED"),
		"ALERT  " + str(selected_record.get("alert_state", "NORMAL")).replace("_", " "),
		"THREAT  %s%s" % [threat_level, threat_suffix],
		"ACTIVE FIGHTERS  %d" % int(selected_record.get("actual_active_ship_count", 0)),
		"VIRTUAL GARRISON  EST. %d" % int(selected_record.get("virtual_garrison", 0)),
		"MILITARY STRENGTH  EST. %d" % int(selected_record.get("military_strength_estimate", 0)),
		"COMMAND HULL  " + health_status,
		"STRATEGIC VALUE  %d / 5" % int(selected_record.get("strategic_importance", 0)),
		"ACTIVITY CELLS  %d" % hotspot_count,
		"INSTALLATIONS  %d" % installation_count
	]
	for index in range(details.size()):
		var row_y := 162.0 + float(index) * 21.0
		var row_color := MUTED
		if index == 1:
			row_color = accent
		elif index == 2 and command_status == "DESTROYED":
			row_color = ICE
		elif index == 5:
			row_color = _threat_color(threat_level)
		draw_string(
			ThemeDB.fallback_font,
			Vector2(x + 18, row_y),
			details[index],
			HORIZONTAL_ALIGNMENT_LEFT,
			216.0,
			8,
			row_color
		)
	var installation_y := 162.0 + float(details.size()) * 21.0 + 12.0
	if installations is Array and not installations.is_empty():
		draw_line(
			Vector2(x + 18, installation_y - 8.0),
			Vector2(x + 230, installation_y - 8.0),
			LINE,
			1
		)
		for index in range(mini(3, installations.size())):
			var installation: Variant = installations[index]
			if not installation is Dictionary:
				continue
			var status := str(
				installation.get("operational_status", "offline")
			).to_upper()
			draw_string(
				ThemeDB.fallback_font,
				Vector2(x + 18, installation_y + float(index) * 18.0),
				"%s  //  %s" % [
					str(installation.get("display_name", "INSTALLATION")).left(15),
					status
				],
				HORIZONTAL_ALIGNMENT_LEFT,
				216.0,
				7,
				MUTED
			)
		installation_y += float(mini(3, installations.size())) * 18.0
	var status_y := installation_y + 13.0
	draw_line(Vector2(x + 18, status_y), Vector2(x + 230, status_y), LINE, 1)
	draw_string(
		ThemeDB.fallback_font,
		Vector2(x + 18, status_y + 22.0),
		"STATUS  " + (
			"OCCUPIED"
			if is_player_controlled
			else "UNDER ENEMY OCCUPATION"
			if is_enemy_controlled
			else "HELD BY " + owner.to_upper().replace("_", " ")
		),
		HORIZONTAL_ALIGNMENT_LEFT,
		220.0,
		8,
		accent
	)


func _region_control_label(owner: String) -> String:
	if owner == "player":
		return "PLAYER CONTROLLED"
	if owner == "enemy":
		return "ENEMY CONTROLLED"
	return owner.to_upper().replace("_", " ") + " CONTROLLED"

func _draw_action(r: Rect2, label: String, color: Color) -> void:
	draw_rect(r, Color(color, 0.075))
	draw_rect(r, Color(color, 0.32), false, 1)
	draw_string(ThemeDB.fallback_font, r.position + Vector2(10, 20), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, color)

func _draw_footer(s: Vector2) -> void:
	draw_rect(Rect2(0, s.y - 30, s.x, 30), Color(Color("#100D24"), 0.82 if transparent_background else 1.0))
	draw_line(Vector2(0, s.y - 30), Vector2(s.x, s.y - 30), LINE, 1)
	draw_string(ThemeDB.fallback_font, Vector2(18, s.y - 11), "LEFT CLICK  SELECT     RIGHT CLICK  NEW WAYPOINT     MIDDLE DRAG  PAN     WHEEL  ZOOM", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, MUTED)
	draw_string(ThemeDB.fallback_font, Vector2(s.x - 18, s.y - 11), "%.3fx" % zoom, HORIZONTAL_ALIGNMENT_RIGHT, -1, 9, DIM)

func _draw_left_panel_unused(_s: Vector2) -> void:
	pass


# ============================================================
# HOLOGRAM / CRT DISPLAY PASS
# Subtle scanlines, phosphor sweep and edge illumination.
# The pass is deliberately low contrast to preserve readability.
# ============================================================

func _draw_hologram_overlay(s: Vector2) -> void:
	if not crt_effect_enabled:
		return

	var flicker := 1.0 - absf(sin(presentation_time * 2.15)) * phosphor_flicker_strength
	var line_color := Color(PURPLE, scanline_strength * flicker)
	var spacing := maxi(scanline_spacing, 2)

	# Fine CRT scanlines across the entire map display.
	for y in range(1, int(s.y), spacing):
		draw_line(
			Vector2(0.0, float(y)),
			Vector2(s.x, float(y)),
			line_color,
			1.0
		)

	# A slowly moving phosphor sweep across the chart only.
	if map_rect.size.x > 0.0 and map_rect.size.y > 0.0 and sweep_strength > 0.0:
		var sweep_y := map_rect.position.y + fposmod(presentation_time * sweep_speed, map_rect.size.y)
		var sweep_alpha := sweep_strength * flicker
		draw_line(
			Vector2(map_rect.position.x, sweep_y - 2.0),
			Vector2(map_rect.end.x, sweep_y - 2.0),
			Color(PURPLE, sweep_alpha * 0.18),
			3.0
		)
		draw_line(
			Vector2(map_rect.position.x, sweep_y),
			Vector2(map_rect.end.x, sweep_y),
			Color(PURPLE, sweep_alpha),
			1.0
		)
		draw_line(
			Vector2(map_rect.position.x, sweep_y + 2.0),
			Vector2(map_rect.end.x, sweep_y + 2.0),
			Color(PURPLE, sweep_alpha * 0.12),
			2.0
		)

	# Thin holographic chart outline and restrained corner brackets.
	var edge_alpha := hologram_edge_strength * flicker
	draw_rect(map_rect, Color(PURPLE, edge_alpha * 0.25), false, 1.0)
	var bracket := 13.0
	var edge := Color(PURPLE, edge_alpha)

	# Top-left and top-right.
	draw_line(map_rect.position, map_rect.position + Vector2(bracket, 0.0), edge, 1.0)
	draw_line(map_rect.position, map_rect.position + Vector2(0.0, bracket), edge, 1.0)
	draw_line(Vector2(map_rect.end.x, map_rect.position.y), Vector2(map_rect.end.x - bracket, map_rect.position.y), edge, 1.0)
	draw_line(Vector2(map_rect.end.x, map_rect.position.y), Vector2(map_rect.end.x, map_rect.position.y + bracket), edge, 1.0)

	# Bottom-left and bottom-right.
	draw_line(Vector2(map_rect.position.x, map_rect.end.y), Vector2(map_rect.position.x + bracket, map_rect.end.y), edge, 1.0)
	draw_line(Vector2(map_rect.position.x, map_rect.end.y), Vector2(map_rect.position.x, map_rect.end.y - bracket), edge, 1.0)
	draw_line(map_rect.end, map_rect.end - Vector2(bracket, 0.0), edge, 1.0)
	draw_line(map_rect.end, map_rect.end - Vector2(0.0, bracket), edge, 1.0)

	# Very faint display edge shading, without an opaque frame.
	var edge_tint := Color(PURPLE, edge_alpha * 0.035)
	draw_rect(Rect2(map_rect.position, Vector2(map_rect.size.x, 5.0)), edge_tint)
	draw_rect(Rect2(Vector2(map_rect.position.x, map_rect.end.y - 5.0), Vector2(map_rect.size.x, 5.0)), edge_tint)


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var p := mb.position
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			dragging = mb.pressed
			drag_origin = p
			center_origin = map_center
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			if map_rect.has_point(p):
				_zoom_at(p, 1.22)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			if map_rect.has_point(p):
				_zoom_at(p, 1.0 / 1.22)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if map_rect.has_point(p):
				_open_create_dialog(_screen_to_world(p))
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_handle_left_click(p)
			accept_event()
			return
	if event is InputEventMouseMotion and dragging:
		var mm := event as InputEventMouseMotion
		var delta := mm.position - drag_origin
		map_center = center_origin - delta / zoom
		queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var region_id := ""
		if map_rect.has_point(mm.position):
			var region_manager := get_node_or_null("/root/RegionManager")
			if (
				is_instance_valid(region_manager)
				and region_manager.has_method("get_region_at_world_position")
			):
				region_id = str(region_manager.call(
					"get_region_at_world_position",
					_screen_to_world(mm.position)
				))
		if region_id != hovered_region_id:
			hovered_region_id = region_id
			queue_redraw()
		elif not region_id.is_empty():
			queue_redraw()
		hovered_region_screen_position = mm.position

func _handle_left_click(p: Vector2) -> void:
	var s := get_viewport_rect().size
	_layout(s)
	if p.y < 54:
		if p.x > s.x - 100:
			close_map()
		return
	if left_panel_open and left_toggle_rect.has_point(p):
		left_panel_open = false
		queue_redraw()
		return
	if not left_panel_open and left_toggle_rect.has_point(p):
		left_panel_open = true
		queue_redraw()
		return
	if right_panel_open and right_toggle_rect.has_point(p):
		right_panel_open = false
		queue_redraw()
		return
	if fit_rect.has_point(p):
		_fit_known_space()
		return
	if center_rect.has_point(p):
		_center_on_player()
		return
	for i in range(layer_rects.size()):
		if layer_rects[i].has_point(p):
			match i:
				0: show_planets = not show_planets
				1: show_waypoints = not show_waypoints
				2: show_player = not show_player
				3: show_route = not show_route
				4: show_threat_heatmap = not show_threat_heatmap
				5: show_military_markers = not show_military_markers
			queue_redraw()
			return
	for i in range(planet_rows.size()):
		if planet_rows[i].has_point(p):
			if i < planets.size():
				_select("planet", planets[list_scroll + i])
			return
	for i in range(waypoint_rows.size()):
		if waypoint_rows[i].has_point(p):
			if i < waypoints.size():
				_select("waypoint", waypoints[i])
			return
	if rename_rect.has_point(p) and selected_type == "waypoint":
		_open_rename_dialog()
		return
	if delete_rect.has_point(p) and selected_type == "waypoint":
		_delete_selected_waypoint()
		return
	if clear_rect.has_point(p):
		selected_type = ""
		selected_record.clear()
		queue_redraw()
		return
	if map_rect.has_point(p):
		var candidates := _hit_candidates(p)
		if not candidates.is_empty():
			var signature := ""
			for c in candidates:
				signature += str(c.get("id", "")) + ";"
			var now := Time.get_ticks_msec()
			if signature == hit_cycle_signature and now - hit_cycle_time < 900:
				hit_cycle_index = (hit_cycle_index + 1) % candidates.size()
			else:
				hit_cycle_index = 0
			hit_cycle_signature = signature
			hit_cycle_time = now
			var chosen: Dictionary = candidates[hit_cycle_index]
			_select(str(chosen.get("kind", "")), chosen.get("record", {}))
		else:
			selected_type = ""
			selected_record.clear()
			queue_redraw()

func _hit_candidates(p: Vector2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if show_planets:
		for rec in planets:
			var d := _planet_screen_position(rec).distance_to(p)
			var display_size := _planet_display_size(rec)
			var hit_radius := maxf(16.0, maxf(display_size.x, display_size.y) * 0.5 + 4.0)
			if d <= hit_radius:
				out.append({"kind": "planet", "id": str(rec.get("id", "")), "record": rec, "distance": d})
	if show_waypoints:
		for rec in waypoints:
			var d := _world_to_screen(_record_position(rec)).distance_to(p)
			if d <= 14:
				out.append({"kind": "waypoint", "id": str(rec.get("id", "")), "record": rec, "distance": d})
	var region_manager := get_node_or_null("/root/RegionManager")
	if is_instance_valid(region_manager) and region_manager.has_method("get_region_at_world_position"):
		var region_id := str(region_manager.call(
			"get_region_at_world_position",
			_screen_to_world(p)
		))
		if not region_id.is_empty():
			var record := _find_by_id(regions, region_id)
			if not record.is_empty():
				out.append({
					"kind": "region",
					"id": region_id,
					"record": record,
					"distance": 1000000.0
				})
	# If the ship, a planet and a waypoint overlap at spawn, prioritize the
	# waypoint so it can still be selected and removed with a mouse click.
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var distance_a := float(a.get("distance", INF))
		var distance_b := float(b.get("distance", INF))
		if is_equal_approx(distance_a, distance_b):
			return str(a.get("kind", "")) == "waypoint" and str(b.get("kind", "")) != "waypoint"
		return distance_a < distance_b
	)
	return out

func _select(kind: String, record: Dictionary) -> void:
	selected_type = kind
	selected_record = record.duplicate()
	right_panel_open = true
	queue_redraw()

func _zoom_at(pointer: Vector2, factor: float) -> void:
	var before := _screen_to_world(pointer)
	zoom = clampf(zoom * factor, min_zoom, max_zoom)
	var after := _screen_to_world(pointer)
	map_center += before - after
	queue_redraw()

func _center_on_player() -> void:
	if is_instance_valid(player):
		map_center = player.global_position
	queue_redraw()

func _fit_known_space() -> void:
	var points: Array[Vector2] = []
	for rec in planets:
		points.append(_record_position(rec))
	for rec in waypoints:
		points.append(_record_position(rec))
	if is_instance_valid(player):
		points.append(player.global_position)
	if points.is_empty():
		map_center = Vector2.ZERO
		zoom = start_zoom
		queue_redraw()
		return
	var bounds := Rect2(points[0], Vector2.ZERO)
	for p in points:
		bounds = bounds.expand(p)
	map_center = bounds.get_center()
	var s := get_viewport_rect().size
	_layout(s)
	var padded := map_rect.size - Vector2(140, 140)
	var span := bounds.size + Vector2(1200, 1200)
	if span.x < 1: span.x = 1
	if span.y < 1: span.y = 1
	zoom = clampf(minf(padded.x / span.x, padded.y / span.y), min_zoom, max_zoom)
	queue_redraw()

func _open_create_dialog(world_pos: Vector2) -> void:
	# Do not create accidental waypoints directly underneath the ship marker.
	if is_instance_valid(player) and world_pos.distance_to(player.global_position) <= centered_waypoint_cleanup_radius:
		return
	# If a saved waypoint already occupies this location, select it instead
	# of creating another marker on top of it.
	for waypoint in waypoints:
		if _record_position(waypoint).distance_to(world_pos) <= 2.0:
			_select("waypoint", waypoint)
			return
	pending_world_position = world_pos
	waypoint_name_edit.text = ""
	create_dialog.popup_centered(Vector2i(390, 150))
	waypoint_name_edit.grab_focus()

func _confirm_create_waypoint() -> void:
	if not is_instance_valid(database) or not database.has_method("create_waypoint"):
		return
	var name := waypoint_name_edit.text.strip_edges()
	if name.is_empty():
		name = "Waypoint %02d" % (waypoints.size() + 1)
	var result: Variant = database.call("create_waypoint", name, pending_world_position)
	if result is Dictionary:
		_select("waypoint", result)
	_refresh_data()
	queue_redraw()

func _open_rename_dialog() -> void:
	rename_edit.text = str(selected_record.get("name", "Waypoint"))
	rename_dialog.popup_centered(Vector2i(390, 150))
	rename_edit.grab_focus()

func _confirm_rename_waypoint() -> void:
	if not is_instance_valid(database) or not database.has_method("rename_waypoint"):
		return
	var name := rename_edit.text.strip_edges()
	if name.is_empty():
		return
	database.call("rename_waypoint", str(selected_record.get("id", "")), name)
	_refresh_data()
	queue_redraw()

func _delete_selected_waypoint() -> void:
	if selected_type != "waypoint" or selected_record.is_empty():
		return

	var waypoint_id_value: Variant = selected_record.get("id", null)
	if waypoint_id_value == null or str(waypoint_id_value).strip_edges().is_empty():
		push_warning("GALAXY MAP: Selected waypoint has no ID; it cannot be deleted.")
		return

	if _delete_waypoint_id(waypoint_id_value):
		print("GALAXY MAP: Deleted waypoint ", str(waypoint_id_value))
		selected_type = ""
		selected_record.clear()
	else:
		push_error("GALAXY MAP: Could not remove waypoint %s from ExplorationDatabase." % str(waypoint_id_value))
	queue_redraw()


func _delete_waypoint_id(waypoint_id_value: Variant) -> bool:
	if not is_instance_valid(database):
		database = get_node_or_null(DB_PATH)
	if not is_instance_valid(database):
		push_error("GALAXY MAP: ExplorationDatabase is unavailable.")
		return false

	var waypoint_id := str(waypoint_id_value)
	if waypoint_id.is_empty():
		return false

	# First use the database's official API.
	if database.has_method("delete_waypoint"):
		database.call("delete_waypoint", waypoint_id_value)
		_refresh_data()
		if _find_by_id(waypoints, waypoint_id).is_empty():
			return true

	# Fallback: some older database versions store waypoints in a Dictionary
	# but their delete function only erases one exact key type. Remove both
	# matching dictionary keys and records whose embedded id matches.
	var raw_waypoints: Variant = database.get("waypoints")
	var changed := false

	if raw_waypoints is Dictionary:
		var data: Dictionary = raw_waypoints
		var keys_to_erase: Array = []
		for key in data.keys():
			var record: Variant = data.get(key)
			var matches := str(key) == waypoint_id
			if record is Dictionary:
				matches = matches or str(record.get("id", record.get("waypoint_id", ""))) == waypoint_id
			if matches:
				keys_to_erase.append(key)
		for key in keys_to_erase:
			data.erase(key)
			changed = true
		database.set("waypoints", data)
	elif raw_waypoints is Array:
		var data_array: Array = raw_waypoints
		for index in range(data_array.size() - 1, -1, -1):
			var record: Variant = data_array[index]
			if record is Dictionary and str(record.get("id", "")) == waypoint_id:
				data_array.remove_at(index)
				changed = true
		database.set("waypoints", data_array)

	if changed:
		if database.has_method("save_discoveries"):
			database.call("save_discoveries")
		if database.has_signal("waypoints_changed"):
			database.emit_signal("waypoints_changed")

	_refresh_data()
	return _find_by_id(waypoints, waypoint_id).is_empty()

func _format_distance(value: float) -> String:
	if value >= 1000000:
		return "%.2f M units" % (value / 1000000.0)
	if value >= 1000:
		return "%.2f K units" % (value / 1000.0)
	return "%d units" % roundi(value)
