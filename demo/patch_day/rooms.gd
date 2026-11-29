extends RefCounted
## The rooms after room 1, and the pure rules for how Flagsmith content shapes them.
## Everything here is a static function of flag values, so it is unit-tested without a server.
##
## Flagsmith features (seeded by stack/bootstrap):
##   new_rooms     bool  staged rollout: off by default, on for the `new_rooms_rollout` segment (50% of
##                       identities) and the `testers` segment (cohort dev / preview)
##   room_order    JSON  ["hall", "gallery", "keep", "spire", "dark", "collapse"]: reorder, or drop a
##                       room as a kill switch
##   room_layouts  JSON  {"hall": [11 to 33 rows of 20 to 80 characters]}: replace a map live;
##                       invalid layouts are ignored. Bigger than one screen scrolls (the camera
##                       follows the hero).
##   room_tuning   JSON  {"gallery": {"fire_interval": 1.6}}: enemy speeds and fire rates, applied live
##   difficulty    str   "normal" | "hard"; the `veterans` segment (trait runs_completed >= 1) gets hard
##   heart_pickups bool  heart potions on or off

const C := preload("res://demo/patch_day/pd_const.gd")
const Level := preload("res://demo/patch_day/level.gd")

const DEFAULT_ORDER := ["hall", "gallery", "keep", "spire", "dark", "collapse"]
const MAX_ROOMS := 6
const MAX_CRYSTALS := 10
const MAX_ENEMIES := 40

