extends Node2D
class_name CampaignEnergyBeam

@export var beam_color: Color = Color("#FF304F")
@export_range(8.0, 160.0, 1.0) var beam_width: float = 42.0
@export var beam_end: Vector2 = Vector2(0.0, 1600.0)

var _beam_alpha: float = 1.0


func _ready() -> void:
	var fade: Tween = create_tween()
	fade.tween_property(self, "_beam_alpha", 0.0, 0.9)
	fade.tween_callback(queue_free)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_line(Vector2.ZERO, beam_end, Color(beam_color, 0.22 * _beam_alpha), beam_width * 2.8, true)
	draw_line(Vector2.ZERO, beam_end, Color(beam_color, 0.64 * _beam_alpha), beam_width, true)
	draw_line(Vector2.ZERO, beam_end, Color("#FFF1D6", 0.92 * _beam_alpha), maxf(beam_width * 0.2, 2.0), true)
