extends Node2D
## Patch Day rooms 2+ (after the onboarding room): collect every crystal to open the portal while
## dodging bats, slimes, casters' bolts and the Warden. The built-in rooms run three screens wide, in
## chambers: the camera follows the hero and scrolls the map as he heads right (or back left).
## Enemies wake as the hero comes near, so nothing acts off-screen. Boost pads launch the hero along
## their lane, levers flip every gate in the room, sprint potions speed him up, and the last
## checkpoint touched is where he respawns (with the gates as they were then).
## Kinds of map (rooms.gd "kind"): "wide" scrolls sideways; "tall" also scrolls up and down; "dark"
## lights only a circle around the hero (room_tuning.vision_px); "collapse" crumbles from the left at
## room_tuning.collapse_speed and kills on contact (it never swallows a crystal still to collect).
## The first time something new comes on screen, the room freezes for a "NEW!" card (tips.gd).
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
const Tips := preload("res://demo/patch_day/tips.gd")
const SprintPotion := preload("res://demo/patch_day/sprint_potion.gd")
const Ghost := preload("res://demo/patch_day/enemies/ghost.gd")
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
## Enemies wake when the hero is this close horizontally (a little more than half a screen)...
const WAKE_PX := 360.0
## ...and vertically (matters in tall rooms).
const WAKE_PY := 240.0
## The camera holds still while the hero is within this distance of the screen centre...
const CAM_DEADZONE := 40.0
## ...and leads him by this many seconds of his horizontal speed (capped), so the map shifts ahead.
const CAM_LOOKAHEAD := 0.25
const CAM_LOOKAHEAD_MAX := 96.0
const CAM_FOLLOW := 7.0
const CAM_DEADZONE_Y := 28.0
## The collapse starts this long after the hero first moves (and after each respawn).
const COLLAPSE_GRACE_SEC := 2.0
## Between two "NEW!" cards the hero gets at least this much play; things just past the screen edge
## (TIP_AHEAD_PX) join the card that's showing, so they come in a few cards, not a stream of them.
const TIP_GAP_SEC := 4.0
const TIP_AHEAD_PX := 160.0
## It stops this far short of a crystal still to collect.
const COLLAPSE_CRYSTAL_GAP := 48.0
const DARK_SHADER := """
shader_type canvas_item;
uniform vec2 center;
uniform float radius = 120.0;
varying vec2 local_pos;
void vertex() { local_pos = VERTEX; }
void fragment() {
	float d = distance(local_pos, center);
	float a = smoothstep(radius * 0.5, radius, d);
	COLOR = vec4(0.035, 0.028, 0.06, 0.975 * a);
}
"""

enum State { PLAYING, DYING, EXITED }

## Set by main.gd before add_child.
var room_id := "hall"
var room_number := 2
## False stops the camera following the hero (the visual QA overview frames the whole room).
var follow := true
## The player's saved progress (main.gd passes its own and saves it when the room is cleared);
## first-time tips show only when it is set.
var stats: Dictionary = {}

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
## World position at the centre of the screen (read by the minimap).
var view_x := 0.0
var view_y := 0.0
## "wide", "tall", "dark" or "collapse" (rooms.gd).
var kind := "wide"
## Dark rooms: the cells the torch has lit so far (the minimap only shows these).
var explored := {}
## Collapse rooms: world x of the crumbling front (everything left of it is gone).
var collapse_x := 0.0

