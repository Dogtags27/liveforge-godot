extends Node
## End-to-end smoke check against the self-hosted stack (used by tools/smoke.ps1 and CI):
## fetch flags for a fresh identity, send one custom event, wait for delivery, report, quit.
##   godot --headless --path . res://demo/smoke/smoke.tscn -- --liveforge-identity=smoke-1 --liveforge-no-cache

var _accepted := 0
var _failed := ""


func _ready() -> void:
	Liveforge.events_delivered.connect(func(n: int) -> void: _accepted += n)
	Liveforge.events_failed.connect(func(code: int, msg: String) -> void: _failed = "HTTP %d %s" % [code, msg])
	if not Liveforge.is_ready():
		await Liveforge.flags_ready
	var status: Dictionary = Liveforge.get_status()
	print("[smoke] api=%s identity=%s live=%s flags=%d" % [status["api_url"], status["identity"], status["live"], status["flags"]])
	for name: String in Liveforge.get_flags():
		var f: Dictionary = Liveforge.get_flags()[name]
		print("[smoke]   %-22s %-4s value=%s variant=%s" % [name, "ON" if f["enabled"] else "off", str(f["value"]), f["variant"]])
	print("[smoke] typed: player_speed=%s (float) double_jump=%s" % [Liveforge.get_value("player_speed", 0.0), Liveforge.is_enabled("double_jump")])
	Liveforge.track("liveforge_smoke", 1)
	var drained: bool = await Liveforge.drain(10.0)
	var ok: bool = Liveforge.is_live() and drained and _accepted > 0 and _failed.is_empty()
	print("[smoke] events accepted=%d drained=%s failure=%s → %s" % [_accepted, drained, _failed if not _failed.is_empty() else "none", "PASS" if ok else "FAIL"])
	get_tree().quit(0 if ok else 1)
