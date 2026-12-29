
extends CanvasLayer

# ============================================================
# GALACTIC FRONTIER - ADVANCED FLIGHT FAILURE INTERFACE
# Military spacecraft terminal / emergency recovery screen.
# ============================================================

@export var player_path: NodePath = NodePath("..")

@export_range(0.0, 1.0) var critical_health_ratio := 0.25
@export_range(0.0, 1.0) var severe_health_ratio := 0.10

@export var critical_flicker_interval := 1.0
@export var severe_flicker_interval := 0.35

@export var shutdown_delay := 0.25
@export var fade_duration := 3.0
@export var black_screen_hold := 1.5

# ============================================================
# COLOR PALETTE
# ============================================================

const BG := Color("#080614")
const PANEL := Color("#100D24")
const PANEL_LIGHT := Color("#191536")
const BORDER := Color("#393067")

const PURPLE := Color("#818CF8")
const WHITE := Color("#E9E5FF")
const MUTED := Color("#AAA4C8")

const RED := Color("#FF776F")
const AMBER := Color("#F4BD62")


# ============================================================
# EXISTING HUD
# ============================================================

@onready var exploration_hud: Node = $ExplorationHUD
@onready var ammunition_hud: Node = $AmmunitionHUD
@onready var inventory_hud: Node = $InventoryHUD
@onready var hull_integrity_hud: Node = $HullIntegrityHUD
@onready var galaxy_map: Node = $GalaxyMap


# ============================================================
# FAILURE INTERFACE
# ============================================================

@onready var failure_overlay: Control = $FailureOverlay
@onready var fade: ColorRect = $FailureOverlay/Fade

@onready var center_container: CenterContainer = \
	$FailureOverlay/CenterContainer

@onready var game_over_panel: PanelContainer = \
	$FailureOverlay/CenterContainer/GameOverPanel

@onready var content: VBoxContainer = \
	$FailureOverlay/CenterContainer/GameOverPanel/VBoxContainer

@onready var warning_label: Label = \
	$FailureOverlay/CenterContainer/GameOverPanel/VBoxContainer/WarningLabel

@onready var status_label: Label = \
	$FailureOverlay/CenterContainer/GameOverPanel/VBoxContainer/StatusMessage

@onready var restart_button: Button = \
	$FailureOverlay/CenterContainer/GameOverPanel/VBoxContainer/RestartButton

@onready var quit_button: Button = \
	$FailureOverlay/CenterContainer/GameOverPanel/VBoxContainer/QuitButton


# ============================================================
# GENERATED INTERFACE ELEMENTS
# ============================================================

var separator: HSeparator

var header: HBoxContainer
var eyebrow: HBoxContainer
var top_rule: ColorRect

var telemetry: HBoxContainer
var footer: Label


# ============================================================
# STATE
# ============================================================

var player: Node

var hud_elements: Array[Node] = []
var original_visibility: Dictionary = {}

var flicker_timer := 0.0
var blackout_timer := 0.0

var flicker_active := false
var blackout_active := false

var ship_destroyed := false
var sequence_started := false


# ============================================================
# INITIALIZATION
# ============================================================

func _ready() -> void:
	randomize()

	hud_elements = [
		exploration_hud,
		ammunition_hud,
		inventory_hud,
		hull_integrity_hud,
		galaxy_map
	]

	# Save original visibility.
	for element in hud_elements:
		if is_instance_valid(element):
			original_visibility[element.get_instance_id()] = \
				_get_element_visibility(element)

	player = get_node_or_null(player_path)

	_setup_interface()

	if player == null:
		push_error("HUD FAILURE: PlayerShip not found: " + str(player_path))
		return

	if player.has_signal("health_changed"):
		player.health_changed.connect(_on_health_changed)

	if player.has_signal("ship_destroyed"):
		player.ship_destroyed.connect(_on_ship_destroyed)

	# Read current health immediately.
	var hp = player.get("current_health")
	var max_hp = player.get("maximum_health")

	if hp != null and max_hp != null:
		_on_health_changed(float(hp), float(max_hp))


# ============================================================
# VISIBILITY HELPERS
# Supports CanvasLayer and CanvasItem nodes.
# ============================================================

func _get_element_visibility(element: Node) -> bool:
	if element is CanvasLayer:
		return (element as CanvasLayer).visible

	if element is CanvasItem:
		return (element as CanvasItem).visible

	return true


