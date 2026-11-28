@tool
extends VBoxContainer
## Liveforge dock: connect to a self-hosted Flagsmith stack in one click, see exactly which flags
## and values the game receives, and edit simple flags inline (writes go through the Admin API
## with a short debounce). Flags in an active experiment are locked. Built in code (no .tscn) so
## it themes itself with the editor.

const S := preload("res://addons/liveforge/runtime/lf_settings.gd")
const U := preload("res://addons/liveforge/runtime/lf_util.gd")
const UI := preload("res://addons/liveforge/editor/lf_ui.gd")
const EmptyState := preload("res://addons/liveforge/editor/lf_empty_state.gd")
const FlagRow := preload("res://addons/liveforge/editor/lf_flag_row.gd")
const ResultsPanel := preload("res://addons/liveforge/editor/lf_results_panel.gd")
const Codegen := preload("res://addons/liveforge/editor/lf_codegen.gd")
const CREDENTIALS_PATH := "res://stack/.liveforge/credentials.json"
const EDITOR_IDENTITY := "liveforge-editor"
const DEFAULT_ENVIRONMENT := "Development"
const PERSONAS_PATH := "res://liveforge/personas.json"
const VIEW_AS_FILE := "res://.godot/liveforge_view_as.json"
const SNAPSHOT_PATH := "res://.godot/liveforge_flags_snapshot.json"
## Starter personas written on first use (teams edit res://liveforge/personas.json).
const DEFAULT_PERSONAS := [
	{"name": "New mobile player", "identity": "persona-new-mobile", "traits": {"platform": "Android", "playtime_min": 0, "cohort": "preview"}},
	{"name": "Veteran PC player", "identity": "persona-veteran-pc", "traits": {"platform": "Windows", "playtime_min": 900, "runs_completed": 3, "cohort": "preview"}},
]
## Experiment statuses that make Liveforge treat the feature as locked.
const LOCKING_STATUSES := ["created", "running", "paused"]
const CLOCK_SEC := 5.0
const AUTO_REFRESH_AFTER_SEC := 60.0
const RETRY_ON_SHOW_SEC := 10.0
const FETCH_TIMEOUT_SEC := 6.0

enum Conn { NOT_CONFIGURED, CONNECTING, CONNECTED, OFFLINE, REJECTED, ERROR }
enum Menu { IMPORT_STACK, CODEGEN, EDIT_PERSONAS, ADMIN_KEY, PROJECT_SETTINGS, COPY_NAME, COPY_CODE, OPEN_FLAG }

## Editor-only Admin API client, injected by the plugin.
var admin: Node

# --- UI
var _tabs: TabContainer
var _status_pill: PanelContainer
var _env_chip: PanelContainer
var _host_label: Label
var _sync_label: Label
var _refresh_button: Button
var _dashboard_button: Button
var _results_panel: ResultsPanel
var _search: LineEdit
var _persona_picker: OptionButton
var _banner_holder: VBoxContainer
var _banner_key := ""
var _scroll: ScrollContainer
var _list: VBoxContainer
var _no_match: Label
var _state: EmptyState
var _footer: Label
var _row_menu: PopupMenu
var _http: HTTPRequest
var _write_timer: Timer

# --- Data
var _conn := Conn.NOT_CONFIGURED
var _conn_detail := ""
var _flags := {}              # name → parsed flag as served to the current identity (U.parse_flag)
var _feature_ids := {}        # name → Flagsmith feature id
var _multivariate := {}       # name → true for multivariate features
var _served_experiments := {} # name → {id, name, status} from the identity response's metadata
var _env_states := {}         # feature id → {state_id, enabled, value}: the environment default
var _experiments := {}        # name → {id, name, status} from the Admin API (active ones only)
var _env_info := {}           # {key, name, banner, change_requests, versioning}
var _admin_state := ""        # "" (unknown), "ok", "missing", "rejected", "error"
var _admin_error := ""
var _last_sync := 0.0
var _last_attempt := 0.0
var _syncing := false
var _generation := 0
var _settings_signature := ""
var _admin_signature := ""
var _rows := {}               # name → FlagRow
var _pending := {}            # name → fields waiting to be written
var _flushing := false
var _menu_flag := ""
var _personas: Array = []
var _persona: Dictionary = {}


func _ready() -> void:
	if _tabs:
		return
	_build_ui()
	_settings_signature = _connection_signature()
	_admin_signature = _admin_key_signature()
	ProjectSettings.settings_changed.connect(_on_project_settings_changed)
	EditorInterface.get_editor_settings().settings_changed.connect(_on_editor_settings_changed)
	refresh()


## Showing the dock re-syncs stale data, or retries after an error.
func _notification(what: int) -> void:
	if what != NOTIFICATION_VISIBILITY_CHANGED or _tabs == null or not is_visible_in_tree() or not _configured() or _syncing:
		return
	var now := Time.get_unix_time_from_system()
	var stale := _last_sync > 0.0 and now - _last_sync > AUTO_REFRESH_AFTER_SEC
	var retry := _conn in [Conn.OFFLINE, Conn.ERROR] and now - _last_attempt > RETRY_ON_SHOW_SEC
	if stale or retry:
		refresh()


## Selects "flags" or "experiments", optionally "experiments:<id>" (used by the QA screenshot hook).
func select_tab(tab_name: String) -> void:
	var parts := tab_name.to_lower().split(":")
	if parts[0].begins_with("exp"):
		_on_experiment_pressed(parts[1].to_int() if parts.size() > 1 and parts[1].is_valid_int() else -1)
	else:
		_tabs.current_tab = 0


# --- UI -------------------------------------------------------------------------------------------

