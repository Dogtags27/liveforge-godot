extends Node
## Liveforge runtime: feature flags, live-tunable properties, player segments and A/B experiments
## from a self-hosted Flagsmith. Registered as the `Liveforge` autoload.
##
## Every getter is synchronous and never blocks a frame. A value resolves to the live flag, else the
## cached flag from the last session, else the `default` you pass in. `flags_ready` always fires once
## (live, cached or defaults), so games never hang waiting for the network.
##
##   if Liveforge.is_enabled("double_jump"): ...
##   var speed: float = Liveforge.get_value("player_speed", 220.0)
##   var style := Liveforge.variant("onboarding_style")   # read only
##   Liveforge.expose("onboarding_style")                 # where the variant is actually shown
##   Liveforge.track("room_1_complete")

signal flags_ready
signal flags_updated(changed: PackedStringArray)
signal flag_changed(name: String, old_value: Variant, new_value: Variant)
signal sync_failed(message: String)
signal events_delivered(accepted: int)
signal events_failed(code: int, message: String)

const S := preload("res://addons/liveforge/runtime/lf_settings.gd")
const U := preload("res://addons/liveforge/runtime/lf_util.gd")
const EventQueue := preload("res://addons/liveforge/runtime/lf_events.gd")
const Overlay := preload("res://addons/liveforge/runtime/lf_overlay.gd")

const DATA_DIR := "user://liveforge"
const CACHE_FILE := "user://liveforge/flags_cache.json"
const IDENTITY_FILE := "user://liveforge/identity.cfg"
## Written into exported builds by the editor's export plugin (first-launch defaults).
const BAKED_DEFAULTS_FILE := "res://liveforge_defaults.json"
## Written by the dock's "View as" (editor runs only, never exported): play as a persona with
## its traits and optional forced variants. Event tracking is OFF in preview so it can never
## contaminate a real experiment.
const VIEW_AS_FILE := "res://.godot/liveforge_view_as.json"
## Node metadata written by the inspector's "Bind to Flagsmith" button: {property: feature_name}.
const BIND_META := &"_liveforge_bindings"
const TRAIT_DEBOUNCE_SEC := 0.25

var api_url := ""
var environment_key := ""

