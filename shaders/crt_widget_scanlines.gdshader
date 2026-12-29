shader_type canvas_item;

uniform float scanline_density : hint_range(8.0, 120.0) = 80.0;
uniform float scanline_opacity : hint_range(0.0, 0.25) = 0.12;

void fragment() {
	float scanline = sin(UV.y * scanline_density * 3.14159) * 0.5 + 0.5;
	float line_mask = smoothstep(0.72, 0.96, scanline);
	COLOR = vec4(vec3(0.055, 0.035, 0.12), line_mask * scanline_opacity);
}
