extends Node
## Visual QA for Patch Day's overlay screens without playing. Capture with movie maker:
##   godot --path . --write-movie out/frame.png --quit-after 240 res://test/visual/results_preview.tscn -- <mode>
## Modes:
##   --run            the end-of-run results (all 7 rooms, hard mode)
##   --clear          the ROOM CLEARED card (2 of 3 stars, new best)
##   --story=<id>     a story chapter from story.json (intro, hall, gallery, keep, spire, dark, collapse, ending)
##   (none)           a single-room results card
## Add `-- --liveforge-env-key=<Playtest key> --liveforge-trait=local_day=20785` to see the live event.

const C := preload("res://demo/patch_day/pd_const.gd")
const Results := preload("res://demo/patch_day/results.gd")
const InputSetup := preload("res://demo/patch_day/input_setup.gd")
const RoomClear := preload("res://demo/patch_day/room_clear.gd")
const Story := preload("res://demo/patch_day/story.gd")
const Rooms := preload("res://demo/patch_day/rooms.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const Title := preload("res://demo/patch_day/title.gd")


func _ready() -> void:
	InputSetup.ensure_actions()
	RenderingServer.set_default_clear_color(C.INK)
	get_window().content_scale_size = C.BASE_SIZE
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	add_child(Sfx.new())
	if C.has_user_flag("--home") or C.has_user_flag("--home-stats"):
		var home := Title.new()
		if C.has_user_flag("--home-stats"):
			home.stats = {"runs_completed": 3, "rooms_cleared": 14, "deaths": 9, "crystals": 30,
				"best_run_seconds": 71.4, "best_score": 2150, "stars": {"crypt": 3, "hall": 2, "gallery": 3, "keep": 1}, "story_seen": []}
		add_child(home)
		if C.has_user_flag("--home-stats"):
			home.call("_open_stats")
		return
	var chapter := C.user_arg("--story")
	if not chapter.is_empty():
		var s := Story.new()
		s.chapter = chapter
		add_child(s)
		return
	if C.has_user_flag("--clear"):
		var rc := RoomClear.new()
		rc.room_title = Rooms.title("gallery")
		rc.seconds = 24.6
		rc.rules = Rooms.star_rules(24.6, 2, 30.0)
		rc.new_best = true
		add_child(rc)
		return
	if not Liveforge.is_ready():
		await Liveforge.flags_ready
	var r := Results.new()
	r.rooms = [{"number": 1, "title": "The Crypt", "seconds": 8.07, "deaths": 0, "crystals": 1, "stars": 3}]
	if C.has_user_flag("--run"):   # a full run, as main.gd builds it
		r.rooms = [
			{"number": 1, "title": "The Crypt", "seconds": 8.07, "deaths": 0, "crystals": 1, "stars": 3},
			{"number": 2, "title": "Bat Lanes", "seconds": 21.4, "deaths": 1, "crystals": 2, "stars": 2},
			{"number": 3, "title": "The Gallery", "seconds": 18.9, "deaths": 0, "crystals": 3, "stars": 3},
			{"number": 4, "title": "Warden's Keep", "seconds": 27.2, "deaths": 2, "crystals": 2, "stars": 1},
			{"number": 5, "title": "The Spire", "seconds": 88.1, "deaths": 4, "crystals": 5, "stars": 1},
			{"number": 6, "title": "The Blackout", "seconds": 102.5, "deaths": 3, "crystals": 5, "stars": 2},
			{"number": 7, "title": "The Collapse", "seconds": 41.9, "deaths": 6, "crystals": 4, "stars": 2},
		]
		r.difficulty = "hard"
		r.best_score = true
	add_child(r)
