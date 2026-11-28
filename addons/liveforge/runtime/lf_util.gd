@tool
extends RefCounted
## Pure helpers for the Liveforge runtime and editor. No scene-tree access, so they are cheap to
## unit test and safe to call from anywhere. Wire formats follow Flagsmith's JS SDK (see API_NOTES.md).

const SDK_NAME := "liveforge-godot"
const SDK_VERSION := "0.1.0"
const DAY_SECONDS := 86400.0
## Flagsmith rejects events older than 10 days; drop persisted ones a little earlier.
const MAX_EVENT_AGE_MS := 820_800_000
const EXPOSURE_EVENT := "$flag_exposure"

enum Delivery { OK, RETRY, DROP, DISABLE }


static func user_agent() -> String:
	return "%s/%s" % [SDK_NAME, SDK_VERSION]


static func headers(environment_key: String) -> PackedStringArray:
	return PackedStringArray([
		"X-Environment-Key: " + environment_key,
		"Content-Type: application/json; charset=utf-8",
		"Flagsmith-SDK-User-Agent: " + user_agent(),
	])


## RFC 4122 version-4 UUID from 16 cryptographically random bytes.
static func uuid4() -> String:
	var b := Crypto.new().generate_random_bytes(16)
	b[6] = (b[6] & 0x0F) | 0x40
	b[8] = (b[8] & 0x3F) | 0x80
	var h := b.hex_encode()
	return "%s-%s-%s-%s-%s" % [h.substr(0, 8), h.substr(8, 4), h.substr(12, 4), h.substr(16, 4), h.substr(20, 12)]


## Days since the Unix epoch in the player's local time zone. Live events use it in segment rules
## (`local_day >= X`), so they switch on at each player's local midnight with no scheduler.
static func local_day(unix_seconds: float, tz_bias_minutes: int) -> int:
	return int(floor((unix_seconds + tz_bias_minutes * 60.0) / DAY_SECONDS))


static func now_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)


## JSON numbers may arrive as floats; keep whole numbers as ints so comparisons stay type-stable.
static func normalize_number(v: Variant) -> Variant:
	if v is float and is_finite(v) and v == floor(v) and absf(v) < 9.0e15:
		return int(v)
	return v


## One flag from the identities response → compact Dictionary.
static func parse_flag(raw: Dictionary) -> Dictionary:
	var feature: Variant = raw.get("feature", {})
	if not (feature is Dictionary):
		feature = {}
	var exp_id := -1
	var in_exp := false
	var meta: Variant = raw.get("metadata")
	if meta is Dictionary:
		var experiment: Variant = meta.get("experiment")
		if experiment is Dictionary:
			exp_id = int(experiment.get("id", -1))
			in_exp = bool(experiment.get("in_experiment", false))
	var variant: Variant = raw.get("variant")
	return {
		"name": str(feature.get("name", "")),
		"type": str(feature.get("type", "STANDARD")),
		"enabled": bool(raw.get("enabled", false)),
		"value": normalize_number(raw.get("feature_state_value")),
		"variant": "" if variant == null else str(variant),
		"experiment_id": exp_id,
		"in_experiment": in_exp,
	}


## Identities response (or cached payload) → {name: flag}.
static func parse_flags(payload: Variant) -> Dictionary:
	var out := {}
	if not (payload is Dictionary):
		return out
	var arr: Variant = payload.get("flags", [])
	if not (arr is Array):
		return out
	for raw: Variant in arr:
		if raw is Dictionary:
			var f := parse_flag(raw)
			if not str(f["name"]).is_empty():
				out[f["name"]] = f
	return out


static func _same(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) and a == b


## Names whose enabled state, value or variant changed, including added and removed flags. O(n).
static func diff_flags(old_flags: Dictionary, new_flags: Dictionary) -> PackedStringArray:
	var changed := PackedStringArray()
	for name: String in new_flags:
		var b: Dictionary = new_flags[name]
		if not old_flags.has(name):
			changed.append(name)
			continue
		var a: Dictionary = old_flags[name]
		if a["enabled"] != b["enabled"] or not _same(a["value"], b["value"]) or a["variant"] != b["variant"]:
			changed.append(name)
	for name: String in old_flags:
		if not new_flags.has(name):
			changed.append(name)
	return changed


