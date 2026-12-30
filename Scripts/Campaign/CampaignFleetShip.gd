extends Node2D
class_name CampaignFleetShip

signal ship_destroyed(ship: CampaignFleetShip)

@export_enum("wingman", "resistance_fighter", "escort", "varkon_escort") var ship_role: String = "wingman"
@export var hull_color: Color = Color("#25233F")
@export var accent_color: Color = Color("#55DDF2")
@export_range(50.0, 1200.0, 10.0) var movement_speed: float = 420.0

enum MotionMode { HOLD, FOLLOW, DESTINATION }

var motion_mode: MotionMode = MotionMode.HOLD
var velocity: Vector2 = Vector2.ZERO
var follow_target: Node2D
var follow_offset: Vector2 = Vector2.ZERO
var destination: Vector2 = Vector2.ZERO
var _destroyed: bool = false
var _engine_failed: bool = false
var _damage_flash_tween: Tween


func _ready() -> void:
	if ship_role == "varkon_escort":
		add_to_group("campaign_enemy_ships")
	else:
		add_to_group("campaign_friendly_ships")
	if ship_role == "wingman":
		add_to_group("campaign_wingmen")
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _destroyed:
		return

	var goal: Vector2 = global_position
	match motion_mode:
		MotionMode.FOLLOW:
			if not is_instance_valid(follow_target):
				motion_mode = MotionMode.HOLD
			else:
				goal = follow_target.global_position + follow_offset.rotated(follow_target.global_rotation)
		MotionMode.DESTINATION:
			goal = destination

	var offset_to_goal: Vector2 = goal - global_position
	var desired_velocity: Vector2 = Vector2.ZERO
	if offset_to_goal.length() > 24.0:
		desired_velocity = offset_to_goal.normalized() * movement_speed
	velocity = velocity.move_toward(desired_velocity, 260.0 * delta)
	global_position += velocity * delta

	if velocity.length_squared() > 25.0:
		global_rotation = lerp_angle(
			global_rotation,
			velocity.angle() + PI * 0.5,
			minf(delta * 2.8, 1.0)
		)


func set_follow_target(target: Node2D, offset: Vector2) -> void:
	follow_target = target
	follow_offset = offset
	motion_mode = MotionMode.FOLLOW


func move_to(world_position: Vector2) -> void:
	destination = world_position
	follow_target = null
	motion_mode = MotionMode.DESTINATION


func hold_position() -> void:
	follow_target = null
	motion_mode = MotionMode.HOLD


func set_engine_failed() -> void:
	_engine_failed = true
	movement_speed = 80.0
	accent_color = Color("#F2C16F")
	queue_redraw()


func show_hit_effect() -> void:
	if is_instance_valid(_damage_flash_tween):
		_damage_flash_tween.kill()
	modulate = Color("#FF304F")
	_damage_flash_tween = create_tween()
	_damage_flash_tween.tween_property(self, "modulate", Color.WHITE, 0.25)


func destroy() -> void:
	if _destroyed:
		return
	_destroyed = true
	remove_from_group("campaign_friendly_ships")
	remove_from_group("campaign_wingmen")
	remove_from_group("campaign_enemy_ships")
	ship_destroyed.emit(self)
	var fade: Tween = create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 1.4)
	fade.tween_callback(queue_free)


func _draw() -> void:
	var points: PackedVector2Array = PackedVector2Array([
		Vector2(0.0, -46.0),
		Vector2(23.0, 18.0),
		Vector2(13.0, 34.0),
		Vector2(0.0, 27.0),
		Vector2(-13.0, 34.0),
		Vector2(-23.0, 18.0)
	])
	if ship_role == "escort" or ship_role == "varkon_escort":
		points = PackedVector2Array([
			Vector2(0.0, -62.0),
			Vector2(38.0, 14.0),
			Vector2(25.0, 42.0),
			Vector2(0.0, 32.0),
			Vector2(-25.0, 42.0),
			Vector2(-38.0, 14.0)
		])
	elif ship_role == "resistance_fighter":
		points = PackedVector2Array([
			Vector2(0.0, -40.0),
			Vector2(28.0, 20.0),
			Vector2(0.0, 12.0),
			Vector2(-28.0, 20.0)
		])

	draw_colored_polygon(points, hull_color)
	var outline: PackedVector2Array = points.duplicate()
	outline.append(points[0])
	draw_polyline(outline, accent_color, 2.2, true)
	draw_line(Vector2(0.0, -25.0), Vector2(0.0, 18.0), Color(accent_color, 0.72), 2.0)
	var engine_color: Color = Color("#F2C16F", 0.25) if _engine_failed else Color("#F2C16F", 0.78)
	draw_circle(Vector2(0.0, 32.0), 7.0, engine_color)
