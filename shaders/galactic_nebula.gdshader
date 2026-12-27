
shader_type canvas_item;
render_mode unshaded, blend_disabled;

// ============================================================
// GALACTIC FRONTIER - DEEP SPACE NEBULA
// Multi-layer procedural gas formations.
// ============================================================

uniform float cloud_scale : hint_range(0.0002, 0.003) = 0.00085;
uniform float flow_speed : hint_range(0.0, 0.02) = 0.003;
uniform float nebula_intensity : hint_range(0.1, 2.0) = 1.25;
uniform float filament_intensity : hint_range(0.0, 2.0) = 1.0;

uniform vec3 space_color : source_color = vec3(0.001, 0.002, 0.008);
uniform vec3 deep_blue : source_color = vec3(0.006, 0.025, 0.085);
uniform vec3 cobalt_blue : source_color = vec3(0.015, 0.065, 0.19);
uniform vec3 violet : source_color = vec3(0.065, 0.022, 0.13);
uniform vec3 cyan : source_color = vec3(0.025, 0.14, 0.22);

varying vec2 world_position;


// ============================================================
// RANDOM / NOISE
// ============================================================

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 34.345);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);

	f = f * f * (3.0 - 2.0 * f);

	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));

	return mix(
		mix(a, b, f.x),
		mix(c, d, f.x),
		f.y
	);
}


// ============================================================
// FRACTAL NOISE
// ============================================================

float fbm(vec2 p) {
	float value = 0.0;
	float amplitude = 0.5;

	for (int i = 0; i < 4; i++) {
		value += noise2(p) * amplitude;

		p = vec2(
			p.x * 0.80 - p.y * 0.60,
			p.x * 0.60 + p.y * 0.80
		);

		p *= 2.02;
		p += vec2(17.1, 9.2);

		amplitude *= 0.5;
	}

	return value / 0.9375;
}


// ============================================================
// WORLD POSITION
// ============================================================

void vertex() {
	world_position = (
		MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)
	).xy;
}


// ============================================================
// FRAGMENT
// ============================================================

void fragment() {

	vec2 p = world_position * cloud_scale;

	float t = TIME * flow_speed;

	vec2 drift = vec2(
		t,
		-t * 0.38
	);

	// Domain warping.
	// This creates irregular, non-repeating gas formations.

	float warp_x = fbm(
		p * 0.75 + drift
	);

	float warp_y = fbm(
		p * 0.75
		- drift * 0.7
		+ vec2(13.7, 5.4)
	);

	vec2 warped = p +
		(vec2(warp_x, warp_y) - 0.5) * 1.8;


	// Three scales of nebula detail.
	float broad = fbm(
		warped * 1.25 + vec2(2.4, 8.1)
	);

	float medium = fbm(
		warped * 2.7 - drift * 0.7
	);

	float fine = fbm(
		warped * 5.4 + drift * 1.2 + vec2(7.2, 3.6)
	);


	// Main cloud formations.
	float cloud_density = smoothstep(
		0.36,
		0.72,
		broad
	);

	float cloud_core = smoothstep(
		0.52,
		0.79,
		broad * 0.65 + medium * 0.35
	);


	// Thin turbulent filaments.
	float ridges = 1.0 - abs(medium * 2.0 - 1.0);

	float filaments = pow(
		max(ridges, 0.0),
		4.5
	);

	filaments *= cloud_density;
	filaments *= smoothstep(0.30, 0.72, fine);


	// Dark gaps inside the gas.
	float dark_gaps = smoothstep(
		0.43,
		0.72,
		fine
	);

	float cloud_variation = mix(
		0.55,
		1.0,
		dark_gaps
	);


	// Build the deep-space color.
	vec3 color = space_color;

	color += deep_blue *
		cloud_density *
		cloud_variation;

	color += cobalt_blue *
		cloud_core *
		0.72;

	color += violet *
		cloud_core *
		(1.0 - fine * 0.35) *
		0.65;

	color += cyan *
		filaments *
		filament_intensity *
		0.42;

	// Subtle additional cloud depth.
	color += deep_blue *
		pow(cloud_density, 2.0) *
		0.35;

	COLOR = vec4(
		color * nebula_intensity,
		1.0
	);
}
