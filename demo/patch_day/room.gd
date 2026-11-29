extends Node2D
## Patch Day rooms 2+ (after the onboarding room): collect every crystal to open the portal while
## dodging bats, slimes, casters' bolts and the Warden. The built-in rooms run three screens wide, in
## chambers: the camera follows the hero and scrolls the map as he heads right (or back left).
## Enemies wake as the hero comes near, so nothing acts off-screen. Boost pads launch the hero along
## their lane, levers flip every gate in the room, and the last checkpoint touched is where he
## respawns (with the gates as they were then).
## What a live-ops team changes without a rebuild comes from Flagsmith through Liveforge (rooms.gd):
##   room_layouts  the map, read when the room loads (validated, else the built-in one)
##   room_tuning   enemy speeds, fire interval, burst size, boost speed: applied live, with a patch note
##   difficulty    "hard" for the `veterans` segment: applied live too
##   heart_pickups heart potions on or off
## main.gd picks which room comes next (new_rooms, room_order) and sends the events.

signal completed(seconds: float, deaths: int, crystals: int)
signal player_died(deaths: int)

const C := preload("res://demo/patch_day/pd_const.gd")
const Level := preload("res://demo/patch_day/level.gd")
const Hud := preload("res://demo/patch_day/hud.gd")
const Fx := preload("res://demo/patch_day/fx.gd")
const Crystal := preload("res://demo/patch_day/crystal.gd")
const Portal := preload("res://demo/patch_day/portal.gd")
const Heart := preload("res://demo/patch_day/heart.gd")
const Rooms := preload("res://demo/patch_day/rooms.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const Boss := preload("res://demo/patch_day/boss.gd")
const Minimap := preload("res://demo/patch_day/minimap.gd")
const Slime := preload("res://demo/patch_day/enemies/slime.gd")
const Bat := preload("res://demo/patch_day/enemies/bat.gd")
const Caster := preload("res://demo/patch_day/enemies/caster.gd")
const Bolt := preload("res://demo/patch_day/enemies/bolt.gd")
const PlayerScene := preload("res://demo/patch_day/player.tscn")
const Player := preload("res://demo/patch_day/player.gd")
const T_WARDEN := 109
const PICKUP_PX := 18.0
const PORTAL_PX := 18.0
const WARDEN_HIT_PX := 22.0
## Enemies wake when the hero is this close horizontally (a little more than half a screen).
const WAKE_PX := 360.0
## The camera holds still while the hero is within this distance of the screen centre...
const CAM_DEADZONE := 40.0
## ...and leads him by this many seconds of his horizontal speed (capped), so the map shifts ahead.
const CAM_LOOKAHEAD := 0.25
const CAM_LOOKAHEAD_MAX := 96.0
const CAM_FOLLOW := 7.0

enum State { PLAYING, DYING, EXITED }

## Set by main.gd before add_child.
var room_id := "hall"
var room_number := 2
## False stops the camera following the hero (the visual QA overview frames the whole room).
var follow := true

var title := ""
var layout_source := "built-in"
var layout_error := ""
var difficulty := "normal"
var tuning := {}
var state := State.PLAYING
var deaths := 0
## Times the player was hurt (the "No hits" star).
var hits := 0
var elapsed := 0.0
var started := false
var collected := 0
## World x at the centre of the screen (read by the minimap).
var view_x := 0.0

var level: Level
var hud: Hud
var fx: Fx
var portal: Portal
var player: Player
var warden: Boss
var camera: Camera2D
var crystals: Array = []
var hearts: Array = []
## Every enemy: slimes, bats, casters and the Warden (each has wake / sleep / reset / touch_radius).
var enemies: Array[Node2D] = []

var _world: Node2D
var _bolts: Node2D
var _shake := 0.0
var _freeze := 0.0
var _rng := RandomNumberGenerator.new()
## Enemies already woken since the last (re)spawn.
var _woken := {}
## Extra wake-up delay right after a respawn, so nothing jumps the hero.
var _grace := 0.0
var _on_lever := -1
var _checkpoint := -1
var _respawn_at := Vector2.ZERO
var _respawn_gates := {}


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	title = Rooms.title(room_id)
	difficulty = Rooms.difficulty_of(Liveforge.get_value("difficulty", "normal"))
	tuning = Rooms.tuning_for(room_id, Liveforge.get_json("room_tuning", {}), difficulty)
	var chosen := Rooms.layout_for(room_id, Liveforge.get_json("room_layouts", {}))
	layout_source = chosen["source"]
	layout_error = chosen["error"]
	if not layout_error.is_empty():
		push_warning("[PatchDay] room_layouts.%s ignored (%s); using the built-in layout." % [room_id, layout_error])

	level = Level.new(chosen["rows"])
	add_child(level)
	_world = Node2D.new()
	_world.name = "World"
	_world.y_sort_enabled = true
	add_child(_world)
	portal = Portal.new()
	portal.position = level.portal_pos
	_world.add_child(portal)
	for p in level.crystals:
		var c := Crystal.new()
		c.position = p
		_world.add_child(c)
		crystals.append(c)
	if Liveforge.is_enabled("heart_pickups", true):
		for p in level.hearts:
			var h := Heart.new()
			h.position = p
			_world.add_child(h)
			hearts.append(h)
	player = PlayerScene.instantiate()
	player.position = level.spawn
	_world.add_child(player)
	player.dash_enabled = Liveforge.is_enabled("dash_enabled", true)
	player.dashed.connect(func() -> void:
		Sfx.play("dash")
		fx.burst(player.position, C.SAND_LIGHT, 6, 60.0, 0.3))
	_spawn_enemies()
	_bolts = Node2D.new()
	_bolts.name = "Bolts"
	_bolts.z_index = 5
	_world.add_child(_bolts)
	fx = Fx.new()
	_world.add_child(fx)
	_respawn_at = level.spawn
	_respawn_gates = level.gate_state()

	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	_update_camera(0.0, true)
	hud = Hud.new()
	add_child(hud)
	hud.set_hp(player.max_hp, player.max_hp)
	hud.set_crystals(0, crystals.size())
	hud.set_room("Room %d · %s%s" % [room_number, title, "  ·  HARD" if difficulty == "hard" else ""])
	if level.cols > C.COLS:
		var mm := Minimap.new()
		mm.room = self
		hud.add_child(mm)
	Liveforge.flag_changed.connect(_on_flag_changed)
	player.controls_enabled = true


func _spawn_enemies() -> void:
	var casters := 0
	for e: Dictionary in level.enemies:
		var node: Node2D
		match str(e["kind"]):
			"s":
				node = Slime.new()
			"h", "v":
				var bat := Bat.new()
				bat.axis = Vector2.RIGHT if e["kind"] == "h" else Vector2.DOWN
				node = bat
			"t":
				var caster := Caster.new()
				# Stagger neighbours so they don't fire in unison (cycles, so late casters aren't idle).
				caster.phase = fmod(casters * 0.55, 2.2)
				casters += 1
				caster.windup_started.connect(func() -> void: Sfx.play("windup", 1.6))
				caster.fired.connect(_fire_bolt)
				node = caster
			"W":
				node = _make_warden()
		node.position = e["pos"]
		node.set_meta("home", e["pos"])
		node.set("level", level)
		node.set("target", player)
		_world.add_child(node)
		enemies.append(node)
	_apply_tuning()


func _make_warden() -> Boss:
	warden = Boss.new()
	warden.tile = T_WARDEN
	warden.windup_started.connect(func() -> void: Sfx.play("windup", 0.8))
	warden.slammed.connect(_on_warden_slam)
	return warden


func _apply_tuning() -> void:
	for e in enemies:
		if e == warden:
			warden.speed = float(tuning["warden_speed"])
		elif e.has_method("apply_tuning"):
			e.call("apply_tuning", tuning)


# --- Loop -------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	_update_shake(delta)
	_update_camera(delta)
	if state == State.EXITED:
		return
	if started:
		elapsed += delta
		hud.set_time(elapsed)
	if _freeze > 0.0:
		_freeze -= delta
		if _freeze <= 0.0:
			_world.process_mode = Node.PROCESS_MODE_INHERIT
		return
	if state != State.PLAYING:
		return
	if not started and (player.last_input.length() > 0.2 or player.dash_pressed_once):
		started = true
	if started:
		_grace = maxf(0.0, _grace - delta)
		_wake_nearby()
	_check_pickups()
	_check_mechanics()
	_check_portal()
	if state == State.PLAYING:
		_check_damage()


## Wakes the enemies near the hero (all of them in a one-screen room).
func _wake_nearby() -> void:
	var one_screen := level.cols <= C.COLS
	for e in enemies:
		if _woken.has(e):
			continue
		if one_screen or absf(e.position.x - player.position.x) < WAKE_PX:
			_woken[e] = true
			e.call("wake", maxf(0.4, _grace))


func _check_pickups() -> void:
	for c in crystals:
		if not c.collected and player.position.distance_to(c.position) < PICKUP_PX:
			c.collect()
			collected += 1
			hud.set_crystals(collected, crystals.size())
			fx.burst(c.position + Vector2(0, -8), C.CYAN, 18, 160.0, 0.5)
			fx.ring(c.position + Vector2(0, -8), C.CYAN, 30.0)
			Sfx.play("pickup")
			if collected == crystals.size():
				portal.open()
				hud.set_key(true)
				fx.ring(portal.position, C.ORCHID, 40.0, 0.5)
				fx.text(player.position, "PORTAL OPEN", C.ORCHID)
				Sfx.play("portal")
				_shake = maxf(_shake, 0.3)
	for h in hearts:
		if not h.collected and player.hp < player.max_hp and player.position.distance_to(h.position) < Heart.PICKUP_PX:
			h.collect()
			player.hp += 1
			hud.set_hp(player.hp, player.max_hp)
			fx.burst(h.position + Vector2(0, -8), C.PINK, 12, 110.0, 0.4)
			Sfx.play("heal")


## Boost pads, levers, checkpoints and gates.
func _check_mechanics() -> void:
	var push := level.boost_at(player.position)
	if push != Vector2.ZERO and player.boost(push, float(tuning["boost_speed"])):
		Sfx.play("boost")
		fx.burst(player.position, C.GOLD, 8, 90.0, 0.3)
	# A lever is pulled by stepping onto it; step off and back on to pull it again.
	var lever := level.lever_at(player.position)
	if lever != -1 and lever != _on_lever:
		_pull_lever(lever)
	_on_lever = lever
	var cp := level.checkpoint_at(player.position)
	if cp != -1 and cp != _checkpoint:
		_checkpoint = cp
		_respawn_at = level.checkpoints[cp]
		_respawn_gates = level.gate_state()
		if not level.checkpoint_lit[cp]:
			level.checkpoint_lit[cp] = true
			Sfx.play("checkpoint")
			fx.burst(_respawn_at + Vector2(4, -14), C.GOLD, 14, 120.0, 0.5)
			fx.text(_respawn_at, "CHECKPOINT", C.GOLD)
	var bodies: Array = [player.position]
	for e in enemies:
		if e is CharacterBody2D:
			bodies.append(e.position)
	level.update_gates(bodies)


func _pull_lever(index: int) -> void:
	level.toggle_gates()
	Sfx.play("lever")
	_shake = maxf(_shake, 0.25)
	var at := level.cell_center(level.levers[index])
	fx.ring(at, C.GOLD, 26.0, 0.35)
	for g in level.gates:
		fx.ring(level.cell_center(g["cell"]), C.STONE_LIGHT, 22.0, 0.35)
		fx.burst(level.cell_center(g["cell"]), C.STONE_LIGHT, 6, 70.0, 0.3)
	fx.text(at, "GATES FLIPPED", C.SAND_LIGHT)


func _check_portal() -> void:
	if player.position.distance_to(portal.position) >= PORTAL_PX:
		return
	if not portal.is_open:
		portal.nudge()
		return
	_exit()


func _check_damage() -> void:
	if player.is_invulnerable():
		return
	for h in level.hazards:
		if h.grow(-6.0).has_point(player.position):
			_hurt(h.get_center())
			return
	var spike: Variant = level.raised_spike_at(player.position)
	if spike != null:
		_hurt(spike)
		return
	for e in enemies:
		if not e.get("awake"):
			continue
		var reach := WARDEN_HIT_PX if e == warden else float(e.call("touch_radius"))
		if player.position.distance_to(e.position) < reach:
			if _hurt(e.position) and e.has_method("on_hit_player"):
				e.call("on_hit_player")
			return
	for b: Node2D in _bolts.get_children():
		if b.is_queued_for_deletion():
			continue
		if player.position.distance_to(b.position + Vector2(0, 8)) < Bolt.HIT_PX + 4.0:
			fx.burst(b.position, C.PINK, 8, 90.0, 0.3)
			b.queue_free()
			_hurt(b.position)
			return


func _fire_bolt(origin: Vector2, direction: Vector2) -> void:
	if state != State.PLAYING:
		return
	var b := Bolt.new()
	b.level = level
	b.position = origin
	b.velocity = direction * float(tuning["bolt_speed"])
	_bolts.add_child(b)
	Sfx.play("shoot")


## The Warden's slam into a wall (or a shut gate) bursts into a ring of bolts (room_tuning.burst_count).
func _on_warden_slam() -> void:
	Sfx.play("slam")
	_shake = maxf(_shake, 0.45)
	fx.burst(warden.position, C.STONE_LIGHT, 12, 130.0, 0.35)
	var n := int(tuning["burst_count"])
	var offset := _rng.randf() * TAU
	for i in n:
		_fire_bolt(warden.position + Vector2(0, -12), Vector2.from_angle(offset + TAU * float(i) / float(maxi(1, n))))


func _hurt(source: Vector2) -> bool:
	if not player.take_hit(source):
		return false
	hits += 1
	hud.set_hp(player.hp, player.max_hp)
	Sfx.play("hurt")
	_shake = maxf(_shake, 0.6)
	fx.burst(player.position + Vector2(0, -10), C.RED, 12, 150.0, 0.4)
	_freeze = 0.06
	_world.process_mode = Node.PROCESS_MODE_DISABLED
	if player.hp <= 0:
		_die()
	return true


func _die() -> void:
	state = State.DYING
	deaths += 1
	player_died.emit(deaths)
	Sfx.play("death")
	fx.burst(player.position + Vector2(0, -8), C.SAND_LIGHT, 26, 190.0, 0.7, 3.0)
	_shake = 1.0
	for e in enemies:
		e.call("sleep")
	await get_tree().create_timer(1.0).timeout
	if not is_inside_tree() or state != State.DYING:
		return
	for b in _bolts.get_children():
		b.queue_free()
	# Everyone goes home and wakes again as the hero comes near; gates go back to the checkpoint's state.
	for e in enemies:
		if e == warden:
			warden.reset_to(e.get_meta("home", warden.position))
		else:
			e.call("reset")
	_woken.clear()
	_grace = 1.2
	level.restore_gates(_respawn_gates)
	player.respawn(_respawn_at)
	_on_lever = level.lever_at(_respawn_at)
	hud.set_hp(player.hp, player.max_hp)
	fx.ring(_respawn_at, C.STONE_LIGHT, 30.0, 0.4)
	_update_camera(0.0, true)
	state = State.PLAYING
	player.controls_enabled = true


func _exit() -> void:
	if state == State.EXITED:
		return
	state = State.EXITED
	player.controls_enabled = false
	player.velocity = Vector2.ZERO
	player.set_physics_process(false)
	for e in enemies:
		e.call("sleep")
	for b in _bolts.get_children():
		b.queue_free()
	Sfx.play("exit")
	fx.burst(portal.position + Vector2(0, -6), C.ORCHID, 30, 170.0, 0.7)
	_shake = maxf(_shake, 0.35)
	completed.emit(elapsed, deaths, collected)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(player, "position", portal.position + Vector2(0, -2), 0.3)
	tw.tween_property(player, "scale", Vector2(0.1, 0.1), 0.4)
	tw.tween_property(player, "modulate:a", 0.0, 0.4)


# --- Camera -----------------------------------------------------------------------------------------------

## Follows the hero horizontally: a small dead zone, a look-ahead in the direction he runs, eased, and
## clamped to the room (a one-screen room never moves). `snap` jumps straight there.
func _update_camera(delta: float, snap := false) -> void:
	if camera == null or level == null or not follow:
		return
	var width := level.bounds().size.x
	var half := C.BASE_SIZE.x * 0.5
	if width <= C.BASE_SIZE.x:
		view_x = width * 0.5
	else:
		var focus := player.position.x + clampf(player.velocity.x * CAM_LOOKAHEAD, -CAM_LOOKAHEAD_MAX, CAM_LOOKAHEAD_MAX)
		var target := view_x
		if snap:
			target = player.position.x
		elif focus > view_x + CAM_DEADZONE:
			target = focus - CAM_DEADZONE
		elif focus < view_x - CAM_DEADZONE:
			target = focus + CAM_DEADZONE
		target = clampf(target, half, width - half)
		view_x = target if snap else lerpf(view_x, target, 1.0 - exp(-delta * CAM_FOLLOW))
	camera.position = Vector2(roundf(view_x), level.bounds().get_center().y)


func _update_shake(delta: float) -> void:
	if camera == null:
		return
	_shake = maxf(0.0, _shake - delta * 1.8)
	camera.offset = Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * _shake * _shake * 7.0


# --- Live tuning ----------------------------------------------------------------------------------------

func _on_flag_changed(flag: String, _old_value: Variant, _new_value: Variant) -> void:
	if flag == "dash_enabled":
		player.dash_enabled = Liveforge.is_enabled("dash_enabled", true)
		return
	if flag != "room_tuning" and flag != "difficulty":
		return
	var new_difficulty := Rooms.difficulty_of(Liveforge.get_value("difficulty", "normal"))
	var new_tuning := Rooms.tuning_for(room_id, Liveforge.get_json("room_tuning", {}), new_difficulty)
	var notes := Rooms.tuning_changes(tuning, new_tuning)
	if new_difficulty != difficulty:
		notes.insert(0, "Patch: difficulty %s → %s" % [difficulty, new_difficulty])
		hud.set_room("Room %d · %s%s" % [room_number, title, "  ·  HARD" if new_difficulty == "hard" else ""])
	difficulty = new_difficulty
	tuning = new_tuning
	_apply_tuning()
	for line in notes:
		print("[PatchDay] %s: %s" % [room_id, line])
		if Liveforge.is_enabled("patch_notes_enabled", true):
			hud.toast(line)