var _identity := ""
var _traits := {}
var _dirty_traits := {}
## The traits carried by the request in flight: only these may be marked sent when it succeeds.
var _sending_traits := {}
var _flags := {}
var _raw_flags: Array = []
var _memo := {}
var _bindings := {}
var _ready_once := false
var _fresh := false
var _fetching := false
var _refetch_queued := false
var _failures := 0
var _last_sync_ms := 0
var _last_error := ""
var _base_interval := 60.0
var _use_cache := true
var _preview_label := ""
var _force_variants := {}
var _http: HTTPRequest
var _refresh_timer: Timer
var _debounce_timer: Timer
var _events: Node
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	# Keep syncing and delivering events even while the game pauses the tree.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	api_url = S.api_url()
	environment_key = S.environment_key()
	var overrides := _cmdline_overrides()
	if overrides.has("api_url"):
		api_url = S.normalize_url(str(overrides["api_url"]))
	if overrides.has("environment_key"):
		environment_key = str(overrides["environment_key"])
	_use_cache = not overrides.has("no_cache")
	var view_as := {} if overrides.has("identity") else _load_view_as()
	if not view_as.is_empty():
		_identity = str(view_as.get("identity", "persona-preview"))
		_preview_label = str(view_as.get("name", "preview"))
		var forced: Variant = view_as.get("force_variants", {})
		_force_variants = forced if forced is Dictionary else {}
		_use_cache = false
	elif overrides.has("identity"):
		_identity = str(overrides["identity"])
	else:
		_identity = _load_or_create_identity()
	_collect_auto_traits()
	for k: String in overrides.get("traits", {}):
		_traits[k] = overrides["traits"][k]
	var persona_traits: Variant = view_as.get("traits", {})
	if persona_traits is Dictionary:
		for k: String in persona_traits:
			_traits[k] = persona_traits[k]
	_dirty_traits = _traits.duplicate()

	_http = HTTPRequest.new()
	_http.timeout = 8.0
	_http.use_threads = not OS.has_feature("web")
	_http.request_completed.connect(_on_flags_response)
	add_child(_http)

	_events = EventQueue.new()
	_events.name = "Events"
	_events.events_url = api_url + "events"
	_events.request_headers = U.headers(environment_key)
	_events.enabled = bool(S.get_value(S.EVENTS_ENABLED)) and not environment_key.is_empty() and _preview_label.is_empty()
	_events.flush_interval = float(S.get_value(S.FLUSH_INTERVAL))
	_events.delivered.connect(events_delivered.emit)
	_events.delivery_failed.connect(events_failed.emit)
	add_child(_events)

	var hot := OS.is_debug_build() and bool(S.get_value(S.HOT_RELOAD_IN_DEBUG))
	_base_interval = float(S.get_value(S.DEV_REFRESH_INTERVAL if hot else S.REFRESH_INTERVAL))
	if overrides.has("refresh"):
		_base_interval = maxf(0.5, float(overrides["refresh"]))
	_refresh_timer = _make_timer(_on_refresh_timer)
	_debounce_timer = _make_timer(refresh)

	get_tree().node_added.connect(_on_node_added)

	# Debug builds only: F10 overlay (and the preview badge). Never in release exports.
	if OS.is_debug_build() and DisplayServer.get_name() != "headless":
		var overlay := Overlay.new()
		overlay.name = "Overlay"
		overlay.setup(self)
		add_child(overlay)

	if _use_cache:
		_load_cache()
	if not _preview_label.is_empty():
		print("[Liveforge] Previewing as '%s' (identity %s). Event tracking is off." % [_preview_label, _identity])
	if is_configured():
		refresh()
	else:
		push_warning("[Liveforge] Not configured: set Project Settings › Liveforge › Connection (or use the Liveforge dock › Import local stack). Using defaults.")
		_finish_first_sync()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and _ready_once and is_configured():
		refresh()


# --- Public API -----------------------------------------------------------------------------------

func is_configured() -> bool:
	return not api_url.is_empty() and not environment_key.is_empty()


## True once flags have arrived from Flagsmith in this session (not just from cache).
func is_live() -> bool:
	return _fresh


## True once `flags_ready` has fired (live, cached or defaults). Await `flags_ready` only if false.
func is_ready() -> bool:
	return _ready_once


## Name of the persona being previewed from the editor's "View as", or "" in normal runs.
func preview_persona() -> String:
	return _preview_label


func is_enabled(feature: String, default := false) -> bool:
	var f: Variant = _flags.get(feature)
	return default if f == null else bool(f["enabled"])


## Remote-config value converted to the type of `default` (int, float, bool, String, Color,
## Vector2/3, Dictionary, Array). Conversions are memoised per flag and type until the flag changes.
func get_value(feature: String, default: Variant = null) -> Variant:
	var f: Variant = _flags.get(feature)
	if f == null:
		return default
	var t := typeof(default)
	var per_flag: Dictionary = _memo.get(feature, {})
	if not per_flag.has(t):
		per_flag[t] = U.coerce(f["value"], default)
		_memo[feature] = per_flag
	var hit: Array = per_flag[t]
	return hit[1] if hit[0] else default


func get_json(feature: String, default: Variant = {}) -> Variant:
	return get_value(feature, default)


## The variant key Flagsmith serves this player ("control", "learn_by_doing", …), or "" when the
## flag is unknown or disabled. Flagsmith assigns variants as soon as an experiment exists, but a
## disabled flag (for example, an experiment not yet started) serves nothing, so show control for "".
func variant(feature: String) -> String:
	return U.served_variant(_flags.get(feature))