func _build_ui() -> void:
	size_flags_vertical = SIZE_EXPAND_FILL
	add_theme_constant_override("separation", UI.px(4))

	# Header, line 1: title, connection pill, actions.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", UI.px(6))
	var title := Label.new()
	title.text = "Liveforge"
	UI.bold(title)
	title.add_theme_font_size_override("font_size", roundi(UI.font_size() * 1.15))
	title.tooltip_text = "Liveforge: live-ops for Godot on self-hosted Flagsmith."
	title.mouse_filter = MOUSE_FILTER_PASS
	head.add_child(title)
	_status_pill = UI.pill("", UI.color("font_readonly_color"))
	head.add_child(_status_pill)
	head.add_child(UI.spacer())
	_refresh_button = UI.icon_button("Reload", "Refresh flags, environment defaults and experiments from Flagsmith.", refresh)
	head.add_child(_refresh_button)
	_dashboard_button = UI.icon_button("ExternalLink", "", _open_dashboard, "Dashboard")
	head.add_child(_dashboard_button)
	var more := MenuButton.new()
	more.icon = UI.icon("GuiTabMenuHl")
	more.flat = true
	more.tooltip_text = "More Liveforge actions."
	var pm := more.get_popup()
	pm.add_icon_item(UI.icon("Load"), "Import local stack (%s)" % DEFAULT_ENVIRONMENT, Menu.IMPORT_STACK)
	pm.set_item_tooltip(-1, "Read %s (written by the stack's bootstrap) and connect this project to its %s environment." % [CREDENTIALS_PATH, DEFAULT_ENVIRONMENT])
	pm.add_icon_item(UI.icon("Script"), "Generate typed flags", Menu.CODEGEN)
	pm.set_item_tooltip(-1, "Write %s with an autocompletable accessor per Flagsmith feature (Flags.player_speed())." % Codegen.OUTPUT_PATH)
	pm.add_icon_item(UI.icon("Edit"), "Edit personas", Menu.EDIT_PERSONAS)
	pm.set_item_tooltip(-1, "Open %s: the players you can preview with 'View as'." % PERSONAS_PATH)
	pm.add_separator()
	pm.add_icon_item(UI.icon("Key"), "Admin key (Editor Settings)…", Menu.ADMIN_KEY)
	pm.set_item_tooltip(-1, "Editor Settings › Liveforge › Admin Api Key. Stored per user, never in the project or an export.")
	pm.add_icon_item(UI.icon("Tools"), "Connection (Project Settings)…", Menu.PROJECT_SETTINGS)
	pm.set_item_tooltip(-1, "Project Settings › Liveforge › Connection: API URL, environment key, project id, dashboard URL.")
	pm.id_pressed.connect(_on_menu)
	head.add_child(more)
	add_child(head)

	# Header, line 2: environment, host, last sync.
	var sub := HBoxContainer.new()
	sub.add_theme_constant_override("separation", UI.px(6))
	_env_chip = UI.pill("", UI.color("accent_color"))
	sub.add_child(_env_chip)
	_host_label = Label.new()
	_host_label.size_flags_horizontal = SIZE_EXPAND_FILL
	_host_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_host_label.mouse_filter = MOUSE_FILTER_PASS
	UI.muted(_host_label)
	UI.small(_host_label)
	sub.add_child(_host_label)
	_sync_label = Label.new()
	_sync_label.mouse_filter = MOUSE_FILTER_PASS
	UI.muted(_sync_label)
	UI.small(_sync_label)
	sub.add_child(_sync_label)
	add_child(sub)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(_tabs)
	_tabs.add_child(_build_flags_tab())
	_tabs.set_tab_icon(0, UI.icon("CheckButton"))
	_tabs.set_tab_tooltip(0, "Every flag this environment serves, with inline editing for simple values.")
	_results_panel = ResultsPanel.new()
	_results_panel.name = "Experiments"
	_results_panel.admin = admin
	_tabs.add_child(_results_panel)
	_tabs.set_tab_icon(1, UI.icon("Signals"))
	_tabs.set_tab_tooltip(1, "Flagsmith Experimentation results: lift, credible interval, chance to win, and Ship winner.")
	_tabs.tab_changed.connect(func(i: int) -> void:
		if _tabs.get_tab_control(i) == _results_panel:
			_results_panel.load_experiments(false))

	_http = HTTPRequest.new()
	_http.timeout = FETCH_TIMEOUT_SEC
	_http.request_completed.connect(_on_fetch_completed)
	add_child(_http)
	_write_timer = Timer.new()
	_write_timer.one_shot = true
	_write_timer.timeout.connect(_flush_writes)
	add_child(_write_timer)
	var clock := Timer.new()
	clock.wait_time = CLOCK_SEC
	clock.autostart = true
	clock.timeout.connect(_update_sync_label)
	add_child(clock)
	_row_menu = PopupMenu.new()
	_row_menu.id_pressed.connect(_on_menu)
	add_child(_row_menu)
	_refresh_header()


func _build_flags_tab() -> Control:
	var tab := VBoxContainer.new()
	tab.name = "Flags"
	tab.add_theme_constant_override("separation", UI.px(5))

	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", UI.px(4))
	_search = LineEdit.new()
	_search.placeholder_text = "Filter flags"
	_search.clear_button_enabled = true
	_search.right_icon = UI.icon("Search")
	_search.size_flags_horizontal = SIZE_EXPAND_FILL
	_search.size_flags_stretch_ratio = 1.2
	_search.tooltip_text = "Show only flags whose name contains this text."
	_search.text_changed.connect(func(_t: String) -> void: _apply_filter())
	tools.add_child(_search)
	_persona_picker = OptionButton.new()
	_persona_picker.size_flags_horizontal = SIZE_EXPAND_FILL
	_persona_picker.clip_text = true
	_persona_picker.fit_to_longest_item = false
	_persona_picker.tooltip_text = "View as: see exactly what a kind of player gets. Flagsmith evaluates the persona's traits against your segments (transient identity: nothing is stored). Edit the list in %s." % PERSONAS_PATH
	_persona_picker.item_selected.connect(_on_persona_selected)
	tools.add_child(_persona_picker)
	tools.add_child(UI.icon_button("PlayScene", "Play as this persona: runs the main scene with the selected persona's identity and traits (event tracking is off in previews).", _play_as_persona))
	tab.add_child(tools)
	_load_personas()

	_banner_holder = VBoxContainer.new()
	tab.add_child(_banner_holder)

	_state = EmptyState.new()
	_state.visible = false
	tab.add_child(_state)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size.y = UI.px(120)
	var list_box := VBoxContainer.new()
	list_box.size_flags_horizontal = SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 0)
	_scroll.add_child(list_box)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 0)
	list_box.add_child(_list)
	_no_match = Label.new()
	_no_match.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_no_match.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_no_match.visible = false
	UI.muted(_no_match)
	list_box.add_child(_no_match)
	tab.add_child(_scroll)

	_footer = Label.new()
	_footer.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_footer.mouse_filter = MOUSE_FILTER_PASS
	UI.muted(_footer)
	UI.small(_footer)
	tab.add_child(_footer)
	return tab


