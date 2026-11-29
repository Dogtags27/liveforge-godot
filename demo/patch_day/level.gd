extends Node2D
## A room layout (ASCII, 11 to 33 rows of 20 to 80 characters), its collision, the enemies' path grid,
## and the tile renderer. Room 1 uses LAYOUT (one screen); later rooms pass their own (rooms.gd,
## possibly served by Flagsmith), which may run wider or taller than the screen: room.gd's camera
## scrolls with the hero.
## Legend: # wall · b wall with banner · . floor · ^ spikes · P player · B boss · C crystal · O portal
##         s slime (chaser) · h / v bat patrolling horizontally / vertically · t caster (shoots)
##         W warden (charging boss that bursts bolts) · + heart potion · x timed spikes (up, then down)
##         > / < boost pad: launches the hero right / left (you can't walk against it)
##         D gate, shut at the start · d gate, open at the start · L lever: flips every gate
##         F checkpoint: the hero respawns at the last one touched
##         S sprint potion: a burst of speed (it comes back after a while) · G ghost: drifts through walls

const C := preload("res://demo/patch_day/pd_const.gd")
## Characters a layout may use; markers sit on floor.
const LEGEND := "#b.^PBCOshvtW+x><DdLFSG"
const ENEMY_MARKERS := "shvtWG"
## Timed spikes: up for half the period, down for the other half; neighbours alternate. They rattle
## for WARN_SEC before rising, so a careful player can always read them.
const SPIKE_PERIOD := 2.4
const SPIKE_WARN_SEC := 0.35
## Seconds a gate's bars take to slide (drawing only; collision switches at once).
const GATE_ANIM_SEC := 0.18
## A gate waits to shut while a body is this close to its cell (so nothing gets stuck inside it).
const GATE_CLEAR_PX := 10.0
const CHECKPOINT_PX := 20.0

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

## Size in cells (every row has the same length).
var cols := C.COLS
var rows := C.ROWS
var spawn := Vector2.ZERO
var boss_spawn := Vector2.ZERO
## First crystal (room 1 has exactly one); `crystals` lists them all.
var crystal_pos := Vector2.ZERO
var crystals: Array[Vector2] = []
var portal_pos := Vector2.ZERO
## Enemy spawns in reading order: {"kind": "s" | "h" | "v" | "t" | "W", "pos": Vector2}.
var enemies: Array[Dictionary] = []
var hearts: Array[Vector2] = []
var sprints: Array[Vector2] = []
var walls: Array[Rect2] = []
var hazards: Array[Rect2] = []
## Timed spikes and their phase offsets (seconds).
var timed: Array[Rect2] = []
var timed_phase: Array[float] = []
## Boost pads: cell -> push direction (Vector2.RIGHT or Vector2.LEFT).
var boosts := {}
## Gates: {"cell": Vector2i, "closed": bool, "want": bool, "anim": 0 open .. 1 shut, "shape": CollisionShape2D}.
var gates: Array[Dictionary] = []
var levers: Array[Vector2i] = []
## Every lever shows the same side; each pull flips it.
var levers_flipped := false
var checkpoints: Array[Vector2] = []
var checkpoint_lit: Array[bool] = []
var clock := 0.0
var astar := AStarGrid2D.new()
var _wall := {}
var _banner := {}
var _floor_variant := {}
var _gate_at := {}


