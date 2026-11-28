@tool
extends VBoxContainer
## Experiments tab of the Liveforge dock: Flagsmith Experimentation results inside the editor
## (n, rate, lift, 95% credible interval, chance to beat control, SRM check) and a human-approved
## "Ship winner" that calls Flagsmith's `complete` with a rollout decision.

const S := preload("res://addons/liveforge/runtime/lf_settings.gd")
const U := preload("res://addons/liveforge/runtime/lf_util.gd")
const UI := preload("res://addons/liveforge/editor/lf_ui.gd")
const EmptyState := preload("res://addons/liveforge/editor/lf_empty_state.gd")
const ForestPlot := preload("res://addons/liveforge/editor/lf_forest_plot.gd")
const SRM_ALERT_P := U.SRM_ALERT_P   # Flagsmith flags a sample-ratio mismatch at one-in-a-thousand or rarer
const STATUS_ICONS := {"running": "Play", "paused": "Pause", "completed": "StatusSuccess", "created": "Time"}
const STATUS_COLORS := {"running": "success_color", "paused": "warning_color", "completed": "font_readonly_color", "created": "font_readonly_color"}
const TABLE_TITLES := ["Variant", "n", "Rate", "Lift", "Chance"]
const TABLE_TIPS := ["Variant key ('control' is the baseline).", "Identities exposed to the variant.", "Conversion rate (occurrence metrics) or mean per identity (count, sum and mean metrics).",
		"Relative lift vs control (hover a value for its 95% credible interval).", "Chance the variant is better than control, in the experiment's expected direction."]
const NO_EXPERIMENTS_HINT := "Create one with the flagsmith-prove-it skill or in the Flagsmith dashboard (the flag must be multivariate)."

var admin: Node

var _experiments: Array = []
var _current: Dictionary = {}
var _results: Dictionary = {}
var _loading := false
var _generation := 0
var _want_id := -1
var _state: EmptyState
var _scroll: ScrollContainer
var _top: HBoxContainer
var _picker: OptionButton
var _status_chip: PanelContainer
var _metric_picker: OptionButton
var _tiles: HBoxContainer
var _verdict_chip: PanelContainer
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
	add_theme_constant_override("separation", UI.px(5))

	var top := HBoxContainer.new()
	_top = top
	top.add_theme_constant_override("separation", UI.px(4))
	_picker = OptionButton.new()
	_picker.size_flags_horizontal = SIZE_EXPAND_FILL
	_picker.clip_text = true
	_picker.fit_to_longest_item = false
	_picker.tooltip_text = "Experiments in this environment."
	_picker.item_selected.connect(_on_pick)
	top.add_child(_picker)
	_status_chip = UI.pill("", UI.color("font_readonly_color"))
	top.add_child(_status_chip)
	top.add_child(UI.icon_button("Reload", "Refresh results (Flagsmith recomputes running experiments at most every 5 minutes).", func() -> void: load_experiments(true)))
	add_child(top)

	_state = EmptyState.new()
	_state.visible = false
	add_child(_state)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", UI.px(6))
	_scroll.add_child(content)

	_hypothesis = Label.new()
	_hypothesis.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hypothesis.add_theme_font_override("font", UI.font("italic"))
	_hypothesis.mouse_filter = MOUSE_FILTER_PASS
	_hypothesis.tooltip_text = "The experiment's pre-registered hypothesis."
	UI.muted(_hypothesis)
	content.add_child(_hypothesis)

	var metric_row := HBoxContainer.new()
	metric_row.add_theme_constant_override("separation", UI.px(6))
	var metric_label := Label.new()
	metric_label.text = "Metric"
	UI.muted(metric_label)
	metric_row.add_child(metric_label)
	_metric_picker = OptionButton.new()
	_metric_picker.size_flags_horizontal = SIZE_EXPAND_FILL
	_metric_picker.clip_text = true
	_metric_picker.fit_to_longest_item = false
	_metric_picker.tooltip_text = "Metric shown below (aggregation, expected direction). The decision rule always uses the primary metric and every guardrail."
	_metric_picker.item_selected.connect(func(_i: int) -> void: _render())
	metric_row.add_child(_metric_picker)
	content.add_child(metric_row)

	# Hero tiles: the headline number first, then lift and sample sizes.
	_tiles = HBoxContainer.new()
	_tiles.add_theme_constant_override("separation", UI.px(6))
	var hero := _make_tile("Chance the best variant is better than control (Flagsmith's chance_to_win, oriented to the expected direction). Above 95% is a win, below 5% a loss.")
	_hero_value = hero[1]
	_hero_caption = hero[2]
	_tiles.add_child(hero[0])
	var lift := _make_tile("Relative lift of the best variant over control, with its 95% credible interval.")
	_lift_value = lift[1]
	_lift_caption = lift[2]
	_tiles.add_child(lift[0])
	var n := _make_tile("Identities exposed: control / the best variant.")
	_n_value = n[1]
	(n[2] as Label).text = "control / variant"
	_tiles.add_child(n[0])
	content.add_child(_tiles)

	var verdict_row := HBoxContainer.new()
	_verdict_chip = UI.pill("", UI.color("font_readonly_color"), "Verdict for the metric shown, by Flagsmith's thresholds (95% / 5%).")
	verdict_row.add_child(_verdict_chip)
	verdict_row.add_child(UI.spacer())
	_ship = Button.new()
	_ship.text = "Ship winner…"
	_ship.icon = UI.icon("Play")
	_ship.tooltip_text = "End the experiment in Flagsmith and roll out the decision to everyone. Shows the decision rule's recommendation and asks for confirmation."
	_ship.pressed.connect(_ask_ship)
	verdict_row.add_child(_ship)
	content.add_child(verdict_row)

	content.add_child(_section("Lift vs control · 95% credible interval"))
	_plot = ForestPlot.new()
	_plot.tooltip_text = " "   # per-row tooltips come from _get_tooltip
	content.add_child(_plot)

	_table = Tree.new()
	_table.columns = TABLE_TITLES.size()
	_table.hide_root = true
	_table.column_titles_visible = true
	_table.select_mode = Tree.SELECT_ROW
	_table.scroll_vertical_enabled = false
	_table.scroll_horizontal_enabled = false
	for i in TABLE_TITLES.size():
		_table.set_column_title(i, TABLE_TITLES[i])
		_table.set_column_title_tooltip_text(i, TABLE_TIPS[i])
		_table.set_column_expand(i, i == 0)
		if i > 0:
			_table.set_column_title_alignment(i, HORIZONTAL_ALIGNMENT_RIGHT)
	content.add_child(_table)

	_notes = Label.new()
	_notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.small(_notes)
	UI.muted(_notes)
	content.add_child(_notes)
	_set_empty("Time", "No experiment loaded", "Open this tab to load the environment's experiments.")


