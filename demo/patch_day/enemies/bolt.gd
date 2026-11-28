extends Node2D
## A bolt from a caster or the Warden: flies straight, breaks on walls and pillars, hurts on touch.
## The room checks the hit against the player each frame.

const C := preload("res://demo/patch_day/pd_const.gd")
const Level := preload("res://demo/patch_day/level.gd")
const HIT_PX := 9.0
const LIFE_SEC := 4.0

var velocity := Vector2.ZERO
var level: Level
var broken := false

var _life := LIFE_SEC
var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	_life -= delta
	position += velocity * delta
	if _life <= 0.0 or (level != null and level.is_wall(level.world_to_cell(position + Vector2(0, 6)))):
		broken = true
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 18.0)
	draw_line(Vector2.ZERO, -velocity.normalized() * 14.0, Color(C.PINK, 0.4), 4.0)
	draw_circle(Vector2.ZERO, 10.0 + pulse * 1.5, Color(C.ORCHID, 0.25))
	draw_circle(Vector2.ZERO, 5.5, C.PINK)
	draw_circle(Vector2.ZERO, 5.5, C.INK, false, 1.5)
	draw_circle(Vector2(-1.5, -1.5), 2.0, C.WHITE)
