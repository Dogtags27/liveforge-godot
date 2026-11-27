extends GutTest
## The live event comes from Flagsmith content, so the game must cope with off, missing or odd JSON.

const LiveEvent := preload("res://demo/patch_day/live_event.gd")


func test_off_or_malformed_means_no_event() -> void:
	assert_eq(LiveEvent.parse(false, {"title": "Weekend"}), {}, "flag disabled")
	assert_eq(LiveEvent.parse(true, "not json"), {}, "value isn't a JSON object")
	assert_eq(LiveEvent.parse(true, {}), {}, "no title")
	assert_eq(LiveEvent.parse(true, {"title": "   "}), {}, "blank title")


func test_seeded_event_content() -> void:
	# The JSON the bootstrap seeds as the segment override (stack/bootstrap/bootstrap.py).
	var e := LiveEvent.parse(true, {"title": "Toggle Wars Weekend", "banner": "Double crystals all weekend!", "crystal_multiplier": 2})
	assert_eq(e, {"title": "Toggle Wars Weekend", "banner": "Double crystals all weekend!"})


func test_content_is_trimmed_and_capped() -> void:
	var e := LiveEvent.parse(true, {"title": "  " + "x".repeat(100), "banner": "y".repeat(200)})
	assert_eq(str(e["title"]).length(), LiveEvent.MAX_TITLE)
	assert_eq(str(e["banner"]).length(), LiveEvent.MAX_BANNER)
	assert_eq(LiveEvent.parse(true, {"title": "Weekend"})["banner"], "", "a banner is optional")