func _toast(message: String, severity := EditorToaster.SEVERITY_INFO, tooltip := "") -> void:
	EditorInterface.get_editor_toaster().push_toast("Liveforge: " + message, severity, tooltip)


# --- Connection -----------------------------------------------------------------------------------

func _env_key() -> String:
	return str(S.get_value(S.ENVIRONMENT_KEY)).strip_edges()


func _configured() -> bool:
	return not _env_key().is_empty() and not str(S.get_value(S.API_URL)).strip_edges().is_empty()


func _api_url() -> String:
	return S.normalize_url(str(S.get_value(S.API_URL)))


func _has_admin_key() -> bool:
	return admin != null and not str(admin.admin_key()).is_empty()


func _connection_signature() -> String:
	return "%s|%s|%s" % [str(S.get_value(S.API_URL)), _env_key(), str(S.get_value(S.PROJECT_ID))]


## Changes only when the admin key changes (the key itself is never kept or shown).
func _admin_key_signature() -> String:
	return str(hash(str(admin.admin_key()))) if admin else ""


func _on_project_settings_changed() -> void:
	var sig := _connection_signature()
	if sig != _settings_signature:
		_settings_signature = sig
		_reset_connection()
		refresh()
	else:
		_refresh_header()


## Forgets everything read from the previous server/environment (a new one is about to load).
func _reset_connection() -> void:
	_generation += 1
	_http.cancel_request()
	_syncing = false
	_conn = Conn.NOT_CONFIGURED
	_flags = {}
	_env_states = {}
	_experiments = {}
	_served_experiments = {}
	_env_info = {}
	_admin_state = ""
	_last_sync = 0.0
	_pending = {}
	_results_panel.reset()


func _on_editor_settings_changed() -> void:
	var sig := _admin_key_signature()
	if sig != _admin_signature:
		_admin_signature = sig
		_env_info = {}
		refresh()


## The configured dashboard URL, else the API URL without its /api/v1/ suffix.
func _dashboard_base() -> String:
	var url := str(S.get_value(S.DASHBOARD_URL)).strip_edges()
	if url.is_empty():
		url = str(S.get_value(S.API_URL)).strip_edges()
		var cut := url.find("/api/v1")
		if cut >= 0:
			url = url.left(cut)
	return url.trim_suffix("/") + "/" if not url.is_empty() else ""


func _dashboard_url(feature_id := -1) -> String:
	var base := _dashboard_base()
	var project := int(S.get_value(S.PROJECT_ID))
	if base.is_empty() or project <= 0 or _env_key().is_empty():
		return base
	var url := base + "project/%d/environment/%s/features" % [project, _env_key()]
	return url + ("?feature=%d" % feature_id if feature_id >= 0 else "")


func _open_dashboard() -> void:
	var url := _dashboard_url()
	if url.is_empty():
		_toast("no dashboard URL: set Project Settings › Liveforge › Connection › Dashboard Url (or Api Url).", EditorToaster.SEVERITY_WARNING)
		return
	OS.shell_open(url)


func _env_name() -> String:
	if not str(_env_info.get("name", "")).is_empty() and _env_info.get("key") == _env_key():
		return str(_env_info["name"])
	# No admin key: name the environment from the local stack's credentials when they match.
	if FileAccess.file_exists(CREDENTIALS_PATH):
		var creds: Variant = JSON.parse_string(FileAccess.get_file_as_string(CREDENTIALS_PATH))
		var envs: Variant = creds.get("environments", {}) if creds is Dictionary else {}
		if envs is Dictionary:
			for n: String in envs:
				if envs[n] is Dictionary and str(envs[n].get("client_key", "")) == _env_key():
					return n
	return "env %s…" % _env_key().left(6)


func _is_production() -> bool:
	return _env_name().to_lower().contains("prod")


func _who() -> String:
	return "persona '%s'" % _persona.get("name", "") if not _persona.is_empty() else "identity '%s'" % EDITOR_IDENTITY


func _set_conn(conn: Conn, detail := "") -> void:
	_conn = conn
	_conn_detail = detail
	_refresh_header()


