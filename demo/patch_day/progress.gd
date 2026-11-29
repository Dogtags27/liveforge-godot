extends RefCounted
## The player's saved progress (user://patch_day.cfg, this device only): stats for the home screen,
## best stars per room, which story chapters were already seen, and which first-time tips (tips.gd)
## were already shown. `runs_completed` is also sent to
## Flagsmith as a trait (the `veterans` segment). The record/merge rules are pure, for tests.

const C := preload("res://demo/patch_day/pd_const.gd")
const SAVE_PATH := "user://patch_day.cfg"
const SECTION := "player"

## Everything we keep, with its default.
const DEFAULTS := {
	"runs_completed": 0,
	"rooms_cleared": 0,
	"deaths": 0,
	"crystals": 0,
	"best_run_seconds": 0.0,
	"best_score": 0,
	"stars": {},
	"story_seen": [],
	"tips_seen": [],
}


## The save file; QA runs pass `-- --patch-day-save=user://qa.cfg` so they never touch a real save.
static func path() -> String:
	return C.user_arg("--patch-day-save", SAVE_PATH)


static func blank() -> Dictionary:
	return DEFAULTS.duplicate(true)


## Loads the save. Keys missing from an older save keep their (writable) defaults: never hand out
## DEFAULTS' own dictionaries or arrays, which are read-only constants.
static func load_stats(file := "") -> Dictionary:
	var out := blank()
	var cfg := ConfigFile.new()
	if cfg.load(file if not file.is_empty() else path()) != OK:
		return out
	for key: String in DEFAULTS:
		if not cfg.has_section_key(SECTION, key):
			continue
		var v: Variant = cfg.get_value(SECTION, key)
		if typeof(v) == typeof(DEFAULTS[key]) or (DEFAULTS[key] is float and v is int):
			out[key] = v.duplicate(true) if (v is Dictionary or v is Array) else v
	return out


static func save_stats(stats: Dictionary, file := "") -> void:
	var target := file if not file.is_empty() else path()
	var cfg := ConfigFile.new()
	cfg.load(target)
	for key: String in DEFAULTS:
		cfg.set_value(SECTION, key, stats.get(key, DEFAULTS[key]))
	cfg.save(target)


## A room was cleared: count it and keep its best star rating. Returns true for a new best.
static func record_room(stats: Dictionary, room_id: String, stars: int, deaths: int, crystals: int) -> bool:
	stats["rooms_cleared"] = int(stats["rooms_cleared"]) + 1
	stats["deaths"] = int(stats["deaths"]) + deaths
	stats["crystals"] = int(stats["crystals"]) + crystals
	var best: Dictionary = stats["stars"]
	var improved := stars > int(best.get(room_id, 0))
	if improved:
		best[room_id] = stars
	return improved


## A full run was finished. Returns {"best_time": bool, "best_score": bool} for "New best!" badges.
static func record_run(stats: Dictionary, seconds: float, score: int) -> Dictionary:
	stats["runs_completed"] = int(stats["runs_completed"]) + 1
	var best_time := float(stats["best_run_seconds"]) <= 0.0 or seconds < float(stats["best_run_seconds"])
	if best_time:
		stats["best_run_seconds"] = seconds
	var best_score := score > int(stats["best_score"])
	if best_score:
		stats["best_score"] = score
	return {"best_time": best_time, "best_score": best_score}


static func total_stars(stats: Dictionary) -> int:
	var n := 0
	for v: Variant in (stats["stars"] as Dictionary).values():
		n += int(v)
	return n


static func has_played(stats: Dictionary) -> bool:
	return int(stats["rooms_cleared"]) > 0


## Story chapters are shown once per device; returns true the first time.
static func first_time_story(stats: Dictionary, chapter: String) -> bool:
	var seen: Array = stats["story_seen"]
	if seen.has(chapter):
		return false
	seen.append(chapter)
	return true