## Parses "x, y" / "[x, y]" / an Array into floats.
static func _floats(raw: Variant) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var items: Variant = raw
	if raw is String:
		var s: String = raw.strip_edges()
		items = JSON.parse_string(s) if s.begins_with("[") else s.split(",", false)
	if items is Array or items is PackedStringArray:
		for it: Variant in items:
			var t := str(it).strip_edges()
			if not t.is_valid_float():
				return PackedFloat64Array()
			out.append(t.to_float())
	return out


## Converts a raw Flagsmith value to the type of `default`. Flagsmith stores ints, bools and strings
## (floats and JSON arrive as strings). Returns `[ok, value]`; on failure value is `default`.
static func coerce(raw: Variant, default: Variant) -> Array:
	if raw == null:
		return [false, default]
	match typeof(default):
		TYPE_NIL:
			return [true, raw]
		TYPE_BOOL:
			if raw is bool:
				return [true, raw]
			if raw is int or raw is float:
				return [true, raw != 0]
			var s := str(raw).strip_edges().to_lower()
			if s in ["true", "1", "yes", "on"]:
				return [true, true]
			if s in ["false", "0", "no", "off"]:
				return [true, false]
		TYPE_INT:
			if raw is int:
				return [true, raw]
			if raw is float:
				return [true, int(raw)]
			var s := str(raw).strip_edges()
			if s.is_valid_int():
				return [true, s.to_int()]
			if s.is_valid_float():
				return [true, int(s.to_float())]
		TYPE_FLOAT:
			if raw is int or raw is float:
				return [true, float(raw)]
			var s := str(raw).strip_edges()
			if s.is_valid_float():
				return [true, s.to_float()]
		TYPE_STRING:
			return [true, str(raw)]
		TYPE_STRING_NAME:
			return [true, StringName(str(raw))]
		TYPE_COLOR:
			var s := str(raw).strip_edges()
			if Color.html_is_valid(s):
				return [true, Color.html(s)]
			var c := _floats(raw)
			if c.size() == 3 or c.size() == 4:
				return [true, Color(c[0], c[1], c[2], c[3] if c.size() == 4 else 1.0)]
		TYPE_VECTOR2:
			var v := _floats(raw)
			if v.size() == 2:
				return [true, Vector2(v[0], v[1])]
		TYPE_VECTOR3:
			var v := _floats(raw)
			if v.size() == 3:
				return [true, Vector3(v[0], v[1], v[2])]
		TYPE_DICTIONARY:
			if raw is Dictionary:
				return [true, raw]
			var parsed: Variant = JSON.parse_string(str(raw))
			if parsed is Dictionary:
				return [true, parsed]
		TYPE_ARRAY:
			if raw is Array:
				return [true, raw]
			var parsed: Variant = JSON.parse_string(str(raw))
			if parsed is Array:
				return [true, parsed]
	return [false, default]


## After a successful identities POST: removes from `dirty` the traits that request carried (`sent`),
## unless the game changed one again while the request was in flight. Traits set mid-flight stay
## dirty so the next request sends them; clearing everything here would silently drop them.
static func settle_traits(dirty: Dictionary, sent: Dictionary) -> void:
	for k: Variant in sent:
		if dirty.has(k) and typeof(dirty[k]) == typeof(sent[k]) and dirty[k] == sent[k]:
			dirty.erase(k)


## Trait values must be bool, int, float or string on the wire.
static func wire_trait(v: Variant) -> Variant:
	if v is bool or v is int or v is float or v is String:
		return v
	return str(v)


static func traits_payload(traits: Dictionary) -> Array:
	var out := []
	for k: String in traits:
		out.append({"trait_key": k, "trait_value": wire_trait(traits[k]), "transient": false})
	return out


static func make_event(event: String, identifier: String, feature_name: Variant, value: Variant,
		traits: Dictionary, metadata: Dictionary, ts_ms: int) -> Dictionary:
	var wire_traits := {}
	for k: String in traits:
		wire_traits[k] = wire_trait(traits[k])
	return {
		"event": event,
		"feature_name": feature_name,
		"identifier": identifier,
		"value": null if value == null else str(value),
		"traits": wire_traits,
		"metadata": metadata,
		"timestamp": ts_ms,
	}


