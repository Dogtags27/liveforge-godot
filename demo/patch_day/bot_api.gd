extends Node
## Bot interface to room 1 for the Track 1 bot crowd.
##
## get_observation() is built ONLY from what is drawn on screen: positions of the player, boss,
## crystal (null once it is gone), portal, walls and spikes; whether the portal is drawn open; the
## hearts and key slot shown in the HUD; and the UI text currently visible (the modal panel and the
## onboarding prompts, plus patch-note toasts). It carries no flags, experiment data or hidden state.
## Positions are in world pixels (screen = world + (0, 4)).
##
## apply_action() drives the game through the same Input actions a human uses (Input.action_press),
## so bots and humans share every code path.

const C := preload("res://demo/patch_day/pd_const.gd")
const CONFIRM_HOLD := 0.2
const DASH_HOLD := 0.1

## room_1.gd instance.
var room: Node2D

var _confirm_left := 0.0
var _dash_left := 0.0


func attach(r: Node2D) -> void:
	room = r


func is_attached() -> bool:
	return room != null and is_instance_valid(room) and room.is_inside_tree() and room.get("hud") != null


func get_observation() -> Dictionary:
	var onboarding: Node = room.onboarding
	var hud: Node = room.hud
	var crystal: Node2D = room.crystal
	var crystal_on_screen: bool = crystal.visible and crystal.modulate.a > 0.5
	var hazards: Array = []
	for h: Rect2 in room.level.hazards:
		hazards.append(h)
	var walls: Array = []
	for w: Rect2 in room.level.walls:
		walls.append(w)
	return {
		"bounds": room.level.bounds(),
		"player": room.player.position,
		"player_visible": room.player.visible,
		"boss": room.boss.position,
		"crystal": crystal.position if crystal_on_screen else null,
		"portal": room.portal.position,
		"portal_open": room.portal.is_open,
		"hazards": hazards,
		"walls": walls,
		"hp": hud.shown_hp,
		"max_hp": hud.max_hp,
		"has_key": hud.shown_key,
		"ui": {
			"modal_open": bool(onboarding.modal_open),
			"modal_text": str(onboarding.modal_text),
			"prompts": onboarding.visible_prompts(),
			"toasts": hud.toast_texts(),
		},
	}


## move: desired direction (length ≤ 1); dash/confirm: press the button (held briefly, like a tap).
func apply_action(move: Vector2, dash: bool, confirm: bool) -> void:
	var m := move.limit_length(1.0)
	_axis(C.A_LEFT, -m.x)
	_axis(C.A_RIGHT, m.x)
	_axis(C.A_UP, -m.y)
	_axis(C.A_DOWN, m.y)
	if confirm:
		_confirm_left = CONFIRM_HOLD
	if dash:
		_dash_left = DASH_HOLD
	_hold(C.A_CONFIRM, _confirm_left > 0.0)
	_hold(C.A_DASH, _dash_left > 0.0)


## Advances tap timers; call once per physics tick after apply_action().
func tick(delta: float) -> void:
	_confirm_left -= delta
	_dash_left -= delta


func release_all() -> void:
	for a: StringName in [C.A_LEFT, C.A_RIGHT, C.A_UP, C.A_DOWN, C.A_DASH, C.A_CONFIRM]:
		Input.action_release(a)


func _axis(action: StringName, v: float) -> void:
	if v > 0.05:
		Input.action_press(action, minf(v, 1.0))
	else:
		Input.action_release(action)


func _hold(action: StringName, on: bool) -> void:
	if on:
		Input.action_press(action)
	else:
		Input.action_release(action)
