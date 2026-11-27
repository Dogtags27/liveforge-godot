extends Node
## Compiles every project GDScript inside a real (headless) project run, so autoload names such as
## `Liveforge` resolve exactly as in the game. `godot --import` exits 0 even with broken scripts,
## and `--check-only --script` can't see autoloads, hence this scene.
##   godot --headless --path . res://test/parse_check/parse_check.tscn

const ROOTS := ["res://addons/liveforge", "res://demo", "res://test", "res://tools", "res://bots"]


func _ready() -> void:
	var files := PackedStringArray()
	for r: String in ROOTS:
		_collect(r, files)
	var failed := PackedStringArray()
	for path in files:
		# load() still returns a Script object when compilation fails; can_instantiate() is false then.
		var script: Variant = ResourceLoader.load(path, "Script", ResourceLoader.CACHE_MODE_REUSE)
		if not (script is Script) or not (script as Script).can_instantiate():
			failed.append(path)
	for path in failed:
		printerr("[parse_check] FAIL " + path)
	print("[parse_check] %d scripts compiled, %d failed" % [files.size(), failed.size()])
	get_tree().quit(1 if not failed.is_empty() else 0)


func _collect(dir_path: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for f in dir.get_files():
		if f.ends_with(".gd"):
			out.append(dir_path.path_join(f))
	for d in dir.get_directories():
		if not d.begins_with("."):
			_collect(dir_path.path_join(d), out)