func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	UI.small(l)
	UI.muted(l)
	return l


func _make_tile(tooltip: String) -> Array:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.tooltip_text = tooltip
	var style := StyleBoxFlat.new()
	style.bg_color = UI.color("dark_color_2")
	style.border_color = Color(UI.color("font_color"), 0.06)
	style.set_border_width_all(maxi(1, UI.px(1)))
	style.set_corner_radius_all(UI.px(6))
	style.set_content_margin_all(UI.px(8))
	panel.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UI.px(1))
	var value := Label.new()
	value.add_theme_font_size_override("font_size", roundi(UI.font_size() * 1.6))
	UI.bold(value)
	value.text = "—"
	value.mouse_filter = MOUSE_FILTER_PASS
	value.tooltip_text = tooltip
	var caption := Label.new()
	UI.small(caption)
	UI.muted(caption)
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.mouse_filter = MOUSE_FILTER_PASS
	caption.tooltip_text = tooltip
	box.add_child(value)
	box.add_child(caption)
	panel.add_child(box)
	return [panel, value, caption]


func _env_key() -> String:
	return str(S.get_value(S.ENVIRONMENT_KEY))


## Forgets the loaded experiments (the dock switched server or environment).
func reset() -> void:
	_generation += 1
	_loading = false
	_experiments = []
	_current = {}
	_results = {}
	_want_id = -1
	if _picker:
		_picker.clear()
		_set_empty("Time", "No experiment loaded", "Open this tab to load the environment's experiments.")
		if is_visible_in_tree():
			load_experiments(false)


## Selects experiment `id` (loading the list first if needed). Used by the Flags tab's EXP badges.
func show_experiment(id: int) -> void:
	_want_id = id
	for i in _experiments.size():
		if int((_experiments[i] as Dictionary).get("id", -1)) == id:
			_picker.select(i)
			_want_id = -1
			await _load_results(_experiments[i], false)
			return
	if not _loading:
		await load_experiments(false)


