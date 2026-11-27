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


func test_build_config_bakes_web_url_and_client_key() -> void:
	var web := PackedStringArray(["web", "template_release"])
	var desktop := PackedStringArray(["windows", "template_release"])
	assert_eq(Guard.build_config(web, " https://edge.example/api/v1/ ", "clientKEY123", "ser.ADMIN"),
			{"web_api_url": "https://edge.example/api/v1/", "environment_key": "clientKEY123"})
	assert_eq(Guard.build_config(desktop, "https://edge.example/api/v1/", "clientKEY123", ""),
			{"environment_key": "clientKEY123"}, "the web URL is only baked into web builds")
	assert_eq(Guard.build_config(web, "", "", ""), {}, "nothing set → nothing baked")


func test_build_config_never_bakes_the_admin_key() -> void:
	var web := PackedStringArray(["web"])
	assert_false(Guard.build_config(web, "", "ser.ADMIN", "ser.ADMIN").has("environment_key"))
	assert_false(Guard.build_config(web, "", " ser.ADMIN ", "ser.ADMIN").has("environment_key"), "whitespace doesn't sneak it through")
