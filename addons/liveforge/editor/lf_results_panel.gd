@tool
extends VBoxContainer
## Experiments tab of the Liveforge dock: Flagsmith Experimentation results inside the editor
## (n, rate, lift, 95% credible interval, chance to beat control, SRM check) and a human-approved
## "Ship winner" that calls Flagsmith's `complete` with a rollout decision.

const S := preload("res://addons/liveforge/runtime/lf_settings.gd")
const U := preload("res://addons/liveforge/runtime/lf_util.gd")
const ForestPlot := preload("res://addons/liveforge/editor/lf_forest_plot.gd")
const SRM_ALERT_P := U.SRM_ALERT_P   # Flagsmith flags a sample-ratio mismatch at one-in-a-thousand or rarer

var admin: Node

var _experiments: Array = []
var _current: Dictionary = {}
var _results: Dictionary = {}
var _picker: OptionButton
var _metric_picker: OptionButton
var _tiles: HBoxContainer
var _verdict_label: Label
var _verdict_style: StyleBoxFlat
var _hero_value: Label
var _hero_caption: Label
var _lift_value: Label
var _lift_caption: Label
var _n_value: Label
var _plot: Control
var _table: Tree
var _notes: Label
var _ship: Button
var _hypothesis: Label


func _ready() -> void:
	if _picker:
		return
	var s := EditorInterface.get_editor_scale()
	add_theme_constant_override("separation", int(6 * s))

	var top := HBoxContainer.new()
	_picker = OptionButton.new()
	_picker.size_flags_horizontal = SIZE_EXPAND_FILL
	_picker.item_selected.connect(_on_pick)
	top.add_child(_picker)
	var refresh := Button.new()
	refresh.icon = get_theme_icon("Reload", "EditorIcons")
	refresh.tooltip_text = "Refresh results (Flagsmith recomputes at most every 5 minutes)."
	refresh.pressed.connect(func() -> void: load_experiments(true))
	top.add_child(refresh)
	add_child(top)

	_hypothesis = Label.new()
	_hypothesis.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hypothesis.add_theme_color_override("font_color", get_theme_color("font_readonly_color", "Editor"))
	add_child(_hypothesis)

	_metric_picker = OptionButton.new()
	_metric_picker.item_selected.connect(func(_i: int) -> void: _render())
	add_child(_metric_picker)

	# Hero tiles: the headline number first, then lift and sample sizes.
	_tiles = HBoxContainer.new()
	_tiles.add_theme_constant_override("separation", int(8 * s))
	var hero := _make_tile()
	_hero_value = hero[1]
	_hero_caption = hero[2]
	_tiles.add_child(hero[0])
	var lift := _make_tile()
	_lift_value = lift[1]
	_lift_caption = lift[2]
	_tiles.add_child(lift[0])
	var n := _make_tile()
	_n_value = n[1]
	(n[2] as Label).text = "identities (control / variant)"
	_tiles.add_child(n[0])
	add_child(_tiles)

	var verdict_row := HBoxContainer.new()
	var pill := PanelContainer.new()
	_verdict_style = StyleBoxFlat.new()
	_verdict_style.set_corner_radius_all(int(9 * s))
	_verdict_style.content_margin_left = 8 * s
	_verdict_style.content_margin_right = 8 * s
	_verdict_style.content_margin_top = 2 * s
	_verdict_style.content_margin_bottom = 2 * s
	pill.add_theme_stylebox_override("panel", _verdict_style)
	_verdict_label = Label.new()
	pill.add_child(_verdict_label)
	verdict_row.add_child(pill)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	verdict_row.add_child(spacer)
	_ship = Button.new()
	_ship.text = "Ship winner…"
	_ship.icon = get_theme_icon("Play", "EditorIcons")
	_ship.tooltip_text = "End the experiment in Flagsmith and roll out the decision to everyone. Asks for confirmation."
	_ship.pressed.connect(_ask_ship)
	verdict_row.add_child(_ship)
	add_child(verdict_row)

	_plot = ForestPlot.new()
	add_child(_plot)

	_table = Tree.new()
	_table.columns = 6
	_table.hide_root = true
	_table.column_titles_visible = true
	for i in 6:
		_table.set_column_title(i, ["Variant", "Identities", "Rate / mean", "Lift", "95% CI", "Chance"][i])
		_table.set_column_expand(i, i == 0 or i == 4)
	_table.custom_minimum_size.y = 84 * s
	add_child(_table)

	_notes = Label.new()
	_notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notes.add_theme_font_size_override("font_size", int(11 * s))
	_notes.add_theme_color_override("font_color", get_theme_color("font_readonly_color", "Editor"))
	add_child(_notes)
	_set_empty("No experiments yet. Create one with the flagsmith-prove-it skill or in the Flagsmith dashboard.")


