extends Node2D
## Patch Day, room 1: grab the crystal key, reach the portal, avoid the boss and the spikes.
##
## Onboarding (the T1 experiment, see experiments/onboarding/PREREGISTRATION.md):
##  - waits for Liveforge.flags_ready (3 s timeout), then reads Liveforge.variant("onboarding_style");
##    "learn_by_doing" → contextual prompts, anything else ("control", "") → the guided panel;
##  - calls Liveforge.expose("onboarding_style") on the first frame the onboarding is on screen, and
##    Liveforge.expose("aa_check") at the same moment (an A/A check the game never reads).
## Live tuning: Player/Boss carry metadata/_liveforge_bindings ({"speed": "player_speed"/"boss_speed"}),
## so the Liveforge runtime sets their `speed` live; flag_changed shows a patch-note toast.
## Events are sent by main.gd from the `completed` / `player_died` signals. Sounds: sfx.gd (no-op in bot mode).

signal completed(seconds: float, deaths: int)
signal player_died(deaths: int)

const C := preload("res://demo/patch_day/pd_const.gd")
const Level := preload("res://demo/patch_day/level.gd")
const Hud := preload("res://demo/patch_day/hud.gd")
const Onboarding := preload("res://demo/patch_day/onboarding.gd")
const Fx := preload("res://demo/patch_day/fx.gd")
const Crystal := preload("res://demo/patch_day/crystal.gd")
const Portal := preload("res://demo/patch_day/portal.gd")
const Player := preload("res://demo/patch_day/player.gd")
const Boss := preload("res://demo/patch_day/boss.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")

const FEATURE := "onboarding_style"
## A/A check on the same traffic: exposed at the same moment as FEATURE, never read or branched on,
## so both of its arms are identical by construction (Flagsmith buckets; we check split and metric).
const AA_FEATURE := "aa_check"
const LEARN_BY_DOING := "learn_by_doing"
const GUIDED := "guided"
const FLAGS_TIMEOUT_SEC := 3.0
const BOSS_HIT_PX := 20.0
const PICKUP_PX := 18.0
const PORTAL_PX := 18.0
## Player-visible flags that get a patch-note toast when they change live.
const PATCH_NOTE_FLAGS := {"boss_speed": "boss speed", "player_speed": "player speed", "dash_enabled": "dash"}

enum State { LOADING, ONBOARDING, PLAYING, DYING, EXITED }

## Replays after the first clear: no onboarding, no exposure, no events.
var practice := false
## Tests/QA only: force "guided" or "learn_by_doing" without reading the flag. Disables the exposure.
var forced_style := ""
var style := ""
var style_forced := false
var exposed := false
var state := State.LOADING
var deaths := 0
## Times the player was hurt (read by main.gd for the "No hits" star; nothing here uses it).
var hits := 0
## Seconds from the player's first input (time keeps running through deaths).
var elapsed := 0.0
var started := false
var has_key := false

var level: Level
var hud: Hud
var onboarding: Onboarding
var fx: Fx
var crystal: Crystal
var portal: Portal
var camera: Camera2D

@onready var world: Node2D = $World
@onready var player: Player = $World/Player
@onready var boss: Boss = $World/Boss

