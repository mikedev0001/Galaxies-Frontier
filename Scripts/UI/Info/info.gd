extends Control

@export_file("*.tscn") var main_menu_scene: String = "res://Scenes/UI/MainMenu/MainMenu.tscn"
@export var start_delay: float = 0.3
@export var fade_in_duration: float = 1.0
@export var fade_out_duration: float = 0.7

@onready var content: VBoxContainer = $CenterContainer/Content

var _is_returning: bool = false

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	content.modulate.a = 0.0
	
	await get_tree().process_frame
	await get_tree().process_frame
	
	var tween := create_tween()
	tween.tween_interval(start_delay)
	tween.tween_property(content, "modulate:a", 1.0, fade_in_duration).set_trans(Tween.TRANS_SINE)

func _input(event: InputEvent) -> void:
	if _is_returning:
		return
	if (event is InputEventKey and event.pressed and not event.echo) or \
	   (event is InputEventMouseButton and event.pressed) or \
	   (event is InputEventJoypadButton and event.pressed):
		_return_to_menu()

func _return_to_menu() -> void:
	_is_returning = true
	if main_menu_scene.is_empty():
		push_warning("INFO SCENE: Assign MainMenu .tscn in Inspector!")
		return
	
	var tween := create_tween()
	tween.tween_property(content, "modulate:a", 0.0, fade_out_duration).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(func(): get_tree().change_scene_to_file(main_menu_scene))
