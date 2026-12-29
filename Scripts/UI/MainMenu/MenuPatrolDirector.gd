extends Node2D

@export var ship_textures: Array[Texture2D] = []
@export var ship_count: int = 3
@export var min_scale: float = 0.08
@export var max_scale: float = 0.13
@export var min_speed: float = 85.0
@export var max_speed: float = 155.0
@export var min_wait_time: float = 1.5
@export var max_wait_time: float = 5.5
@export var safe_distance: float = 140.0
@export var sprite_rotation_offset_deg: float = 90.0

var _ships: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	z_index = 1
	if ship_textures.is_empty():
		push_warning("PATROL DIRECTOR: Add at least one ship image to 'Ship Textures' in the Inspector!")
		return
	
	await get_tree().process_frame
	_init_fleet()

func _init_fleet() -> void:
	for i in range(ship_count):
		var sprite := Sprite2D.new()
		sprite.visible = false
		add_child(sprite)
		
		var ship_data := {
			"node": sprite,
			"velocity": Vector2.ZERO,
			"is_flying": false,
			"wait_timer": _rng.randf_range(0.2, max_wait_time)
		}
		_ships.append(ship_data)

func _process(delta: float) -> void:
	var vp_size := get_viewport().get_visible_rect().size
	if vp_size == Vector2.ZERO:
		vp_size = Vector2(1280, 720)
	var margin := 140.0

	for ship in _ships:
		var sprite: Sprite2D = ship["node"]
		
		if not ship["is_flying"]:
			ship["wait_timer"] -= delta
			if ship["wait_timer"] <= 0.0:
				_launch_ship(ship, vp_size)
			continue

		sprite.position += ship["velocity"] * delta

		if sprite.position.x < -margin or sprite.position.x > vp_size.x + margin or \
		   sprite.position.y < -margin or sprite.position.y > vp_size.y + margin:
			ship["is_flying"] = false
			sprite.visible = false
			ship["wait_timer"] = _rng.randf_range(min_wait_time, max_wait_time)

func _launch_ship(ship: Dictionary, vp_size: Vector2) -> void:
	var sprite: Sprite2D = ship["node"]
	var margin := 100.0
	var chosen_start := Vector2.ZERO
	var chosen_vel := Vector2.ZERO
	var found_safe_path := false

	# تجربة حتى 20 مساراً مختلفاً للعثور على مسار خالٍ من التصادم
	for attempt in range(20):
		var side := _rng.randi_range(0, 3)
		var start_pos := Vector2.ZERO
		var end_pos := Vector2.ZERO

		match side:
			0:
				start_pos = Vector2(-margin, _rng.randf_range(vp_size.y * 0.1, vp_size.y * 0.9))
				end_pos = Vector2(vp_size.x + margin, _rng.randf_range(vp_size.y * 0.1, vp_size.y * 0.9))
			1:
				start_pos = Vector2(vp_size.x + margin, _rng.randf_range(vp_size.y * 0.1, vp_size.y * 0.9))
				end_pos = Vector2(-margin, _rng.randf_range(vp_size.y * 0.1, vp_size.y * 0.9))
			2:
				start_pos = Vector2(_rng.randf_range(vp_size.x * 0.1, vp_size.x * 0.9), -margin)
				end_pos = Vector2(_rng.randf_range(vp_size.x * 0.1, vp_size.x * 0.9), vp_size.y + margin)
			3:
				start_pos = Vector2(_rng.randf_range(vp_size.x * 0.1, vp_size.x * 0.9), vp_size.y + margin)
				end_pos = Vector2(_rng.randf_range(vp_size.x * 0.1, vp_size.x * 0.9), -margin)

		var dir := (end_pos - start_pos).normalized()
		var speed := _rng.randf_range(min_speed, max_speed)
		var vel := dir * speed

		if _is_path_safe(start_pos, vel):
			chosen_start = start_pos
			chosen_vel = vel
			found_safe_path = true
			break

	# إذا كانت كل المسارات مزدحمة حالياً، ننتظر 0.5 ثانية ونعيد المحاولة
	if not found_safe_path:
		ship["wait_timer"] = 0.5
		return

	var s := _rng.randf_range(min_scale, max_scale)
	sprite.texture = ship_textures[_rng.randi_range(0, ship_textures.size() - 1)]
	sprite.position = chosen_start
	sprite.rotation = chosen_vel.angle() + deg_to_rad(sprite_rotation_offset_deg)
	sprite.scale = Vector2(s, s)
	ship["velocity"] = chosen_vel
	sprite.visible = true
	ship["is_flying"] = true

func _is_path_safe(start_pos: Vector2, vel: Vector2) -> bool:
	for other in _ships:
		if not other["is_flying"]:
			continue
		var other_pos: Vector2 = other["node"].position
		var other_vel: Vector2 = other["velocity"]

		# محاكاة حركة السفينتين خلال الـ 14 ثانية القادمة للتأكد من عدم اقترابهما
		for step in range(30):
			var t := float(step) * 0.5
			var p1 := start_pos + vel * t
			var p2 := other_pos + other_vel * t
			if p1.distance_to(p2) < safe_distance:
				return false
	return true
