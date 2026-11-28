extends SceneTree
## Liveforge command line for coding agents and CI. Inspects and changes Flagsmith flags,
## generates typed accessors and lists experiments, headless, without opening the editor:
##   godot --headless --path <project> -s res://addons/liveforge/cli.gd -- <command> [args] [--json]
## Run it with `help` for the commands. Exit codes: 0 ok, 1 error, 2 usage.
## The admin key comes from $LIVEFORGE_ADMIN_KEY, else the editor setting liveforge/admin_api_key.
## It is never printed: every line of output is redacted. The game never loads this script.

const S := preload("res://addons/liveforge/runtime/lf_settings.gd")
const U := preload("res://addons/liveforge/runtime/lf_util.gd")
const Admin := preload("res://addons/liveforge/editor/lf_admin.gd")
const Codegen := preload("res://addons/liveforge/editor/lf_codegen.gd")

const EXIT_OK := 0
const EXIT_ERROR := 1
const EXIT_USAGE := 2
const ADMIN_KEY_ENV := "LIVEFORGE_ADMIN_KEY"
const HTTP_TIMEOUT := 10.0
const MAX_CELL := 60

## command → [min args, max args, options it accepts, synopsis].
const COMMANDS := {
	"status": [0, 0, [], "status"],
	"flags": [0, 0, [], "flags"],
	"codegen": [0, 0, ["out"], "codegen [--out=PATH]"],
	"create": [1, 1, ["value", "description", "enabled", "allow-prod"], "create <name> [--value V] [--description D] [--enabled]"],
	"set": [1, 2, ["enabled", "string", "allow-prod"], "set <name> [<value>] [--enabled true|false] [--string]"],
	"experiments": [0, 0, [], "experiments"],
	"check": [0, 16, [], "check [<dir>...]"],
	"help": [0, 1, [], "help"],
}
const GLOBAL_OPTIONS := ["json", "help", "api-url", "env-key", "project"]
const VALUE_OPTIONS := ["api-url", "env-key", "project", "value", "description", "out"]
const FLAG_OPTIONS := ["json", "help", "string", "allow-prod"]

const USAGE := """Liveforge CLI: Flagsmith flags and experiments for agents and CI.

Usage:
  godot --headless [--no-header] --path <project> -s res://addons/liveforge/cli.gd -- <command> [args] [options]

Commands:
  status        API URL, client key set, admin key set, reachable, project and environment
  flags         every flag in the environment: name, type, enabled, value
  codegen       write typed accessors to res://liveforge/flags.gd (--out=PATH elsewhere)
  create <name> [--value V] [--description D] [--enabled]
                new standard feature, disabled in every environment;
                --enabled turns it on in the configured environment only
  set <name> [<value>] [--enabled true|false] [--string]
                change the environment's default value and/or enabled state; whole
                numbers and true/false are stored typed unless --string
  experiments   experiments in the environment, with status
  check [<dir>...]
                compile every GDScript under res:// (or the given dirs) with the
                project's autoloads; no network, no keys needed
  help          this text

Options:
  --json          print one JSON object on stdout, with "ok": true|false
  --api-url=URL   instead of liveforge/connection/api_url
  --env-key=KEY   client environment key, instead of liveforge/connection/environment_key
  --project=ID    Flagsmith project id, instead of liveforge/connection/project_id
  --allow-prod    let create/set write to an environment whose name contains "prod"

The admin key (status, codegen, create, set, experiments) comes from $LIVEFORGE_ADMIN_KEY, else the
editor setting liveforge/admin_api_key. It is never printed.
Exit codes: 0 ok, 1 error, 2 usage. --no-header drops Godot's banner from stdout."""

var _json := false
var _api_url := ""
var _env_key := ""
var _admin_key := ""
var _admin_source := ""
var _project := 0
var _admin: Node


func _initialize() -> void:
	# The Liveforge runtime autoload would identify a player against the configured environment.
	# A tool must not, so it's dropped before it enters the tree.
	var runtime := root.get_node_or_null(^"Liveforge")
	if runtime != null:
		root.remove_child(runtime)
		runtime.free()
	_main.call_deferred()


