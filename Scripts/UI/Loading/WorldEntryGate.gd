extends CanvasLayer

const PENDING_ENTRY_META: String = "pending_world_entry"
const MAIN_MENU_SCENE_PATH: String = "res://Scenes/UI/MainMenu/MainMenu.tscn"
const LOADING_SCREEN_SCENE: PackedScene = preload(
	"res://Scenes/UI/Loading/WorldLoadingScreen.tscn"
)

var _pending_entry: bool = false
var _loading_screen: Control


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var scene_root: Window = get_tree().root
	if not scene_root.has_meta(PENDING_ENTRY_META):
		return

	scene_root.remove_meta(PENDING_ENTRY_META)
	get_tree().paused = true
	_pending_entry = true


func _ready() -> void:
	if not _pending_entry:
		queue_free()
		return

	var fade_overlay := ColorRect.new()
	fade_overlay.name = "WorldFadeIn"
	fade_overlay.color = Color.BLACK
	fade_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fade_overlay)

	_loading_screen = LOADING_SCREEN_SCENE.instantiate() as Control
	if not is_instance_valid(_loading_screen):
		push_error("WORLD ENTRY: Could not create the entry screen.")
		return

	_loading_screen.call("prepare_entry_mode")
	add_child(_loading_screen)
	_loading_screen.connect("enter_requested", Callable(self, "_enter_game"))
	_loading_screen.connect(
		"return_to_menu_requested",
		Callable(self, "_return_to_menu")
	)

	var save_manager: Node = get_parent().get_node_or_null("SaveGameManager")
	if not is_instance_valid(save_manager) or not save_manager.has_signal("profile_initialized"):
		_loading_screen.call(
			"show_profile_result",
			false,
			"SAVE MANAGER COULD NOT BE STARTED"
		)
		push_error("WORLD ENTRY: SaveGameManager or its profile signal is missing.")
		return

	var callback: Callable = Callable(self, "_on_profile_initialized")
	var error: Error = save_manager.connect(
		"profile_initialized",
		callback,
		CONNECT_ONE_SHOT
	)
	if error != OK:
		_loading_screen.call(
			"show_profile_result",
			false,
			"SAVE PROFILE INITIALIZATION COULD NOT START"
		)
		push_error("WORLD ENTRY: Could not connect to save profile initialization.")

	var fade_tween: Tween = create_tween()
	fade_tween.tween_property(fade_overlay, "color:a", 0.0, 0.65).set_trans(Tween.TRANS_SINE)
	fade_tween.tween_callback(fade_overlay.queue_free)
	fade_tween.tween_callback(
		Callable(_loading_screen, "entry_fade_finished")
	)


func _on_profile_initialized(success: bool, message: String) -> void:
	if is_instance_valid(_loading_screen):
		_loading_screen.call("show_profile_result", success, message)


func _enter_game() -> void:
	get_tree().paused = false
	queue_free()


func _return_to_menu() -> void:
	get_tree().paused = false
	var error: Error = get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)
	if error != OK:
		push_error("WORLD ENTRY: Could not return to the main menu (error %d)." % error)
