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


func test_format_lift() -> void:
	assert_eq(U.format_lift(0.124), "+12.4%")
	assert_eq(U.format_lift(-0.05), "−5.0%")
	assert_eq(U.format_lift(0.0), "+0.0%")
