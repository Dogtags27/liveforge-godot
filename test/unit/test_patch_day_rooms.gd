extends GutTest
## Rooms 2+ are shaped by Flagsmith content (room_order, room_layouts, room_tuning, difficulty), so the
## rules that turn flag values into rooms must hold for any value a dashboard user could type.
## The built-in rooms are three screens wide, with boost pads, gates, levers and checkpoints; a one-screen
## layout (20 wide, like SMALL) must keep working because a dashboard user can still send one.

const Rooms := preload("res://demo/patch_day/rooms.gd")
const Level := preload("res://demo/patch_day/level.gd")
const Results := preload("res://demo/patch_day/results.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")


## A one-screen layout (the first Bat Lanes): the validator tests edit it row by row.
const SMALL := [
	"##b####b####b####b##",
	"#P.................#",
	"#####.####.####.####",
	"#h.................#",
	"####.####.####.#####",
	"#.................h#",
	"#####.####.####.####",
	"#...C....h.....xx..#",
	"#.xx.######.#####..#",
	"#C........s....+.O.#",
	"####################",
]
const WALL_ROW := "####################"


func _hall() -> Array:
	return SMALL.duplicate()


## A one-screen room whose row 1 is `row` and every other row is wall.
func _corridor(row: String) -> Array:
	var rows := []
	for y in 11:
		rows.append(row if y == 1 else WALL_ROW)
	return rows


func test_built_in_layouts_are_valid() -> void:
	for id: String in Rooms.ROOMS:
		assert_eq(Rooms.validate_layout(Rooms.ROOMS[id]["layout"]), "", id)


func test_invalid_layouts_are_rejected_with_a_reason() -> void:
	assert_ne(Rooms.validate_layout("not rows"), "")
	assert_ne(Rooms.validate_layout(_hall().slice(0, 10)), "", "too few rows")
	var short := _hall()
	short[3] = "#h...#"
	assert_string_contains(Rooms.validate_layout(short), "row 3")
	var bad_char := _hall()
	bad_char[1] = "#P........X.......#".rpad(19, ".") + "#"
	assert_string_contains(Rooms.validate_layout(bad_char), "legend")
	var hole := _hall()
	hole[0] = "#.b####b####b####b##"
	assert_string_contains(Rooms.validate_layout(hole), "border")
	var two_starts := _hall()
	two_starts[1] = "#P.......P.........#"
	assert_string_contains(Rooms.validate_layout(two_starts), "exactly one P")
	var no_crystals := _hall()
	no_crystals[7] = "#.........h.....^^..#".substr(0, 19) + "#"
	no_crystals[9] = "#.........s....+.O.#"
	assert_string_contains(Rooms.validate_layout(no_crystals), "crystals")


func test_unreachable_crystal_is_rejected() -> void:
	var rows := _hall()
	# Wall in the bottom-left crystal (row 9, col 1): above it is row 8 col 1, right of it row 9 col 2.
	rows[8] = "##^^.######.#####..#"
	rows[9] = "#C#.......s....+.O.#"
	assert_string_contains(Rooms.validate_layout(rows), "can't be reached")


func test_sequence_follows_room_order_safely() -> void:
	assert_eq(Rooms.sequence(["keep", "hall"]), ["keep", "hall"] as Array[String], "reordered")
	assert_eq(Rooms.sequence(["hall", "HALL", "nope", " gallery "]), ["hall", "gallery"] as Array[String], "dupes, unknowns, case, spaces")
	assert_eq(Rooms.sequence([]), [] as Array[String], "empty list = no new rooms (kill switch)")
	assert_eq(Rooms.sequence("garbage"), ["hall", "gallery", "keep", "spire", "dark", "collapse"] as Array[String], "not a list → default order")
	assert_eq(Rooms.sequence(null), ["hall", "gallery", "keep", "spire", "dark", "collapse"] as Array[String])


func test_layout_override_used_only_when_valid() -> void:
	var custom := _hall()
	custom[1] = "#P..........C......#"
	var ok := Rooms.layout_for("hall", {"hall": custom})
	assert_eq(ok["source"], "flagsmith")
	assert_eq(ok["rows"], custom)
	var bad := Rooms.layout_for("hall", {"hall": ["###"]})
	assert_eq(bad["source"], "built-in")
	assert_ne(bad["error"], "")
	assert_eq(Rooms.layout_for("gallery", {"hall": custom})["source"], "built-in", "other rooms unaffected")
	assert_eq(Rooms.layout_for("hall", "{}")["source"], "built-in", "a non-object value is ignored")


