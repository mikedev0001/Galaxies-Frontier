extends Control

@export_file("*.tscn") var main_menu_scene: String = "res://Scenes/UI/MainMenu/MainMenu.tscn"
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
var _resolution_option: OptionButton
var _texture_quality_option: OptionButton
var _vsync_check: CheckButton
var _fps_limit_option: OptionButton
var _fps_check: CheckButton
var _controls_overlay: ColorRect
var _rebind_buttons: Dictionary[StringName, Button] = {}
var _rebind_status_label: Label
var _rebinding_action: StringName = &""

const FPS_OPTIONS := [0, 30, 60, 90, 120]
const CRT_SCREEN_EFFECT = preload("res://Scripts/UI/HUD/crt_screen_effect.gd")

func _ready() -> void:
	TranslationServer.set_locale("en")
	layout_direction = Control.LAYOUT_DIRECTION_LTR
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	
	_load_settings()
	_build_modern_ui()
	_build_controls_modal()
	CRT_SCREEN_EFFECT.apply_to(self, 100)
	
	_main_container.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(_main_container, "modulate:a", 1.0, fade_duration).set_trans(Tween.TRANS_SINE)

func _input(event: InputEvent) -> void:
	if _is_returning:
		return
	if _rebinding_action != &"":
		_capture_rebind_input(event)
		return
	if event.is_action_pressed("ui_cancel"):
		if is_instance_valid(_controls_overlay) and _controls_overlay.visible:
			_close_controls_modal()
		else:
			_on_back_pressed()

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

	var resolution_row := HBoxContainer.new()
	var resolution_label := Label.new()
	resolution_label.text = "RESOLUTION"
	resolution_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resolution_label.add_theme_font_size_override("font_size", 13)
	resolution_label.add_theme_color_override("font_color", Color("#E0E7FF"))
	resolution_row.add_child(resolution_label)

	_resolution_option = OptionButton.new()
	_resolution_option.custom_minimum_size = Vector2(180, 36)
	for available_resolution: Vector2i in SettingsManager.get_resolution_options():
		_resolution_option.add_item("%d x %d" % [available_resolution.x, available_resolution.y])
		_resolution_option.set_item_metadata(
			_resolution_option.item_count - 1,
			available_resolution
		)
	_resolution_option.select(_find_resolution_index(SettingsManager.resolution))
	_resolution_option.item_selected.connect(_on_resolution_selected)
	_style_option_button(_resolution_option)
	resolution_row.add_child(_resolution_option)
	display_list.add_child(resolution_row)

	var texture_quality_row := HBoxContainer.new()
	var texture_quality_label := Label.new()
	texture_quality_label.text = "TEXTURE QUALITY"
	texture_quality_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texture_quality_label.add_theme_font_size_override("font_size", 13)
	texture_quality_label.add_theme_color_override("font_color", Color("#E0E7FF"))
	texture_quality_row.add_child(texture_quality_label)

	_texture_quality_option = OptionButton.new()
	_texture_quality_option.custom_minimum_size = Vector2(180, 36)
	for quality_option: String in SettingsManager.get_texture_quality_options():
		_texture_quality_option.add_item(quality_option)
	_texture_quality_option.select(SettingsManager.texture_quality)
	_texture_quality_option.item_selected.connect(_on_texture_quality_selected)
	_style_option_button(_texture_quality_option)
	texture_quality_row.add_child(_texture_quality_option)
	display_list.add_child(texture_quality_row)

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
	_resolution_option.disabled = _window_mode_idx == 2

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

	var bindings_scroll := ScrollContainer.new()
	bindings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bindings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modal_vbox.add_child(bindings_scroll)

	var bindings_list := VBoxContainer.new()
	bindings_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bindings_list.add_theme_constant_override("separation", 8)
	bindings_scroll.add_child(bindings_list)
	_rebind_buttons.clear()
	for action: StringName in SettingsManager.get_rebindable_actions():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 18)
		bindings_list.add_child(row)

		var action_label := Label.new()
		action_label.text = SettingsManager.get_action_label(action)
		action_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_label.add_theme_font_size_override("font_size", 13)
		action_label.add_theme_color_override("font_color", Color("#E0E7FF"))
		row.add_child(action_label)

		var key_button := Button.new()
		key_button.custom_minimum_size = Vector2(220, 36)
		key_button.focus_mode = Control.FOCUS_ALL
		_style_small_action_button(key_button)
		key_button.pressed.connect(_begin_rebind.bind(action))
		row.add_child(key_button)
		_rebind_buttons[action] = key_button

	_rebind_status_label = Label.new()
	_rebind_status_label.add_theme_font_size_override("font_size", 12)
	_rebind_status_label.add_theme_color_override("font_color", Color("#A5B4FC"))
	bindings_list.add_child(_rebind_status_label)
	_refresh_rebind_buttons()

	var modal_footer := HBoxContainer.new()
	modal_footer.add_theme_constant_override("separation", 16)
	modal_vbox.add_child(modal_footer)

	var reset_keys_btn := Button.new()
	reset_keys_btn.text = "RESET KEYBINDINGS"
	_style_modern_button(reset_keys_btn, false)
	reset_keys_btn.pressed.connect(_on_reset_key_bindings_pressed)
	modal_footer.add_child(reset_keys_btn)

	var close_btn := Button.new()
	close_btn.text = "CLOSE"
	_style_modern_button(close_btn, true)
	close_btn.pressed.connect(_close_controls_modal)
	modal_footer.add_child(close_btn)