func _make_tile() -> Array:
	var s := EditorInterface.get_editor_scale()
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = get_theme_color("dark_color_2", "Editor")
	style.set_corner_radius_all(int(6 * s))
	style.set_content_margin_all(8 * s)
	panel.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	var value := Label.new()
	value.add_theme_font_size_override("font_size", int(20 * s))
	value.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	value.text = "—"
	var caption := Label.new()
	caption.add_theme_font_size_override("font_size", int(10 * s))
	caption.add_theme_color_override("font_color", get_theme_color("font_readonly_color", "Editor"))
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(value)
	box.add_child(caption)
	panel.add_child(box)
	return [panel, value, caption]


func _env_key() -> String:
	return str(S.get_value(S.ENVIRONMENT_KEY))


func load_experiments(refresh_results := false) -> void:
	if admin == null or not admin.is_ready():
		_set_empty("Connect first: Flags tab › Import local stack.")
		return
	var res: Dictionary = await admin.list_experiments(_env_key())
	if not res["ok"]:
		_set_empty("Couldn't load experiments: " + str(res["error"]))
		return
	_experiments = res["data"]
	_picker.clear()
	if _experiments.is_empty():
		_set_empty("No experiments in this environment yet. Create one with the flagsmith-prove-it skill or in the Flagsmith dashboard.")
		return
	var keep := int(_current.get("id", -1))
	var select := 0
	for i in _experiments.size():
		var e: Dictionary = _experiments[i]
		_picker.add_item("%s  ·  %s" % [e.get("name", "Experiment"), str(e.get("status", "")).to_upper()], int(e["id"]))
		if int(e["id"]) == keep:
			select = i
	_picker.select(select)
	await _load_results(_experiments[select], refresh_results)


func _on_pick(index: int) -> void:
	await _load_results(_experiments[index], false)


func _load_results(e: Dictionary, refresh: bool) -> void:
	_current = e
	_hypothesis.text = str(e.get("hypothesis", ""))
	_metric_picker.clear()
	for m: Variant in e.get("metrics", []):
		if m is Dictionary:
			_metric_picker.add_item("%s (%s, %s)" % [m.get("metric_name", "metric"), m.get("aggregation", ""), str(m.get("expected_direction", "")).replace("_", " ")], int(m.get("metric", -1)))
	if refresh and str(e.get("status", "")) == "running":
		await admin.refresh_results(_env_key(), int(e["id"]))
	var res: Dictionary = await admin.get_results(_env_key(), int(e["id"]))
	_results = res["data"] if res["ok"] and res["data"] is Dictionary else {}
	_render()


func _selected_metric() -> Dictionary:
	var want := _metric_picker.get_item_id(_metric_picker.selected) if _metric_picker.item_count > 0 else -1
	var payload: Variant = _results.get("payload", {})
	if not (payload is Dictionary):
		return {}
	for m: Variant in payload.get("metrics", []):
		if m is Dictionary and int(m.get("metric_id", -2)) == want:
			return m
	var all: Variant = payload.get("metrics", [])
	return all[0] if all is Array and not all.is_empty() else {}


## The selected metric's definition on the experiment: `direction` (the metric's polarity, which
## Flagsmith's chance_to_win already follows) and `expected_direction` (primary or guardrail).
func _metric_definition() -> Dictionary:
	var want := _metric_picker.get_item_id(_metric_picker.selected) if _metric_picker.item_count > 0 else -1
	for m: Variant in _current.get("metrics", []):
		if m is Dictionary and int(m.get("metric", -1)) == want:
			return m
	return {}


