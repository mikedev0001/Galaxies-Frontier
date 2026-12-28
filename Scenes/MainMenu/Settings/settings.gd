extends Control

@export_file("*.tscn") var main_menu_scene: String = "res://Scenes/MainMenu/MainMenu.tscn"
@export var fade_duration: float = 0.45

var _is_returning: bool = false

var _master_vol: float = 0.85
var _music_vol: float = 0.80
var _sfx_vol: float = 0.90
var _window_mode_idx: int = 0
var _vsync_enabled: bool = true
var _max_fps_val: int = 0
var _show_fps: bool = false

var _main_container: VBoxContainer
var _master_slider: HSlider
var _master_val_lbl: Label
var _music_slider: HSlider
var _music_val_lbl: Label
var _sfx_slider: HSlider
var _sfx_val_lbl: Label
var _window_option: OptionButton
var _vsync_check: CheckButton
var _fps_limit_option: OptionButton
var _fps_check: CheckButton
var _controls_overlay: ColorRect

const FPS_OPTIONS := [0, 30, 60, 90, 120]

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
	
	_load_settings()
	_build_modern_ui()
	_build_controls_modal()
	_build_crt_layer()
	
	_main_container.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(_main_container, "modulate:a", 1.0, fade_duration).set_trans(Tween.TRANS_SINE)

func _input(event: InputEvent) -> void:
	if _is_returning:
		return
	if event.is_action_pressed("ui_cancel"):
		if is_instance_valid(_controls_overlay) and _controls_overlay.visible:
			_close_controls_modal()
		else:
			_on_back_pressed()

func _build_crt_layer() -> void:
	var crt_canvas := CanvasLayer.new()
	crt_canvas.layer = 100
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