func _main() -> void:
	var argv := OS.get_cmdline_user_args()
	_json = "--json" in argv
	var parsed := parse_args(argv)
	if not parsed["ok"]:
		_finish({"code": EXIT_USAGE, "data": {"command": parsed["command"], "error": parsed["error"]},
				"text": "", "error": "error: %s\nRun with `help` for usage." % parsed["error"]})
		return
	var command: String = parsed["command"]
	var options: Dictionary = parsed["options"]
	var args: Array = parsed["args"]
	if command == "help" or options.has("help"):
		_finish(_result({"command": "help", "usage": USAGE}, USAGE))
		return
	_configure(options)
	var outcome := {}
	match command:
		"status":
			outcome = await _cmd_status()
		"flags":
			outcome = await _cmd_flags()
		"codegen":
			outcome = await _cmd_codegen(str(options.get("out", Codegen.OUTPUT_PATH)))
		"create":
			outcome = await _cmd_create(str(args[0]).strip_edges(), options)
		"set":
			outcome = await _cmd_set(str(args[0]).strip_edges(), args[1] if args.size() > 1 else null, options)
		"experiments":
			outcome = await _cmd_experiments()
		"check":
			outcome = _cmd_check(args)
	_finish(outcome)


# --- Pure helpers (unit tested in test/unit/test_lf_cli.gd) ---------------------------------------

## Parses the arguments after `--`. Options are `--name=value` or `--name value`; `--enabled` alone
## means true. Returns {ok, error, command, args, options}.
static func parse_args(argv: PackedStringArray) -> Dictionary:
	var out := {"ok": false, "error": "", "command": "", "args": [], "options": {}}
	var options: Dictionary = out["options"]
	var positional: Array = []
	var only_positional := false
	var i := 0
	while i < argv.size():
		var arg := argv[i]
		i += 1
		if only_positional or not arg.begins_with("--"):
			if arg == "-h" and not only_positional:
				options["help"] = true
			else:
				positional.append(arg)
			continue
		if arg == "--":
			only_positional = true
			continue
		var name := arg.substr(2)
		var value: Variant = null
		var eq := name.find("=")
		if eq >= 0:
			value = name.substr(eq + 1)
			name = name.left(eq)
		if name in FLAG_OPTIONS:
			if value != null:
				out["error"] = "--%s takes no value" % name
				return out
			options[name] = true
		elif name == "enabled":
			if value == null and i < argv.size() and parse_bool(argv[i]) != null:
				value = argv[i]
				i += 1
			var enabled: Variant = true if value == null else parse_bool(str(value))
			if enabled == null:
				out["error"] = "--enabled takes true or false, not '%s'" % value
				return out
			options["enabled"] = enabled
		elif name in VALUE_OPTIONS:
			if value == null:
				if i >= argv.size():
					out["error"] = "--%s needs a value" % name
					return out
				value = argv[i]
				i += 1
			options[name] = str(value)
		else:
			out["error"] = "unknown option --%s" % name
			return out
	if positional.is_empty():
		if not options.has("help"):
			out["error"] = "no command given"
			return out
		positional.append("help")
	var command := str(positional[0])
	var args := positional.slice(1)
	out["command"] = command
	out["args"] = args
	if not COMMANDS.has(command):
		out["error"] = "unknown command '%s'" % command
		return out
	var spec: Array = COMMANDS[command]
	if args.size() < int(spec[0]) or args.size() > int(spec[1]):
		out["error"] = "usage: %s" % spec[3]
		return out
	for key: String in options:
		if not (key in GLOBAL_OPTIONS or key in spec[2]):
			out["error"] = "--%s doesn't apply to '%s' (usage: %s)" % [key, command, spec[3]]
			return out
	var project := str(options.get("project", "1"))
	if not project.is_valid_int() or project.to_int() <= 0:
		out["error"] = "--project needs a positive integer, not '%s'" % project
		return out
	for key: String in ["api-url", "env-key"]:
		if options.has(key) and str(options[key]).strip_edges().is_empty():
			out["error"] = "--%s is empty" % key
			return out
	if command in ["create", "set"] and str(args[0]).strip_edges().is_empty():
		out["error"] = "the feature name is empty"
		return out
	if command == "set" and args.size() == 1 and not options.has("enabled"):
		out["error"] = "set needs a value, --enabled true|false, or both"
		return out
	out["ok"] = true
	return out


