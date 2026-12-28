extends Node2D

# ============================================================
# GALACTIC FRONTIER - GALACTIC ATMOSPHERE
# Procedural nebula + global 2D glow.
# ============================================================

const GALACTIC_SHADER: Shader = preload(
	"res://Shaders/galactic_nebula.gdshader"
)

@export var background_z_index: int = -100

@export var glow_intensity: float = 1.15
@export var glow_strength: float = 1.0
@export var glow_threshold: float = 1.0

@onready var shader_surface: Sprite2D = $ShaderSurface

var world_environment: WorldEnvironment


# ============================================================
# INITIALIZATION
# ============================================================

func _ready() -> void:
	_initialize_shader()

	# Wait until the scene tree has finished initializing.
	call_deferred("_configure_global_glow")

	_update_camera_alignment()


func _process(_delta: float) -> void:
	_update_camera_alignment()


# ============================================================
# NEBULA SHADER
# ============================================================

func _initialize_shader() -> void:

	if not is_instance_valid(shader_surface):
		push_error("GALACTIC ATMOSPHERE: ShaderSurface not found.")
		return

	var image := Image.create(
		1,
		1,
		false,
		Image.FORMAT_RGBA8
	)

	image.fill(Color.WHITE)

	var texture := ImageTexture.create_from_image(image)

	shader_surface.texture = texture
	shader_surface.centered = false
	shader_surface.z_index = background_z_index

	var material := ShaderMaterial.new()
	material.shader = GALACTIC_SHADER

	shader_surface.material = material


# ============================================================
# FIND OR CREATE WORLD ENVIRONMENT
# ============================================================

func _find_or_create_world_environment() -> WorldEnvironment:

	var scene_root: Node = get_tree().current_scene

	if scene_root == null:
		scene_root = get_tree().root

	# Look for an existing WorldEnvironment first.
	var existing_nodes := scene_root.find_children(
		"*",
		"WorldEnvironment",
		true,
		false
	)

	for node in existing_nodes:
		if node is WorldEnvironment:
			print("GALACTIC ATMOSPHERE: Existing WorldEnvironment found.")
			return node as WorldEnvironment

	# Create one if none exists.
	var generated_environment := WorldEnvironment.new()

	generated_environment.name = "GeneratedWorldEnvironment"

	# This function now runs after scene initialization.
	scene_root.add_child(generated_environment)

	print("GALACTIC ATMOSPHERE: Created WorldEnvironment.")

	return generated_environment


# ============================================================
# GLOBAL GLOW
# ============================================================

func _configure_global_glow() -> void:

	if not is_inside_tree():
		return

	world_environment = _find_or_create_world_environment()

	if not is_instance_valid(world_environment):
		push_error("GALACTIC ATMOSPHERE: Could not create WorldEnvironment.")
		return

	# Preserve existing environment settings.
	var environment: Environment

	if world_environment.environment != null:
		environment = world_environment.environment.duplicate(true) as Environment
	else:
		environment = Environment.new()

	if environment == null:
		environment = Environment.new()

	# Required for world-space 2D glow.
	environment.background_mode = Environment.BG_CANVAS
	environment.background_canvas_max_layer = 0

	# Enable glow.
	environment.glow_enabled = true
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN

	environment.glow_hdr_threshold = glow_threshold
	environment.glow_hdr_scale = 1.2
	environment.glow_hdr_luminance_cap = 8.0

	environment.glow_intensity = glow_intensity
	environment.glow_strength = glow_strength
	environment.glow_bloom = 0.0

	# Clear all seven supported levels.
	for level in range(7):
		environment.set_glow_level(level, 0.0)

	# Local and medium-range glow.
	environment.set_glow_level(0, 0.85)
	environment.set_glow_level(1, 0.55)
	environment.set_glow_level(2, 0.25)
	environment.set_glow_level(3, 0.08)

	# Apply configured environment.
	world_environment.environment = environment

	print("GALACTIC ATMOSPHERE: Global 2D glow enabled.")


# ============================================================
# CAMERA ALIGNMENT
# ============================================================

func _update_camera_alignment() -> void:

	if not is_instance_valid(shader_surface):
		return

	var camera := get_viewport().get_camera_2d()

	if camera == null:
		return

	var viewport_size := get_viewport().get_visible_rect().size

	var zoom_x := maxf(absf(camera.zoom.x), 0.001)
	var zoom_y := maxf(absf(camera.zoom.y), 0.001)

	var world_size := Vector2(
		viewport_size.x / zoom_x,
		viewport_size.y / zoom_y
	)

	var camera_center := camera.get_screen_center_position()

	shader_surface.global_position = (
		camera_center - world_size * 0.5
	)

	shader_surface.scale = world_size