func _set_element_visibility(element: Node, state: bool) -> void:
	if not is_instance_valid(element):
		return

	if element is CanvasLayer:
		(element as CanvasLayer).visible = state

	elif element is CanvasItem:
		(element as CanvasItem).visible = state


# ============================================================
# MAIN INTERFACE SETUP
# ============================================================

func _setup_interface() -> void:

	failure_overlay.visible = true

	failure_overlay.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)

	failure_overlay.z_index = 100
	failure_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Black screen.
	fade.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)

	fade.color = Color.BLACK
	fade.modulate.a = 0.0
	fade.visible = false
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Centering.
	center_container.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)

	center_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_container.z_index = 1

	# Panel.
	game_over_panel.custom_minimum_size = Vector2(700, 520)

	var panel_style := StyleBoxFlat.new()

	panel_style.bg_color = BG
	panel_style.border_color = BORDER

	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(5)

	panel_style.content_margin_left = 34.0
	panel_style.content_margin_right = 34.0
	panel_style.content_margin_top = 25.0
	panel_style.content_margin_bottom = 25.0

	panel_style.shadow_color = Color(0, 0, 0, 0.75)
	panel_style.shadow_size = 20
	panel_style.shadow_offset = Vector2(0, 8)

	game_over_panel.add_theme_stylebox_override(
		"panel",
		panel_style
	)

	content.add_theme_constant_override("separation", 12)
	content.alignment = BoxContainer.ALIGNMENT_CENTER

	_build_decoration()
	_style_existing_elements()

	# Button connections.
	if not restart_button.pressed.is_connected(_on_restart_pressed):
		restart_button.pressed.connect(_on_restart_pressed)

	if not quit_button.pressed.is_connected(_on_quit_pressed):
		quit_button.pressed.connect(_on_quit_pressed)

	game_over_panel.visible = false


# ============================================================
# BUILD GENERATED INTERFACE DETAILS
# ============================================================

func _build_decoration() -> void:

	# --------------------------------------------------------
	# HEADER
	# --------------------------------------------------------

	header = HBoxContainer.new()

	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var brand := _make_label(
		"G A L A C T I C   F R O N T I E R",
		12,
		PURPLE
	)

	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var recorder := _make_label(
		"FLIGHT RECORDER // 09-A",
		10,
		MUTED,
		HORIZONTAL_ALIGNMENT_RIGHT
	)

	header.add_child(brand)
	header.add_child(recorder)


	# --------------------------------------------------------
	# TOP LINE
	# --------------------------------------------------------

	top_rule = ColorRect.new()

	top_rule.color = BORDER
	top_rule.custom_minimum_size = Vector2(0, 2)

	top_rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE


	# --------------------------------------------------------
	# EMERGENCY IDENTIFICATION
	# --------------------------------------------------------

	eyebrow = HBoxContainer.new()

	eyebrow.add_theme_constant_override("separation", 9)

	var warning_light := ColorRect.new()

	warning_light.color = RED
	warning_light.custom_minimum_size = Vector2(7, 7)

	warning_light.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	warning_light.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var eyebrow_text := _make_label(
		"EMERGENCY RECOVERY CONSOLE  //  SIGNAL LOST",
		10,
		RED
	)

	eyebrow.add_child(warning_light)
	eyebrow.add_child(eyebrow_text)


	# --------------------------------------------------------
	# TELEMETRY CARDS
	# --------------------------------------------------------

	telemetry = HBoxContainer.new()

	telemetry.add_theme_constant_override("separation", 12)
	telemetry.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var hull_tile := _create_metric_tile(
		"01 / HULL INTEGRITY",
		"0%",
		"STRUCTURE DESTROYED",
		RED
	)

	var engine_tile := _create_metric_tile(
		"02 / PROPULSION",
		"OFFLINE",
		"NO RESPONSE",
		AMBER
	)

	var signal_tile := _create_metric_tile(
		"03 / COMMUNICATION",
		"LOST",
		"NO SIGNAL",
		RED
	)

	telemetry.add_child(hull_tile)
	telemetry.add_child(engine_tile)
	telemetry.add_child(signal_tile)


	# --------------------------------------------------------
	# FOOTER
	# --------------------------------------------------------

	footer = _make_label(
		"BLACK BOX SEALED  //  FLIGHT DATA RECOVERY FAILED",
		9,
		MUTED,
		HORIZONTAL_ALIGNMENT_CENTER
	)


	# --------------------------------------------------------
	# SEPARATOR
	# Automatically creates one if missing.
	# --------------------------------------------------------

	var existing_separator := content.get_node_or_null("Separator")

	if existing_separator is HSeparator:
		separator = existing_separator as HSeparator
	else:
		separator = HSeparator.new()
		separator.name = "GeneratedSeparator"
		content.add_child(separator)


	# --------------------------------------------------------
	# ADD GENERATED NODES
	# --------------------------------------------------------

	content.add_child(header)
	content.add_child(eyebrow)
	content.add_child(top_rule)
	content.add_child(telemetry)
	content.add_child(footer)


	# --------------------------------------------------------
	# ORGANIZE ALL CHILDREN
	# --------------------------------------------------------

	var desired_order: Array[Node] = [
		header,
		eyebrow,
		top_rule,
		warning_label,
		status_label,
		telemetry,
		separator,
		restart_button,
		quit_button,
		footer
	]

	for i in range(desired_order.size()):
		var child: Node = desired_order[i]

		if is_instance_valid(child) and child.get_parent() == content:
			content.move_child(child, i)