## De-duplication key for an exposure, matching the JS SDK's (event, feature, identity, variant, experiment).
static func exposure_key(feature: String, identifier: String, variant: String, experiment_id: int) -> String:
	return "%s|%s|%s|%d" % [feature, identifier, variant, experiment_id]


## Full-jitter exponential backoff in seconds for retry `attempt` (0-based).
static func backoff_seconds(attempt: int, rng: RandomNumberGenerator, base := 1.0, cap := 30.0) -> float:
	return rng.randf() * minf(cap, base * pow(2.0, attempt))


## Maps an HTTP outcome to a delivery decision, mirroring the JS SDK's event processor.
static func classify(result: int, code: int) -> Delivery:
	if result != HTTPRequest.RESULT_SUCCESS:
		return Delivery.RETRY
	if code >= 200 and code < 300:
		return Delivery.OK
	if code == 401 or code == 403:
		return Delivery.DISABLE
	if code == 408 or code == 429 or code >= 500:
		return Delivery.RETRY
	return Delivery.DROP


## Encodes a Godot value as the string Flagsmith stores (the inverse of `coerce`).
static func encode_value(v: Variant) -> String:
	match typeof(v):
		TYPE_BOOL:
			return "true" if v else "false"
		TYPE_FLOAT:
			var f: float = v
			return str(int(f)) if f == floor(f) and absf(f) < 9.0e15 else str(f)
		TYPE_COLOR:
			return "#" + (v as Color).to_html(true)
		TYPE_VECTOR2:
			return "%s, %s" % [v.x, v.y]
		TYPE_VECTOR3:
			return "%s, %s, %s" % [v.x, v.y, v.z]
		TYPE_DICTIONARY, TYPE_ARRAY:
			return JSON.stringify(v)
	return str(v)


## Flagsmith-friendly feature name for a bound property: "Boss" + "speed" → "boss_speed".
static func suggest_feature_name(node_name: String, property: String) -> String:
	return sanitize_feature_name(node_name.to_snake_case() + "_" + property.to_snake_case())


## Lowercase letters, digits and single underscores only, with no leading/trailing underscore.
static func sanitize_feature_name(raw: String) -> String:
	var out := ""
	for ch in raw.strip_edges().to_lower():
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_" else "_"
	while out.contains("__"):
		out = out.replace("__", "_")
	return out.trim_prefix("_").trim_suffix("_")


## Preview-only: pin variants (e.g. {"onboarding_style": "learn_by_doing"}) and drop experiment
## enrolment so a forced variant can never record an exposure. Mutates `flags` in place.
static func apply_forced_variants(flags: Dictionary, forced: Dictionary) -> void:
	for feature: String in forced:
		if flags.has(feature):
			flags[feature]["variant"] = str(forced[feature])
			flags[feature]["in_experiment"] = false
			flags[feature]["enabled"] = true   # a forced preview shows the variant even before start


## The variant a parsed flag actually serves: "" for an unknown or disabled flag. Before an
## experiment starts, Flagsmith already assigns variants but serves the flag disabled.
static func served_variant(flag: Variant) -> String:
	if not (flag is Dictionary) or not bool(flag.get("enabled", false)):
		return ""
	return str(flag.get("variant", ""))


## Flagsmith's thresholds: > 95% chance of being better is a win, < 5% a loss, otherwise inconclusive.
const WIN_THRESHOLD := 0.95
const LOSS_THRESHOLD := 0.05

