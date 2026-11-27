extends GutTest
## Smoke test: proves the GUT harness loads and runs headless in CI.


func test_harness_runs() -> void:
	assert_eq(1 + 1, 2, "GUT is running")
