extends Node2D
## Tiny pixel-particle system (bursts, rings and floating words) drawn in one _draw call. Capped,
## allocation-light.

const C := preload("res://demo/patch_day/pd_const.gd")
const MAX_PARTICLES := 400

var _p: Array[Dictionary] = []
var _rings: Array[Dictionary] = []
var _texts: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	z_index = 20
	_rng.seed = 7


func burst(pos: Vector2, color: Color, count := 14, speed := 120.0, life := 0.45, size := 2.0) -> void:
	for i in count:
		if _p.size() >= MAX_PARTICLES:
			_p.pop_front()
		var dir := Vector2.from_angle(_rng.randf() * TAU)
		_p.append({
			"pos": pos, "vel": dir * speed * _rng.randf_range(0.4, 1.0),
			"life": life * _rng.randf_range(0.6, 1.0), "max": life, "color": color, "size": size,
		})


func ring(pos: Vector2, color: Color, radius := 28.0, life := 0.35) -> void:
	_rings.append({"pos": pos, "color": color, "radius": radius, "life": life, "max": life})


## A short word that floats up from `pos` and fades ("CHECKPOINT", "GATES OPEN").
func text(pos: Vector2, words: String, color: Color, life := 1.1) -> void:
	_texts.append({"pos": pos, "text": words, "color": color, "life": life, "max": life})


func _process(delta: float) -> void:
	if _p.is_empty() and _rings.is_empty() and _texts.is_empty():
		return
	var keep: Array[Dictionary] = []
	for p in _p:
		p["life"] -= delta
		if p["life"] > 0.0:
			p["pos"] += p["vel"] * delta
			p["vel"] *= 1.0 - minf(1.0, delta * 5.0)
			keep.append(p)
	_p = keep
	var keep_r: Array[Dictionary] = []
	for r in _rings:
		r["life"] -= delta
		if r["life"] > 0.0:
			keep_r.append(r)
	_rings = keep_r
	var keep_t: Array[Dictionary] = []
	for t in _texts:
		t["life"] -= delta
		if t["life"] > 0.0:
			keep_t.append(t)
	_texts = keep_t
	queue_redraw()


func _draw() -> void:
	for r in _rings:
		var k: float = 1.0 - r["life"] / r["max"]
		var c: Color = r["color"]
		draw_arc(r["pos"], r["radius"] * (0.3 + 0.7 * k), 0.0, TAU, 24, Color(c, 1.0 - k), 2.0)
	for p in _p:
		var c: Color = p["color"]
		var a: float = clampf(p["life"] / p["max"] * 1.5, 0.0, 1.0)
		var s: float = p["size"]
		var pos: Vector2 = p["pos"]
		draw_rect(Rect2(pos.round() - Vector2(s, s) * 0.5, Vector2(s, s)), Color(c, a))
	var font := ThemeDB.fallback_font
	for t in _texts:
		var k: float = 1.0 - t["life"] / t["max"]
		var words: String = t["text"]
		var w := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var at: Vector2 = (t["pos"] + Vector2(-w * 0.5, -24.0 - 16.0 * k)).round()
		var a := clampf((1.0 - k) * 2.5, 0.0, 1.0)
		draw_string_outline(font, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 4, Color(C.INK, a))
		draw_string(font, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(t["color"], a))