func _open_controls_modal() -> void:
	if not is_instance_valid(_controls_overlay):
		return
	_rebinding_action = &""
	_rebind_status_label.text = ""
	_refresh_rebind_buttons()
	_controls_overlay.modulate.a = 0.0
	_controls_overlay.visible = true
	var tween := create_tween()
	tween.tween_property(_controls_overlay, "modulate:a", 1.0, 0.25).set_trans(Tween.TRANS_SINE)

func _close_controls_modal() -> void:
	if not is_instance_valid(_controls_overlay) or not _controls_overlay.visible:
		return
	_rebinding_action = &""
	_refresh_rebind_buttons()
	var tween := create_tween()
	tween.tween_property(_controls_overlay, "modulate:a", 0.0, 0.2).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(func(): _controls_overlay.visible = false)

func _begin_rebind(action: StringName) -> void:
	_rebinding_action = action
	_rebind_status_label.text = "Press a key for %s. Escape cancels." % SettingsManager.get_action_label(action)
	_refresh_rebind_buttons()

func _capture_rebind_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	get_viewport().set_input_as_handled()

	if key_event.keycode == KEY_ESCAPE:
		_rebinding_action = &""
		_rebind_status_label.text = "Keybinding cancelled."
		_refresh_rebind_buttons()
		return

	var physical_keycode: int = key_event.physical_keycode
	if physical_keycode == KEY_NONE:
		physical_keycode = key_event.keycode
	if physical_keycode == KEY_NONE:
		return
	if SettingsManager.is_key_in_use(physical_keycode, _rebinding_action):
		_rebind_status_label.text = "That key is already assigned. Choose another."
		return

	var action: StringName = _rebinding_action
	var save_error: Error = SettingsManager.rebind_action(action, physical_keycode)
	_rebinding_action = &""
	if save_error != OK:
		_rebind_status_label.text = "Could not save this keybinding."
		_refresh_rebind_buttons()
		return
	_rebind_status_label.text = "%s is now %s." % [
		SettingsManager.get_action_label(action),
		SettingsManager.get_action_key_text(action)
	]
	_refresh_rebind_buttons()

func _refresh_rebind_buttons() -> void:
	for action: StringName in _rebind_buttons:
		var button: Button = _rebind_buttons[action]
		button.text = "PRESS A KEY..." if action == _rebinding_action else SettingsManager.get_action_key_text(action)

func _on_reset_key_bindings_pressed() -> void:
	_rebinding_action = &""
	SettingsManager.reset_key_bindings()
	var save_error: Error = SettingsManager.save_settings()
	_rebind_status_label.text = "Default keybindings restored." if save_error == OK else "Could not save keybindings."
	_refresh_rebind_buttons()

func _find_resolution_index(value: Vector2i) -> int:
	for index: int in range(_resolution_option.item_count):
		if _resolution_option.get_item_metadata(index) == value:
			return index
	return 0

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
	vbox.add_theme_constant_override("separation", 14)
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
	_resolution_option.disabled = index == 2
	SettingsManager.save_settings()

func _on_resolution_selected(index: int) -> void:
	var selected_resolution: Variant = _resolution_option.get_item_metadata(index)
	if not selected_resolution is Vector2i:
		push_error("SETTINGS: Resolution option has invalid metadata.")
		return
	SettingsManager.set_resolution(selected_resolution)
	if SettingsManager.resolution != selected_resolution:
		_resolution_option.select(_find_resolution_index(SettingsManager.resolution))
		return
	SettingsManager.save_settings()

func _on_texture_quality_selected(index: int) -> void:
	SettingsManager.set_texture_quality(index)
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
	SettingsManager.set_window_mode(0)
	SettingsManager.set_resolution(SettingsManager.default_resolution)
	SettingsManager.set_texture_quality(1)
	SettingsManager.reset_key_bindings()
	SettingsManager.vsync = true
	SettingsManager.max_fps = 0
	SettingsManager.show_fps = false

	_master_slider.value = SettingsManager.master_volume
	_music_slider.value = SettingsManager.music_volume
	_sfx_slider.value = SettingsManager.sfx_volume
	_window_option.selected = SettingsManager.window_mode
	_resolution_option.select(_find_resolution_index(SettingsManager.resolution))
	_resolution_option.disabled = false
	_texture_quality_option.selected = SettingsManager.texture_quality
	_vsync_check.button_pressed = SettingsManager.vsync
	_fps_limit_option.selected = _get_fps_option_index(SettingsManager.max_fps)
	_fps_check.button_pressed = SettingsManager.show_fps
	_rebind_status_label.text = "Default keybindings restored."
	_refresh_rebind_buttons()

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