func _build_modern_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#060512")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(0.16, 0.12, 0.38, 0.35), Color(0.02, 0.02, 0.06, 0.0)])
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.fill_from = Vector2(0.0, 0.0)
	grad_tex.fill_to = Vector2(0.8, 0.8)

	var glow_rect := TextureRect.new()
	glow_rect.texture = grad_tex
	glow_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(glow_rect)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 85)
	margin.add_theme_constant_override("margin_right", 85)
	margin.add_theme_constant_override("margin_top", 50)
	margin.add_theme_constant_override("margin_bottom", 50)
	add_child(margin)

	_main_container = VBoxContainer.new()
	_main_container.add_theme_constant_override("separation", 24)
	margin.add_child(_main_container)

	var header_box := VBoxContainer.new()
	header_box.add_theme_constant_override("separation", 4)
	_main_container.add_child(header_box)

	var title := Label.new()
	title.text = "SYSTEM SETTINGS"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color("#FFFFFF"))
	header_box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "CONFIGURE AUDIO, DISPLAY & INPUT PARAMETERS"
	subtitle.add_theme_font_size_override("font_size", 11)
	subtitle.add_theme_color_override("font_color", Color("#A5B4FC"))
	header_box.add_child(subtitle)

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 50)
	_main_container.add_child(columns)

	var audio_col := _create_section_panel("AUDIO SYSTEMS")
	columns.add_child(audio_col)
	var audio_list: VBoxContainer = audio_col.get_child(0)

	var m_row := _create_slider_row("MASTER VOLUME", _master_vol)
	_master_slider = m_row["slider"]
	_master_val_lbl = m_row["value_label"]
	_master_slider.value_changed.connect(_on_master_changed)
	audio_list.add_child(m_row["root"])

	var mu_row := _create_slider_row("MUSIC VOLUME", _music_vol)
	_music_slider = mu_row["slider"]
	_music_val_lbl = mu_row["value_label"]
	_music_slider.value_changed.connect(_on_music_changed)
	audio_list.add_child(mu_row["root"])

	var s_row := _create_slider_row("SFX & WEAPONS", _sfx_vol)
	_sfx_slider = s_row["slider"]
	_sfx_val_lbl = s_row["value_label"]
	_sfx_slider.value_changed.connect(_on_sfx_changed)
	audio_list.add_child(s_row["root"])

	var display_col := _create_section_panel("DISPLAY & INPUT")
	columns.add_child(display_col)
	var display_list: VBoxContainer = display_col.get_child(0)

	var win_box := HBoxContainer.new()
	var win_lbl := Label.new()
	win_lbl.text = "DISPLAY MODE"
	win_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	win_lbl.add_theme_font_size_override("font_size", 13)
	win_lbl.add_theme_color_override("font_color", Color("#E0E7FF"))
	win_box.add_child(win_lbl)

	_window_option = OptionButton.new()
	_window_option.custom_minimum_size = Vector2(180, 36)
	_window_option.add_item("WINDOWED", 0)
	_window_option.add_item("FULLSCREEN", 1)
	_window_option.add_item("BORDERLESS", 2)
	_window_option.selected = _window_mode_idx
	_window_option.item_selected.connect(_on_window_mode_selected)
	_style_option_button(_window_option)
	win_box.add_child(_window_option)
	display_list.add_child(win_box)

	var vsync_row := _create_toggle_row("V-SYNC (VERTICAL SYNC)", _vsync_enabled)
	_vsync_check = vsync_row["check"]
	_vsync_check.toggled.connect(_on_vsync_toggled)
	display_list.add_child(vsync_row["root"])

	var fps_lim_box := HBoxContainer.new()
	var fps_lim_lbl := Label.new()
	fps_lim_lbl.text = "FPS LIMITER"
	fps_lim_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fps_lim_lbl.add_theme_font_size_override("font_size", 13)
	fps_lim_lbl.add_theme_color_override("font_color", Color("#E0E7FF"))
	fps_lim_box.add_child(fps_lim_lbl)

	_fps_limit_option = OptionButton.new()
	_fps_limit_option.custom_minimum_size = Vector2(180, 36)
	_fps_limit_option.add_item("UNLIMITED", 0)
	_fps_limit_option.add_item("30 FPS", 1)
	_fps_limit_option.add_item("60 FPS", 2)
	_fps_limit_option.add_item("90 FPS", 3)
	_fps_limit_option.add_item("120 FPS", 4)
	_fps_limit_option.selected = _get_fps_option_index(_max_fps_val)
	_fps_limit_option.item_selected.connect(_on_fps_limit_selected)
	_style_option_button(_fps_limit_option)
	fps_lim_box.add_child(_fps_limit_option)
	display_list.add_child(fps_lim_box)

	var fps_row := _create_toggle_row("SHOW FPS COUNTER", _show_fps)
	_fps_check = fps_row["check"]
	_fps_check.toggled.connect(_on_fps_toggled)
	display_list.add_child(fps_row["root"])

	var input_box := HBoxContainer.new()
	var input_lbl := Label.new()
	input_lbl.text = "CONTROLS & KEYBINDINGS"
	input_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input_lbl.add_theme_font_size_override("font_size", 13)
	input_lbl.add_theme_color_override("font_color", Color("#E0E7FF"))
	input_box.add_child(input_lbl)

	var input_btn := Button.new()
	input_btn.text = "CONFIGURE"
	input_btn.custom_minimum_size = Vector2(180, 36)
	input_btn.focus_mode = Control.FOCUS_NONE
	_style_small_action_button(input_btn)
	input_btn.pressed.connect(_open_controls_modal)
	input_box.add_child(input_btn)
	display_list.add_child(input_box)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 16)
	_main_container.add_child(footer)

	var back_btn := Button.new()
	back_btn.text = "BACK TO MENU"
	_style_modern_button(back_btn, true)
	back_btn.pressed.connect(_on_back_pressed)
	footer.add_child(back_btn)

	var reset_btn := Button.new()
	reset_btn.text = "RESET DEFAULTS"
	_style_modern_button(reset_btn, false)
	reset_btn.pressed.connect(_on_reset_pressed)
	footer.add_child(reset_btn)

func _get_fps_option_index(fps_val: int) -> int:
	var idx := FPS_OPTIONS.find(fps_val)
	return idx if idx >= 0 else 0

