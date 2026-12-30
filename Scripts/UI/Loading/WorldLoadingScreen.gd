extends Control

signal enter_requested
signal return_to_menu_requested

@export_file("*.tscn") var world_scene_path: String = "res://Scenes/World/node_2d.tscn"

@onready var background: ColorRect = $Background
@onready var space_background: Node2D = $SpaceBackground
@onready var bottom_panel: PanelContainer = $BottomPanel
@onready var status_label: Label = $BottomPanel/Margin/Content/Row/Status
@onready var detail_label: Label = $BottomPanel/Margin/Content/Detail
@onready var progress_bar: ProgressBar = $BottomPanel/Margin/Content/Progress
@onready var percent_label: Label = $BottomPanel/Margin/Content/Row/Percent
@onready var action_button: Button = $BottomPanel/Margin/Content/Action

var _entry_mode: bool = false
var _request_started: bool = false
var _can_enter: bool = false
var _can_return_to_menu: bool = false
var _profile_ready: bool = false
var _profile_success: bool = false
var _entry_fade_finished: bool = false
var _profile_message: String = ""

const MAIN_MENU_SCENE_PATH: String = "res://Scenes/UI/MainMenu/MainMenu.tscn"
const CRT_SCREEN_EFFECT = preload("res://Scripts/UI/HUD/crt_screen_effect.gd")
const BOTTOM_PANEL_NORMAL_TOP_OFFSET: float = -96.0
const BOTTOM_PANEL_ACTION_TOP_OFFSET: float = -138.0


func prepare_entry_mode() -> void:
	_entry_mode = true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	action_button.pressed.connect(_on_action_pressed)
	CRT_SCREEN_EFFECT.apply_to(self, 90, 0.008)

	if _entry_mode:
		background.visible = false
		space_background.visible = false
		_show_entry_waiting()
	else:
		var requested_scene: Variant = get_tree().root.get_meta(
			"pending_world_scene_path",
			""
		)
		if get_tree().root.has_meta("pending_world_scene_path"):
			get_tree().root.remove_meta("pending_world_scene_path")
		if requested_scene is String and not requested_scene.is_empty():
			world_scene_path = requested_scene
		_begin_world_load()


func _process(_delta: float) -> void:
	if not _request_started:
		return

	var load_progress: Array = []
	var load_status: int = ResourceLoader.load_threaded_get_status(
		world_scene_path,
		load_progress
	)
	if not load_progress.is_empty():
		_set_progress(float(load_progress[0]) * 100.0)

	match load_status:
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			if not load_progress.is_empty() and float(load_progress[0]) >= 0.99:
				status_label.text = "ASSEMBLING WORLD..."
		ResourceLoader.THREAD_LOAD_LOADED:
			_request_started = false
			_open_world()
		ResourceLoader.THREAD_LOAD_FAILED:
			_show_failure("WORLD RESOURCES FAILED TO LOAD")
		ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_show_failure("WORLD SCENE COULD NOT BE FOUND")


func _begin_world_load() -> void:
	status_label.text = "GENERATING WORLD..."
	detail_label.text = "LOADING SECTOR DATA // PLEASE WAIT"
	_set_progress(0.0)

	if world_scene_path.strip_edges().is_empty():
		_show_failure("WORLD SCENE PATH IS EMPTY")
		return
	if not ResourceLoader.exists(world_scene_path, "PackedScene"):
		_show_failure("WORLD SCENE COULD NOT BE FOUND")
		return

	var error: Error = ResourceLoader.load_threaded_request(
		world_scene_path,
		"PackedScene",
		true
	)
	if error != OK:
		_show_failure("WORLD LOADING COULD NOT START // ERROR %d" % error)
		return

	_request_started = true


func _open_world() -> void:
	var resource: Resource = ResourceLoader.load_threaded_get(world_scene_path)
	if not resource is PackedScene:
		_show_failure("WORLD SCENE RESOURCE IS INVALID")
		return

	_set_progress(100.0)
	status_label.text = "WORLD GENERATED // ENTERING SECTOR"
	detail_label.text = "INITIALIZING PILOT PROFILE"

	var transition: Tween = create_tween()
	transition.tween_property(self, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_SINE)
	transition.tween_callback(_change_to_world.bind(resource as PackedScene))


