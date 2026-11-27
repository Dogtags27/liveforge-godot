extends RefCounted
## Behaviour profiles for the Patch Day bot crowd (model v2). Every number here was chosen a priori,
## before any experiment traffic, and is mirrored in experiments/onboarding/bot_profiles.json (a GUT
## test keeps the two in sync). None was tuned by comparing outcomes between onboarding arms.
## Each session draws one profile by share, then each parameter uniformly from that profile's range,
## from a seeded RNG (seed = hash(identity)), so a session's profile is reproducible from its identity.

const VERSION := 2

const ORDER := ["novice", "casual", "expert"]
## Shares: most players of a free web demo are casual, a third are new to action games, a fifth are veterans.
const SHARE := {"novice": 0.35, "casual": 0.45, "expert": 0.20}

const PARAMS := ["reading_speed", "patience", "input_noise", "reaction_delay", "threat_radius", "dash_trigger", "curiosity"]
## One-line rationale per parameter (why these ranges, chosen before data).
const RATIONALE := {
	"reading_speed": "Words/s of on-screen text; adult silent reading is ~4 words/s, skimming veterans faster, novices slower.",
	"patience": "Seconds without progress before quitting; web-demo players give up within tens of seconds, veterans persist longer.",
	"input_noise": "0..1 steering error and hesitation; novices wobble and pause, experts are precise.",
	"reaction_delay": "Seconds from something appearing on screen to acting on it; typical human visual reaction 0.15-0.5 s.",
	"threat_radius": "Px at which the bot starts steering away from the boss; experienced players keep more distance.",
	"dash_trigger": "Px at which a bot that knows the dash uses it to escape the boss; experts react earlier.",
	"curiosity": "Probability per second of walking to the visible crystal before knowing the goal; shiny objects attract, veterans probe sooner.",
}
const RANGES := {
	"novice": {
		"reading_speed": [1.8, 3.2], "patience": [12.0, 30.0], "input_noise": [0.25, 0.45],
		"reaction_delay": [0.30, 0.50], "threat_radius": [55.0, 75.0], "dash_trigger": [45.0, 60.0],
		"curiosity": [0.08, 0.12],
	},
	"casual": {
		"reading_speed": [3.0, 4.5], "patience": [20.0, 45.0], "input_noise": [0.12, 0.25],
		"reaction_delay": [0.20, 0.32], "threat_radius": [75.0, 100.0], "dash_trigger": [55.0, 70.0],
		"curiosity": [0.16, 0.24],
	},
	"expert": {
		"reading_speed": [4.5, 7.0], "patience": [30.0, 75.0], "input_noise": [0.03, 0.10],
		"reaction_delay": [0.12, 0.20], "threat_radius": [95.0, 125.0], "dash_trigger": [60.0, 80.0],
		"curiosity": [0.28, 0.42],
	},
}

## Model constants shared by all profiles (also a priori).
const SHARED := {
	## A wandering player picks a new spot to walk to every few seconds.
	"explore_retarget_sec": [2.0, 4.0],
	## Getting this much closer (along the path) to a known goal counts as progress.
	"progress_px": 24.0,
	## Words that make a read text teach the goal (crystal/portal) or the dash.
	"goal_words": ["crystal", "portal"],
	"dash_words": ["dash"],
}


static func seed_for(text: String) -> int:
	return hash(text)


static func sample(identity: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_for(identity)
	var r := rng.randf()
	var picked: String = ORDER[ORDER.size() - 1]
	var acc := 0.0
	for name: String in ORDER:
		acc += float(SHARE[name])
		if r < acc:
			picked = name
			break
	var out := {"name": picked}
	var ranges: Dictionary = RANGES[picked]
	for key: String in PARAMS:
		var lo_hi: Array = ranges[key]
		out[key] = snappedf(rng.randf_range(float(lo_hi[0]), float(lo_hi[1])), 0.001)
	return out
