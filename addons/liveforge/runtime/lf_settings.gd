@tool
extends RefCounted
## Project-setting keys and defaults shared by the Liveforge runtime and the editor plugin.
## The client environment key is public by design (it ships in builds). The admin key is
## stored in EditorSettings only, so it can never end up in project.godot or an export.

const API_URL := "liveforge/connection/api_url"
const WEB_API_URL := "liveforge/connection/web_api_url"
const ENVIRONMENT_KEY := "liveforge/connection/environment_key"
## Flagsmith project id (not secret). Editor tooling uses it to create features for bindings.
const PROJECT_ID := "liveforge/connection/project_id"
## Flagsmith dashboard the editor dock opens. Empty = api_url without its /api/v1/ suffix.
const DASHBOARD_URL := "liveforge/connection/dashboard_url"
const REFRESH_INTERVAL := "liveforge/sync/refresh_interval_sec"
const DEV_REFRESH_INTERVAL := "liveforge/sync/dev_refresh_interval_sec"
const HOT_RELOAD_IN_DEBUG := "liveforge/sync/hot_reload_in_debug_builds"
const EVENTS_ENABLED := "liveforge/events/enabled"
const FLUSH_INTERVAL := "liveforge/events/flush_interval_sec"

## EditorSettings key (never a project setting).
const ADMIN_KEY_EDITOR := "liveforge/admin_api_key"

const DEFAULTS := {
	API_URL: "http://127.0.0.1:8000/api/v1/",
	WEB_API_URL: "",
	ENVIRONMENT_KEY: "",
	PROJECT_ID: 0,
	DASHBOARD_URL: "",
	REFRESH_INTERVAL: 60.0,
	DEV_REFRESH_INTERVAL: 2.0,
	HOT_RELOAD_IN_DEBUG: true,
	EVENTS_ENABLED: true,
	FLUSH_INTERVAL: 10.0,
}

const HINTS := {
	API_URL: "Self-hosted Flagsmith API, e.g. http://localhost:8000/api/v1/",
	WEB_API_URL: "HTTPS API URL used by Web exports (browsers block http from https pages). Empty = use api_url.",
	ENVIRONMENT_KEY: "Client-side environment key (public). Find it in Flagsmith › Environment settings › SDK keys.",
	PROJECT_ID: "Flagsmith project id, used by the editor to create features for inspector bindings.",
	DASHBOARD_URL: "Flagsmith dashboard opened by the editor dock. Empty = api_url without /api/v1/.",
	REFRESH_INTERVAL: "Seconds between flag refreshes in release builds (±10% jitter).",
	DEV_REFRESH_INTERVAL: "Seconds between refreshes in debug builds when hot reload is on.",
	HOT_RELOAD_IN_DEBUG: "Poll fast in debug builds so dashboard changes appear within seconds.",
	EVENTS_ENABLED: "Send experiment exposures and custom events to Flagsmith.",
	FLUSH_INTERVAL: "Seconds between event batch flushes.",
}


static func get_value(key: String) -> Variant:
	return ProjectSettings.get_setting(key, DEFAULTS.get(key))


## Baked into exported builds by the export plugin (e.g. the public SDK-edge URL for web builds).
const BUILD_CONFIG_FILE := "res://liveforge_build.json"
static var _build_config: Variant = null


static func build_value(key: String) -> String:
	if _build_config == null:
		_build_config = {}
		if FileAccess.file_exists(BUILD_CONFIG_FILE):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(BUILD_CONFIG_FILE))
			if parsed is Dictionary:
				_build_config = parsed
	return str(_build_config.get(key, ""))


## The client (environment) key: Project Settings, else the key baked in at export time
## (LIVEFORGE_ENVIRONMENT_KEY, see tools/export_web.ps1). Client keys are public by design.
static func environment_key() -> String:
	var key := str(get_value(ENVIRONMENT_KEY)).strip_edges()
	return key if not key.is_empty() else build_value("environment_key")


## API base URL for this platform, always ending in a slash. Web builds prefer the URL baked in at
## export time, then the web_api_url setting, then api_url.
static func api_url() -> String:
	var url := str(get_value(API_URL))
	if OS.has_feature("web"):
		var baked := build_value("web_api_url")
		var web_url := str(get_value(WEB_API_URL))
		if not baked.is_empty():
			url = baked
		elif not web_url.is_empty():
			url = web_url
	return normalize_url(url)


## Ensures a trailing slash and, outside browsers, maps `localhost` to 127.0.0.1: Godot resolves
## localhost to IPv6 ::1 first, while Docker publishes ports on IPv4, so requests would hang.
static func normalize_url(url: String) -> String:
	var u := url.strip_edges()
	if not OS.has_feature("web"):
		u = u.replace("://localhost:", "://127.0.0.1:").replace("://localhost/", "://127.0.0.1/")
	return u if u.ends_with("/") else u + "/"


## Registers every setting (with defaults and tooltips) so it shows in Project Settings › Liveforge.
static func register_all() -> void:
	var changed := false
	for key: String in DEFAULTS:
		var default: Variant = DEFAULTS[key]
		if not ProjectSettings.has_setting(key):
			ProjectSettings.set_setting(key, default)
			changed = true
		ProjectSettings.set_initial_value(key, default)
		ProjectSettings.add_property_info({
			"name": key,
			"type": typeof(default),
			"hint": PROPERTY_HINT_NONE,
			"hint_string": HINTS.get(key, ""),
		})
		ProjectSettings.set_as_basic(key, true)
	if changed:
		ProjectSettings.save()