## Records that the player actually saw their variant. Call it where the variant is shown, not where
## it's read. Only counts when the flag is enabled, the player is enrolled in a running experiment,
## and the flags are fresh from the server. Returns true when an exposure was recorded.
func expose(feature: String) -> bool:
	var f: Variant = _flags.get(feature)
	if f == null or not _fresh or not f["enabled"] or not f["in_experiment"] or str(f["variant"]).is_empty():
		return false
	var exp_id := int(f["experiment_id"])
	var ev := U.make_event(U.EXPOSURE_EVENT, _identity, feature, f["variant"], _traits,
			{"experiment_id": exp_id, "sdk_version": U.user_agent()}, U.now_ms())
	return _events.enqueue_exposure(U.exposure_key(feature, _identity, str(f["variant"]), exp_id), ev)


## Reads the variant and records the exposure in one call.
func experiment(feature: String) -> String:
	expose(feature)
	return variant(feature)


## Sends a custom event (e.g. a conversion such as "room_1_complete") with an optional numeric or
## string value, used by Count/Sum/Mean metrics.
func track(event_name: String, value: Variant = null, metadata := {}) -> void:
	if event_name.begins_with("$"):
		push_warning("[Liveforge] Event names starting with '$' are reserved by Flagsmith: " + event_name)
		return
	_events.enqueue(U.make_event(event_name, _identity, null, value, _traits, metadata, U.now_ms()))


func set_trait(key: String, value: Variant) -> void:
	if _traits.has(key) and typeof(_traits[key]) == typeof(value) and _traits[key] == value:
		return
	_traits[key] = value
	_dirty_traits[key] = value
	_debounce_timer.start(TRAIT_DEBOUNCE_SEC)


func set_traits(traits: Dictionary) -> void:
	for k: String in traits:
		set_trait(k, traits[k])


func get_traits() -> Dictionary:
	return _traits.duplicate()


## Switches to a known player id (e.g. after login). Flags re-evaluate for the new identity.
func set_identity(identifier: String, persist := true) -> void:
	if identifier.is_empty() or identifier == _identity:
		return
	_identity = identifier
	_fresh = false
	_dirty_traits = _traits.duplicate()
	if persist:
		_save_identity()
	refresh()


func get_identity() -> String:
	return _identity


## Snapshot of every flag (for overlays and tools).
func get_flags() -> Dictionary:
	return _flags.duplicate(true)


func get_status() -> Dictionary:
	return {
		"configured": is_configured(), "live": _fresh, "api_url": api_url, "identity": _identity,
		"flags": _flags.size(), "last_sync_ms": _last_sync_ms, "last_error": _last_error,
		"pending_events": _events.pending_count() if _events else 0, "preview": _preview_label,
	}


