extends GutTest
## Plays the real rooms headless (enemies held asleep) to check what the layout tests can't: the
## camera scrolls with the hero (sideways, and up in the tall Spire), boost pads launch him, a lever
## flips the gates, a checkpoint becomes the respawn point (restoring the gates), a sprint potion
## speeds him up, the Collapse kills but waits at a missed crystal, the Blackout lights only around
## him, and something new on screen freezes the room for a short "NEW!" card.

const NewRoom := preload("res://demo/patch_day/room.gd")
const Tips := preload("res://demo/patch_day/tips.gd")
const Progress := preload("res://demo/patch_day/progress.gd")
const InputSetup := preload("res://demo/patch_day/input_setup.gd")


func _room(id: String) -> NewRoom:
	InputSetup.ensure_actions()
	var r := NewRoom.new()
	r.room_id = id
	add_child_autofree(r)
	return r


## Starts the clock and keeps every enemy asleep, so only the mechanics under test act.
func _calm(r: NewRoom) -> void:
	r.started = true
	for e in r.enemies:
		e.call("sleep")
		r.get("_woken")[e] = true


func _put(r: NewRoom, cell: Vector2i) -> void:
	r.player.global_position = r.level.cell_center(cell)
	r.player.velocity = Vector2.ZERO


func test_camera_scrolls_with_the_hero_and_stays_in_the_room() -> void:
	var r := _room("hall")
	await wait_frames(2)
	_calm(r)
	assert_eq(r.view_x, 320.0, "starts on the first screen")
	_put(r, Vector2i(30, 5))
	await wait_seconds(1.2)
	assert_almost_eq(r.view_x, r.player.position.x, 48.0, "the map shifted to follow the hero")
	_put(r, Vector2i(58, 5))
	await wait_seconds(1.5)
	assert_almost_eq(r.view_x, 60.0 * 32.0 - 320.0, 1.0, "clamped at the right edge of the room")
	assert_eq(r.camera.position.x, roundf(r.view_x), "whole pixels, so the tiles never shimmer")


func test_boost_pad_launches_the_hero_along_its_lane() -> void:
	var r := _room("gallery")
	await wait_frames(2)
	_calm(r)
	_put(r, Vector2i(22, 5))
	var x0 := r.player.position.x
	await wait_seconds(0.5)
	assert_true(r.player.position.x - x0 > 150.0, "carried right much faster than walking (moved %.0f px)" % (r.player.position.x - x0))
	assert_almost_eq(r.player.position.y, r.level.cell_center(Vector2i(22, 5)).y, 4.0, "and kept in its lane")


func test_lever_flips_gates_and_a_checkpoint_restores_them_after_a_death() -> void:
	var r := _room("hall")
	await wait_frames(2)
	_calm(r)
	var portal_gate := Vector2i(55, 3)
	var entrance := Vector2i(41, 7)
	assert_true(r.level.is_wall(portal_gate), "the portal's gate starts shut")
	assert_false(r.level.is_wall(entrance), "the way in starts open")
	_put(r, Vector2i(42, 7))
	await wait_frames(3)
	var cp := r.level.checkpoints.find(r.level.cell_center(Vector2i(42, 7)))
	assert_true(r.level.checkpoint_lit[cp], "touching the flag lights it")
	_put(r, Vector2i(41, 1))
	await wait_frames(3)
	assert_false(r.level.is_wall(portal_gate), "the lever opened the portal's gate")
	assert_true(r.level.is_wall(entrance), "and sealed the way in")
	r.player.invuln_time = 0.0
	r.player.hp = 1
	r.call("_hurt", r.player.position + Vector2(8, 0))
	assert_eq(r.deaths, 1)
	await wait_seconds(1.3)
	assert_almost_eq(r.player.position.distance_to(r.level.cell_center(Vector2i(42, 7))), 0.0, 2.0, "respawned at the checkpoint")
	await wait_frames(2)
	assert_true(r.level.is_wall(portal_gate), "gates went back to how they were at the checkpoint")
	assert_false(r.level.is_wall(entrance))
	assert_eq(r.player.hp, r.player.max_hp)


