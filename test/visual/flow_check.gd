extends Node
## Flow QA for Patch Day (headless, against a real Flagsmith, no input): runs the real main scene,
## finishes room 1 and each later room programmatically, and prints which room Flagsmith served next,
## then the results. Use a non-experiment environment (Playtest), because it sends room 1's events:
##   godot --headless --path . res://test/visual/flow_check.tscn -- --liveforge-env-key=<Playtest key> \
##     --liveforge-trait=cohort=dev --liveforge-identity=qa-flow --liveforge-no-cache

const MainScene := preload("res://demo/patch_day/main.tscn")
const NewRoom := preload("res://demo/patch_day/room.gd")
const Results := preload("res://demo/patch_day/results.gd")


func _ready() -> void:
	var main: Node = MainScene.instantiate()
	add_child(main)
	var t := 0.0
	while not Liveforge.is_ready() and t < 5.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	print("[flow] flags ready=%s new_rooms=%s room_order=%s difficulty=%s" % [Liveforge.is_ready(),
		Liveforge.is_enabled("new_rooms", false), Liveforge.get_json("room_order", []), Liveforge.get_value("difficulty", "")])
	main.call("_start_room")
	await get_tree().create_timer(4.0).timeout   # room 1 waits for flags, then onboarding
	main.get("room").call("_exit")
	print("[flow] room 1 exited")
	var previous: Node = null
	for i in 6:
		var stage: Node = null
		var waited := 0.0
		while waited < 8.0:
			await get_tree().create_timer(0.25).timeout
			waited += 0.25
			stage = main.get("_stage")
			if (stage is NewRoom and stage != previous) or main.get("_screen") is Results:
				break
		previous = stage
		if main.get("_screen") is Results:
			break
		if not (stage is NewRoom):
			print("[flow] FAIL: no next room or results after %.1f s" % waited)
			get_tree().quit(1)
			return
		await get_tree().create_timer(0.5).timeout
		print("[flow] room %d: %s (%s), layout %s, %d crystals, %d enemies, difficulty %s (runs_completed trait %s)" % [
			stage.get("room_number"), stage.get("room_id"), stage.get("title"), stage.get("layout_source"),
			stage.get("crystals").size(), stage.get("enemies").size(), stage.get("difficulty"),
			Liveforge.get_traits().get("runs_completed", "unset")])
		stage.call("_exit")
	var res: Node = main.get("_screen")
	if res is Results:
		print("[flow] results: %d rooms, difficulty %s" % [(res.get("rooms") as Array).size(), res.get("difficulty")])
		print("[flow] PASS")
	else:
		print("[flow] FAIL: no results screen")
	await Liveforge.drain(5.0)
	get_tree().quit(0 if res is Results else 1)
