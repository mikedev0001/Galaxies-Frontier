extends Node2D

const MAIN_MENU_SCENE_PATH: String = "res://Scenes/UI/MainMenu/MainMenu.tscn"

var _scene_transition_started: bool = false


func _enter_tree() -> void:
	var scene_root: Window = get_tree().root
	scene_root.set_meta("chapter_one_mode", true)
	if scene_root.has_meta("pending_world_entry"):
		scene_root.remove_meta("pending_world_entry")
	if get_tree().paused:
		get_tree().paused = false


func _exit_tree() -> void:
	var scene_root: Window = get_tree().root
	if scene_root.has_meta("chapter_one_mode"):
		scene_root.remove_meta("chapter_one_mode")


func return_to_main_menu() -> void:
	if _scene_transition_started:
		return
	_scene_transition_started = true
	var error: Error = get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)
	if error != OK:
		_scene_transition_started = false
		push_error("CHAPTER ONE: Could not return to the main menu (error %d)." % error)
