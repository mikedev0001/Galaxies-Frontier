extends Node2D

# Lightweight procedural ship for the main-menu background only.
# It deliberately has no weapons, collisions, player detection or gameplay AI.

var normalized_route: PackedVector2Array = PackedVector2Array()
var movement_speed: float = 70.0
var ship_color: Color = Color("#79DDF0")
var visual_scale: float = 1.0
var is_capital_ship: bool = false

var _curve := Curve2D.new()
var _route_length: float = 0.0
var _distance_along: float = 0.0
var _engine_time: float = 0.0


func configure(route: Array[Vector2], speed: float, tint: Color, scale_value: float = 1.0, capital: bool = false) -> void:
	normalized_route = PackedVector2Array(route)
	movement_speed = speed
	ship_color = tint
	visual_scale = scale_value
	is_capital_ship = capital


func _ready() -> void:
	z_index = 3
	_rebuild_curve()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_on_viewport_resized)


func _on_viewport_resized() -> void:
	_rebuild_curve()


func _rebuild_curve() -> void:
	_curve = Curve2D.new()
	var viewport_size := get_viewport_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0 or normalized_route.size() < 3:
		_route_length = 0.0
		return

	# Convert normalized route points to viewport coordinates first.
	var route_points := PackedVector2Array()
	for route_point in normalized_route:
		route_points.append(Vector2(
			route_point.x * viewport_size.x,
			route_point.y * viewport_size.y
		))

	# Curve2D has no "closed" property in Godot 4.x. Close the loop by
	# explicitly adding the first point again as the final endpoint.
	# This produces a continuous final segment instead of a jump at the wrap.
	for i in range(route_points.size()):
		var previous_index := (i - 1 + route_points.size()) % route_points.size()
		var next_index := (i + 1) % route_points.size()
		var tangent := (route_points[next_index] - route_points[previous_index]) * 0.16
		_curve.add_point(route_points[i], -tangent, tangent)

	# Duplicate the first point to create the closing segment. Its incoming
	# handle matches the first point's incoming tangent, keeping the loop smooth.
	var first_tangent := (route_points[1] - route_points[route_points.size() - 1]) * 0.16
	_curve.add_point(route_points[0], -first_tangent, first_tangent)
	_curve.bake_interval = 8.0
	_route_length = _curve.get_baked_length()
	_distance_along = fposmod(_distance_along, maxf(_route_length, 1.0))
	_update_position_and_rotation()


func _process(delta: float) -> void:
	if _route_length <= 0.0:
		return
	_engine_time += delta
	_distance_along = fposmod(_distance_along + movement_speed * delta, _route_length)
	_update_position_and_rotation()
	queue_redraw()


func _update_position_and_rotation() -> void:
	if _route_length <= 0.0:
		return
	var current := _curve.sample_baked(_distance_along)
	var look_ahead := _curve.sample_baked(fposmod(_distance_along + 16.0, _route_length))
	position = current
	if current.distance_squared_to(look_ahead) > 0.01:
		rotation = (look_ahead - current).angle()


func _draw() -> void:
	var glow_alpha := 0.48 + 0.18 * sin(_engine_time * 13.0)
	if is_capital_ship:
		_draw_capital_ship(glow_alpha)
	else:
		_draw_fighter(glow_alpha)


func _draw_fighter(glow_alpha: float) -> void:
	draw_circle(Vector2(-11, 0), 5.2 * visual_scale, Color(0.12, 0.72, 0.94, 0.12))
	draw_line(Vector2(-8, 0), Vector2(-25, 0), Color(0.16, 0.72, 0.96, 0.16), 2.0 * visual_scale)

	var body := PackedVector2Array([
		Vector2(19, 0), Vector2(6, -4.0), Vector2(-7, -10),
		Vector2(-4, -2.2), Vector2(-13, 0), Vector2(-4, 2.2),
		Vector2(-7, 10), Vector2(6, 4.0)
		])
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * visual_scale)
	draw_colored_polygon(body, Color("#9CC9D7"))
	draw_colored_polygon(PackedVector2Array([Vector2(14, 0), Vector2(4, -2.0), Vector2(-7, 0), Vector2(4, 2.0)]), ship_color)
	draw_line(Vector2(-5, 0), Vector2(10, 0), Color(0.82, 0.96, 1.0, 0.70), 0.8)
	draw_circle(Vector2(-8, 0), 2.0, Color(0.22, 0.82, 1.0, glow_alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_capital_ship(glow_alpha: float) -> void:
	var scale_vector := Vector2.ONE * visual_scale
	draw_line(Vector2(-31, 0) * scale_vector, Vector2(-64, 0) * scale_vector, Color(0.12, 0.56, 0.82, 0.12), 5.0 * visual_scale)
	draw_set_transform(Vector2.ZERO, 0.0, scale_vector)
	var hull := PackedVector2Array([
		Vector2(48, 0), Vector2(31, -7), Vector2(11, -8),
		Vector2(-15, -15), Vector2(-37, -12), Vector2(-27, -4),
		Vector2(-45, 0), Vector2(-27, 4), Vector2(-37, 12),
		Vector2(-15, 15), Vector2(11, 8), Vector2(31, 7)
	])
	draw_colored_polygon(hull, Color("#667F91"))
	draw_colored_polygon(PackedVector2Array([
		Vector2(37, 0), Vector2(14, -3), Vector2(-25, -5),
		Vector2(-35, 0), Vector2(-25, 5), Vector2(14, 3)
	]), Color("#A6BBC4"))
	draw_line(Vector2(-25, -7), Vector2(27, -4), Color(0.24, 0.80, 0.94, 0.62), 1.0)
	draw_line(Vector2(-25, 7), Vector2(27, 4), Color(0.24, 0.80, 0.94, 0.62), 1.0)
	draw_rect(Rect2(Vector2(-4, -2), Vector2(17, 4)), Color("#1C3446"))
	for i in range(4):
		draw_circle(Vector2(-30 - float(i % 2) * 5.0, (float(i) - 1.5) * 5.0), 1.5, Color(0.27, 0.82, 1.0, glow_alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