## `layout` must already be valid (rooms.gd validates anything that comes from Flagsmith).
func _init(layout: Array = LAYOUT) -> void:
	name = "Level"
	z_index = -10
	cols = (layout[0] as String).length()
	rows = layout.size()
	for y in rows:
		var row: String = layout[y]
		for x in cols:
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
				">":
					boosts[cell] = Vector2.RIGHT
				"<":
					boosts[cell] = Vector2.LEFT
				"D", "d":
					_gate_at[cell] = gates.size()
					var shut := ch == "D"
					gates.append({"cell": cell, "closed": shut, "want": shut, "anim": 1.0 if shut else 0.0, "shape": null})
				"L":
					levers.append(cell)
				"F":
					checkpoints.append(cell_center(cell))
					checkpoint_lit.append(false)
				"S":
					sprints.append(cell_center(cell))
				_:
					if ENEMY_MARKERS.contains(ch):
						enemies.append({"kind": ch, "pos": cell_center(cell)})
			var h := absi(hash(cell)) % 100
			_floor_variant[cell] = C.T_FLOOR_STONES if h < 3 else (C.T_FLOOR_SPECK if h < 28 else C.T_FLOOR)
	_build_wall_rects()
	_build_astar()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Redraw every frame when something animates, and always in a wide room (it draws only what's on screen).
	set_process(cols > C.COLS or rows > C.ROWS or not (timed.is_empty() and boosts.is_empty() and gates.is_empty() and levers.is_empty() and checkpoints.is_empty()))
	add_child(_static_body("Walls", walls))
	if not gates.is_empty():
		var body := _static_body("Gates", [])
		for g in gates:
			var shape := CollisionShape2D.new()
			var rect := RectangleShape2D.new()
			rect.size = Vector2(C.CELL, C.CELL)
			shape.shape = rect
			shape.position = cell_rect(g["cell"]).get_center()
			shape.disabled = not g["closed"]
			body.add_child(shape)
			g["shape"] = shape
		add_child(body)


func _static_body(body_name: String, rects: Array[Rect2]) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.name = body_name
	body.collision_layer = 1
	body.collision_mask = 0
	for r in rects:
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = r.size
		shape.shape = rect
		shape.position = r.get_center()
		body.add_child(shape)
	return body


func _process(delta: float) -> void:
	clock += delta
	for g in gates:
		g["anim"] = move_toward(float(g["anim"]), 1.0 if g["closed"] else 0.0, delta / GATE_ANIM_SEC)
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


## Solid right now: outside the room, a wall, or a shut gate.
func is_wall(cell: Vector2i) -> bool:
	if is_static_wall(cell):
		return true
	var gi: int = _gate_at.get(cell, -1)
	return gi >= 0 and bool(gates[gi]["closed"])


## Outside the room or a wall (gates don't count): what the tile renderer draws as stone.
func is_static_wall(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= cols or cell.y >= rows:
		return true
	return _wall.has(cell)


func cell_rect(cell: Vector2i) -> Rect2:
	return Rect2(cell.x * C.CELL, cell.y * C.CELL, C.CELL, C.CELL)


func cell_center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * C.CELL + C.CELL * 0.5, cell.y * C.CELL + C.CELL * 0.5)


func world_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / C.CELL), floori(p.y / C.CELL))


func bounds() -> Rect2:
	return Rect2(0, 0, cols * C.CELL, rows * C.CELL)


## The boost direction under `p` (Vector2.ZERO when not on a pad).
func boost_at(p: Vector2) -> Vector2:
	return boosts.get(world_to_cell(p), Vector2.ZERO)


## Index of the lever under `p`, or -1.
func lever_at(p: Vector2) -> int:
	return levers.find(world_to_cell(p))


## Index of the checkpoint within reach of `p`, or -1.
func checkpoint_at(p: Vector2) -> int:
	for i in checkpoints.size():
		if p.distance_to(checkpoints[i]) < CHECKPOINT_PX:
			return i
	return -1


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


# --- Gates --------------------------------------------------------------------------------------------

## A lever pull: every gate flips (shut ones open, open ones shut) and every lever swings.
func toggle_gates() -> void:
	levers_flipped = not levers_flipped
	for g in gates:
		g["want"] = not g["want"]


## Applies the wanted gate states. Opening is instant; a gate only shuts once none of `bodies`
## (world positions of the hero and walking enemies) is inside it.
func update_gates(bodies: Array) -> void:
	for g in gates:
		if g["want"] == g["closed"]:
			continue
		if g["want"]:
			var r := cell_rect(g["cell"]).grow(GATE_CLEAR_PX)
			var blocked := false
			for p: Vector2 in bodies:
				if r.has_point(p):
					blocked = true
					break
			if blocked:
				continue
		_set_gate(g, g["want"])


