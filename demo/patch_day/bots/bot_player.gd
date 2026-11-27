extends RefCounted
## Blind bot controller for the Patch Day crowd (Track 1), model v2 (see experiments/onboarding/BOT_MODEL.md).
##
## It sees only the observation built by demo/patch_day/bot_api.gd from what is on screen, and answers
## with an action. It has no access to the scene tree, flags, experiment assignment or game internals;
## test/unit/test_patch_day_bot_blind.gd fails the build if this folder ever mentions them.
## Principle: information symmetry. The bot acts only on what it has read on screen.
##
## Each step:
##  1. Perceive the world with the profile's reaction delay (its own avatar with no delay).
##  2. Read visible text at `reading_speed` words/s; text that disappears before it is read is lost.
##     Read text mentioning the crystal or portal sets `knows_goal`; mentioning dashing sets `knows_dash`.
##  3. A modal panel is confirmed once it is read.
##  4. Knowing the goal: plan with A* to the crystal, then the portal. Not knowing it: walk to random
##     reachable spots (a new one every few seconds), and with probability `curiosity` per second head
##     for the visible crystal anyway. Always steer around the boss, with motor noise and hesitations;
##     dash away from a close boss only if `knows_dash`.
##  5. One patience clock: progress is getting PROGRESS_PX closer to a known goal, or picking up the
##     crystal. Reading, exploring and respawning are not progress. Quit after `patience` s without it.

const Profiles := preload("res://demo/patch_day/bots/bot_profiles.gd")
const Nav := preload("res://demo/patch_day/bots/bot_nav.gd")
const REPLAN_SEC := 0.2
const RECONFIRM_SEC := 0.6
const DASH_GAP_SEC := 0.9

var seed_text := ""
var profile := {}
var knows_goal := false
var knows_dash := false
var clock := 0.0
## Where the bot is heading: "crystal", "portal" (known goal), "curious" or "explore".
var heading := ""

var _rng := RandomNumberGenerator.new()
var _explore_rng := RandomNumberGenerator.new()
var _history: Array = []
var _nav := Nav.new()
var _reading := {}
var _read := {}
var _started := false
var _last_confirm := -10.0
var _progress_at := 0.0
var _best := INF
var _baseline_pending := true
var _saw_crystal := false
var _curious := false
var _explore_target := Vector2.ZERO
var _explore_left := 0.0
var _path := PackedVector2Array()
var _replan := 0.0
var _noise := Vector2.ZERO
var _noise_left := 0.0
var _pause_left := 0.0
var _last_dash := -10.0


func _init(identity_seed := "") -> void:
	seed_text = identity_seed
	profile = Profiles.sample(identity_seed)
	_rng.seed = Profiles.seed_for(identity_seed + "/motor")
	_explore_rng.seed = Profiles.seed_for(identity_seed + "/explore")


