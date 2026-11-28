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


func test_scans_scripts_for_the_secret() -> void:
	var root := "user://lf_guard_scan"
	DirAccess.make_dir_recursive_absolute(root + "/nested")
	DirAccess.make_dir_recursive_absolute(root + "/ignored")
	DirAccess.make_dir_recursive_absolute(root + "/.hidden")
	var secret := "ser." + "Q".repeat(20)
	var write := func(path: String, text: String) -> void:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(text)
		f.close()
	write.call(root + "/clean.gd", "extends Node\n")
	write.call(root + "/nested/leak.gd", "const KEY := \"%s\"\n" % secret)
	write.call(root + "/nested/notes.txt", secret)
	write.call(root + "/ignored/.gdignore", "")
	write.call(root + "/ignored/leak.gd", secret)
	write.call(root + "/.hidden/leak.gd", secret)
	assert_eq(Guard.scripts_with_secret(root, secret), PackedStringArray([root + "/nested/leak.gd"]),
			"only .gd files, skipping .gdignore'd and hidden folders")
	assert_eq(Guard.scripts_with_secret(root, ""), PackedStringArray(), "no key configured → nothing flagged")


func test_build_config_never_bakes_the_admin_key() -> void:
	var web := PackedStringArray(["web"])
	assert_false(Guard.build_config(web, "", "ser.ADMIN", "ser.ADMIN").has("environment_key"))
	assert_false(Guard.build_config(web, "", " ser.ADMIN ", "ser.ADMIN").has("environment_key"), "whitespace doesn't sneak it through")