var level: Level
var hud: Hud
var fx: Fx
var portal: Portal
var player: Player
var warden: Boss
var camera: Camera2D
var crystals: Array = []
var hearts: Array = []
var sprints: Array = []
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
var _tip: Node
var _tip_check := 0.0
var _tip_gap := 0.0
var _dark: Node2D
var _dark_mat: ShaderMaterial
var _collapse: Node2D
var _collapse_wait := COLLAPSE_GRACE_SEC
var _t := 0.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	title = Rooms.title(room_id)
	kind = Rooms.kind(room_id)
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
	for p in level.sprints:
		var sp := SprintPotion.new()
		sp.position = p
		_world.add_child(sp)
		sprints.append(sp)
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
	if kind == "dark":
		_make_darkness()
	elif kind == "collapse":
		_collapse = Node2D.new()
		_collapse.name = "Collapse"
		_collapse.z_index = 30
		_collapse.draw.connect(_draw_collapse)
		add_child(_collapse)

	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	_update_camera(0.0, true)
	hud = Hud.new()
	add_child(hud)
	hud.set_hp(player.max_hp, player.max_hp)
	hud.set_crystals(0, crystals.size())
	hud.set_room("Room %d · %s%s" % [room_number, title, "  ·  HARD" if difficulty == "hard" else ""])
	if level.cols > C.COLS or level.rows > C.ROWS:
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
			"G":
				node = Ghost.new()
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
	_t += delta
	_update_shake(delta)
	_update_camera(delta)
	_update_darkness()
	if _collapse != null:
		_collapse.queue_redraw()
	if state == State.EXITED or _tip != null:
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
	_tip_check -= delta
	_tip_gap -= delta
	if _tip_check <= 0.0 and _tip_gap <= 0.0:
		_tip_check = 0.15
		if _show_new_tips():
			return
	if not started and (player.last_input.length() > 0.2 or player.dash_pressed_once):
		started = true
	if started:
		_grace = maxf(0.0, _grace - delta)
		_wake_nearby()
		_advance_collapse(delta)
	_check_pickups()
	_check_mechanics()
	_check_portal()
	if state == State.PLAYING:
		_check_damage()


## Wakes the enemies near the hero (all of them in a one-screen room).
func _wake_nearby() -> void:
	var one_screen := level.cols <= C.COLS and level.rows <= C.ROWS
	var tall := level.rows > C.ROWS
	for e in enemies:
		if _woken.has(e):
			continue
		var d: Vector2 = (e.get_meta("home", e.position) as Vector2) - player.position
		if one_screen or (absf(d.x) < WAKE_PX and (not tall or absf(d.y) < WAKE_PY)):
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
	for sp in sprints:
		if not sp.collected and player.position.distance_to(sp.position) < SprintPotion.PICKUP_PX:
			sp.collect()
			player.sprint(SprintPotion.SECONDS)
			fx.burst(sp.position + Vector2(0, -8), SprintPotion.GREEN, 14, 130.0, 0.45)
			fx.text(player.position, "SPRINT!", SprintPotion.GREEN)
			Sfx.play("boost", 1.3)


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
	if _collapse != null:
		collapse_x = _collapse_limit(maxf(0.0, _respawn_at.x - 260.0))
		_collapse_wait = COLLAPSE_GRACE_SEC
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
	_update_camera_y(delta, snap)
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
		if _collapse != null:
			# The crumbling edge stays at the left of the screen: the view is pushed along with it.
			view_x = clampf(maxf(view_x, collapse_x + half - 40.0), half, width - half)
	camera.position = Vector2(roundf(view_x), roundf(view_y))


## Tall rooms follow the hero up and down too (same dead zone and look-ahead idea); others stay centred.
func _update_camera_y(delta: float, snap: bool) -> void:
	var height := level.bounds().size.y
	var half := C.BASE_SIZE.y * 0.5 - 4.0
	if height <= C.BASE_SIZE.y:
		view_y = height * 0.5
		return
	var focus := player.position.y + clampf(player.velocity.y * CAM_LOOKAHEAD, -64.0, 64.0)
	var target := view_y
	if snap:
		target = player.position.y
	elif focus > view_y + CAM_DEADZONE_Y:
		target = focus - CAM_DEADZONE_Y
	elif focus < view_y - CAM_DEADZONE_Y:
		target = focus + CAM_DEADZONE_Y
	target = clampf(target, half, height - half)
	view_y = target if snap else lerpf(view_y, target, 1.0 - exp(-delta * CAM_FOLLOW))


