extends Node

const SETTINGS_PATH := "user://galactic_frontier_menu.cfg"
const MIN_RESOLUTION := Vector2i(640, 360)
const RESOLUTION_PRESETS: Array[Vector2i] = [
	Vector2i(960, 540),
	Vector2i(1024, 576),
	Vector2i(1152, 648),
	Vector2i(1280, 720),
	Vector2i(1366, 768),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440)
]
const TEXTURE_FILTERS: Array[int] = [
	Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST,
	Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR,
	Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
]
const REBINDABLE_ACTIONS: Array[StringName] = [
	&"throttle_up",
	&"throttle_down",
	&"turn_left",
	&"turn_right",
	&"fire",
	&"cycle_weapon",
	&"brake",
	&"open_inventory",
	&"open_galaxy_map"
]
const ACTION_LABELS: Dictionary = {
	&"throttle_up": "THRUST FORWARD",
	&"throttle_down": "THRUST REVERSE",
	&"turn_left": "TURN LEFT",
	&"turn_right": "TURN RIGHT",
	&"fire": "FIRE WEAPON",
	&"cycle_weapon": "CYCLE WEAPON",
	&"brake": "BRAKE",
	&"open_inventory": "OPEN INVENTORY",
	&"open_galaxy_map": "GALAXY MAP"
}

var master_volume: float = 0.85
var music_volume: float = 0.80
var sfx_volume: float = 0.90
var window_mode: int = 0
var resolution: Vector2i = Vector2i(1280, 720)
var default_resolution: Vector2i = Vector2i(1280, 720)
var texture_quality: int = 1
var vsync: bool = true
var max_fps: int = 0
var show_fps: bool = false

var _cfg := ConfigFile.new()
var _fps_layer: CanvasLayer
var _fps_label: Label
var _default_key_codes: Dictionary = {}

func _ready() -> void:
	var current_size := DisplayServer.window_get_size()
	if _is_valid_resolution(current_size):
		resolution = current_size
	else:
		var native_size: Vector2i = DisplayServer.screen_get_size(
			DisplayServer.window_get_current_screen()
		)
		if _is_valid_resolution(native_size):
			resolution = native_size
	default_resolution = resolution
	for action: StringName in REBINDABLE_ACTIONS:
		_default_key_codes[action] = get_action_keycode(action)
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
	var load_error: Error = _cfg.load(SETTINGS_PATH)
	if load_error == OK:
		master_volume = float(_cfg.get_value("audio", "master_volume", 0.85))
		music_volume = float(_cfg.get_value("audio", "music_volume", 0.80))
		sfx_volume = float(_cfg.get_value("audio", "sfx_volume", 0.90))
		window_mode = int(_cfg.get_value("display", "window_mode", 0))
		resolution = _read_resolution()
		texture_quality = int(_cfg.get_value("display", "texture_quality", 1))
		vsync = bool(_cfg.get_value("display", "vsync", true))
		max_fps = int(_cfg.get_value("display", "max_fps", 0))
		show_fps = bool(_cfg.get_value("display", "show_fps", false))
		_apply_saved_key_bindings()
	elif load_error != ERR_FILE_NOT_FOUND:
		push_error("SETTINGS: Could not load %s (error %d)." % [SETTINGS_PATH, load_error])
	window_mode = clampi(window_mode, 0, 2)
	texture_quality = clampi(texture_quality, 0, TEXTURE_FILTERS.size() - 1)
	apply_all()

func apply_all() -> void:
	set_bus_volume("Master", master_volume)
	set_bus_volume("Music", music_volume)
	set_bus_volume("SFX", sfx_volume)
	set_window_mode(window_mode)
	set_texture_quality(texture_quality)
	set_vsync(vsync)
	set_max_fps(max_fps)
	set_show_fps(show_fps)

