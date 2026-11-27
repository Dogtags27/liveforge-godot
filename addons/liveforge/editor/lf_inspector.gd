@tool
extends EditorInspectorPlugin
## Adds the Liveforge panel to the top of the inspector for nodes in the edited scene that have
## bindable exported properties (or existing bindings).

const BindPanel := preload("res://addons/liveforge/editor/lf_bind_panel.gd")

var undo_redo: EditorUndoRedoManager
var admin: Node


func _can_handle(object: Object) -> bool:
	if not (object is Node):
		return false
	var root := EditorInterface.get_edited_scene_root()
	var node := object as Node
	return root != null and (node == root or root.is_ancestor_of(node))


func _parse_begin(object: Object) -> void:
	var node := object as Node
	if BindPanel.bindable_properties(node).is_empty() and not node.has_meta(BindPanel.BIND_META):
		return
	var panel := BindPanel.new()
	panel.setup(node, undo_redo, admin)
	add_custom_control(panel)
