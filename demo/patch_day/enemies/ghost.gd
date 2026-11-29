extends Node2D
## Ghost ("G"): drifts straight at you through walls and gates, slowly but without end, wobbling as it
## goes. It fades in and out a little, and glows in the dark (room.gd draws it above the Blackout's
## darkness). Speed: room_tuning.ghost_speed.

const C := preload("res://demo/patch_day/pd_const.gd")
const Level := preload("res://demo/patch_day/level.gd")
const T_GHOST := 121
const TOUCH_PX := 14.0

var speed := 52.0
var level: Level
var target: Node2D
var awake := false
var home := Vector2.ZERO

var _wake_in := -1.0
var _rest := 0.0
var _vel := Vector2.ZERO
var _t := 0.0
var _sprite: Sprite2D


func _ready() -> void:
	_sprite = C.make_tile_sprite(T_GHOST, 2.0)
	_sprite.position = Vector2(0, -14)
	add_child(_sprite)
	home = position
	_t = randf() * TAU


func touch_radius() -> float:
	return TOUCH_PX


func apply_tuning(t: Dictionary) -> void:
	speed = float(t.get("ghost_speed", speed))


func wake(delay := 0.0) -> void:
	if delay <= 0.0:
		awake = true
	elif not awake:
		_wake_in = delay


func sleep() -> void:
	awake = false


func reset() -> void:
	position = home
	_vel = Vector2.ZERO
	awake = false
	_wake_in = -1.0
	_rest = 0.0


## After it lands a hit it drifts back for a moment, so it can't hit again straight away.
func on_hit_player() -> void:
	_rest = 1.2
	if target:
		_vel = (global_position - target.global_position).normalized() * 90.0


func _process(delta: float) -> void:
	_t += delta
	if _wake_in > 0.0:
		_wake_in -= delta
		if _wake_in <= 0.0:
			awake = true
	_rest = maxf(0.0, _rest - delta)
	var desired := Vector2.ZERO
	if awake and target != null and target.visible and _rest <= 0.0:
		desired = (target.global_position - global_position).normalized() * speed
		desired += Vector2(0, sin(_t * 2.6) * speed * 0.5)
	_vel = _vel.move_toward(desired, 160.0 * delta)
	position += _vel * delta
	_sprite.position.y = -14 + sin(_t * 3.0) * 3.0
	_sprite.modulate.a = 0.55 + 0.25 * sin(_t * 1.7)
	if absf(_vel.x) > 4.0:
		_sprite.flip_h = _vel.x < 0.0
	queue_redraw()


func _draw() -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 2.0)
	draw_circle(Vector2(0, -14), 15.0 + pulse * 3.0, Color(C.STONE_LIGHT, 0.08 + 0.06 * pulse))
	draw_set_transform(Vector2(0, 6), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, 7.0, Color(C.INK, 0.18))
