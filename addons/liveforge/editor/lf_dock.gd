@tool
extends VBoxContainer
## Liveforge dock: connect to a self-hosted Flagsmith stack in one click and see exactly which flags
## and values the game will receive. Built in code (no .tscn) so it themes itself with the editor.

const S := preload("res://addons/liveforge/runtime/lf_settings.gd")
const U := preload("res://addons/liveforge/runtime/lf_util.gd")
const ResultsPanel := preload("res://addons/liveforge/editor/lf_results_panel.gd")
const CREDENTIALS_PATH := "res://stack/.liveforge/credentials.json"
const EDITOR_IDENTITY := "liveforge-editor"
const DEFAULT_ENVIRONMENT := "Development"
const VALUE_PREVIEW_CHARS := 48

enum Status { IDLE, BUSY, OK, WARN, ERROR }

## Editor-only Admin API client, injected by the plugin.
var admin: Node

var _results_panel: VBoxContainer
var _status_label: Label
var _status_style: StyleBoxFlat
var _endpoint_label: Label
var _search: LineEdit
var _tree: Tree
var _empty: Label
var _footer: Label
var _http: HTTPRequest
var _flags := {}
var _dashboard_url := ""


func _ready() -> void:
	if _tree:
		return
	_build_ui()
	_refresh_endpoint_label()
	if _configured():
		_fetch()
	else:
		_set_status(Status.IDLE, "Not connected")
		_show_empty("No Flagsmith connected yet.\n\n1. In /stack run:  docker compose up -d\n2. Click  Import local stack  above.")


# --- UI -------------------------------------------------------------------------------------------

func _scale() -> float:
	return EditorInterface.get_editor_scale()


func _build_ui() -> void:
	var s := _scale()
	size_flags_vertical = SIZE_EXPAND_FILL
	add_theme_constant_override("separation", int(6 * s))

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Liveforge"
	title.add_theme_font_size_override("font_size", int(15 * s))
	title.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	header.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(spacer)
	header.add_child(_make_status_pill())
	add_child(header)

	_endpoint_label = Label.new()
	_endpoint_label.add_theme_color_override("font_color", get_theme_color("font_readonly_color", "Editor"))
	_endpoint_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_endpoint_label)

	var actions := HBoxContainer.new()
	actions.add_child(_make_button("Import local stack", "Load", "Read stack/.liveforge/credentials.json (written by docker compose) and connect.", _import_local_stack))
	actions.add_child(_make_button("Refresh", "Reload", "Fetch the flags the game would receive right now.", _fetch))
	actions.add_child(_make_button("", "ExternalLink", "Open the Flagsmith dashboard.", _open_dashboard))
	add_child(actions)

	var tabs := TabContainer.new()
	tabs.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(tabs)
	var flags_tab := VBoxContainer.new()
	flags_tab.name = "Flags"
	flags_tab.add_theme_constant_override("separation", int(6 * s))
	tabs.add_child(flags_tab)
	_results_panel = ResultsPanel.new()
	_results_panel.name = "Experiments"
	_results_panel.admin = admin
	tabs.add_child(_results_panel)
	tabs.tab_changed.connect(func(i: int) -> void:
		if tabs.get_tab_control(i) == _results_panel:
			_results_panel.load_experiments(false))

	_search = LineEdit.new()
	_search.placeholder_text = "Filter flags…"
	_search.clear_button_enabled = true
	_search.right_icon = get_theme_icon("Search", "EditorIcons")
	_search.text_changed.connect(func(_t: String) -> void: _render())
	flags_tab.add_child(_search)

	_tree = Tree.new()
	_tree.columns = 3
	_tree.hide_root = true
	_tree.column_titles_visible = true
	_tree.set_column_title(0, "Flag")
	_tree.set_column_title(1, "State")
	_tree.set_column_title(2, "Value / variant")
	_tree.set_column_expand(0, true)
	_tree.set_column_expand_ratio(0, 3)
	_tree.set_column_expand(1, false)
	_tree.set_column_custom_minimum_width(1, int(64 * s))
	_tree.set_column_expand(2, true)
	_tree.set_column_expand_ratio(2, 3)
	_tree.size_flags_vertical = SIZE_EXPAND_FILL
	_tree.custom_minimum_size.y = 180 * s
	flags_tab.add_child(_tree)

	_empty = Label.new()
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.add_theme_color_override("font_color", get_theme_color("font_readonly_color", "Editor"))
	_empty.visible = false
	flags_tab.add_child(_empty)

	_footer = Label.new()
	_footer.add_theme_font_size_override("font_size", int(11 * s))
	_footer.add_theme_color_override("font_color", get_theme_color("font_readonly_color", "Editor"))
	add_child(_footer)

	_http = HTTPRequest.new()
	_http.timeout = 6.0
	_http.request_completed.connect(_on_fetch_completed)
	add_child(_http)


