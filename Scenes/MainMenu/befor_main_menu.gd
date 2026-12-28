extends Control

@export_file("*.tscn") var main_menu_scene: String = "res://Scenes/MainMenu/MainMenu.tscn"
@export var start_delay: float = 1.0
@export var fade_in_duration: float = 1.2
@export var hold_duration: float = 1.8
@export var fade_out_duration: float = 1.0

@onready var logo: TextureRect = $TextureRect

var _is_transitioning: bool = false

func _ready() -> void:
	visible = true
	logo.visible = true
	logo.modulate = Color(1, 1, 1, 0)
	
	await get_tree().process_frame
	await get_tree().process_frame
	
	_play_intro_sequence()

func _play_intro_sequence() -> void:
	var tween := create_tween()
	tween.tween_interval(start_delay)
	tween.tween_property(logo, "modulate:a", 1.0, fade_in_duration).set_trans(Tween.TRANS_SINE)
	tween.tween_interval(hold_duration)
	tween.tween_property(logo, "modulate:a", 0.0, fade_out_duration).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(_go_to_main_menu)

func _input(event: InputEvent) -> void:
	if _is_transitioning:
		return
	if (event is InputEventKey and event.pressed and not event.echo) or \
	   (event is InputEventMouseButton and event.pressed):
		_go_to_main_menu()

func _go_to_main_menu() -> void:
	if _is_transitioning:
		return
	_is_transitioning = true
	
	if main_menu_scene.is_empty():
		push_warning("BEFOR MAIN MENU: Assign MainMenu .tscn in Inspector!")
		return
	get_tree().change_scene_to_file(main_menu_scene)