# ============================================================
# TELEMETRY CARD CREATION
# ============================================================

func _create_metric_tile(
	heading: String,
	value: String,
	description: String,
	accent: Color
) -> PanelContainer:

	var tile := PanelContainer.new()

	tile.custom_minimum_size = Vector2(190, 82)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var style := StyleBoxFlat.new()

	style.bg_color = PANEL
	style.border_color = BORDER

	style.set_border_width_all(1)
	style.set_corner_radius_all(3)

	style.content_margin_left = 11.0
	style.content_margin_right = 11.0
	style.content_margin_top = 9.0
	style.content_margin_bottom = 9.0

	tile.add_theme_stylebox_override("panel", style)

	var row := HBoxContainer.new()

	row.add_theme_constant_override("separation", 10)

	var accent_bar := ColorRect.new()

	accent_bar.color = accent
	accent_bar.custom_minimum_size = Vector2(3, 45)

	accent_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	accent_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var stack := VBoxContainer.new()

	stack.add_theme_constant_override("separation", 3)
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var heading_label := _make_label(
		heading,
		9,
		MUTED
	)

	var value_label := _make_label(
		value,
		17,
		accent
	)

	var description_label := _make_label(
		description,
		8,
		MUTED
	)

	stack.add_child(heading_label)
	stack.add_child(value_label)
	stack.add_child(description_label)

	row.add_child(accent_bar)
	row.add_child(stack)

	tile.add_child(row)

	return tile


# ============================================================
# LABEL FACTORY
# ============================================================

func _make_label(
	text_value: String,
	font_size: int,
	font_color: Color,
	alignment: int = HORIZONTAL_ALIGNMENT_LEFT
) -> Label:

	var label := Label.new()

	label.text = text_value
	label.horizontal_alignment = alignment

	label.add_theme_font_size_override(
		"font_size",
		font_size
	)

	label.add_theme_color_override(
		"font_color",
		font_color
	)

	return label


# ============================================================
# STYLE EXISTING INTERFACE ELEMENTS
# ============================================================