func refresh() -> void:
	if not is_configured():
		return
	if _fetching:
		_refetch_queued = true
		return
	_fetching = true
	var headers := U.headers(environment_key)
	var err: int
	_sending_traits = {}
	if not _preview_label.is_empty():
		# Previews use a transient identity: Flagsmith evaluates the traits but stores nothing.
		var preview := {"identifier": _identity, "transient": true, "traits": U.traits_payload(_traits)}
		err = _http.request(api_url + "identities/", headers, HTTPClient.METHOD_POST, JSON.stringify(preview))
	elif _dirty_traits.is_empty():
		err = _http.request(api_url + "identities/?identifier=" + _identity.uri_encode(), headers, HTTPClient.METHOD_GET)
	else:
		_sending_traits = _dirty_traits.duplicate()
		var body := {"identifier": _identity, "transient": false, "traits": U.traits_payload(_sending_traits)}
		err = _http.request(api_url + "identities/", headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		_fetching = false
		_sending_traits = {}
		_on_sync_error("request failed to start (%s)" % error_string(err))


func flush() -> void:
	_events.flush()


## Flush events and wait for delivery (use before quitting short-lived processes).
func drain(timeout_sec := 8.0) -> bool:
	return await _events.drain(timeout_sec)


# --- Sync -----------------------------------------------------------------------------------------

func _on_flags_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_fetching = false
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		_on_sync_error("HTTP %d (result %d) from %s" % [code, result, api_url])
	else:
		var payload: Variant = JSON.parse_string(body.get_string_from_utf8())
		if payload is Dictionary and payload.get("flags") is Array:
			_apply_flags(payload["flags"])
		else:
			_on_sync_error("unexpected response from Flagsmith")
	if _refetch_queued:
		_refetch_queued = false
		refresh()


func _apply_flags(raw: Array) -> void:
	var new_flags := U.parse_flags({"flags": raw})
	U.apply_forced_variants(new_flags, _force_variants)
	var old_flags := _flags
	var changed := U.diff_flags(old_flags, new_flags)
	_flags = new_flags
	_raw_flags = raw
	# Only traits this request carried are now stored; any set while it was in flight stay dirty and
	# go out with the next request (set_trait has already queued it).
	U.settle_traits(_dirty_traits, _sending_traits)
	_sending_traits = {}
	if not _dirty_traits.is_empty() and _preview_label.is_empty():
		_refetch_queued = true
	_fresh = true
	_failures = 0
	_last_error = ""
	_last_sync_ms = U.now_ms()
	for name in changed:
		_memo.erase(name)
	if _use_cache:
		_save_cache()
	_schedule_next()
	var first := not _ready_once
	_finish_first_sync()
	if changed.is_empty():
		return
	for name in changed:
		_apply_bindings(name)
		if not first:
			var old_v: Variant = old_flags[name]["value"] if old_flags.has(name) else null
			var new_v: Variant = new_flags[name]["value"] if new_flags.has(name) else null
			flag_changed.emit(name, old_v, new_v)
	flags_updated.emit(changed)


func _on_sync_error(message: String) -> void:
	_failures += 1
	_last_error = message
	sync_failed.emit(message)
	if _failures == 1:
		push_warning("[Liveforge] Sync failed: %s. Using cached/default values." % message)
	_schedule_next()
	_finish_first_sync()


func _finish_first_sync() -> void:
	if not _ready_once:
		_ready_once = true
		flags_ready.emit()


func _schedule_next() -> void:
	# Back off on repeated failures (×2 per failure, capped at ×8), with ±10% jitter to avoid herds.
	var factor := minf(pow(2.0, _failures), 8.0) if _failures > 0 else 1.0
	_refresh_timer.start(_base_interval * factor * _rng.randf_range(0.9, 1.1))


func _on_refresh_timer() -> void:
	refresh()


func _make_timer(callback: Callable) -> Timer:
	var t := Timer.new()
	t.one_shot = true
	t.timeout.connect(callback)
	add_child(t)
	return t


# --- Bindings (set by the inspector's "Bind to Flagsmith") -----------------------------------------

func _on_node_added(node: Node) -> void:
	if node.has_meta(BIND_META):
		_register_bindings(node)


func _register_bindings(node: Node) -> void:
	var map: Variant = node.get_meta(BIND_META)
	if not (map is Dictionary):
		return
	for prop: Variant in map:
		var feature := str(map[prop])
		var entry := {"ref": weakref(node), "prop": StringName(str(prop)), "original": node.get(StringName(str(prop)))}
		if not _bindings.has(feature):
			_bindings[feature] = []
		_bindings[feature].append(entry)
		_apply_binding(feature, entry)
	node.tree_exiting.connect(_unregister_bindings.bind(node), CONNECT_ONE_SHOT)


func _unregister_bindings(node: Node) -> void:
	for feature: String in _bindings.keys():
		var kept: Array = _bindings[feature].filter(func(e: Dictionary) -> bool:
			var n: Variant = e["ref"].get_ref()
			return n != null and n != node)
		if kept.is_empty():
			_bindings.erase(feature)
		else:
			_bindings[feature] = kept


func _apply_bindings(feature: String) -> void:
	for entry: Dictionary in _bindings.get(feature, []):
		_apply_binding(feature, entry)


## Enabled flag → its remote value. Disabled or missing flag → the value authored in the scene.
func _apply_binding(feature: String, entry: Dictionary) -> void:
	var node: Variant = entry["ref"].get_ref()
	if node == null:
		return
	var original: Variant = entry["original"]
	var value: Variant = get_value(feature, original) if is_enabled(feature) else original
	node.set(entry["prop"], value)


# --- Identity, traits, cache ----------------------------------------------------------------------

func _load_or_create_identity() -> String:
	var cf := ConfigFile.new()
	if cf.load(IDENTITY_FILE) == OK:
		var saved := str(cf.get_value("identity", "id", ""))
		if not saved.is_empty():
			return saved
	_identity = "player-" + U.uuid4()
	_save_identity()
	return _identity


func _save_identity() -> void:
	DirAccess.make_dir_recursive_absolute(DATA_DIR)
	var cf := ConfigFile.new()
	cf.set_value("identity", "id", _identity)
	cf.save(IDENTITY_FILE)


func _collect_auto_traits() -> void:
	var tz: Dictionary = Time.get_time_zone_from_system()
	_traits["platform"] = OS.get_name()
	_traits["locale"] = OS.get_locale_language()
	_traits["game_version"] = str(ProjectSettings.get_setting("application/config/version", "0.0.0"))
	_traits["engine_version"] = str(Engine.get_version_info().get("string", ""))
	_traits["local_day"] = U.local_day(Time.get_unix_time_from_system(), int(tz.get("bias", 0)))
	_traits["debug_build"] = OS.is_debug_build()


## Last session's flags for this identity, else the defaults snapshot baked in at export time.
func _load_cache() -> void:
	if FileAccess.file_exists(CACHE_FILE):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CACHE_FILE))
		if data is Dictionary and str(data.get("identity", "")) == _identity and data.get("flags") is Array:
			_raw_flags = data["flags"]
			_flags = U.parse_flags({"flags": _raw_flags})
			return
	if FileAccess.file_exists(BAKED_DEFAULTS_FILE):
		var baked: Variant = JSON.parse_string(FileAccess.get_file_as_string(BAKED_DEFAULTS_FILE))
		if baked is Dictionary and baked.get("flags") is Array:
			_flags = U.parse_flags(baked)


