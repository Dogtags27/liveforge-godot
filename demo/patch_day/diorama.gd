extends Control
## The home screen's living panorama (Patch Day's answer to Minecraft's spinning menu world): a long
## dungeon hall that pans slowly and loops. Torches flicker, the knight strolls past, a slime hops
## after him, bats flap overhead, the Warden snores, a mimic chest chomps, and dust drifts up. A darker
## foreground layer moves faster for depth.

const C := preload("res://demo/patch_day/pd_const.gd")
const Art := preload("res://demo/patch_day/art.gd")

const CELL := 32.0
const WORLD_W := 1600.0
const PAN_SPEED := 16.0
const WALL_TOP := 118.0
const FLOOR_Y := 246.0

var _t := 0.0


func _ready() -> void:
	size = Vector2(C.BASE_SIZE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


## World x → screen x, wrapped so the hall loops. `parallax` > 1 moves faster (foreground).
func _sx(world_x: float, parallax := 1.0) -> float:
	var x := world_x - _t * PAN_SPEED * parallax
	return fposmod(x + 80.0, WORLD_W) - 80.0


func _draw() -> void:
	var w := float(C.BASE_SIZE.x)
	var h := float(C.BASE_SIZE.y)
	# Ceiling darkness.
	draw_rect(Rect2(0, 0, w, WALL_TOP), C.INK)
	for i in 6:
		draw_rect(Rect2(0, WALL_TOP - 18 + i * 3, w, 3), Color(C.NAVY, 0.15 * i))
	# Back wall: tiles scroll with the pan (offset within one cell).
	var off := fposmod(_t * PAN_SPEED, CELL)
	var first := int(floor(_t * PAN_SPEED / CELL))
	for c in int(w / CELL) + 2:
		var col := first + c
		for r in 4:
			var x := c * CELL - off
			var y := WALL_TOP + r * CELL
			var hsh := absi(hash(Vector2i(col, r))) % 40
			var index := Art.T_BRICK
			if r == 1 and col % 9 == 4:
				index = Art.T_BANNER
			elif r == 2 and col % 13 == 8:
				index = Art.T_STATUE_DROOL if col % 2 else Art.T_STATUE
			elif r == 3 and hsh == 0:
				index = Art.T_GRATE
			Art.tile(self, index, Rect2(x, y, CELL, CELL))
	draw_rect(Rect2(0, FLOOR_Y - 3, w, 3), Color(C.INK, 0.6))
	# Floor.
	for c in int(w / CELL) + 2:
		var col := first + c
		for r in 4:
			var hsh := absi(hash(Vector2i(col, r + 50))) % 100
			var index := Art.T_RUBBLE if hsh < 3 else (Art.T_FLOOR_SPECK if hsh < 30 else Art.T_FLOOR)
			Art.tile(self, index, Rect2(c * CELL - off, FLOOR_Y + r * CELL, CELL, CELL))
	draw_rect(Rect2(0, FLOOR_Y, w, 8), Color(C.INK, 0.22))
	# Torches along the wall.
	for i in 8:
		var tx := _sx(i * 200.0 + 60.0)
		if tx > -40 and tx < w + 40:
			Art.torch(self, Vector2(tx, FLOOR_Y - 44), _t)
	# Props and sleepers.
	_prop(Art.T_BARREL, 260.0, 1.0)
	_prop(Art.T_BARREL, 292.0, 0.9)
	_prop(Art.T_CHEST, 720.0, 1.0)
	_prop(Art.T_GRAVE, 1180.0, 1.0)
	var mimic_x := _sx(980.0)
	var chomp := absf(sin(_t * 3.0)) * 4.0
	Art.shadow(self, Vector2(mimic_x, FLOOR_Y + 40), 18.0)
	Art.sprite(self, Art.T_MIMIC, Vector2(mimic_x, FLOOR_Y + 40 - chomp), 3.0)
	var warden_x := _sx(1400.0)
	Art.shadow(self, Vector2(warden_x, FLOOR_Y + 48), 34.0)
	Art.sprite(self, Art.T_WARDEN, Vector2(warden_x, FLOOR_Y + 48 + sin(_t * 1.6) * 1.5), 5.0)
	var z := fmod(_t * 0.4, 1.0)
	Art.mark(self, Vector2(warden_x + 30, FLOOR_Y - 40 - z * 20), "z", 14, Color(C.STONE_LIGHT, 1.0 - z))
	Art.mark(self, Vector2(warden_x + 44, FLOOR_Y - 56 - z * 20), "z", 11, Color(C.STONE_LIGHT, (1.0 - z) * 0.7))
	var caster_x := _sx(540.0)
	Art.shadow(self, Vector2(caster_x, FLOOR_Y + 30), 16.0)
	Art.sprite(self, Art.T_CASTER, Vector2(caster_x, FLOOR_Y + 30), 3.0)
	# The knight strolls right (faster than the pan), a slime hops after him.
	var walk := fposmod(_t * 46.0, WORLD_W)
	var knight_x := _sx(walk + 300.0)
	var step := absf(sin(_t * 9.0))
	Art.shadow(self, Vector2(knight_x, FLOOR_Y + 76), 16.0)
	Art.sprite(self, Art.T_KNIGHT, Vector2(knight_x, FLOOR_Y + 76 - step * 3.0), 3.0)
	var slime_x := _sx(walk + 230.0)
	var hop := absf(sin(_t * 5.0))
	Art.shadow(self, Vector2(slime_x, FLOOR_Y + 80), 14.0 - hop * 4.0)
	Art.sprite(self, Art.T_SLIME, Vector2(slime_x, FLOOR_Y + 80 - hop * 14.0), 3.0)
	# Bats.
	for i in 3:
		var bx := _sx(i * 530.0 + fposmod(_t * 70.0, WORLD_W), 1.0)
		var by := 150.0 + i * 22.0 + sin(_t * 4.0 + i * 2.0) * 10.0
		var flap := 0.8 + 0.2 * absf(sin(_t * 14.0 + i))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		Art.sprite(self, Art.T_BAT, Vector2(bx, by), 2.5 * flap)
	# Dust motes drifting up through the torchlight.
	for i in 40:
		var hh := float(absi(hash(i * 3571)) % 1000) / 1000.0
		var px := fposmod(hh * 1300.0 - _t * (8.0 + hh * 10.0), w)
		var py := h - fposmod(_t * (6.0 + hh * 12.0) + hh * h, h)
		draw_rect(Rect2(px, py, 2, 2), Color(C.SAND_LIGHT, 0.15 + hh * 0.25))
	# Foreground pillars (parallax) and a soft vignette.
	for i in 3:
		var fx := _sx(i * 560.0 + 120.0, 1.7)
		var shade := Color(0.32, 0.27, 0.36)
		Art.tile(self, Art.T_PILLAR_TOP, Rect2(fx - 32, h - 192, 64, 64), shade)
		Art.tile(self, Art.T_PILLAR, Rect2(fx - 32, h - 128, 64, 64), shade)
		Art.tile(self, Art.T_PILLAR, Rect2(fx - 32, h - 64, 64, 64), shade)
	for i in 10:
		var a := 0.05 * (10 - i)
		draw_rect(Rect2(0, h - (i + 1) * 6, w, 6), Color(C.INK, a))
		draw_rect(Rect2(i * 5, 0, 5, h), Color(C.INK, a * 0.8))
		draw_rect(Rect2(w - (i + 1) * 5, 0, 5, h), Color(C.INK, a * 0.8))


func _prop(index: int, world_x: float, s: float) -> void:
	var x := _sx(world_x)
	if x < -60 or x > C.BASE_SIZE.x + 60:
		return
	Art.shadow(self, Vector2(x, FLOOR_Y + 36), 14.0 * s)
	Art.sprite(self, index, Vector2(x, FLOOR_Y + 36), 3.0 * s)