func _build_controls_modal() -> void:
	_controls_overlay = ColorRect.new()
	_controls_overlay.color = Color(0.01, 0.01, 0.04, 0.85)
	_controls_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_controls_overlay.visible = false
	add_child(_controls_overlay)

	var modal_panel := PanelContainer.new()
	modal_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_panel.offset_left = 70.0
	modal_panel.offset_top = 45.0
	modal_panel.offset_right = -70.0
	modal_panel.offset_bottom = -45.0

	var style := StyleBoxFlat.new()
	style.bg_color = Color("#0D0B24")
	style.border_color = Color("#6366F1")
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(32)
	modal_panel.add_theme_stylebox_override("panel", style)
	_controls_overlay.add_child(modal_panel)

	var modal_vbox := VBoxContainer.new()
	modal_vbox.add_theme_constant_override("separation", 18)
	modal_panel.add_child(modal_vbox)

	var modal_title := Label.new()
	modal_title.text = "CONTROLS & KEYBINDINGS"
	modal_title.add_theme_font_size_override("font_size", 22)
	modal_title.add_theme_color_override("font_color", Color("#FFFFFF"))
	modal_vbox.add_child(modal_title)

	var empty_body := Control.new()
	empty_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_vbox.add_child(empty_body)

	var close_btn := Button.new()
	close_btn.text = "CLOSE"
	_style_modern_button(close_btn, true)
	close_btn.pressed.connect(_close_controls_modal)
	modal_vbox.add_child(close_btn)

func _open_controls_modal() -> void:
	if not is_instance_valid(_controls_overlay):
		return
	_controls_overlay.modulate.a = 0.0
	_controls_overlay.visible = true
	var tween := create_tween()
	tween.tween_property(_controls_overlay, "modulate:a", 1.0, 0.25).set_trans(Tween.TRANS_SINE)

func _close_controls_modal() -> void:
	if not is_instance_valid(_controls_overlay) or not _controls_overlay.visible:
		return
	var tween := create_tween()
	tween.tween_property(_controls_overlay, "modulate:a", 0.0, 0.2).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(func(): _controls_overlay.visible = false)

func _create_section_panel(section_title: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.06, 0.18, 0.65)
	style.border_color = Color("#4F46E5")
	style.border_width_left = 3
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 20)
	panel.add_child(vbox)

	var lbl := Label.new()
	lbl.text = section_title
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", Color("#818CF8"))
	vbox.add_child(lbl)

	return panel

func _create_slider_row(label_text: String, initial_val: float) -> Dictionary:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)

	var top := HBoxContainer.new()
	box.add_child(top)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color("#E0E7FF"))
	top.add_child(lbl)

	var val_lbl := Label.new()
	val_lbl.text = "%d%%" % int(round(initial_val * 100.0))
	val_lbl.add_theme_font_size_override("font_size", 13)
	val_lbl.add_theme_color_override("font_color", Color("#A5B4FC"))
	top.add_child(val_lbl)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = initial_val

	var s_bg := StyleBoxFlat.new()
	s_bg.bg_color = Color("#1E1B4B")
	s_bg.set_corner_radius_all(3)
	s_bg.set_content_margin(SIDE_TOP, 4)
	s_bg.set_content_margin(SIDE_BOTTOM, 4)

	var s_fill := StyleBoxFlat.new()
	s_fill.bg_color = Color("#6366F1")
	s_fill.set_corner_radius_all(3)

	slider.add_theme_stylebox_override("slider", s_bg)
	slider.add_theme_stylebox_override("grabber_area", s_fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", s_fill)
	box.add_child(slider)

	return {"root": box, "slider": slider, "value_label": val_lbl}

func _create_toggle_row(label_text: String, initial_state: bool) -> Dictionary:
	var box := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color("#E0E7FF"))
	box.add_child(lbl)

	var check := CheckButton.new()
	check.button_pressed = initial_state
	check.focus_mode = Control.FOCUS_NONE
	box.add_child(check)

	return {"root": box, "check": check}

func _style_option_button(opt: OptionButton) -> void:
	opt.add_theme_font_size_override("font_size", 12)
	opt.add_theme_color_override("font_color", Color("#FFFFFF"))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#1E1B4B")
	normal.border_color = Color("#6366F1")
	normal.set_border_width_all(1)
	normal.set_content_margin(SIDE_LEFT, 12)
	opt.add_theme_stylebox_override("normal", normal)
	opt.add_theme_stylebox_override("hover", normal)

func _style_small_action_button(btn: Button) -> void:
	btn.add_theme_font_size_override("font_size", 12)
	btn.add_theme_color_override("font_color", Color("#FFFFFF"))
	btn.add_theme_color_override("font_hover_color", Color("#FFFFFF"))

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#1E1B4B")
	normal.border_color = Color("#6366F1")
	normal.set_border_width_all(1)

	var hover := StyleBoxFlat.new()
	hover.bg_color = Color("#4F46E5")
	hover.border_color = Color("#A5B4FC")
	hover.set_border_width_all(1)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)

