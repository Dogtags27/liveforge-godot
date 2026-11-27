@tool
extends EditorExportPlugin
## Export-time safety and robustness:
## 1. If the editor's Flagsmith ADMIN key appears in any exported text file, that file is skipped
##    and the export is marked failed with the file name (the key must never ship in a game).
## 2. Bakes the last flag snapshot fetched by the dock into the build as res://liveforge_defaults.json,
##    so a first launch with no network still gets environment values instead of code defaults.

const S := preload("res://addons/liveforge/runtime/lf_settings.gd")
const DEFAULTS_PATH := "res://liveforge_defaults.json"
const SNAPSHOT_PATH := "res://.godot/liveforge_flags_snapshot.json"
const TEXT_EXTENSIONS := ["gd", "tscn", "tres", "cfg", "json", "txt", "md", "csv", "godot", "import"]

var _admin_key := ""
var _leaks := PackedStringArray()


func _get_name() -> String:
	return "Liveforge"


static func contains_secret(bytes: PackedByteArray, secret: String) -> bool:
	return not secret.is_empty() and bytes.get_string_from_utf8().contains(secret)


## Content of res://liveforge_build.json for this export (pure, for tests), from the environment
## variables tools/export_web.ps1 sets:
##   LIVEFORGE_WEB_API_URL      the public SDK-only edge for web builds
##   LIVEFORGE_ENVIRONMENT_KEY  the client key, used when Project Settings has none
## A key equal to the admin key is never baked. {} = nothing to bake.
static func build_config(features: PackedStringArray, web_api: String, env_key: String, admin_key: String) -> Dictionary:
	var config := {}
	if "web" in features and not web_api.strip_edges().is_empty():
		config["web_api_url"] = web_api.strip_edges()
	var key := env_key.strip_edges()
	if not key.is_empty() and key != admin_key.strip_edges():
		config["environment_key"] = key
	return config


func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var es := EditorInterface.get_editor_settings()
	_admin_key = str(es.get_setting(S.ADMIN_KEY_EDITOR)) if es.has_setting(S.ADMIN_KEY_EDITOR) else ""
	_leaks.clear()
	var env_key := OS.get_environment("LIVEFORGE_ENVIRONMENT_KEY")
	if not _admin_key.is_empty() and env_key.strip_edges() == _admin_key.strip_edges():
		_leaks.append("LIVEFORGE_ENVIRONMENT_KEY")
	var config := build_config(features, OS.get_environment("LIVEFORGE_WEB_API_URL"), env_key, _admin_key)
	if not config.is_empty():
		add_file(S.BUILD_CONFIG_FILE, JSON.stringify(config).to_utf8_buffer(), false)
	if FileAccess.file_exists(SNAPSHOT_PATH):
		var bytes := FileAccess.get_file_as_bytes(SNAPSHOT_PATH)
		if contains_secret(bytes, _admin_key):
			_leaks.append(SNAPSHOT_PATH)
		else:
			add_file(DEFAULTS_PATH, bytes, false)


func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
	if _admin_key.is_empty() or not (path.get_extension().to_lower() in TEXT_EXTENSIONS):
		return
	if contains_secret(FileAccess.get_file_as_bytes(path), _admin_key):
		_leaks.append(path)
		skip()


func _export_end() -> void:
	if _leaks.is_empty():
		return
	var msg := "Flagsmith ADMIN key found in %s. Those files were left out of the build; remove the key from them (it belongs in Editor Settings only)." % ", ".join(_leaks)
	push_error("[Liveforge] " + msg)
	var platform := get_export_platform()
	if platform:
		platform.add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR, "Liveforge", msg)