func _save_cache() -> void:
	DirAccess.make_dir_recursive_absolute(DATA_DIR)
	var f := FileAccess.open(CACHE_FILE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"identity": _identity, "saved_ms": _last_sync_ms, "flags": _raw_flags}))


func _load_view_as() -> Dictionary:
	if not OS.has_feature("editor") or not FileAccess.file_exists(VIEW_AS_FILE):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(VIEW_AS_FILE))
	return data if data is Dictionary else {}


## Command-line overrides (after `--`), used by the headless bot crowd and CI:
## --liveforge-identity=ID --liveforge-trait=key=value --liveforge-api-url=URL
## --liveforge-env-key=KEY --liveforge-no-cache --liveforge-refresh=SECONDS
func _cmdline_overrides() -> Dictionary:
	var out := {"traits": {}}
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--liveforge-no-cache":
			out["no_cache"] = true
		elif arg.begins_with("--liveforge-identity="):
			out["identity"] = arg.get_slice("=", 1)
		elif arg.begins_with("--liveforge-api-url="):
			out["api_url"] = arg.trim_prefix("--liveforge-api-url=")
		elif arg.begins_with("--liveforge-env-key="):
			out["environment_key"] = arg.trim_prefix("--liveforge-env-key=")
		elif arg.begins_with("--liveforge-refresh="):
			out["refresh"] = arg.trim_prefix("--liveforge-refresh=").to_float()
		elif arg.begins_with("--liveforge-trait="):
			var kv := arg.trim_prefix("--liveforge-trait=")
			var eq := kv.find("=")
			if eq > 0:
				out["traits"][kv.left(eq)] = U.parse_scalar(kv.substr(eq + 1))
	return out