## What the gates and levers look like now, for a checkpoint to restore after a death.
func gate_state() -> Dictionary:
	var want: Array[bool] = []
	for g in gates:
		want.append(bool(g["want"]))
	return {"want": want, "flipped": levers_flipped}


func restore_gates(state: Dictionary) -> void:
	var want: Array = state.get("want", [])
	if want.size() != gates.size():
		return
	levers_flipped = bool(state.get("flipped", false))
	for i in gates.size():
		gates[i]["want"] = bool(want[i])


func _set_gate(g: Dictionary, shut: bool) -> void:
	g["closed"] = shut
	astar.set_point_solid(g["cell"], shut)
	var shape: CollisionShape2D = g["shape"]
	if shape != null:
		shape.set_deferred("disabled", not shut)


# --- Build --------------------------------------------------------------------------------------------

func _build_wall_rects() -> void:
	for y in rows:
		var x := 0
		while x < cols:
			if not _wall.has(Vector2i(x, y)):
				x += 1
				continue
			var start := x
			while x < cols and _wall.has(Vector2i(x, y)):
				x += 1
			walls.append(Rect2(start * C.CELL, y * C.CELL, (x - start) * C.CELL, C.CELL))


func _build_astar() -> void:
	astar.region = Rect2i(0, 0, cols, rows)
	astar.cell_size = Vector2(C.CELL, C.CELL)
	astar.offset = Vector2(C.CELL * 0.5, C.CELL * 0.5)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	for cell: Vector2i in _wall:
		astar.set_point_solid(cell, true)
	for g in gates:
		if g["closed"]:
			astar.set_point_solid(g["cell"], true)


# --- Render ---------------------------------------------------------------------------------------------

## The cells on screen (plus one around): Rect2i(first column, first row, columns, rows). All of
## them in a one-screen room.
func _visible_cells() -> Rect2i:
	if (cols <= C.COLS and rows <= C.ROWS) or not is_inside_tree():
		return Rect2i(0, 0, cols, rows)
	var view := get_canvas_transform().affine_inverse() * get_viewport_rect()
	var x0 := maxi(0, floori(view.position.x / C.CELL) - 1)
	var y0 := maxi(0, floori(view.position.y / C.CELL) - 1)
	var x1 := mini(cols, ceili(view.end.x / C.CELL) + 1)
	var y1 := mini(rows, ceili(view.end.y / C.CELL) + 1)
	return Rect2i(x0, y0, maxi(0, x1 - x0), maxi(0, y1 - y0))


