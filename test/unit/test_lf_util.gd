extends GutTest
## Unit tests for the pure helpers behind the Liveforge runtime (wire formats per API_NOTES.md).

const U := preload("res://addons/liveforge/runtime/lf_util.gd")


func test_uuid4_is_rfc4122_v4() -> void:
	var seen := {}
	for i in 200:
		var id := U.uuid4()
		assert_eq(id.length(), 36)
		assert_eq(id[14], "4", "version nibble")
		assert_true("89ab".contains(id[19]), "variant nibble")
		seen[id] = true
	assert_eq(seen.size(), 200, "no collisions in 200 ids")


func test_local_day_respects_timezone() -> void:
	# 2026-10-31 00:30 in Tokyo (UTC+9) is still 2026-10-30 15:30 UTC.
	var unix := 1793374200.0 # 2026-10-30 15:30:00 UTC
	var utc_day := U.local_day(unix, 0)
	assert_eq(U.local_day(unix, 9 * 60), utc_day + 1, "Tokyo is already on the next day")
	assert_eq(U.local_day(unix, -5 * 60), utc_day, "New York is on the same day")


func test_parse_flag_reads_experiment_metadata() -> void:
	var raw := {
		"feature": {"id": 7, "name": "onboarding_style", "type": "MULTIVARIATE"},
		"enabled": true, "feature_state_value": "guided", "variant": "learn_by_doing",
		"metadata": {"experiment": {"id": 12.0, "name": "Onboarding", "in_experiment": true}},
	}
	var f := U.parse_flag(raw)
	assert_eq(f["name"], "onboarding_style")
	assert_eq(f["variant"], "learn_by_doing")
	assert_eq(f["experiment_id"], 12)
	assert_true(f["in_experiment"])


func test_parse_flag_without_metadata_or_variant() -> void:
	var f := U.parse_flag({"feature": {"name": "boss_speed"}, "enabled": true, "feature_state_value": 140.0, "variant": null})
	assert_eq(f["variant"], "")
	assert_eq(f["experiment_id"], -1)
	assert_false(f["in_experiment"])
	assert_eq(typeof(f["value"]), TYPE_INT, "whole-number floats normalise to int")


func test_parse_flags_skips_garbage() -> void:
	var flags := U.parse_flags({"flags": [{"feature": {"name": "a"}, "enabled": true}, "junk", {"feature": {}}]})
	assert_eq(flags.keys(), ["a"])
	assert_eq(U.parse_flags(null), {})
	assert_eq(U.parse_flags({"flags": "nope"}), {})


func test_diff_flags_detects_changes_adds_and_removals() -> void:
	var a := U.parse_flags({"flags": [
		{"feature": {"name": "keep"}, "enabled": true, "feature_state_value": 1},
		{"feature": {"name": "value"}, "enabled": true, "feature_state_value": 1},
		{"feature": {"name": "gone"}, "enabled": true},
	]})
	var b := U.parse_flags({"flags": [
		{"feature": {"name": "keep"}, "enabled": true, "feature_state_value": 1},
		{"feature": {"name": "value"}, "enabled": true, "feature_state_value": "1"},
		{"feature": {"name": "new"}, "enabled": false},
	]})
	var changed := U.diff_flags(a, b)
	assert_has(changed, "value", "int 1 → string '1' is a change (type-safe compare)")
	assert_has(changed, "new")
	assert_has(changed, "gone")
	assert_does_not_have(changed, "keep")


func test_coerce_scalars() -> void:
	assert_eq(U.coerce("1.5", 0.0), [true, 1.5])
	assert_eq(U.coerce(220, 0.0), [true, 220.0])
	assert_eq(U.coerce("42", 0), [true, 42])
	assert_eq(U.coerce("on", false), [true, true])
	assert_eq(U.coerce(0, true), [true, false])
	assert_eq(U.coerce(7, ""), [true, "7"])
	assert_eq(U.coerce("not a number", 3), [false, 3])
	assert_eq(U.coerce(null, 9), [false, 9])


func test_coerce_compound_types() -> void:
	assert_eq(U.coerce("#ff8800", Color.BLACK), [true, Color.html("#ff8800")])
	assert_eq(U.coerce("1, 0.5, 0", Color.BLACK), [true, Color(1, 0.5, 0, 1)])
	assert_eq(U.coerce("[3, 4]", Vector2.ZERO), [true, Vector2(3, 4)])
	assert_eq(U.coerce("1,2,3", Vector3.ZERO), [true, Vector3(1, 2, 3)])
	assert_eq(U.coerce("{\"hp\": 90}", {}), [true, {"hp": 90.0}])
	assert_eq(U.coerce("[1, 2]", []), [true, [1.0, 2.0]])
	assert_eq(U.coerce("1,x", Vector2.ONE), [false, Vector2.ONE])


func test_make_event_matches_wire_format() -> void:
	var ev := U.make_event("$flag_exposure", "u1", "onboarding_style", "learn_by_doing",
			{"lvl": 3, "pos": Vector2(1, 2)}, {"experiment_id": 12}, 1795000000000)
	assert_eq(ev["event"], "$flag_exposure")
	assert_eq(ev["feature_name"], "onboarding_style")
	assert_eq(ev["value"], "learn_by_doing")
	assert_eq(ev["timestamp"], 1795000000000)
	assert_eq(typeof(ev["traits"]["pos"]), TYPE_STRING, "non-wire trait types are stringified")
	assert_eq(U.make_event("room_1_complete", "u1", null, null, {}, {}, 1)["value"], null)


func test_classify_mirrors_js_event_processor() -> void:
	var ok := HTTPRequest.RESULT_SUCCESS
	assert_eq(U.classify(ok, 202), U.Delivery.OK)
	assert_eq(U.classify(ok, 429), U.Delivery.RETRY)
	assert_eq(U.classify(ok, 503), U.Delivery.RETRY)
	assert_eq(U.classify(ok, 400), U.Delivery.DROP)
	assert_eq(U.classify(ok, 404), U.Delivery.DROP)
	assert_eq(U.classify(ok, 403), U.Delivery.DISABLE)
	assert_eq(U.classify(HTTPRequest.RESULT_CANT_CONNECT, 0), U.Delivery.RETRY)


func test_backoff_is_bounded_full_jitter() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for attempt in 8:
		var d := U.backoff_seconds(attempt, rng)
		assert_between(d, 0.0, minf(30.0, pow(2.0, attempt)))


func test_parse_scalar() -> void:
	assert_eq(U.parse_scalar("true"), true)
	assert_eq(U.parse_scalar("12"), 12)
	assert_eq(U.parse_scalar("0.25"), 0.25)
	assert_eq(U.parse_scalar("bot"), "bot")
