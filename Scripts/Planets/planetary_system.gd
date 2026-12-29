
extends Node2D

# GALACTIC FRONTIER - PLANETARY SYSTEM

@export_group("Planet Settings")
@export var planet_display_name: String = "FROST FRONTIER"
@export var planet_description: String = "Remote frozen planetary settlement."

@export_group("Landing Position")
@export_range(0.1, 0.45, 0.01) var landing_screen_x: float = 0.22
@export_range(0.1, 0.9, 0.01) var landing_screen_y: float = 0.70
@export var ship_landing_offset: Vector2 = Vector2.ZERO

@onready var landing_pad: Node2D = $LandingPad
@onready var planetary_camera: Camera2D = $PlanetaryCamera
@onready var planetary_hud: CanvasLayer = $PlanetaryHUD

var player_ship: CharacterBody2D = null

var original_game: Node = null
var original_parent: Node = null

var original_player_index: int = 0

var original_game_process_mode: Node.ProcessMode
var original_player_process_mode: Node.ProcessMode

var original_player_transform: Transform2D
var departure_transform: Transform2D

var original_player_camera: Camera2D = null

var space_hud_elements: Array[CanvasLayer] = []
var original_space_hud_visibility: Dictionary = {}

var transition_overlay: ColorRect = null
var leaving_planet: bool = false


func _ready() -> void:
    _position_landing_site()
    planetary_camera.enabled = true
    planetary_camera.make_current()

    planetary_hud.visible = true


func _position_landing_site() -> void:
    var viewport_size: Vector2 = get_viewport().get_visible_rect().size
    if (
        viewport_size.x <= 0.0
        or viewport_size.y <= 0.0
        or planetary_camera.zoom.x <= 0.0
        or planetary_camera.zoom.y <= 0.0
    ):
        push_error("Cannot position landing site: viewport size or camera zoom is invalid.")
        return

    var camera_center: Vector2 = planetary_camera.get_screen_center_position()
    var landing_x: float = camera_center.x + (
        landing_screen_x - 0.5
    ) * viewport_size.x / planetary_camera.zoom.x
    var landing_y: float = camera_center.y + (
        landing_screen_y - 0.5
    ) * viewport_size.y / planetary_camera.zoom.y

    landing_pad.global_position = Vector2(landing_x, landing_y)


# THIS FUNCTION NOW EXPECTS 10 ARGUMENTS.

func begin_planet_visit(
    player: CharacterBody2D,
    old_game: Node,
    old_parent: Node,
    old_index: int,
    old_game_mode: Node.ProcessMode,
    old_player_mode: Node.ProcessMode,
    old_camera: Camera2D,
    overlay: ColorRect,
    old_transform: Transform2D,
    saved_departure_transform: Transform2D
) -> void:

    player_ship = player
    original_game = old_game
    original_parent = old_parent

    original_player_index = old_index

    original_game_process_mode = old_game_mode
    original_player_process_mode = old_player_mode

    original_player_camera = old_camera

    original_player_transform = old_transform
    departure_transform = saved_departure_transform

    transition_overlay = overlay

    _hide_space_huds(player)
    _position_landing_site()

    # PARK SHIP AT LANDING PAD
    if player.get_parent() != landing_pad:
        player.reparent(landing_pad, false)

    player.position = ship_landing_offset
    player.rotation = 0.0
    player.velocity = Vector2.ZERO

    # ACTIVATE PLANETARY CAMERA
    planetary_camera.enabled = true
    planetary_camera.make_current()

    planetary_hud.visible = true

    # FADE INTO PLANET
    var fade_out: Tween = create_tween()
    fade_out.tween_property(transition_overlay, "modulate:a", 0.0, 1.2)
    await fade_out.finished

    if is_instance_valid(transition_overlay):
        transition_overlay.get_parent().queue_free()

    transition_overlay = null

    print("PLANETARY ENVIRONMENT READY")