func _draw() -> void:
	var tex := C.TILES
	var span := _visible_cells()
	# Floor, spikes and soft wall shadows (light comes from the top-left).
	for y in range(span.position.y, span.end.y):
		for x in range(span.position.x, span.end.x):
			var cell := Vector2i(x, y)
			if _wall.has(cell):
				continue
			var r := cell_rect(cell)
			draw_texture_rect_region(tex, r, C.tile_region(_floor_variant[cell]))
			if is_static_wall(cell + Vector2i(0, -1)):
				draw_rect(Rect2(r.position, Vector2(C.CELL, 6)), Color(C.INK, 0.22))
			if is_static_wall(cell + Vector2i(-1, 0)):
				draw_rect(Rect2(r.position, Vector2(4, C.CELL)), Color(C.INK, 0.14))
	for h in hazards:
		draw_texture_rect_region(tex, h, C.tile_region(C.T_SPIKES))
	for i in timed.size():
		_draw_timed(timed[i], spike_state(i))
	for cell: Vector2i in boosts:
		_draw_boost(cell_rect(cell), boosts[cell])
	for cell in levers:
		_draw_lever(cell_rect(cell))
	for i in checkpoints.size():
		_draw_checkpoint(checkpoints[i], checkpoint_lit[i])
	# Walls: a brick face where the wall meets floor to the south, otherwise the wall top with a stone rim.
	for y in range(span.position.y, span.end.y):
		for x in range(span.position.x, span.end.x):
			var cell := Vector2i(x, y)
			if not _wall.has(cell):
				continue
			var r := cell_rect(cell)
			var south_open := not is_static_wall(cell + Vector2i(0, 1))
			if south_open:
				var t := C.T_BANNER if _banner.has(cell) else C.T_BRICK
				draw_texture_rect_region(tex, r, C.tile_region(t))
				draw_rect(Rect2(r.position.x, r.end.y - 2, C.CELL, 2), Color(C.INK, 0.55))
				if not is_static_wall(cell + Vector2i(0, -1)):
					_rim(Rect2(r.position.x, r.position.y, C.CELL, 4))
			else:
				draw_rect(r, C.BROWN)
				_top_edges(cell, r)
	# Lip where a wall top meets its brick face.
	for y in range(span.position.y, span.end.y):
		for x in range(span.position.x, span.end.x):
			var cell := Vector2i(x, y)
			if _wall.has(cell) and not is_static_wall(cell + Vector2i(0, 1)) and is_static_wall(cell + Vector2i(0, -1)):
				var r := cell_rect(cell)
				draw_rect(Rect2(r.position.x, r.position.y, C.CELL, 4), C.STONE_LIGHT)
				draw_rect(Rect2(r.position.x, r.position.y + 4, C.CELL, 2), C.SLATE)
	for g in gates:
		_draw_gate(cell_rect(g["cell"]), float(g["anim"]))


func _top_edges(cell: Vector2i, r: Rect2) -> void:
	if not is_static_wall(cell + Vector2i(-1, 0)):
		draw_rect(Rect2(r.position.x, r.position.y, 2, C.CELL), C.INK)
		draw_rect(Rect2(r.position.x + 2, r.position.y, 3, C.CELL), C.STONE_LIGHT)
	if not is_static_wall(cell + Vector2i(1, 0)):
		draw_rect(Rect2(r.end.x - 2, r.position.y, 2, C.CELL), C.INK)
		draw_rect(Rect2(r.end.x - 5, r.position.y, 3, C.CELL), C.STONE)
	if not is_static_wall(cell + Vector2i(0, -1)):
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


## A boost pad: a dark rail with gold chevrons sliding the way it pushes. Pads in a row read as a lane.
func _draw_boost(r: Rect2, dir: Vector2) -> void:
	draw_rect(Rect2(r.position + Vector2(0, 6), Vector2(C.CELL, C.CELL - 12)), Color(C.NAVY, 0.72))
	draw_rect(Rect2(r.position + Vector2(0, 6), Vector2(C.CELL, 2)), Color(C.GOLD, 0.35))
	draw_rect(Rect2(r.position + Vector2(0, C.CELL - 8), Vector2(C.CELL, 2)), Color(C.GOLD, 0.35))
	var phase := fposmod(clock * 2.2 + r.position.x / C.CELL * 0.25 * dir.x, 1.0)
	var mid := r.position.y + C.CELL * 0.5
	for k in 2:
		var t := fposmod(phase + k * 0.5, 1.0)
		var x := r.position.x + 4.0 + t * 24.0 if dir.x > 0.0 else r.end.x - 4.0 - t * 24.0
		var a := sin(t * PI)
		var tip := x + 4.0 * dir.x
		var tail := x - 3.0 * dir.x
		draw_polyline(PackedVector2Array([Vector2(tail, mid - 6), Vector2(tip, mid), Vector2(tail, mid + 6)]), Color(C.GOLD, 0.25 + 0.75 * a), 2.5)


