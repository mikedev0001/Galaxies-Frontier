extends Node2D
class_name SpatialAnomaly

@export_range(100.0, 3000.0, 10.0) var radius: float = 1100.0

var distortion_strength: float = 0.0
var _animation_time: float = 0.0


func _process(delta: float) -> void:
	_animation_time = fmod(_animation_time + delta, TAU)
	queue_redraw()


func set_distortion_strength(value: float) -> void:
	distortion_strength = clampf(value, 0.0, 1.0)
	queue_redraw()


func _draw() -> void:
	var outer := Color("#4840A8", 0.18 * distortion_strength)
	var middle := Color("#1D244A", 0.65 * distortion_strength)
	draw_circle(Vector2.ZERO, radius, Color("#090914", 0.5 * distortion_strength))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 96, outer, 42.0)
	draw_arc(Vector2.ZERO, radius * 0.82, 0.0, TAU, 96, middle, 18.0)
	draw_arc(Vector2.ZERO, radius * 0.61, 0.0, TAU, 96, Color("#6B63D9", 0.45 * distortion_strength), 5.0)

	for ring_index: int in range(3):
		var ring_radius: float = radius * (0.42 + 0.12 * float(ring_index))
		var points := PackedVector2Array()
		for point_index: int in range(65):
			var angle: float = TAU * float(point_index) / 64.0
			var warp: float = sin(angle * 5.0 + _animation_time * 1.4 + float(ring_index)) * radius * 0.012
			var point := Vector2(cos(angle), sin(angle)) * (ring_radius + warp)
			points.append(point)
		draw_polyline(points, Color("#8580F2", (0.28 - ring_index * 0.05) * distortion_strength), 3.0, true)

	draw_circle(Vector2.ZERO, radius * 0.48, Color("#05050B", 0.9 * distortion_strength))
