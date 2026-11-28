extends CanvasLayer
## Between rooms: "ROOM 2 · Bat Lanes", a one-line hint, and what Flagsmith decided for this room
## (where the layout came from, the difficulty, potions), so players and demo viewers can see the
## live-ops at work. Continues after SECONDS or on Enter / click.

signal done

const C := preload("res://demo/patch_day/pd_const.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const SECONDS := 2.4

var number := 2
var title := ""
var hint := ""
var served := ""

var _left := SECONDS
var _finished := false
var _confirm_was_down := true


func _ready() -> void:
	layer = 40
	var bg := ColorRect.new()
	bg.color = Color(C.NAVY, 0.97)
	bg.size = Vector2(C.BASE_SIZE)
	bg.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			_finish())
	add_child(bg)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size = Vector2(C.BASE_SIZE.x, 0)
	for spec: Array in [
		["ROOM %d" % number, 30, C.GOLD, 6],
		[title, 18, C.SAND_LIGHT, 4],
		[hint, 11, C.STONE_LIGHT, 0],
	]:
		var l := C.label(spec[0], spec[1], spec[2], spec[3])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
	add_child(col)
	col.reset_size()
	col.position = (Vector2(C.BASE_SIZE) * 0.5 - col.size * 0.5 - Vector2(0, 16)).round()
	if not served.is_empty():
		var s := C.label(served, 9, Color(C.STONE, 0.95))
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		s.size = Vector2(C.BASE_SIZE.x, 14)
		s.position = Vector2(0, C.BASE_SIZE.y - 30)
		add_child(s)
	Sfx.play("room")
	_confirm_was_down = Input.is_action_pressed(C.A_CONFIRM)


func _process(delta: float) -> void:
	_left -= delta
	var down := Input.is_action_pressed(C.A_CONFIRM)
	if _left <= 0.0 or (down and not _confirm_was_down):
		_finish()
	_confirm_was_down = down


func _finish() -> void:
	if _finished:
		return
	_finished = true
	done.emit()