func _style_existing_elements() -> void:

	# Main warning.
	warning_label.text = "SHIP IS OUT OF CONTROLL"

	warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	warning_label.add_theme_font_size_override(
		"font_size",
		29
	)

	warning_label.add_theme_color_override(
		"font_color",
		RED
	)

	warning_label.add_theme_color_override(
		"font_shadow_color",
		Color(0.55, 0.04, 0.08, 0.45)
	)

	warning_label.add_theme_constant_override(
		"shadow_offset_x",
		0
	)

	warning_label.add_theme_constant_override(
		"shadow_offset_y",
		2
	)


	# Secondary status.
	status_label.text = \
        "VESSEL STATUS: LOST    //    ALL PRIMARY SYSTEMS OFFLINE"

	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	status_label.add_theme_font_size_override(
		"font_size",
		11
	)

	status_label.add_theme_color_override(
		"font_color",
		MUTED
	)


	# Separator styling.
	var line_style := StyleBoxLine.new()

	line_style.color = BORDER
	line_style.thickness = 1

	separator.add_theme_stylebox_override(
		"separator",
		line_style
	)

	separator.custom_minimum_size = Vector2(0, 2)


	# Restart button.
	_style_button(
		restart_button,
		"REINITIALIZE FLIGHT SYSTEMS",
		PURPLE,
		Color("#100D24"),
		Color("#25204D")
	)

	# Quit button.
	_style_button(
		quit_button,
		"ABANDON MISSION",
		RED,
		Color("#21151B"),
		Color("#3A2029")
	)

	restart_button.custom_minimum_size = Vector2(560, 56)
	quit_button.custom_minimum_size = Vector2(560, 56)

	restart_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	quit_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	# Initially hide animated elements.
	restart_button.modulate.a = 0.0
	quit_button.modulate.a = 0.0

	restart_button.disabled = true
	quit_button.disabled = true

	warning_label.modulate.a = 0.0
	status_label.modulate.a = 0.0
	telemetry.modulate.a = 0.0
	footer.modulate.a = 0.0


# ============================================================
# FUTURISTIC BUTTON STYLING
# ============================================================

func _style_button(
	button: Button,
	caption: String,
	accent: Color,
	normal_color: Color,
	hover_color: Color
) -> void:

	button.text = ">   " + caption

	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.focus_mode = Control.FOCUS_ALL

	button.add_theme_font_size_override(
		"font_size",
		15
	)

	button.add_theme_color_override(
		"font_color",
		accent
	)

	button.add_theme_color_override(
		"font_hover_color",
		WHITE
	)

	button.add_theme_color_override(
		"font_pressed_color",
		accent
	)

	button.add_theme_color_override(
		"font_disabled_color",
		MUTED
	)


	# Normal state.
	var normal := StyleBoxFlat.new()

	normal.bg_color = normal_color
	normal.border_color = accent

	normal.set_border_width_all(1)
	normal.set_corner_radius_all(3)

	normal.content_margin_left = 20.0
	normal.content_margin_right = 20.0
	normal.content_margin_top = 14.0
	normal.content_margin_bottom = 14.0


	# Hover state.
	var hover := StyleBoxFlat.new()

	hover.bg_color = hover_color
	hover.border_color = WHITE

	hover.set_border_width_all(2)
	hover.set_corner_radius_all(3)

	hover.content_margin_left = 20.0
	hover.content_margin_right = 20.0
	hover.content_margin_top = 14.0
	hover.content_margin_bottom = 14.0

	hover.shadow_color = Color(
		accent.r,
		accent.g,
		accent.b,
		0.18
	)

	hover.shadow_size = 7


	# Pressed state.
	var pressed := StyleBoxFlat.new()

	pressed.bg_color = accent.darkened(0.75)
	pressed.border_color = accent

	pressed.set_border_width_all(2)
	pressed.set_corner_radius_all(3)


	# Disabled state.
	var disabled := StyleBoxFlat.new()

	disabled.bg_color = Color("#0B091A")
	disabled.border_color = Color("#393067")

	disabled.set_border_width_all(1)
	disabled.set_corner_radius_all(3)


	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_stylebox_override("focus", hover)


# ============================================================
# HEALTH AND DAMAGE PROCESSING
# ============================================================

func _process(delta: float) -> void:

	if ship_destroyed or not flicker_active:
		return

	if blackout_active:
		blackout_timer -= delta

		if blackout_timer <= 0.0:
			blackout_active = false
			_restore_hud()

		return

	flicker_timer -= delta

	if flicker_timer <= 0.0:
		_perform_flicker()


func _on_health_changed(
	current_health: float,
	maximum_health: float
) -> void:

	if ship_destroyed or maximum_health <= 0.0:
		return

	var ratio := current_health / maximum_health

	if ratio <= critical_health_ratio:
		flicker_active = true

	else:
		flicker_active = false
		blackout_active = false

		_restore_hud()


# ============================================================
# HUD POWER INSTABILITY
# ============================================================

