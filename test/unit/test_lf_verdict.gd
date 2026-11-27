extends GutTest
## Experiment verdicts must follow Flagsmith's thresholds and respect each metric's direction.

const U := preload("res://addons/liveforge/runtime/lf_util.gd")


func test_increase_metric_thresholds() -> void:
	assert_eq(U.verdict(0.97, "increase")["verdict"], "win")
	assert_eq(U.verdict(0.03, "increase")["verdict"], "loss")
	assert_eq(U.verdict(0.70, "increase")["verdict"], "inconclusive")
	assert_eq(U.verdict(0.95, "increase")["verdict"], "inconclusive", "exactly 95% is not > 95%")


func test_decrease_expectation_on_an_up_metric_flips_probability() -> void:
	# On a higher-is-better metric chance_to_win = P(lift > 0), so expecting a decrease flips it.
	var v := U.verdict(0.02, "decrease")
	assert_almost_eq(float(v["p_better"]), 0.98, 1e-9)
	assert_eq(v["verdict"], "win")


func test_down_metric_chance_is_already_direction_adjusted() -> void:
	# Flagsmith reports chance_to_win = P(lift < 0) for a lower-is-better metric
	# (services.py: `chance_to_win = 1 - chance_to_win` when lower_is_better). It must not be flipped twice.
	var v := U.verdict(0.98, "decrease", "down")
	assert_almost_eq(float(v["p_better"]), 0.98, 1e-9)
	assert_eq(v["verdict"], "win")


func test_guardrails_report_only_breaches() -> void:
	assert_eq(U.verdict(0.99, "not_increase")["verdict"], "loss", "very likely increased → breached")
	assert_eq(U.verdict(0.40, "not_increase")["verdict"], "ok")
	assert_eq(U.verdict(0.01, "not_decrease")["verdict"], "loss")
	assert_true(U.verdict(0.5, "not_decrease")["guardrail"])


func test_lower_is_better_guardrail_breach_is_not_inverted() -> void:
	# room_1_time: direction "down", expected "not_increase". If the variant is very likely slower,
	# Flagsmith reports chance_to_win ≈ 0 (little chance of being faster): that is a breach.
	assert_eq(U.verdict(0.003, "not_increase", "down")["verdict"], "loss", "very likely slower → breached")
	assert_eq(U.verdict(0.997, "not_increase", "down")["verdict"], "ok", "very likely faster → holds")
	assert_eq(U.verdict(0.40, "not_increase", "down")["verdict"], "ok")


const DEFS := [
	{"metric": 2, "metric_name": "room_1_complete", "aggregation": "occurrence", "direction": "up", "expected_direction": "increase"},
	{"metric": 3, "metric_name": "room_1_time", "aggregation": "mean", "direction": "down", "expected_direction": "not_increase"},
	{"metric": 4, "metric_name": "quit_before_room_1", "aggregation": "occurrence", "direction": "down", "expected_direction": "not_increase"},
]


func _payload(primary_ctw: float, time_ctw: float, counts := [350, 350]) -> Dictionary:
	var arms := {"control": {"n": counts[0], "sum": 300.0}, "b": {"n": counts[1], "sum": 340.0}}
	var inf := func(ctw: float) -> Dictionary: return {"b": {"lift": 0.1, "ci_low": 0.05, "ci_high": 0.15, "chance_to_win": ctw}}
	return {"srm_p_value": null, "metrics": [
		{"metric_id": 3, "variants": arms, "inference": inf.call(time_ctw)},
		{"metric_id": 2, "variants": arms, "inference": inf.call(primary_ctw)},
		{"metric_id": 4, "variants": arms, "inference": inf.call(0.99)},
	]}


func test_decide_ships_a_clean_win() -> void:
	var d := U.decide(DEFS, _payload(0.99, 0.6))
	assert_eq(d["decision"], "variant")
	assert_eq(d["variant"], "b")
	assert_eq(d["metric_name"], "room_1_complete", "the primary metric decides, whatever the payload order")
	assert_eq((d["breached"] as PackedStringArray).size(), 0)


func test_decide_guardrail_vetoes_a_win() -> void:
	var d := U.decide(DEFS, _payload(0.99, 0.01))
	assert_eq(d["decision"], "control")
	assert_eq(d["verdict"], "win")
	assert_true((d["breached"] as PackedStringArray).has("room_1_time"))
	assert_string_contains(str(d["reason"]), "guardrail room_1_time")


