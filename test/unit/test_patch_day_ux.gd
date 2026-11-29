extends GutTest
## Rules behind Patch Day's menus and between-room screens: stars and par times (tunable from
## Flagsmith), saved progress, the splash lines (which must never teach room 1), the score, and the
## story file the game and the voice generator share.

const Rooms := preload("res://demo/patch_day/rooms.gd")
const Progress := preload("res://demo/patch_day/progress.gd")
const Splash := preload("res://demo/patch_day/splash.gd")
const Results := preload("res://demo/patch_day/results.gd")
const Story := preload("res://demo/patch_day/story.gd")
const Level := preload("res://demo/patch_day/level.gd")


func test_star_rules() -> void:
	var all := Rooms.star_rules(20.0, 0, 30.0)
	assert_eq(Rooms.stars_of(all), 3)
	assert_eq(all[1]["label"], "Under 0:30")
	assert_eq(Rooms.stars_of(Rooms.star_rules(31.0, 0, 30.0)), 2, "slow, no hits")
	assert_eq(Rooms.stars_of(Rooms.star_rules(20.0, 2, 30.0)), 2, "fast, hurt")
	assert_eq(Rooms.stars_of(Rooms.star_rules(99.0, 5, 30.0)), 1, "clearing always earns one")
	assert_true(Rooms.star_rules(30.0, 0, 30.0)[1]["earned"], "exactly par counts")


func test_par_times_tunable_and_clamped() -> void:
	assert_eq(Rooms.par_for("hall", {}), 55.0)
	assert_eq(Rooms.par_for(Rooms.ROOM_1_ID, {}), Rooms.ROOM_1_PAR)
	assert_eq(Rooms.par_for("hall", {"hall": {"par_time": 25}}), 25.0, "room_tuning.par_time from Flagsmith")
	assert_eq(Rooms.par_for("hall", {"hall": {"par_time": 9999}}), Rooms.PAR_MAX)
	assert_eq(Rooms.par_for("hall", {"hall": {"par_time": "soon"}}), 55.0, "non-numbers ignored")


func test_progress_records_rooms_and_runs() -> void:
	var s := Progress.blank()
	assert_false(Progress.has_played(s))
	assert_true(Progress.record_room(s, "hall", 2, 1, 2), "first clear is a best")
	assert_false(Progress.record_room(s, "hall", 1, 0, 2), "a worse rating keeps the best")
	assert_true(Progress.record_room(s, "hall", 3, 0, 2))
	assert_eq(Progress.total_stars(s), 3)
	assert_eq(s["rooms_cleared"], 3)
	assert_eq(s["deaths"], 1)
	assert_true(Progress.has_played(s))
	var first := Progress.record_run(s, 80.0, 1200)
	assert_true(first["best_time"] and first["best_score"])
	var slower := Progress.record_run(s, 95.0, 1500)
	assert_false(slower["best_time"])
	assert_true(slower["best_score"])
	assert_eq(s["best_run_seconds"], 80.0)
	assert_eq(s["runs_completed"], 2)
	assert_true(Progress.first_time_story(s, "intro"))
	assert_false(Progress.first_time_story(s, "intro"), "stories show once")


## Regression: a save from before stars existed (only runs_completed) made the defaults come back as
## read-only constants, and clearing room 1 failed with "Invalid assignment on read-only value".
func test_old_save_loads_writable_progress() -> void:
	var file := "user://gut_old_save.cfg"
	var old := ConfigFile.new()
	old.set_value(Progress.SECTION, "runs_completed", 1)
	assert_eq(old.save(file), OK)
	var s := Progress.load_stats(file)
	assert_eq(s["runs_completed"], 1, "old value kept")
	assert_true(Progress.record_room(s, Rooms.ROOM_1_ID, 3, 0, 1), "stars can be written")
	assert_true(Progress.first_time_story(s, "intro"), "story list can be written")
	Progress.save_stats(s, file)
	var again := Progress.load_stats(file)
	assert_eq(Progress.total_stars(again), 3, "round-trips")
	assert_eq(again["story_seen"], ["intro"])
	assert_eq(again["tips_seen"], [], "tips_seen defaults to empty for an older save")
	assert_true(Progress.record_room(again, "hall", 2, 0, 2), "a loaded save stays writable")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))


func test_blank_progress_is_independent() -> void:
	var a := Progress.blank()
	Progress.record_room(a, "hall", 3, 0, 1)
	assert_eq(Progress.total_stars(Progress.blank()), 0, "defaults are deep-copied")


func test_built_in_splashes_never_teach_room_1() -> void:
	for line: String in Splash.BUILT_IN:
		assert_true(Splash.is_safe(line), line)


func test_remote_splashes_are_filtered() -> void:
	var pool := Splash.pool(["Grab the crystal!", "Bats rule!", 42, "", "Press space to dash", "x".repeat(60)])
	assert_eq(pool, ["Bats rule!"], "teaching, non-text, empty and long lines are dropped")
	assert_eq(Splash.pool(["Find the portal"]), Splash.BUILT_IN, "nothing safe → built-in lines")
	assert_true(Splash.pool([], "Toggle Wars Weekend").has("Toggle Wars Weekend!"), "the event joins the pool")
	assert_eq(Splash.pool("not a list").size(), Splash.BUILT_IN.size())


func test_score_counts_stars_and_event() -> void:
	var run := [{"crystals": 1, "stars": 3}, {"crystals": 2, "stars": 2}]
	assert_eq(Results.score(run, 1.0), 300 + 250)
	assert_eq(Results.score(run, 2.0), 1100)
	assert_almost_eq(Results.total_seconds([{"seconds": 8.5}, {"seconds": 20.0}]), 28.5, 1e-6)


func test_story_file_is_complete_and_gentle_before_room_1() -> void:
	var story := Story.story()
	var speakers: Dictionary = story.get("speakers", {})
	for chapter: String in ["intro", "hall", "gallery", "keep", "ending"]:
		assert_true(Story.has_chapter(chapter), chapter)
		for line: Dictionary in story["chapters"][chapter]:
			assert_true(speakers.has(line["speaker"]), line["id"])
			assert_lt(str(line["text"]).length(), 80, "%s: keep lines short" % line["id"])
	# The intro plays before room 1's onboarding experiment: it must not teach the room.
	for line: Dictionary in story["chapters"]["intro"]:
		assert_false(_teaches(str(line["text"])), "%s must not teach room 1" % line["id"])


func _teaches(text: String) -> bool:
	var lower := text.to_lower()
	for w: String in Splash.TEACHING_WORDS:
		if lower.contains(w):
			return true
	return false


func test_timed_spikes_cycle_and_warn() -> void:
	var level := Level.new(Rooms.ROOMS["hall"]["layout"])
	assert_gt(level.timed.size(), 0)
	var states := {}
	for i in 24:
		level.clock = i * 0.1
		states[level.spike_state(0)] = true
	assert_true(states.has(0) and states.has(1) and states.has(2), "down, rattling and up all happen")
	assert_true(level.timed_phase.has(0.0) and level.timed_phase.has(Level.SPIKE_PERIOD * 0.5), "neighbours alternate")
	level.free()
