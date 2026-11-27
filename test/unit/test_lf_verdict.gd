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


func test_format_lift() -> void:
	assert_eq(U.format_lift(0.124), "+12.4%")
	assert_eq(U.format_lift(-0.05), "−5.0%")
	assert_eq(U.format_lift(0.0), "+0.0%")