func test_tuning_defaults_overrides_clamps_and_hard_mode() -> void:
	var d := Rooms.tuning_for("gallery", {}, "normal")
	assert_eq(d["fire_interval"], 2.2)
	var t := Rooms.tuning_for("gallery", {"gallery": {"fire_interval": 1.5, "bolt_speed": "fast"}, "hall": {"bat_speed": 999}}, "normal")
	assert_eq(t["fire_interval"], 1.5)
	assert_eq(t["bolt_speed"], 150.0, "non-numbers are ignored")
	assert_eq(Rooms.tuning_for("hall", {"hall": {"bat_speed": 999}}, "normal")["bat_speed"], 400.0, "clamped to the safe max")
	assert_eq(Rooms.tuning_for("hall", {"hall": {"bat_speed": -5}}, "normal")["bat_speed"], 20.0, "clamped to the safe min")
	var hard := Rooms.tuning_for("keep", {}, "hard")
	assert_almost_eq(float(hard["fire_interval"]), 2.2 * 0.7, 1e-6, "hard fires faster")
	assert_eq(hard["burst_count"], 12.0, "8 x 1.5, rounded")
	assert_almost_eq(float(hard["bat_speed"]), 144.0, 1e-6)
	assert_eq(d["boost_speed"], 480.0, "boost pads have a tunable speed")
	assert_eq(Rooms.tuning_for("hall", {"hall": {"boost_speed": 5000}}, "normal")["boost_speed"], 900.0)
	assert_eq(hard["boost_speed"], 480.0, "hard mode leaves the pads alone")


func test_difficulty_and_patch_notes() -> void:
	assert_eq(Rooms.difficulty_of("hard"), "hard")
	assert_eq(Rooms.difficulty_of(" HARD "), "hard")
	assert_eq(Rooms.difficulty_of("nightmare"), "normal", "unknown values are normal")
	var a := Rooms.tuning_for("hall", {}, "normal")
	var b := Rooms.tuning_for("hall", {"hall": {"bat_speed": 160}}, "normal")
	assert_eq(Rooms.tuning_changes(a, b), PackedStringArray(["Patch: bat speed 120 → 160"]))
	assert_eq(Rooms.tuning_changes(a, a).size(), 0)


func test_level_reads_markers() -> void:
	var level := Level.new(Rooms.ROOMS["hall"]["layout"])
	assert_eq(level.cols, 60, "three screens wide")
	assert_eq(level.bounds().size.x, 60.0 * 32.0)
	assert_eq(level.crystals.size(), 4)
	assert_eq(level.hearts.size(), 2)
	var kinds := level.enemies.map(func(e: Dictionary) -> String: return e["kind"])
	assert_eq(kinds, ["h", "v", "h", "h", "h", "h", "h", "s", "h", "s", "h"])
	assert_eq(level.boosts.size(), 27)
	assert_eq(level.gates.size(), 3)
	assert_eq(level.levers.size(), 1)
	assert_eq(level.checkpoints.size(), 2)
	var keep := Level.new(Rooms.ROOMS["keep"]["layout"])
	assert_true(keep.enemies.any(func(e: Dictionary) -> bool: return e["kind"] == "W"))
	var room_1 := Level.new()
	assert_eq(room_1.crystals.size(), 1, "room 1 keeps its single crystal")
	assert_eq(room_1.crystal_pos, room_1.crystals[0])
	assert_eq(room_1.enemies.size(), 0, "room 1's boss is its own scene, not a marker enemy")
	assert_eq(room_1.cols, 20, "room 1 stays one screen")
	level.free()
	keep.free()
	room_1.free()


func test_wide_layouts_and_width_limits() -> void:
	for id: String in ["hall", "gallery", "keep"]:
		assert_eq((Rooms.ROOMS[id]["layout"][0] as String).length(), 60, id)
	assert_eq((Rooms.ROOMS["collapse"]["layout"][0] as String).length(), 80, "the collapse runs four screens")
	var too_wide := []
	var too_narrow := []
	for y in 11:
		var edge := y == 0 or y == 10
		too_wide.append("#".repeat(81) if edge else "#" + ".".repeat(79) + "#")
		too_narrow.append("#".repeat(19) if edge else "#" + ".".repeat(17) + "#")
	assert_string_contains(Rooms.validate_layout(too_wide), "20 to 80")
	assert_string_contains(Rooms.validate_layout(too_narrow), "20 to 80")
	var ragged := (Rooms.ROOMS["hall"]["layout"] as Array).duplicate()
	ragged[4] = (ragged[4] as String).substr(0, 40) + "#"
	assert_string_contains(Rooms.validate_layout(ragged), "row 4 needs 60")


