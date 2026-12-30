extends Node2D
class_name CampaignCapitalShip

@export_enum("resistance_battleship", "resistance_destroyer") var ship_role: String = "resistance_battleship"
@export var hull_color: Color = Color("#253448")
@export var accent_color: Color = Color("#55DDF2")
@export_range(40.0, 900.0, 10.0) var movement_speed: float = 180.0

var engine_power: float = 1.0
var destination: Vector2 = Vector2.ZERO
var is_retreating: bool = false
var _destroyed: bool = false
var _damage_flash_tween: Tween


func _ready() -> void:
	add_to_group("campaign_capital_ships")
	add_to_group("campaign_friendly_ships")
	if ship_role == "resistance_battleship":
		add_to_group("campaign_resistance_battleships")
	elif ship_role == "resistance_destroyer":
		add_to_group("campaign_resistance_destroyers")
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not is_retreating or _destroyed:
		return
	var offset: Vector2 = destination - global_position
	if offset.length() <= 30.0:
		is_retreating = false
		return
	var direction: Vector2 = offset.normalized()
	global_position += direction * movement_speed * delta
	global_rotation = lerp_angle(global_rotation, direction.angle() + PI * 0.5, minf(delta * 0.8, 1.0))


func retreat_to(world_position: Vector2) -> void:
	destination = world_position
	is_retreating = true


func show_hit_effect() -> void:
	if is_instance_valid(_damage_flash_tween):
		_damage_flash_tween.kill()
	modulate = Color("#FF304F")
	_damage_flash_tween = create_tween()
	_damage_flash_tween.tween_property(self, "modulate", Color.WHITE, 0.3)


func destroy() -> void:
	if _destroyed:
		return
	_destroyed = true
	remove_from_group("campaign_friendly_ships")
	var fade: Tween = create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 1.8)
	fade.tween_callback(queue_free)


func _draw() -> void:
	var hull: PackedVector2Array
	if ship_role == "resistance_destroyer":
		hull = PackedVector2Array([
			Vector2(0.0, -520.0), Vector2(135.0, -250.0),
			Vector2(270.0, -105.0), Vector2(210.0, 300.0),
			Vector2(82.0, 410.0), Vector2(-82.0, 410.0),
			Vector2(-210.0, 300.0), Vector2(-270.0, -105.0),
			Vector2(-135.0, -250.0)
		])
	else:
		hull = PackedVector2Array([
			Vector2(0.0, -1080.0), Vector2(170.0, -740.0),
			Vector2(900.0, -470.0), Vector2(1460.0, -175.0),
			Vector2(1360.0, 270.0), Vector2(1020.0, 410.0),
			Vector2(470.0, 300.0), Vector2(270.0, 620.0),
			Vector2(-270.0, 620.0), Vector2(-470.0, 300.0),
			Vector2(-1020.0, 410.0), Vector2(-1360.0, 270.0),
			Vector2(-1460.0, -175.0), Vector2(-900.0, -470.0),
			Vector2(-170.0, -740.0)
		])

	draw_colored_polygon(hull, hull_color)
	var outline: PackedVector2Array = hull.duplicate()
	outline.append(hull[0])
	draw_polyline(outline, accent_color, 10.0, true)
	draw_line(Vector2(0.0, -720.0), Vector2(0.0, 455.0), Color(accent_color, 0.72), 8.0)

	if ship_role == "resistance_battleship":
		for side: float in [-1.0, 1.0]:
			draw_line(Vector2(0.0, -250.0), Vector2(side * 1220.0, 45.0), Color("#AAA4C8", 0.45), 14.0)
			draw_circle(Vector2(side * 1180.0, 55.0), 38.0, Color("#F2C16F", 0.82))
	else:
		draw_line(Vector2(0.0, -220.0), Vector2(0.0, 185.0), Color("#F2C16F", 0.55), 7.0)

	var engine_y: float = 500.0 if ship_role == "resistance_battleship" else 260.0
	for side: float in [-1.0, 1.0]:
		draw_circle(Vector2(side * 115.0, engine_y), 44.0, Color(accent_color, 0.75 * engine_power))
