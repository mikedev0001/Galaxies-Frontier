extends Node2D

# Procedural cinematic space backdrop. No textures or external assets required.

@export var star_count: int = 420
@export var star_speed_multiplier: float = 1.0
@export var show_planet: bool = true

var _stars: Array[Dictionary] = []
var _elapsed: float = 0.0
var _rng := RandomNumberGenerator.new()
var _last_viewport_size := Vector2.ZERO


func _ready() -> void:
	_rng.seed = 824731
	_rebuild_stars()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_on_viewport_resized)
	set_process(true)


func _process(delta: float) -> void:
	_elapsed += delta
	queue_redraw()


func _on_viewport_resized() -> void:
	_rebuild_stars()
	queue_redraw()


func _rebuild_stars() -> void:
	var size := get_viewport_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		return
	_last_viewport_size = size
	_stars.clear()
	for i in range(maxi(star_count, 1)):
		_stars.append({
			"position": Vector2(_rng.randf_range(0.0, size.x), _rng.randf_range(0.0, size.y)),
			"radius": _rng.randf_range(0.45, 1.65),
			"alpha": _rng.randf_range(0.18, 0.82),
			"speed": _rng.randf_range(2.0, 15.0),
			"phase": _rng.randf_range(0.0, TAU),
			"tint": _rng.randf_range(0.0, 1.0)
		})


func _draw() -> void:
	var size := get_viewport_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		return

	# Deep-space base.
	draw_rect(Rect2(Vector2.ZERO, size), Color("#03070D"))
	_draw_nebula(size)
	if show_planet:
		_draw_planet(size)
	_draw_stars(size)
	_draw_distant_dust(size)


func _draw_nebula(size: Vector2) -> void:
	# Broad, low-contrast gas lanes rather than a flat colored backdrop.
	var main_points := PackedVector2Array()
	var secondary_points := PackedVector2Array()
	for i in range(45):
		var t := float(i) / 44.0
		var x := lerpf(-100.0, size.x + 100.0, t)
		var y := size.y * (0.46 + 0.13 * sin(t * TAU * 0.85 + 0.6) + 0.035 * sin(t * TAU * 2.7))
		main_points.append(Vector2(x, y))
		var y2 := size.y * (0.72 + 0.075 * sin(t * TAU * 1.15 + 2.1))
		secondary_points.append(Vector2(x, y2))

	# Multiple transparent passes create depth without expensive blur shaders.
	draw_polyline(main_points, Color(0.035, 0.19, 0.27, 0.035), 150.0, true)
	draw_polyline(main_points, Color(0.045, 0.30, 0.39, 0.045), 72.0, true)
	draw_polyline(main_points, Color(0.11, 0.42, 0.50, 0.035), 24.0, true)
	draw_polyline(secondary_points, Color(0.10, 0.13, 0.31, 0.045), 110.0, true)
	draw_polyline(secondary_points, Color(0.12, 0.22, 0.40, 0.035), 42.0, true)

	# Sparse luminous gas knots, fixed positions for a stable composition.
	var knots := [
		Vector2(size.x * 0.57, size.y * 0.26),
		Vector2(size.x * 0.70, size.y * 0.42),
		Vector2(size.x * 0.91, size.y * 0.27),
		Vector2(size.x * 0.62, size.y * 0.72)
	]
	for i in range(knots.size()):
		var p: Vector2 = knots[i]
		var pulse := 0.85 + 0.15 * sin(_elapsed * 0.22 + float(i) * 1.7)
		draw_circle(p, size.x * 0.075 * pulse, Color(0.025, 0.13, 0.22, 0.045))
		draw_circle(p, size.x * 0.035 * pulse, Color(0.035, 0.20, 0.29, 0.035))


func _draw_planet(size: Vector2) -> void:
	var center := Vector2(size.x * 0.83, size.y * 0.55)
	var radius := minf(size.x * 0.205, size.y * 0.34)

	# Atmospheric halo behind the planet.
	for i in range(9, 0, -1):
		var halo_radius := radius + float(i) * 7.0
		var alpha := 0.006 + (10.0 - float(i)) * 0.0015
		draw_circle(center, halo_radius, Color(0.12, 0.42, 0.62, alpha))

	# Planet body and subtle terminator shading.
	draw_circle(center, radius, Color("#101E30"))
	draw_circle(center + Vector2(-radius * 0.20, -radius * 0.10), radius * 0.78, Color(0.10, 0.20, 0.31, 0.48))
	draw_circle(center + Vector2(radius * 0.25, radius * 0.08), radius * 0.72, Color(0.015, 0.035, 0.075, 0.52))

	# Surface bands and a few faint continent-like arcs.
	for i in range(7):
		var y_offset := (float(i) - 3.0) * radius * 0.19
		var band_radius := radius * (0.76 - absf(float(i) - 3.0) * 0.055)
		draw_arc(center + Vector2(-radius * 0.12, y_offset), band_radius, deg_to_rad(202.0), deg_to_rad(338.0), 36, Color(0.22, 0.40, 0.53, 0.075), 2.0, true)

	# Bright atmospheric limb on the side facing the viewer.
	draw_arc(center, radius + 1.5, deg_to_rad(205.0), deg_to_rad(345.0), 72, Color(0.24, 0.72, 0.88, 0.36), 2.0, true)
	draw_arc(center, radius + 5.0, deg_to_rad(210.0), deg_to_rad(330.0), 64, Color(0.16, 0.48, 0.68, 0.15), 5.0, true)

	# Distant moon, mostly silhouetted.
	var moon_center := Vector2(size.x * 0.67, size.y * 0.19)
	draw_circle(moon_center, radius * 0.105, Color("#172536"))
	draw_arc(moon_center, radius * 0.105, deg_to_rad(205.0), deg_to_rad(345.0), 24, Color(0.35, 0.58, 0.68, 0.24), 1.2, true)


func _draw_stars(size: Vector2) -> void:
	for star in _stars:
		var p: Vector2 = star["position"]
		var speed: float = star["speed"]
		p.x = fposmod(p.x - speed * star_speed_multiplier * _elapsed, size.x)
		var twinkle := 0.72 + 0.28 * sin(_elapsed * 1.3 + float(star["phase"]))
		var alpha: float = float(star["alpha"]) * twinkle
		var tint: float = float(star["tint"])
		var color := Color(0.70, 0.83, 0.94, alpha)
		if tint > 0.82:
			color = Color(0.45, 0.79, 0.91, alpha)
		draw_circle(p, float(star["radius"]), color)
		if float(star["radius"]) > 1.35:
			draw_line(p + Vector2(-3, 0), p + Vector2(3, 0), Color(color, alpha * 0.25), 0.6)


func _draw_distant_dust(size: Vector2) -> void:
	# Faint dust lanes drifting behind the patrol traffic.
	for i in range(26):
		var x := fposmod(float(i) * 137.0 - _elapsed * (4.0 + float(i % 4)), size.x)
		var y := fposmod(float(i) * 83.0 + float(i % 5) * 41.0, size.y)
		draw_circle(Vector2(x, y), 1.0, Color(0.24, 0.48, 0.60, 0.12))
