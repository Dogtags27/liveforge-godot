extends SceneTree
## Live integration probe for the editor's Admin API client against a running stack.
## Creates (or reuses) the feature `liveforge_selftest_value`, sets a live value in the given
## environment, and checks the SDK endpoint serves it. Run via tools/admin_probe.ps1.
##   LIVEFORGE_ADMIN_KEY=… godot --headless --path . --script res://tools/admin_probe.gd -- <project_id> <env_client_key>
## The admin key comes from an environment variable so it never shows up in process listings.

const Admin := preload("res://addons/liveforge/editor/lf_admin.gd")
const U := preload("res://addons/liveforge/runtime/lf_util.gd")
const Codegen := preload("res://addons/liveforge/editor/lf_codegen.gd")
const FEATURE := "liveforge_selftest_value"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var key := OS.get_environment("LIVEFORGE_ADMIN_KEY")
	if args.size() < 2 or key.is_empty():
		push_error("usage: LIVEFORGE_ADMIN_KEY=… -- <project_id> <env_client_key>")
		quit(2)
		return
	var admin: Node = Admin.new()
	admin.key_override = key
	admin.project_id_override = int(args[0])
	var env_key: String = args[1]
	root.add_child(admin)

	var f: Dictionary = await admin.ensure_feature(FEATURE, "1", "Created by the Liveforge admin self-test.")
	_check(f["ok"], "ensure_feature (%s)" % ("created" if f.get("created") else "existing"), f.get("error", ""))
	var value := str(snappedf(randf_range(1.0, 99.0), 0.01))
	var set_res: Dictionary = await admin.set_feature_value(env_key, int(f["id"]), value, true)
	_check(set_res["ok"], "set_feature_value → %s" % value, set_res.get("error", ""))
	var st: Dictionary = await admin.get_feature_state(env_key, int(f["id"]))
	_check(st["ok"] and str(st["value"]) == value, "get_feature_state reads it back", str(st.get("value")))

	# The SDK (what games see) must serve the new value.
	var http := HTTPRequest.new()
	root.add_child(http)
	http.request(admin.base_url() + "identities/?identifier=liveforge-admin-probe", U.headers(env_key))
	var res: Array = await http.request_completed
	var flags := U.parse_flags(JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8()))
	var served: Variant = flags.get(FEATURE, {}).get("value")
	_check(str(served) == value, "SDK serves the live value", str(served))

	# Codegen against the REAL feature list must produce compiling GDScript.
	var listed: Dictionary = await admin.list_features()
	_check(listed["ok"] and (listed["data"] as Array).size() > 0, "list_features (%d)" % (listed.get("data", []) as Array).size(), str(listed.get("error", "")))
	var src: String = Codegen.generate(listed["data"], "probe", "now")
	var compiled := GDScript.new()
	compiled.source_code = src.replace("class_name Flags\n", "")
	_check(compiled.reload() == OK, "generated flags.gd compiles (%d lines)" % src.count("\n"), src.left(300))
	_check(src.contains("onboarding_style_variant") and src.contains("\"learn_by_doing\""), "multivariate variants listed", "")
	print("[admin_probe] PASS")
	quit(0)


func _check(ok: bool, what: String, detail: String) -> void:
	if ok:
		print("[admin_probe] ok   " + what)
	else:
		print("[admin_probe] FAIL " + what + " :: " + detail)
		quit(1)
