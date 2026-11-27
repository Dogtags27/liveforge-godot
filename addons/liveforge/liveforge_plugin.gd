@tool
extends EditorPlugin
## Liveforge editor plugin: registers settings and the `Liveforge` autoload, and adds the dock.

const S := preload("runtime/lf_settings.gd")
const Dock := preload("editor/lf_dock.gd")
const AUTOLOAD_NAME := "Liveforge"
const AUTOLOAD_PATH := "res://addons/liveforge/runtime/liveforge.gd"
## EditorDock.DockSlot.DOCK_SLOT_RIGHT_UL (verified against Godot 4.7.2's ClassDB).
const DOCK_SLOT_RIGHT_UPPER := 4

var _dock: Control
var _dock_host: Node


func _enable_plugin() -> void:
	if not ProjectSettings.has_setting("autoload/" + AUTOLOAD_NAME):
		add_autoload_singleton(AUTOLOAD_NAME, AUTOLOAD_PATH)


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD_NAME)


func _enter_tree() -> void:
	S.register_all()
	_dock = Dock.new()
	_dock.name = "Liveforge"
	_add_dock(_dock)


func _exit_tree() -> void:
	_remove_dock()


## Godot 4.6+ has `add_dock(EditorDock)`; older versions use the now-deprecated control docks.
func _add_dock(control: Control) -> void:
	if ClassDB.class_exists("EditorDock") and has_method("add_dock"):
		_dock_host = ClassDB.instantiate("EditorDock")
		_dock_host.set("title", "Liveforge")
		_dock_host.set("default_slot", DOCK_SLOT_RIGHT_UPPER)
		_dock_host.name = "Liveforge"
		_dock_host.add_child(control)
		call("add_dock", _dock_host)
	else:
		add_control_to_dock(DOCK_SLOT_RIGHT_UL, control)


func _remove_dock() -> void:
	if _dock_host:
		call("remove_dock", _dock_host)
		_dock_host.queue_free()
		_dock_host = null
	elif _dock:
		remove_control_from_docks(_dock)
		_dock.queue_free()
	_dock = null