func _render() -> void:
	_table.clear()
	var root := _table.create_item()
	var metric := _selected_metric()
	var variants: Dictionary = metric.get("variants", {}) if metric.get("variants") is Dictionary else {}
	var inference: Dictionary = metric.get("inference", {}) if metric.get("inference") is Dictionary else {}
	var definition := _metric_definition()
	var direction := str(definition.get("expected_direction", "increase"))
	var metric_direction := str(definition.get("direction", "up"))
	var rows := []
	var control: Dictionary = variants.get("control", {})
	var best: Dictionary = {}
	for key: String in variants:
		var v: Dictionary = variants[key]
		var n := int(v.get("n", 0))
		var mean := float(v.get("sum", 0.0)) / n if n > 0 else 0.0
		var item := _table.create_item(root)
		item.set_text(0, key)
		item.set_text(1, str(n))
		item.set_text(2, "%.1f%%" % (mean * 100.0) if str(metric_aggregation()) == "occurrence" else "%.2f" % mean)
		var inf: Variant = inference.get(key)
		if key == "control" or not (inf is Dictionary):
			item.set_text(3, "—" if key == "control" else "collecting")
			continue
		var vd := U.verdict(float(inf["chance_to_win"]), direction, metric_direction)
		item.set_text(3, U.format_lift(float(inf["lift"])))
		item.set_text(4, "%s to %s" % [U.format_lift(float(inf["ci_low"])), U.format_lift(float(inf["ci_high"]))])
		item.set_text(5, "%d%%" % roundi(float(vd["p_better"]) * 100.0))
		rows.append({"label": key, "lift": float(inf["lift"]), "ci_low": float(inf["ci_low"]), "ci_high": float(inf["ci_high"]),
				"note": "Chance of being better: %d%%" % roundi(float(vd["p_better"]) * 100.0)})
		if best.is_empty() or float(vd["p_better"]) > float(best["p_better"]):
			best = vd.merged({"key": key, "lift": float(inf["lift"]), "ci_low": float(inf["ci_low"]), "ci_high": float(inf["ci_high"]), "n": n})
	_plot.rows = rows

	var n_control := int(control.get("n", 0))
	if best.is_empty():
		_hero_value.text = "—"
		_hero_caption.text = "chance to beat control (needs ≥ 50 identities and ≥ 5 conversions per variant)"
		_lift_value.text = "—"
		_lift_caption.text = "lift vs control"
		_n_value.text = "%d / —" % n_control if n_control > 0 else "—"
		_set_verdict("collecting", "Collecting data")
	else:
		_hero_value.text = "%d%%" % roundi(float(best["p_better"]) * 100.0)
		_hero_caption.text = "chance %s beats control" % best["key"]
		_lift_value.text = U.format_lift(float(best["lift"]))
		var crosses := float(best["ci_low"]) < 0.0 and float(best["ci_high"]) > 0.0
		_lift_caption.text = "95%% CI %s to %s%s" % [U.format_lift(float(best["ci_low"])), U.format_lift(float(best["ci_high"])), " · crosses zero" if crosses else ""]
		_n_value.text = "%d / %d" % [n_control, int(best["n"])]
		if best["guardrail"]:
			_set_verdict("loss" if best["verdict"] == "loss" else "win", "Guardrail breached" if best["verdict"] == "loss" else "Guardrail holds")
		else:
			match str(best["verdict"]):
				"win":
					_set_verdict("win", "Winning: %s" % best["key"])
				"loss":
					_set_verdict("loss", "Losing: keep control")
				_:
					_set_verdict("inconclusive", "Inconclusive")

	var notes := PackedStringArray()
	var payload: Variant = _results.get("payload", {})
	# The decision covers the whole experiment (primary + guardrails + SRM), whatever metric is shown.
	var decision := U.decide(_current.get("metrics", []), payload if payload is Dictionary else {})
	if decision["decision"] != "collecting":
		notes.append("Decision rule: " + str(decision["reason"]))
	var srm: Variant = payload.get("srm_p_value") if payload is Dictionary else null
	var srm_source := "Flagsmith"
	if srm == null and variants.size() >= 2:
		# Flagsmith 2.295.2 returns srm_p_value = null; compute it from the exposure counts (equal split).
		var counts := []
		for key: String in variants:
			counts.append(int((variants[key] as Dictionary).get("n", 0)))
		srm = U.srm_p_value(counts)
		srm_source = "computed by Liveforge"
	if srm != null and float(srm) < SRM_ALERT_P:
		notes.append("⚠ Sample-ratio mismatch (p = %.4f, %s): traffic isn't splitting as configured, so don't act on these results." % [float(srm), srm_source])
	elif srm != null:
		notes.append("Sample-ratio check: p = %.3f (%s), split looks healthy." % [float(srm), srm_source])
	if _results.has("as_of"):
		notes.append("Results as of %s%s · status %s" % [str(_results["as_of"]).left(19).replace("T", " "), " (final)" if _results.get("is_final", false) else "", _current.get("status", "")])
	_notes.text = "\n".join(notes)
	_ship.disabled = not (str(_current.get("status", "")) in ["running", "paused"])
	_ship.set_meta("decision", decision)


