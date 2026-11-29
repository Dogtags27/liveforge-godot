extends RefCounted
## Shared constants for *Patch Day*: base resolution, grid, palette and Kenney Tiny Dungeon tiles.
## The palette is sampled from the Tiny Dungeon pack (CC0, kenney.nl) so vector art matches it.

const BASE_SIZE := Vector2i(640, 360)
## World cell size on screen (16 px Kenney tiles drawn at 2x).
const CELL := 32
const TILE := 16
## One screen of the grid: room 1 and the narrowest room layout.
const COLS := 20
## Rooms after room 1 may be wider than the screen (the camera scrolls with the hero), up to this.
const MAX_COLS := 80
## One screen of rows; a room may be taller (up to MAX_ROWS) and then scrolls up and down too.
const ROWS := 11
const MAX_ROWS := 33
## Screen position of world (0, 0): the 640x352 room is centred vertically in 640x360.
const SCREEN_OFFSET := Vector2(0, 4)

const INK := Color("3f2631")
const NAVY := Color("262b44")
const BROWN := Color("763b36")
const SAND := Color("eaa56c")
const SAND_DARK := Color("cf8254")
const SAND_LIGHT := Color("fec99c")
const STONE := Color("8b9bb4")
const STONE_LIGHT := Color("c0cbdc")
const SLATE := Color("52607c")
const RED := Color("e84537")
const PINK := Color("ff706d")
const GOLD := Color("feae34")
const CYAN := Color("2ce8f5")
const BLUE := Color("0099db")
const DEEP_BLUE := Color("124e89")
const MAGENTA := Color("b55088")
const ORCHID := Color("d176d0")
const PLUM := Color("68386c")
const WHITE := Color("ffffff")

const TILES := preload("res://demo/patch_day/art/kenney_tiny_dungeon/tilemap_packed.png")
const T_FLOOR := 48
const T_FLOOR_SPECK := 49
const T_FLOOR_STONES := 42
const T_WALL_TOP := 0
const T_BRICK := 40
const T_BANNER := 29
const T_SPIKES := 41
const T_PLAYER := 96
const T_BOSS := 110
const T_SKULL_PILE := 24

## Input actions, registered in code by input_setup.gd (project.godot is not touched).
const A_LEFT := &"pd_left"
const A_RIGHT := &"pd_right"
const A_UP := &"pd_up"
const A_DOWN := &"pd_down"
const A_DASH := &"pd_dash"
const A_CONFIRM := &"pd_confirm"


static func tile_region(index: int) -> Rect2:
	return Rect2((index % 12) * TILE, (index / 12) * TILE, TILE, TILE)


static func make_tile_sprite(index: int, scale_factor: float) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = TILES
	s.region_enabled = true
	s.region_rect = tile_region(index)
	s.scale = Vector2.ONE * scale_factor
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	return s


## A StyleBoxFlat in the game's UI language: dark panel, 1-2 px light border, small radius.
static func panel_style(bg: Color, border: Color, border_px := 1, radius := 4, pad := Vector4(8, 4, 8, 4)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_px)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad.x
	sb.content_margin_top = pad.y
	sb.content_margin_right = pad.z
	sb.content_margin_bottom = pad.w
	sb.anti_aliasing = false
	return sb


static func label(text: String, size: int, color: Color, outline := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline > 0:
		l.add_theme_constant_override("outline_size", outline)
		l.add_theme_color_override("font_outline_color", INK)
	return l


## "140" for whole numbers, "137.5" otherwise.
static func fmt_num(v: Variant) -> String:
	if v is float and is_finite(v) and v == floor(v):
		return str(int(v))
	return str(v)


## Value of a `--name=value` user argument (after `--`), or `fallback`.
static func user_arg(name: String, fallback := "") -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(name + "="):
			return arg.substr(name.length() + 1)
	return fallback


static func has_user_flag(name: String) -> bool:
	return OS.get_cmdline_user_args().has(name)