const ROOMS := {
	# Three chambers, three screens wide. Lanes of bats, a boost tube through timed spikes with a crystal
	# on the return lane, then a gatehouse: the lever opens the portal and seals the way you came.
	"hall": {
		"title": "Bat Lanes",
		"hint": "Time the bats, ride the boost pads, pull the lever",
		"par": 55.0,
		"layout": [
			"##b####b####b####b####b####b####b####b####b####b####b####b##",
			"#P.........x..........<<<<<<<<C<<<<<<...#L......h......#...#",
			"#####.####.####.#####.###############.v.#.######.#######...#",
			"#h..........h.......#.h.................#..........x...D...#",
			"####.####.####.####.#####.####.####.#...#.##..##..##...#...#",
			"#.......x.........h.#.........x....h....#.....s........#.O.#",
			"#####.####.####.#####.####.####.####.#..#.##..##..##...#...#",
			"#.C.x......h.....x..#..x.....x.......x...dF........x...D...#",
			"#.##.######.######..#################...#.######.#######...#",
			"#C........s....+...F..>>>>x>>>>>x>>>>...#.C.x....h...+.#...#",
			"##b####b####b####b####b####b####b####b####b####b####b####b##",
		],
	},
	# A pillar hall of casters, a boost gallery they watch through the gaps, then the vault: its lever
	# opens the portal and drops shutters in front of the casters.
	"gallery": {
		"title": "The Gallery",
		"hint": "Casters fire when they see you: use pillars, pads and shutters",
		"par": 60.0,
		"layout": [
			"##b####b####b####b####b####b####b####b####b####b####b####b##",
			"#t........C........t#..t.....t.....t....#.....t....t...#...#",
			"#.......xxx.........#.##.###.###.###.##.#.....d....d...#...#",
			"#..##....##....##...#...................#..##....##....#...#",
			"#..##....##....##...#.#####.#####.#####.#..............#.C.#",
			"#P........s........F.>>>>>>>>>>>>>>>>>>..F....s..L.....D.O.#",
			"#..##....##....##...#.#####.#####.#####.#..............#...#",
			"#..##....##....##.......................#..##....##....#...#",
			"#.........+.........#.##.###.###.###.##.#.....d....d...#...#",
			"#t........C........t#..t..C..t..C..t....#..+..t....t...#...#",
			"##b####b####b####b####b####b####b####b####b####b####b####b##",
		],
	},
	# A lever opens the Warden's hall; another opens the way out (and shuts him in behind you); the
	# last chamber is a gauntlet of spike columns under two casters.
	"keep": {
		"title": "Warden's Keep",
		"hint": "Gates can trap the Warden. Make him slam, then dodge the ring",
		"par": 65.0,
		"layout": [
			"##b####b####b####b####b####b####b####b####b####b####b####b##",
			"#C......x.....x...L.#.>>>>>>>>>>>>>>>>..#...x..x..x..xt#...#",
			"#.###.#####.#####.#.#...................#...x..x..x..x.#.C.#",
			"#.#.....s.........#.#C..#....#....#...x.#...x..x..x..x.#...#",
			"#.#.##.##.##.##.#.#.#...................#...x..x..x..x.#...#",
			"#P......x....x......DF.......W..........dF..x..x..x..x.D.O.#",
			"#.#.##.##.##.##.#.#.#...................#...x..x..x..x.#...#",
			"#.#.........s.....#v#.x.#....#....#....C#...x..x..x..x.#...#",
			"#.###.#####.#####.#.#...................#...x..x..x..x.#...#",
			"#+......x.....x.....#..<<<<<<<<<<<<<<<+L#...x..x.Lx..xt#...#",
			"##b####b####b####b####b####b####b####b####b####b####b####b##",
		],
	},
	# The new, much harder rooms. Each tries a different kind of map ("kind"), and carries its own
	# tougher numbers ("tuning", under room_tuning from Flagsmith, which still wins).
	# A tower, eight floors high: the camera climbs with the hero. Gaps alternate sides, so every floor
	# is crossed end to end: bats, a spike carpet, a caster crossfire, a lever gate and ghosts.
	"spire": {
		"title": "The Spire",
		"hint": "Climb eight floors to the portal at the top",
		"par": 75.0,
		"kind": "tall",
		"tuning": {"bat_speed": 150, "slime_speed": 74, "fire_interval": 1.7, "bolt_speed": 185, "ghost_speed": 56},
		"layout": [
			"##b####b####b####b##",
			"#C.......O........C#",
			"#.######...######..#",
			"#.t..x.......x..t..#",
			"##################.#",
			"#..#....#..t.#.....#",
			"#.s......G.......s.#",
			"#..#....#....#....+#",
			"#.##################",
			"#.v...v...v...v....#",
			"#..x...x...x...x...#",
			"#C.................#",
			"##################.#",
			"#L.....x.....x....D#",
			"#...G.......G......#",
			"#d.......F.........#",
			"#.##################",
			"#.<<<<<<<<<<<<<<<..#",
			"#.^^^^^^^^^^^^^^^C.#",
			"#S....h......h.....#",
			"##################.#",
			"#....t........t....#",
			"#..##..##..##..##..#",
			"#.F..............C.#",
			"#.##################",
			"#.x.x.x.x.x.x.x.x..#",
			"#..x.x.x.x.x.x.x.x.#",
			"#.x.x.x.x.x.x.x.xG.#",
			"##################.#",
			"#....v.......v.....#",
			"#..................#",
			"#P......S..........#",
			"####################",
		],
	},
	# A maze in the dark: only a small circle around the hero is lit, slimes hunt through the corridors
	# and ghosts come straight through the walls. The minimap only fills in where you have been.
	"dark": {
		"title": "The Blackout",
		"hint": "Find five crystals in the dark",
		"par": 80.0,
		"kind": "dark",
		"tuning": {"slime_speed": 80, "ghost_speed": 50, "vision_px": 112, "bolt_speed": 170},
		"layout": [
			"##b####b####b####b####b####b####b####b####b####b####b####b###",
			"#.......x.............s.......#...G.S.....#.......+.#.......#",
			"#.#.#########.#.###.#########.#s#######.#.#.###.#.#.#.#.###.#",
			"#........C#.......#.#.....#.............#...#...#.#...#.#.#.#",
			"#.#####.###.#####.#.#.###.#.#####.#.#######.#.#.#.#.###.#.#.#",
			"#P#.....#.........#..F..#Gxx#.+.#.#.....xF....#C#.#.#...#..O#",
			"#.###.#.#.#.#.#####.#######.#.#.#.#.#.#######.###.#.#.###.###",
			"#.......#.#.#.S......C#.......#x#C#.......#...#...#...#G#.#.#",
			"###.###.#.#.###.#.#####.#.###.#.###.#.#.#.#.#.#.#s#.###.#.#.#",
			"#.......................x...........#...#...#.......#C......#",
			"##b####b####b####b####b####b####b####b####b####b####b####b###",
		],
	},
	# The dungeon crumbles from the left and keeps coming: bats across a boost lane, a spike carpet, a
	# lever race with back-pushing pads, then a last dash through a bat gauntlet. The collapse never
	# swallows a crystal you missed; it waits there for you.
	"collapse": {
		"title": "The Collapse",
		"hint": "Outrun the collapse",
		"par": 45.0,
		"kind": "collapse",
		"tuning": {"bat_speed": 160, "fire_interval": 1.6, "bolt_speed": 190, "collapse_speed": 72, "boost_speed": 520},
		"layout": [
			"##b####b####b####b####b####b####b####b####b####b####b####b####b####b####b####b##",
			"#....v.........v.......h.x.x.x.x.x.x.x.....L..x.....#.........v...v...v...v....#",
			"#.##...##...##...##...x.x.x.x.x.x.x.x....#####.####.#..t.......................#",
			"#.##...##.C.##...##....x.x+x.x.x.x.x.x.......x......#...........#...#...#......#",
			"#......##...##........x.x.x.x.x.x.x.x.....###..###..#...C......................#",
			"#P..>>>>>>>>>........F.x.x.x.xCx.x.x.x..F...........D......F>>>>>>>>>>>>>>>..CO#",
			"#......##...##........x.x.x.x.x.x.x.x.....###..###..#..........................#",
			"#.##...##.S.##...##....x.x.x.x.x.x.x.x.......x......#...........#...#...#......#",
			"#.##...##...##...##...x.x.x.x.x.x.x.x....#####.####.#..t.......................#",
			"#....v.........v.......x.x.x.x.x.x.h.x..<<<<<<<<<...#..S......v...v...v...v....#",
			"##b####b####b####b####b####b####b####b####b####b####b####b####b####b####b####b##",
		],
	},
}

