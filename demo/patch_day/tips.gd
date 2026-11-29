extends CanvasLayer
## "NEW!" card for rooms 2+: the first time something new comes on screen (an enemy, a pad, a gate, a
## potion, a room that's dark or collapsing), room.gd freezes the room and shows this card: an icon,
## a name and one short line per new thing (up to MAX_ROWS). It closes by itself after a moment, or
## sooner on any key, click or tap. Each tip shows once per device (Progress "tips_seen").
## Room 1 never shows tips: it hosts the onboarding experiment and must not teach anything.

signal closed

const C := preload("res://demo/patch_day/pd_const.gd")
const UI := preload("res://demo/patch_day/ui.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const MAX_ROWS := 4
const BASE_SEC := 2.6
const PER_ROW_SEC := 0.9
## Ignore input this long after opening, so a held key or tap doesn't close it unread.
const LOCK_SEC := 0.45

## id -> title, line, and the tile to show (-1: drawn by _draw_icon).
const TIPS := {
	"dark": {"title": "BLACKOUT", "text": "You can only see near your torch. The minimap still shows the crystals.", "tile": -1},
	"collapse": {"title": "COLLAPSE", "text": "The dungeon is falling apart behind you. Keep moving right!", "tile": -1},
	"tall": {"title": "THE SPIRE", "text": "This room goes up. Climb to the portal at the top.", "tile": -1},
	"bat": {"title": "BATS", "text": "They fly in straight lines. Cross right behind them.", "tile": 120},
	"slime": {"title": "SLIMES", "text": "Slow, but they follow you anywhere.", "tile": 108},
	"caster": {"title": "CASTERS", "text": "They shoot when they can see you. Hide behind walls.", "tile": 111},
	"warden": {"title": "THE WARDEN", "text": "He charges in a line. Make him hit a wall, then dodge his bolts.", "tile": 109},
	"ghost": {"title": "GHOSTS", "text": "They float through walls. Keep moving.", "tile": 121},
	"spikes": {"title": "TIMED SPIKES", "text": "They shake, then pop up. Cross while they're down.", "tile": 41},
	"heart": {"title": "HEART POTION", "text": "Heals one heart when you're hurt.", "tile": 115},
	"sprint": {"title": "SPRINT POTION", "text": "Run much faster for 5 seconds. It comes back later.", "tile": 114},
	"boost": {"title": "BOOST PADS", "text": "They fling you along the arrows. You can't walk against them.", "tile": -1},
	"gate": {"title": "LEVERS & GATES", "text": "Step on a lever to flip every gate in the room.", "tile": -1},
	"checkpoint": {"title": "CHECKPOINTS", "text": "Touch a flag: if you fall, you come back there.", "tile": -1},
}

## Tip ids to show, in order (set before add_child).
var ids: Array[String] = []

var _t := 0.0
var _total := BASE_SEC
var _done := false
var _bar: Control


## The tips in `wanted` this device hasn't seen yet (order kept). Pure, for tests.
static func unseen(wanted: Array, seen: Array) -> Array[String]:
	var out: Array[String] = []
	for id: Variant in wanted:
		if TIPS.has(id) and not seen.has(id) and not out.has(id):
			out.append(str(id))
	return out


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	ids = ids.slice(0, MAX_ROWS)
	_total = BASE_SEC + PER_ROW_SEC * maxf(0.0, ids.size() - 1)
	add_child(UI.dim(0.35))
	var card := UI.card(Vector4(16, 10, 16, 10))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	var head := UI.pixel("NEW!", 10, C.GOLD, 3)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(head)
	for id in ids:
		var tip: Dictionary = TIPS[id]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var icon := Control.new()
		icon.custom_minimum_size = Vector2(34, 34)
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.draw.connect(_draw_icon.bind(icon, id, int(tip["tile"])))
		row.add_child(icon)
		var words := VBoxContainer.new()
		words.add_theme_constant_override("separation", 2)
		words.add_child(UI.pixel(str(tip["title"]), 8, C.GOLD))
		var line := C.label(str(tip["text"]), 11, C.WHITE)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.custom_minimum_size = Vector2(270, 0)
		words.add_child(line)
		row.add_child(words)
		col.add_child(row)
	_bar = Control.new()
	_bar.custom_minimum_size = Vector2(0, 12)
	_bar.draw.connect(_draw_bar)
	col.add_child(_bar)
	card.add_child(col)
	add_child(card)
	UI.center(card)
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2(0.9, 0.9)
	card.create_tween().tween_property(card, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Sfx.play("patch")


func _process(delta: float) -> void:
	_t += delta
	_bar.queue_redraw()
	if _t >= _total:
		_close()


func _input(event: InputEvent) -> void:
	if _t < LOCK_SEC or _done:
		return
	var press: bool = (event is InputEventKey and event.pressed and not event.echo) \
		or (event is InputEventMouseButton and event.pressed) \
		or (event is InputEventScreenTouch and event.pressed) \
		or (event is InputEventJoypadButton and event.pressed)
	if press:
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	if _done:
		return
	_done = true
	closed.emit()
	queue_free()


func _draw_bar() -> void:
	var w := _bar.size.x
	var k := clampf(1.0 - _t / _total, 0.0, 1.0)
	_bar.draw_rect(Rect2(0, 8, w, 3), Color(C.SLATE, 0.8))
	_bar.draw_rect(Rect2(0, 8, w * k, 3), C.GOLD)
	var hint := "TAP OR PRESS ANY KEY"
	var font := UI.PIXEL_FONT
	var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
	_bar.draw_string(font, Vector2((w - hw) * 0.5, 5), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color(C.STONE_LIGHT, 0.7))


func _draw_icon(ci: Control, id: String, tile: int) -> void:
	var r := Rect2(Vector2.ZERO, ci.size)
	ci.draw_rect(r, Color(C.INK, 0.8))
	ci.draw_rect(r, Color(C.STONE_LIGHT, 0.4), false, 1.0)
	var c := r.get_center()
	if tile >= 0:
		ci.draw_texture_rect_region(C.TILES, Rect2(c - Vector2(16, 16), Vector2(32, 32)), C.tile_region(tile))
		return
	match id:
		"boost":
			ci.draw_rect(Rect2(2, 10, 30, 14), Color(C.NAVY, 0.9))
			for k in 2:
				var x := 9.0 + k * 10.0
				ci.draw_polyline(PackedVector2Array([Vector2(x, 11), Vector2(x + 6, 17), Vector2(x, 23)]), C.GOLD, 2.5)
		"gate":
			ci.draw_rect(Rect2(4, 4, 26, 4), C.SLATE)
			for k in 4:
				ci.draw_rect(Rect2(6 + k * 6, 8, 3, 22), C.STONE_LIGHT)
		"checkpoint":
			ci.draw_rect(Rect2(c.x - 1, 6, 2, 24), C.STONE_LIGHT)
			ci.draw_colored_polygon(PackedVector2Array([Vector2(c.x + 1, 6), Vector2(c.x + 13, 10), Vector2(c.x + 1, 15)]), C.GOLD)
		"dark":
			ci.draw_rect(r.grow(-1), Color(0.05, 0.04, 0.08))
			ci.draw_circle(c, 9.0, Color(C.SAND_LIGHT, 0.35))
			ci.draw_circle(c, 5.0, Color(C.GOLD, 0.8))
		"collapse":
			for k in 5:
				var p := Vector2(5 + k * 6, 8 + (k * 7) % 18)
				ci.draw_rect(Rect2(p, Vector2(5, 5)), C.STONE if k % 2 else C.BROWN)
			ci.draw_rect(Rect2(2, 26, 30, 4), C.INK)
		"tall":
			ci.draw_polyline(PackedVector2Array([Vector2(c.x - 7, 22), Vector2(c.x, 10), Vector2(c.x + 7, 22)]), C.GOLD, 3.0)
			ci.draw_rect(Rect2(c.x - 1.5, 10, 3, 18), C.GOLD)
