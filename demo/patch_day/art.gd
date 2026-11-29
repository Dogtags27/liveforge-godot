extends RefCounted
## Drawing helpers for Patch Day's menus and story slides, built from the Kenney Tiny Dungeon tiles
## (CC0) plus a few vector props (torches, gems, bolts, speech marks), so every screen shares the
## in-game art style. All functions draw onto a CanvasItem inside its _draw().

const C := preload("res://demo/patch_day/pd_const.gd")

const T_WIZARD := 84
const T_KNIGHT := 96
const T_CRAB := 110
const T_SLIME := 108
const T_BAT := 120
const T_WARDEN := 109
const T_CASTER := 111
const T_GHOST := 121
const T_POTION_GREEN := 114
const T_BRICK := 40
const T_BANNER := 29
const T_GRATE := 28
const T_STATUE := 19
const T_STATUE_DROOL := 20
const T_FOUNTAIN := 8
const T_DOOR_L := 46
const T_DOOR_R := 47
const T_PILLAR_TOP := 6
const T_PILLAR := 18
const T_BARREL := 82
const T_CHEST := 89
const T_MIMIC := 92
const T_GRAVE := 65
const T_SKULLS := 24
const T_FLOOR := 48
const T_FLOOR_SPECK := 49
const T_RUBBLE := 42


## A tile drawn with its bottom-centre at `foot` (characters stand on their feet).
static func sprite(ci: CanvasItem, tile: int, foot: Vector2, scale: float, flip := false, tint := Color.WHITE) -> void:
	var s := C.TILE * scale
	var rect := Rect2(foot.x - s * 0.5, foot.y - s, s, s)
	if flip:
		ci.draw_set_transform(Vector2(foot.x * 2.0, 0), 0.0, Vector2(-1, 1))
		rect.position.x = foot.x - s * 0.5
	ci.draw_texture_rect_region(C.TILES, rect, C.tile_region(tile), tint)
	if flip:
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## A tile filling `rect` (for walls, floors and props).
static func tile(ci: CanvasItem, index: int, rect: Rect2, tint := Color.WHITE) -> void:
	ci.draw_texture_rect_region(C.TILES, rect, C.tile_region(index), tint)


static func shadow(ci: CanvasItem, foot: Vector2, w: float) -> void:
	ci.draw_set_transform(foot, 0.0, Vector2(1.0, 0.35))
	ci.draw_circle(Vector2.ZERO, w, Color(C.INK, 0.4))
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## A wall of bricks from y0 to y1 across [x0, x1), with a stone rim on top. `cell` = tile size on screen.
static func wall(ci: CanvasItem, x0: float, x1: float, y0: float, y1: float, cell: float, seed_value := 0) -> void:
	var cols := ceili((x1 - x0) / cell)
	var rows := ceili((y1 - y0) / cell)
	for r in rows:
		for c in cols:
			var h := absi(hash(Vector2i(c + seed_value, r))) % 23
			var index := T_BRICK
			if r == rows - 1 and h == 0:
				index = T_GRATE
			tile(ci, index, Rect2(x0 + c * cell, y0 + r * cell, cell, cell))
	ci.draw_rect(Rect2(x0, y1 - 3, x1 - x0, 3), Color(C.INK, 0.6))


static func floor_tiles(ci: CanvasItem, x0: float, x1: float, y0: float, y1: float, cell: float, seed_value := 0) -> void:
	var cols := ceili((x1 - x0) / cell)
	var rows := ceili((y1 - y0) / cell)
	for r in rows:
		for c in cols:
			var h := absi(hash(Vector2i(c + seed_value, r + 99))) % 100
			var index := T_RUBBLE if h < 3 else (T_FLOOR_SPECK if h < 30 else T_FLOOR)
			tile(ci, index, Rect2(x0 + c * cell, y0 + r * cell, cell, cell))
	ci.draw_rect(Rect2(x0, y0, x1 - x0, 6), Color(C.INK, 0.25))


