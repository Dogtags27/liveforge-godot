@tool
extends EditorPlugin
## Liveforge editor plugin: registers settings and the `Liveforge` autoload, adds the dock and the
## inspector "Bind to Flagsmith" panel, and owns the editor-only Admin API client.

const S := preload("runtime/lf_settings.gd")
const Dock := preload("editor/lf_dock.gd")
const Admin := preload("editor/lf_admin.gd")
const Inspector := preload("editor/lf_inspector.gd")
const ExportGuard := preload("editor/lf_export_plugin.gd")
const AUTOLOAD_NAME := "Liveforge"
const AUTOLOAD_PATH := "res://addons/liveforge/runtime/liveforge.gd"
## EditorDock.DockSlot.DOCK_SLOT_RIGHT_UL (verified against Godot 4.7.2's ClassDB).
const DOCK_SLOT_RIGHT_UPPER := 4
## QA hook (user args after `--`): `--liveforge-qa-shot=<absolute .png>` waits for the dock to load
## and sync, saves a screenshot of the whole editor (plus `<name>_dock.png`, the dock alone) and
## quits. `--liveforge-qa-tab=flags|experiments[:<experiment id>]` picks the tab first,
## `--liveforge-qa-delay=<s>` overrides the wait. Without `--liveforge-qa-shot` none of this runs.
const QA_SHOT_ARG := "--liveforge-qa-shot="
const QA_TAB_ARG := "--liveforge-qa-tab="
const QA_DELAY_ARG := "--liveforge-qa-delay="
const QA_DEFAULT_DELAY_SEC := 6.0

var _dock: Control
var _dock_host: Node
var _admin: Node
var _inspector: EditorInspectorPlugin
var _export_guard: EditorExportPlugin


func _enable_plugin() -> void:
	if not ProjectSettings.has_setting("autoload/" + AUTOLOAD_NAME):
		add_autoload_singleton(AUTOLOAD_NAME, AUTOLOAD_PATH)


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD_NAME)


func _enter_tree() -> void:
	S.register_all()
	_register_editor_settings()
	_admin = Admin.new()
	_admin.name = "LiveforgeAdmin"
	add_child(_admin)
	_inspector = Inspector.new()
	_inspector.undo_redo = get_undo_redo()
	_inspector.admin = _admin
	add_inspector_plugin(_inspector)
	_export_guard = ExportGuard.new()
	add_export_plugin(_export_guard)
	_dock = Dock.new()
	_dock.name = "Liveforge"
	_dock.admin = _admin
	_add_dock(_dock)
	var shot := _user_arg(QA_SHOT_ARG)
	if not shot.is_empty():
		_qa_screenshot.call_deferred(shot, _user_arg(QA_TAB_ARG))


func _exit_tree() -> void:
	if _inspector:
		remove_inspector_plugin(_inspector)
		_inspector = null
	if _export_guard:
		remove_export_plugin(_export_guard)
		_export_guard = null
	_remove_dock()
	if _admin:
		_admin.queue_free()
		_admin = null


## Shows the admin key in Editor Settings › Liveforge (masked) so people can find and paste it. It
## lets the dock edit flags and read experiments. EditorSettings are per user, never in an export.
func _register_editor_settings() -> void:
	var es := EditorInterface.get_editor_settings()
	if not es.has_setting(S.ADMIN_KEY_EDITOR):
		es.set_setting(S.ADMIN_KEY_EDITOR, "")
	es.set_initial_value(S.ADMIN_KEY_EDITOR, "", false)
	es.add_property_info({
		"name": S.ADMIN_KEY_EDITOR,
		"type": TYPE_STRING,
		"hint": PROPERTY_HINT_PASSWORD,
		"hint_string": "Paste your Flagsmith organisation API key",
	})


## Godot 4.6+ has `add_dock(EditorDock)`; older versions use the now-deprecated control docks.
func _add_dock(control: Control) -> void:
	if ClassDB.class_exists("EditorDock") and has_method("add_dock"):
		_dock_host = ClassDB.instantiate("EditorDock")
		_dock_host.set("title", "Liveforge")
		_dock_host.set("default_slot", DOCK_SLOT_RIGHT_UPPER)
		_dock_host.set("icon_name", &"Signals")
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


# --- QA screenshot hook ---------------------------------------------------------------------------

static func _user_arg(prefix: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length()).strip_edges().trim_prefix("\"").trim_suffix("\"")
	return ""


func _qa_screenshot(path: String, tab: String) -> void:
	var delay := QA_DEFAULT_DELAY_SEC
	var delay_arg := _user_arg(QA_DELAY_ARG)
	if delay_arg.is_valid_float():
		delay = maxf(0.5, delay_arg.to_float())
	await get_tree().process_frame
	if _dock_host and _dock_host.has_method("make_visible"):
		_dock_host.call("make_visible")
	if _dock and not tab.is_empty():
		_dock.call("select_tab", tab)
	await get_tree().create_timer(delay).timeout
	# The editor may restore its saved dock layout after we start; show the dock again.
	if _dock_host and _dock_host.has_method("make_visible"):
		_dock_host.call("make_visible")
	for _i in 3:
		await get_tree().process_frame
	# The editor only redraws on change (low-processor mode), so force a fresh frame to capture.
	EditorInterface.get_base_control().queue_redraw()
	RenderingServer.force_draw()
	var img := EditorInterface.get_base_control().get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := img.save_png(path)
	if _dock and _dock.is_visible_in_tree():
		var rect := Rect2i(_dock.get_global_rect()).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		if rect.has_area():
			img.get_region(rect).save_png(path.get_basename() + "_dock.png")
	print("[liveforge-qa] screenshot %s: %s" % [path, error_string(err)])
	get_tree().quit(0 if err == OK else 1)