func test_tall_room_camera_climbs_with_the_hero() -> void:
	var r := _room("spire")
	await wait_frames(2)
	_calm(r)
	var bottom := r.view_y
	assert_gt(bottom, 600.0, "starts at the bottom of the tower")
	_put(r, Vector2i(9, 2))
	await wait_seconds(1.5)
	assert_almost_eq(r.view_y, 176.0, 1.0, "clamped at the top floor")


func test_sprint_potion_speeds_the_hero_up_and_comes_back() -> void:
	var r := _room("spire")
	await wait_frames(2)
	_calm(r)
	var potion: Node2D = r.sprints[0]
	r.player.global_position = potion.position
	await wait_frames(3)
	assert_true(r.player.is_sprinting(), "drinking it starts a sprint")
	assert_true(potion.collected)
	await wait_seconds(0.3)
	assert_true(r.player.is_sprinting())


func test_collapse_kills_but_never_swallows_a_crystal_still_to_collect() -> void:
	var r := _room("collapse")
	await wait_frames(2)
	_calm(r)
	r.set("_collapse_wait", 0.0)
	var first: Node2D = r.crystals[0]
	_put(r, Vector2i(40, 5))
	await wait_seconds(1.0)
	assert_gt(r.collapse_x, 10.0, "the front moves")
	r.collapse_x = 5000.0
	r.call("_advance_collapse", 0.0)
	assert_almost_eq(r.collapse_x, first.position.x - NewRoom.COLLAPSE_CRYSTAL_GAP, 0.5, "it waits short of the missed crystal")
	_put(r, Vector2i(2, 5))
	r.call("_advance_collapse", 0.016)
	assert_eq(r.deaths, 1, "touching the collapse is fatal")


func test_dark_room_lights_only_around_the_hero() -> void:
	var r := _room("dark")
	await wait_frames(3)
	assert_not_null(r.get("_dark"), "a darkness veil")
	assert_true(r.explored.has(r.level.world_to_cell(r.player.position)), "the torch maps where you stand")
	assert_false(r.explored.has(Vector2i(55, 5)), "but not the far end")


func test_new_things_get_a_short_tip_once() -> void:
	assert_eq(Tips.unseen(["bat", "boost", "bat", "nonsense"], []), ["bat", "boost"] as Array[String])
	assert_eq(Tips.unseen(["bat", "boost"], ["bat"]), ["boost"] as Array[String])
	var r := NewRoom.new()
	r.room_id = "hall"
	r.stats = Progress.blank()
	r.stats["tips_seen"] = []
	add_child_autofree(r)
	await wait_frames(4)
	assert_not_null(r.get("_tip"), "something new on screen: the room shows a card")
	assert_eq(r.get("_world").process_mode, Node.PROCESS_MODE_DISABLED, "and freezes while it's up")
	assert_true((r.stats["tips_seen"] as Array).has("bat"))
	await wait_seconds(Tips.BASE_SEC + Tips.PER_ROW_SEC * 3.0 + 0.3)
	assert_null(r.get("_tip"), "it closes by itself")
	assert_eq(r.get("_world").process_mode, Node.PROCESS_MODE_INHERIT, "and the room runs again")


func test_enemies_wake_only_near_the_hero() -> void:
	var r := _room("hall")
	await wait_frames(2)
	r.started = true
	await wait_frames(3)
	var woke := 0
	for e in r.enemies:
		var home: Vector2 = e.get_meta("home")
		var near := absf(home.x - r.player.position.x) < NewRoom.WAKE_PX
		assert_eq(r.get("_woken").has(e), near, "enemy from x=%.0f" % home.x)
		woke += 1 if near else 0
	assert_between(woke, 1, r.enemies.size() - 1, "some wake at once, the rest wait for the hero")