func _update_shake(delta: float) -> void:
	if camera == null:
		return
	_shake = maxf(0.0, _shake - delta * 1.8)
	camera.offset = Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * _shake * _shake * 7.0


# --- First-time tips ------------------------------------------------------------------------------------

## What's new on screen right now: shows a "NEW!" card (freezing the room) and returns true if any.
func _show_new_tips() -> bool:
	if stats.is_empty() or _freeze > 0.0:
		return false
	if not stats.has("tips_seen") or not (stats["tips_seen"] is Array):
		stats["tips_seen"] = []
	if Tips.unseen(_visible_features(), stats["tips_seen"]).is_empty():
		return false
	var fresh := Tips.unseen(_visible_features(TIP_AHEAD_PX), stats["tips_seen"])
	var show: Array[String] = []
	for id in fresh:
		if show.size() < Tips.MAX_ROWS:
			show.append(id)
			stats["tips_seen"].append(id)
	_tip = Tips.new()
	_tip.ids = show
	_tip.closed.connect(_on_tip_closed)
	add_child(_tip)
	_world.process_mode = Node.PROCESS_MODE_DISABLED
	level.process_mode = Node.PROCESS_MODE_DISABLED
	return true


func _on_tip_closed() -> void:
	_tip = null
	_tip_gap = TIP_GAP_SEC
	level.process_mode = Node.PROCESS_MODE_INHERIT
	if _freeze <= 0.0:
		_world.process_mode = Node.PROCESS_MODE_INHERIT


## Tip ids for the kind of room and everything inside the camera view (plus `ahead` px around it).
func _visible_features(ahead := 0.0) -> Array:
	var out: Array = []
	if kind != "wide":
		out.append(kind)
	var view := Rect2(view_x - C.BASE_SIZE.x * 0.5, view_y - C.BASE_SIZE.y * 0.5, C.BASE_SIZE.x, C.BASE_SIZE.y).grow(ahead - 20.0)
	if kind == "dark":
		view = Rect2(player.position - Vector2.ONE * float(tuning["vision_px"]), Vector2.ONE * float(tuning["vision_px"]) * 2.0).grow(ahead * 0.5)
	for e in enemies:
		if view.has_point(e.position):
			var script: Script = e.get_script()
			if script == Bat:
				out.append("bat")
			elif script == Slime:
				out.append("slime")
			elif script == Caster:
				out.append("caster")
			elif script == Ghost:
				out.append("ghost")
			elif e == warden:
				out.append("warden")
	for r in level.timed:
		if view.has_point(r.get_center()):
			out.append("spikes")
			break
	for h in hearts:
		if not h.collected and view.has_point(h.position):
			out.append("heart")
			break
	for sp in sprints:
		if not sp.collected and view.has_point(sp.position):
			out.append("sprint")
			break
	for cell: Vector2i in level.boosts:
		if view.has_point(level.cell_center(cell)):
			out.append("boost")
			break
	for g in level.gates:
		if view.has_point(level.cell_center(g["cell"])):
			out.append("gate")
			break
	for cell in level.levers:
		if view.has_point(level.cell_center(cell)):
			out.append("gate")
			break
	for p in level.checkpoints:
		if view.has_point(p):
			out.append("checkpoint")
			break
	return out


# --- Darkness ---------------------------------------------------------------------------------------------

## Dark rooms: a world-space veil with a soft hole around the hero. Crystals, the portal, bolts, sparks
## and ghosts are drawn above it, so they glow in the dark.
func _make_darkness() -> void:
	_dark = Node2D.new()
	_dark.name = "Darkness"
	_dark.z_index = 30
	_dark_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = DARK_SHADER
	_dark_mat.shader = sh
	_dark.material = _dark_mat
	var area := level.bounds().grow(480.0)
	_dark.draw.connect(func() -> void: _dark.draw_rect(area, Color.WHITE))
	add_child(_dark)
	for c in crystals:
		c.z_index = 35
	portal.z_index = 35
	_bolts.z_index = 36
	fx.z_index = 37
	for e in enemies:
		if e.get_script() == Ghost:
			e.z_index = 35