func _refresh_header() -> void:
	if _status_pill == null:
		return
	var text := ""
	var tint := UI.color("font_readonly_color")
	var tip := ""
	match _conn:
		Conn.NOT_CONFIGURED:
			text = "● Not configured"
			tip = "No Flagsmith connection yet. Import the local stack, or set Project Settings › Liveforge › Connection."
		Conn.CONNECTING:
			text = "● Connecting…"
			tip = "Contacting %s" % _api_url()
		Conn.CONNECTED:
			text = "● Connected"
			tint = UI.color("success_color")
			tip = "Flags fetched from %s as %s." % [_api_url(), _who()]
		Conn.OFFLINE:
			text = "● Offline"
			tint = UI.color("error_color")
			tip = "Nothing answered at %s. %s" % [_api_url(), _conn_detail]
		Conn.REJECTED:
			text = "● Key rejected"
			tint = UI.color("error_color")
			tip = "Flagsmith rejected the environment key (%s)." % _conn_detail
		Conn.ERROR:
			text = "● Error"
			tint = UI.color("error_color")
			tip = "Flagsmith answered %s." % _conn_detail
	UI.set_chip(_status_pill, text, tint)
	_status_pill.tooltip_text = tip

	var configured := _configured()
	_env_chip.visible = configured
	if configured:
		var banner := Color.html(str(_env_info.get("banner", ""))) if Color.html_is_valid(str(_env_info.get("banner", ""))) else UI.color("accent_color")
		UI.set_chip(_env_chip, _env_name(), UI.color("error_color") if _is_production() else banner)
		var key := _env_key()
		_env_chip.tooltip_text = "Flagsmith environment '%s' (client key %s…%s, public by design).\nInline edits change this environment's defaults.%s" % [
			_env_name(), key.left(4), key.right(4), "\nProduction: edits reach live players immediately." if _is_production() else ""]
		var host := _api_url().trim_prefix("https://").trim_prefix("http://").trim_suffix("/")
		_host_label.text = host.trim_suffix("/api/v1")
		_host_label.tooltip_text = "Flagsmith API: %s" % _api_url()
	else:
		_host_label.text = "self-hosted Flagsmith"
		_host_label.tooltip_text = "Set the API URL and environment key in Project Settings › Liveforge › Connection."
	var dash := _dashboard_url()
	_dashboard_button.disabled = dash.is_empty()
	_dashboard_button.tooltip_text = ("Open the Flagsmith dashboard on this environment's features:\n%s\nSet Project Settings › Liveforge › Connection › Dashboard Url to override." % dash) if not dash.is_empty() \
			else "Set Project Settings › Liveforge › Connection › Dashboard Url (or Api Url) first."
	_update_sync_label()


func _update_sync_label() -> void:
	if _sync_label == null:
		return
	if _syncing:
		_sync_label.text = "retrying…" if _conn in [Conn.OFFLINE, Conn.ERROR, Conn.REJECTED] else "syncing…"
	elif _last_sync > 0.0:
		_sync_label.text = "synced " + UI.ago(_last_sync)
	else:
		_sync_label.text = ""
	_sync_label.tooltip_text = "Last sync: %s (local time)." % Time.get_datetime_string_from_unix_time(int(_last_sync + _tz_offset()), true) if _last_sync > 0.0 else "Not synced yet."


static func _tz_offset() -> float:
	return float(Time.get_time_zone_from_system().get("bias", 0)) * 60.0


func _import_local_stack() -> void:
	if not FileAccess.file_exists(CREDENTIALS_PATH):
		_show_state("Unlinked", "Local stack not found", "Couldn't find %s.\nStart the stack first (cd stack, then docker compose up -d), then import again." % CREDENTIALS_PATH,
				[{"text": "Try again", "icon": "Reload", "tooltip": "Look for the credentials file again.", "callback": _import_local_stack}])
		_toast("start the stack with `docker compose up -d` in /stack first.", EditorToaster.SEVERITY_WARNING)
		return
	var creds: Variant = JSON.parse_string(FileAccess.get_file_as_string(CREDENTIALS_PATH))
	if not (creds is Dictionary):
		_toast("couldn't parse %s." % CREDENTIALS_PATH, EditorToaster.SEVERITY_ERROR)
		return
	var envs: Variant = creds.get("environments", {})
	var env: Variant = envs.get(DEFAULT_ENVIRONMENT) if envs is Dictionary else null
	if not (env is Dictionary) or str(env.get("client_key", "")).is_empty():
		_toast("%s has no %s environment key." % [CREDENTIALS_PATH, DEFAULT_ENVIRONMENT], EditorToaster.SEVERITY_ERROR)
		return
	# Desktop/editor builds talk plain HTTP to localhost; Web builds need the HTTPS (Caddy) URL.
	ProjectSettings.set_setting(S.API_URL, str(creds.get("api_url_internal", S.DEFAULTS[S.API_URL])))
	ProjectSettings.set_setting(S.WEB_API_URL, str(creds.get("api_url", "")))
	ProjectSettings.set_setting(S.ENVIRONMENT_KEY, str(env["client_key"]))
	ProjectSettings.set_setting(S.PROJECT_ID, int(creds.get("project_id", 0)))
	ProjectSettings.save()
	# The admin key is for editor tooling only: EditorSettings, never project.godot.
	var admin_key := str(creds.get("master_api_key", ""))
	if not admin_key.is_empty():
		EditorInterface.get_editor_settings().set_setting(S.ADMIN_KEY_EDITOR, admin_key)
	_settings_signature = _connection_signature()
	_admin_signature = _admin_key_signature()
	_reset_connection()
	_toast("connected to the local stack (%s environment)." % DEFAULT_ENVIRONMENT)
	refresh()


func _open_admin_key_settings() -> void:
	if not UI.open_editor_settings():
		_toast("open Editor › Editor Settings… › Liveforge › Admin Api Key and paste your Flagsmith admin key.", EditorToaster.SEVERITY_INFO)


func _open_connection_settings() -> void:
	if not UI.open_project_settings():
		_toast("open Project › Project Settings… › Liveforge › Connection.", EditorToaster.SEVERITY_INFO)


