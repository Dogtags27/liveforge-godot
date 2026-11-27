extends GutTest
## The export guard must spot the admin key anywhere in a file's text, and never on an empty key.

const Guard := preload("res://addons/liveforge/editor/lf_export_plugin.gd")


func test_detects_exact_secret() -> void:
	var secret := "ser.ABCDEF123456"
	assert_true(Guard.contains_secret(("var k = \"%s\"" % secret).to_utf8_buffer(), secret))
	assert_true(Guard.contains_secret(("[liveforge]\nadmin=\"%s\"\n" % secret).to_utf8_buffer(), secret))


func test_ignores_other_text_and_empty_secret() -> void:
	assert_false(Guard.contains_secret("nothing to see".to_utf8_buffer(), "ser.ABCDEF123456"))
	assert_false(Guard.contains_secret("anything".to_utf8_buffer(), ""), "no key configured → never flags")