## "true"/"false" (any case) → bool; anything else → null.
static func parse_bool(s: String) -> Variant:
	match s.strip_edges().to_lower():
		"true":
			return true
		"false":
			return false
	return null


## The JSON value `set` sends. Whole numbers in canonical form and true/false keep Flagsmith's
## integer and boolean types (as the dashboard does); anything else, or `force_string`, is a string.
static func typed_value(raw: String, force_string := false) -> Variant:
	if force_string:
		return raw
	if raw == "true" or raw == "false":
		return raw == "true"
	if raw.is_valid_int() and str(raw.to_int()) == raw and absi(raw.to_int()) <= 2147483647:
		return raw.to_int()
	return raw


## SDK flags (the `flags/` array or an identities payload) → rows {name, type, enabled, value},
## sorted by name.
static func flag_rows(payload: Variant) -> Array:
	var raw: Variant = payload.get("flags") if payload is Dictionary else payload
	var parsed := U.parse_flags({"flags": raw if raw is Array else []})
	var names := parsed.keys()
	names.sort()
	var rows := []
	for n: String in names:
		var f: Dictionary = parsed[n]
		rows.append({"name": n, "type": f["type"], "enabled": f["enabled"], "value": f["value"]})
	return rows


## Admin API experiments → rows {id, name, feature, status}. `feature` may be an object or an id.
static func experiment_rows(items: Variant) -> Array:
	var rows := []
	for e: Variant in _items(items):
		if not (e is Dictionary):
			continue
		var feature: Variant = e.get("feature")
		var feature_name := ""
		if feature is Dictionary:
			feature_name = str(feature.get("name", feature.get("id", "")))
		elif feature != null:
			feature_name = str(feature)
		rows.append({"id": int(e.get("id", -1)), "name": str(e.get("name", "")), "feature": feature_name,
				"status": str(e.get("status", ""))})
	return rows


## One table cell: single line, at most MAX_CELL characters.
static func cell(v: Variant) -> String:
	var s := ""
	if v is String:
		s = v
	elif v is Dictionary or v is Array:
		s = JSON.stringify(v)
	elif v != null:
		s = str(v)
	s = s.replace("\r", " ").replace("\n", " ").replace("\t", " ")
	return s if s.length() <= MAX_CELL else s.left(MAX_CELL - 3) + "..."


## Left-aligned columns separated by two spaces. `rows` holds Arrays of cell values.
static func format_table(headers: PackedStringArray, rows: Array) -> String:
	var widths := PackedInt32Array()
	for h in headers:
		widths.append(h.length())
	var lines: Array[PackedStringArray] = [headers]
	for row: Array in rows:
		var cells := PackedStringArray()
		for c in headers.size():
			cells.append(cell(row[c]) if c < row.size() else "")
			widths[c] = maxi(widths[c], cells[c].length())
		lines.append(cells)
	var out := PackedStringArray()
	for cells in lines:
		var parts := PackedStringArray()
		for c in cells.size():
			parts.append(cells[c] if c == cells.size() - 1 else cells[c].rpad(widths[c]))
		out.append("  ".join(parts).strip_edges(false, true))
	return "\n".join(out)


## The admin key stored in an EditorSettings .tres (the `[resource]` line liveforge/admin_api_key).
static func admin_key_from_editor_settings(text: String) -> String:
	var prefix := S.ADMIN_KEY_EDITOR + " = "
	var in_resource := false
	for line in text.split("\n"):
		var l := line.strip_edges()
		if l.begins_with("["):
			in_resource = l == "[resource]"
		elif in_resource and l.begins_with(prefix):
			var literal := l.substr(prefix.length())
			# Only parse a plain string literal (str_to_var could build objects from anything else).
			var v: Variant = str_to_var(literal) if literal.begins_with("\"") else null
			return str(v).strip_edges() if v is String else ""
	return ""


## Replaces every secret (8+ characters) in `text`.
static func redact(text: String, secrets: Array) -> String:
	var out := text
	for secret: Variant in secrets:
		var s := str(secret)
		if s.length() >= 8:
			out = out.replace(s, "<redacted>")
	return out


static func is_production(environment_name: String) -> bool:
	return environment_name.to_lower().contains("prod")


static func _items(data: Variant) -> Array:
	if data is Dictionary and data.get("results") is Array:
		return data["results"]
	return data if data is Array else []