func load_experiments(refresh_results := false) -> void:
	if _loading:
		return
	if admin == null or str(admin.admin_key()).is_empty():
		_set_empty("Key", "Admin key needed", "Experiment results come from Flagsmith's Admin API. Add your admin key in Editor Settings › Liveforge › Admin Api Key.",
				[{"text": "Add admin key…", "icon": "Key", "tooltip": "Opens Editor Settings filtered to Liveforge. The key is stored per user and never exported.", "callback": _open_admin_settings}])
		return
	if _env_key().is_empty():
		_set_empty("Unlinked", "Not connected", "Connect a Flagsmith environment first (Flags tab).")
		return
	_loading = true
	var generation := _generation
	if _experiments.is_empty():
		_set_empty("", "Loading experiments…", "", [], true)
	var res: Dictionary = await admin.list_experiments(_env_key())
	if generation != _generation:
		return
	_loading = false
	if not res["ok"]:
		_set_empty("StatusError", "Couldn't load experiments", str(res["error"]).left(240),
				[{"text": "Retry", "icon": "Reload", "tooltip": "Load the experiments again.", "callback": func() -> void: load_experiments(false)}])
		return
	_experiments = res["data"]
	_picker.clear()
	if _experiments.is_empty():
		_set_empty("Signals", "No experiments in this environment yet", NO_EXPERIMENTS_HINT)
		return
	var keep := _want_id if _want_id >= 0 else int(_current.get("id", -1))
	_want_id = -1
	var select := 0
	for i in _experiments.size():
		var e: Dictionary = _experiments[i]
		var status := str(e.get("status", ""))
		_picker.add_icon_item(UI.icon(STATUS_ICONS.get(status, "Signals")), str(e.get("name", "Experiment")), int(e["id"]))
		var feature: Variant = e.get("feature")
		_picker.set_item_tooltip(i, "#%d · %s · flag '%s'" % [int(e["id"]), status, feature.get("name", "") if feature is Dictionary else ""])
		if int(e["id"]) == keep:
			select = i
	_picker.select(select)
	_top.visible = true
	_state.visible = false
	_scroll.visible = true
	await _load_results(_experiments[select], refresh_results)


func _on_pick(index: int) -> void:
	await _load_results(_experiments[index], false)


func _load_results(e: Dictionary, refresh: bool) -> void:
	_current = e
	var status := str(e.get("status", ""))
	UI.set_chip(_status_chip, status, UI.color(STATUS_COLORS.get(status, "font_readonly_color")))
	_status_chip.tooltip_text = {"running": "Running: traffic is split and results accumulate. The flag is locked.",
			"paused": "Paused: no new enrolment. The flag stays locked.", "completed": "Completed: the decision was rolled out. Final.",
			"created": "Created: set up but not started."}.get(status, status)
	_hypothesis.text = str(e.get("hypothesis", ""))
	_hypothesis.visible = not _hypothesis.text.is_empty()
	_metric_picker.clear()
	for m: Variant in e.get("metrics", []):
		if m is Dictionary:
			_metric_picker.add_item("%s (%s, %s)" % [m.get("metric_name", "metric"), m.get("aggregation", ""), str(m.get("expected_direction", "")).replace("_", " ")], int(m.get("metric", -1)))
	if refresh and status == "running":
		await admin.refresh_results(_env_key(), int(e["id"]))
	var res: Dictionary = await admin.get_results(_env_key(), int(e["id"]))
	if _current != e or _experiments.is_empty():
		return
	_results = res["data"].get("results", res["data"]) if res["ok"] and res["data"] is Dictionary else {}
	if not (_results is Dictionary):
		_results = {}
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
	var muted := UI.color("font_readonly_color")
	for key: String in variants:
		var v: Dictionary = variants[key]
		var n := int(v.get("n", 0))
		var mean := float(v.get("sum", 0.0)) / n if n > 0 else 0.0
		var item := _table.create_item(root)
		item.set_text(0, key)
		item.set_text(1, str(n))
		item.set_text(2, "%.1f%%" % (mean * 100.0) if str(metric_aggregation()) == "occurrence" else "%.2f" % mean)
		for c in range(1, TABLE_TITLES.size()):
			item.set_text_alignment(c, HORIZONTAL_ALIGNMENT_RIGHT)
		var inf: Variant = inference.get(key)
		if key == "control" or not (inf is Dictionary):
			item.set_text(3, "—" if key == "control" else "collecting")
			item.set_custom_color(3, muted)
			if key == "control":
				item.set_custom_color(0, muted)
			continue
		var vd := U.verdict(float(inf["chance_to_win"]), direction, metric_direction)
		var ci := "%s to %s" % [U.format_lift(float(inf["ci_low"])), U.format_lift(float(inf["ci_high"]))]
		item.set_text(3, U.format_lift(float(inf["lift"])))
		item.set_tooltip_text(3, "Lift %s · 95%% credible interval %s" % [U.format_lift(float(inf["lift"])), ci])
		item.set_text(4, "%d%%" % roundi(float(vd["p_better"]) * 100.0))
		var tint: String = {"win": "success_color", "loss": "error_color"}.get(str(vd["verdict"]), "")
		if not tint.is_empty():
			item.set_custom_color(4, UI.color(tint))
		rows.append({"label": key, "lift": float(inf["lift"]), "ci_low": float(inf["ci_low"]), "ci_high": float(inf["ci_high"]),
				"note": "Chance of being better: %d%%" % roundi(float(vd["p_better"]) * 100.0)})
		if best.is_empty() or float(vd["p_better"]) > float(best["p_better"]):
			best = vd.merged({"key": key, "lift": float(inf["lift"]), "ci_low": float(inf["ci_low"]), "ci_high": float(inf["ci_high"]), "n": n})
	_plot.rows = rows
	_table.set_column_title(2, "Rate" if str(metric_aggregation()) == "occurrence" else "Mean")
	_fit_table(variants.size())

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
	elif variants.is_empty():
		notes.append("No results yet: Flagsmith computes them once identities are exposed (press Refresh to ask for a recompute).")
	_notes.text = "\n".join(notes)
	var shippable := str(_current.get("status", "")) in ["running", "paused"]
	_ship.disabled = not shippable
	_ship.tooltip_text = ("End the experiment in Flagsmith and roll out the decision to everyone. Shows the decision rule's recommendation and asks for confirmation.\n\nRule: %s" % decision["reason"]) if shippable \
			else "Only running or paused experiments can be shipped (this one is %s)." % _current.get("status", "")
	_ship.set_meta("decision", decision)


