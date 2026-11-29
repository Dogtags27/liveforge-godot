extends Control
## Minimap for rooms wider than the screen, on the bottom wall row (bottom-left), 2 px per cell:
## floor, walls, gates (shut or open), crystals still to collect, the portal (bright once open),
## checkpoints, the hero, and a frame around what the camera shows. room.gd adds it to the HUD.

const C := preload("res://demo/patch_day/pd_const.gd")
const PX := 2.0
const PAD := 3.0

## room.gd instance (reads level, player, crystals, portal and view_x).
var room: Node2D

var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var level: Node2D = room.get("level")
	var cols: int = level.get("cols")
	size = Vector2(cols * PX + PAD * 2.0, C.ROWS * PX + PAD * 2.0)
	position = Vector2(8, C.BASE_SIZE.y - size.y - 6)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var level: Node2D = room.get("level")
	if level == null:
		return
	var cols: int = level.get("cols")
	draw_rect(Rect2(Vector2.ZERO, size), Color(C.INK, 0.88))
	draw_rect(Rect2(Vector2.ZERO, size), Color(C.STONE_LIGHT, 0.5), false, 1.0)
	var o := Vector2(PAD, PAD)
	for y in C.ROWS:
		for x in cols:
			if not level.call("is_static_wall", Vector2i(x, y)):
				draw_rect(Rect2(o + Vector2(x, y) * PX, Vector2(PX, PX)), Color(C.SLATE, 0.9))
	for g: Dictionary in level.get("gates"):
		var cell: Vector2i = g["cell"]
		draw_rect(Rect2(o + Vector2(cell) * PX, Vector2(PX, PX)), C.STONE_LIGHT if g["closed"] else Color(C.GOLD, 0.6))
	var lit: Array = level.get("checkpoint_lit")
	var cps: Array = level.get("checkpoints")
	for i in cps.size():
		_dot(o, cps[i], C.GOLD if lit[i] else C.SAND_DARK, 1.0)
	var blink := 0.6 + 0.4 * sin(_t * 6.0)
	for c: Node2D in room.get("crystals"):
		if not c.get("collected"):
			_dot(o, c.position, Color(C.CYAN, blink), 1.5)
	var portal: Node2D = room.get("portal")
	if portal != null:
		_dot(o, portal.position, Color(C.ORCHID, blink) if portal.get("is_open") else Color(C.PLUM, 1.0), 1.5)
	var player: Node2D = room.get("player")
	if player != null and player.visible:
		_dot(o, player.position, C.WHITE, 1.5)
	var view_x: float = room.get("view_x")
	var left := (view_x - C.BASE_SIZE.x * 0.5) / C.CELL * PX
	draw_rect(Rect2(o + Vector2(left, -1), Vector2(C.COLS * PX, C.ROWS * PX + 2)), Color(C.WHITE, 0.55), false, 1.0)


## A marker of half-size `r` (in minimap pixels) at world position `p`.
func _dot(o: Vector2, p: Vector2, color: Color, r: float) -> void:
	var m := o + p / C.CELL * PX
	draw_rect(Rect2((m - Vector2(r, r)).round(), Vector2(r, r) * 2.0), color)