func _make_status_pill() -> PanelContainer:
	var s := _scale()
	var pill := PanelContainer.new()
	_status_style = StyleBoxFlat.new()
	_status_style.set_corner_radius_all(int(9 * s))
	_status_style.content_margin_left = 8 * s
	_status_style.content_margin_right = 8 * s
	_status_style.content_margin_top = 2 * s
	_status_style.content_margin_bottom = 2 * s
	pill.add_theme_stylebox_override("panel", _status_style)
	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", int(11 * s))
	pill.add_child(_status_label)
	return pill


func _make_button(text: String, icon: String, tooltip: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = get_theme_icon(icon, "EditorIcons")
	b.tooltip_text = tooltip
	b.flat = text.is_empty()
	b.pressed.connect(callback)
	return b


func _status_color(status: Status) -> Color:
	match status:
		Status.OK:
			return get_theme_color("success_color", "Editor")
		Status.WARN, Status.BUSY:
			return get_theme_color("warning_color", "Editor")
		Status.ERROR:
			return get_theme_color("error_color", "Editor")
	return get_theme_color("font_readonly_color", "Editor")


func _set_status(status: Status, text: String) -> void:
	var c := _status_color(status)
	_status_label.text = "● " + text
	_status_label.add_theme_color_override("font_color", c)
	_status_style.bg_color = Color(c, 0.16)


func _show_empty(message: String) -> void:
	_empty.text = message
	_empty.visible = true
	_tree.visible = false


func _toast(message: String, severity := EditorToaster.SEVERITY_INFO) -> void:
	EditorInterface.get_editor_toaster().push_toast("Liveforge: " + message, severity)


# --- Connection -----------------------------------------------------------------------------------

func _configured() -> bool:
	return not str(S.get_value(S.ENVIRONMENT_KEY)).is_empty() and not str(S.get_value(S.API_URL)).is_empty()


func _api_url() -> String:
	return S.normalize_url(str(S.get_value(S.API_URL)))


func _refresh_endpoint_label() -> void:
	if not _configured():
		_endpoint_label.text = "Self-hosted Flagsmith · not configured"
		return
	var key := str(S.get_value(S.ENVIRONMENT_KEY))
	_endpoint_label.text = "%s · env %s…%s" % [_api_url(), key.left(4), key.right(4)]
	_endpoint_label.tooltip_text = _api_url()


func _import_local_stack() -> void:
	if not FileAccess.file_exists(CREDENTIALS_PATH):
		_set_status(Status.WARN, "Stack not found")
		_show_empty("Couldn't find %s.\n\nStart the stack first:\n  cd stack\n  docker compose up -d\nthen click Import again." % CREDENTIALS_PATH)
		_toast("start the stack with `docker compose up -d` in /stack first.", EditorToaster.SEVERITY_WARNING)
		return
	var creds: Variant = JSON.parse_string(FileAccess.get_file_as_string(CREDENTIALS_PATH))
	if not (creds is Dictionary):
		_set_status(Status.ERROR, "Bad credentials file")
		return
	var envs: Variant = creds.get("environments", {})
	var env: Variant = envs.get(DEFAULT_ENVIRONMENT) if envs is Dictionary else null
	if not (env is Dictionary) or str(env.get("client_key", "")).is_empty():
		_set_status(Status.ERROR, "No %s key" % DEFAULT_ENVIRONMENT)
		return
	# Desktop/editor builds talk plain HTTP to localhost; Web builds need the HTTPS (Caddy) URL.
	ProjectSettings.set_setting(S.API_URL, str(creds.get("api_url_internal", S.DEFAULTS[S.API_URL])))
	ProjectSettings.set_setting(S.WEB_API_URL, str(creds.get("api_url", "")))
	ProjectSettings.set_setting(S.ENVIRONMENT_KEY, str(env["client_key"]))
	ProjectSettings.set_setting(S.PROJECT_ID, int(creds.get("project_id", 0)))
	ProjectSettings.save()
	# The admin key is for editor tooling only: EditorSettings, never project.godot.
	var admin := str(creds.get("master_api_key", ""))
	if not admin.is_empty():
		EditorInterface.get_editor_settings().set_setting(S.ADMIN_KEY_EDITOR, admin)
	_dashboard_url = str(creds.get("dashboard_url", ""))
	_refresh_endpoint_label()
	_toast("connected to the local stack (%s environment)." % DEFAULT_ENVIRONMENT)
	_fetch()


func _open_dashboard() -> void:
	var url := _dashboard_url
	if url.is_empty():
		url = _api_url().trim_suffix("/").trim_suffix("/api/v1")
	OS.shell_open(url)


func _fetch() -> void:
	if not _configured():
		_set_status(Status.IDLE, "Not connected")
		return
	_set_status(Status.BUSY, "Syncing…")
	_http.cancel_request()
	var err := _http.request(_api_url() + "identities/?identifier=" + EDITOR_IDENTITY,
			U.headers(str(S.get_value(S.ENVIRONMENT_KEY))), HTTPClient.METHOD_GET)
	if err != OK:
		_set_status(Status.ERROR, "Request failed")


func _on_fetch_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		_set_status(Status.ERROR, "Unreachable")
		_show_empty("Can't reach Flagsmith at %s.\nIs the stack running?  (docker compose up -d in /stack)" % _api_url())
		return
	if code == 401 or code == 403:
		_set_status(Status.ERROR, "Key rejected")
		_show_empty("Flagsmith rejected the environment key (HTTP %d). Click Import local stack to refresh it." % code)
		return
	if code < 200 or code >= 300:
		_set_status(Status.ERROR, "HTTP %d" % code)
		return
	var payload: Variant = JSON.parse_string(body.get_string_from_utf8())
	_flags = U.parse_flags(payload)
	_save_snapshot(payload)
	_set_status(Status.OK, "Connected")
	_render()


## The export plugin bakes this snapshot into builds as first-launch defaults (see lf_export_plugin.gd).
func _save_snapshot(payload: Variant) -> void:
	if not (payload is Dictionary) or not (payload.get("flags") is Array):
		return
	var f := FileAccess.open("res://.godot/liveforge_flags_snapshot.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"flags": payload["flags"], "saved_from": EDITOR_IDENTITY}))


func _render() -> void:
	_tree.clear()
	var root := _tree.create_item()
	var needle := _search.text.strip_edges().to_lower()
	var names := _flags.keys()
	names.sort()
	var shown := 0
	var on_color := get_theme_color("success_color", "Editor")
	var off_color := get_theme_color("font_readonly_color", "Editor")
	var exp_color := get_theme_color("accent_color", "Editor")
	for name: String in names:
		if not needle.is_empty() and not name.to_lower().contains(needle):
			continue
		var f: Dictionary = _flags[name]
		var item := _tree.create_item(root)
		item.set_text(0, name)
		item.set_tooltip_text(0, "%s flag" % str(f["type"]).to_lower())
		var on: bool = f["enabled"]
		item.set_text(1, "ON" if on else "off")
		item.set_custom_color(1, on_color if on else off_color)
		var shown_value := str(f["value"]) if f["value"] != null else "—"
		if not str(f["variant"]).is_empty():
			shown_value = "%s  (%s)" % [f["variant"], shown_value]
		item.set_text(2, shown_value.left(VALUE_PREVIEW_CHARS) + ("…" if shown_value.length() > VALUE_PREVIEW_CHARS else ""))
		item.set_tooltip_text(2, shown_value)
		if f["in_experiment"]:
			item.set_custom_color(2, exp_color)
			item.set_tooltip_text(2, "In running experiment #%d · %s" % [f["experiment_id"], shown_value])
		shown += 1
	if _flags.is_empty():
		_show_empty("Connected, but this environment has no flags yet.")
	else:
		_empty.visible = false
		_tree.visible = true
	_footer.text = "%d of %d flags · synced %s · as identity '%s'" % [shown, _flags.size(), Time.get_time_string_from_system(), EDITOR_IDENTITY]
