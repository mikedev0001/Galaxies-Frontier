extends Node2D

const SAVE_GAME_MANAGER = preload("res://Scripts/Save/save_game_manager.gd")

@export_file("*.tscn") var game_scene_path: String = "res://Scenes/SaveSelect/SaveSelect.tscn"
@export_file("*.tscn") var new_game_scene_path: String = "res://Scenes/World/node_2d.tscn"
@export_file("*.tscn") var settings_scene_path: String = "res://Scenes/MainMenu/Settings/Settings.tscn"
@export_file("*.tscn") var info_scene_path: String = "res://Scenes/MainMenu/info/Info.tscn"

@export_group("Modern Layout")
@export var left_margin: float = 85.0
@export var button_width: float = 290.0
@export var primary_button_height: float = 48.0
@export var secondary_button_height: float = 40.0
@export var primary_font_size: int = 15
@export var secondary_font_size: int = 13

const PASSING_BUTTON_SFX: AudioStream = preload("res://SFX/PassingButton.mp3")
const PRESSING_BUTTON_SFX: AudioStream = preload("res://SFX/PressingButton.mp3")

@export_group("Animation Timing")
@export var fade_in_delay: float = 0.4
@export var fade_in_duration: float = 1.4
@export var scene_fade_out_duration: float = 0.45
@export var blink_duration: float = 1.4
@export var button_reveal_duration: float = 0.45

@onready var root_control: Control = $MenuUI/Root
@onready var center_container: CenterContainer = $MenuUI/Root/MenuArea/CenterContainer
@onready var menu_content: VBoxContainer = $MenuUI/Root/MenuArea/CenterContainer/MenuContent
@onready var menu_buttons: VBoxContainer = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/MenuButtons
@onready var press_any_key_label: Label = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/PressAnyKeyLabel
@onready var version_label: Label = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/VersionLabel

@onready var start_button: Button = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/MenuButtons/StartGameButton
@onready var load_button: Button = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/MenuButtons/LoadGameButton
@onready var settings_button: Button = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/MenuButtons/SettingsButton
@onready var info_button: Button = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/MenuButtons/InfoButton
@onready var exit_button: Button = $MenuUI/Root/MenuArea/CenterContainer/MenuContent/MenuButtons/ExitButton

static var _has_unlocked_once: bool = false

var _menu_unlocked: bool = false
var _is_changing_scene: bool = false
var _blink_tween: Tween
var _hover_sfx_player: AudioStreamPlayer

const CRT_SHADER := """
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float scanline_opacity : hint_range(0.0, 1.0) = 0.20;
uniform float vignette_strength : hint_range(0.0, 0.5) = 0.25;
uniform float curvature : hint_range(0.0, 0.05) = 0.012;
uniform float chromatic_aberration : hint_range(0.0, 0.005) = 0.001;

vec2 curve_uv(vec2 uv) {
	uv = uv * 2.0 - 1.0;
	vec2 offset = abs(uv.yx) * curvature;
	uv = uv + uv * offset * offset;
	return uv * 0.5 + 0.5;
}

void fragment() {
	vec2 uv = curve_uv(SCREEN_UV);

	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);
	} else {
		float r = texture(screen_tex, uv + vec2(chromatic_aberration, 0.0)).r;
		float g = texture(screen_tex, uv).g;
		float b = texture(screen_tex, uv - vec2(chromatic_aberration, 0.0)).b;
		vec3 col = vec3(r, g, b);

		float scanline = sin(uv.y * 800.0 * 3.14159) * 0.5 + 0.5;
		col *= 1.0 - (scanline * scanline_opacity);

		vec2 vig_uv = uv * (1.0 - uv.yx);
		float vig = pow(vig_uv.x * vig_uv.y * 15.0, vignette_strength);
		col *= clamp(vig, 0.0, 1.0);

		COLOR = vec4(col, 1.0);
	}
}
"""

func _ready() -> void:
	TranslationServer.set_locale("en")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	SettingsManager.load_and_apply()
	_apply_modern_layout()
	_style_menu_buttons()
	
	start_button.pressed.connect(_on_start_pressed)
	load_button.pressed.connect(_on_load_pressed)
	settings_button.pressed.connect(_on_settings_pressed)
	info_button.pressed.connect(_on_info_pressed)
	exit_button.pressed.connect(_on_exit_pressed)
	_hover_sfx_player = AudioStreamPlayer.new()
	_hover_sfx_player.stream = PASSING_BUTTON_SFX
	add_child(_hover_sfx_player)
	for button: Button in [start_button, load_button, settings_button, info_button, exit_button]:
		button.mouse_entered.connect(_play_button_hover_sfx)
	
	if _has_unlocked_once:
		_menu_unlocked = true
		press_any_key_label.visible = false
		menu_buttons.visible = true
		if is_instance_valid(version_label):
			version_label.visible = true
	else:
		menu_buttons.visible = false
		if is_instance_valid(version_label):
			version_label.visible = false
		press_any_key_label.visible = true
		_start_blink_animation()
		
	_build_crt_layer()
	_play_scene_fade_in()

func _build_crt_layer() -> void:
	var crt_canvas := CanvasLayer.new()
	crt_canvas.layer = 90
	add_child(crt_canvas)

	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crt_canvas.add_child(rect)

	var shader := Shader.new()
	shader.code = CRT_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	rect.material = mat

