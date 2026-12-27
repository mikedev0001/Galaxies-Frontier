extends Node2D

# Spawns menu-only ships and occasional distant visual incidents.

const PATROL_SHIP_SCRIPT: Script = preload("res://Scripts/GUI/MenuPatrolShip.gd")

var _ships: Array[Node2D] = []
var _effects: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _next_event_in: float = 8.0


func _ready() -> void:
	_rng.randomize()
	_spawn_background_fleet()
	_next_event_in = _rng.randf_range(9.0, 17.0)
	if get_viewport() != null:
		get_viewport().size_changed.connect(_on_viewport_resized)


func _process(delta: float) -> void:
	_next_event_in -= delta
	if _next_event_in <= 0.0:
		_spawn_ambient_event()
		_next_event_in = _rng.randf_range(11.0, 21.0)

	for i in range(_effects.size() - 1, -1, -1):
		var effect: Dictionary = _effects[i]
		effect["age"] = float(effect.get("age", 0.0)) + delta
		if float(effect["age"]) >= float(effect.get("duration", 1.0)):
			_effects.remove_at(i)
		else:
			_effects[i] = effect
	# Redraw even on the frame an effect expires, so its last frame cannot linger.
	queue_redraw()


func _on_viewport_resized() -> void:
	# PatrolShip listens to the same viewport resize signal and rebuilds its path.
	queue_redraw()


func _spawn_background_fleet() -> void:
	# Large distant ship: slow orbiting route behind the fighters.
	_add_ship([
		Vector2(0.73, 0.22), Vector2(0.88, 0.16), Vector2(1.10, 0.30),
		Vector2(1.08, 0.54), Vector2(0.88, 0.63), Vector2(0.71, 0.48)
	], 15.0, Color("#7FA8B9"), 1.55, true)

	# Three independent fighter patrols use different loops and speeds.
	_add_ship([
		Vector2(-0.08, 0.22), Vector2(0.16, 0.10), Vector2(0.50, 0.13),
		Vector2(0.80, 0.27), Vector2(1.08, 0.42), Vector2(0.78, 0.50),
		Vector2(0.38, 0.39), Vector2(0.08, 0.34)
	], 82.0, Color("#5DDDF3"), 0.95, false)

	_add_ship([
		Vector2(1.08, 0.80), Vector2(0.86, 0.92), Vector2(0.54, 0.86),
		Vector2(0.20, 0.72), Vector2(-0.08, 0.65), Vector2(0.17, 0.58),
		Vector2(0.52, 0.67), Vector2(0.83, 0.76)
	], 67.0, Color("#A7D5E1"), 0.82, false)

	_add_ship([
		Vector2(0.46, -0.08), Vector2(0.62, 0.10), Vector2(0.75, 0.35),
		Vector2(0.66, 0.57), Vector2(0.48, 0.70), Vector2(0.34, 0.47),
		Vector2(0.31, 0.19)
	], 53.0, Color("#6FB7CD"), 0.72, false)


func _add_ship(route: Array[Vector2], speed: float, tint: Color, scale_value: float, capital: bool) -> void:
	var ship := Node2D.new()
	ship.set_script(PATROL_SHIP_SCRIPT)
	ship.call("configure", route, speed, tint, scale_value, capital)
	add_child(ship)
	_ships.append(ship)


func _spawn_ambient_event() -> void:
	var viewport_size := get_viewport_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return

	var event_roll := _rng.randi_range(0, 2)
	if event_roll == 0 or _ships.size() < 2:
		# A brief explosion in the distance, away from the menu panel.
		var explosion_pos := Vector2(
			_rng.randf_range(viewport_size.x * 0.56, viewport_size.x * 0.96),
			_rng.randf_range(viewport_size.y * 0.16, viewport_size.y * 0.88)
		)
		_effects.append({"type": "explosion", "position": explosion_pos, "age": 0.0, "duration": 1.35})
	elif event_roll == 1:
		# A short weapons exchange between two distant patrol contacts.
		var a := _ships[1].global_position
		var b := _ships[2].global_position
		_effects.append({"type": "beam", "start": a, "end": b, "age": 0.0, "duration": 0.28})
		_effects.append({"type": "explosion", "position": b.lerp(a, _rng.randf_range(0.25, 0.75)), "age": 0.0, "duration": 0.85})
	else:
		# A tiny sensor flare / debris flash near the outer edge of the scene.
		var flare_pos := Vector2(
			_rng.randf_range(viewport_size.x * 0.60, viewport_size.x * 0.97),
			_rng.randf_range(viewport_size.y * 0.10, viewport_size.y * 0.90)
		)
		_effects.append({"type": "flare", "position": flare_pos, "age": 0.0, "duration": 0.75})
	queue_redraw()


func _draw() -> void:
	for effect in _effects:
		var age := float(effect.get("age", 0.0))
		var duration := maxf(float(effect.get("duration", 1.0)), 0.001)
		var life := clampf(1.0 - age / duration, 0.0, 1.0)
		var kind := str(effect.get("type", ""))

		if kind == "explosion":
			var p: Vector2 = effect.get("position", Vector2.ZERO)
			var progress := clampf(age / duration, 0.0, 1.0)
			var radius := lerpf(3.0, 42.0, progress)
			draw_circle(p, radius * 0.42, Color(1.0, 0.43, 0.17, 0.09 * life))
			draw_arc(p, radius, 0.0, TAU, 32, Color(1.0, 0.64, 0.32, 0.75 * life), 2.0, true)
			draw_arc(p, radius * 0.55, 0.0, TAU, 24, Color(0.45, 0.80, 0.94, 0.55 * life), 1.0, true)
			for spark in range(8):
				var angle := float(spark) * TAU / 8.0 + age * 2.0
				var direction := Vector2.RIGHT.rotated(angle)
				draw_line(p + direction * radius * 0.45, p + direction * (radius * 0.75 + 6.0), Color(1.0, 0.73, 0.43, 0.60 * life), 1.0)
		elif kind == "beam":
			var a: Vector2 = effect.get("start", Vector2.ZERO)
			var b: Vector2 = effect.get("end", Vector2.ZERO)
			draw_line(a, b, Color(0.18, 0.79, 1.0, 0.48 * life), 2.0)
			draw_line(a, b, Color(0.72, 0.94, 1.0, 0.72 * life), 0.7)
		elif kind == "flare":
			var p: Vector2 = effect.get("position", Vector2.ZERO)
			var pulse := 4.0 + (1.0 - life) * 18.0
			draw_circle(p, pulse, Color(0.22, 0.75, 1.0, 0.09 * life))
			draw_line(p + Vector2(-pulse, 0), p + Vector2(pulse, 0), Color(0.45, 0.88, 1.0, 0.55 * life), 1.0)
			draw_line(p + Vector2(0, -pulse), p + Vector2(0, pulse), Color(0.45, 0.88, 1.0, 0.55 * life), 1.0)
