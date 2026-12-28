extends Control

const SAVE_GAME_MANAGER = preload("res://Scripts/Save/save_game_manager.gd")

@export_file("*.tscn") var gameplay_scene: String = "res://Scenes/World/node_2d.tscn"
@export_file("*.tscn") var main_menu_scene: String = "res://Scenes/MainMenu/MainMenu.tscn"
@export var fade_duration: float = 0.45

@export_group("Slot Sizing")
@export var full_slot_width: float = 420.0
@export var delete_btn_width: float = 48.0
@export var row_separation: int = 10
@export var slot_height: float = 52.0

@onready var background: ColorRect = $Background
@onready var content: VBoxContainer = $CenterContainer/Content
@onready var title_label: Label = $CenterContainer/Content/TitleLabel
@onready var back_button: Button = $CenterContainer/Content/BackButton

@onready var slot_rows := [
	$CenterContainer/Content/Slot1Row,
	$CenterContainer/Content/Slot2Row,
	$CenterContainer/Content/Slot3Row
]

var _is_transitioning: bool = false
var _selection_mode: String = "start"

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
	layout_direction = Control.LAYOUT_DIRECTION_LTR
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_selection_mode = "load" if str(
		get_tree().root.get_meta(
			"save_select_mode",
			SettingsManager.get_meta("save_select_mode", "start")
		)
	) == "load" else "start"
	get_tree().root.remove_meta("save_select_mode")
	if SettingsManager.has_meta("save_select_mode"):
		SettingsManager.remove_meta("save_select_mode")
	
	_setup_background_and_crt()
	_style_header()
	_setup_slots()
	_style_back_button()
	back_button.pressed.connect(_on_back_pressed)
	
	content.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(content, "modulate:a", 1.0, fade_duration).set_trans(Tween.TRANS_SINE)

func _input(event: InputEvent) -> void:
	if _is_transitioning:
		return
	if event.is_action_pressed("ui_cancel"):
		_on_back_pressed()

func _setup_background_and_crt() -> void:
	if is_instance_valid(background):
		background.color = Color("#060512")

	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(0.16, 0.12, 0.38, 0.35), Color(0.02, 0.02, 0.06, 0.0)])
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.fill_from = Vector2(0.0, 0.0)
	grad_tex.fill_to = Vector2(0.85, 0.85)

	var glow_rect := TextureRect.new()
	glow_rect.texture = grad_tex
	glow_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(glow_rect)
	move_child(glow_rect, 1)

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

func _style_header() -> void:
	content.add_theme_constant_override("separation", 18)
	if is_instance_valid(title_label):
		title_label.text = "SELECT SAVED GAME" if _selection_mode == "load" else "SELECT SAVE PROFILE"
		title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title_label.add_theme_font_size_override("font_size", 24)
		title_label.add_theme_color_override("font_color", Color("#FFFFFF"))

func _setup_slots() -> void:
	for i in range(slot_rows.size()):
		var row: HBoxContainer = slot_rows[i]
		row.add_theme_constant_override("separation", row_separation)
		
		var slot_btn: Button = row.get_child(0)
		var del_btn: Button = row.get_child(1)
		
		_style_slot_button(slot_btn)
		_style_delete_button(del_btn)
		
		slot_btn.pressed.connect(_on_slot_selected.bind(i))
		del_btn.pressed.connect(_on_delete_pressed.bind(i))
		
	_refresh_slots_ui()

func _refresh_slots_ui() -> void:
	for i in range(slot_rows.size()):
		var row: HBoxContainer = slot_rows[i]
		var slot_btn: Button = row.get_child(0)
		var del_btn: Button = row.get_child(1)
		
		var summary: Dictionary = SAVE_GAME_MANAGER.get_slot_summary(i + 1)
		var save_exists: bool = bool(summary.get("exists", false))
		var has_data: bool = bool(summary.get("valid", false))

		slot_btn.disabled = (_selection_mode == "load" and not has_data) or (save_exists and not has_data)
		del_btn.visible = save_exists

		if has_data:
			var saved_at: String = String(summary.get("saved_at", ""))
			if saved_at.length() > 16:
				saved_at = saved_at.substr(0, 16).replace("T", " ")
			slot_btn.text = "SLOT %02d  //  %s  //  %d CR" % [
				i + 1,
				saved_at,
				int(summary.get("credits", 0))
			]
			slot_btn.tooltip_text = "Last saved: %s\nCredits: %d" % [
				String(summary.get("saved_at", "")),
				int(summary.get("credits", 0))
			]
			slot_btn.custom_minimum_size.x = full_slot_width - delete_btn_width - row_separation
			slot_btn.add_theme_color_override("font_color", Color("#FFFFFF"))
		elif save_exists:
			slot_btn.text = "SLOT %02d  //  INVALID SAVE" % (i + 1)
			slot_btn.tooltip_text = "This save is invalid or from an unsupported version. Delete it to reuse the slot."
			slot_btn.custom_minimum_size.x = full_slot_width - delete_btn_width - row_separation
			slot_btn.add_theme_color_override("font_color", Color("#F87171"))
		elif _selection_mode == "load":
			slot_btn.text = "SLOT %02d  //  EMPTY" % (i + 1)
			slot_btn.tooltip_text = ""
			slot_btn.custom_minimum_size.x = full_slot_width
			slot_btn.add_theme_color_override("font_color", Color("#64748B"))
		else:
			slot_btn.text = "SLOT %02d  //  [ NEW GAME ]" % (i + 1)
			slot_btn.tooltip_text = ""
			slot_btn.custom_minimum_size.x = full_slot_width
			slot_btn.add_theme_color_override("font_color", Color("#94A3B8"))