## obs: see bot_api.gd. Returns {move: Vector2, dash: bool, confirm: bool, quit: bool, reason: String}.
func step(obs: Dictionary, delta: float) -> Dictionary:
	clock += delta
	_history.append([clock, obs])
	var seen := _perceive()
	var out := {"move": Vector2.ZERO, "dash": false, "confirm": false, "quit": false, "reason": ""}
	if seen.is_empty():
		return out
	if not _started:
		_started = true
		_progress_at = clock
	var ui: Dictionary = seen.get("ui", {})
	_read_text(ui, delta)
	var patience: float = profile["patience"]

	if bool(ui.get("modal_open", false)):
		var text := str(ui.get("modal_text", ""))
		if _read.has(text):
			if clock - _last_confirm > RECONFIRM_SEC:
				out["confirm"] = true
				_last_confirm = clock
		elif clock - _progress_at >= patience:
			out["quit"] = true
			out["reason"] = "modal"
		return out
	if clock - _progress_at > patience:
		out["quit"] = true
		out["reason"] = "patience"
		return out
	if not bool(obs.get("player_visible", true)):
		return out

	var me: Vector2 = obs["player"]
	var boss: Vector2 = seen["boss"]
	var crystal_visible := seen.get("crystal") != null
	if _saw_crystal and not crystal_visible:
		_progress_at = clock
	_saw_crystal = crystal_visible
	if not _nav.built:
		_nav.build(seen["bounds"], seen["walls"], seen["hazards"])

	var goal := _choose_goal(seen, me, crystal_visible, delta)
	var threat_r: float = profile["threat_radius"]
	_replan -= delta
	if _replan <= 0.0 or _path.is_empty():
		_replan = REPLAN_SEC
		_path = _nav.find_path(me, goal, boss, threat_r)
	while _path.size() > 1 and me.distance_to(_path[0]) < 12.0:
		_path.remove_at(0)
	if knows_goal:
		var left := Nav.remaining(me, _path)
		if _baseline_pending:
			_baseline_pending = false
			_best = left
		elif left < _best - float(Profiles.SHARED["progress_px"]):
			_best = left
			_progress_at = clock

	var target: Vector2 = _path[0] if not _path.is_empty() else goal
	var dir := (target - me).normalized()
	var away := me - boss
	var d := away.length()
	if d < threat_r and d > 0.1:
		dir = (dir + away / d * (1.0 - d / threat_r) * 1.8).normalized()

	var noise: float = profile["input_noise"]
	_noise_left -= delta
	if _noise_left <= 0.0:
		_noise_left = _rng.randf_range(0.12, 0.45)
		_noise = Vector2.from_angle(_rng.randf() * TAU) * _rng.randf() * noise
	dir = (dir + _noise).normalized()
	if _pause_left > 0.0:
		_pause_left -= delta
		dir = Vector2.ZERO
	elif _rng.randf() < noise * 0.02:
		_pause_left = _rng.randf_range(0.1, 0.4)
	out["move"] = dir

	if knows_dash and d < float(profile["dash_trigger"]) and clock - _last_dash > DASH_GAP_SEC:
		out["dash"] = true
		_last_dash = clock
	return out


func _choose_goal(seen: Dictionary, me: Vector2, crystal_visible: bool, delta: float) -> Vector2:
	var kind := ""
	var goal := Vector2.ZERO
	if knows_goal:
		kind = "crystal" if crystal_visible else "portal"
		goal = seen["crystal"] if crystal_visible else seen["portal"]
	else:
		if not _curious and crystal_visible and _explore_rng.randf() < float(profile["curiosity"]) * delta:
			_curious = true
		if _curious and crystal_visible:
			kind = "curious"
			goal = seen["crystal"]
		else:
			_curious = false
			kind = "explore"
			_explore_left -= delta
			if heading != "explore" or _explore_left <= 0.0 or me.distance_to(_explore_target) < 16.0:
				_explore_target = _nav.random_free_point(_explore_rng)
				var span: Array = Profiles.SHARED["explore_retarget_sec"]
				_explore_left = _explore_rng.randf_range(float(span[0]), float(span[1]))
				_replan = 0.0
			goal = _explore_target
	if kind != heading:
		heading = kind
		_baseline_pending = true
		_replan = 0.0
	return goal


## The newest observation that is at least `reaction_delay` old ({} until one is).
func _perceive() -> Dictionary:
	var cutoff := clock - float(profile["reaction_delay"])
	while _history.size() > 1 and float(_history[1][0]) <= cutoff:
		_history.pop_front()
	return _history[0][1] if float(_history[0][0]) <= cutoff else {}


func _read_text(ui: Dictionary, delta: float) -> void:
	var visible: Array[String] = []
	if bool(ui.get("modal_open", false)):
		visible.append(str(ui.get("modal_text", "")))
	for p in ui.get("prompts", []):
		visible.append(str(p))
	for text in visible:
		if text.is_empty() or _read.has(text):
			continue
		var spent: float = float(_reading.get(text, 0.0)) + delta
		_reading[text] = spent
		if spent >= words(text) / float(profile["reading_speed"]):
			_read[text] = true
			_reading.erase(text)
			_learn(text)
	for text: String in _reading.keys():
		if not visible.has(text):
			_reading.erase(text)


func _learn(text: String) -> void:
	var lower := text.to_lower()
	for w: String in Profiles.SHARED["goal_words"]:
		if lower.contains(w):
			knows_goal = true
	for w: String in Profiles.SHARED["dash_words"]:
		if lower.contains(w):
			knows_dash = true


## Whitespace-separated tokens (so "Portal open — go!" is 4 words).
static func words(text: String) -> int:
	return text.replace("\n", " ").split(" ", false).size()
