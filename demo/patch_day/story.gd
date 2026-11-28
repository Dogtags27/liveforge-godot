extends CanvasLayer
## A short story slideshow between rooms: an animated illustration, a speaker portrait and one line of
## dialogue per slide (story.json). Next / Enter / click advances (the first press finishes the
## typing), Skip / Esc ends it. Voice lines (audio/voice/<id>.wav, made by tools/make_voices.py with
## Gradium) play when their text still matches; otherwise cartoon talk blips do.

signal finished(skipped: bool)

const C := preload("res://demo/patch_day/pd_const.gd")
const UI := preload("res://demo/patch_day/ui.gd")
const Art := preload("res://demo/patch_day/art.gd")
const Sfx := preload("res://demo/patch_day/sfx.gd")
const STORY_PATH := "res://demo/patch_day/story.json"
const VOICE_DIR := "res://demo/patch_day/audio/voice/"
const CHARS_PER_SEC := 42.0
const PANEL := Rect2(60, 18, 520, 196)
const BOX := Rect2(60, 224, 520, 106)

static var _story: Dictionary = {}
static var _voices: Dictionary = {}

## Set before add_child.
var chapter := "intro"

var _slides: Array = []
var _index := -1
var _shown := 0.0
var _t := 0.0
var _art: Control
var _portrait: Control
var _name: Label
var _text: Label
var _next: Button
var _dots: Control
var _voice: AudioStreamPlayer
var _blip_at := 0
var _done := false


## The story file, parsed once. {} if missing.
static func story() -> Dictionary:
	if _story.is_empty() and FileAccess.file_exists(STORY_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(STORY_PATH))
		_story = parsed if parsed is Dictionary else {}
		var manifest := VOICE_DIR + "voices.json"
		if FileAccess.file_exists(manifest):
			var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest))
			_voices = m if m is Dictionary else {}
	return _story


static func has_chapter(id: String) -> bool:
	return not (story().get("chapters", {}) as Dictionary).get(id, []).is_empty()


func _ready() -> void:
	layer = 45
	_slides = (story().get("chapters", {}) as Dictionary).get(chapter, [])
	var bg := ColorRect.new()
	bg.color = C.INK
	bg.size = Vector2(C.BASE_SIZE)
	bg.gui_input.connect(_on_bg_input)
	add_child(bg)

	_art = Control.new()
	_art.position = PANEL.position
	_art.size = PANEL.size
	_art.clip_contents = true
	_art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.draw.connect(_draw_art)
	add_child(_art)
	var frame := Panel.new()
	var fsb := StyleBoxFlat.new()
	fsb.draw_center = false
	fsb.border_color = C.GOLD
	fsb.set_border_width_all(3)
	fsb.set_corner_radius_all(4)
	frame.add_theme_stylebox_override("panel", fsb)
	frame.position = PANEL.position - Vector2(3, 3)
	frame.size = PANEL.size + Vector2(6, 6)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame)

	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", C.panel_style(C.NAVY, C.STONE_LIGHT, 2, 6, Vector4(0, 0, 0, 0)))
	box.position = BOX.position
	box.size = BOX.size
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	_portrait = Control.new()
	_portrait.position = BOX.position + Vector2(12, 14)
	_portrait.size = Vector2(76, 76)
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_portrait.draw.connect(_draw_portrait)
	add_child(_portrait)
	_name = UI.pixel("", 8, C.GOLD, 3)
	_name.position = BOX.position + Vector2(104, 14)
	add_child(_name)
	_text = C.label("", 15, C.WHITE)
	_text.position = BOX.position + Vector2(104, 32)
	_text.size = Vector2(BOX.size.x - 120, 44)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_constant_override("line_spacing", 2)
	add_child(_text)
	_next = UI.button("NEXT", "primary", 120)
	_next.custom_minimum_size.y = 28
	_next.pressed.connect(_advance)
	add_child(_next)
	_next.reset_size()
	_next.position = BOX.end - _next.size - Vector2(12, 10)
	var skip := UI.button("SKIP", "ghost", 70)
	skip.pressed.connect(_skip)
	add_child(skip)
	skip.reset_size()
	skip.position = Vector2(C.BASE_SIZE.x - skip.size.x - 8, C.BASE_SIZE.y - skip.size.y - 6)
	_dots = Control.new()
	_dots.position = Vector2(PANEL.position.x, BOX.end.y + 12)
	_dots.size = Vector2(PANEL.size.x, 10)
	_dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dots.draw.connect(_draw_dots)
	add_child(_dots)
	_voice = AudioStreamPlayer.new()
	add_child(_voice)
	if _slides.is_empty():
		_finish.call_deferred(false)
		return
	_show(0)
	_next.grab_focus()