## Tunable numbers, their defaults and safe ranges. A value from Flagsmith outside its range is
## clamped, so a typo in the dashboard can't make a room unplayable.
const TUNING := {
	"slime_speed": {"default": 62.0, "min": 20.0, "max": 220.0, "label": "slime speed"},
	"bat_speed": {"default": 120.0, "min": 20.0, "max": 400.0, "label": "bat speed"},
	"fire_interval": {"default": 2.2, "min": 0.6, "max": 10.0, "label": "caster fire interval"},
	"bolt_speed": {"default": 150.0, "min": 40.0, "max": 400.0, "label": "bolt speed"},
	"warden_speed": {"default": 118.0, "min": 40.0, "max": 300.0, "label": "warden speed"},
	"burst_count": {"default": 8.0, "min": 0.0, "max": 24.0, "label": "warden burst"},
	"boost_speed": {"default": 480.0, "min": 200.0, "max": 900.0, "label": "boost pad speed"},
	"ghost_speed": {"default": 52.0, "min": 10.0, "max": 200.0, "label": "ghost speed"},
	"collapse_speed": {"default": 70.0, "min": 20.0, "max": 220.0, "label": "collapse speed"},
	"vision_px": {"default": 120.0, "min": 60.0, "max": 600.0, "label": "torch radius"},
}
## "hard" multiplies these (speeds up, interval down, more bolts).
const HARD := {"slime_speed": 1.2, "bat_speed": 1.2, "warden_speed": 1.15, "bolt_speed": 1.15, "fire_interval": 0.7, "burst_count": 1.5,
		"ghost_speed": 1.15, "collapse_speed": 1.1, "vision_px": 0.85}


static func title(id: String) -> String:
	return str(ROOMS.get(id, {}).get("title", id.capitalize()))


static func hint(id: String) -> String:
	return str(ROOMS.get(id, {}).get("hint", ""))


