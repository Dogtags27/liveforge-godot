extends CanvasLayer
## "3, 2, 1, GO!" over the frozen room after a pause, so nobody gets hit the instant they resume.
## Runs while the tree is paused; main.gd unpauses when `finished` fires.

signal finished

const C := preload("res://demo/patch_day/pd_const.gd")
const UI := preload("res://demo/patch_day/ui.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const SECONDS := 3
const GO_SEC := 0.35

var _t := 0.0
var _last := -1
var _canvas: Control
var _done := false


func _ready() -> void:
	layer = 70
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(UI.dim(0.35))
	_canvas = Control.new()
	_canvas.size = Vector2(C.BASE_SIZE)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_number)
	add_child(_canvas)


func _process(delta: float) -> void:
	_t += delta
	var step := int(_t)
	if step != _last and step <= SECONDS:
		_last = step
		Sfx.play("star" if step == SECONDS else "ui", 1.0 + step * 0.15)
	if _t >= SECONDS + GO_SEC and not _done:
		_done = true
		finished.emit()
	_canvas.queue_redraw()


func _draw_number() -> void:
	var step := int(_t)
	var text := "GO!" if step >= SECONDS else str(SECONDS - step)
	var k := fmod(_t, 1.0)
	var s := 1.0 + 0.6 * maxf(0.0, 1.0 - k * 4.0)
	var font := UI.PIXEL_FONT
	var size := 40
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var center := Vector2(C.BASE_SIZE) * 0.5
	_canvas.draw_set_transform(center, 0.0, Vector2(s, s))
	var at := Vector2(-w * 0.5, size * 0.5)
	_canvas.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 10, C.INK)
	_canvas.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, C.GOLD if step < SECONDS else C.CYAN)
	_canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