func _on_menu(id: int) -> void:
	match id:
		Menu.IMPORT_STACK:
			_import_local_stack()
		Menu.CODEGEN:
			_generate_typed_flags()
		Menu.EDIT_PERSONAS:
			_edit_personas()
		Menu.ADMIN_KEY:
			_open_admin_key_settings()
		Menu.PROJECT_SETTINGS:
			_open_connection_settings()
		Menu.COPY_NAME:
			DisplayServer.clipboard_set(_menu_flag)
			_toast("copied '%s'." % _menu_flag)
		Menu.COPY_CODE:
			var code := "Liveforge.is_enabled(&\"%s\")" % _menu_flag
			var f: Dictionary = _flags.get(_menu_flag, {})
			if bool(_multivariate.get(_menu_flag, false)):
				code = "Liveforge.variant(&\"%s\")" % _menu_flag
			elif f.get("value") != null:
				code = "Liveforge.get_value(&\"%s\", %s)" % [_menu_flag, var_to_str(f["value"])]
			DisplayServer.clipboard_set(code)
			_toast("copied %s" % code)
		Menu.OPEN_FLAG:
			var url := _dashboard_url(int(_feature_ids.get(_menu_flag, -1)))
			if not url.is_empty():
				OS.shell_open(url)


# --- Fetching -------------------------------------------------------------------------------------

## Re-reads everything: the flags the current identity is served (client API) and, with an admin
## key, the environment defaults, active experiments and environment name (Admin API).
func refresh() -> void:
	_refresh_header()
	if not _configured():
		_set_conn(Conn.NOT_CONFIGURED)
		_flags = {}
		_render()
		return
	_generation += 1
	# A retry keeps the current state (and its error message) until the answer arrives.
	if _conn == Conn.NOT_CONFIGURED:
		_set_conn(Conn.CONNECTING)
	_fetch_served()
	_load_admin(_generation)


