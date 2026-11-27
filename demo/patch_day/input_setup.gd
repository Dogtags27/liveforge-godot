extends RefCounted
## Registers Patch Day's input actions at startup (keyboard + gamepad) if they are missing, so the
## demo needs no Input Map entries in project.godot. Safe to call more than once.

const C := preload("res://demo/patch_day/pd_const.gd")
const DEADZONE := 0.3


static func ensure_actions() -> void:
	_action(C.A_LEFT, [KEY_A, KEY_LEFT], [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, -1.0]])
	_action(C.A_RIGHT, [KEY_D, KEY_RIGHT], [JOY_BUTTON_DPAD_RIGHT], [[JOY_AXIS_LEFT_X, 1.0]])
	_action(C.A_UP, [KEY_W, KEY_UP], [JOY_BUTTON_DPAD_UP], [[JOY_AXIS_LEFT_Y, -1.0]])
	_action(C.A_DOWN, [KEY_S, KEY_DOWN], [JOY_BUTTON_DPAD_DOWN], [[JOY_AXIS_LEFT_Y, 1.0]])
	_action(C.A_DASH, [KEY_SPACE, KEY_SHIFT], [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_X, JOY_BUTTON_B], [])
	_action(C.A_CONFIRM, [KEY_ENTER, KEY_KP_ENTER], [JOY_BUTTON_A, JOY_BUTTON_START], [])


static func _action(name: StringName, keys: Array, buttons: Array, axes: Array) -> void:
	if InputMap.has_action(name):
		return
	InputMap.add_action(name, DEADZONE)
	for k: int in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(name, ev)
	for b: int in buttons:
		var jb := InputEventJoypadButton.new()
		jb.button_index = b
		jb.device = -1
		InputMap.action_add_event(name, jb)
	for pair: Array in axes:
		var jm := InputEventJoypadMotion.new()
		jm.axis = pair[0]
		jm.axis_value = pair[1]
		jm.device = -1
		InputMap.action_add_event(name, jm)
