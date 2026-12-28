extends Control

@export_file("*.tscn") var main_menu_scene: String = "res://Scenes/MainMenu/MainMenu.tscn"
@export var settings_file_path: String = "user://galactic_frontier_menu.cfg"
@export var fade_duration: float = 0.5

@onready var content: VBoxContainer = $CenterContainer/Content
@onready var volume_label: Label = $CenterContainer/Content/VolumeLabel
@onready var master_slider: HSlider = $CenterContainer/Content/MasterSlider
@onready var fullscreen_check: CheckBox = $CenterContainer/Content/FullscreenCheck
@onready var back_button: Button = $CenterContainer/Content/BackButton

var _settings := ConfigFile.new()
var _master_volume: float = 0.85
var _fullscreen: bool = false
var _is_returning: bool = false

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_load_settings()
	_style_ui()
	
	master_slider.value_changed.connect(_on_master_volume_changed)
	fullscreen_check.toggled.connect(_on_fullscreen_toggled)
	back_button.pressed.connect(_on_back_pressed)
	
	content.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(content, "modulate:a", 1.0, fade_duration).set_trans(Tween.TRANS_SINE)

func _input(event: InputEvent) -> void:
	if _is_returning:
		return
	if event.is_action_pressed("ui_cancel"):
		_on_back_pressed()

func _load_settings() -> void:
	var error := _settings.load(settings_file_path)
	if error == OK:
		_master_volume = float(_settings.get_value("audio", "master_volume", 0.85))
		_fullscreen = bool(_settings.get_value("display", "fullscreen", false))
	else:
		_master_volume = 0.85
		_fullscreen = false

	_master_volume = clampf(_master_volume, 0.0, 1.0)
	master_slider.value = _master_volume
	fullscreen_check.button_pressed = _fullscreen
	_update_volume_label()

func _on_master_volume_changed(value: float) -> void:
	_master_volume = clampf(value, 0.0, 1.0)
	var master_bus := AudioServer.get_bus_index("Master")
	if master_bus >= 0:
		AudioServer.set_bus_volume_linear(master_bus, _master_volume)
	_update_volume_label()
	_save_settings()

func _update_volume_label() -> void:
	var percent := int(round(_master_volume * 100.0))
	volume_label.text = "MASTER VOLUME: %d%%" % percent

func _on_fullscreen_toggled(enabled: bool) -> void:
	_fullscreen = enabled
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED
	DisplayServer.window_set_mode(mode)
	_save_settings()

func _save_settings() -> void:
	_settings.set_value("audio", "master_volume", _master_volume)
	_settings.set_value("display", "fullscreen", _fullscreen)
	var error := _settings.save(settings_file_path)
	if error != OK:
		push_warning("SETTINGS: Could not save settings. Error code: %d" % error)

func _on_back_pressed() -> void:
	if _is_returning:
		return
	if main_menu_scene.is_empty():
		push_warning("SETTINGS: Assign MainMenu .tscn in Inspector!")
		return
	
	_is_returning = true
	var tween := create_tween()
	tween.tween_property(content, "modulate:a", 0.0, fade_duration * 0.8).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(func(): get_tree().change_scene_to_file(main_menu_scene))

func _style_ui() -> void:
	back_button.custom_minimum_size = Vector2(280.0, 38.0)
	back_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back_button.focus_mode = Control.FOCUS_ALL
	back_button.add_theme_font_size_override("font_size", 12)
	back_button.add_theme_color_override("font_color", Color("#D7E7EF"))
	back_button.add_theme_color_override("font_hover_color", Color("#65E3FA"))
	back_button.add_theme_color_override("font_pressed_color", Color("#06121A"))

	var normal := StyleBoxFlat.new()
	var hover := StyleBoxFlat.new()
	var pressed := StyleBoxFlat.new()
	for style in [normal, hover, pressed]:
		style.set_corner_radius_all(3)
		style.set_content_margin(SIDE_LEFT, 16.0)
		style.set_content_margin(SIDE_RIGHT, 16.0)
		style.set_content_margin(SIDE_TOP, 6.0)
		style.set_content_margin(SIDE_BOTTOM, 6.0)

	normal.bg_color = Color(0.025, 0.07, 0.105, 0.72)
	normal.border_color = Color("#29495D")
	normal.set_border_width_all(1)
	hover.bg_color = Color(0.05, 0.17, 0.22, 0.92)
	hover.border_color = Color("#54DFFF")
	hover.set_border_width_all(1)
	pressed.bg_color = Color(0.04, 0.12, 0.16, 0.96)
	pressed.border_color = Color("#2DB9D7")
	pressed.set_border_width_all(1)

	back_button.add_theme_stylebox_override("normal", normal)
	back_button.add_theme_stylebox_override("hover", hover)
	back_button.add_theme_stylebox_override("pressed", pressed)