func _change_to_world(world_scene: PackedScene) -> void:
	get_tree().root.set_meta("pending_world_entry", true)
	var error: Error = get_tree().change_scene_to_packed(world_scene)
	if error != OK:
		get_tree().root.remove_meta("pending_world_entry")
		modulate.a = 1.0
		_show_failure("WORLD COULD NOT BE OPENED // ERROR %d" % error)


func show_profile_result(success: bool, message: String) -> void:
	if not _entry_mode:
		return

	_profile_ready = true
	_profile_success = success
	_profile_message = message
	_can_enter = false
	_can_return_to_menu = false
	_refresh_entry_status()


func entry_fade_finished() -> void:
	_entry_fade_finished = true
	_refresh_entry_status()


func _show_entry_waiting() -> void:
	status_label.text = "INITIALIZING PILOT PROFILE..."
	detail_label.text = "THE WORLD WILL REMAIN PAUSED"
	progress_bar.visible = false
	percent_label.visible = false
	_set_action_button_visible(false)


func _refresh_entry_status() -> void:
	if not _entry_fade_finished:
		return

	if not _profile_ready:
		status_label.text = "INITIALIZING PILOT PROFILE..."
		detail_label.text = "THE WORLD WILL REMAIN PAUSED"
		return
	detail_label.text = _profile_message
	if _profile_success:
		status_label.text = "WORLD READY // PRESS ANY BUTTON TO ENTER"
		_can_enter = true
		action_button.text = "ENTER WORLD"
	else:
		status_label.text = "PROFILE ERROR // PRESS ANY BUTTON TO RETURN"
		_can_return_to_menu = true
		action_button.text = "RETURN TO MAIN MENU"
	_set_action_button_visible(true)


func _show_failure(message: String) -> void:
	_request_started = false
	_can_enter = false
	_can_return_to_menu = true
	status_label.text = message
	detail_label.text = "RETURN TO THE MAIN MENU AND TRY AGAIN"
	action_button.text = "RETURN TO MAIN MENU"
	_set_action_button_visible(true)
	push_error("WORLD LOADING: %s (scene: %s)" % [message, world_scene_path])


func _set_action_button_visible(visible: bool) -> void:
	action_button.visible = visible
	bottom_panel.offset_top = (
		BOTTOM_PANEL_ACTION_TOP_OFFSET
		if visible
		else BOTTOM_PANEL_NORMAL_TOP_OFFSET
	)


func _set_progress(value: float) -> void:
	progress_bar.value = clampf(value, 0.0, 100.0)
	percent_label.text = "%d%%" % roundi(progress_bar.value)


func _input(event: InputEvent) -> void:
	if not _can_enter and not _can_return_to_menu:
		return

	var should_activate: bool = false
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		should_activate = key_event.pressed and not key_event.echo
	elif event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		should_activate = (
			mouse_event.pressed
			and mouse_event.button_index in [
				MOUSE_BUTTON_LEFT,
				MOUSE_BUTTON_RIGHT,
				MOUSE_BUTTON_MIDDLE,
				MOUSE_BUTTON_XBUTTON1,
				MOUSE_BUTTON_XBUTTON2
			]
		)
		if (
			should_activate
			and action_button.visible
			and action_button.get_global_rect().has_point(mouse_event.position)
		):
			return
	elif event is InputEventJoypadButton:
		should_activate = (event as InputEventJoypadButton).pressed

	if should_activate:
		get_viewport().set_input_as_handled()
		_on_action_pressed()


func _on_action_pressed() -> void:
	if _can_enter:
		enter_requested.emit()
	elif _can_return_to_menu:
		if _entry_mode:
			return_to_menu_requested.emit()
			return
		var error: Error = get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)
		if error != OK:
			push_error("WORLD LOADING: Could not return to the main menu (error %d)." % error)