# --- Configuration --------------------------------------------------------------------------------

## Where the editor keeps EditorSettings for this Godot version (self-contained mode included).
static func editor_settings_paths() -> PackedStringArray:
	var v := Engine.get_version_info()
	var files := ["editor_settings-%d.%d.tres" % [v["major"], v["minor"]], "editor_settings-%d.tres" % v["major"]]
	var dirs := PackedStringArray()
	var exe_dir := OS.get_executable_path().get_base_dir()
	if FileAccess.file_exists(exe_dir.path_join("_sc_")) or FileAccess.file_exists(exe_dir.path_join("._sc_")):
		dirs.append(exe_dir.path_join("editor_data"))
	else:
		dirs.append(OS.get_config_dir().path_join("Godot"))
		dirs.append(OS.get_config_dir().path_join("godot"))
	var out := PackedStringArray()
	for d in dirs:
		for f: String in files:
			out.append(d.path_join(f))
	return out


## [key, source]: $LIVEFORGE_ADMIN_KEY first, then the first EditorSettings file that exists.
static func find_admin_key() -> Array:
	var key := OS.get_environment(ADMIN_KEY_ENV).strip_edges()
	if not key.is_empty():
		return [key, ADMIN_KEY_ENV]
	for path in editor_settings_paths():
		if FileAccess.file_exists(path):
			key = admin_key_from_editor_settings(FileAccess.get_file_as_string(path))
			return [key, "EditorSettings" if not key.is_empty() else ""]
	return ["", ""]


func _configure(options: Dictionary) -> void:
	_api_url = S.normalize_url(str(options.get("api-url", S.get_value(S.API_URL))))
	_env_key = str(options.get("env-key", S.environment_key())).strip_edges()
	_project = str(options["project"]).to_int() if options.has("project") else int(S.get_value(S.PROJECT_ID))
	var found := find_admin_key()
	_admin_key = found[0]
	_admin_source = found[1]
	# lf_admin.gd reads the API URL from Project Settings: override it for this process only.
	# Nothing calls ProjectSettings.save(), so project.godot is never touched.
	ProjectSettings.set_setting(S.API_URL, _api_url)
	_admin = Admin.new()
	_admin.key_override = _admin_key
	_admin.project_id_override = _project
	root.add_child(_admin)


func _admin_problem(need_project := true) -> String:
	if _admin_key.is_empty():
		return "no admin key: set %s or the editor setting %s (Liveforge dock > Import local stack)" % [ADMIN_KEY_ENV, S.ADMIN_KEY_EDITOR]
	if need_project and _project <= 0:
		return "no project id: set %s or pass --project=ID" % S.PROJECT_ID
	return ""


func _env_problem() -> String:
	if _env_key.is_empty():
		return "no client environment key: set %s or pass --env-key=KEY" % S.ENVIRONMENT_KEY
	return ""


# --- Commands -------------------------------------------------------------------------------------

func _cmd_status() -> Dictionary:
	var info := {"command": "status", "api_url": _api_url, "client_key_set": not _env_key.is_empty(),
			"admin_key_set": not _admin_key.is_empty(), "admin_key_source": _admin_source, "project_id": _project}
	var problems := PackedStringArray()
	var sdk := await _sdk_get("flags/")
	var reachable: bool = sdk["result"] == HTTPRequest.RESULT_SUCCESS
	info["reachable"] = reachable
	if not reachable:
		problems.append("can't reach %s" % _api_url)
	elif info["client_key_set"]:
		info["client_key_ok"] = sdk["code"] == 200
		if sdk["code"] != 200:
			problems.append("the client key was rejected (HTTP %d)" % sdk["code"])
	if reachable and info["admin_key_set"]:
		var projects: Dictionary = await _admin.request(HTTPClient.METHOD_GET, "projects/")
		info["admin_key_ok"] = projects["ok"]
		if not projects["ok"]:
			problems.append("the admin key was rejected: %s" % projects["error"])
		else:
			if _project > 0:
				for p: Variant in _items(projects["data"]):
					if p is Dictionary and int(p.get("id", -1)) == _project:
						info["project"] = str(p.get("name", ""))
				if not info.has("project"):
					problems.append("project %d isn't visible to this admin key" % _project)
			if info["client_key_set"]:
				var env := await _environment_name()
				if env["ok"]:
					info["environment"] = env["name"]
	var check := func(key: String) -> String:
		return "" if not info.has(key) else (", accepted" if info[key] else ", REJECTED")
	var project_text := "not set"
	if _project > 0:
		project_text = str(_project) + (" (%s)" % info["project"] if info.has("project") else "")
	var lines := PackedStringArray([
		"API URL      %s" % _api_url,
		"Reachable    %s" % ("yes" if reachable else "no"),
		"Client key   %s%s" % ["set" if info["client_key_set"] else "not set", check.call("client_key_ok")],
		"Admin key    %s%s" % ["set (%s)" % _admin_source if info["admin_key_set"] else "not set", check.call("admin_key_ok")],
		"Project      %s" % project_text,
	])
	if info.has("environment"):
		lines.append("Environment  %s" % info["environment"])
	if not problems.is_empty():
		info["error"] = "; ".join(problems)
	return {"code": EXIT_OK if problems.is_empty() else EXIT_ERROR, "data": info, "text": "\n".join(lines),
			"error": "" if problems.is_empty() else "error: " + "; ".join(problems)}


