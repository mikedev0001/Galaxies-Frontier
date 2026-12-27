extends Node2D

# GALACTIC FRONTIER - cinematic main menu controller.
# Assign Game Scene in the Inspector. Load Game expects an Autoload called
# SaveManager (or another node at Save Manager Path) with load_game().

@export_file("*.tscn") var game_scene_path: String = ""
@export var save_manager_path: NodePath = NodePath("/root/SaveManager")
@export var settings_file_path: String = "user://galactic_frontier_menu.cfg"

@onready var menu_root: Control = $MenuUI/Root
@onready var start_button: Button = $MenuUI/Root/LeftMenuArea/CenterContainer/MenuContent/MenuButtons/StartGameButton
@onready var load_button: Button = $MenuUI/Root/LeftMenuArea/CenterContainer/MenuContent/MenuButtons/LoadGameButton
@onready var settings_button: Button = $MenuUI/Root/LeftMenuArea/CenterContainer/MenuContent/MenuButtons/SettingsButton
@onready var exit_button: Button = $MenuUI/Root/LeftMenuArea/CenterContainer/MenuContent/MenuButtons/ExitButton
@onready var status_label: Label = $MenuUI/Root/LeftMenuArea/CenterContainer/MenuContent/StatusLabel

var _settings_overlay: Control
var _master_slider: HSlider
var _fullscreen_check: CheckBox
var _settings := ConfigFile.new()
var _master_volume: float = 0.85
var _fullscreen: bool = false


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_load_settings()
	_style_menu_buttons()
	start_button.pressed.connect(_on_start_pressed)
	load_button.pressed.connect(_on_load_pressed)
	settings_button.pressed.connect(_open_settings)
	exit_button.pressed.connect(_on_exit_pressed)
	_set_status("FLIGHT SYSTEMS STANDBY")


func _style_menu_buttons() -> void:
	_style_button(start_button, true)
	_style_button(load_button, false)
	_style_button(settings_button, false)
	_style_button(exit_button, false)


func _style_button(button: Button, primary: bool) -> void:
	button.custom_minimum_size = Vector2(360.0, 54.0 if primary else 48.0)
	button.size_flags_horizontal = Control.SIZE_FILL
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", 15 if primary else 13)
	button.add_theme_color_override("font_color", Color("#06121A") if primary else Color("#D7E7EF"))
	button.add_theme_color_override("font_hover_color", Color("#06121A") if primary else Color("#65E3FA"))
	button.add_theme_color_override("font_pressed_color", Color("#06121A"))
	button.add_theme_color_override("font_focus_color", Color("#E9F8FC"))

	var normal := StyleBoxFlat.new()
	var hover := StyleBoxFlat.new()
	var pressed := StyleBoxFlat.new()
	var focus := StyleBoxFlat.new()
	for style in [normal, hover, pressed, focus]:
		style.set_corner_radius_all(3)
		style.set_content_margin(SIDE_LEFT, 22.0)
		style.set_content_margin(SIDE_RIGHT, 18.0)
		style.set_content_margin(SIDE_TOP, 10.0)
		style.set_content_margin(SIDE_BOTTOM, 10.0)

	if primary:
		normal.bg_color = Color("#54DFFF")
		normal.border_color = Color("#8CEBFA")
		normal.set_border_width_all(1)
		hover.bg_color = Color("#8CEBFA")
		hover.border_color = Color("#D5FAFF")
		hover.set_border_width_all(1)
		pressed.bg_color = Color("#2DB9D7")
		pressed.border_color = Color("#54DFFF")
		pressed.set_border_width_all(1)
		focus.bg_color = Color("#54DFFF")
		focus.border_color = Color("#D5FAFF")
		focus.set_border_width_all(2)
	else:
		normal.bg_color = Color(0.025, 0.07, 0.105, 0.72)
		normal.border_color = Color("#29495D")
		normal.set_border_width_all(1)
		hover.bg_color = Color(0.05, 0.17, 0.22, 0.92)
		hover.border_color = Color("#54DFFF")
		hover.set_border_width_all(1)
		pressed.bg_color = Color(0.04, 0.12, 0.16, 0.96)
		pressed.border_color = Color("#2DB9D7")
		pressed.set_border_width_all(1)
		focus.bg_color = normal.bg_color
		focus.border_color = Color("#54DFFF")
		focus.set_border_width_all(2)

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", focus)


func _on_start_pressed() -> void:
	_start_game(false)


func _on_load_pressed() -> void:
	var save_manager := get_node_or_null(save_manager_path)
	if save_manager == null:
		_set_status("LOAD SYSTEM NOT CONNECTED")
		push_warning("MAIN MENU: No SaveManager found. Add an Autoload named SaveManager with a load_game() method, then set Save Manager Path if needed.")
		return
	if not save_manager.has_method("load_game"):
		_set_status("SAVE MANAGER HAS NO load_game()")
		push_warning("MAIN MENU: The configured SaveManager does not have load_game().")
		return

	var load_result: Variant = save_manager.call("load_game")
	if load_result is bool and not load_result:
		_set_status("NO VALID SAVE FOUND")
		return
	_start_game(true)