func metric_aggregation() -> String:
	var want := _metric_picker.get_item_id(_metric_picker.selected) if _metric_picker.item_count > 0 else -1
	for m: Variant in _current.get("metrics", []):
		if m is Dictionary and int(m.get("metric", -1)) == want:
			return str(m.get("aggregation", ""))
	return ""


func _set_verdict(kind: String, text: String) -> void:
	var color_name: String = {"win": "success_color", "loss": "error_color", "inconclusive": "warning_color"}.get(kind, "font_readonly_color")
	var icon: String = {"win": "✔", "loss": "✖", "inconclusive": "◐"}.get(kind, "…")
	var c := get_theme_color(color_name, "Editor")
	_verdict_label.text = "%s %s" % [icon, text]
	_verdict_label.add_theme_color_override("font_color", c)
	_verdict_style.bg_color = Color(c, 0.16)


func _set_empty(message: String) -> void:
	if _notes:
		_notes.text = message
	if _plot:
		_plot.rows = []
	if _ship:
		_ship.disabled = true
	if _verdict_label:
		_set_verdict("collecting", "No results")


## Human approval gate: shows what the decision rule (U.decide) implies and lets the human confirm.
## A breached guardrail or a sample-ratio mismatch means the variant is never the default choice.
func _ask_ship() -> void:
	var decision: Dictionary = _ship.get_meta("decision", {})
	var dialog := ConfirmationDialog.new()
	dialog.title = "Ship winner: %s" % _current.get("name", "")
	var body := Label.new()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(380, 0) * EditorInterface.get_editor_scale()
	var recommend_variant: bool = decision.get("decision") == "variant"
	var stats := ""
	if not str(decision.get("variant", "")).is_empty():
		stats = "%s: %d%% chance '%s' is better, lift %s.\n" % [decision["metric_name"], roundi(float(decision["p_better"]) * 100.0),
				decision["variant"], U.format_lift(float(decision["lift"]))]
	var ending := "\nThis ends the experiment in Flagsmith and can't be undone."
	if recommend_variant:
		body.text = stats + str(decision["reason"]) + "\n\nShip '%s' to 100%% of players?" % decision["variant"] + ending
	else:
		body.text = stats + str(decision.get("reason", "No results yet.")) + "\n\nEnd the experiment and keep control for everyone?" + ending
	dialog.add_child(body)
	dialog.ok_button_text = ("Ship %s" % decision["variant"]) if recommend_variant else "Keep control"
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		await _complete("variant" if recommend_variant else "control", str(decision.get("variant", ""))))
	dialog.canceled.connect(dialog.queue_free)
	EditorInterface.get_base_control().add_child(dialog)
	dialog.popup_centered()


func _complete(decision: String, variant_key: String) -> void:
	var option_id := -1
	if decision == "variant":
		var feature: Variant = _current.get("feature", {})
		for o: Variant in (feature.get("multivariate_options", []) if feature is Dictionary else []):
			if o is Dictionary and str(o.get("key", "")) == variant_key:
				option_id = int(o["id"])
		if option_id < 0:
			_notes.text = "Couldn't find the multivariate option for '%s'." % variant_key
			return
	var res: Dictionary = await admin.complete_experiment(_env_key(), int(_current["id"]), decision, option_id)
	var msg := ("Shipped: %s is now served to everyone." % (variant_key if decision == "variant" else "control")) if res["ok"] else "Flagsmith refused: " + str(res["error"])
	EditorInterface.get_editor_toaster().push_toast("Liveforge: " + msg, EditorToaster.SEVERITY_INFO if res["ok"] else EditorToaster.SEVERITY_WARNING)
	await load_experiments(false)
