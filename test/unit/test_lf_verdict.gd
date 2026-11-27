extends GutTest
## Experiment verdicts must follow Flagsmith's thresholds and respect each metric's direction.

const U := preload("res://addons/liveforge/runtime/lf_util.gd")


func test_increase_metric_thresholds() -> void:
	assert_eq(U.verdict(0.97, "increase")["verdict"], "win")
	assert_eq(U.verdict(0.03, "increase")["verdict"], "loss")
	assert_eq(U.verdict(0.70, "increase")["verdict"], "inconclusive")
	assert_eq(U.verdict(0.95, "increase")["verdict"], "inconclusive", "exactly 95% is not > 95%")


func test_decrease_metric_flips_probability() -> void:
	# chance_to_win = P(lift > 0); for a lower-is-better metric a 2% chance of going up is a win.
	var v := U.verdict(0.02, "decrease")
	assert_almost_eq(float(v["p_better"]), 0.98, 1e-9)
	assert_eq(v["verdict"], "win")


func test_guardrails_report_only_breaches() -> void:
	assert_eq(U.verdict(0.99, "not_increase")["verdict"], "loss", "very likely increased → breached")
	assert_eq(U.verdict(0.40, "not_increase")["verdict"], "ok")
	assert_eq(U.verdict(0.01, "not_decrease")["verdict"], "loss")
	assert_true(U.verdict(0.5, "not_decrease")["guardrail"])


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