func _fetch_served() -> void:
	_syncing = true
	_last_attempt = Time.get_unix_time_from_system()
	_update_sync_label()
	if _flags.is_empty():
		_render()
	_http.cancel_request()
	var headers := U.headers(_env_key())
	var err: int
	if _persona.is_empty():
		err = _http.request(_api_url() + "identities/?identifier=" + EDITOR_IDENTITY, headers, HTTPClient.METHOD_GET)
	else:
		var traits: Variant = _persona.get("traits", {})
		var body := {"identifier": str(_persona.get("identity", "persona-preview")), "transient": true,
				"traits": U.traits_payload(traits if traits is Dictionary else {})}
		err = _http.request(_api_url() + "identities/", headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		_syncing = false
		_set_conn(Conn.ERROR, "request failed (%s)" % error_string(err))
		_render()


func _on_fetch_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_syncing = false
	if result != HTTPRequest.RESULT_SUCCESS:
		_set_conn(Conn.OFFLINE, "Network result %d." % result)
		_render()
		return
	if code == 401 or code == 403:
		_set_conn(Conn.REJECTED, "HTTP %d" % code)
		_render()
		return
	if code < 200 or code >= 300:
		_set_conn(Conn.ERROR, "HTTP %d" % code)
		_render()
		return
	var payload: Variant = JSON.parse_string(body.get_string_from_utf8())
	_flags = U.parse_flags(payload)
	_read_feature_meta(payload)
	if _persona.is_empty():
		_save_snapshot(payload)
	else:
		var forced: Variant = _persona.get("force_variants", {})
		U.apply_forced_variants(_flags, forced if forced is Dictionary else {})
	_last_sync = Time.get_unix_time_from_system()
	_set_conn(Conn.CONNECTED)
	_render()


## Feature ids, types and experiment names from the raw identities response (U.parse_flag keeps
## only what the runtime needs).
func _read_feature_meta(payload: Variant) -> void:
	_feature_ids = {}
	_multivariate = {}
	_served_experiments = {}
	var arr: Variant = payload.get("flags", []) if payload is Dictionary else []
	for raw: Variant in (arr if arr is Array else []):
		if not (raw is Dictionary) or not (raw.get("feature") is Dictionary):
			continue
		var feature: Dictionary = raw["feature"]
		var n := str(feature.get("name", ""))
		_feature_ids[n] = int(feature.get("id", -1))
		_multivariate[n] = str(feature.get("type", "")) == "MULTIVARIATE"
		var meta: Variant = raw.get("metadata")
		if meta is Dictionary and meta.get("experiment") is Dictionary:
			var e: Dictionary = meta["experiment"]
			_served_experiments[n] = {"id": int(e.get("id", -1)), "name": str(e.get("name", "")), "status": "running"}


func _load_admin(generation: int) -> void:
	if not _has_admin_key():
		_admin_state = "missing"
		_env_states = {}
		_experiments = {}
		_render()
		return
	var env := _env_key()
	if _env_info.get("key") != env:
		var info: Dictionary = await admin.request(HTTPClient.METHOD_GET, "environments/%s/" % env)
		if generation != _generation:
			return
		if not info["ok"] or not (info["data"] is Dictionary):
			_admin_failed(info)
			return
		var d: Dictionary = info["data"]
		_env_info = {"key": env, "name": str(d.get("name", "")), "banner": str(d.get("banner_colour", "")) if d.get("banner_colour") != null else "",
				"change_requests": int(d.get("minimum_change_request_approvals")) if d.get("minimum_change_request_approvals") != null else 0,
				"versioning": bool(d.get("use_v2_feature_versioning", false))}
		_refresh_header()
	var states := {}
	var path := "environments/%s/featurestates/?page_size=200" % env
	while not path.is_empty():
		var res: Dictionary = await admin.request(HTTPClient.METHOD_GET, path)
		if generation != _generation:
			return
		if not res["ok"]:
			_admin_failed(res)
			return
		var data: Variant = res["data"]
		for fs: Variant in (data.get("results", []) if data is Dictionary else (data if data is Array else [])):
			if fs is Dictionary and fs.get("identity") == null and fs.get("feature_segment") == null:
				var fid := int(fs["feature"]) if not (fs["feature"] is Dictionary) else int(fs["feature"].get("id", -1))
				states[fid] = {"state_id": int(fs["id"]), "enabled": bool(fs.get("enabled", false)), "value": U.normalize_number(fs.get("feature_state_value"))}
		var next: Variant = data.get("next") if data is Dictionary else null
		path = "" if next == null or str(next).is_empty() else str(next).substr(str(next).find("/api/v1/") + 8)
	var exps: Dictionary = await admin.list_experiments(env)
	if generation != _generation:
		return
	if not exps["ok"]:
		_admin_failed(exps)
		return
	var active := {}
	for e: Variant in exps["data"]:
		if not (e is Dictionary) or not (str(e.get("status", "")) in LOCKING_STATUSES):
			continue
		var feature: Variant = e.get("feature")
		var n := str(feature.get("name", "")) if feature is Dictionary else ""
		if not n.is_empty() and (not active.has(n) or str(e.get("status")) == "running"):
			active[n] = {"id": int(e.get("id", -1)), "name": str(e.get("name", "")), "status": str(e.get("status", ""))}
	_env_states = states
	_experiments = active
	_admin_state = "ok"
	_admin_error = ""
	_render()


func _admin_failed(res: Dictionary) -> void:
	var code := int(res.get("code", 0))
	_admin_state = "rejected" if code == 401 or code == 403 else "error"
	_admin_error = str(res.get("error", ""))
	_env_states = {}
	_experiments = {}
	_render()


# --- Rendering ------------------------------------------------------------------------------------

func _show_state(icon_name: String, title: String, body: String, actions: Array = [], spinning := false) -> void:
	_state.show_state(icon_name, title, body, actions, spinning)
	_scroll.visible = false
	_footer.visible = false


func _render() -> void:
	if _state == null:
		return
	_render_banner()
	var retry := {"text": "Retry", "icon": "Reload", "tooltip": "Try to fetch the flags again.", "callback": refresh}
	var settings := {"text": "Connection settings", "icon": "Tools", "tooltip": "Project Settings › Liveforge › Connection.", "callback": _open_connection_settings}
	var import := {"text": "Import local stack", "icon": "Load", "tooltip": "Read %s (written by the stack's bootstrap) and connect to its %s environment." % [CREDENTIALS_PATH, DEFAULT_ENVIRONMENT], "callback": _import_local_stack}
	if not _configured():
		_show_state("Unlinked", "Not connected to Flagsmith",
				"Start the self-hosted stack (docker compose up -d in /stack) and import its credentials, or enter an API URL and environment key in Project Settings.",
				[import, settings])
		return
	match _conn:
		Conn.OFFLINE:
			_show_state("StatusError", "Can't reach Flagsmith", "Nothing answered at %s.\nIs the stack (or your tunnel) running?" % _api_url(), [retry, settings])
			return
		Conn.REJECTED:
			_show_state("StatusError", "Environment key rejected", "Flagsmith refused the client key (%s). Check Project Settings › Liveforge › Connection › Environment Key." % _conn_detail, [settings, retry])
			return
		Conn.ERROR:
			_show_state("StatusError", "Flagsmith error", "The flags request failed: %s." % _conn_detail, [retry])
			return
	if _flags.is_empty():
		if _syncing or _conn == Conn.CONNECTING:
			_show_state("", "Syncing flags…", "Fetching what %s is served." % _who(), [], true)
		else:
			_show_state("Info", "No flags in %s yet" % _env_name(), "Create a feature in the Flagsmith dashboard, or bind an exported property from the Inspector.",
					[{"text": "Open dashboard", "icon": "ExternalLink", "tooltip": _dashboard_url(), "callback": _open_dashboard}])
		return
	_state.visible = false
	_scroll.visible = true
	_footer.visible = true
	_sync_rows()


func _render_banner() -> void:
	var key := ""
	if _configured() and _conn == Conn.CONNECTED:
		if _admin_state == "missing":
			key = "missing"
		elif _admin_state == "rejected":
			key = "rejected"
		elif _admin_state == "error":
			key = "error:" + _admin_error
		elif int(_env_info.get("change_requests", 0)) > 0 or bool(_env_info.get("versioning", false)):
			key = "dashboard-only"
		elif _admin_state == "ok" and _is_production():
			key = "production"
	if key == _banner_key:
		return
	_banner_key = key
	for c in _banner_holder.get_children():
		c.queue_free()
	var where := "Editor Settings › Liveforge › Admin Api Key"
	var why := "The admin (organisation) API key lets the dock edit flags and read experiments. It lives in %s: per user, never in project.godot or an export." % where
	match key:
		"missing":
			_banner_holder.add_child(UI.banner("Key", UI.color("warning_color"), "Read-only. Add your Flagsmith admin key to edit flags here.", "Add admin key…", _open_admin_key_settings, why))
		"rejected":
			_banner_holder.add_child(UI.banner("Key", UI.color("error_color"), "Flagsmith rejected the admin key, so flags are read-only. Update it in Editor Settings.", "Open settings…", _open_admin_key_settings, why + "\n\n" + _admin_error))
		"production":
			_banner_holder.add_child(UI.banner("StatusWarning", UI.color("error_color"), "Production: inline edits reach live players immediately.", "", Callable(),
					"%s looks like a production environment. Switches and values write its defaults as soon as you stop typing." % _env_name()))
		"dashboard-only":
			var msg := "%s uses %s, so edits go through the Flagsmith dashboard." % [_env_name(), "feature versioning" if bool(_env_info.get("versioning", false)) else "change requests"]
			_banner_holder.add_child(UI.banner("Info", UI.color("font_readonly_color"), msg, "Dashboard", _open_dashboard, "Direct writes are refused in this mode, so inline editing is off."))
		_:
			if key.begins_with("error:"):
				_banner_holder.add_child(UI.banner("StatusWarning", UI.color("warning_color"), "Admin API error, so flags are read-only: " + _admin_error.left(120), "Retry", refresh, _admin_error))
	_banner_holder.visible = not key.is_empty()


func _lock_reason(experiment: Dictionary) -> String:
	if experiment.is_empty():
		return ""
	var status := str(experiment.get("status", ""))
	if status == "created":
		return "Locked: experiment '%s' is set up but not started. Liveforge keeps its flag read-only so the pre-registered setup can't drift." % experiment.get("name", "")
	return "Locked: experiment '%s' is %s. Flagsmith locks flags in an active experiment, and changing one mid-run would bias the result. Finish it from the Experiments tab (Ship winner)." % [experiment.get("name", ""), status]


func _readonly_reason(env: Dictionary) -> String:
	match _admin_state:
		"missing":
			return "Read-only: add your Flagsmith admin key (Editor Settings › Liveforge › Admin Api Key) to edit flags here."
		"rejected":
			return "Read-only: Flagsmith rejected the admin key."
		"error":
			return "Read-only: the Admin API failed (%s)." % _admin_error.left(120)
		"":
			return "Read-only until the environment defaults load."
	if bool(_env_info.get("versioning", false)):
		return "Read-only: %s uses feature versioning; edit it in the Flagsmith dashboard." % _env_name()
	if int(_env_info.get("change_requests", 0)) > 0:
		return "Read-only: %s requires change requests (%d approvals); edit it in the Flagsmith dashboard." % [_env_name(), int(_env_info["change_requests"])]
	if env.is_empty():
		return "Read-only: no environment default found for this feature."
	return ""


func _experiment_for(flag_name: String) -> Dictionary:
	return _experiments.get(flag_name, _served_experiments.get(flag_name, {}))


func _row_model(flag_name: String) -> Dictionary:
	var f: Dictionary = _flags[flag_name]
	var state: Dictionary = _env_states.get(int(_feature_ids.get(flag_name, -1)), {})
	var experiment := _experiment_for(flag_name)
	var lock := _lock_reason(experiment)
	return {
		"name": flag_name,
		"mv": bool(_multivariate.get(flag_name, str(f.get("type", "")) == "MULTIVARIATE")),
		"served": {"enabled": f["enabled"], "value": f["value"], "variant": f["variant"]},
		"env": {} if state.is_empty() else {"enabled": state["enabled"], "value": state["value"]},
		"experiment": experiment,
		"lock": lock,
		"readonly": "" if not lock.is_empty() else _readonly_reason(state),
		"who": _who(),
		"env_name": _env_name(),
	}


func _sync_rows() -> void:
	var names := _flags.keys()
	names.sort()
	for i in names.size():
		var n: String = names[i]
		var row: FlagRow = _rows.get(n)
		if row == null:
			row = FlagRow.new()
			row.edited.connect(_on_row_edited)
			row.experiment_pressed.connect(_on_experiment_pressed)
			row.gui_input.connect(_on_row_input.bind(n))
			_list.add_child(row)
			_rows[n] = row
		_list.move_child(row, i)
		row.set_model(_row_model(n))
	for n: String in _rows.keys():
		if not _flags.has(n):
			_rows[n].queue_free()
			_rows.erase(n)
	_apply_filter()


func _apply_filter() -> void:
	var needle := _search.text.strip_edges().to_lower()
	var shown := 0
	var locked := 0
	for n: String in _rows:
		var row: FlagRow = _rows[n]
		row.visible = needle.is_empty() or n.to_lower().contains(needle)
		shown += 1 if row.visible else 0
		locked += 0 if _experiment_for(n).is_empty() else 1
	_no_match.visible = shown == 0 and not _rows.is_empty()
	_no_match.text = "\nNo flags match '%s'." % needle
	var parts := PackedStringArray()
	parts.append(("%d of %d flags" % [shown, _rows.size()]) if shown != _rows.size() else "%d flags" % _rows.size())
	if locked > 0:
		parts.append("%d locked by experiments" % locked)
	parts.append("as " + _who())
	_footer.text = " · ".join(parts)
	_footer.tooltip_text = "Values are what %s is served right now. Inline edits change the %s defaults (segment and identity overrides still apply)." % [_who(), _env_name()]


func _on_row_input(event: InputEvent, flag_name: String) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_RIGHT:
		return
	_menu_flag = flag_name
	_row_menu.clear()
	_row_menu.add_icon_item(UI.icon("ActionCopy"), "Copy name", Menu.COPY_NAME)
	_row_menu.add_icon_item(UI.icon("Script"), "Copy GDScript accessor", Menu.COPY_CODE)
	_row_menu.add_icon_item(UI.icon("ExternalLink"), "Open in dashboard", Menu.OPEN_FLAG)
	_row_menu.set_item_disabled(2, _dashboard_url().is_empty())
	_row_menu.position = Vector2i(get_screen_position() + get_local_mouse_position())
	_row_menu.reset_size()
	_row_menu.popup()


func _on_experiment_pressed(experiment_id: int) -> void:
	_tabs.current_tab = 1
	if experiment_id >= 0:
		_results_panel.show_experiment(experiment_id)


# --- Writes ---------------------------------------------------------------------------------------

func _on_row_edited(flag_name: String, fields: Dictionary, delay: float) -> void:
	var state: Dictionary = _env_states.get(int(_feature_ids.get(flag_name, -1)), {})
	# Guardrail: never write a flag in an active experiment (or when writes aren't possible).
	if not _lock_reason(_experiment_for(flag_name)).is_empty() or not _readonly_reason(state).is_empty():
		if _rows.has(flag_name):
			_rows[flag_name].set_model(_row_model(flag_name), true)
		return
	var pending: Dictionary = _pending.get(flag_name, {})
	pending.merge(fields, true)
	_pending[flag_name] = pending
	_rows[flag_name].set_busy(true)
	_write_timer.start(maxf(0.05, delay))


func _flush_writes() -> void:
	if _flushing:
		return
	_flushing = true
	var batch := _pending
	_pending = {}
	for flag_name: String in batch:
		await _write(flag_name, batch[flag_name])
	_flushing = false
	if not _pending.is_empty():
		_write_timer.start(0.05)
	elif not batch.is_empty():
		_fetch_served()   # show what the identity is served now (overrides may still apply)


func _write(flag_name: String, fields: Dictionary) -> void:
	var fid := int(_feature_ids.get(flag_name, -1))
	var state: Dictionary = _env_states.get(fid, {})
	var row: FlagRow = _rows.get(flag_name)
	var refusal := _lock_reason(_experiment_for(flag_name))
	if refusal.is_empty():
		refusal = _readonly_reason(state)
	var res := {"ok": false, "error": refusal}
	if refusal.is_empty():
		res = await admin.request(HTTPClient.METHOD_PATCH, "environments/%s/featurestates/%d/" % [_env_key(), int(state["state_id"])], fields)
	if res["ok"]:
		# Use what was sent: Flagsmith 2.295's PATCH response still carries the previous value.
		if fields.has("enabled"):
			state["enabled"] = bool(fields["enabled"])
		if fields.has("feature_state_value"):
			state["value"] = U.normalize_number(fields["feature_state_value"])
		_toast(_describe_write(flag_name, fields))
	else:
		_toast("couldn't update %s: %s" % [flag_name, str(res["error"]).left(160)], EditorToaster.SEVERITY_WARNING, str(res["error"]))
	if is_instance_valid(row) and _flags.has(flag_name):
		var still_pending := _pending.has(flag_name)
		row.set_busy(still_pending)
		if not still_pending:
			row.set_model(_row_model(flag_name), not res["ok"])


func _describe_write(flag_name: String, fields: Dictionary) -> String:
	var parts := PackedStringArray()
	if fields.has("enabled"):
		parts.append("turned %s" % ("ON" if fields["enabled"] else "off"))
	if fields.has("feature_state_value"):
		parts.append("set to %s" % FlagRow.preview(fields["feature_state_value"]).left(60))
	return "%s %s in %s." % [flag_name, " and ".join(parts), _env_name()]


# --- View as player -------------------------------------------------------------------------------

func _load_personas() -> void:
	if not FileAccess.file_exists(PERSONAS_PATH):
		DirAccess.make_dir_recursive_absolute(PERSONAS_PATH.get_base_dir())
		var f := FileAccess.open(PERSONAS_PATH, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(DEFAULT_PERSONAS, "\t"))
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PERSONAS_PATH))
	_personas = parsed if parsed is Array else DEFAULT_PERSONAS.duplicate(true)
	_persona_picker.clear()
	_persona_picker.add_icon_item(UI.icon("Node"), "Editor identity")
	_persona_picker.set_item_tooltip(0, "Default: the '%s' identity, with no traits." % EDITOR_IDENTITY)
	for p: Variant in _personas:
		if p is Dictionary:
			_persona_picker.add_icon_item(UI.icon("Object"), str(p.get("name", p.get("identity", "persona"))))
			_persona_picker.set_item_tooltip(_persona_picker.item_count - 1, "Traits: %s" % JSON.stringify(p.get("traits", {})))
	# Restore the persona a previous session left selected.
	var current: Variant = JSON.parse_string(FileAccess.get_file_as_string(VIEW_AS_FILE)) if FileAccess.file_exists(VIEW_AS_FILE) else null
	if current is Dictionary:
		for i in _personas.size():
			if _personas[i] is Dictionary and _personas[i].get("identity") == current.get("identity"):
				_persona = _personas[i]
				_persona_picker.select(i + 1)