## A gate: iron bars that drop from a housing on top. `shut` 0 = open (bars up), 1 = closed.
func _draw_gate(r: Rect2, shut: float) -> void:
	var len := shut * (C.CELL - 4.0)
	if shut > 0.02:
		draw_rect(Rect2(r.position + Vector2(2, 4), Vector2(C.CELL - 4, len)), Color(C.INK, 0.45 * shut))
		for i in 4:
			var bx := r.position.x + 5.0 + i * 7.0
			draw_rect(Rect2(bx - 1, r.position.y + 3, 5, len + 1), C.INK)
			draw_rect(Rect2(bx, r.position.y + 3, 3, len), C.STONE_LIGHT)
			draw_rect(Rect2(bx, r.position.y + 3, 1, len), C.WHITE)
		if shut > 0.4:
			var cy := r.position.y + 4.0 + len - 7.0
			draw_rect(Rect2(r.position.x + 3, cy - 1, C.CELL - 6, 5), C.INK)
			draw_rect(Rect2(r.position.x + 4, cy, C.CELL - 8, 3), C.STONE)
	# Housing with gold studs: these gates answer to levers.
	draw_rect(Rect2(r.position, Vector2(C.CELL, 5)), C.INK)
	draw_rect(Rect2(r.position + Vector2(1, 1), Vector2(C.CELL - 2, 3)), C.SLATE)
	draw_rect(Rect2(r.position + Vector2(3, 1), Vector2(3, 3)), C.GOLD)
	draw_rect(Rect2(r.position + Vector2(C.CELL - 6, 1), Vector2(3, 3)), C.GOLD)
	if shut <= 0.02:
		draw_rect(Rect2(r.position + Vector2(2, C.CELL - 4), Vector2(C.CELL - 4, 2)), Color(C.INK, 0.4))


## A lever on a stone plate. Its handle swings with every pull; the knob turns from gold to cyan.
func _draw_lever(r: Rect2) -> void:
	var c := r.get_center()
	var glow := 0.5 + 0.5 * sin(clock * 4.0)
	draw_circle(c + Vector2(0, 2), 13.0 + glow * 2.0, Color(C.GOLD, 0.06 + 0.06 * glow))
	draw_rect(Rect2(c + Vector2(-10, 3), Vector2(20, 8)), C.INK)
	draw_rect(Rect2(c + Vector2(-9, 4), Vector2(18, 6)), C.STONE)
	draw_rect(Rect2(c + Vector2(-9, 4), Vector2(18, 2)), C.STONE_LIGHT)
	var tip := c + Vector2(0, 5) + Vector2.from_angle(-PI / 2.0 + (0.7 if levers_flipped else -0.7)) * 15.0
	draw_line(c + Vector2(0, 5), tip, C.INK, 4.0)
	draw_line(c + Vector2(0, 5), tip, C.SAND_LIGHT, 2.0)
	draw_circle(tip, 4.5, C.INK)
	draw_circle(tip, 3.5, C.CYAN if levers_flipped else C.GOLD)


## A checkpoint banner: grey until touched, then a gold flag that flutters.
func _draw_checkpoint(c: Vector2, lit: bool) -> void:
	draw_set_transform(c + Vector2(0, 10), 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, 9.0, Color(C.INK, 0.35))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if lit:
		var pulse := 0.5 + 0.5 * sin(clock * 3.0)
		draw_circle(c + Vector2(4, -12), 14.0 + pulse * 2.0, Color(C.GOLD, 0.1 + 0.06 * pulse))
	draw_rect(Rect2(c + Vector2(-2, -20), Vector2(4, 31)), C.INK)
	draw_rect(Rect2(c + Vector2(-1, -19), Vector2(2, 29)), C.STONE_LIGHT)
	var wave := sin(clock * 6.0) * 2.0 if lit else 0.0
	var flag := PackedVector2Array([c + Vector2(1, -19), c + Vector2(15, -15 + wave), c + Vector2(1, -9)])
	draw_colored_polygon(flag, C.GOLD if lit else C.SLATE)
	draw_polyline(flag + PackedVector2Array([flag[0]]), C.INK, 1.0)