var _idle := 0.0
var _shake := 0.0
var _freeze := 0.0
var _values := {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	level = Level.new()
	add_child(level)
	move_child(level, 0)
	crystal = Crystal.new()
	crystal.name = "Crystal"
	crystal.position = level.crystal_pos
	world.add_child(crystal)
	portal = Portal.new()
	portal.name = "Portal"
	portal.position = level.portal_pos
	world.add_child(portal)
	fx = Fx.new()
	fx.name = "Fx"
	world.add_child(fx)
	player.position = level.spawn
	boss.position = level.boss_spawn
	boss.level = level
	boss.target = player
	player.dashed.connect(_on_player_dashed)
	boss.windup_started.connect(func() -> void: Sfx.play("windup"))
	boss.charge_started.connect(func() -> void: fx.burst(boss.position, C.SAND_LIGHT, 8, 70.0, 0.3))
	boss.slammed.connect(func() -> void:
		Sfx.play("slam")
		_shake = maxf(_shake, 0.35)
		fx.burst(boss.position + boss.velocity.normalized() * 14.0, C.STONE_LIGHT, 10, 120.0, 0.35))

	camera = Camera2D.new()
	camera.position = level.bounds().get_center()
	add_child(camera)
	camera.make_current()
	_add_vignette()
	hud = Hud.new()
	add_child(hud)
	hud.set_hp(player.max_hp, player.max_hp)
	onboarding = Onboarding.new()
	add_child(onboarding)

	Liveforge.flag_changed.connect(_on_flag_changed)
	world.process_mode = Node.PROCESS_MODE_DISABLED
	_begin.call_deferred()


func _begin() -> void:
	if not Liveforge.is_ready():
		hud.show_loading(true)
		var timer := get_tree().create_timer(FLAGS_TIMEOUT_SEC, true, false, true)
		while not Liveforge.is_ready() and timer.time_left > 0.0:
			await get_tree().process_frame
			if not is_inside_tree():
				return
		hud.show_loading(false)
		if not Liveforge.is_ready():
			Liveforge.flags_ready.connect(_snapshot_values, CONNECT_ONE_SHOT)
	_snapshot_values()
	player.dash_enabled = Liveforge.is_enabled("dash_enabled", true)
	if practice:
		_start_play()
		return
	style = _pick_style()
	if style == LEARN_BY_DOING:
		onboarding.start_learn_by_doing()
		_start_play()
	else:
		state = State.ONBOARDING
		onboarding.dismissed.connect(_start_play, CONNECT_ONE_SHOT)
		onboarding.show_guided(player.dash_enabled)
	# Exposure: the first frame on which the onboarding is actually on screen.
	await get_tree().process_frame
	if is_inside_tree():
		_expose()


func _pick_style() -> String:
	var forced := forced_style if not forced_style.is_empty() else C.user_arg("--patch-day-onboarding")
	if forced == GUIDED or forced == LEARN_BY_DOING:
		style_forced = true
		print("[PatchDay] Onboarding forced to '%s'; no exposure is recorded." % forced)
		return forced
	return LEARN_BY_DOING if Liveforge.variant(FEATURE) == LEARN_BY_DOING else GUIDED


func _expose() -> void:
	if exposed or style_forced:
		return
	exposed = true
	var recorded := Liveforge.expose(FEATURE)
	var aa_recorded := Liveforge.expose(AA_FEATURE)
	print("[PatchDay] onboarding shown; exposure %s, A/A exposure %s" % [
		"recorded" if recorded else "not recorded (no running experiment for this identity, or flags not live)",
		"recorded" if aa_recorded else "not recorded"])


func _start_play() -> void:
	if state == State.EXITED:
		return
	state = State.PLAYING
	world.process_mode = Node.PROCESS_MODE_INHERIT
	player.controls_enabled = true


# --- Game loop --------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	_update_shake(delta)
	if state != State.PLAYING and state != State.DYING:
		return
	if started:
		elapsed += delta
		hud.set_time(elapsed)
	if _freeze > 0.0:
		_freeze -= delta
		if _freeze <= 0.0:
			world.process_mode = Node.PROCESS_MODE_INHERIT
		return
	if state != State.PLAYING:
		return
	var inp := player.last_input
	if not started and (inp.length() > 0.2 or player.dash_pressed_once):
		started = true
		boss.wake(0.35)
	_idle = 0.0 if inp.length() > 0.2 else _idle + delta
	_check_crystal()
	_check_portal()
	if state == State.PLAYING:
		_check_hazards()
		_check_boss()
	if style == LEARN_BY_DOING and not practice and state == State.PLAYING:
		onboarding.tick_learn_by_doing({
			"moved": player.moved_distance,
			"boss_dist": player.position.distance_to(boss.position) if boss.awake else INF,
			"crystal_dist": player.position.distance_to(crystal.position),
			"idle": _idle,
			"has_key": has_key,
			"dash_on": player.dash_enabled,
			"crystal_screen": crystal.position + C.SCREEN_OFFSET,
			"portal_screen": portal.position + C.SCREEN_OFFSET,
		})


func _check_hazards() -> void:
	if player.is_invulnerable():
		return
	for h in level.hazards:
		if h.grow(-6.0).has_point(player.position):
			_hurt(h.get_center())
			return


func _check_boss() -> void:
	if not boss.awake or player.is_invulnerable():
		return
	if player.position.distance_to(boss.position) < BOSS_HIT_PX:
		if _hurt(boss.position):
			boss.on_hit_player()


func _check_crystal() -> void:
	if has_key or crystal.collected:
		return
	if player.position.distance_to(crystal.position) < PICKUP_PX:
		has_key = true
		crystal.collect()
		portal.open()
		Sfx.play("pickup")
		Sfx.play("portal")
		hud.set_key(true)
		fx.burst(crystal.position + Vector2(0, -8), C.CYAN, 22, 170.0, 0.55)
		fx.burst(crystal.position + Vector2(0, -8), C.WHITE, 8, 110.0, 0.4)
		fx.ring(crystal.position + Vector2(0, -8), C.CYAN, 34.0)
		fx.ring(portal.position, C.ORCHID, 40.0, 0.5)
		_shake = maxf(_shake, 0.3)


func _check_portal() -> void:
	if player.position.distance_to(portal.position) >= PORTAL_PX:
		return
	if not has_key:
		portal.nudge()
		return
	_exit()


func _hurt(source: Vector2) -> bool:
	if not player.take_hit(source):
		return false
	hits += 1
	hud.set_hp(player.hp, player.max_hp)
	Sfx.play("hurt")
	_shake = maxf(_shake, 0.6)
	fx.burst(player.position + Vector2(0, -10), C.RED, 12, 150.0, 0.4)
	fx.burst(player.position + Vector2(0, -10), C.WHITE, 5, 90.0, 0.25)
	_freeze = 0.06
	world.process_mode = Node.PROCESS_MODE_DISABLED
	if player.hp <= 0:
		_die()
	return true


func _die() -> void:
	state = State.DYING
	deaths += 1
	player_died.emit(deaths)
	Sfx.play("death")
	fx.burst(player.position + Vector2(0, -8), C.SAND_LIGHT, 26, 190.0, 0.7, 3.0)
	fx.ring(player.position, C.RED, 36.0, 0.45)
	_shake = 1.0
	boss.sleep()
	await get_tree().create_timer(1.0).timeout
	if not is_inside_tree() or state != State.DYING:
		return
	fx.burst(boss.position + Vector2(0, -14), C.INK, 12, 90.0, 0.4, 3.0)
	player.respawn(level.spawn)
	boss.reset_to(level.boss_spawn)
	boss.wake(1.2)
	hud.set_hp(player.hp, player.max_hp)
	fx.ring(level.spawn, C.STONE_LIGHT, 30.0, 0.4)
	state = State.PLAYING
	player.controls_enabled = true


func _exit() -> void:
	state = State.EXITED
	player.controls_enabled = false
	player.velocity = Vector2.ZERO
	player.set_physics_process(false)
	boss.sleep()
	onboarding.clear_prompts()
	Sfx.play("exit")
	fx.burst(portal.position + Vector2(0, -6), C.ORCHID, 30, 170.0, 0.7)
	fx.ring(portal.position, C.WHITE, 44.0, 0.5)
	_shake = maxf(_shake, 0.35)
	completed.emit(elapsed, deaths)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(player, "position", portal.position + Vector2(0, -2), 0.3)
	tw.tween_property(player, "scale", Vector2(0.1, 0.1), 0.4)
	tw.tween_property(player, "modulate:a", 0.0, 0.4)


func _on_player_dashed() -> void:
	Sfx.play("dash")
	fx.burst(player.position, C.SAND_LIGHT, 6, 60.0, 0.3)


func _update_shake(delta: float) -> void:
	if camera == null:
		return
	_shake = maxf(0.0, _shake - delta * 1.8)
	var amount := _shake * _shake * 7.0
	camera.offset = Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * amount


func _add_vignette() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	layer.name = "Vignette"
	var grad := Gradient.new()
	grad.set_color(0, Color(C.INK, 0.0))
	grad.set_color(1, Color(C.INK, 0.55))
	grad.add_point(0.6, Color(C.INK, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.05, 0.5)
	tex.width = 128
	tex.height = 72
	var rect := TextureRect.new()
	rect.texture = tex
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.size = Vector2(C.BASE_SIZE)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(rect)
	add_child(layer)


# --- Patch notes ---------------------------------------------------------------------------------------------

func _snapshot_values() -> void:
	_values = {
		"boss_speed": boss.speed,
		"player_speed": player.speed,
		"dash_enabled": Liveforge.is_enabled("dash_enabled", true),
	}


## Bindings are applied before flag_changed fires, so the nodes already hold the new values.
func _on_flag_changed(flag: String, _old_value: Variant, _new_value: Variant) -> void:
	if not PATCH_NOTE_FLAGS.has(flag):
		return
	var now: Variant
	match flag:
		"boss_speed":
			now = boss.speed
		"player_speed":
			now = player.speed
		"dash_enabled":
			now = Liveforge.is_enabled("dash_enabled", true)
			player.dash_enabled = now
	var before: Variant = _values.get(flag)
	_values[flag] = now
	if before == null or before == now or not Liveforge.is_enabled("patch_notes_enabled", true):
		return
	var text := ""
	if flag == "dash_enabled":
		text = "Patch: dash %s" % ("enabled" if now else "disabled")
	else:
		text = "Patch: %s %s → %s" % [PATCH_NOTE_FLAGS[flag], C.fmt_num(before), C.fmt_num(now)]
	hud.toast(text)
	print("[PatchDay] " + text)