func save_settings() -> Error:
	_cfg.set_value("audio", "master_volume", master_volume)
	_cfg.set_value("audio", "music_volume", music_volume)
	_cfg.set_value("audio", "sfx_volume", sfx_volume)
	_cfg.set_value("display", "window_mode", window_mode)
	_cfg.set_value("display", "resolution_width", resolution.x)
	_cfg.set_value("display", "resolution_height", resolution.y)
	_cfg.set_value("display", "texture_quality", texture_quality)
	_cfg.set_value("display", "vsync", vsync)
	_cfg.set_value("display", "max_fps", max_fps)
	_cfg.set_value("display", "show_fps", show_fps)
	var key_bindings: Dictionary = {}
	for action: StringName in REBINDABLE_ACTIONS:
		key_bindings[String(action)] = get_action_keycode(action)
	_cfg.set_value("controls", "key_bindings", key_bindings)

	var save_error: Error = _cfg.save(SETTINGS_PATH)
	if save_error != OK:
		push_error("SETTINGS: Could not save %s (error %d)." % [SETTINGS_PATH, save_error])
	return save_error

func set_bus_volume(bus_name: String, linear_val: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_linear(idx, clampf(linear_val, 0.0, 1.0))

func set_window_mode(index: int) -> void:
	if index < 0 or index > 2:
		push_warning("SETTINGS: Unsupported window mode %d." % index)
		return

	window_mode = index
	match index:
		0:
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_size(resolution)
			_center_window()
		1:
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
			DisplayServer.window_set_size(resolution)
		2:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
			var screen: int = DisplayServer.window_get_current_screen()
			DisplayServer.window_set_size(DisplayServer.screen_get_size(screen))
			DisplayServer.window_set_position(DisplayServer.screen_get_position(screen))

func get_resolution_options() -> Array[Vector2i]:
	var screen: int = DisplayServer.window_get_current_screen()
	var screen_size: Vector2i = DisplayServer.screen_get_size(screen)
	if screen_size.x <= 0 or screen_size.y <= 0:
		screen_size = resolution

	var options: Array[Vector2i] = []
	for size: Vector2i in RESOLUTION_PRESETS:
		if size.x <= screen_size.x and size.y <= screen_size.y:
			options.append(size)
	if _is_valid_resolution(screen_size) and not options.has(screen_size):
		options.append(screen_size)
	if _is_valid_resolution(resolution) and not options.has(resolution):
		options.append(resolution)
	if options.is_empty():
		options.append(resolution)
	options.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x * a.y < b.x * b.y
	)
	return options

func set_resolution(value: Vector2i) -> void:
	if not _is_valid_resolution(value):
		push_warning("SETTINGS: Ignoring unsupported resolution %s." % value)
		return
	var screen: int = DisplayServer.window_get_current_screen()
	var screen_size: Vector2i = DisplayServer.screen_get_size(screen)
	if screen_size.x > 0 and (value.x > screen_size.x or value.y > screen_size.y):
		push_warning("SETTINGS: Resolution %s exceeds the current display." % value)
		return

	resolution = value
	if window_mode == 0 or window_mode == 1:
		DisplayServer.window_set_size(resolution)
		if window_mode == 0:
			_center_window()

func set_texture_quality(index: int) -> void:
	if index < 0 or index >= TEXTURE_FILTERS.size():
		push_warning("SETTINGS: Unsupported texture quality %d." % index)
		return
	texture_quality = index
	get_tree().root.canvas_item_default_texture_filter = TEXTURE_FILTERS[index]

func get_texture_quality_options() -> Array[String]:
	return ["LOW - NEAREST", "MEDIUM - LINEAR", "HIGH - MIPMAPS"]

func get_rebindable_actions() -> Array[StringName]:
	return REBINDABLE_ACTIONS

func get_action_label(action: StringName) -> String:
	return String(ACTION_LABELS.get(action, String(action).to_upper().replace("_", " ")))

