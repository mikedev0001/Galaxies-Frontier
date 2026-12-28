extends Control

@export_file("*.tscn") var gameplay_scene: String = ""
@export_file("*.tscn") var main_menu_scene: String = "res://Scenes/MainMenu/MainMenu.tscn"
@export var fade_duration: float = 0.45

@export_group("Slot Sizing")
@export var full_slot_width: float = 360.0
@export var delete_btn_width: float = 44.0
@export var row_separation: int = 10
@export var slot_height: float = 44.0

@onready var content: VBoxContainer = $CenterContainer/Content
@onready var back_button: Button = $CenterContainer/Content/BackButton

@onready var slot_rows := [
	$CenterContainer/Content/Slot1Row,
	$CenterContainer/Content/Slot2Row,
	$CenterContainer/Content/Slot3Row
]

var _mock_saves := [
	"SLOT 01  —  SECTOR 01  |  1,250 CR",
	"",
	""
]

var _is_transitioning: bool = false

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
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
		
		var has_data: bool = not _mock_saves[i].is_empty()
		slot_btn.text = _mock_saves[i] if has_data else "SLOT 0%d  —  [ EMPTY ]" % (i + 1)
		del_btn.visible = has_data
		
		if has_data:
			slot_btn.custom_minimum_size.x = full_slot_width - delete_btn_width - row_separation
		else:
			slot_btn.custom_minimum_size.x = full_slot_width

func _on_slot_selected(index: int) -> void:
	if _is_transitioning:
		return
	if gameplay_scene.is_empty():
		push_warning("SAVE SELECT: Assign Gameplay .tscn in Inspector!")
		return
	_change_scene_smooth(gameplay_scene)

func _on_delete_pressed(index: int) -> void:
	_mock_saves[index] = ""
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
	button.add_theme_font_size_override("font_size", 12)
	button.add_theme_color_override("font_color", Color("#D7E7EF"))
	button.add_theme_color_override("font_hover_color", Color("#65E3FA"))

	var normal := StyleBoxFlat.new()
	var hover := StyleBoxFlat.new()
	for style in [normal, hover]:
		style.set_corner_radius_all(3)
		style.set_content_margin(SIDE_LEFT, 16.0)
		style.set_content_margin(SIDE_RIGHT, 16.0)
	normal.bg_color = Color(0.025, 0.07, 0.105, 0.72)
	normal.border_color = Color("#29495D")
	normal.set_border_width_all(1)
	hover.bg_color = Color(0.05, 0.17, 0.22, 0.92)
	hover.border_color = Color("#54DFFF")
	hover.set_border_width_all(1)

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)

func _style_delete_button(button: Button) -> void:
	button.custom_minimum_size = Vector2(delete_btn_width, slot_height)
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.expand_icon = true
	
	# تحويل الأيقونة السوداء إلى بيضاء برمجياً لتقبل التلوين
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

	# تلوين الأيقونة في الحالات المختلفة
	button.add_theme_color_override("icon_normal_color", Color("#FF6B6B"))
	button.add_theme_color_override("icon_hover_color", Color("#FFFFFF"))
	button.add_theme_color_override("icon_pressed_color", Color("#FFFFFF"))
	button.add_theme_color_override("icon_focus_color", Color("#FF6B6B"))

	var normal := StyleBoxFlat.new()
	var hover := StyleBoxFlat.new()
	for style in [normal, hover]:
		style.set_corner_radius_all(3)
		style.set_content_margin_all(10.0)
	normal.bg_color = Color(0.18, 0.04, 0.05, 0.75)
	normal.border_color = Color("#6E2228")
	normal.set_border_width_all(1)
	hover.bg_color = Color("#C92A2A")
	hover.border_color = Color("#FF6B6B")
	hover.set_border_width_all(1)

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)

func _style_back_button() -> void:
	back_button.custom_minimum_size = Vector2(260.0, 38.0)
	back_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back_button.add_theme_font_size_override("font_size", 12)
	back_button.add_theme_color_override("font_color", Color("#D7E7EF"))
	back_button.add_theme_color_override("font_hover_color", Color("#65E3FA"))

	var normal := StyleBoxFlat.new()
	var hover := StyleBoxFlat.new()
	for style in [normal, hover]:
		style.set_corner_radius_all(3)
	normal.bg_color = Color(0.025, 0.07, 0.105, 0.72)
	normal.border_color = Color("#29495D")
	normal.set_border_width_all(1)
	hover.bg_color = Color(0.05, 0.17, 0.22, 0.92)
	hover.border_color = Color("#54DFFF")
	hover.set_border_width_all(1)

	back_button.add_theme_stylebox_override("normal", normal)
	back_button.add_theme_stylebox_override("hover", hover)
	back_button.add_theme_stylebox_override("pressed", hover)