func _style_modern_button(button: Button, primary: bool) -> void:
	button.custom_minimum_size = Vector2(240.0, 44.0)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size", 13)
	button.add_theme_color_override("font_color", Color("#FFFFFF") if primary else Color("#94A3B8"))
	button.add_theme_color_override("font_hover_color", Color("#FFFFFF"))

	var normal := StyleBoxFlat.new()
	var hover := StyleBoxFlat.new()

	normal.bg_color = Color(0.39, 0.40, 0.95, 0.16) if primary else Color(1, 1, 1, 0.03)
	normal.border_color = Color("#818CF8") if primary else Color(1, 1, 1, 0.18)
	normal.border_width_left = 4 if primary else 2
	normal.set_content_margin(SIDE_LEFT, 18.0)

	hover.bg_color = Color(0.39, 0.40, 0.95, 0.34) if primary else Color(0.39, 0.40, 0.95, 0.18)
	hover.border_color = Color("#FFFFFF") if primary else Color("#818CF8")
	hover.border_width_left = 6
	hover.set_content_margin(SIDE_LEFT, 26.0)

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_stylebox_override("focus", hover)

func _on_master_changed(val: float) -> void:
	SettingsManager.master_volume = val
	_master_val_lbl.text = "%d%%" % int(round(val * 100.0))
	SettingsManager.set_bus_volume("Master", val)
	SettingsManager.save_settings()

func _on_music_changed(val: float) -> void:
	SettingsManager.music_volume = val
	_music_val_lbl.text = "%d%%" % int(round(val * 100.0))
	SettingsManager.set_bus_volume("Music", val)
	SettingsManager.save_settings()

func _on_sfx_changed(val: float) -> void:
	SettingsManager.sfx_volume = val
	_sfx_val_lbl.text = "%d%%" % int(round(val * 100.0))
	SettingsManager.set_bus_volume("SFX", val)
	SettingsManager.save_settings()

func _on_window_mode_selected(index: int) -> void:
	SettingsManager.set_window_mode(index)
	SettingsManager.save_settings()

func _on_vsync_toggled(enabled: bool) -> void:
	SettingsManager.set_vsync(enabled)
	SettingsManager.save_settings()

func _on_fps_limit_selected(index: int) -> void:
	var fps_val: int = FPS_OPTIONS[index] if index < FPS_OPTIONS.size() else 0
	SettingsManager.set_max_fps(fps_val)
	SettingsManager.save_settings()

func _on_fps_toggled(enabled: bool) -> void:
	SettingsManager.set_show_fps(enabled)
	SettingsManager.save_settings()

func _on_reset_pressed() -> void:
	SettingsManager.master_volume = 0.85
	SettingsManager.music_volume = 0.80
	SettingsManager.sfx_volume = 0.90
	SettingsManager.window_mode = 0
	SettingsManager.vsync = true
	SettingsManager.max_fps = 0
	SettingsManager.show_fps = false

	_master_slider.value = SettingsManager.master_volume
	_music_slider.value = SettingsManager.music_volume
	_sfx_slider.value = SettingsManager.sfx_volume
	_window_option.selected = SettingsManager.window_mode
	_vsync_check.button_pressed = SettingsManager.vsync
	_fps_limit_option.selected = _get_fps_option_index(SettingsManager.max_fps)
	_fps_check.button_pressed = SettingsManager.show_fps

	SettingsManager.apply_all()
	SettingsManager.save_settings()

func _load_settings() -> void:
	SettingsManager.load_and_apply()
	_master_vol = SettingsManager.master_volume
	_music_vol = SettingsManager.music_volume
	_sfx_vol = SettingsManager.sfx_volume
	_window_mode_idx = SettingsManager.window_mode
	_vsync_enabled = SettingsManager.vsync
	_max_fps_val = SettingsManager.max_fps
	_show_fps = SettingsManager.show_fps

func _on_back_pressed() -> void:
	if _is_returning:
		return
	if main_menu_scene.is_empty():
		return
	_is_returning = true
	var tween := create_tween()
	tween.tween_property(_main_container, "modulate:a", 0.0, fade_duration * 0.8).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(func(): get_tree().change_scene_to_file(main_menu_scene))