## The kind of map: "wide" (scrolls sideways; the default), "tall", "dark" or "collapse".
static func kind(id: String) -> String:
	return str(ROOMS.get(id, {}).get("kind", "wide"))


## The rooms to play after room 1, from the `room_order` flag value. Unknown ids and duplicates are
## dropped; anything that isn't an array falls back to the default order. [] means no new rooms.
static func sequence(order: Variant) -> Array[String]:
	var out: Array[String] = []
	if not (order is Array):
		order = DEFAULT_ORDER
	for v: Variant in order:
		var id := str(v).strip_edges().to_lower()
		if ROOMS.has(id) and not out.has(id) and out.size() < MAX_ROOMS:
			out.append(id)
	return out


## "" if `rows` is a playable layout, else the reason it isn't.
static func validate_layout(rows: Variant) -> String:
	if not (rows is Array) or rows.size() < C.ROWS or rows.size() > C.MAX_ROWS:
		return "needs %d to %d rows" % [C.ROWS, C.MAX_ROWS]
	if not (rows[0] is String) or (rows[0] as String).length() < C.COLS or (rows[0] as String).length() > C.MAX_COLS:
		return "rows need %d to %d characters" % [C.COLS, C.MAX_COLS]
	var cols := (rows[0] as String).length()
	var height: int = rows.size()
	var counts := {}
	for y in height:
		if not (rows[y] is String) or (rows[y] as String).length() != cols:
			return "row %d needs %d characters" % [y, cols]
		var row: String = rows[y]
		for x in cols:
			var ch := row[x]
			if not Level.LEGEND.contains(ch):
				return "row %d has '%s', which isn't in the legend" % [y, ch]
			var edge := x == 0 or y == 0 or x == cols - 1 or y == height - 1
			if edge and ch != "#" and ch != "b":
				return "the border must be walls (row %d, column %d)" % [y, x]
			counts[ch] = int(counts.get(ch, 0)) + 1
	if int(counts.get("P", 0)) != 1 or int(counts.get("O", 0)) != 1:
		return "needs exactly one P (start) and one O (portal)"
	if int(counts.get("C", 0)) < 1 or int(counts.get("C", 0)) > MAX_CRYSTALS:
		return "needs 1 to %d crystals" % MAX_CRYSTALS
	var enemies := 0
	for ch: String in Level.ENEMY_MARKERS:
		enemies += int(counts.get(ch, 0))
	if enemies > MAX_ENEMIES or int(counts.get("B", 0)) > 0:
		return "at most %d enemies (and no room-1 boss)" % MAX_ENEMIES
	if not _all_reachable(rows):
		return "a crystal or the portal can't be reached from P"
	if int(counts.get("D", 0)) + int(counts.get("d", 0)) > 0 and not _lever_reachable(rows):
		return "gates need a lever (L) the player can reach from P"
	return ""


## Every crystal and the portal can be reached from P, counting gates as passable (a lever opens them).
static func _all_reachable(rows: Array) -> bool:
	var seen := reach(rows, true)
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			if (row[x] == "C" or row[x] == "O") and not seen.has(Vector2i(x, y)):
				return false
	return true


## A lever can be reached from P with the gates as they start (D shut, d open).
static func _lever_reachable(rows: Array) -> bool:
	var seen := reach(rows, false)
	for cell: Vector2i in seen:
		if (rows[cell.y] as String)[cell.x] == "L":
			return true
	return false


## Flood fill from P: the set (cell -> true) of cells the hero can walk to. Walls block; a shut gate
## blocks unless `gates_passable`; boost pads are one-way (nobody walks left onto or off a ">" pad).
static func reach(rows: Array, gates_passable: bool) -> Dictionary:
	var cols := (rows[0] as String).length()
	var height: int = rows.size()
	var start := Vector2i(-1, -1)
	for y in height:
		var at := (rows[y] as String).find("P")
		if at >= 0:
			start = Vector2i(at, y)
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_back()
		var here := (rows[cell.y] as String)[cell.x]
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n := cell + d
			if seen.has(n) or n.x < 0 or n.y < 0 or n.x >= cols or n.y >= height:
				continue
			var ch := (rows[n.y] as String)[n.x]
			if ch == "#" or ch == "b" or (ch == "D" and not gates_passable):
				continue
			if d == Vector2i.LEFT and (here == ">" or ch == ">"):
				continue
			if d == Vector2i.RIGHT and (here == "<" or ch == "<"):
				continue
			seen[n] = true
			queue.append(n)
	return seen


