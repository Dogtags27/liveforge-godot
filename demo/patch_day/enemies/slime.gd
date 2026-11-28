extends CharacterBody2D
## Slime: a slow, relentless chaser. Walks straight at you when it can see you, otherwise follows the
## room's path grid, and backs off briefly after a hit. Speed: room_tuning.slime_speed.

const C := preload("res://demo/patch_day/pd_const.gd")
const Level := preload("res://demo/patch_day/level.gd")
const T_SLIME := 108
const RADIUS := 9.0
const TOUCH_PX := 17.0

var speed := 62.0
var level: Level
var target: Node2D
var awake := false
var home := Vector2.ZERO

var _wake_in := -1.0
var _rest := 0.0
var _repath := 0.0
var _waypoint := Vector2.ZERO
var _t := 0.0
var _sprite: Sprite2D


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = RADIUS
	shape.shape = circle
	add_child(shape)
	_sprite = C.make_tile_sprite(T_SLIME, 2.0)
	_sprite.position = Vector2(0, -12)
	add_child(_sprite)
	home = position
	_t = randf() * TAU


func touch_radius() -> float:
	return TOUCH_PX


func apply_tuning(t: Dictionary) -> void:
	speed = float(t.get("slime_speed", speed))


func wake(delay := 0.0) -> void:
	if delay <= 0.0:
		awake = true
	elif not awake:
		_wake_in = delay


func sleep() -> void:
	awake = false


func reset() -> void:
	position = home
	velocity = Vector2.ZERO
	awake = false
	_wake_in = -1.0
	_rest = 0.0


func on_hit_player() -> void:
	_rest = 0.9
	if target:
		velocity = (global_position - target.global_position).normalized() * 140.0


func _physics_process(delta: float) -> void:
	if _wake_in > 0.0:
		_wake_in -= delta
		if _wake_in <= 0.0:
			awake = true
	_rest = maxf(0.0, _rest - delta)
	var desired := Vector2.ZERO
	if awake and target != null and target.visible and level != null and _rest <= 0.0:
		var tp := target.global_position
		if level.segment_clear(global_position, tp, RADIUS):
			_waypoint = tp
		else:
			_repath -= delta
			if _repath <= 0.0 or global_position.distance_to(_waypoint) < 6.0:
				_repath = 0.3
				_waypoint = level.next_waypoint(global_position, tp)
		desired = (_waypoint - global_position).normalized() * speed
	velocity = velocity.move_toward(desired, 520.0 * delta)
	move_and_slide()


func _process(delta: float) -> void:
	_t += delta * (7.0 if awake else 2.5)
	var squish := sin(_t) * 0.12
	_sprite.scale = Vector2(2.0 * (1.0 + squish), 2.0 * (1.0 - squish))
	_sprite.position = Vector2(0, -12 + absf(sin(_t)) * -2.0)
	if absf(velocity.x) > 8.0:
		_sprite.flip_h = velocity.x < 0.0
	queue_redraw()


func _draw() -> void:
	draw_set_transform(Vector2(0, 2), 0.0, Vector2(1.0, 0.42))
	draw_circle(Vector2.ZERO, 10.0, Color(C.INK, 0.35))
