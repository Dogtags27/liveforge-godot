extends CanvasLayer
## Phone-browser comforts for Patch Day (a landscape game):
##  - "Turn your phone sideways": covers the game while the screen is taller than it is wide, and
##    tells main.gd so it can pause.
##  - "Play full screen?": asked once per visit, on the home screen of a phone browser. Where the
##    browser supports it (Android Chrome and others), one tap goes full screen, locks landscape and
##    keeps the screen awake. iPhone Safari has no full-screen API, so it shows how to add the game
##    to the home screen instead, which opens it full screen.

signal portrait_changed(portrait: bool)

const C := preload("res://demo/patch_day/pd_const.gd")
const UI := preload("res://demo/patch_day/ui.gd")
const Web := preload("res://demo/patch_day/web.gd")

static var _asked := false

var portrait := false
var _rotate: Control
var _offer: Control
var _t := 0.0


## Pure: portrait means clearly taller than wide (a square-ish tablet counts as landscape).
static func is_portrait(window_size: Vector2i) -> bool:
	return window_size.y > int(window_size.x * 1.05)


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rotate = Control.new()
	_rotate.size = Vector2(C.BASE_SIZE)
	_rotate.mouse_filter = Control.MOUSE_FILTER_STOP
	_rotate.draw.connect(_draw_rotate)
	_rotate.visible = false
	add_child(_rotate)
	get_window().size_changed.connect(_check)
	_check()


func _process(delta: float) -> void:
	_t += delta
	if _rotate.visible:
		_rotate.queue_redraw()


func _check() -> void:
	var p := (Web.is_mobile() and is_portrait(get_window().size)) or C.has_user_flag("--force-portrait")
	if p == portrait:
		return
	portrait = p
	_rotate.visible = p
	portrait_changed.emit(p)


func _draw_rotate() -> void:
	_rotate.draw_rect(Rect2(Vector2.ZERO, Vector2(C.BASE_SIZE)), C.INK)
	var c := Vector2(C.BASE_SIZE.x * 0.5, 130)
	# A phone that turns sideways, again and again.
	var k := clampf(fmod(_t, 2.4) / 1.2, 0.0, 1.0)
	var angle := lerpf(0.0, -PI / 2.0, k * k * (3.0 - 2.0 * k))
	_rotate.draw_set_transform(c, angle, Vector2.ONE)
	_rotate.draw_rect(Rect2(-34, -60, 68, 120), C.STONE_LIGHT)
	_rotate.draw_rect(Rect2(-29, -50, 58, 96), C.NAVY)
	_rotate.draw_texture_rect_region(C.TILES, Rect2(-16, -22, 32, 32), C.tile_region(C.T_PLAYER))
	_rotate.draw_circle(Vector2(0, 53), 3.0, C.SLATE)
	_rotate.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var font := UI.PIXEL_FONT
	for line: Array in [["TURN YOUR PHONE", 24, C.GOLD, 238], ["SIDEWAYS!", 24, C.GOLD, 272], ["Patch Day plays in landscape.", 16, C.STONE_LIGHT, 312]]:
		var w := font.get_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, line[1]).x
		var at := Vector2((C.BASE_SIZE.x - w) * 0.5, line[3])
		_rotate.draw_string_outline(font, at, line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, line[1], 6, C.INK)
		_rotate.draw_string(font, at, line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, line[1], line[2])


## Called by main.gd when the home screen appears. Shows the full-screen offer once per visit.
func offer_fullscreen() -> void:
	var forced := C.has_user_flag("--force-offer")   # QA renders only
	if not forced and (_asked or not Web.is_mobile() or not Web.is_web() or Web.is_standalone() or Web.is_fullscreen()):
		return
	_asked = true
	_offer = Control.new()
	_offer.size = Vector2(C.BASE_SIZE)
	_offer.add_child(UI.dim(0.65))
	var card := UI.card(Vector4(24, 16, 24, 16))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	var can := Web.can_fullscreen()
	var head := UI.pixel("PLAY FULL SCREEN?" if can else "FULL SCREEN ON IPHONE", 12, C.GOLD, 4)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(head)
	var body := C.label("Bigger, comfier, no browser bars." if can
			else "Tap Share, then \"Add to Home Screen\".\nOpen Patch Day from your home screen!", 14, C.STONE_LIGHT)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(body)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	var buttons: Array = []
	if can:
		var yes := UI.button("FULL SCREEN", "primary", 160)
		yes.pressed.connect(func() -> void:
			Web.set_fullscreen(true)
			Web.keep_awake()
			_close_offer())
		buttons.append(yes)
		var no := UI.button("NOT NOW", "secondary", 120)
		no.pressed.connect(_close_offer)
		buttons.append(no)
	else:
		var ok := UI.button("GOT IT", "primary", 140)
		ok.pressed.connect(_close_offer)
		buttons.append(ok)
	for b: Button in buttons:
		row.add_child(b)
	col.add_child(row)
	card.add_child(col)
	_offer.add_child(card)
	add_child(_offer)
	move_child(_offer, 0)
	UI.center(card)
	(buttons[0] as Button).grab_focus.call_deferred()


func _close_offer() -> void:
	if _offer:
		_offer.queue_free()
		_offer = null
