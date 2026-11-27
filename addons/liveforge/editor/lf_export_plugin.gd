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


func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var es := EditorInterface.get_editor_settings()
	_admin_key = str(es.get_setting(S.ADMIN_KEY_EDITOR)) if es.has_setting(S.ADMIN_KEY_EDITOR) else ""
	_leaks.clear()
	# Web builds can be pointed at a public SDK-only edge at export time (tools/export_web.ps1).
	var web_api := OS.get_environment("LIVEFORGE_WEB_API_URL")
	if "web" in features and not web_api.is_empty():
		add_file(S.BUILD_CONFIG_FILE, JSON.stringify({"web_api_url": web_api}).to_utf8_buffer(), false)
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