## Interprets Flagsmith's `chance_to_win` for one metric of an experiment.
## Flagsmith reports P(the variant is better), where "better" follows the metric's own `direction`:
## for a "down" (lower-is-better) metric it is P(lift < 0) (api/experimentation/services.py); lift
## itself stays raw. `expected_direction` is the experiment's expectation: "increase"/"decrease"
## for the primary metric, "not_increase"/"not_decrease" for guardrails, where the verdict reports
## harm ("loss" = breached, "ok" = holds).
## Returns {p_better = P(moved the way the experiment wants), verdict, guardrail}.
static func verdict(chance_to_win: float, expected_direction: String, metric_direction := "up") -> Dictionary:
	var p_good := clampf(chance_to_win, 0.0, 1.0)
	var p_up := 1.0 - p_good if metric_direction == "down" else p_good
	var guardrail := expected_direction == "not_increase" or expected_direction == "not_decrease"
	var p_better := 1.0 - p_up if expected_direction == "decrease" or expected_direction == "not_increase" else p_up
	var v := "inconclusive"
	if guardrail:
		# A guardrail only "fails" when it is very likely worse; otherwise it holds.
		v = "loss" if p_better < LOSS_THRESHOLD else "ok"
	elif p_better > WIN_THRESHOLD:
		v = "win"
	elif p_better < LOSS_THRESHOLD:
		v = "loss"
	return {"p_better": p_better, "verdict": v, "guardrail": guardrail}


## Below this SRM p-value the split is broken and no decision is taken (Flagsmith's threshold).
const SRM_ALERT_P := 0.001

## The decision rule shared by the pre-registration, the Agent Skill and the editor's Ship winner:
## - the primary metric (the first with expected "increase"/"decrease") decides;
## - a guardrail that very likely moved the wrong way vetoes a win;
## - a sample-ratio mismatch blocks any decision.
## `definitions` = the experiment's `metrics`; `payload` = the results `payload`.
## Returns {decision: "variant" | "control" | "blocked" | "collecting", variant, verdict, p_better,
##          lift, metric_name, breached: PackedStringArray, srm_p (-1 if unknown), reason}.
static func decide(definitions: Array, payload: Dictionary) -> Dictionary:
	var out := {"decision": "collecting", "variant": "", "verdict": "", "p_better": 0.0, "lift": 0.0,
			"metric_name": "", "breached": PackedStringArray(), "srm_p": -1.0, "reason": "Collecting data"}
	var by_id := {}
	var primary_id := -1
	for d: Variant in definitions:
		if d is Dictionary:
			by_id[int(d.get("metric", -1))] = d
			if primary_id < 0 and str(d.get("expected_direction", "")) in ["increase", "decrease"]:
				primary_id = int(d.get("metric", -1))
	var metrics: Variant = payload.get("metrics", [])
	if not (metrics is Array) or metrics.is_empty():
		return out
	var counts := []
	var first: Variant = (metrics[0] as Dictionary).get("variants", {}) if metrics[0] is Dictionary else {}
	for key: String in (first if first is Dictionary else {}):
		counts.append(int((first[key] as Dictionary).get("n", 0)))
	var srm: Variant = payload.get("srm_p_value")
	out["srm_p"] = float(srm) if srm != null else (srm_p_value(counts) if counts.size() >= 2 else -1.0)
	var best := {}
	var breached_names := PackedStringArray()
	for m: Variant in metrics:
		if not (m is Dictionary) or not (m.get("inference") is Dictionary):
			continue
		var d: Dictionary = by_id.get(int(m.get("metric_id", -1)), {})
		for key: String in m["inference"]:
			var inf: Variant = m["inference"][key]
			if not (inf is Dictionary):
				continue
			var vd := verdict(float(inf["chance_to_win"]), str(d.get("expected_direction", "increase")), str(d.get("direction", "up")))
			if vd["guardrail"]:
				var guard_name := str(d.get("metric_name", "guardrail"))
				if vd["verdict"] == "loss" and not breached_names.has(guard_name):
					breached_names.append(guard_name)
			elif int(m.get("metric_id", -1)) == primary_id and (best.is_empty() or float(vd["p_better"]) > float(best["p_better"])):
				best = vd.merged({"key": key, "lift": float(inf["lift"]), "name": str(d.get("metric_name", "metric"))})
	out["breached"] = breached_names
	if best.is_empty():
		return out
	out.merge({"variant": best["key"], "verdict": best["verdict"], "p_better": best["p_better"],
			"lift": best["lift"], "metric_name": best["name"]}, true)
	var breached := ", ".join(breached_names)
	if float(out["srm_p"]) >= 0.0 and float(out["srm_p"]) < SRM_ALERT_P:
		out["decision"] = "blocked"
		out["reason"] = "Sample-ratio mismatch (p = %.4f): the split is broken, so don't act on these results." % float(out["srm_p"])
	elif best["verdict"] == "win" and not breached.is_empty():
		out["decision"] = "control"
		out["reason"] = "'%s' wins on %s, but guardrail %s was breached: keep control." % [best["key"], best["name"], breached]
	elif best["verdict"] == "win":
		out["decision"] = "variant"
		out["reason"] = "'%s' wins on %s and no guardrail was breached: ship it." % [best["key"], best["name"]]
	elif best["verdict"] == "loss":
		out["decision"] = "control"
		out["reason"] = "'%s' loses on %s: keep control." % [best["key"], best["name"]]
	else:
		out["decision"] = "control"
		out["reason"] = "Inconclusive on %s: no variant reached a 95%% chance of being better. Keep control." % best["name"]
	return out


