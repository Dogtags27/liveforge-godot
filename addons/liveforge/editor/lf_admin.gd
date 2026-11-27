@tool
extends Node
## Minimal async client for Flagsmith's Admin API, used only by editor tooling.
## The admin key comes from EditorSettings at call time and is never stored in the project.
## Feature and feature-state ids are cached, so repeated live edits cost one PATCH each.

const S := preload("res://addons/liveforge/runtime/lf_settings.gd")
const REQUEST_TIMEOUT := 10.0

## Overrides for tests/tools running outside the editor (never set these in shipped code).
var key_override := ""
var project_id_override := 0

var _feature_ids := {}        # name → id
var _state_ids := {}          # "env_key|feature_id" → feature-state id


func admin_key() -> String:
	if not key_override.is_empty():
		return key_override
	var es := EditorInterface.get_editor_settings()
	return str(es.get_setting(S.ADMIN_KEY_EDITOR)) if es.has_setting(S.ADMIN_KEY_EDITOR) else ""


func project_id() -> int:
	return project_id_override if project_id_override > 0 else int(S.get_value(S.PROJECT_ID))


func is_ready() -> bool:
	return not admin_key().is_empty() and project_id() > 0 \
			and not str(S.get_value(S.ENVIRONMENT_KEY)).is_empty()


func base_url() -> String:
	return S.normalize_url(str(S.get_value(S.API_URL)))


## Performs one request. Returns {ok: bool, code: int, data: Variant, error: String}.
func request(method: HTTPClient.Method, path: String, body: Variant = null) -> Dictionary:
	var key := admin_key()
	if key.is_empty():
		return {"ok": false, "code": 0, "data": null, "error": "No admin key: use the Liveforge dock › Import local stack."}
	var http := HTTPRequest.new()
	http.timeout = REQUEST_TIMEOUT
	add_child(http)
	var headers := PackedStringArray([
		"Authorization: Api-Key " + key,
		"Content-Type: application/json",
		"Accept: application/json",
	])
	var err := http.request(base_url() + path.trim_prefix("/"), headers, method, "" if body == null else JSON.stringify(body))
	if err != OK:
		http.queue_free()
		return {"ok": false, "code": 0, "data": null, "error": error_string(err)}
	var res: Array = await http.request_completed
	http.queue_free()
	var result: int = res[0]
	var code: int = res[1]
	var raw: PackedByteArray = res[3]
	var data: Variant = JSON.parse_string(raw.get_string_from_utf8()) if raw.size() > 0 else null
	var ok := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
	var error := ""
	if not ok:
		error = "network error (result %d)" % result if result != HTTPRequest.RESULT_SUCCESS else "HTTP %d %s" % [code, raw.get_string_from_utf8().left(160)]
	return {"ok": ok, "code": code, "data": data, "error": error}


## Finds a feature by exact name, creating it (enabled, with `initial_value`) if missing.
## Returns {ok, id, created, error}.
func ensure_feature(feature_name: String, initial_value: String, description: String) -> Dictionary:
	if _feature_ids.has(feature_name):
		return {"ok": true, "id": _feature_ids[feature_name], "created": false, "error": ""}
	var project := project_id()
	var found := await request(HTTPClient.METHOD_GET, "projects/%d/features/?search=%s&page_size=100" % [project, feature_name.uri_encode()])
	if not found["ok"]:
		return {"ok": false, "id": -1, "created": false, "error": found["error"]}
	for f: Variant in _results(found["data"]):
		if f is Dictionary and str(f.get("name", "")) == feature_name:
			_feature_ids[feature_name] = int(f["id"])
			return {"ok": true, "id": int(f["id"]), "created": false, "error": ""}
	var made := await request(HTTPClient.METHOD_POST, "projects/%d/features/" % project, {
		"name": feature_name, "type": "STANDARD", "initial_value": initial_value,
		"default_enabled": true, "description": description,
	})
	if not made["ok"] or not (made["data"] is Dictionary):
		return {"ok": false, "id": -1, "created": false, "error": made["error"]}
	_feature_ids[feature_name] = int(made["data"]["id"])
	return {"ok": true, "id": _feature_ids[feature_name], "created": true, "error": ""}


## The environment-default feature state (no identity, no segment). Returns {ok, id, value, enabled, error}.
func get_feature_state(env_key: String, feature_id: int) -> Dictionary:
	var res := await request(HTTPClient.METHOD_GET, "environments/%s/featurestates/?feature=%d" % [env_key, feature_id])
	if not res["ok"]:
		return {"ok": false, "id": -1, "value": null, "enabled": false, "error": res["error"]}
	for fs: Variant in _results(res["data"]):
		if fs is Dictionary and fs.get("identity") == null and fs.get("feature_segment") == null:
			_state_ids["%s|%d" % [env_key, feature_id]] = int(fs["id"])
			return {"ok": true, "id": int(fs["id"]), "value": fs.get("feature_state_value"), "enabled": bool(fs.get("enabled", false)), "error": ""}
	return {"ok": false, "id": -1, "value": null, "enabled": false, "error": "no environment feature state"}


## Sets the environment-default value (and optionally enabled state) of a feature.
func set_feature_value(env_key: String, feature_id: int, value: String, enabled: Variant = null) -> Dictionary:
	var cache_key := "%s|%d" % [env_key, feature_id]
	if not _state_ids.has(cache_key):
		var st := await get_feature_state(env_key, feature_id)
		if not st["ok"]:
			return st
	var body := {"feature_state_value": value}
	if enabled != null:
		body["enabled"] = bool(enabled)
	return await request(HTTPClient.METHOD_PATCH, "environments/%s/featurestates/%d/" % [env_key, _state_ids[cache_key]], body)


## Every feature in the project (for codegen). Follows pagination.
func list_features() -> Dictionary:
	var all := []
	var path := "projects/%d/features/?page_size=200" % project_id()
	while not path.is_empty():
		var res := await request(HTTPClient.METHOD_GET, path)
		if not res["ok"]:
			return res
		all.append_array(_results(res["data"]))
		var next: Variant = res["data"].get("next") if res["data"] is Dictionary else null
		path = "" if next == null or str(next).is_empty() else str(next).substr(str(next).find("/api/v1/") + 8)
	return {"ok": true, "code": 200, "data": all, "error": ""}


# --- Experimentation -------------------------------------------------------------------------------

func list_experiments(env_key: String) -> Dictionary:
	var res := await request(HTTPClient.METHOD_GET, "environments/%s/experiments/" % env_key)
	if res["ok"]:
		res["data"] = _results(res["data"])
	return res


## Asks Flagsmith to recompute results (allowed at most every 5 min; a refusal is not an error here).
func refresh_results(env_key: String, experiment_id: int) -> Dictionary:
	return await request(HTTPClient.METHOD_POST, "environments/%s/experiments/%d/results/refresh/" % [env_key, experiment_id])


func get_results(env_key: String, experiment_id: int) -> Dictionary:
	return await request(HTTPClient.METHOD_GET, "environments/%s/experiments/%d/results/" % [env_key, experiment_id])


## Ends the experiment and rolls out the decision ("control" | "variant" | "disable"). Final.
func complete_experiment(env_key: String, experiment_id: int, decision: String, variant_option_id := -1) -> Dictionary:
	var body := {"rollout_decision": decision}
	if decision == "variant":
		body["rollout_variant"] = variant_option_id
	return await request(HTTPClient.METHOD_POST, "environments/%s/experiments/%d/complete/" % [env_key, experiment_id], body)


func _results(data: Variant) -> Array:
	if data is Dictionary and data.get("results") is Array:
		return data["results"]
	return data if data is Array else []
