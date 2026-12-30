extends Node2D
class_name CampaignObjectiveMarker

@export var objective_label: String = "WAYPOINT"
@export var urgent: bool = false
@export_range(50.0, 2000.0, 10.0) var approach_radius: float = 550.0

var _pulse_time: float = 0.0


func _ready() -> void:
	add_to_group("campaign_objectives")
	set_meta("urgent", urgent)


func _process(delta: float) -> void:
	_pulse_time = fmod(_pulse_time + delta, TAU)
	queue_redraw()


func _draw() -> void:
	var marker_color: Color = Color("#FF304F") if urgent else Color("#55DDF2")
	var pulse: float = 0.78 + 0.22 * sin(_pulse_time * 2.2)
	var radius: float = 170.0 * pulse
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(marker_color, 0.7), 4.0)
	draw_arc(Vector2.ZERO, radius * 0.72, 0.0, TAU, 48, Color(marker_color, 0.28), 2.0)
	draw_line(Vector2(0.0, -radius * 1.4), Vector2(0.0, radius * 1.4), Color(marker_color, 0.28), 2.0)
	draw_line(Vector2(-radius * 1.4, 0.0), Vector2(radius * 1.4, 0.0), Color(marker_color, 0.28), 2.0)
	draw_colored_polygon(
		PackedVector2Array([
			Vector2(0.0, -18.0),
			Vector2(14.0, 0.0),
			Vector2(0.0, 18.0),
			Vector2(-14.0, 0.0)
		]),
		marker_color
	)
	var font: Font = ThemeDB.fallback_font
	draw_string(font, Vector2(0.0, -radius - 20.0), objective_label, HORIZONTAL_ALIGNMENT_CENTER, -1.0, 28, Color("#E9E5FF"))