func _apply_modern_layout() -> void:
	if not is_instance_valid(menu_content):
		return

	root_control.layout_direction = Control.LAYOUT_DIRECTION_LTR
	menu_content.layout_direction = Control.LAYOUT_DIRECTION_LTR

	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(0.02, 0.02, 0.06, 0.78), Color(0.02, 0.02, 0.06, 0.0)])
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.fill_from = Vector2(0.0, 0.5)
	grad_tex.fill_to = Vector2(0.55, 0.5)

	var shadow_rect := TextureRect.new()
	shadow_rect.texture = grad_tex
	shadow_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shadow_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_control.add_child(shadow_rect)
	root_control.move_child(shadow_rect, 0)

	menu_content.reparent(root_control)
	if is_instance_valid(center_container):
		center_container.visible = false

	menu_content.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	menu_content.grow_vertical = Control.GROW_DIRECTION_BOTH
	menu_content.offset_left = left_margin
	menu_content.add_theme_constant_override("separation", 18)

	for child in menu_content.get_children():
		if child is HSeparator or child is ColorRect:
			child.visible = false
		elif child is Label:
			child.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			if child == press_any_key_label:
				child.add_theme_color_override("font_color", Color("#E0E7FF"))
			elif "Subtitle" in child.name:
				child.add_theme_color_override("font_color", Color("#A5B4FC"))
			elif "Version" in child.name:
				child.add_theme_color_override("font_color", Color("#64748B"))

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

	var buttons := [start_button, load_button, settings_button, info_button, exit_button]
	for btn in buttons:
		btn.modulate.a = 0.0
	if is_instance_valid(version_label):
		version_label.modulate.a = 0.0

	var tween := create_tween()
	tween.tween_property(press_any_key_label, "modulate:a", 0.0, 0.55).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(func():
		press_any_key_label.visible = false
		menu_buttons.visible = true
		if is_instance_valid(version_label):
			version_label.visible = true
	)
	tween.tween_interval(0.15)

	for btn in buttons:
		tween.tween_property(btn, "modulate:a", 1.0, button_reveal_duration).set_trans(Tween.TRANS_SINE)

	if is_instance_valid(version_label):
		tween.tween_property(version_label, "modulate:a", 1.0, 0.55).set_trans(Tween.TRANS_SINE)

func _start_blink_animation() -> void:
	_blink_tween = create_tween().set_loops()
	_blink_tween.tween_property(press_any_key_label, "modulate:a", 0.25, blink_duration).set_trans(Tween.TRANS_SINE)
	_blink_tween.tween_property(press_any_key_label, "modulate:a", 1.0, blink_duration).set_trans(Tween.TRANS_SINE)

func _style_menu_buttons() -> void:
	menu_buttons.add_theme_constant_override("separation", 8)
	_style_button(start_button, true)
	_style_button(load_button, false)
	_style_button(settings_button, false)
	_style_button(info_button, false)
	_style_button(exit_button, false)

func _style_button(button: Button, primary: bool) -> void:
	var btn_height := primary_button_height if primary else secondary_button_height
	button.custom_minimum_size = Vector2(button_width, btn_height)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", primary_font_size if primary else secondary_font_size)
	button.add_theme_color_override("font_color", Color("#FFFFFF") if primary else Color("#94A3B8"))
	button.add_theme_color_override("font_hover_color", Color("#FFFFFF"))
	button.add_theme_color_override("font_pressed_color", Color("#A5B4FC"))
	button.add_theme_color_override("font_focus_color", Color("#FFFFFF"))

	var normal := StyleBoxFlat.new()
	var hover := StyleBoxFlat.new()
	var pressed := StyleBoxFlat.new()

	normal.bg_color = Color(0.39, 0.40, 0.95, 0.14) if primary else Color(1, 1, 1, 0.02)
	normal.border_color = Color("#818CF8") if primary else Color(1, 1, 1, 0.18)
	normal.border_width_left = 4 if primary else 2
	normal.set_content_margin(SIDE_LEFT, 18.0)

	hover.bg_color = Color(0.39, 0.40, 0.95, 0.32) if primary else Color(0.39, 0.40, 0.95, 0.18)
	hover.border_color = Color("#FFFFFF") if primary else Color("#818CF8")
	hover.border_width_left = 6
	hover.set_content_margin(SIDE_LEFT, 28.0)

	pressed.bg_color = Color(0.39, 0.40, 0.95, 0.48)
	pressed.border_color = Color("#FFFFFF")
	pressed.border_width_left = 6
	pressed.set_content_margin(SIDE_LEFT, 28.0)

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", hover)

func _on_start_pressed() -> void:
	_play_button_press_sfx()

	var free_slot: int = SAVE_GAME_MANAGER.get_first_empty_slot()
	if free_slot == 0:
		get_tree().root.set_meta("save_select_mode", "start")
		SettingsManager.set_meta("save_select_mode", "start")
		_change_scene(game_scene_path, "SAVE PROFILE")
		return

	get_tree().root.set_meta("active_save_slot", free_slot)
	SettingsManager.set_meta("active_save_slot", free_slot)
	get_tree().root.remove_meta("save_select_mode")
	if SettingsManager.has_meta("save_select_mode"):
		SettingsManager.remove_meta("save_select_mode")
	_change_scene(new_game_scene_path, "NEW GAME")

func _on_load_pressed() -> void:
	_play_button_press_sfx()
	get_tree().root.set_meta("save_select_mode", "load")
	SettingsManager.set_meta("save_select_mode", "load")
	_change_scene(game_scene_path, "SAVE SELECT")

func _play_button_press_sfx() -> void:
	var pressing_sfx_player := AudioStreamPlayer.new()
	pressing_sfx_player.stream = PRESSING_BUTTON_SFX
	pressing_sfx_player.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child(pressing_sfx_player)
	pressing_sfx_player.finished.connect(pressing_sfx_player.queue_free)
	pressing_sfx_player.play()

func _play_button_hover_sfx() -> void:
	_hover_sfx_player.play()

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
