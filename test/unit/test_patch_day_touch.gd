extends GutTest
## Phone controls and screens: the stick, which control a touch belongs to, portrait detection, and
## room 1's onboarding wording (touch players get touch words; everyone else keeps the exact text the
## experiment ran with).

const TouchControls := preload("res://demo/patch_day/touch_controls.gd")
const MobileShell := preload("res://demo/patch_day/mobile_shell.gd")
const Onboarding := preload("res://demo/patch_day/onboarding.gd")


func test_stick_dead_zone_and_full_speed() -> void:
	var o := Vector2(100, 250)
	assert_eq(TouchControls.stick_vector(o, o + Vector2(3, 2), 38.0), Vector2.ZERO, "a resting thumb doesn't move")
	assert_almost_eq(TouchControls.stick_vector(o, o + Vector2(10, 0), 38.0).length(), 1.0, 1e-6, "past the dead zone: full speed")
	assert_almost_eq(TouchControls.stick_vector(o, o + Vector2(200, 0), 38.0), Vector2.RIGHT, Vector2(1e-6, 1e-6), "beyond the ring: still one unit")
	var diag := TouchControls.stick_vector(o, o + Vector2(20, 20), 38.0)
	assert_almost_eq(diag.x, diag.y, 1e-6, "any angle")


func test_touch_zones() -> void:
	assert_eq(TouchControls.zone(TouchControls.PAUSE_RECT.get_center(), true, true), "pause")
	assert_eq(TouchControls.zone(TouchControls.PAUSE_RECT.get_center(), false, true), "pause", "mouse players can pause too")
	assert_eq(TouchControls.zone(TouchControls.DASH_POS + Vector2(20, 10), true, true), "dash", "a generous dash target")
	assert_eq(TouchControls.zone(TouchControls.DASH_POS, true, false), "", "no dash button when the dash is off")
	assert_eq(TouchControls.zone(Vector2(120, 250), true, true), "stick")
	assert_eq(TouchControls.zone(Vector2(120, 20), true, true), "", "the HUD band stays free")
	assert_eq(TouchControls.zone(Vector2(120, 250), false, true), "", "no stick without touch")


func test_portrait_detection() -> void:
	assert_true(MobileShell.is_portrait(Vector2i(390, 844)), "an upright phone")
	assert_false(MobileShell.is_portrait(Vector2i(844, 390)), "a sideways phone")
	assert_false(MobileShell.is_portrait(Vector2i(820, 840)), "a square-ish tablet counts as landscape")


func test_onboarding_wording_by_input() -> void:
	var keyboard := Onboarding.new()
	Onboarding.touch = false
	add_child_autofree(keyboard)
	keyboard.show_guided(true)
	assert_string_contains(keyboard.modal_text, Onboarding.LINE_MOVE, "bots and keyboards keep the experiment's text")
	assert_string_contains(keyboard.modal_text, Onboarding.BUTTON_TEXT)
	var phone := Onboarding.new()
	Onboarding.touch = true
	add_child_autofree(phone)
	phone.show_guided(true)
	assert_string_contains(phone.modal_text, Onboarding.LINE_MOVE_TOUCH)
	assert_string_contains(phone.modal_text, Onboarding.LINE_DASH_TOUCH)
	assert_false(phone.modal_text.contains("WASD") or phone.modal_text.contains("SPACE"), "no keys on a phone")
	assert_string_contains(phone.modal_text, Onboarding.LINE_GOAL, "the goal text is identical")
	Onboarding.touch = false
