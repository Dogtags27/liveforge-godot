extends Node
## Batched, de-duplicated, retrying delivery of experiment exposures and custom events to
## Flagsmith's `/events` endpoint. Mirrors the JS SDK's event processor:
## - flush every `flush_interval` seconds, or immediately when the buffer reaches BATCH_SIZE;
## - one request in flight at a time (Web exports can't run requests in parallel anyway);
## - full-jitter exponential backoff on 408/429/5xx/network errors, drop on other 4xx,
##   stop on 401/403;
## - exposures de-duplicated per session (Flagsmith counts an identity once per variant);
## - unsent events persisted to user:// on exit and reloaded (≤ ~9.5 days old) on next launch.

signal delivered(accepted: int)
signal delivery_failed(code: int, message: String)

const U := preload("res://addons/liveforge/runtime/lf_util.gd")
const BATCH_SIZE := 500
const BUFFER_LIMIT := 5000
const KEEP_ON_OVERFLOW := 2500
const MAX_ATTEMPTS := 3
const QUEUE_FILE := "user://liveforge/events_queue.json"

var events_url := ""
var request_headers := PackedStringArray()
var enabled := true
var flush_interval := 10.0

var _buffer: Array = []
var _in_flight: Array = []
var _seen_exposures := {}
var _attempt := 0
var _http: HTTPRequest
var _timer: Timer
var _rng := RandomNumberGenerator.new()
var _warned_rejections := false


func _ready() -> void:
	_rng.randomize()
	_http = HTTPRequest.new()
	_http.timeout = 5.0
	_http.use_threads = not OS.has_feature("web")
	_http.request_completed.connect(_on_request_completed)
	add_child(_http)
	_timer = Timer.new()
	_timer.wait_time = maxf(1.0, flush_interval)
	_timer.autostart = true
	_timer.timeout.connect(flush)
	add_child(_timer)
	_load_persisted()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_persist()
		NOTIFICATION_PREDELETE:
			_persist()


func pending_count() -> int:
	return _buffer.size() + _in_flight.size()


func enqueue(event: Dictionary) -> void:
	if not enabled:
		return
	_buffer.append(event)
	if _buffer.size() > BUFFER_LIMIT:
		# Offline for a long time: keep the newest events. Amortised O(1) per enqueue.
		_buffer = _buffer.slice(_buffer.size() - KEEP_ON_OVERFLOW)
	if _buffer.size() >= BATCH_SIZE:
		flush()


## Records an exposure once per (feature, identity, variant, experiment) per session.
func enqueue_exposure(key: String, event: Dictionary) -> bool:
	if _seen_exposures.has(key):
		return false
	_seen_exposures[key] = true
	enqueue(event)
	return true


func flush() -> void:
	if not enabled or events_url.is_empty() or not _in_flight.is_empty() or _buffer.is_empty():
		return
	if _buffer.size() > BATCH_SIZE:
		_in_flight = _buffer.slice(0, BATCH_SIZE)
		_buffer = _buffer.slice(BATCH_SIZE)
	else:
		_in_flight = _buffer
		_buffer = []
	_send()


## Flushes and waits until every event is delivered or `timeout_sec` passes.
## Short-lived processes (bots, headless runs) call this before quitting.
func drain(timeout_sec := 8.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while pending_count() > 0 and Time.get_ticks_msec() < deadline:
		flush()
		await get_tree().process_frame
	return pending_count() == 0


func _send() -> void:
	var err := _http.request(events_url, request_headers, HTTPClient.METHOD_POST, JSON.stringify({"events": _in_flight}))
	if err != OK:
		_retry_or_requeue(-1, "request failed to start (%s)" % error_string(err))


func _on_request_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	match U.classify(result, code):
		U.Delivery.OK:
			var accepted := _in_flight.size()
			var payload: Variant = JSON.parse_string(body.get_string_from_utf8())
			if payload is Dictionary:
				accepted = int(payload.get("accepted", accepted))
				var rejected: Variant = payload.get("rejected", [])
				if rejected is Array and not rejected.is_empty() and not _warned_rejections:
					_warned_rejections = true
					push_warning("[Liveforge] Flagsmith rejected %d event(s), e.g. %s" % [rejected.size(), str(rejected[0])])
			_in_flight = []
			_attempt = 0
			delivered.emit(accepted)
			if _buffer.size() >= BATCH_SIZE:
				flush.call_deferred()
		U.Delivery.RETRY:
			_retry_or_requeue(code, "HTTP %d / result %d" % [code, result])
		U.Delivery.DROP:
			push_warning("[Liveforge] Dropped %d event(s): HTTP %d %s" % [_in_flight.size(), code, body.get_string_from_utf8().left(200)])
			delivery_failed.emit(code, "dropped")
			_in_flight = []
			_attempt = 0
		U.Delivery.DISABLE:
			push_warning("[Liveforge] Event tracking disabled: the environment key was rejected (HTTP %d)." % code)
			delivery_failed.emit(code, "disabled")
			enabled = false
			_in_flight = []
			_buffer = []


func _retry_or_requeue(code: int, message: String) -> void:
	_attempt += 1
	if _attempt >= MAX_ATTEMPTS:
		# Give up for now; keep the batch for the next scheduled flush (it survives restarts too).
		delivery_failed.emit(code, message)
		_buffer = _in_flight + _buffer
		_in_flight = []
		_attempt = 0
		return
	await get_tree().create_timer(U.backoff_seconds(_attempt, _rng)).timeout
	if not _in_flight.is_empty():
		_send()


func _persist() -> void:
	var pending := _in_flight + _buffer
	if pending.is_empty():
		if FileAccess.file_exists(QUEUE_FILE):
			DirAccess.remove_absolute(QUEUE_FILE)
		return
	DirAccess.make_dir_recursive_absolute(QUEUE_FILE.get_base_dir())
	var f := FileAccess.open(QUEUE_FILE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(pending))


func _load_persisted() -> void:
	if not FileAccess.file_exists(QUEUE_FILE):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(QUEUE_FILE))
	DirAccess.remove_absolute(QUEUE_FILE)
	if not (parsed is Array):
		return
	var oldest_ok := U.now_ms() - U.MAX_EVENT_AGE_MS
	for ev: Variant in parsed:
		if ev is Dictionary and int(ev.get("timestamp", 0)) >= oldest_ok:
			ev["timestamp"] = int(ev["timestamp"])
			_buffer.append(ev)
