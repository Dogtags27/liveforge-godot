extends CharacterBody2D
## Patch Day player: smooth top-down movement, a dash with i-frames and cooldown, 3 HP with a short
## invulnerability after each hit. Boost pads (level.gd ">" / "<") launch him along their lane: the
## room calls boost() while he stands on one; he can still steer across it, never against it.
## A sprint potion (sprint()) makes him faster for a few seconds, with a quicker dash recharge.
## `speed` is live-tuned: player.tscn binds it to the `player_speed` flag via
## metadata/_liveforge_bindings, so read it every frame (never cache it).

signal dashed

const C := preload("res://demo/patch_day/pd_const.gd")
const FLASH_SHADER := """
shader_type canvas_item;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0);
void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	COLOR = vec4(mix(c.rgb, flash_color.rgb, flash), c.a);
}
"""

@export var speed := 220.0
@export var accel := 1900.0
@export var friction := 2300.0
@export var dash_speed := 640.0
@export var dash_time := 0.16
@export var dash_cooldown := 0.7
@export var invuln_time := 1.0
@export var max_hp := 3
## How long a boost carries on after the hero leaves the pad (seconds).
@export var boost_hold := 0.2
## While sprinting: speed and dash recharge multipliers.
@export var sprint_speed_mult := 1.6
@export var sprint_dash_cd_mult := 0.5

var hp := 3
var dash_enabled := true
var controls_enabled := false
var facing := Vector2.RIGHT
## Raw movement input this physics frame (read by the room for first-input and idle tracking).
var last_input := Vector2.ZERO
var dash_pressed_once := false
var moved_distance := 0.0
var dead := false

var boost_speed := 480.0
## Seconds of sprint left (0 when not sprinting), and how long the current sprint lasts in total.
var sprint_left := 0.0
var sprint_total := 1.0
var _boost_left := 0.0
var _boost_dir := Vector2.RIGHT
var _dash_left := -1.0
var _dash_cd := 0.0
var _dash_dir := Vector2.RIGHT
var _dash_was_down := true
var _ghost_timer := 0.0
var _invuln := 0.0
var _stun := 0.0
var _anim := 0.0
var _flash := 0.0
var _sprite: Sprite2D
var _mat: ShaderMaterial


func _ready() -> void:
	hp = max_hp
	collision_layer = 2
	collision_mask = 1
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 7.0
	shape.shape = circle
	add_child(shape)
	_sprite = C.make_tile_sprite(C.T_PLAYER, 2.0)
	_sprite.position = Vector2(0, -12)
	_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = FLASH_SHADER
	_mat.shader = sh
	_sprite.material = _mat
	add_child(_sprite)


func is_invulnerable() -> bool:
	return dead or _invuln > 0.0 or _dash_left > -0.05


func is_dashing() -> bool:
	return _dash_left > 0.0


func is_boosting() -> bool:
	return _boost_left > 0.0


## Called every frame the hero stands on a boost pad. Returns true when a new boost starts.
func boost(dir: Vector2, strength: float) -> bool:
	if dead:
		return false
	var fresh := _boost_left <= 0.0 or dir != _boost_dir
	_boost_dir = dir
	boost_speed = strength
	_boost_left = boost_hold
	return fresh


func is_sprinting() -> bool:
	return sprint_left > 0.0


## A sprint potion: faster running and dash recharge for `seconds`.
func sprint(seconds: float) -> void:
	sprint_total = maxf(0.1, seconds)
	sprint_left = sprint_total


func dash_ready() -> bool:
	return dash_enabled and _dash_cd <= 0.0 and not is_dashing()


## Applies one hit from `source`. Returns false when the player was invulnerable.
func take_hit(source: Vector2) -> bool:
	if is_invulnerable():
		return false
	hp = maxi(0, hp - 1)
	_invuln = invuln_time
	_stun = 0.14
	_flash = 1.0
	var away := (global_position - source)
	velocity = (away.normalized() if away.length() > 0.1 else -facing) * 360.0
	if hp == 0:
		dead = true
		controls_enabled = false
		visible = false
	return true


## Crushed by the collapse: down at once, whatever the invulnerability.
func crush() -> void:
	hp = 0
	dead = true
	controls_enabled = false
	visible = false
	velocity = Vector2.ZERO


func respawn(at: Vector2) -> void:
	global_position = at
	velocity = Vector2.ZERO
	hp = max_hp
	dead = false
	visible = true
	_invuln = 1.4
	_dash_left = -1.0
	_dash_cd = 0.0
	_boost_left = 0.0
	sprint_left = 0.0
	_flash = 0.0


