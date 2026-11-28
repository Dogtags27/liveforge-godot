extends Node
## Flow QA for Patch Day (headless, against a real Flagsmith, no keyboard): runs the real main scene and
## presses the buttons a player would: Play, skip stories, finish each room, NEXT, then reads the
## results. Prints which room Flagsmith served next. Use a non-experiment environment (Playtest),
## because it sends room 1's events:
##   godot --headless --path . res://test/visual/flow_check.tscn -- --liveforge-env-key=<Playtest key> \
##     --liveforge-trait=cohort=dev --liveforge-identity=qa-flow --liveforge-no-cache --patch-day-save=user://qa.cfg

const MainScene := preload("res://demo/patch_day/main.tscn")
const Title := preload("res://demo/patch_day/title.gd")
const NewRoom := preload("res://demo/patch_day/room.gd")
const RoomClear := preload("res://demo/patch_day/room_clear.gd")
const Story := preload("res://demo/patch_day/story.gd")
const Results := preload("res://demo/patch_day/results.gd")


func _ready() -> void:
	var main: Node = MainScene.instantiate()
	add_child(main)
	var t := 0.0
	while not Liveforge.is_ready() and t < 5.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	print("[flow] flags ready=%s new_rooms=%s room_order=%s difficulty=%s story=%s" % [Liveforge.is_ready(),
		Liveforge.is_enabled("new_rooms", false), Liveforge.get_json("room_order", []), Liveforge.get_value("difficulty", ""),
		Liveforge.is_enabled("story_enabled", true)])
	var title: Node = main.get("_screen")
	if not (title is Title):
		_fail("no home screen")
		return
	title.emit_signal("start_requested")
	var room_1_done := false
	var seen_rooms := {}
	var waited := 0.0
	while waited < 90.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
		var screen: Node = main.get("_screen")
		var stage: Node = main.get("_stage")
		var room_1: Node = main.get("room")
		if screen is Story:
			print("[flow] story '%s' shown, skipping" % screen.get("chapter"))
			screen.call("_skip")
		elif screen is RoomClear:
			print("[flow] ROOM CLEARED: %s, %d/3 stars, last=%s" % [screen.get("room_title"),
				(screen.get("rules") as Array).filter(func(r: Dictionary) -> bool: return r["earned"]).size(), screen.get("last_room")])
			screen.emit_signal("next_pressed")
		elif screen is Results:
			print("[flow] results: %d rooms, difficulty %s" % [(screen.get("rooms") as Array).size(), screen.get("difficulty")])
			print("[flow] PASS")
			await Liveforge.drain(5.0)
			get_tree().quit(0)
			return
		elif screen is Title and room_1_done:
			print("[flow] back home after room 1 (no new rooms for this player)")
			print("[flow] PASS")
			await Liveforge.drain(5.0)
			get_tree().quit(0)
			return
		elif stage is NewRoom and not seen_rooms.has(stage):
			seen_rooms[stage] = true
			await get_tree().create_timer(0.5).timeout
			print("[flow] room %d: %s (%s), layout %s, %d crystals, %d enemies, difficulty %s" % [
				stage.get("room_number"), stage.get("room_id"), stage.get("title"), stage.get("layout_source"),
				stage.get("crystals").size(), stage.get("enemies").size(), stage.get("difficulty")])
			stage.call("_exit")
		elif room_1 != null and not room_1_done and int(room_1.get("state")) == 1:   # ONBOARDING: dismiss the panel
			room_1.call("_start_play")
		elif room_1 != null and not room_1_done and int(room_1.get("state")) == 2:   # room_1.gd State.PLAYING
			room_1_done = true
			room_1.call("_exit")
			print("[flow] room 1 exited")
	_fail("timed out")


func _fail(why: String) -> void:
	print("[flow] FAIL: " + why)
	get_tree().quit(1)
