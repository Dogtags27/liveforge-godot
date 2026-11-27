extends RefCounted
## Coarse path planner for the bot: an AStarGrid2D over 16 px cells built once from the walls and
## spikes visible on screen. Cells near walls cost a little more (paths keep off the walls) and cells
## near the boss cost a lot more (paths swing around it). Plans in well under a millisecond.

const CELL := 16.0
const WALL_MARGIN := 7.0
const NEAR_WALL_COST := 1.8
const BOSS_COST := 7.0

var grid := AStarGrid2D.new()
var built := false
var size := Vector2i.ZERO

var _base := {}
var _boosted: Array[Vector2i] = []


func build(bounds: Rect2, walls: Array, hazards: Array) -> void:
	size = Vector2i(ceili(bounds.size.x / CELL), ceili(bounds.size.y / CELL))
	grid.region = Rect2i(Vector2i.ZERO, size)
	grid.cell_size = Vector2(CELL, CELL)
	grid.offset = Vector2(CELL, CELL) * 0.5
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			var r := Rect2(x * CELL, y * CELL, CELL, CELL)
			var solid := false
			var near := false
			for w: Rect2 in walls:
				if r.grow(-1.0).intersects(w):
					solid = true
					break
				if r.grow(WALL_MARGIN).intersects(w):
					near = true
			if not solid:
				for h: Rect2 in hazards:
					if r.grow(-1.0).intersects(h):
						solid = true
						break
					if r.grow(4.0).intersects(h):
						near = true
			if solid:
				grid.set_point_solid(cell, true)
			elif near:
				grid.set_point_weight_scale(cell, NEAR_WALL_COST)
				_base[cell] = NEAR_WALL_COST
	built = true


func to_cell(p: Vector2) -> Vector2i:
	return Vector2i(clampi(floori(p.x / CELL), 0, size.x - 1), clampi(floori(p.y / CELL), 0, size.y - 1))


## Path from `from` to `to` (world px), avoiding the area within `threat_radius` of `threat`.
## The last point is `to` itself. Empty if unreachable.
func find_path(from: Vector2, to: Vector2, threat: Vector2, threat_radius: float) -> PackedVector2Array:
	for cell in _boosted:
		grid.set_point_weight_scale(cell, float(_base.get(cell, 1.0)))
	_boosted.clear()
	var tc := to_cell(threat)
	var reach := ceili(threat_radius / CELL)
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var cell := tc + Vector2i(dx, dy)
			if not grid.is_in_boundsv(cell) or grid.is_point_solid(cell):
				continue
			var d := (Vector2(cell) * CELL + grid.offset).distance_to(threat)
			if d < threat_radius:
				grid.set_point_weight_scale(cell, float(_base.get(cell, 1.0)) + BOSS_COST * (1.0 - d / threat_radius))
				_boosted.append(cell)
	var a := _free_near(to_cell(from))
	var b := _free_near(to_cell(to))
	if a.x < 0 or b.x < 0:
		return PackedVector2Array()
	var path := grid.get_point_path(a, b, true)
	if path.size() > 0:
		path[path.size() - 1] = to
	return path


## A random walkable cell centre (for exploring), drawn from `rng`.
func random_free_point(rng: RandomNumberGenerator) -> Vector2:
	for attempt in 64:
		var cell := Vector2i(rng.randi_range(0, size.x - 1), rng.randi_range(0, size.y - 1))
		if not grid.is_point_solid(cell):
			return Vector2(cell) * CELL + grid.offset
	return Vector2(size) * CELL * 0.5


## Remaining distance along `path` from `from`.
static func remaining(from: Vector2, path: PackedVector2Array) -> float:
	if path.is_empty():
		return INF
	var total := from.distance_to(path[0])
	for i in range(1, path.size()):
		total += path[i - 1].distance_to(path[i])
	return total


func _free_near(cell: Vector2i) -> Vector2i:
	if not grid.is_point_solid(cell):
		return cell
	for r in range(1, 4):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := cell + Vector2i(dx, dy)
				if grid.is_in_boundsv(c) and not grid.is_point_solid(c):
					return c
	return Vector2i(-1, -1)
