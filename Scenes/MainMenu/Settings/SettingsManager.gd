extends Node

const SETTINGS_PATH := "user://galactic_frontier_menu.cfg"

var master_volume: float = 0.85
var music_volume: float = 0.80
var sfx_volume: float = 0.90
var window_mode: int = 0
var vsync: bool = true
var max_fps: int = 0
var show_fps: bool = false

var _cfg := ConfigFile.new()
var _fps_layer: CanvasLayer
var _fps_label: Label

func _ready() -> void:
	_build_fps_overlay()
	load_and_apply()

func _process(_delta: float) -> void:
	if is_instance_valid(_fps_label) and _fps_label.visible:
		_fps_label.text = "FPS: %d" % Engine.get_frames_per_second()

func _build_fps_overlay() -> void:
	_fps_layer = CanvasLayer.new()
	_fps_layer.layer = 120
	add_child(_fps_layer)

	_fps_label = Label.new()
	_fps_label.position = Vector2(18, 14)
	_fps_label.add_theme_font_size_override("font_size", 12)
	_fps_label.add_theme_color_override("font_color", Color("#A5B4FC"))
	_fps_label.visible = false
	_fps_layer.add_child(_fps_label)

func load_and_apply() -> void:
	if _cfg.load(SETTINGS_PATH) == OK:
		master_volume = float(_cfg.get_value("audio", "master_volume", 0.85))
		music_volume = float(_cfg.get_value("audio", "music_volume", 0.80))
		sfx_volume = float(_cfg.get_value("audio", "sfx_volume", 0.90))
		window_mode = int(_cfg.get_value("display", "window_mode", 0))
		vsync = bool(_cfg.get_value("display", "vsync", true))
		max_fps = int(_cfg.get_value("display", "max_fps", 0))
		show_fps = bool(_cfg.get_value("display", "show_fps", false))
	apply_all()

func apply_all() -> void:
	set_bus_volume("Master", master_volume)
	set_bus_volume("Music", music_volume)
	set_bus_volume("SFX", sfx_volume)
	set_window_mode(window_mode)
	set_vsync(vsync)
	set_max_fps(max_fps)
	set_show_fps(show_fps)

func save_settings() -> void:
	_cfg.set_value("audio", "master_volume", master_volume)
	_cfg.set_value("audio", "music_volume", music_volume)
	_cfg.set_value("audio", "sfx_volume", sfx_volume)
	_cfg.set_value("display", "window_mode", window_mode)
	_cfg.set_value("display", "vsync", vsync)
	_cfg.set_value("display", "max_fps", max_fps)
	_cfg.set_value("display", "show_fps", show_fps)
	_cfg.save(SETTINGS_PATH)

func set_bus_volume(bus_name: String, linear_val: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_linear(idx, clampf(linear_val, 0.0, 1.0))

func set_window_mode(index: int) -> void:
	window_mode = index
	match index:
		0:
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		1:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		2:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)

func set_vsync(enabled: bool) -> void:
	vsync = enabled
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if enabled else DisplayServer.VSYNC_DISABLED)

func set_max_fps(fps_limit: int) -> void:
	max_fps = fps_limit
	Engine.max_fps = fps_limit

func set_show_fps(enabled: bool) -> void:
	show_fps = enabled
	if is_instance_valid(_fps_label):
		_fps_label.visible = enabled
