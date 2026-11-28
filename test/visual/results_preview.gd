extends Node
## Visual QA for the Patch Day results card, without playing room 1. It waits for live flags, then
## shows the card (with the live-event banner when the player is in the event window). Capture it
## with movie maker:
##   godot --path . --write-movie out/frame.png --quit-after 240 res://test/visual/results_preview.tscn \
##     -- --liveforge-env-key=<Playtest client key> --liveforge-trait=local_day=20785 --liveforge-no-cache

const C := preload("res://demo/patch_day/pd_const.gd")
const Results := preload("res://demo/patch_day/results.gd")
const InputSetup := preload("res://demo/patch_day/input_setup.gd")
const RoomCard := preload("res://demo/patch_day/room_card.gd")
const Rooms := preload("res://demo/patch_day/rooms.gd")


func _ready() -> void:
	InputSetup.ensure_actions()
	RenderingServer.set_default_clear_color(C.INK)
	get_window().content_scale_size = C.BASE_SIZE
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	if not Liveforge.is_ready():
		await Liveforge.flags_ready
	if C.has_user_flag("--card"):
		var card := RoomCard.new()
		card.number = 3
		card.title = Rooms.title("gallery")
		card.hint = Rooms.hint("gallery")
		card.served = "Served by Flagsmith  ·  layout: built-in  ·  difficulty: hard  ·  potions: on"
		add_child(card)
		return
	var r := Results.new()
	r.seconds = 8.07
	r.deaths = 0
	if C.has_user_flag("--run"):   # a full run, as main.gd builds it
		r.rooms = [
			{"number": 1, "title": "The Crypt", "seconds": 8.07, "deaths": 0, "crystals": 1},
			{"number": 2, "title": "Bat Lanes", "seconds": 21.4, "deaths": 1, "crystals": 2},
			{"number": 3, "title": "The Gallery", "seconds": 18.9, "deaths": 0, "crystals": 3},
			{"number": 4, "title": "Warden's Keep", "seconds": 27.2, "deaths": 2, "crystals": 2},
		]
		r.difficulty = "hard"
	add_child(r)
