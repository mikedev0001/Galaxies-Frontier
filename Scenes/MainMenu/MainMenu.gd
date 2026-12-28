extends Node2D

@export_file("*.tscn") var game_scene_path: String = "res://Scenes/SaveSelect/SaveSelect.tscn"
@export_file("*.tscn") var settings_scene_path: String = "res://Scenes/MainMenu/Settings/Settings.tscn"
@export_file("*.tscn") var info_scene_path: String = "res://Scenes/MainMenu/info/Info.tscn"
@export var settings_file_path: String = "user://galactic_frontier_menu.cfg"

@export_group("Button Sizing")
@export var button_width: float = 280.0
@export var primary_button_height: float = 42.0
@export var secondary_button_height: float = 36.0
@export var primary_font_size: int = 13
@export var secondary_font_size: int = 11

@export_group("Animation Timing")
@export var fade_in_delay: float = 0.5
@export var fade_in_duration: float = 1.5
@export var scene_fade_out_duration: float = 0.45
@export var blink_duration: float = 1.4
@export var content_fade_out_duration: float = 0.45
@export var content_fade_in_duration: float = 0.75

@onready var menu_content: VBoxContainer = $MenuUI/Root/MenuArea/CenterContainer/MenuContent
@onready var menu_buttons: VBoxContainer = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/MenuButtons
@onready var press_any_key_label: Label = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/PressAnyKeyLabel

@onready var start_button: Button = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/MenuButtons/StartGameButton
@onready var settings_button: Button = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/MenuButtons/SettingsButton
@onready var info_button: Button = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/MenuButtons/InfoButton
@onready var exit_button: Button = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/MenuButtons/ExitButton

static var _has_unlocked_once: bool = false

var _settings := ConfigFile.new()
var _master_volume: float = 0.85
var _fullscreen: bool = false
var _menu_unlocked: bool = false
var _is_changing_scene: bool = false
var _blink_tween: Tween

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_load_settings()
	_style_menu_buttons()
	start_button.pressed.connect(_on_start_pressed)
	settings_button.pressed.connect(_on_settings_pressed)
	info_button.pressed.connect(_on_info_pressed)
	exit_button.pressed.connect(_on_exit_pressed)
	
	if _has_unlocked_once:
		_menu_unlocked = true
		press_any_key_label.visible = false
		menu_buttons.visible = true
	else:
		menu_buttons.visible = false
		press_any_key_label.visible = true
		_start_blink_animation()
		
	_play_scene_fade_in()

func _play_scene_fade_in() -> void:
	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 100
	add_child(fade_layer)
	
	var black_rect := ColorRect.new()
	black_rect.color = Color.BLACK
	black_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_layer.add_child(black_rect)
	
	var fade_tween := create_tween()
	fade_tween.tween_interval(fade_in_delay)
	fade_tween.tween_property(black_rect, "color:a", 0.0, fade_in_duration).set_trans(Tween.TRANS_SINE)
	fade_tween.tween_callback(fade_layer.queue_free)

func _input(event: InputEvent) -> void:
	if _menu_unlocked or _is_changing_scene:
		return
	
	if (event is InputEventKey and event.pressed and not event.echo) or \
	   (event is InputEventMouseButton and event.pressed) or \
	   (event is InputEventJoypadButton and event.pressed):
		_unlock_menu()

func _unlock_menu() -> void:
	_menu_unlocked = true
	_has_unlocked_once = true
	if is_instance_valid(_blink_tween):
		_blink_tween.kill()
		
	var transition_tween := create_tween()
	transition_tween.tween_property(menu_content, "modulate:a", 0.0, content_fade_out_duration).set_trans(Tween.TRANS_SINE)
	transition_tween.tween_callback(func():
		press_any_key_label.visible = false
		menu_buttons.visible = true
	)
	transition_tween.tween_interval(0.1)
	transition_tween.tween_property(menu_content, "modulate:a", 1.0, content_fade_in_duration).set_trans(Tween.TRANS_SINE)

func _start_blink_animation() -> void:
	_blink_tween = create_tween().set_loops()
	_blink_tween.tween_property(press_any_key_label, "modulate:a", 0.2, blink_duration).set_trans(Tween.TRANS_SINE)
	_blink_tween.tween_property(press_any_key_label, "modulate:a", 1.0, blink_duration).set_trans(Tween.TRANS_SINE)

func _style_menu_buttons() -> void:
	_style_button(start_button, true)
	_style_button(settings_button, false)
	_style_button(info_button, false)
	_style_button(exit_button, false)

func _style_button(button: Button, primary: bool) -> void:
	var btn_height := primary_button_height if primary else secondary_button_height
	button.custom_minimum_size = Vector2(button_width, btn_height)
	button.size_flags_horizontal = Control.SIZE_FILL
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", primary_font_size if primary else secondary_font_size)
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
		style.set_content_margin(SIDE_LEFT, 16.0)
		style.set_content_margin(SIDE_RIGHT, 14.0)
		style.set_content_margin(SIDE_TOP, 6.0)
		style.set_content_margin(SIDE_BOTTOM, 6.0)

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
	_change_scene(game_scene_path, "GAME SCENE")

func _on_settings_pressed() -> void:
	_change_scene(settings_scene_path, "SETTINGS SCENE")

func _on_info_pressed() -> void:
	_change_scene(info_scene_path, "INFO SCENE")

func _change_scene(scene_path: String, scene_label: String) -> void:
	if _is_changing_scene:
		return
	if scene_path.strip_edges().is_empty():
		push_warning("MAIN MENU: Assign the " + scene_label + " .tscn on the MainMenu root.")
		return
	if not ResourceLoader.exists(scene_path):
		push_error("MAIN MENU: Scene does not exist: " + scene_path)
		return

	_is_changing_scene = true
	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 100
	add_child(fade_layer)
	
	var black_rect := ColorRect.new()
	black_rect.color = Color(0, 0, 0, 0)
	black_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade_layer.add_child(black_rect)
	
	var tween := create_tween()
	tween.tween_property(black_rect, "color:a", 1.0, scene_fade_out_duration).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(func():
		var error := get_tree().change_scene_to_file(scene_path)
		if error != OK:
			_is_changing_scene = false
			fade_layer.queue_free()
			push_error("MAIN MENU: change_scene_to_file failed with error code %d" % error)
	)

func _on_exit_pressed() -> void:
	get_tree().quit()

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