func _cmd_flags() -> Dictionary:
	var problem := _env_problem()
	if not problem.is_empty():
		return _error("flags", problem)
	var sdk := await _sdk_get("flags/")
	if sdk["result"] != HTTPRequest.RESULT_SUCCESS:
		return _error("flags", "can't reach %s" % _api_url)
	if sdk["code"] != 200:
		return _error("flags", "HTTP %d from flags/ (is the client key right?)" % sdk["code"])
	var rows := flag_rows(sdk["data"])
	var table := []
	for r: Dictionary in rows:
		table.append([r["name"], r["type"], "yes" if r["enabled"] else "no", r["value"]])
	var text := format_table(PackedStringArray(["NAME", "TYPE", "ENABLED", "VALUE"]), table) if not rows.is_empty() else "(no flags)"
	return _result({"command": "flags", "flags": rows}, text)


func _cmd_codegen(path: String) -> Dictionary:
	var problem := _admin_problem()
	if not problem.is_empty():
		return _error("codegen", problem)
	var listed: Dictionary = await _admin.list_features()
	if not listed["ok"]:
		return _error("codegen", "couldn't list features: %s" % listed["error"])
	var features: Array = listed["data"]
	var src := Codegen.generate(features, str(ProjectSettings.get_setting("application/config/name", "project")),
			Time.get_datetime_string_from_system(true))
	var compiled := GDScript.new()
	compiled.source_code = src.replace("class_name Flags\n", "")
	if compiled.reload() != OK:
		return _error("codegen", "the generated code doesn't compile (is the Liveforge plugin enabled, so the Liveforge autoload exists?)")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return _error("codegen", "couldn't write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
	f.store_string(src)
	f.close()
	return _result({"command": "codegen", "path": path, "features": features.size()},
			"wrote %s (%d features). Run `godot --headless --path . --import` or refocus the editor so `Flags` resolves." % [path, features.size()])


func _cmd_create(feature_name: String, options: Dictionary) -> Dictionary:
	var enable: bool = options.get("enabled", false)
	var problem := _admin_problem()
	if problem.is_empty() and enable:
		problem = _env_problem()
	if not problem.is_empty():
		return _error("create", problem)
	var env_name := ""
	if enable:
		var env := await _writable_environment(options)
		if not env["ok"]:
			return _error("create", env["error"])
		env_name = env["name"]
	var found := await _find_feature(feature_name)
	if not found["ok"]:
		return _error("create", found["error"])
	if found["id"] >= 0:
		return _error("create", "feature '%s' already exists (id %d); use `set` to change it" % [feature_name, found["id"]])
	var body := {"name": feature_name, "type": "STANDARD", "default_enabled": false}
	if options.has("value"):
		body["initial_value"] = str(options["value"])
	if options.has("description"):
		body["description"] = str(options["description"])
	var made: Dictionary = await _admin.request(HTTPClient.METHOD_POST, "projects/%d/features/" % _project, body)
	if not made["ok"] or not (made["data"] is Dictionary):
		return _error("create", "couldn't create '%s': %s" % [feature_name, made["error"]])
	var id := int(made["data"].get("id", -1))
	if enable:
		var st: Dictionary = await _admin.get_feature_state(_env_key, id)
		var patched: Dictionary = st
		if st["ok"]:
			patched = await _admin.request(HTTPClient.METHOD_PATCH, "environments/%s/featurestates/%d/" % [_env_key, st["id"]], {"enabled": true})
		if not patched["ok"]:
			return _error("create", "created '%s' (id %d) but couldn't enable it in '%s': %s" % [feature_name, id, env_name, patched["error"]])
	var data := {"command": "create", "name": feature_name, "id": id, "value": options.get("value"),
			"enabled": enable, "environment": env_name}
	var where := "enabled in '%s' only, disabled elsewhere" % env_name if enable else "disabled in every environment"
	return _result(data, "created '%s' (id %d), %s" % [feature_name, id, where])


func _cmd_set(feature_name: String, raw_value: Variant, options: Dictionary) -> Dictionary:
	var problem := _admin_problem()
	if problem.is_empty():
		problem = _env_problem()
	if not problem.is_empty():
		return _error("set", problem)
	var env := await _writable_environment(options)
	if not env["ok"]:
		return _error("set", env["error"])
	var found := await _find_feature(feature_name)
	if not found["ok"]:
		return _error("set", found["error"])
	if found["id"] < 0:
		return _error("set", "no feature named '%s' in project %d (names must match exactly; `create` it first)" % [feature_name, _project])
	var id: int = found["id"]
	var st: Dictionary = await _admin.get_feature_state(_env_key, id)
	if not st["ok"]:
		return _error("set", "couldn't read '%s' in '%s': %s" % [feature_name, env["name"], st["error"]])
	var body := {}
	if raw_value != null:
		body["feature_state_value"] = typed_value(str(raw_value), options.get("string", false))
	if options.has("enabled"):
		body["enabled"] = options["enabled"]
	var res: Dictionary = await _admin.request(HTTPClient.METHOD_PATCH, "environments/%s/featurestates/%d/" % [_env_key, st["id"]], body)
	if not res["ok"]:
		return _error("set", "Flagsmith refused the change to '%s': %s" % [feature_name, res["error"]])
	# Report what Flagsmith stored, not what was sent.
	var now: Dictionary = await _admin.get_feature_state(_env_key, id)
	var value: Variant = U.normalize_number(now["value"]) if now["ok"] else body.get("feature_state_value")
	var enabled: bool = now["enabled"] if now["ok"] else bool(body.get("enabled", st["enabled"]))
	var data := {"command": "set", "name": feature_name, "id": id, "environment": env["name"], "value": value, "enabled": enabled}
	return _result(data, "%s in '%s': enabled=%s value=%s" % [feature_name, env["name"], enabled, cell(value)])


func _cmd_experiments() -> Dictionary:
	var problem := _admin_problem(false)
	if problem.is_empty():
		problem = _env_problem()
	if not problem.is_empty():
		return _error("experiments", problem)
	var res: Dictionary = await _admin.list_experiments(_env_key)
	if not res["ok"]:
		return _error("experiments", "couldn't list experiments: %s" % res["error"])
	var rows := experiment_rows(res["data"])
	var table := []
	for r: Dictionary in rows:
		table.append([r["id"], r["name"], r["feature"], r["status"]])
	var text := format_table(PackedStringArray(["ID", "NAME", "FEATURE", "STATUS"]), table) if not rows.is_empty() else "(no experiments)"
	return _result({"command": "experiments", "experiments": rows}, text)


## Compiles every script like the game would (autoload names resolve), which `--check-only`
## can't do. Skips hidden folders and folders with a .gdignore.
func _cmd_check(dirs: Array) -> Dictionary:
	var scripts := PackedStringArray()
	for d: Variant in (dirs if not dirs.is_empty() else ["res://"]):
		var path := str(d) if str(d).is_absolute_path() else "res://" + str(d).trim_prefix("./")
		if not DirAccess.dir_exists_absolute(path):
			return _error("check", "no folder %s" % path)
		_collect_scripts(path, scripts)
	var failed := PackedStringArray()
	for path in scripts:
		# load() returns a Script even when compilation fails; can_instantiate() is false then.
		var script: Variant = ResourceLoader.load(path, "Script", ResourceLoader.CACHE_MODE_REUSE)
		if not (script is Script) or not (script as Script).can_instantiate():
			failed.append(path)
	var text := "%d scripts compiled, %d failed" % [scripts.size(), failed.size()]
	var data := {"command": "check", "scripts": scripts.size(), "failed": Array(failed)}
	if failed.is_empty():
		return _result(data, text)
	data["error"] = text
	return {"code": EXIT_ERROR, "data": data, "text": "", "error": "error: %s:
  %s" % [text, "
  ".join(failed)]}


static func _collect_scripts(dir_path: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null or FileAccess.file_exists(dir_path.path_join(".gdignore")):
		return
	for f in dir.get_files():
		if f.get_extension() == "gd":
			out.append(dir_path.path_join(f))
	for sub in dir.get_directories():
		if not sub.begins_with("."):
			_collect_scripts(dir_path.path_join(sub), out)


# --- Requests and output --------------------------------------------------------------------------

## GET on the SDK API with the client key. Returns {result, code, data}.
func _sdk_get(path: String) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = HTTP_TIMEOUT
	root.add_child(http)
	var headers := U.headers(_env_key) if not _env_key.is_empty() else PackedStringArray(["Flagsmith-SDK-User-Agent: " + U.user_agent()])
	if http.request(_api_url + path, headers) != OK:
		http.queue_free()
		return {"result": HTTPRequest.RESULT_CANT_CONNECT, "code": 0, "data": null}
	var res: Array = await http.request_completed
	http.queue_free()
	var body: PackedByteArray = res[3]
	return {"result": res[0], "code": res[1], "data": JSON.parse_string(body.get_string_from_utf8()) if body.size() > 0 else null}


## Name of the configured environment. Returns {ok, name, error}.
func _environment_name() -> Dictionary:
	var res: Dictionary = await _admin.request(HTTPClient.METHOD_GET, "environments/%s/" % _env_key)
	if not res["ok"] or not (res["data"] is Dictionary):
		return {"ok": false, "name": "", "error": "can't read the configured environment: %s" % res["error"]}
	return {"ok": true, "name": str(res["data"].get("name", "")), "error": ""}


## The environment a write goes to; refused for production names unless --allow-prod.
func _writable_environment(options: Dictionary) -> Dictionary:
	var env := await _environment_name()
	if env["ok"] and is_production(env["name"]) and not options.get("allow-prod", false):
		env["ok"] = false
		env["error"] = "refusing to write to environment '%s' without --allow-prod" % env["name"]
	return env


## Finds a feature by exact name. Returns {ok, id (-1 if missing), error}.
func _find_feature(feature_name: String) -> Dictionary:
	var res: Dictionary = await _admin.request(HTTPClient.METHOD_GET,
			"projects/%d/features/?search=%s&page_size=100" % [_project, feature_name.uri_encode()])
	if not res["ok"]:
		return {"ok": false, "id": -1, "error": "couldn't search features: %s" % res["error"]}
	var items := _items(res["data"])
	if res["data"] is Dictionary and res["data"].get("next") != null:
		var all: Dictionary = await _admin.list_features()
		if not all["ok"]:
			return {"ok": false, "id": -1, "error": "couldn't list features: %s" % all["error"]}
		items = all["data"]
	for f: Variant in items:
		if f is Dictionary and str(f.get("name", "")) == feature_name:
			return {"ok": true, "id": int(f["id"]), "error": ""}
	return {"ok": true, "id": -1, "error": ""}


func _result(data: Dictionary, text: String) -> Dictionary:
	return {"code": EXIT_OK, "data": data, "text": text, "error": ""}


func _error(command: String, message: String) -> Dictionary:
	return {"code": EXIT_ERROR, "data": {"command": command, "error": message}, "text": "", "error": "error: " + message}


func _finish(outcome: Dictionary) -> void:
	var code: int = outcome.get("code", EXIT_ERROR)
	var secrets := [_admin_key, _env_key]
	if _json:
		var payload: Dictionary = outcome.get("data", {}).duplicate()
		payload["ok"] = code == EXIT_OK
		print(redact(JSON.stringify(payload), secrets))
	else:
		if not str(outcome.get("text", "")).is_empty():
			print(redact(str(outcome["text"]), secrets))
		if not str(outcome.get("error", "")).is_empty():
			printerr(redact(str(outcome["error"]), secrets))
	quit(code)
