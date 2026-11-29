extends Control
## Minimap for rooms bigger than the screen, 2 px per cell: floor, walls, gates (shut or open), crystals
## still to collect, the portal (bright once open), checkpoints, the hero, and a frame around what the
## camera shows. Wide rooms put it on the bottom wall row (bottom-left); tall rooms on the right edge.
## In a dark room it only fills in the cells the torch has lit (room.explored), plus the crystals and
## the portal. Collapse rooms grey out what has already crumbled. room.gd adds it to the HUD.

const C := preload("res://demo/patch_day/pd_const.gd")
const PX := 2.0
const PAD := 3.0

## room.gd instance (reads level, player, crystals, portal, view_x/view_y, kind, explored, collapse_x).
var room: Node2D

var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var level: Node2D = room.get("level")
	var cols: int = level.get("cols")
	var rows: int = level.get("rows")
	size = Vector2(cols * PX + PAD * 2.0, rows * PX + PAD * 2.0)
	if rows > C.ROWS:
		position = Vector2(C.BASE_SIZE.x - size.x - 8, 38)
	else:
		position = Vector2(8, C.BASE_SIZE.y - size.y - 6)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var level: Node2D = room.get("level")
	if level == null:
		return
	var cols: int = level.get("cols")
	var rows: int = level.get("rows")
	var dark: bool = room.get("kind") == "dark"
	var explored: Dictionary = room.get("explored")
	draw_rect(Rect2(Vector2.ZERO, size), Color(C.INK, 0.88))
	draw_rect(Rect2(Vector2.ZERO, size), Color(C.STONE_LIGHT, 0.5), false, 1.0)
	var o := Vector2(PAD, PAD)
	for y in rows:
		for x in cols:
			var cell := Vector2i(x, y)
			if dark and not explored.has(cell):
				continue
			if not level.call("is_static_wall", cell):
				draw_rect(Rect2(o + Vector2(x, y) * PX, Vector2(PX, PX)), Color(C.SLATE, 0.9))
	if room.get("kind") == "collapse":
		var gone: float = room.get("collapse_x")
		if gone > 0.0:
			draw_rect(Rect2(o, Vector2(gone / C.CELL * PX, rows * PX)), Color(0.03, 0.02, 0.05, 0.85))
	for g: Dictionary in level.get("gates"):
		var cell: Vector2i = g["cell"]
		if dark and not explored.has(cell):
			continue
		draw_rect(Rect2(o + Vector2(cell) * PX, Vector2(PX, PX)), C.STONE_LIGHT if g["closed"] else Color(C.GOLD, 0.6))
	var lit: Array = level.get("checkpoint_lit")
	var cps: Array = level.get("checkpoints")
	for i in cps.size():
		if dark and not explored.has(level.call("world_to_cell", cps[i])):
			continue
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
	var view_y: float = room.get("view_y")
	var left := (view_x - C.BASE_SIZE.x * 0.5) / C.CELL * PX
	var top := (view_y - C.BASE_SIZE.y * 0.5) / C.CELL * PX
	var frame := Rect2(o + Vector2(left, top), Vector2(C.BASE_SIZE) / C.CELL * PX)
	draw_rect(frame.intersection(Rect2(Vector2(1, 1), size - Vector2(2, 2))), Color(C.WHITE, 0.55), false, 1.0)


## A marker of half-size `r` (in minimap pixels) at world position `p`.
func _dot(o: Vector2, p: Vector2, color: Color, r: float) -> void:
	var m := o + p / C.CELL * PX
	draw_rect(Rect2((m - Vector2(r, r)).round(), Vector2(r, r) * 2.0), color)