func test_boost_pads_are_one_way() -> void:
	var away := _corridor("#C>>>>P...........O#")
	assert_string_contains(Rooms.validate_layout(away), "can't be reached", "nobody walks left against > pads")
	var toward := _corridor("#C<<<<P...........O#")
	assert_eq(Rooms.validate_layout(toward), "", "< pads carry you left")
	assert_false(Rooms.reach(away, true).has(Vector2i(1, 1)))
	assert_true(Rooms.reach(toward, true).has(Vector2i(1, 1)))


func test_gates_need_a_reachable_lever() -> void:
	assert_string_contains(Rooms.validate_layout(_corridor("#PC...D....O.......#")), "lever")
	assert_eq(Rooms.validate_layout(_corridor("#PCL..D....O.......#")), "")
	assert_string_contains(Rooms.validate_layout(_corridor("#PC...D..L.O.......#")), "lever", "a lever behind its own gate")
	assert_string_contains(Rooms.validate_layout(_corridor("#PC...d....O.......#")), "lever", "open gates still need a lever")


func test_built_in_layouts_never_trap_the_player() -> void:
	# Every state the hero can reach (cell + gate state; levers flip it) must still reach every crystal
	# and the portal, whatever order he plays in: no soft-locks behind pads or gates.
	for id: String in Rooms.ROOMS:
		var rows: Array = Rooms.ROOMS[id]["layout"]
		var cols := (rows[0] as String).length()
		var height := rows.size()
		var start := Vector3i(-1, -1, 0)
		for y in height:
			var at := (rows[y] as String).find("P")
			if at >= 0:
				start = Vector3i(at, y, 0)
		var forward := {start: true}
		var queue: Array[Vector3i] = [start]
		while not queue.is_empty():
			var n: Vector3i = queue.pop_back()
			for m in _moves(rows, n):
				if not forward.has(m):
					forward[m] = true
					queue.append(m)
		var reverse := {}
		for y in height:
			for x in cols:
				for g in 2:
					var n := Vector3i(x, y, g)
					for m in _moves(rows, n):
						if not reverse.has(m):
							reverse[m] = []
						reverse[m].append(n)
		for y in height:
			for x in cols:
				var ch := (rows[y] as String)[x]
				if ch != "C" and ch != "O":
					continue
				var back := {Vector3i(x, y, 0): true, Vector3i(x, y, 1): true}
				var q: Array[Vector3i] = [Vector3i(x, y, 0), Vector3i(x, y, 1)]
				while not q.is_empty():
					var n: Vector3i = q.pop_back()
					for p: Vector3i in reverse.get(n, []):
						if not back.has(p):
							back[p] = true
							q.append(p)
				var stuck := 0
				for n: Vector3i in forward:
					if not back.has(n):
						stuck += 1
				assert_eq(stuck, 0, "%s: %s at (%d, %d) stays reachable from everywhere" % [id, ch, x, y])


