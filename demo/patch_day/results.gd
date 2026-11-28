extends CanvasLayer
## Results card. After room 1 alone (new rooms off for this player): time, deaths and "play again".
## After a full run: every room's time and deaths, the total, and the score, where crystals are worth
## more during a live event (`live_event.crystal_multiplier` from Flagsmith).

signal again_requested

const C := preload("res://demo/patch_day/pd_const.gd")
const LiveEvent := preload("res://demo/patch_day/live_event.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const POINTS_PER_CRYSTAL := 100

var seconds := 0.0
var deaths := 0
## One entry per room played: {"number", "title", "seconds", "deaths", "crystals"}.
var rooms: Array = []
var difficulty := "normal"
var _confirm_was_down := true
var _hint: Label
var _t := 0.0


## Pure: the run's score and the event multiplier applied (1 outside an event).
static func score(room_list: Array, multiplier: float) -> int:
	var crystals := 0
	for r: Variant in room_list:
		crystals += int((r as Dictionary).get("crystals", 0))
	return int(crystals * POINTS_PER_CRYSTAL * maxf(1.0, multiplier))


static func fmt_time(s: float) -> String:
	return "%d:%04.1f" % [int(s) / 60, fmod(s, 60.0)]


func _ready() -> void:
	layer = 30
	var dim := ColorRect.new()
	dim.color = Color(C.INK, 0.7)
	dim.size = Vector2(C.BASE_SIZE)
	add_child(dim)
	var panel := PanelContainer.new()
	var sb := C.panel_style(C.NAVY, C.GOLD, 2, 6, Vector4(26, 14, 26, 16))
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 6
	panel.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	var run := rooms.size() > 1
	var title := C.label("RUN COMPLETE" if run else "ROOM 1 CLEARED", 22, C.GOLD, 6)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var event := LiveEvent.current()
	if run:
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 18)
		grid.add_theme_constant_override("v_separation", 2)
		var total := 0.0
		var total_deaths := 0
		for r: Variant in rooms:
			var d := r as Dictionary
			total += float(d["seconds"])
			total_deaths += int(d["deaths"])
			for text: String in ["%d  %s" % [d["number"], d["title"]], fmt_time(float(d["seconds"])), "%d deaths" % d["deaths"] if int(d["deaths"]) != 1 else "1 death"]:
				grid.add_child(C.label(text, 11, C.STONE_LIGHT))
		var center := CenterContainer.new()
		center.add_child(grid)
		col.add_child(center)
		var mult := float(event.get("crystal_multiplier", 1.0)) if not event.is_empty() else 1.0
		var line := "Total  %s      Deaths  %d      Score  %d" % [fmt_time(total), total_deaths, score(rooms, mult)]
		var stats := C.label(line, 14, C.SAND_LIGHT)
		stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(stats)
		if difficulty == "hard":
			var hard := C.label("Hard mode: Flagsmith's veterans segment matched your runs", 10, C.PINK)
			hard.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(hard)
	else:
		var stats := C.label("Time  %s      Deaths  %d" % [fmt_time(seconds), deaths], 14, C.SAND_LIGHT)
		stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(stats)
	if not event.is_empty():
		var line := "LIVE EVENT  ·  %s" % event["title"]
		if not str(event["banner"]).is_empty():
			line += "\n" + str(event["banner"])
		var ev := C.label(line, 12, C.GOLD, 4)
		ev.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(ev)
	var thanks := C.label("Thanks for playing Patch Day.\nRooms, layouts, enemy tuning and difficulty are served live\nfrom a self-hosted Flagsmith with Liveforge.", 10, C.STONE_LIGHT)
	thanks.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(thanks)
	_hint = C.label("Press ENTER to play again", 12, C.WHITE)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_hint)
	panel.add_child(col)
	add_child(panel)
	panel.reset_size()
	panel.position = ((Vector2(C.BASE_SIZE) - panel.get_combined_minimum_size()) * 0.5).round()
	panel.modulate.a = 0.0
	panel.create_tween().tween_property(panel, "modulate:a", 1.0, 0.25)
	_confirm_was_down = Input.is_action_pressed(C.A_CONFIRM)


func _process(delta: float) -> void:
	_t += delta
	_hint.modulate.a = 0.55 + 0.45 * sin(_t * 3.5)
	var down := Input.is_action_pressed(C.A_CONFIRM)
	if down and not _confirm_was_down:
		Sfx.play("ui")
		again_requested.emit()
	_confirm_was_down = down
