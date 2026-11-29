extends CanvasLayer
## End of a full run: confetti, "DUNGEON FIXED!", the star total, one small medallion per room, time
## and score (with "NEW BEST!" chips), and two buttons. Crystals are worth more during a live event
## (`live_event.crystal_multiplier` from Flagsmith).

signal again_requested
signal home_requested

const C := preload("res://demo/patch_day/pd_const.gd")
const UI := preload("res://demo/patch_day/ui.gd")
const Art := preload("res://demo/patch_day/art.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const LiveEvent := preload("res://demo/patch_day/live_event.gd")
const POINTS_PER_CRYSTAL := 100
const POINTS_PER_STAR := 50

## One entry per room played: {"number", "title", "seconds", "deaths", "crystals", "stars"}.
var rooms: Array = []
var difficulty := "normal"
var best_time := false
var best_score := false

var _t := 0.0
var _fx: Control
var _medals: Control


## Pure: the run's score (crystals and stars, times the event multiplier; never below 1x).
static func score(room_list: Array, multiplier: float) -> int:
	var points := 0
	for r: Variant in room_list:
		var d := r as Dictionary
		points += int(d.get("crystals", 0)) * POINTS_PER_CRYSTAL + int(d.get("stars", 0)) * POINTS_PER_STAR
	return int(points * maxf(1.0, multiplier))


static func total_seconds(room_list: Array) -> float:
	var s := 0.0
	for r: Variant in room_list:
		s += float((r as Dictionary).get("seconds", 0.0))
	return s


static func fmt_time(s: float) -> String:
	return "%d:%04.1f" % [int(s) / 60, fmod(s, 60.0)]


func _ready() -> void:
	layer = 40
	add_child(UI.dim(0.6))
	_fx = Control.new()
	_fx.size = Vector2(C.BASE_SIZE)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.draw.connect(func() -> void: Art.confetti(_fx, Rect2(Vector2.ZERO, Vector2(C.BASE_SIZE)), _t, 70))
	add_child(_fx)
	var event := LiveEvent.current()
	var mult := float(event.get("crystal_multiplier", 1.0)) if not event.is_empty() else 1.0
	var stars := 0
	for r: Variant in rooms:
		stars += int((r as Dictionary).get("stars", 0))

	var card := UI.card(Vector4(28, 16, 28, 16))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	var head := UI.pixel("DUNGEON FIXED!", 16, C.GOLD, 4)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(head)
	var total := HBoxContainer.new()
	total.alignment = BoxContainer.ALIGNMENT_CENTER
	total.add_theme_constant_override("separation", 8)
	var big_star := Control.new()
	big_star.custom_minimum_size = Vector2(34, 34)
	big_star.draw.connect(func() -> void: Art.star(big_star, Vector2(17, 18), 15.0, true, 0.6 + 0.4 * sin(_t * 3.0)))
	total.add_child(big_star)
	total.add_child(UI.pixel("%d / %d" % [stars, rooms.size() * 3], 16, C.WHITE, 3))
	col.add_child(total)
	_medals = Control.new()
	_medals.custom_minimum_size = Vector2(rooms.size() * _medal_step(), 58)
	_medals.draw.connect(_draw_medals)
	_medals.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var medal_row := CenterContainer.new()
	medal_row.add_child(_medals)
	col.add_child(medal_row)
	var line := HBoxContainer.new()
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_theme_constant_override("separation", 8)
	line.add_child(UI.pixel("TIME %s" % fmt_time(total_seconds(rooms)), 10, C.SAND_LIGHT))
	if best_time:
		line.add_child(_chip("BEST!", C.PINK))
	line.add_child(UI.pixel("   SCORE %d" % score(rooms, mult), 10, C.SAND_LIGHT))
	if best_score:
		line.add_child(_chip("BEST!", C.PINK))
	col.add_child(line)
	var chips := HBoxContainer.new()
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	chips.add_theme_constant_override("separation", 8)
	if mult > 1.0:
		chips.add_child(_chip("x%s %s" % [C.fmt_num(mult), str(event["title"]).to_upper()], C.GOLD))
	if difficulty == "hard":
		chips.add_child(_chip("HARD MODE", C.ORCHID))
	if chips.get_child_count() > 0:
		col.add_child(chips)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	var again := UI.button("PLAY AGAIN", "primary", 150)
	again.pressed.connect(func() -> void: again_requested.emit())
	var home := UI.button("HOME", "secondary", 110)
	home.pressed.connect(func() -> void: home_requested.emit())
	buttons.add_child(again)
	buttons.add_child(home)
	col.add_child(buttons)
	card.add_child(col)
	add_child(card)
	UI.center(card)
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2(0.85, 0.85)
	card.create_tween().tween_property(card, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	again.focus_neighbor_right = again.get_path_to(home)
	home.focus_neighbor_left = home.get_path_to(again)
	again.grab_focus.call_deferred()
	Sfx.play("fanfare")


## Width per room medal: 86 px, narrower when a long run would not fit on screen.
func _medal_step() -> float:
	return minf(86.0, 540.0 / maxf(1.0, rooms.size()))


func _chip(text: String, color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", C.panel_style(color, C.INK, 1, 3, Vector4(6, 2, 6, 2)))
	p.add_child(UI.pixel(text, 8, C.INK))
	return p


func _process(delta: float) -> void:
	_t += delta
	_fx.queue_redraw()
	_medals.queue_redraw()


func _draw_medals() -> void:
	var font := UI.PIXEL_FONT
	for i in rooms.size():
		var r: Dictionary = rooms[i]
		var step := _medal_step()
		var box := Rect2(i * step + 3, 0, step - 6, 56)
		_medals.draw_rect(box, Color(C.INK, 0.7))
		_medals.draw_rect(box, C.SLATE, false, 1.0)
		_medals.draw_string(font, Vector2(box.position.x, 16), "ROOM %d" % int(r.get("number", i + 1)), HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 8, C.STONE_LIGHT)
		var n := int(r.get("stars", 0))
		for s in 3:
			Art.star(_medals, Vector2(box.get_center().x - 20 + s * 20, 36), 8.0, s < n)
		_medals.draw_string(ThemeDB.fallback_font, Vector2(box.position.x, 54), fmt_time(float(r.get("seconds", 0.0))), HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 9, C.STONE)