## Sample-ratio-mismatch check: chi-square goodness-of-fit of observed identity counts against the
## expected shares (equal split when `shares` is empty). Returns the p-value; Flagsmith flags SRM
## below 0.001. (Flagsmith 2.295.2 returns srm_p_value = null, so Liveforge computes it locally.)
static func srm_p_value(counts: Array, shares: Array = []) -> float:
	var k := counts.size()
	if k < 2:
		return 1.0
	var total := 0.0
	for c: Variant in counts:
		total += float(c)
	if total <= 0.0:
		return 1.0
	var share_sum := 0.0
	for i in k:
		share_sum += float(shares[i]) if shares.size() == k else 1.0
	var chi2 := 0.0
	for i in k:
		var expected := total * (float(shares[i]) if shares.size() == k else 1.0) / share_sum
		if expected > 0.0:
			chi2 += pow(float(counts[i]) - expected, 2.0) / expected
	return gamma_q((k - 1) / 2.0, chi2 / 2.0)


## Regularized upper incomplete gamma Q(a, x) (chi-square survival = Q(df/2, x/2)).
## Series for x < a + 1, continued fraction otherwise (Numerical Recipes), ~1e-10 accuracy.
static func gamma_q(a: float, x: float) -> float:
	if x <= 0.0:
		return 1.0
	var gln := _log_gamma(a)
	if x < a + 1.0:
		var ap := a
		var del := 1.0 / a
		var sum := del
		for _i in 500:
			ap += 1.0
			del *= x / ap
			sum += del
			if absf(del) < absf(sum) * 1e-12:
				break
		return clampf(1.0 - sum * exp(-x + a * log(x) - gln), 0.0, 1.0)
	var b := x + 1.0 - a
	var c := 1.0 / 1e-300
	var d := 1.0 / b
	var h := d
	for i in range(1, 500):
		var an := -i * (i - a)
		b += 2.0
		d = an * d + b
		if absf(d) < 1e-300:
			d = 1e-300
		c = b + an / c
		if absf(c) < 1e-300:
			c = 1e-300
		d = 1.0 / d
		var delta := d * c
		h *= delta
		if absf(delta - 1.0) < 1e-12:
			break
	return clampf(exp(-x + a * log(x) - gln) * h, 0.0, 1.0)


## Lanczos approximation of ln Γ(z) for z > 0.
static func _log_gamma(z: float) -> float:
	var coef := [76.18009172947146, -86.50532032941677, 24.01409824083091,
			-1.231739572450155, 0.1208650973866179e-2, -0.5395239384953e-5]
	var y := z
	var tmp := z + 5.5
	tmp -= (z + 0.5) * log(tmp)
	var ser := 1.000000000190015
	for cf: float in coef:
		y += 1.0
		ser += cf / y
	return -tmp + log(2.5066282746310005 * ser / z)


## "+12.4%" style formatting for a relative lift (0.124).
static func format_lift(lift: float) -> String:
	return "%s%.1f%%" % ["+" if lift >= 0.0 else "−", absf(lift) * 100.0]


## Parses "--liveforge-trait=key=value" style values: ints, floats and bools become typed.
static func parse_scalar(s: String) -> Variant:
	var t := s.strip_edges()
	if t == "true":
		return true
	if t == "false":
		return false
	if t.is_valid_int():
		return t.to_int()
	if t.is_valid_float():
		return t.to_float()
	return t