## A wall torch with a flickering flame and warm glow. `sneeze` (0..1) puffs it out to the side.
static func torch(ci: CanvasItem, pos: Vector2, t: float, scale := 1.0, sneeze := 0.0) -> void:
	var flick := 0.5 + 0.5 * sin(t * 13.0 + pos.x) * sin(t * 7.3 + pos.y)
	ci.draw_circle(pos + Vector2(0, -8) * scale, (26.0 + flick * 5.0) * scale, Color(C.GOLD, 0.07 + flick * 0.04))
	ci.draw_circle(pos + Vector2(0, -8) * scale, (14.0 + flick * 3.0) * scale, Color(C.GOLD, 0.10))
	ci.draw_rect(Rect2(pos + Vector2(-2, -2) * scale, Vector2(4, 12) * scale), C.BROWN)
	ci.draw_rect(Rect2(pos + Vector2(-4, -4) * scale, Vector2(8, 3) * scale), C.SLATE)
	var lean := sneeze * 10.0
	var tip := pos + Vector2(lean, -16.0 - flick * 3.0) * scale
	var outer := PackedVector2Array([pos + Vector2(-5, -4) * scale, tip, pos + Vector2(5, -4) * scale])
	ci.draw_colored_polygon(outer, C.RED.lerp(C.GOLD, 0.3))
	ci.draw_colored_polygon(PackedVector2Array([pos + Vector2(-3, -4) * scale, pos.lerp(tip, 0.7), pos + Vector2(3, -4) * scale]), C.GOLD)
	if sneeze > 0.05:
		for i in 3:
			var p := pos + Vector2(14 + i * 7, -14 - i * 3) * scale * sneeze
			ci.draw_circle(p, (3.0 - i * 0.6) * scale, Color(C.STONE_LIGHT, 0.6 * sneeze))


## The crystal gem (same drawing as in the rooms), centred on `o`.
static func gem(ci: CanvasItem, o: Vector2, s: float, t: float) -> void:
	var pulse := 0.5 + 0.5 * sin(t * 4.0)
	ci.draw_circle(o, (15.0 + pulse * 3.0) * s, Color(C.CYAN, 0.12))
	var top := o + Vector2(0, -11) * s
	var right := o + Vector2(7, -2) * s
	var bottom := o + Vector2(0, 10) * s
	var left := o + Vector2(-7, -2) * s
	var mid := o + Vector2(0, -2) * s
	ci.draw_colored_polygon(PackedVector2Array([top, right, bottom, left]), C.BLUE)
	ci.draw_colored_polygon(PackedVector2Array([top, mid, left]), C.CYAN)
	ci.draw_colored_polygon(PackedVector2Array([top, right, mid]), Color("8ff8ff"))
	ci.draw_polyline(PackedVector2Array([top, right, bottom, left, top]), C.INK, 2.0 * s)


static func bolt(ci: CanvasItem, o: Vector2, s: float, t: float) -> void:
	var pulse := 0.5 + 0.5 * sin(t * 18.0)
	ci.draw_circle(o, (10.0 + pulse * 1.5) * s, Color(C.ORCHID, 0.25))
	ci.draw_circle(o, 5.5 * s, C.PINK)
	ci.draw_circle(o, 5.5 * s, C.INK, false, 1.5 * s)
	ci.draw_circle(o + Vector2(-1.5, -1.5) * s, 2.0 * s, C.WHITE)


## A sparkle cross that twinkles.
static func sparkle(ci: CanvasItem, o: Vector2, s: float, t: float, color := C.WHITE) -> void:
	var k := 0.5 + 0.5 * sin(t * 6.0 + o.x * 0.1)
	var r := (2.0 + 4.0 * k) * s
	ci.draw_line(o - Vector2(r, 0), o + Vector2(r, 0), Color(color, 0.9), 2.0)
	ci.draw_line(o - Vector2(0, r), o + Vector2(0, r), Color(color, 0.9), 2.0)


