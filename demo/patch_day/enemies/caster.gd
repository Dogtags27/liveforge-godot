extends Node2D
## Caster: stays put. When it can see you and its cooldown is over, it glows and aims for WINDUP_SEC
## (a red line shows where), then fires one bolt at where you were. Walls and pillars block both its
## sight and its bolts. It only aims at targets within RANGE_PX (about a screen), so in wide rooms
## nothing shoots from off-screen. Fire rate: room_tuning.fire_interval.

signal windup_started
signal fired(origin: Vector2, direction: Vector2)

const C := preload("res://demo/patch_day/pd_const.gd")
const Level := preload("res://demo/patch_day/level.gd")
const T_CASTER := 111
const TOUCH_PX := 15.0
const WINDUP_SEC := 0.6
const RANGE_PX := 400.0

var fire_interval := 2.2
## Staggers casters so they don't fire in unison (set by the room).
var phase := 0.0
var level: Level
var target: Node2D
var awake := false
var home := Vector2.ZERO

var _cd := 1.2
var _windup := -1.0
var _aim := Vector2.RIGHT
var _t := 0.0
var _sprite: Sprite2D


func _ready() -> void:
	_sprite = C.make_tile_sprite(T_CASTER, 2.0)
	_sprite.position = Vector2(0, -12)
	add_child(_sprite)
	home = position
	_cd = 1.2 + phase


func touch_radius() -> float:
	return TOUCH_PX


func apply_tuning(t: Dictionary) -> void:
	fire_interval = float(t.get("fire_interval", fire_interval))
	_cd = minf(_cd, fire_interval)


func wake(_delay := 0.0) -> void:
	awake = true


func sleep() -> void:
	awake = false
	_windup = -1.0


func reset() -> void:
	awake = false
	_windup = -1.0
	_cd = 1.2 + phase


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()
	if not awake or target == null or not target.visible or level == null:
		_windup = -1.0
		return
	var tp := target.global_position
	if _windup >= 0.0:
		_windup -= delta
		if _windup > 0.15:
			_aim = (tp - global_position).normalized()
		if _windup < 0.0:
			_cd = fire_interval
			fired.emit(global_position + _aim * 12.0 + Vector2(0, -8), _aim)
		return
	_cd -= delta
	if _cd <= 0.0 and global_position.distance_to(tp) < RANGE_PX and level.segment_clear(global_position, tp, 3.0):
		_windup = WINDUP_SEC
		_aim = (tp - global_position).normalized()
		windup_started.emit()


func _draw() -> void:
	draw_set_transform(Vector2(0, 2), 0.0, Vector2(1.0, 0.42))
	draw_circle(Vector2.ZERO, 10.0, Color(C.INK, 0.35))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if _windup >= 0.0:
		var k := 1.0 - _windup / WINDUP_SEC
		draw_circle(Vector2(0, -14), 14.0 + k * 6.0, Color(C.ORCHID, 0.15 + 0.25 * k))
		draw_line(Vector2(0, -8), Vector2(0, -8) + _aim * (30.0 + 90.0 * k), Color(C.RED, 0.2 + 0.4 * k), 2.0)
		draw_string(ThemeDB.fallback_font, Vector2(-3, -34), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, C.GOLD)
	elif awake:
		var pulse := 0.5 + 0.5 * sin(_t * 2.0)
		draw_circle(Vector2(0, -14), 11.0 + pulse * 2.0, Color(C.ORCHID, 0.07 + pulse * 0.05))
