extends CharacterBody2D
## Patch Day boss: sleeps until the player first moves, then chases along the room's AStarGrid2D
## (straight at the player when there is a clear line). Every few seconds, with a clear line, it winds
## up (shakes, aims a red line) and charges at CHARGE_MULT x speed: the move the dash is for.
## `speed` is live-tuned: boss.tscn binds it to the `boss_speed` flag via
## metadata/_liveforge_bindings, so it is read every frame (the charge scales with it).

signal windup_started
signal charge_started
signal slammed

const C := preload("res://demo/patch_day/pd_const.gd")
const Level := preload("res://demo/patch_day/level.gd")
const RADIUS := 13.0
const WINDUP_SEC := 0.55
const CHARGE_SEC := 0.45
const RECOVER_SEC := 0.6
const CHARGE_MULT := 2.6
const CHARGE_COOLDOWN_SEC := 2.4
const CHARGE_MIN_PX := 64.0
const CHARGE_MAX_PX := 220.0

enum Mode { CHASE, WINDUP, CHARGE, RECOVER }

@export var speed := 140.0
@export var accel := 650.0
## Sprite tile (room 1's boss keeps the default; the Warden in room 4 uses another).
@export var tile := C.T_BOSS

## level.gd instance (path grid + line-of-sight); set by the room.
var level: Level
var target: Node2D
var awake := false
var mode := Mode.CHASE

var _wake_in := -1.0
var _rest := 0.0
var _mode_left := 0.0
var _charge_cd := 1.6
var _aim := Vector2.RIGHT
var _repath := 0.0
var _waypoint := Vector2.ZERO
var _anim := 0.0
var _squash := 0.0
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
	_sprite = C.make_tile_sprite(tile, 3.0)
	_sprite.position = Vector2(0, -18)
	add_child(_sprite)


func wake(delay := 0.0) -> void:
	if delay <= 0.0:
		awake = true
		_wake_in = -1.0
	elif not awake:
		_wake_in = delay


func sleep() -> void:
	awake = false
	mode = Mode.CHASE


func reset_to(pos: Vector2) -> void:
	global_position = pos
	velocity = Vector2.ZERO
	sleep()
	_wake_in = -1.0
	_rest = 0.0
	_charge_cd = 1.6


func is_charging() -> bool:
	return mode == Mode.CHARGE


## Called by the room after the boss lands a hit: back off and gloat briefly.
func on_hit_player() -> void:
	mode = Mode.RECOVER
	_mode_left = RECOVER_SEC
	_rest = 0.6
	_squash = 1.0
	if target:
		velocity = (global_position - target.global_position).normalized() * 160.0


func _physics_process(delta: float) -> void:
	if _wake_in > 0.0:
		_wake_in -= delta
		if _wake_in <= 0.0:
			awake = true
	_rest = maxf(0.0, _rest - delta)
	_charge_cd = maxf(0.0, _charge_cd - delta)
	var hunting := awake and target != null and target.visible and level != null
	if not hunting:
		mode = Mode.CHASE
		velocity = velocity.move_toward(Vector2.ZERO, accel * delta)
		move_and_slide()
		return
	var tp := target.global_position
	match mode:
		Mode.CHASE:
			var desired := Vector2.ZERO
			if _rest <= 0.0:
				var clear := level.segment_clear(global_position, tp, RADIUS)
				var dist := global_position.distance_to(tp)
				if clear and _charge_cd <= 0.0 and dist > CHARGE_MIN_PX and dist < CHARGE_MAX_PX:
					mode = Mode.WINDUP
					_mode_left = WINDUP_SEC
					_aim = (tp - global_position).normalized()
					windup_started.emit()
				_repath -= delta
				if clear:
					_waypoint = tp
				elif _repath <= 0.0 or global_position.distance_to(_waypoint) < 6.0:
					_repath = 0.2
					_waypoint = _next_waypoint(tp)
				desired = (_waypoint - global_position).normalized() * speed
			velocity = velocity.move_toward(desired, accel * delta)
		Mode.WINDUP:
			_mode_left -= delta
			if _mode_left > 0.15:
				_aim = (tp - global_position).normalized()
			velocity = velocity.move_toward(Vector2.ZERO, accel * 2.0 * delta)
			if _mode_left <= 0.0:
				mode = Mode.CHARGE
				_mode_left = CHARGE_SEC
				velocity = _aim * speed * CHARGE_MULT
				charge_started.emit()
		Mode.CHARGE:
			_mode_left -= delta
			velocity = _aim * speed * CHARGE_MULT
		Mode.RECOVER:
			_mode_left -= delta
			velocity = velocity.move_toward(Vector2.ZERO, accel * delta)
			if _mode_left <= 0.0:
				mode = Mode.CHASE
				_charge_cd = CHARGE_COOLDOWN_SEC
	move_and_slide()
	if mode == Mode.CHARGE and (_mode_left <= 0.0 or get_slide_collision_count() > 0):
		if get_slide_collision_count() > 0:
			_squash = 1.0
			slammed.emit()
		mode = Mode.RECOVER
		_mode_left = RECOVER_SEC


func _next_waypoint(tp: Vector2) -> Vector2:
	var from := level.world_to_cell(global_position)
	var to := level.world_to_cell(tp)
	var astar := level.astar
	if not astar.is_in_boundsv(from) or not astar.is_in_boundsv(to) or astar.is_point_solid(to):
		return tp
	var path := astar.get_point_path(from, to, true)
	if path.size() < 2:
		return tp
	return path[1]


func _process(delta: float) -> void:
	if _sprite == null:
		return
	_anim += delta * (7.0 if awake else 2.0)
	_squash = maxf(0.0, _squash - delta * 3.0)
	var hover := sin(_anim) * (2.0 if awake else 1.0)
	var jitter := Vector2.ZERO
	if mode == Mode.WINDUP:
		jitter.x = sin(_anim * 9.0) * 1.5
	_sprite.position = Vector2(0, -18 + hover) + jitter
	var s := 1.0 + _squash * 0.18
	if mode == Mode.CHARGE:
		s = 1.15
	_sprite.scale = Vector2(3.0 * s, 3.0 / s)
	_sprite.modulate = Color(1.6, 0.8, 0.8) if mode == Mode.WINDUP and int(_anim * 2.0) % 2 == 0 else Color.WHITE
	if absf(velocity.x) > 10.0:
		_sprite.flip_h = velocity.x < 0.0
	queue_redraw()


func _draw() -> void:
	draw_set_transform(Vector2(0, 3), 0.0, Vector2(1.0, 0.42))
	draw_circle(Vector2.ZERO, 16.0, Color(C.INK, 0.4))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if mode == Mode.WINDUP:
		var k := 1.0 - _mode_left / WINDUP_SEC
		draw_line(Vector2.ZERO, _aim * (40.0 + 80.0 * k), Color(C.RED, 0.25 + 0.4 * k), 3.0)
		draw_string(ThemeDB.fallback_font, Vector2(-3, -44), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, C.GOLD)
	elif awake:
		var pulse := 0.5 + 0.5 * sin(_anim * 0.8)
		draw_circle(Vector2(0, -14), 24.0 + pulse * 3.0, Color(C.RED, 0.08 + pulse * 0.05))
	else:
		var font := ThemeDB.fallback_font
		var t := fmod(_anim * 0.25, 1.0)
		draw_string(font, Vector2(12, -36 - t * 10.0), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(C.STONE_LIGHT, 1.0 - t))
		draw_string(font, Vector2(18, -44 - t * 10.0), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(C.STONE_LIGHT, (1.0 - t) * 0.7))