func get_action_keycode(action: StringName) -> int:
	if not InputMap.has_action(action):
		return 0
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey:
			var key_event := event as InputEventKey
			if key_event.physical_keycode != KEY_NONE:
				return key_event.physical_keycode
			if key_event.keycode != KEY_NONE:
				return key_event.keycode
	return 0

func get_action_key_text(action: StringName) -> String:
	var keycode: int = get_action_keycode(action)
	if keycode == KEY_NONE:
		return "UNBOUND"
	var key_text: String = OS.get_keycode_string(keycode)
	if key_text.is_empty():
		return "KEY %d" % keycode
	return key_text

func is_key_in_use(physical_keycode: int, except_action: StringName = &"") -> bool:
	for action: StringName in REBINDABLE_ACTIONS:
		if action != except_action and get_action_keycode(action) == physical_keycode:
			return true
	return false

func rebind_action(action: StringName, physical_keycode: int) -> Error:
	if not REBINDABLE_ACTIONS.has(action) or physical_keycode <= KEY_NONE:
		return ERR_INVALID_PARAMETER
	if is_key_in_use(physical_keycode, action):
		return ERR_INVALID_PARAMETER

	var previous_keycode: int = get_action_keycode(action)
	_replace_action_key(action, physical_keycode)
	var save_error: Error = save_settings()
	if save_error != OK:
		_replace_action_key(action, previous_keycode)
	return save_error

func reset_key_bindings() -> void:
	for action: StringName in REBINDABLE_ACTIONS:
		_replace_action_key(action, int(_default_key_codes.get(action, 0)))

func _apply_saved_key_bindings() -> void:
	var saved_bindings: Variant = _cfg.get_value("controls", "key_bindings", {})
	if not saved_bindings is Dictionary:
		push_warning("SETTINGS: Ignoring malformed key bindings.")
		return
	for action: StringName in REBINDABLE_ACTIONS:
		var saved_keycode: int = int(saved_bindings.get(String(action), 0))
		if saved_keycode <= KEY_NONE or is_key_in_use(saved_keycode, action):
			continue
		_replace_action_key(action, saved_keycode)

func _replace_action_key(action: StringName, physical_keycode: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)

	var non_keyboard_events: Array[InputEvent] = []
	for event: InputEvent in InputMap.action_get_events(action):
		if not event is InputEventKey:
			non_keyboard_events.append(event)
	InputMap.action_erase_events(action)
	for event: InputEvent in non_keyboard_events:
		InputMap.action_add_event(action, event)

	if physical_keycode > KEY_NONE:
		var key_event := InputEventKey.new()
		key_event.physical_keycode = physical_keycode
		InputMap.action_add_event(action, key_event)

func _read_resolution() -> Vector2i:
	var stored_resolution := Vector2i(
		int(_cfg.get_value("display", "resolution_width", resolution.x)),
		int(_cfg.get_value("display", "resolution_height", resolution.y))
	)
	if _is_valid_resolution(stored_resolution):
		return stored_resolution
	return default_resolution

func _is_valid_resolution(value: Vector2i) -> bool:
	if value.x < MIN_RESOLUTION.x or value.y < MIN_RESOLUTION.y:
		return false
	var screen: int = DisplayServer.window_get_current_screen()
	var screen_size: Vector2i = DisplayServer.screen_get_size(screen)
	return (
		screen_size.x <= 0
		or screen_size.y <= 0
		or (value.x <= screen_size.x and value.y <= screen_size.y)
	)

func _center_window() -> void:
	var screen: int = DisplayServer.window_get_current_screen()
	var screen_position: Vector2i = DisplayServer.screen_get_position(screen)
	var screen_size: Vector2i = DisplayServer.screen_get_size(screen)
	var window_size: Vector2i = DisplayServer.window_get_size()
	if screen_size.x <= 0 or screen_size.y <= 0:
		return
	DisplayServer.window_set_position(screen_position + (screen_size - window_size) / 2)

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
