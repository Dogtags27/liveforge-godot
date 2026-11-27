extends Node
## Visual QA for the Patch Day results card, without playing room 1. It waits for live flags, then
## shows the card (with the live-event banner when the player is in the event window). Capture it
## with movie maker:
##   godot --path . --write-movie out/frame.png --quit-after 240 res://test/visual/results_preview.tscn \
##     -- --liveforge-env-key=<Playtest client key> --liveforge-trait=local_day=20785 --liveforge-no-cache

const C := preload("res://demo/patch_day/pd_const.gd")
const Results := preload("res://demo/patch_day/results.gd")
const InputSetup := preload("res://demo/patch_day/input_setup.gd")


func _ready() -> void:
	InputSetup.ensure_actions()
	RenderingServer.set_default_clear_color(C.INK)
	get_window().content_scale_size = C.BASE_SIZE
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	if not Liveforge.is_ready():
		await Liveforge.flags_ready
	var r := Results.new()
	r.seconds = 8.07
	r.deaths = 0
	add_child(r)