func _physics_process(delta: float) -> void:
	sprint_left = maxf(0.0, sprint_left - delta)
	_dash_cd = maxf(0.0, _dash_cd - delta * (1.0 / sprint_dash_cd_mult if is_sprinting() else 1.0))
	_invuln = maxf(0.0, _invuln - delta)
	_stun = maxf(0.0, _stun - delta)
	var input := Vector2.ZERO
	if controls_enabled and not dead:
		input = Input.get_vector(C.A_LEFT, C.A_RIGHT, C.A_UP, C.A_DOWN)
	last_input = input
	if input.length() > 0.2:
		facing = input.normalized()
	var dash_down := controls_enabled and not dead and Input.is_action_pressed(C.A_DASH)
	if dash_down and not _dash_was_down:
		dash_pressed_once = true
		if dash_ready():
			_start_dash(input)
	_dash_was_down = dash_down

	if _dash_left > 0.0:
		_dash_left -= delta
		velocity = _dash_dir * dash_speed
		_ghost_timer -= delta
		if _ghost_timer <= 0.0:
			_ghost_timer = 0.03
			_spawn_ghost(C.CYAN)
	elif _boost_left > 0.0 and not dead:
		_dash_left = maxf(_dash_left - delta, -1.0)
		_boost_left -= delta
		# Along the lane at boost speed; across it, the hero's own speed.
		var side := input - _boost_dir * input.dot(_boost_dir)
		velocity = velocity.move_toward(_boost_dir * boost_speed + side * speed, accel * 3.0 * delta)
		_ghost_timer -= delta
		if _ghost_timer <= 0.0:
			_ghost_timer = 0.05
			_spawn_ghost(C.GOLD)
	else:
		_dash_left = maxf(_dash_left - delta, -1.0)
		var run := speed * (sprint_speed_mult if is_sprinting() else 1.0)
		var target := input * run if _stun <= 0.0 else Vector2.ZERO
		var rate := accel if input.length() > 0.05 else friction
		if is_sprinting() and velocity.length() > speed * 1.1:
			_ghost_timer -= delta
			if _ghost_timer <= 0.0:
				_ghost_timer = 0.07
				_spawn_ghost(C.WHITE.lerp(Color("5ac54f"), 0.8))
		if _stun > 0.0:
			rate = friction * 0.5
		velocity = velocity.move_toward(target, rate * delta)
	var before := global_position
	move_and_slide()
	moved_distance += global_position.distance_to(before)


func _process(delta: float) -> void:
	if _sprite == null:
		return
	var moving := velocity.length() > 20.0
	if moving:
		_anim += delta * (16.0 if is_dashing() else 12.0)
	else:
		_anim = lerpf(_anim, roundf(_anim / PI) * PI, minf(1.0, delta * 10.0))
	var bob := absf(sin(_anim))
	_sprite.position = Vector2(0, -12 - bob * 2.5)
	_sprite.rotation = sin(_anim) * 0.07 if moving else 0.0
	var squash := 1.0 + (0.12 if is_dashing() else 0.0)
	_sprite.scale = Vector2(2.0 * squash, 2.0 / squash)
	if absf(facing.x) > 0.1:
		_sprite.flip_h = facing.x < 0.0
	_flash = maxf(0.0, _flash - delta * 6.0)
	_mat.set_shader_parameter("flash", _flash)
	if _invuln > 0.0 and not is_dashing():
		_sprite.modulate.a = 0.35 if int(_invuln * 16.0) % 2 == 0 else 1.0
	else:
		_sprite.modulate.a = 1.0
	queue_redraw()


func _draw() -> void:
	var w := 9.0 if not is_dashing() else 7.0
	draw_set_transform(Vector2(0, 2), 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, w, Color(C.INK, 0.35))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if is_sprinting() and not dead:
		# Sprint timer: a green ring around the feet that empties.
		var left := clampf(sprint_left / sprint_total, 0.0, 1.0)
		draw_arc(Vector2(0, 2), 14.0, -PI / 2.0, -PI / 2.0 + TAU * left, 20, Color("5ac54f"), 2.0)
	if dash_enabled and _dash_cd > 0.0 and not dead:
		# Small cooldown arc under the feet.
		var frac := clampf(1.0 - _dash_cd / dash_cooldown, 0.0, 1.0)
		draw_arc(Vector2(0, 2), 11.0, -PI / 2.0, -PI / 2.0 + TAU * frac, 16, Color(C.CYAN, 0.55), 1.5)


func _start_dash(input: Vector2) -> void:
	_dash_dir = input.normalized() if input.length() > 0.2 else facing
	_dash_left = dash_time
	_dash_cd = dash_cooldown + dash_time
	_ghost_timer = 0.0
	dashed.emit()


func _spawn_ghost(tint := C.CYAN) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var g := C.make_tile_sprite(C.T_PLAYER, 2.0)
	g.flip_h = _sprite.flip_h
	g.modulate = Color(tint, 0.55)
	g.z_index = -1
	parent.add_child(g)
	g.global_position = global_position + _sprite.position
	var tw := g.create_tween()
	tw.tween_property(g, "modulate:a", 0.0, 0.22)
	tw.tween_callback(g.queue_free)
