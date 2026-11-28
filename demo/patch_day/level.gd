extends Node2D
## A room layout (ASCII, 20 x 11), its collision, the enemies' path grid, and the tile renderer.
## Room 1 uses LAYOUT; later rooms pass their own (rooms.gd, possibly served by Flagsmith).
## Legend: # wall · b wall with banner · . floor · ^ spikes · P player · B boss · C crystal · O portal
##         s slime (chaser) · h / v bat patrolling horizontally / vertically · t caster (shoots)
##         W warden (charging boss that bursts bolts) · + heart potion · x timed spikes (up, then down)

const C := preload("res://demo/patch_day/pd_const.gd")
## Characters a layout may use; markers sit on floor.
const LEGEND := "#b.^PBCOshvtW+x"
const ENEMY_MARKERS := "shvtW"
## Timed spikes: up for half the period, down for the other half; neighbours alternate. They rattle
## for WARN_SEC before rising, so a careful player can always read them.
const SPIKE_PERIOD := 2.4
const SPIKE_WARN_SEC := 0.35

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
## First crystal (room 1 has exactly one); `crystals` lists them all.
var crystal_pos := Vector2.ZERO
var crystals: Array[Vector2] = []
var portal_pos := Vector2.ZERO
## Enemy spawns in reading order: {"kind": "s" | "h" | "v" | "t" | "W", "pos": Vector2}.
var enemies: Array[Dictionary] = []
var hearts: Array[Vector2] = []
var walls: Array[Rect2] = []
var hazards: Array[Rect2] = []
## Timed spikes and their phase offsets (seconds).
var timed: Array[Rect2] = []
var timed_phase: Array[float] = []
var clock := 0.0
var astar := AStarGrid2D.new()
var _wall := {}
var _banner := {}
var _floor_variant := {}


## `layout` must already be valid (rooms.gd validates anything that comes from Flagsmith).
func _init(layout: Array = LAYOUT) -> void:
	name = "Level"
	z_index = -10
	for y in C.ROWS:
		var row: String = layout[y]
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
				"x":
					timed.append(cell_rect(cell))
					timed_phase.append(SPIKE_PERIOD * 0.5 if (x + y) % 2 else 0.0)
				"P":
					spawn = cell_center(cell)
				"B":
					boss_spawn = cell_center(cell)
				"C":
					if crystals.is_empty():
						crystal_pos = cell_center(cell)
					crystals.append(cell_center(cell))
				"O":
					portal_pos = cell_center(cell)
				"+":
					hearts.append(cell_center(cell))
				_:
					if ENEMY_MARKERS.contains(ch):
						enemies.append({"kind": ch, "pos": cell_center(cell)})
			var h := absi(hash(cell)) % 100
			_floor_variant[cell] = C.T_FLOOR_STONES if h < 3 else (C.T_FLOOR_SPECK if h < 28 else C.T_FLOOR)
	_build_wall_rects()
	_build_astar()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(not timed.is_empty())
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


func _process(delta: float) -> void:
	clock += delta
	queue_redraw()


# --- Queries ----------------------------------------------------------------------------------------

## 0 = down, 1 = rattling (about to rise), 2 = up (hurts).
func spike_state(i: int) -> int:
	var p := fposmod(clock + timed_phase[i], SPIKE_PERIOD)
	if p < SPIKE_PERIOD * 0.5:
		return 2
	return 1 if p > SPIKE_PERIOD - SPIKE_WARN_SEC else 0


## The centre of a raised timed spike under `p`, or null.
func raised_spike_at(p: Vector2) -> Variant:
	for i in timed.size():
		if spike_state(i) == 2 and timed[i].grow(-6.0).has_point(p):
			return timed[i].get_center()
	return null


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


## Next point on the grid path from `from_pos` toward `to_pos` (to_pos itself when there's no path).
func next_waypoint(from_pos: Vector2, to_pos: Vector2) -> Vector2:
	var from := world_to_cell(from_pos)
	var to := world_to_cell(to_pos)
	if not astar.is_in_boundsv(from) or not astar.is_in_boundsv(to) or astar.is_point_solid(to):
		return to_pos
	var path := astar.get_point_path(from, to, true)
	return path[1] if path.size() >= 2 else to_pos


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
	for i in timed.size():
		_draw_timed(timed[i], spike_state(i))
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


## A timed spike: holes when down, little shaking tips when about to rise, the spike tile when up.
func _draw_timed(r: Rect2, state: int) -> void:
	if state == 2:
		draw_texture_rect_region(C.TILES, r, C.tile_region(C.T_SPIKES))
		return
	var shake := sin(clock * 60.0) * 1.0 if state == 1 else 0.0
	for hx in 2:
		for hy in 2:
			var c := r.position + Vector2(9 + hx * 14, 9 + hy * 14)
			draw_rect(Rect2(c - Vector2(3, 2), Vector2(6, 4)), Color(C.INK, 0.55))
			if state == 1:
				draw_colored_polygon(PackedVector2Array([c + Vector2(-2 + shake, 0), c + Vector2(shake, -5), c + Vector2(2 + shake, 0)]), C.STONE_LIGHT)
