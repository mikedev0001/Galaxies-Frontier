extends Node2D

@export var background_z_index: int = -100
@export var blue_nebula_color: Color = Color(0.06, 0.16, 0.45, 1.0)
@export var purple_nebula_color: Color = Color(0.24, 0.08, 0.42, 1.0)
@export var drift_speed: float = 0.015
@export var star_density: float = 55.0

const SHADER_CODE := """
shader_type canvas_item;

uniform vec4 bg_color : source_color = vec4(0.015, 0.02, 0.04, 1.0);
uniform vec4 nebula_blue : source_color = vec4(0.06, 0.16, 0.45, 1.0);
uniform vec4 nebula_purple : source_color = vec4(0.24, 0.08, 0.42, 1.0);
uniform float drift_speed : hint_range(0.0, 0.2) = 0.015;
uniform float star_density : hint_range(10.0, 120.0) = 55.0;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 5; i++) {
		v += amp * noise(p);
		p = rot * p * 2.05;
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 uv = UV;
	float t = TIME * drift_speed;

	float n1 = fbm(uv * 2.6 + vec2(t, -t * 0.6));
	float n2 = fbm(uv * 3.8 - vec2(t * 0.8, t * 0.4) + n1 * 1.4);

	float blue_mask = smoothstep(0.42, 0.85, n1);
	float purple_mask = smoothstep(0.45, 0.88, n2);

	vec3 col = bg_color.rgb;
	col = mix(col, nebula_blue.rgb, blue_mask * 0.75);
	col = mix(col, nebula_purple.rgb, purple_mask * 0.65);

	vec2 grid = uv * star_density;
	vec2 id = floor(grid);
	vec2 gv = fract(grid) - 0.5;
	float rnd = hash(id);

	if (rnd > 0.86) {
		vec2 offset = vec2(hash(id + 11.3), hash(id + 27.7)) - 0.5;
		float d = length(gv - offset * 0.7);
		float twinkle = 0.65 + 0.35 * sin(TIME * (1.5 + rnd * 3.0) + rnd * 50.0);
		float size = mix(0.015, 0.045, fract(rnd * 17.0));
		float star = smoothstep(size, 0.0, d) * twinkle;
		vec3 star_tint = mix(vec3(0.75, 0.88, 1.0), vec3(1.0, 0.92, 0.85), fract(rnd * 31.0));
		col += star * star_tint * 1.35;
	}

	COLOR = vec4(col, 1.0);
}
"""

var _surface: Sprite2D

func _ready() -> void:
	_build_atmosphere()
	_update_screen_fit()

func _process(_delta: float) -> void:
	_update_screen_fit()

func _build_atmosphere() -> void:
	_surface = Sprite2D.new()
	_surface.centered = false
	_surface.z_index = background_z_index
	add_child(_surface)

	var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	_surface.texture = ImageTexture.create_from_image(img)

	var shader := Shader.new()
	shader.code = SHADER_CODE

	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("nebula_blue", blue_nebula_color)
	mat.set_shader_parameter("nebula_purple", purple_nebula_color)
	mat.set_shader_parameter("drift_speed", drift_speed)
	mat.set_shader_parameter("star_density", star_density)
	_surface.material = mat

func _update_screen_fit() -> void:
	if not is_instance_valid(_surface):
		return
	_surface.global_position = Vector2.ZERO
	_surface.scale = get_viewport().get_visible_rect().size
