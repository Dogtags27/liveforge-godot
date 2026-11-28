extends GutTest
## Traits set while an identities request is in flight must not be lost when it succeeds (found while
## testing Patch Day: `runs_completed`, set at startup during the first request, never reached
## Flagsmith, so the veterans segment never matched).

const U := preload("res://addons/liveforge/runtime/lf_util.gd")


func test_sent_traits_are_settled() -> void:
	var dirty := {"platform": "Windows", "cohort": "human"}
	U.settle_traits(dirty, dirty.duplicate())
	assert_eq(dirty, {}, "everything the request carried is now stored")


func test_trait_set_mid_flight_stays_dirty() -> void:
	var sent := {"platform": "Windows"}
	var dirty := {"platform": "Windows", "runs_completed": 2}
	U.settle_traits(dirty, sent)
	assert_eq(dirty, {"runs_completed": 2}, "the new trait goes out with the next request")


func test_trait_changed_mid_flight_stays_dirty() -> void:
	var dirty := {"runs_completed": 3}
	U.settle_traits(dirty, {"runs_completed": 2})
	assert_eq(dirty, {"runs_completed": 3}, "the newer value still has to be sent")
	var typed := {"level": "2"}
	U.settle_traits(typed, {"level": 2})
	assert_eq(typed, {"level": "2"}, "a type change counts as a change")


func test_get_request_settles_nothing() -> void:
	var dirty := {"cohort": "human"}
	U.settle_traits(dirty, {})
	assert_eq(dirty, {"cohort": "human"}, "a GET carried no traits")
