
extends Area2D

@export var speed: float = 1400.0
@export var damage: float = 25.0
@export var lifetime: float = 2.0

var direction: Vector2 = Vector2.UP
var remaining_lifetime: float = 0.0

var hit_something: bool = false
var campaign_target: Node2D


func _ready() -> void:
	remaining_lifetime = lifetime
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	if hit_something:
		return

	if is_instance_valid(campaign_target) and not campaign_target.is_queued_for_deletion():
		var target_offset: Vector2 = campaign_target.global_position - global_position
		var frame_travel: float = speed * delta
		if target_offset.length() <= maxf(frame_travel, 24.0):
			global_position = campaign_target.global_position
			hit_something = true
			if campaign_target.has_method("show_hit_effect"):
				campaign_target.call("show_hit_effect")
			queue_free()
			return
		if target_offset.length_squared() > 0.001:
			direction = target_offset.normalized()

	global_position += direction * speed * delta

	remaining_lifetime -= delta

	if remaining_lifetime <= 0.0:
		queue_free()


func _on_body_entered(body: Node2D) -> void:
	if hit_something:
		return

	# Ignore the player.
	if body.is_in_group("player"):
		return

	if body.is_in_group("enemy_ships"):
		if has_meta("enemy_projectile"):
			return
		hit_something = true
		if body.has_method("take_damage"):
			body.call("take_damage", damage)
		queue_free()
		return

	# Damage Crimson fighters.
	if body.is_in_group("crimson_fighters"):
		if body.has_method("take_damage"):
			hit_something = true
			body.take_damage(damage)
			queue_free()
		return

	# Damage interception ships.
	if body.is_in_group("interception_ships"):
		if body.has_method("take_damage"):
			hit_something = true
			body.take_damage(damage)
			queue_free()
		return

	# Damage enemy motherships.
	if body.is_in_group("enemy_motherships"):
		if body.has_method("take_damage"):
			hit_something = true
			body.take_damage(damage)
			queue_free()
