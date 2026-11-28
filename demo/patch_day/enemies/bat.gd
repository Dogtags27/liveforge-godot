extends Node2D
## Bat: patrols a straight line, horizontal ("h") or vertical ("v"), turning at walls and flying over
## spikes. Predictable on purpose: read its rhythm and cross behind it. Speed: room_tuning.bat_speed.

const C := preload("res://demo/patch_day/pd_const.gd")
const Level := preload("res://demo/patch_day/level.gd")
const T_BAT := 120
const TOUCH_PX := 15.0

var speed := 120.0
var axis := Vector2.RIGHT
var level: Level
var target: Node2D
var awake := false
var home := Vector2.ZERO

var _dir := 1.0
var _t := 0.0
var _sprite: Sprite2D


func _ready() -> void:
	_sprite = C.make_tile_sprite(T_BAT, 2.0)
	_sprite.position = Vector2(0, -14)
	add_child(_sprite)
	home = position
	_t = randf() * TAU


func touch_radius() -> float:
	return TOUCH_PX


func apply_tuning(t: Dictionary) -> void:
	speed = float(t.get("bat_speed", speed))


func wake(_delay := 0.0) -> void:
	awake = true


func sleep() -> void:
	awake = false


func reset() -> void:
	position = home
	_dir = 1.0
	awake = false


func _process(delta: float) -> void:
	_t += delta * 14.0
	_sprite.scale = Vector2(2.0, 2.0 * (0.85 + 0.15 * absf(sin(_t))))
	_sprite.position.y = -14 + sin(_t * 0.25) * 2.0
	queue_redraw()
	if not awake or level == null:
		return
	var step := axis * _dir * speed * delta
	if level.is_wall(level.world_to_cell(position + step + axis * _dir * 12.0)):
		_dir = -_dir
	else:
		position += step
	if axis.x != 0.0:
		_sprite.flip_h = _dir < 0.0


func _draw() -> void:
	draw_set_transform(Vector2(0, 6), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, 8.0, Color(C.INK, 0.25))