## The layout to build: the Flagsmith override from `room_layouts` when it is valid, else built-in.
## Returns {"rows": Array, "source": "flagsmith" | "built-in", "error": String}.
static func layout_for(id: String, overrides: Variant) -> Dictionary:
	var builtin: Array = ROOMS.get(id, ROOMS["hall"])["layout"]
	if overrides is Dictionary and overrides.has(id):
		var why := validate_layout(overrides[id])
		if why.is_empty():
			return {"rows": overrides[id], "source": "flagsmith", "error": ""}
		return {"rows": builtin, "source": "built-in", "error": why}
	return {"rows": builtin, "source": "built-in", "error": ""}


## Numbers for room `id`: defaults, then the room's own built-in "tuning", then `room_tuning[id]` from
## Flagsmith (numbers only), then difficulty; clamped to the safe range.
static func tuning_for(id: String, remote: Variant, difficulty: String) -> Dictionary:
	var out := {}
	var mine: Variant = remote.get(id, {}) if remote is Dictionary else {}
	var builtin: Dictionary = ROOMS.get(id, {}).get("tuning", {})
	for key: String in TUNING:
		var spec: Dictionary = TUNING[key]
		var v := float(spec["default"])
		if builtin.get(key) is float or builtin.get(key) is int:
			v = float(builtin[key])
		if mine is Dictionary and (mine.get(key) is float or mine.get(key) is int):
			v = float(mine[key])
		if difficulty == "hard":
			v *= float(HARD.get(key, 1.0))
		out[key] = clampf(v, float(spec["min"]), float(spec["max"]))
	out["burst_count"] = roundf(out["burst_count"])
	return out


## Room 1 (the onboarding room) for stars and the home screen; it is not in ROOMS (not a remote room).
const ROOM_1_ID := "crypt"
const ROOM_1_TITLE := "The Crypt"
const ROOM_1_PAR := 15.0
const PAR_MIN := 5.0
const PAR_MAX := 300.0


## The par time (seconds) for a room's time star: built-in, or `room_tuning[id].par_time`, clamped.
static func par_for(id: String, remote: Variant) -> float:
	var par := ROOM_1_PAR if id == ROOM_1_ID else float(ROOMS.get(id, {}).get("par", 30.0))
	var mine: Variant = remote.get(id, {}) if remote is Dictionary else {}
	if mine is Dictionary and (mine.get("par_time") is float or mine.get("par_time") is int):
		par = float(mine["par_time"])
	return clampf(par, PAR_MIN, PAR_MAX)


## The three stars of a room, in order: cleared it, beat the par time, took no hits.
static func star_rules(seconds: float, hits: int, par: float) -> Array:
	return [
		{"label": "Cleared", "earned": true},
		{"label": "Under %d:%02d" % [int(par) / 60, int(par) % 60], "earned": seconds <= par},
		{"label": "No hits", "earned": hits == 0},
	]


static func stars_of(rules: Array) -> int:
	var n := 0
	for r: Variant in rules:
		if (r as Dictionary).get("earned", false):
			n += 1
	return n


## "hard" or "normal" (anything unknown is normal).
static func difficulty_of(value: Variant) -> String:
	return "hard" if str(value).strip_edges().to_lower() == "hard" else "normal"


## Patch-note lines for the numbers that changed between two tunings.
static func tuning_changes(before: Dictionary, after: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for key: String in TUNING:
		if before.has(key) and after.has(key) and not is_equal_approx(float(before[key]), float(after[key])):
			out.append("Patch: %s %s → %s" % [TUNING[key]["label"], C.fmt_num(snappedf(float(before[key]), 0.01)), C.fmt_num(snappedf(float(after[key]), 0.01))])
	return out