func _start_game(is_loading: bool) -> void:
	if game_scene_path.strip_edges().is_empty():
		_set_status("ASSIGN GAME SCENE IN INSPECTOR")
		push_warning("MAIN MENU: Assign the gameplay .tscn to Game Scene on the MainMenu root.")
		return
	if not ResourceLoader.exists(game_scene_path):
		_set_status("GAME SCENE PATH NOT FOUND")
		push_error("MAIN MENU: Game scene does not exist: " + game_scene_path)
		return

	_set_status("LOADING CAMPAIGN..." if is_loading else "INITIALIZING FLIGHT SYSTEMS...")
	var error := get_tree().change_scene_to_file(game_scene_path)
	if error != OK:
		_set_status("FAILED TO LOAD GAME SCENE")
		push_error("MAIN MENU: change_scene_to_file failed with error code %d" % error)


func _on_exit_pressed() -> void:
	get_tree().quit()


func _set_status(message: String) -> void:
	if is_instance_valid(status_label):
		status_label.text = message


func _load_settings() -> void:
	var error := _settings.load(settings_file_path)
	if error == OK:
		_master_volume = float(_settings.get_value("audio", "master_volume", 0.85))
		_fullscreen = bool(_settings.get_value("display", "fullscreen", false))
	else:
		_master_volume = 0.85
		_fullscreen = false

	_master_volume = clampf(_master_volume, 0.0, 1.0)
	var master_bus := AudioServer.get_bus_index("Master")
	if master_bus >= 0:
		AudioServer.set_bus_volume_linear(master_bus, _master_volume)

	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if _fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	DisplayServer.window_set_mode(mode)


func _save_settings() -> void:
	_settings.set_value("audio", "master_volume", _master_volume)
	_settings.set_value("display", "fullscreen", _fullscreen)
	var error := _settings.save(settings_file_path)
	if error != OK:
		push_warning("MAIN MENU: Could not save menu settings. Error code: %d" % error)


func _open_settings() -> void:
	if is_instance_valid(_settings_overlay):
		_settings_overlay.queue_free()
	_settings_overlay = _build_settings_overlay()
	menu_root.add_child(_settings_overlay)


func _build_settings_overlay() -> Control:
	var overlay := Control.new()
	overlay.name = "SettingsOverlay"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.015, 0.03, 0.84)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(470.0, 360.0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color("#09131E")
	panel_style.border_color = Color("#31566C")
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(4)
	panel_style.set_content_margin_all(26.0)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 18)
	panel.add_child(content)

	var heading := Label.new()
	heading.text = "SYSTEM SETTINGS"
	heading.add_theme_font_size_override("font_size", 23)
	heading.add_theme_color_override("font_color", Color("#E1EDF5"))
	content.add_child(heading)

	var subtitle := Label.new()
	subtitle.text = "AUDIO / DISPLAY CONFIGURATION"
	subtitle.add_theme_font_size_override("font_size", 10)
	subtitle.add_theme_color_override("font_color", Color("#54DFFF"))
	content.add_child(subtitle)

	var volume_label := Label.new()
	volume_label.text = "MASTER VOLUME"
	volume_label.add_theme_font_size_override("font_size", 12)
	volume_label.add_theme_color_override("font_color", Color("#AFC3D0"))
	content.add_child(volume_label)

	_master_slider = HSlider.new()
	_master_slider.min_value = 0.0
	_master_slider.max_value = 1.0
	_master_slider.step = 0.01
	_master_slider.value = _master_volume
	_master_slider.custom_minimum_size = Vector2(0.0, 26.0)
	_master_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_master_slider.value_changed.connect(_on_master_volume_changed)
	content.add_child(_master_slider)

	_fullscreen_check = CheckBox.new()
	_fullscreen_check.text = "FULLSCREEN"
	_fullscreen_check.button_pressed = _fullscreen
	_fullscreen_check.add_theme_color_override("font_color", Color("#D7E7EF"))
	_fullscreen_check.toggled.connect(_on_fullscreen_toggled)
	content.add_child(_fullscreen_check)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(spacer)

	var back_button := Button.new()
	back_button.text = "BACK TO MENU"
	back_button.custom_minimum_size = Vector2(0.0, 44.0)
	back_button.pressed.connect(_close_settings)
	content.add_child(back_button)
	_style_button(back_button, false)

	return overlay


func _on_master_volume_changed(value: float) -> void:
	_master_volume = clampf(value, 0.0, 1.0)
	var master_bus := AudioServer.get_bus_index("Master")
	if master_bus >= 0:
		AudioServer.set_bus_volume_linear(master_bus, _master_volume)
	_save_settings()


func _on_fullscreen_toggled(enabled: bool) -> void:
	_fullscreen = enabled
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED
	DisplayServer.window_set_mode(mode)
	_save_settings()


func _close_settings() -> void:
	if is_instance_valid(_settings_overlay):
		_settings_overlay.queue_free()
	_settings_overlay = null
