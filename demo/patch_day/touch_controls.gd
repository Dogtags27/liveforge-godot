extends CanvasLayer
## On-screen controls during a room:
##   left side   a floating stick that appears under the thumb: drag to move (full speed, any angle)
##   right side  a big DASH button (dims while the dash recharges, hidden if `dash_enabled` is off)
##   top right   a pause button, for everyone (mouse and keyboard players too)
## They press the same Input actions as the keyboard (Input.action_press), so rooms, bots and the
## experiment code see no difference. Multi-touch: move and dash at the same time.

signal pause_pressed

const C := preload("res://demo/patch_day/pd_const.gd")
const UI := preload("res://demo/patch_day/ui.gd")
const STICK_R := 38.0
const KNOB_R := 16.0
## Fraction of STICK_R the thumb must travel before the hero moves.
const DEADZONE := 0.2
const DASH_POS := Vector2(582, 292)
const DASH_R := 32.0
const DASH_HIT_R := 56.0
const PAUSE_RECT := Rect2(604, 6, 30, 24)
const GHOST_POS := Vector2(80, 288)
## Touches above this line stay free for the HUD.
const TOP_BAND := 40.0

## Set by main.gd.
var touch := false
var player: Node

var _stick_index := -1
var _stick_origin := Vector2.ZERO
var _stick_knob := Vector2.ZERO
var _dash_index := -1
var _canvas: Control
var _t := 0.0


## Pure: the move direction for a thumb at `pos` on a stick centred at `origin`: a unit vector once
## past the dead zone (full speed, like the keyboard), else zero.
static func stick_vector(origin: Vector2, pos: Vector2, radius: float, deadzone := DEADZONE) -> Vector2:
	var d := pos - origin
	if d.length() < radius * deadzone:
		return Vector2.ZERO
	return d.normalized()


## Pure: which control a new touch at `p` belongs to: "pause", "dash", "stick" or "".
static func zone(p: Vector2, touch_on: bool, dash_on: bool) -> String:
	if PAUSE_RECT.grow(8.0).has_point(p):
		return "pause"
	if not touch_on:
		return ""
	if dash_on and p.distance_to(DASH_POS) < DASH_HIT_R:
		return "dash"
	if p.x < C.BASE_SIZE.x * 0.55 and p.y > TOP_BAND:
		return "stick"
	return ""


func _ready() -> void:
	layer = 50
	_canvas = Control.new()
	_canvas.size = Vector2(C.BASE_SIZE)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_controls)
	add_child(_canvas)
	visibility_changed.connect(func() -> void:
		if not visible:
			release_all())


func _exit_tree() -> void:
	release_all()


func release_all() -> void:
	_stick_index = -1
	_dash_index = -1
	for a: StringName in [C.A_LEFT, C.A_RIGHT, C.A_UP, C.A_DOWN, C.A_DASH]:
		if InputMap.has_action(a):
			Input.action_release(a)


func _dash_on() -> bool:
	return player != null and is_instance_valid(player) and bool(player.get("dash_enabled"))


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var p: Vector2 = event.position
		if event.pressed:
			match zone(p, touch, _dash_on()):
				"pause":
					pause_pressed.emit()
					get_viewport().set_input_as_handled()
				"dash":
					_dash_index = event.index
					Input.action_press(C.A_DASH)
					get_viewport().set_input_as_handled()
				"stick":
					if _stick_index < 0:
						_stick_index = event.index
						_stick_origin = Vector2(clampf(p.x, STICK_R + 6, C.BASE_SIZE.x * 0.55 - STICK_R),
								clampf(p.y, TOP_BAND + STICK_R, C.BASE_SIZE.y - STICK_R - 6))
						_stick_knob = p
						_apply_stick()
						get_viewport().set_input_as_handled()
		else:
			if event.index == _stick_index:
				_stick_index = -1
				_set_move(Vector2.ZERO)
			elif event.index == _dash_index:
				_dash_index = -1
				Input.action_release(C.A_DASH)
	elif event is InputEventScreenDrag and event.index == _stick_index:
		_stick_knob = event.position
		_apply_stick()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and not touch and PAUSE_RECT.grow(4.0).has_point(event.position):
		pause_pressed.emit()
		get_viewport().set_input_as_handled()


func _apply_stick() -> void:
	_set_move(stick_vector(_stick_origin, _stick_knob, STICK_R))


func _set_move(v: Vector2) -> void:
	for pair: Array in [[C.A_RIGHT, maxf(v.x, 0.0)], [C.A_LEFT, maxf(-v.x, 0.0)], [C.A_DOWN, maxf(v.y, 0.0)], [C.A_UP, maxf(-v.y, 0.0)]]:
		if pair[1] > 0.001:
			Input.action_press(pair[0], pair[1])
		else:
			Input.action_release(pair[0])


func _process(delta: float) -> void:
	_t += delta
	_canvas.queue_redraw()


func _draw_controls() -> void:
	# Pause button.
	var pr := PAUSE_RECT
	_canvas.draw_rect(pr, Color(C.INK, 0.7))
	_canvas.draw_rect(pr, Color(C.STONE_LIGHT, 0.7), false, 1.5)
	_canvas.draw_rect(Rect2(pr.position + Vector2(10, 6), Vector2(3, 12)), C.STONE_LIGHT)
	_canvas.draw_rect(Rect2(pr.position + Vector2(17, 6), Vector2(3, 12)), C.STONE_LIGHT)
	if not touch:
		return
	# Stick: live under the thumb, or a faint hint where thumbs usually rest.
	if _stick_index >= 0:
		var off := (_stick_knob - _stick_origin).limit_length(STICK_R)
		_canvas.draw_circle(_stick_origin, STICK_R, Color(C.INK, 0.35))
		_canvas.draw_arc(_stick_origin, STICK_R, 0.0, TAU, 40, Color(C.STONE_LIGHT, 0.7), 2.0)
		_canvas.draw_circle(_stick_origin + off, KNOB_R + 2.0, Color(C.INK, 0.6))
		_canvas.draw_circle(_stick_origin + off, KNOB_R, Color(C.SAND_LIGHT, 0.9))
	else:
		var a := 0.22 + 0.06 * sin(_t * 2.0)
		_canvas.draw_arc(GHOST_POS, STICK_R, 0.0, TAU, 40, Color(C.STONE_LIGHT, a), 2.0)
		_canvas.draw_circle(GHOST_POS, KNOB_R, Color(C.SAND_LIGHT, a))
		for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var tip := GHOST_POS + d * (STICK_R - 6)
			var side := Vector2(-d.y, d.x) * 4.0
			_canvas.draw_colored_polygon(PackedVector2Array([tip + d * 4.0, tip + side, tip - side]), Color(C.STONE_LIGHT, a))
	# Dash button.
	if not _dash_on():
		return
	var can_dash: bool = player.call("dash_ready")
	var down := _dash_index >= 0
	var r := DASH_R * (0.92 if down else 1.0)
	_canvas.draw_circle(DASH_POS, r + 3.0, Color(C.INK, 0.55))
	_canvas.draw_circle(DASH_POS, r, Color(C.GOLD if can_dash else C.SLATE, 0.55 if not down else 0.8))
	_canvas.draw_arc(DASH_POS, r, 0.0, TAU, 40, Color(C.SAND_LIGHT if can_dash else C.STONE, 0.9), 2.0)
	var font := UI.PIXEL_FONT
	var w := font.get_string_size("DASH", HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
	_canvas.draw_string(font, DASH_POS + Vector2(-w * 0.5, 4), "DASH", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, C.INK if can_dash else C.STONE_LIGHT)
