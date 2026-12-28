extends Control

@export_file("*.tscn") var main_menu_scene: String = "res://Scenes/MainMenu/MainMenu.tscn"
@export var start_delay: float = 1.0
@export var fade_in_duration: float = 1.2
@export var hold_duration: float = 1.8
@export var fade_out_duration: float = 1.0

@onready var logo: TextureRect = $TextureRect

var _is_transitioning: bool = false

const CRT_SHADER := """
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float scanline_opacity : hint_range(0.0, 1.0) = 0.20;
uniform float vignette_strength : hint_range(0.0, 0.5) = 0.25;
uniform float curvature : hint_range(0.0, 0.05) = 0.008;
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
	_build_crt_layer()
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

func _go_to_main_menu() -> void:
	if _is_transitioning:
		return
	_is_transitioning = true
	
	if main_menu_scene.is_empty():
		push_warning("BEFOR MAIN MENU: Assign MainMenu .tscn in Inspector!")
		return
	get_tree().change_scene_to_file(main_menu_scene)

func _build_crt_layer() -> void:
	var crt_canvas := CanvasLayer.new()
	crt_canvas.layer = 90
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
