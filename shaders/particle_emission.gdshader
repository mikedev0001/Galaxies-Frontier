shader_type canvas_item;
render_mode unshaded;

// Multiplier for the particle's brightness.
// Output above 1.0 produces HDR emission.

uniform float emission_gain : hint_range(1.0, 4.0) = 2.2;

void fragment() {
	COLOR.rgb *= emission_gain;
}