## A chunky five-point star: gold when earned, a dark socket when not.
static func star(ci: CanvasItem, o: Vector2, r: float, earned: bool, glow := 0.0) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI / 2.0 + PI * i / 5.0
		var rr := r if i % 2 == 0 else r * 0.45
		pts.append(o + Vector2(cos(a), sin(a)) * rr)
	if earned and glow > 0.0:
		# Twinkles around an earned star (a soft disc reads as grey on dark panels).
		for i in 3:
			var a := -PI * 0.75 + i * PI * 0.75 + sin(glow * 3.0 + i) * 0.2
			var k := 0.5 + 0.5 * sin(glow * 6.0 + i * 2.1)
			var p := o + Vector2(cos(a), sin(a)) * r * 1.45
			ci.draw_line(p - Vector2(2.0 + k * 2.0, 0), p + Vector2(2.0 + k * 2.0, 0), Color(C.SAND_LIGHT, 0.5 + 0.5 * k), 1.5)
			ci.draw_line(p - Vector2(0, 2.0 + k * 2.0), p + Vector2(0, 2.0 + k * 2.0), Color(C.SAND_LIGHT, 0.5 + 0.5 * k), 1.5)
	var outline := pts.duplicate()
	for i in outline.size():
		outline[i] = o + (outline[i] - o) * 1.18
	ci.draw_colored_polygon(outline, C.INK)
	ci.draw_colored_polygon(pts, C.GOLD if earned else C.SLATE.darkened(0.3))
	if earned:
		var shine := PackedVector2Array([pts[0], pts[1], o, pts[9]])
		ci.draw_colored_polygon(shine, Color(C.SAND_LIGHT, 0.65))


## Little dizzy stars orbiting `o`.
static func dizzy(ci: CanvasItem, o: Vector2, r: float, t: float) -> void:
	for i in 3:
		var a := t * 4.0 + TAU * i / 3.0
		sparkle(ci, o + Vector2(cos(a) * r, sin(a) * r * 0.35), 1.0, t + i, C.GOLD)


## "!" / "?" / "zzz" / "#@!" marks above a character.
static func mark(ci: CanvasItem, o: Vector2, text: String, size: int, color: Color, t := 0.0) -> void:
	var font := ThemeDB.fallback_font
	var at := o + Vector2(-120, sin(t * 6.0) * 2.0)   # centred in a 240 px box
	ci.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, 240, size, 6, C.INK)
	ci.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, 240, size, color)


## Confetti falling across `rect`.
static func confetti(ci: CanvasItem, rect: Rect2, t: float, count := 46) -> void:
	var colors := [C.GOLD, C.CYAN, C.PINK, C.ORCHID, C.SAND_LIGHT, C.WHITE]
	for i in count:
		var h := float(absi(hash(i * 7919)) % 1000) / 1000.0
		var speed := 30.0 + h * 50.0
		var x := rect.position.x + fmod(h * 997.0 + sin(t * (1.0 + h) + i) * 12.0, rect.size.x)
		var y := rect.position.y + fmod(t * speed + h * rect.size.y, rect.size.y)
		var w := 2.0 + h * 3.0
		ci.draw_rect(Rect2(x, y, w, w * (0.5 + 0.5 * absf(sin(t * 5.0 + i)))), colors[i % colors.size()])


## A dungeon backdrop for a story panel: wall top half, floor bottom half, torches, vignette.
static func backdrop(ci: CanvasItem, rect: Rect2, t: float, cell := 32.0, seed_value := 0, torches := true) -> void:
	var floor_y := rect.position.y + rect.size.y * 0.62
	wall(ci, rect.position.x, rect.end.x, rect.position.y, floor_y, cell, seed_value)
	floor_tiles(ci, rect.position.x, rect.end.x, floor_y, rect.end.y, cell, seed_value)
	if torches:
		var n := maxi(2, int(rect.size.x / 180.0))
		for i in n:
			torch(ci, Vector2(rect.position.x + rect.size.x * (i + 0.5) / n, floor_y - cell * 0.9), t)