## Moves from (x, y) in gate state z (0: D shut, d open; 1: flipped), by the game's rules.
func _moves(rows: Array, n: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var here := (rows[n.y] as String)[n.x]
	if here == "#" or here == "b":
		return out
	for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var x := n.x + d.x
		var y := n.y + d.y
		if x < 0 or y < 0 or y >= rows.size() or x >= (rows[0] as String).length():
			continue
		var ch := (rows[y] as String)[x]
		if ch == "#" or ch == "b" or (ch == "D" and n.z == 0) or (ch == "d" and n.z == 1):
			continue
		if d == Vector2i.LEFT and (here == ">" or ch == ">"):
			continue
		if d == Vector2i.RIGHT and (here == "<" or ch == "<"):
			continue
		out.append(Vector3i(x, y, n.z))
	if here == "L":
		out.append(Vector3i(n.x, n.y, 1 - n.z))
	return out


func test_gates_flip_wait_for_bodies_and_restore() -> void:
	var level := Level.new(_corridor("#PCL..D..d.O.......#"))
	var shut := Vector2i(6, 1)
	var open := Vector2i(9, 1)
	assert_true(level.is_wall(shut), "D starts shut")
	assert_false(level.is_wall(open), "d starts open")
	assert_true(level.astar.is_point_solid(shut))
	var start_state := level.gate_state()
	level.toggle_gates()
	level.update_gates([level.cell_center(open)])
	assert_false(level.is_wall(shut), "opening is instant")
	assert_false(level.is_wall(open), "a gate waits while someone stands in it")
	level.update_gates([])
	assert_true(level.is_wall(open), "then it shuts")
	assert_true(level.astar.is_point_solid(open))
	assert_false(level.astar.is_point_solid(shut))
	assert_true(level.levers_flipped)
	assert_false(level.is_static_wall(open), "the renderer never treats a gate as stone")
	level.restore_gates(start_state)
	level.update_gates([])
	assert_true(level.is_wall(shut), "a checkpoint restores the gates")
	assert_false(level.is_wall(open))
	assert_false(level.levers_flipped)
	level.free()


func test_pads_levers_and_checkpoints_are_found() -> void:
	var level := Level.new(_corridor("#P>><F.L.C........O#"))
	assert_eq(level.boost_at(level.cell_center(Vector2i(2, 1))), Vector2.RIGHT)
	assert_eq(level.boost_at(level.cell_center(Vector2i(4, 1))), Vector2.LEFT)
	assert_eq(level.boost_at(level.cell_center(Vector2i(6, 1))), Vector2.ZERO)
	assert_eq(level.lever_at(level.cell_center(Vector2i(7, 1))), 0)
	assert_eq(level.lever_at(level.cell_center(Vector2i(8, 1))), -1)
	assert_eq(level.checkpoint_at(level.cell_center(Vector2i(5, 1)) + Vector2(6, 4)), 0)
	assert_eq(level.checkpoint_at(level.cell_center(Vector2i(6, 1))), -1)
	level.free()


func test_new_rooms_try_other_kinds_of_map() -> void:
	assert_eq(Rooms.kind("hall"), "wide")
	assert_eq(Rooms.kind("spire"), "tall")
	assert_eq(Rooms.kind("dark"), "dark")
	assert_eq(Rooms.kind("collapse"), "collapse")
	var spire := Level.new(Rooms.ROOMS["spire"]["layout"])
	assert_eq(spire.rows, 33, "eight floors high")
	assert_eq(spire.bounds().size.y, 33.0 * 32.0)
	assert_eq(spire.sprints.size(), 2)
	assert_true(spire.enemies.any(func(e: Dictionary) -> bool: return e["kind"] == "G"), "ghosts")
	spire.free()
	var too_tall := (Rooms.ROOMS["spire"]["layout"] as Array).duplicate()
	too_tall.insert(5, "#..................#")
	assert_string_contains(Rooms.validate_layout(too_tall), "11 to 33 rows")


func test_new_rooms_carry_tougher_numbers_that_flagsmith_can_still_override() -> void:
	assert_eq(Rooms.tuning_for("spire", {}, "normal")["bat_speed"], 150.0, "the room's own number")
	assert_eq(Rooms.tuning_for("spire", {"spire": {"bat_speed": 90}}, "normal")["bat_speed"], 90.0, "room_tuning still wins")
	assert_eq(Rooms.tuning_for("hall", {}, "normal")["bat_speed"], 120.0, "older rooms keep the defaults")
	assert_eq(Rooms.tuning_for("dark", {}, "normal")["vision_px"], 112.0)
	assert_almost_eq(float(Rooms.tuning_for("dark", {}, "hard")["vision_px"]), 112.0 * 0.85, 1e-6, "hard mode dims the torch")
	assert_eq(Rooms.tuning_for("collapse", {"collapse": {"collapse_speed": 9999}}, "normal")["collapse_speed"], 220.0, "clamped")


func test_score_uses_event_multiplier() -> void:
	var run := [{"crystals": 1}, {"crystals": 2}, {"crystals": 3}, {"crystals": 2}]
	assert_eq(Results.score(run, 1.0), 800)
	assert_eq(Results.score(run, 2.0), 1600, "double crystals during the live event")
	assert_eq(Results.score(run, 0.0), 800, "never below 1x")


func test_sfx_synthesis_length_and_format() -> void:
	var wav := Sfx.synthesize([["square", 440.0, 440.0, 0.1, 0.5], ["noise", 800.0, 200.0, 0.05, 0.5]])
	assert_eq(wav.format, AudioStreamWAV.FORMAT_16_BITS)
	assert_eq(wav.data.size(), (int(0.1 * Sfx.RATE) + int(0.05 * Sfx.RATE)) * 2)
	for sound: String in Sfx.SOUNDS:
		assert_gt(Sfx.synthesize(Sfx.SOUNDS[sound]).data.size(), 0, sound)
