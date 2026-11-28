extends RefCounted
## The yellow splash line on the home screen, Minecraft-style: a different silly line every visit.
##
## Live content: the `splash_texts` flag (a JSON list) replaces the built-in lines when it holds any,
## and a running live event adds its own name. The home screen comes before room 1, which hosts the
## onboarding experiment, so any line that would teach the game (goal or control words) is dropped,
## even one typed into the dashboard.

const BUILT_IN := [
	"Never deploy on a Friday!",
	"Now with 100% more bats!",
	"Feature flags are friends!",
	"Slimes are just wet hugs!",
	"It's not a bug, it's a feature flag!",
	"Hot-fixed while you played!",
	"The Warden needs a nap!",
	"Bats can't read!",
	"Sneezing torches!",
	"Mimics are chest friends!",
	"Tested on 700 robots!",
	"Pre-registered!",
	"A/B tested for your safety!",
	"Self-hosted magic!",
	"Ship it! Carefully!",
	"No dragons. Yet!",
	"Rolled out to 50% of bats!",
	"Patch notes: yes!",
	"Made with Godot!",
	"Also try turning it off and on!",
	"Ask the wizard!",
	"Four rooms of chaos!",
]
## Words that would teach room 1 before its onboarding does.
const TEACHING_WORDS := ["crystal", "gem", "portal", "dash", "key", "exit", "door", "goal", "wasd", "arrow", "space", "control", "jump", "press"]
const MAX_LEN := 40


## Pure: true if `text` is short, non-empty and teaches nothing about room 1.
static func is_safe(text: String) -> bool:
	var t := text.strip_edges()
	if t.is_empty() or t.length() > MAX_LEN:
		return false
	var lower := t.to_lower()
	for w: String in TEACHING_WORDS:
		if lower.contains(w):
			return false
	return true


## Pure: the lines to pick from: safe remote lines if any, else built-in, plus the event name.
static func pool(remote: Variant, event_title := "") -> Array:
	var out: Array = []
	if remote is Array:
		for v: Variant in remote:
			if v is String and is_safe(v):
				out.append((v as String).strip_edges())
	if out.is_empty():
		out = BUILT_IN.duplicate()
	var ev := event_title.strip_edges()
	if not ev.is_empty() and is_safe(ev + "!"):
		out.append(ev + "!")
	return out


static func pick(remote: Variant, event_title: String, rng: RandomNumberGenerator) -> String:
	var lines := pool(remote, event_title)
	return str(lines[rng.randi_range(0, lines.size() - 1)])