func _perform_flicker() -> void:

	if ship_destroyed or not is_instance_valid(player):
		return

	var hp := float(player.get("current_health"))
	var max_hp := float(player.get("maximum_health"))

	if max_hp <= 0.0:
		return

	var ratio := hp / max_hp

	var interval := critical_flicker_interval

	if ratio <= severe_health_ratio:
		interval = severe_flicker_interval

	flicker_timer = interval * randf_range(0.65, 1.4)

	# Severe damage can cause a full blackout.
	if ratio <= severe_health_ratio and randf() < 0.30:
		_start_blackout()
		return

	# Randomly interrupt individual systems.
	var shuffled := hud_elements.duplicate()

	shuffled.shuffle()

	var count := 1

	if ratio <= severe_health_ratio:
		count = randi_range(2, 3)

	for i in range(min(count, shuffled.size())):
		var element: Node = shuffled[i]

		_set_element_visibility(element, false)

	blackout_timer = randf_range(0.08, 0.20)
	blackout_active = true


func _start_blackout() -> void:

	_set_all_hud_visible(false)

	blackout_timer = randf_range(0.2, 0.5)
	blackout_active = true


func _set_all_hud_visible(state: bool) -> void:

	for element in hud_elements:
		_set_element_visibility(element, state)


func _restore_hud() -> void:

	for element in hud_elements:

		if not is_instance_valid(element):
			continue

		var id := element.get_instance_id()

		if original_visibility.has(id):
			_set_element_visibility(
				element,
				original_visibility[id]
			)


# ============================================================
# SHIP DESTRUCTION
# ============================================================

func _on_ship_destroyed() -> void:

	if ship_destroyed:
		return

	ship_destroyed = true

	flicker_active = false
	blackout_active = false

	if sequence_started:
		return

	sequence_started = true

	_run_destruction_sequence()


func _run_destruction_sequence() -> void:

	# Progressive system shutdown.
	var shutdown_order: Array[Node] = [
		exploration_hud,
		galaxy_map,
		ammunition_hud,
		inventory_hud,
		hull_integrity_hud
	]

	for element in shutdown_order:

		_set_element_visibility(element, false)

		await get_tree().create_timer(
			shutdown_delay
		).timeout


	# Full-screen fade.
	fade.visible = true
	fade.modulate.a = 0.0

	var fade_tween := create_tween()

	fade_tween.tween_property(
		fade,
		"modulate:a",
		1.0,
		fade_duration
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)

	await fade_tween.finished


	# Complete darkness.
	await get_tree().create_timer(
		black_screen_hold
	).timeout


	# Reveal the emergency terminal.
	_reveal_terminal()


# ============================================================
# STAGED TERMINAL REVEAL
# ============================================================

func _reveal_terminal() -> void:

	failure_overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	game_over_panel.visible = true
	game_over_panel.modulate.a = 0.0


	# Panel fades in.
	var panel_tween := create_tween()

	panel_tween.tween_property(
		game_over_panel,
		"modulate:a",
		1.0,
		0.8
	)

	await panel_tween.finished


	# Emergency warning.
	await _fade_control(
		warning_label,
		0.9
	)


	# Ship status.
	await _fade_control(
		status_label,
		0.7
	)


	# Telemetry.
	await _fade_control(
		telemetry,
		0.8
	)


	# Restart button.
	await get_tree().create_timer(0.35).timeout

	restart_button.disabled = false

	await _reveal_button(restart_button)


	# Quit button.
	await get_tree().create_timer(0.3).timeout

	quit_button.disabled = false

	await _reveal_button(quit_button)


	# Footer.
	await _fade_control(
		footer,
		0.5
	)

	restart_button.grab_focus()


# ============================================================
# ANIMATION HELPERS
# ============================================================

func _fade_control(
	target: Control,
	duration: float
) -> void:

	var tween := create_tween()

	tween.tween_property(
		target,
		"modulate:a",
		1.0,
		duration
	)

	await tween.finished


func _reveal_button(button: Button) -> void:

	button.scale = Vector2(0.97, 0.97)

	var tween := create_tween()

	tween.set_parallel(true)

	tween.tween_property(
		button,
		"modulate:a",
		1.0,
		0.55
	)

	tween.tween_property(
		button,
		"scale",
		Vector2.ONE,
		0.55
	).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	await tween.finished


# ============================================================
# GAME OVER ACTIONS
# ============================================================

func _on_restart_pressed() -> void:

	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_quit_pressed() -> void:

	get_tree().paused = false
	get_tree().quit()
