extends GutTest
## Rooms 2+ are shaped by Flagsmith content (room_order, room_layouts, room_tuning, difficulty), so the
## rules that turn flag values into rooms must hold for any value a dashboard user could type.

const Rooms := preload("res://demo/patch_day/rooms.gd")
const Level := preload("res://demo/patch_day/level.gd")
const Results := preload("res://demo/patch_day/results.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")


func _hall() -> Array:
	return (Rooms.ROOMS["hall"]["layout"] as Array).duplicate()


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
	assert_eq(Rooms.sequence("garbage"), ["hall", "gallery", "keep"] as Array[String], "not a list → default order")
	assert_eq(Rooms.sequence(null), ["hall", "gallery", "keep"] as Array[String])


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
	assert_eq(level.crystals.size(), 2)
	assert_eq(level.hearts.size(), 1)
	var kinds := level.enemies.map(func(e: Dictionary) -> String: return e["kind"])
	assert_eq(kinds, ["h", "h", "h", "s"])
	var keep := Level.new(Rooms.ROOMS["keep"]["layout"])
	assert_true(keep.enemies.any(func(e: Dictionary) -> bool: return e["kind"] == "W"))
	var room_1 := Level.new()
	assert_eq(room_1.crystals.size(), 1, "room 1 keeps its single crystal")
	assert_eq(room_1.crystal_pos, room_1.crystals[0])
	assert_eq(room_1.enemies.size(), 0, "room 1's boss is its own scene, not a marker enemy")
	level.free()
	keep.free()
	room_1.free()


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