## Column widths from their content and a height that fits every row (the tab scrolls instead).
func _fit_table(row_count: int) -> void:
	var font := _table.get_theme_font("font")
	var fsize := _table.get_theme_font_size("font_size")
	# Text plus Tree's own cell margins.
	var pad := _table.get_theme_constant("inner_item_margin_left") + _table.get_theme_constant("inner_item_margin_right") + UI.px(10)
	for c in TABLE_TITLES.size():
		var w := font.get_string_size(_table.get_column_title(c), HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
		var item := _table.get_root().get_first_child() if _table.get_root() else null
		while item:
			w = maxf(w, font.get_string_size(item.get_text(c), HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x)
			item = item.get_next()
		_table.set_column_custom_minimum_width(c, ceili(w) + pad)
	var row_h := maxi(UI.font_size() + UI.px(10), int(font.get_height(fsize)) + UI.px(8))
	_table.custom_minimum_size.y = row_h * (maxi(1, row_count) + 1) + UI.px(8)


func metric_aggregation() -> String:
	var want := _metric_picker.get_item_id(_metric_picker.selected) if _metric_picker.item_count > 0 else -1
	for m: Variant in _current.get("metrics", []):
		if m is Dictionary and int(m.get("metric", -1)) == want:
			return str(m.get("aggregation", ""))
	return ""


func _set_verdict(kind: String, text: String) -> void:
	var color_name: String = {"win": "success_color", "loss": "error_color", "inconclusive": "warning_color"}.get(kind, "font_readonly_color")
	var icon: String = {"win": "✔", "loss": "✖", "inconclusive": "◐"}.get(kind, "…")
	UI.set_chip(_verdict_chip, "%s %s" % [icon, text], UI.color(color_name))


func _set_empty(icon_name: String, title: String, body: String, actions: Array = [], spinning := false) -> void:
	_state.show_state(icon_name, title, body, actions, spinning)
	_scroll.visible = false
	_top.visible = not _experiments.is_empty()
	_plot.rows = []
	_ship.disabled = true
	_set_verdict("collecting", "No results")


func _open_admin_settings() -> void:
	if not UI.open_editor_settings():
		EditorInterface.get_editor_toaster().push_toast("Liveforge: open Editor › Editor Settings… › Liveforge › Admin Api Key.", EditorToaster.SEVERITY_INFO)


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