func _on_persona_selected(index: int) -> void:
	_persona = {} if index == 0 else (_personas[index - 1] as Dictionary)
	if _persona.is_empty():
		if FileAccess.file_exists(VIEW_AS_FILE):
			DirAccess.remove_absolute(VIEW_AS_FILE)
	else:
		var f := FileAccess.open(VIEW_AS_FILE, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(_persona))
	_fetch_served()


func _play_as_persona() -> void:
	if str(ProjectSettings.get_setting("application/run/main_scene", "")).is_empty():
		_toast("set a main scene first (Project Settings › Application › Run).", EditorToaster.SEVERITY_WARNING)
		return
	if _persona.is_empty():
		_toast("pick a persona in 'View as' first; Play runs as the default identity otherwise.", EditorToaster.SEVERITY_INFO)
	EditorInterface.play_main_scene()


func _edit_personas() -> void:
	OS.shell_open(ProjectSettings.globalize_path(PERSONAS_PATH))


func _generate_typed_flags() -> void:
	if admin == null or not admin.is_ready():
		_toast("codegen reads features through the Admin API: add your admin key and a project id first.", EditorToaster.SEVERITY_WARNING)
		return
	var res: Dictionary = await admin.list_features()
	if not res["ok"]:
		_toast("couldn't list features: " + str(res["error"]), EditorToaster.SEVERITY_WARNING)
		return
	var src := Codegen.generate(res["data"], ProjectSettings.get_setting("application/config/name", "project"),
			Time.get_datetime_string_from_system(true))
	DirAccess.make_dir_recursive_absolute(Codegen.OUTPUT_PATH.get_base_dir())
	var f := FileAccess.open(Codegen.OUTPUT_PATH, FileAccess.WRITE)
	if f == null:
		_toast("couldn't write %s" % Codegen.OUTPUT_PATH, EditorToaster.SEVERITY_WARNING)
		return
	f.store_string(src)
	f.close()
	EditorInterface.get_resource_filesystem().scan()
	_toast("generated %s for %d features: use Flags.<name>() in your scripts." % [Codegen.OUTPUT_PATH, (res["data"] as Array).size()])


## The export plugin bakes this snapshot into builds as first-launch defaults (see lf_export_plugin.gd).
func _save_snapshot(payload: Variant) -> void:
	if not (payload is Dictionary) or not (payload.get("flags") is Array):
		return
	var f := FileAccess.open(SNAPSHOT_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"flags": payload["flags"], "saved_from": EDITOR_IDENTITY}))