func test_decide_inconclusive_and_loss_keep_control() -> void:
	assert_eq(U.decide(DEFS, _payload(0.70, 0.6))["decision"], "control")
	assert_eq(U.decide(DEFS, _payload(0.70, 0.6))["verdict"], "inconclusive")
	assert_eq(U.decide(DEFS, _payload(0.02, 0.6))["verdict"], "loss")


func test_decide_blocks_on_sample_ratio_mismatch() -> void:
	var d := U.decide(DEFS, _payload(0.99, 0.6, [400, 300]))
	assert_eq(d["decision"], "blocked")
	assert_lt(float(d["srm_p"]), 0.001)


func test_decide_collects_without_inference() -> void:
	assert_eq(U.decide(DEFS, {"metrics": []})["decision"], "collecting")
	assert_eq(U.decide(DEFS, {})["decision"], "collecting")


func test_forced_variants_pin_and_unenroll() -> void:
	var flags := U.parse_flags({"flags": [
		{"feature": {"name": "onboarding_style", "type": "MULTIVARIATE"}, "enabled": true, "feature_state_value": "guided",
			"variant": "control", "metadata": {"experiment": {"id": 3, "in_experiment": true}}},
		{"feature": {"name": "boss_speed"}, "enabled": true, "feature_state_value": 140},
	]})
	U.apply_forced_variants(flags, {"onboarding_style": "learn_by_doing", "missing_flag": "x"})
	assert_eq(flags["onboarding_style"]["variant"], "learn_by_doing")
	assert_false(flags["onboarding_style"]["in_experiment"], "a forced variant can never record an exposure")
	assert_false(flags.has("missing_flag"))
	assert_eq(flags["boss_speed"]["value"], 140)


func test_disabled_flag_serves_no_variant() -> void:
	# Before start, Flagsmith already assigns variants but serves the flag disabled
	# (observed: 23 control / 17 learn_by_doing, all enabled=false). Games must show control.
	var flags := U.parse_flags({"flags": [
		{"feature": {"name": "onboarding_style", "type": "MULTIVARIATE"}, "enabled": false, "feature_state_value": "guided",
			"variant": "learn_by_doing", "metadata": {"experiment": {"id": 2, "in_experiment": true}}},
		{"feature": {"name": "aa_check", "type": "MULTIVARIATE"}, "enabled": true, "feature_state_value": "a",
			"variant": "b", "metadata": {"experiment": {"id": 3, "in_experiment": true}}},
	]})
	assert_eq(U.served_variant(flags["onboarding_style"]), "", "assigned but not served")
	assert_eq(U.served_variant(flags["aa_check"]), "b")
	assert_eq(U.served_variant(null), "", "unknown flag")
	U.apply_forced_variants(flags, {"onboarding_style": "learn_by_doing"})
	assert_eq(U.served_variant(flags["onboarding_style"]), "learn_by_doing", "a forced preview shows the variant")


func test_srm_known_values() -> void:
	# Balanced split → no mismatch.
	assert_almost_eq(U.srm_p_value([500, 500]), 1.0, 1e-9)
	# 550 vs 450: chi2 = 10 with 1 df → p = 0.0015654 (textbook value).
	assert_almost_eq(U.srm_p_value([550, 450]), 0.0015654, 1e-6)
	# 520 vs 480: chi2 = 1.6 → p = 0.205903.
	assert_almost_eq(U.srm_p_value([520, 480]), 0.205903, 1e-5)
	# Flagsmith's own demo video: 118 vs 83 → chi2 ≈ 6.094 → p ≈ 0.01356 (not an SRM at 0.001).
	assert_almost_eq(U.srm_p_value([118, 83]), 0.013563, 1e-4)
	# Severe imbalance is flagged.
	assert_lt(U.srm_p_value([700, 300]), 0.001)
	# Unequal expected shares (e.g. 10/90): matching counts → p ≈ 1.
	assert_almost_eq(U.srm_p_value([100, 900], [10, 90]), 1.0, 1e-9)


func test_gamma_q_against_chi_square_tables() -> void:
	# chi-square survival P(X > x) = Q(df/2, x/2)
	assert_almost_eq(U.gamma_q(0.5, 3.841459 / 2.0), 0.05, 1e-5)   # df 1, 95th pct
	assert_almost_eq(U.gamma_q(1.0, 5.991465 / 2.0), 0.05, 1e-5)   # df 2
	assert_almost_eq(U.gamma_q(1.5, 11.344867 / 2.0), 0.01, 1e-5)  # df 3, 99th pct


func test_format_lift() -> void:
	assert_eq(U.format_lift(0.124), "+12.4%")
	assert_eq(U.format_lift(-0.05), "−5.0%")
	assert_eq(U.format_lift(0.0), "+0.0%")