func _on_slot_selected(index: int) -> void:
	if _is_transitioning:
		return
	if gameplay_scene.is_empty():
		push_warning("SAVE SELECT: Assign Gameplay .tscn in Inspector!")
		return

	var summary: Dictionary = SAVE_GAME_MANAGER.get_slot_summary(index + 1)
	var has_data: bool = bool(summary.get("valid", false))
	var save_exists: bool = bool(summary.get("exists", false))
	if (_selection_mode == "load" and not has_data) or (save_exists and not has_data):
		return

	get_tree().root.set_meta("active_save_slot", index + 1)
	SettingsManager.set_meta("active_save_slot", index + 1)
		
	_change_scene_smooth(gameplay_scene)

func _on_delete_pressed(index: int) -> void:
	var save_path := "user://save_slot_%d.cfg" % (index + 1)
	if FileAccess.file_exists(save_path):
		var error: Error = DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
		if error != OK:
			push_error("SAVE SELECT: Could not delete slot %02d (error %d)." % [index + 1, error])
		elif (
			int(SettingsManager.get_meta("active_save_slot", 0)) == index + 1
			or int(get_tree().root.get_meta("active_save_slot", 0)) == index + 1
		):
			SettingsManager.remove_meta("active_save_slot")
			get_tree().root.remove_meta("active_save_slot")
	_refresh_slots_ui()

func _on_back_pressed() -> void:
	if _is_transitioning:
		return
	if main_menu_scene.is_empty():
		push_warning("SAVE SELECT: Assign MainMenu .tscn in Inspector!")
		return
	_change_scene_smooth(main_menu_scene)

func _change_scene_smooth(target_scene: String) -> void:
	_is_transitioning = true
	var tween := create_tween()
	tween.tween_property(content, "modulate:a", 0.0, fade_duration).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(func(): get_tree().change_scene_to_file(target_scene))

func _style_slot_button(button: Button) -> void:
	button.custom_minimum_size = Vector2(full_slot_width, slot_height)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", 13)
	button.add_theme_color_override("font_hover_color", Color("#FFFFFF"))
	button.add_theme_color_override("font_pressed_color", Color("#A5B4FC"))

	var normal := StyleBoxFlat.new()
	var hover := StyleBoxFlat.new()
	
	normal.bg_color = Color(0.07, 0.06, 0.18, 0.72)
	normal.border_color = Color("#818CF8")
	normal.border_width_left = 4
	normal.set_content_margin(SIDE_LEFT, 18.0)
	normal.set_content_margin(SIDE_RIGHT, 16.0)

	hover.bg_color = Color(0.39, 0.40, 0.95, 0.28)
	hover.border_color = Color("#FFFFFF")
	hover.border_width_left = 6
	hover.set_content_margin(SIDE_LEFT, 26.0)
	hover.set_content_margin(SIDE_RIGHT, 16.0)

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_stylebox_override("focus", hover)

func _style_delete_button(button: Button) -> void:
	button.custom_minimum_size = Vector2(delete_btn_width, slot_height)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.expand_icon = true
	button.focus_mode = Control.FOCUS_NONE
	
	if button.icon != null:
		var img := button.icon.get_image()
		if img != null:
			img = img.duplicate()
			for y in range(img.get_height()):
				for x in range(img.get_width()):
					var px := img.get_pixel(x, y)
					if px.a > 0.0:
						img.set_pixel(x, y, Color(1.0, 1.0, 1.0, px.a))
			button.icon = ImageTexture.create_from_image(img)

	button.add_theme_color_override("icon_normal_color", Color("#F87171"))
	button.add_theme_color_override("icon_hover_color", Color("#FFFFFF"))
	button.add_theme_color_override("icon_pressed_color", Color("#FFFFFF"))

	var normal := StyleBoxFlat.new()
	var hover := StyleBoxFlat.new()
	for style in [normal, hover]:
		style.set_content_margin_all(14.0)

	normal.bg_color = Color(0.18, 0.05, 0.08, 0.72)
	normal.border_color = Color("#EF4444")
	normal.border_width_right = 3

	hover.bg_color = Color("#DC2626")
	hover.border_color = Color("#FFFFFF")
	hover.border_width_right = 4

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)

func _style_back_button() -> void:
	back_button.custom_minimum_size = Vector2(260.0, 42.0)
	back_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	back_button.focus_mode = Control.FOCUS_ALL
	back_button.add_theme_font_size_override("font_size", 13)
	back_button.add_theme_color_override("font_color", Color("#94A3B8"))
	back_button.add_theme_color_override("font_hover_color", Color("#FFFFFF"))

	var normal := StyleBoxFlat.new()
	var hover := StyleBoxFlat.new()

	normal.bg_color = Color(1, 1, 1, 0.03)
	normal.border_color = Color(1, 1, 1, 0.18)
	normal.border_width_left = 2
	normal.set_content_margin(SIDE_LEFT, 18.0)

	hover.bg_color = Color(0.39, 0.40, 0.95, 0.22)
	hover.border_color = Color("#818CF8")
	hover.border_width_left = 5
	hover.set_content_margin(SIDE_LEFT, 26.0)

	back_button.add_theme_stylebox_override("normal", normal)
	back_button.add_theme_stylebox_override("hover", hover)
	back_button.add_theme_stylebox_override("pressed", hover)
	back_button.add_theme_stylebox_override("focus", hover)
