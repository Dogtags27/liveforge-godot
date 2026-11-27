extends Node2D
## Room 1 layout (ASCII), its collision, the boss's path grid, and the tile renderer.
## Legend: # wall · b wall with banner · . floor · ^ spikes · P player · B boss · C crystal · O portal

const C := preload("res://demo/patch_day/pd_const.gd")

const LAYOUT := [
	"##b####b####b####b##",
	"#........^.........#",
	"#..##..........##..#",
	"#..##..######..##..#",
	"#......#.C..#......#",
	"#P.....#....#..B..O#",
	"#......#....#......#",
	"#..##..###.##..##..#",
	"#..##.......^..##..#",
	"#........^.........#",
	"####################",
]

var spawn := Vector2.ZERO
var boss_spawn := Vector2.ZERO
var crystal_pos := Vector2.ZERO
var portal_pos := Vector2.ZERO
var walls: Array[Rect2] = []
var hazards: Array[Rect2] = []
var astar := AStarGrid2D.new()
var _wall := {}
var _banner := {}
var _floor_variant := {}


func _init() -> void:
	name = "Level"
	z_index = -10
	for y in C.ROWS:
		var row: String = LAYOUT[y]
		for x in C.COLS:
			var ch := row[x]
			var cell := Vector2i(x, y)
			match ch:
				"#", "b":
					_wall[cell] = true
					if ch == "b":
						_banner[cell] = true
				"^":
					hazards.append(cell_rect(cell))
				"P":
					spawn = cell_center(cell)
				"B":
					boss_spawn = cell_center(cell)
				"C":
					crystal_pos = cell_center(cell)
				"O":
					portal_pos = cell_center(cell)
			var h := absi(hash(cell)) % 100
			_floor_variant[cell] = C.T_FLOOR_STONES if h < 3 else (C.T_FLOOR_SPECK if h < 28 else C.T_FLOOR)
	_build_wall_rects()
	_build_astar()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var body := StaticBody2D.new()
	body.name = "Walls"
	body.collision_layer = 1
	body.collision_mask = 0
	for r in walls:
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = r.size
		shape.shape = rect
		shape.position = r.get_center()
		body.add_child(shape)
	add_child(body)


# --- Queries ----------------------------------------------------------------------------------------

func is_wall(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= C.COLS or cell.y >= C.ROWS:
		return true
	return _wall.has(cell)


func cell_rect(cell: Vector2i) -> Rect2:
	return Rect2(cell.x * C.CELL, cell.y * C.CELL, C.CELL, C.CELL)


func cell_center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * C.CELL + C.CELL * 0.5, cell.y * C.CELL + C.CELL * 0.5)


func world_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / C.CELL), floori(p.y / C.CELL))


func bounds() -> Rect2:
	return Rect2(0, 0, C.COLS * C.CELL, C.ROWS * C.CELL)


## True if a circle of `radius` can travel from a to b without touching a wall (sampled).
func segment_clear(a: Vector2, b: Vector2, radius: float) -> bool:
	var dist := a.distance_to(b)
	var steps := maxi(1, ceili(dist / 8.0))
	for i in steps + 1:
		var p := a.lerp(b, float(i) / steps)
		for off: Vector2 in [Vector2(-radius, -radius), Vector2(radius, -radius), Vector2(-radius, radius), Vector2(radius, radius)]:
			if is_wall(world_to_cell(p + off)):
				return false
	return true


# --- Build --------------------------------------------------------------------------------------------

func _build_wall_rects() -> void:
	for y in C.ROWS:
		var x := 0
		while x < C.COLS:
			if not _wall.has(Vector2i(x, y)):
				x += 1
				continue
			var start := x
			while x < C.COLS and _wall.has(Vector2i(x, y)):
				x += 1
			walls.append(Rect2(start * C.CELL, y * C.CELL, (x - start) * C.CELL, C.CELL))


func _build_astar() -> void:
	astar.region = Rect2i(0, 0, C.COLS, C.ROWS)
	astar.cell_size = Vector2(C.CELL, C.CELL)
	astar.offset = Vector2(C.CELL * 0.5, C.CELL * 0.5)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	for cell: Vector2i in _wall:
		astar.set_point_solid(cell, true)


# --- Render ---------------------------------------------------------------------------------------------

func _draw() -> void:
	var tex := C.TILES
	# Floor, spikes and soft wall shadows (light comes from the top-left).
	for y in C.ROWS:
		for x in C.COLS:
			var cell := Vector2i(x, y)
			if _wall.has(cell):
				continue
			var r := cell_rect(cell)
			draw_texture_rect_region(tex, r, C.tile_region(_floor_variant[cell]))
			if is_wall(cell + Vector2i(0, -1)):
				draw_rect(Rect2(r.position, Vector2(C.CELL, 6)), Color(C.INK, 0.22))
			if is_wall(cell + Vector2i(-1, 0)):
				draw_rect(Rect2(r.position, Vector2(4, C.CELL)), Color(C.INK, 0.14))
	for h in hazards:
		draw_texture_rect_region(tex, h, C.tile_region(C.T_SPIKES))
	# Walls: a brick face where the wall meets floor to the south, otherwise the wall top with a stone rim.
	for y in C.ROWS:
		for x in C.COLS:
			var cell := Vector2i(x, y)
			if not _wall.has(cell):
				continue
			var r := cell_rect(cell)
			var south_open := not is_wall(cell + Vector2i(0, 1))
			if south_open:
				var t := C.T_BANNER if _banner.has(cell) else C.T_BRICK
				draw_texture_rect_region(tex, r, C.tile_region(t))
				draw_rect(Rect2(r.position.x, r.end.y - 2, C.CELL, 2), Color(C.INK, 0.55))
				if not is_wall(cell + Vector2i(0, -1)):
					_rim(Rect2(r.position.x, r.position.y, C.CELL, 4))
			else:
				draw_rect(r, C.BROWN)
				_top_edges(cell, r)
	# Lip where a wall top meets its brick face.
	for y in C.ROWS:
		for x in C.COLS:
			var cell := Vector2i(x, y)
			if _wall.has(cell) and not is_wall(cell + Vector2i(0, 1)) and is_wall(cell + Vector2i(0, -1)):
				var r := cell_rect(cell)
				draw_rect(Rect2(r.position.x, r.position.y, C.CELL, 4), C.STONE_LIGHT)
				draw_rect(Rect2(r.position.x, r.position.y + 4, C.CELL, 2), C.SLATE)


func _top_edges(cell: Vector2i, r: Rect2) -> void:
	if not is_wall(cell + Vector2i(-1, 0)):
		draw_rect(Rect2(r.position.x, r.position.y, 2, C.CELL), C.INK)
		draw_rect(Rect2(r.position.x + 2, r.position.y, 3, C.CELL), C.STONE_LIGHT)
	if not is_wall(cell + Vector2i(1, 0)):
		draw_rect(Rect2(r.end.x - 2, r.position.y, 2, C.CELL), C.INK)
		draw_rect(Rect2(r.end.x - 5, r.position.y, 3, C.CELL), C.STONE)
	if not is_wall(cell + Vector2i(0, -1)):
		_rim(Rect2(r.position.x, r.position.y, C.CELL, 5))


func _rim(r: Rect2) -> void:
	draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 2), C.INK)
	draw_rect(Rect2(r.position.x, r.position.y + 2, r.size.x, r.size.y - 2), C.STONE_LIGHT)