func _show(i: int) -> void:
	_index = i
	_shown = 0.0
	_blip_at = 0
	var s: Dictionary = _slides[i]
	var spk: Dictionary = (story().get("speakers", {}) as Dictionary).get(s.get("speaker", ""), {})
	_name.text = str(spk.get("name", "")).to_upper()
	_name.add_theme_color_override("font_color", Color(str(spk.get("color", "feae34"))))
	_text.text = str(s.get("text", ""))
	_text.visible_characters = 0
	_next.text = "LET'S GO!" if i == _slides.size() - 1 else "NEXT"
	_art.modulate.a = 0.0
	_art.create_tween().tween_property(_art, "modulate:a", 1.0, 0.25)
	Sfx.play("whoosh")
	_voice.stop()
	var stream := _voice_for(s)
	if stream != null and not Sfx.is_muted():
		_voice.stream = stream
		_voice.play()
	_portrait.queue_redraw()
	_dots.queue_redraw()


## The recorded line for slide `s`, only if it was generated from the same text.
func _voice_for(s: Dictionary) -> AudioStream:
	var id := str(s.get("id", ""))
	var path := VOICE_DIR + id + ".wav"
	var line: Variant = (_voices.get("lines", {}) as Dictionary).get(id)
	if not ResourceLoader.exists(path) or not (line is Dictionary):
		return null
	if str((line as Dictionary).get("sha1", "")) != str(s.get("text", "")).sha1_text():
		return null
	return load(path) as AudioStream


func _process(delta: float) -> void:
	_t += delta
	_art.queue_redraw()
	_portrait.queue_redraw()
	if _index < 0 or _done:
		return
	var total := _text.text.length()
	if _text.visible_characters < total:
		_shown += delta * CHARS_PER_SEC
		_text.visible_characters = mini(total, int(_shown))
		if not _voice.playing and _text.visible_characters >= _blip_at:
			_blip_at = _text.visible_characters + 3
			Sfx.play("talk", _pitch())


func _pitch() -> float:
	match str(_slides[_index].get("speaker", "")):
		"batty":
			return 1.8
		"warden":
			return 0.6
		"caster":
			return 1.2
		"byte":
			return 0.9
	return 1.05


func _exit_tree() -> void:
	if _voice:
		_voice.stop()
		_voice.stream = null


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_skip()
		get_viewport().set_input_as_handled()


func _on_bg_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_advance()


func _advance() -> void:
	if _done or _index < 0:
		return
	if _text.visible_characters < _text.text.length():
		_text.visible_characters = _text.text.length()
		_shown = _text.text.length()
		return
	if _index + 1 < _slides.size():
		_show(_index + 1)
	else:
		_finish(false)


func _skip() -> void:
	_finish(true)


func _finish(skipped: bool) -> void:
	if _done:
		return
	_done = true
	_voice.stop()
	_voice.stream = null
	finished.emit(skipped)


# --- Drawing --------------------------------------------------------------------------------------

func _draw_art() -> void:
	if _index < 0:
		return
	Art.scene(_art, Rect2(Vector2.ZERO, PANEL.size), str(_slides[_index].get("scene", "")), _t)


func _draw_portrait() -> void:
	if _index < 0:
		return
	var spk: Dictionary = (story().get("speakers", {}) as Dictionary).get(_slides[_index].get("speaker", ""), {})
	var col := Color(str(spk.get("color", "feae34")))
	var r := Rect2(Vector2.ZERO, _portrait.size)
	_portrait.draw_rect(r, C.INK)
	_portrait.draw_rect(r.grow(-3), col.darkened(0.55))
	_portrait.draw_rect(r, col, false, 3.0)
	var talking := _voice.playing or _text.visible_characters < _text.text.length()
	var bounce := absf(sin(_t * 14.0)) * 3.0 if talking else 0.0
	Art.sprite(_portrait, int(spk.get("tile", Art.T_WIZARD)), Vector2(38, 70 - bounce), 4.0)


func _draw_dots() -> void:
	var n := _slides.size()
	var w := n * 14.0
	for i in n:
		var p := Vector2(_dots.size.x * 0.5 - w * 0.5 + i * 14.0 + 5.0, 5.0)
		_dots.draw_circle(p, 4.0 if i == _index else 3.0, C.GOLD if i <= _index else C.SLATE)