# --- Story scenes ------------------------------------------------------------------------------------

## Draws one story illustration in `rect`. Scenes match "scene" in story.json.
static func scene(ci: CanvasItem, rect: Rect2, id: String, t: float) -> void:
	var floor_y := rect.position.y + rect.size.y * 0.62
	var cx := rect.get_center().x
	var foot := floor_y + rect.size.y * 0.22
	var bob := absf(sin(t * 5.0)) * 3.0
	match id:
		"panic":
			backdrop(ci, rect, t, 32.0, 3)
			# A scroll that reads "UPDATE! (Friday 5pm)" flapping on the wall.
			var scroll := Rect2(cx + 40, rect.position.y + 26, 130, 54)
			ci.draw_rect(scroll, C.SAND_LIGHT)
			ci.draw_rect(scroll, C.INK, false, 2.0)
			mark(ci, scroll.position + Vector2(65, 24), "UPDATE!", 15, C.RED)
			mark(ci, scroll.position + Vector2(65, 44), "Friday 5pm", 11, C.INK)
			shadow(ci, Vector2(cx - 60, foot), 24.0)
			sprite(ci, T_WIZARD, Vector2(cx - 60, foot - absf(sin(t * 9.0)) * 14.0), 6.0)
			mark(ci, Vector2(cx - 60, foot - 120 - absf(sin(t * 9.0)) * 14.0), "!!", 28, C.GOLD, t)
		"buggy":
			backdrop(ci, rect, t, 32.0, 5, false)
			for i in 3:
				var x := rect.position.x + rect.size.x * (i + 0.5) / 3.0
				torch(ci, Vector2(x, floor_y - 30), t, 1.3, clampf(sin(t * 3.0 + i * 2.0), 0.0, 1.0))
			# Glitch bars: the dungeon is "buggy".
			for i in 5:
				var gy := rect.position.y + fmod(t * 60.0 + i * 47.0, rect.size.y)
				ci.draw_rect(Rect2(rect.position.x, gy, rect.size.x, 3), Color(C.CYAN if i % 2 else C.PINK, 0.25))
			sprite(ci, T_BAT, Vector2(cx + 70, rect.position.y + 90), 4.0, false, Color.WHITE)
			ci.draw_set_transform(Vector2(cx + 140, rect.position.y + 60), PI, Vector2.ONE)
			sprite(ci, T_BAT, Vector2.ZERO, 4.0)
			ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			shadow(ci, Vector2(cx - 100, foot), 24.0)
			sprite(ci, T_WIZARD, Vector2(cx - 100, foot), 6.0)
			mark(ci, Vector2(cx - 100, foot - 112), "?!", 24, C.GOLD, t)
		"hero":
			backdrop(ci, rect, t, 32.0, 7)
			ci.draw_circle(Vector2(cx + 40, foot - 50), 80.0, Color(C.GOLD, 0.06 + 0.03 * sin(t * 2.0)))
			shadow(ci, Vector2(cx + 40, foot), 28.0)
			sprite(ci, T_KNIGHT, Vector2(cx + 40, foot), 7.0)
			sparkle(ci, Vector2(cx + 80, foot - 100), 1.6, t, C.GOLD)
			shadow(ci, Vector2(cx - 110, foot + 4), 20.0)
			sprite(ci, T_WIZARD, Vector2(cx - 110, foot + 4), 5.0)
			mark(ci, Vector2(cx - 110, foot - 84), "<3", 18, C.PINK, t)
		"bats", "advice_bats":
			backdrop(ci, rect, t, 32.0, 11)
			for i in 3:
				var x := rect.position.x + fmod(t * 120.0 + i * rect.size.x / 3.0, rect.size.x)
				var y := rect.position.y + 50 + i * 26 + sin(t * 8.0 + i) * 6.0
				sprite(ci, T_BAT, Vector2(x, y + 32), 4.0, false)
			if id == "advice_bats":
				# The knight waits behind a wall for the gap.
				tile(ci, T_BRICK, Rect2(cx - 60, foot - 64, 64, 64))
				tile(ci, T_BRICK, Rect2(cx - 60, foot - 128, 64, 64))
				sprite(ci, T_KNIGHT, Vector2(cx - 90, foot), 5.0)
				mark(ci, Vector2(cx - 90, foot - 92), "...", 20, C.STONE_LIGHT, t)
				sprite(ci, T_WIZARD, Vector2(rect.end.x - 70, foot), 5.0, true)
		"caster", "advice_pillars":
			backdrop(ci, rect, t, 32.0, 13)
			var caster_x := rect.end.x - 90.0
			if id == "caster":
				# An easel with a splattered painting.
				var easel := Rect2(caster_x - 130, foot - 120, 70, 60)
				ci.draw_line(Vector2(easel.position.x + 10, easel.end.y), Vector2(easel.position.x, foot), C.BROWN, 4.0)
				ci.draw_line(Vector2(easel.end.x - 10, easel.end.y), Vector2(easel.end.x, foot), C.BROWN, 4.0)
				ci.draw_rect(easel, C.WHITE)
				ci.draw_rect(easel, C.INK, false, 2.0)
				ci.draw_circle(easel.get_center() + Vector2(-10, -6), 10.0, C.PINK)
				ci.draw_circle(easel.get_center() + Vector2(12, 8), 7.0, C.CYAN)
				sprite(ci, T_KNIGHT, easel.get_center() + Vector2(0, 22), 2.0)
			else:
				# The knight hides behind a pillar while bolts splat on it.
				tile(ci, T_PILLAR_TOP, Rect2(cx - 32, foot - 128, 64, 64))
				tile(ci, T_PILLAR, Rect2(cx - 32, foot - 64, 64, 64))
				sprite(ci, T_KNIGHT, Vector2(cx - 80, foot), 5.0)
				mark(ci, Vector2(cx - 80, foot - 92), "phew", 14, C.STONE_LIGHT, t)
				for i in 2:
					var k := fmod(t * 1.4 + i * 0.5, 1.0)
					bolt(ci, Vector2(lerpf(caster_x - 30, cx + 40, k), foot - 60), 1.4, t)
			shadow(ci, Vector2(caster_x, foot), 24.0)
			sprite(ci, T_CASTER, Vector2(caster_x, foot), 6.0, true)
			if id == "caster":
				bolt(ci, Vector2(caster_x - 50, foot - 70 + sin(t * 3.0) * 6.0), 1.6, t)
		"warden", "advice_warden", "warden_sad":
			backdrop(ci, rect, t, 32.0, 17, id != "warden_sad")
			var wx := cx + 30.0
			if id == "advice_warden":
				wx = rect.position.x + 110.0
				tile(ci, T_BRICK, Rect2(rect.position.x + 20, foot - 128, 64, 128))
				dizzy(ci, Vector2(wx, foot - 118), 30.0, t)
				for i in 8:
					var a := TAU * i / 8.0
					var r := 50.0 + fmod(t * 60.0, 90.0)
					bolt(ci, Vector2(wx, foot - 60) + Vector2(cos(a), sin(a) * 0.6) * r, 1.0, t)
				sprite(ci, T_KNIGHT, Vector2(rect.end.x - 90, foot - bob), 5.0, true)
			shadow(ci, Vector2(wx, foot), 40.0)
			var shake := sin(t * 30.0) * 2.0 if id == "warden" else 0.0
			sprite(ci, T_WARDEN, Vector2(wx + shake, foot), 7.0 if id != "advice_warden" else 6.5)
			if id == "warden":
				for i in 2:
					var p := Vector2(wx - 46 + i * 92, foot - 100 - fmod(t * 40.0 + i * 20.0, 30.0))
					ci.draw_circle(p, 9.0, Color(C.STONE_LIGHT, 0.5))
				mark(ci, Vector2(wx, foot - 124), "#@!", 24, C.RED, t)
			elif id == "warden_sad":
				var cloud := Vector2(wx, foot - 140)
				for o: Vector2 in [Vector2(-22, 0), Vector2(0, -10), Vector2(22, 0)]:
					ci.draw_circle(cloud + o, 18.0, C.SLATE)
				for i in 4:
					var dy := fmod(t * 90.0 + i * 13.0, 50.0)
					ci.draw_line(cloud + Vector2(-20 + i * 13, 16 + dy), cloud + Vector2(-22 + i * 13, 24 + dy), C.BLUE, 2.0)
		"spire", "advice_spire":
			# A tower of bricks rising out of the panel; the Warden at the top, the knight below.
			ci.draw_rect(rect, C.NAVY)
			for i in 18:
				var sx := rect.position.x + fmod(i * 97.0, rect.size.x)
				var sy := rect.position.y + fmod(i * 53.0, rect.size.y * 0.6)
				ci.draw_rect(Rect2(sx, sy, 2, 2), Color(C.WHITE, 0.4 + 0.4 * sin(t * 3.0 + i)))
			var climb := fmod(t * 40.0, 64.0)
			for k in 7:
				var by := rect.end.y - (k + 1) * 64.0 + climb
				tile(ci, T_BRICK, Rect2(cx - 64, by, 64, 64))
				tile(ci, T_BRICK, Rect2(cx, by, 64, 64))
			if id == "spire":
				sprite(ci, T_WARDEN, Vector2(cx, rect.position.y + 70 + sin(t * 4.0) * 3.0), 4.0)
				mark(ci, Vector2(cx + 70, rect.position.y + 40), "UP!", 20, C.GOLD, t)
				shadow(ci, Vector2(cx - 130, foot), 22.0)
				sprite(ci, T_KNIGHT, Vector2(cx - 130, foot), 5.0)
				mark(ci, Vector2(cx - 130, foot - 92), "?!", 18, C.STONE_LIGHT, t)
			else:
				sprite(ci, T_KNIGHT, Vector2(cx - 100, foot - 40 - absf(sin(t * 6.0)) * 20.0), 5.0)
				for i in 2:
					var bx := rect.position.x + fmod(t * 140.0 + i * 260.0, rect.size.x)
					sprite(ci, T_BAT, Vector2(bx, rect.position.y + 70 + i * 50), 3.5)
				mark(ci, Vector2(cx + 120, rect.position.y + 60), "8 FLOORS", 18, C.GOLD, t)
		"dark", "advice_dark":
			backdrop(ci, rect, t, 32.0, 23, false)
			ci.draw_rect(rect, Color(0.03, 0.02, 0.06, 0.92))
			if id == "dark":
				# Only two little eyes in the black, then a squeak.
				var ex := cx + sin(t * 1.3) * 80.0
				var ey := rect.position.y + 80 + sin(t * 2.1) * 10.0
				var blink := 1.0 if fmod(t, 2.4) > 0.15 else 0.1
				ci.draw_rect(Rect2(ex - 9, ey, 5, 5 * blink), C.GOLD)
				ci.draw_rect(Rect2(ex + 4, ey, 5, 5 * blink), C.GOLD)
				mark(ci, Vector2(ex, ey - 16), "?!", 18, C.STONE_LIGHT, t)
				torch(ci, Vector2(rect.position.x + 60, floor_y - 24), t, 1.0, clampf(sin(t * 2.0), 0.0, 1.0))
			else:
				var kx := cx - 60.0
				ci.draw_circle(Vector2(kx, foot - 40), 70.0, Color(C.GOLD, 0.08))
				ci.draw_circle(Vector2(kx, foot - 40), 44.0, Color(C.SAND_LIGHT, 0.10))
				shadow(ci, Vector2(kx, foot), 22.0)
				sprite(ci, T_KNIGHT, Vector2(kx, foot), 5.0)
				torch(ci, Vector2(kx + 36, foot - 50), t, 1.2)
				var gx := cx + 110.0 + sin(t * 1.5) * 20.0
				sprite(ci, T_GHOST, Vector2(gx, foot - 30 + sin(t * 3.0) * 6.0), 5.0, true, Color(1, 1, 1, 0.45 + 0.25 * sin(t * 2.0)))
				mark(ci, Vector2(gx, foot - 120), "boo", 16, C.STONE_LIGHT, t)
		"collapse", "advice_collapse":
			backdrop(ci, rect, t, 32.0, 29, id == "collapse")
			var quake := sin(t * 40.0) * 2.0
			for i in 12:
				var k := fmod(t * 0.8 + i * 0.083, 1.0)
				var rx := rect.position.x + fmod(i * 61.0, rect.size.x)
				var ry := rect.position.y + k * rect.size.y
				ci.draw_rect(Rect2(rx + quake, ry, 6 + i % 3 * 3, 6 + i % 3 * 3), Color(C.STONE if i % 2 else C.SAND_DARK, 1.0 - k * 0.5))
			if id == "collapse":
				for i in 3:
					var crack_x := rect.position.x + 80.0 + i * 160.0
					ci.draw_polyline(PackedVector2Array([Vector2(crack_x, rect.position.y), Vector2(crack_x + 12, rect.position.y + 40), Vector2(crack_x - 6, rect.position.y + 80), Vector2(crack_x + 8, floor_y)]), C.INK, 3.0)
				shadow(ci, Vector2(cx + quake, foot), 40.0)
				sprite(ci, T_WARDEN, Vector2(cx + quake, foot - absf(sin(t * 6.0)) * 10.0), 7.0)
				mark(ci, Vector2(cx, foot - 128), "STOMP!", 22, C.RED, t)
			else:
				# The knight runs right; the dark swallows the left of the panel behind him.
				var edge := rect.position.x + 60.0 + fmod(t * 30.0, 90.0)
				ci.draw_rect(Rect2(rect.position.x, rect.position.y, edge - rect.position.x, rect.size.y), Color(0.03, 0.02, 0.05))
				var kx2 := cx + 40.0 + sin(t * 2.0) * 20.0
				shadow(ci, Vector2(kx2, foot), 22.0)
				sprite(ci, T_KNIGHT, Vector2(kx2, foot - absf(sin(t * 12.0)) * 8.0), 5.0)
				mark(ci, Vector2(kx2 + 110, foot - 70), ">>>", 24, C.GOLD, t)
		"party":
			backdrop(ci, rect, t, 32.0, 19)
			gem(ci, Vector2(cx, foot - 110 + sin(t * 3.0) * 4.0), 2.2, t)
			shadow(ci, Vector2(cx - 90, foot), 24.0)
			sprite(ci, T_KNIGHT, Vector2(cx - 90, foot - absf(sin(t * 7.0)) * 16.0), 6.0)
			shadow(ci, Vector2(cx + 90, foot), 24.0)
			sprite(ci, T_WIZARD, Vector2(cx + 90, foot - absf(sin(t * 7.0 + 1.5)) * 16.0), 6.0, true)
			confetti(ci, rect, t)
		_:
			backdrop(ci, rect, t)
	# Panel vignette.
	for i in 4:
		ci.draw_rect(Rect2(rect.position.x + i * 2, rect.position.y + i * 2, rect.size.x - i * 4, rect.size.y - i * 4), Color(C.INK, 0.12), false, 2.0)