func leave_planet() -> void:
    if leaving_planet:
        return

    if not is_instance_valid(player_ship):
        push_error("Cannot leave planet: PlayerShip is missing.")
        return

    if not is_instance_valid(original_game):
        push_error("Cannot leave planet: Original Game scene is missing.")
        return

    if not is_instance_valid(original_parent):
        push_error("Cannot leave planet: Original player parent is missing.")
        return

    leaving_planet = true
    planetary_hud.visible = false

    print("DEPARTING PLANET...")

    # FADE TO BLACK
    transition_overlay = create_fade_overlay()

    var fade_in: Tween = create_tween()
    fade_in.tween_property(transition_overlay, "modulate:a", 1.0, 0.8)
    await fade_in.finished

    # DISABLE PLANETARY CAMERA
    planetary_camera.enabled = false

    # RESTORE ORIGINAL SPACE SCENE
    original_game.visible = true
    original_game.process_mode = original_game_process_mode

    # RETURN PLAYER TO ORIGINAL PARENT
    player_ship.reparent(original_parent, false)

    # USE THE PLANET'S DEPARTURE MARKER
    player_ship.global_transform = departure_transform

    # RESET MOVEMENT
    player_ship.velocity = Vector2.ZERO
    player_ship.ship_velocity = Vector2.ZERO
    player_ship.angular_velocity = 0.0

    # RESTORE PLANET ENTRY SYSTEM AND RE-ENTRY LOCK
    var planets: Array[Node] = get_tree().get_nodes_in_group("planets")

    for planet: Node in planets:
        if planet.is_inside_tree() and planet.has_method("on_player_returned"):
            planet.call("on_player_returned", player_ship)

    # RESTORE ORIGINAL SIBLING POSITION
    var safe_index: int = mini(
        original_player_index,
        original_parent.get_child_count() - 1
    )

    original_parent.move_child(player_ship, safe_index)

    # RESTORE PLAYER PROCESSING
    player_ship.process_mode = original_player_process_mode

    # RESTORE ORIGINAL PLAYER CAMERA
    if is_instance_valid(original_player_camera):
        original_player_camera.enabled = true
        original_player_camera.make_current()

    _restore_space_huds()

    # RETURN TO ORIGINAL SCENE
    get_tree().current_scene = original_game

    # FADE BACK INTO SPACE
    var fade_out: Tween = create_tween()
    fade_out.tween_property(transition_overlay, "modulate:a", 0.0, 1.2)
    await fade_out.finished

    print("RETURNED TO SPACE")
    print("SHIP SPAWNED AT DEPARTURE POINT")

    if is_instance_valid(transition_overlay):
        transition_overlay.get_parent().queue_free()

    queue_free()


func create_fade_overlay() -> ColorRect:
    var layer: CanvasLayer = CanvasLayer.new()
    layer.layer = 100
    get_tree().root.add_child(layer)

    var background: ColorRect = ColorRect.new()
    background.color = Color.BLACK
    background.modulate.a = 0.0
    background.mouse_filter = Control.MOUSE_FILTER_IGNORE
    background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

    layer.add_child(background)

    return background


func _hide_space_huds(player: CharacterBody2D) -> void:
    space_hud_elements.clear()
    original_space_hud_visibility.clear()

    for hud_path: String in [
        "HUD/ExplorationHUD",
        "HUD/AmmunitionHUD",
        "HUD/HullIntegrityHUD"
    ]:
        var hud := player.get_node_or_null(NodePath(hud_path)) as CanvasLayer
        if not is_instance_valid(hud):
            push_warning("Planetary system could not find PlayerShip/%s." % hud_path)
            continue

        space_hud_elements.append(hud)
        original_space_hud_visibility[hud.get_instance_id()] = hud.visible
        hud.visible = false


func _restore_space_huds() -> void:
    for hud: CanvasLayer in space_hud_elements:
        if not is_instance_valid(hud):
            continue

        var instance_id := hud.get_instance_id()
        if original_space_hud_visibility.has(instance_id):
            hud.visible = bool(original_space_hud_visibility[instance_id])