func _update_darkness() -> void:
	if _dark_mat == null:
		return
	var r := float(tuning["vision_px"]) * (1.0 + 0.025 * sin(_t * 9.0) + 0.015 * sin(_t * 23.0))
	_dark_mat.set_shader_parameter("center", player.position + Vector2(0, -8))
	_dark_mat.set_shader_parameter("radius", r)
	# The minimap fills in what the torch has lit.
	var reach := int(ceil(float(tuning["vision_px"]) * 0.7 / C.CELL))
	var at := level.world_to_cell(player.position)
	for y in range(at.y - reach, at.y + reach + 1):
		for x in range(at.x - reach, at.x + reach + 1):
			explored[Vector2i(x, y)] = true


# --- Collapse ---------------------------------------------------------------------------------------------

func _advance_collapse(delta: float) -> void:
	if _collapse == null:
		return
	if _collapse_wait > 0.0:
		_collapse_wait -= delta
		return
	collapse_x = _collapse_limit(collapse_x + float(tuning["collapse_speed"]) * delta)
	_shake = maxf(_shake, 0.12)
	if player.position.x < collapse_x + 10.0 and not player.dead:
		player.crush()
		hits += 1
		hud.set_hp(0, player.max_hp)
		Sfx.play("slam")
		_shake = 1.0
		fx.burst(player.position + Vector2(0, -8), C.STONE_LIGHT, 24, 180.0, 0.6, 3.0)
		_die()


## The front never passes a crystal still to collect (so a missed one is never lost for good).
func _collapse_limit(x: float) -> float:
	for c in crystals:
		if not c.collected:
			x = minf(x, c.position.x - COLLAPSE_CRYSTAL_GAP)
	return maxf(x, 0.0)


func _draw_collapse() -> void:
	var b := level.bounds()
	var edge := collapse_x
	if edge <= 0.0:
		return
	# The void, a jagged crumbling edge, and rocks tumbling off it.
	_collapse.draw_rect(Rect2(b.position.x - 480.0, b.position.y - 480.0, edge + 480.0, b.size.y + 960.0), Color(0.03, 0.02, 0.05))
	var pts := PackedVector2Array()
	var step := 16.0
	var y := b.position.y - 32.0
	while y <= b.end.y + 32.0:
		var jag := 10.0 * sin(y * 0.21 + _t * 3.0) + 6.0 * sin(y * 0.53 - _t * 5.0)
		pts.append(Vector2(edge + jag, y))
		y += step
	pts.append(Vector2(edge - 60.0, b.end.y + 32.0))
	pts.append(Vector2(edge - 60.0, b.position.y - 32.0))
	# A red danger glow just ahead of the edge, pulsing.
	var pulse := 0.5 + 0.5 * sin(_t * 7.0)
	for i in 5:
		_collapse.draw_rect(Rect2(edge + 6.0 + i * 10.0, b.position.y - 480.0, 10.0, b.size.y + 960.0), Color(C.RED, (0.16 - i * 0.03) * (0.7 + 0.3 * pulse)))
	_collapse.draw_colored_polygon(pts, Color(0.03, 0.02, 0.05))
	for i in pts.size() - 3:
		_collapse.draw_line(pts[i], pts[i + 1], C.INK, 7.0)
		_collapse.draw_line(pts[i], pts[i + 1], C.RED if i % 3 == 0 else C.SAND_DARK, 3.0)
	for i in 14:
		var k := fposmod(_t * 0.9 + i * 0.137, 1.0)
		var rx := edge - 6.0 + fposmod(i * 37.0, 30.0) - 15.0 * k
		var ry := b.position.y + fposmod(i * 71.0, b.size.y) + k * 60.0
		var sz := 3.0 + float(i % 3) * 2.0
		_collapse.draw_rect(Rect2(rx, ry, sz, sz), Color(C.STONE if i % 2 else C.SAND_DARK, 1.0 - k))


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
