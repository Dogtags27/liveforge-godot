extends RefCounted
## The weekend live event, driven entirely by Flagsmith.
##
## The `live_event` flag is off by default. A segment override (the player's `local_day` trait inside
## the event window, see stack/bootstrap) turns it on with JSON content
## {"title", "banner", "crystal_multiplier"}, so the event starts at each player's own local midnight
## with no scheduler.
##
## Where it shows, and why:
##   title screen    only the event's name. It never carries goals or controls, which belong to the
##                   onboarding tested in room 1 (Track 1).
##   results screen  the banner, after room 1 has been measured.
## Bots skip both screens, so the bot cohort never sees the event.

const FEATURE := "live_event"
const MAX_TITLE := 40
const MAX_BANNER := 80


## Score multiplier range (results.gd): anything else from Flagsmith is clamped.
const MAX_MULTIPLIER := 10.0


## Pure: {} when no event is live, else {"title", "banner" (trimmed, length-capped),
## "crystal_multiplier" (1..MAX_MULTIPLIER, 1 when absent)}.
static func parse(enabled: bool, data: Variant) -> Dictionary:
	if not enabled or not (data is Dictionary):
		return {}
	var title := str(data.get("title", "")).strip_edges().left(MAX_TITLE)
	if title.is_empty():
		return {}
	var mult: Variant = data.get("crystal_multiplier", 1.0)
	return {"title": title, "banner": str(data.get("banner", "")).strip_edges().left(MAX_BANNER),
			"crystal_multiplier": clampf(float(mult), 1.0, MAX_MULTIPLIER) if (mult is float or mult is int) else 1.0}


## The event for this player right now, from the Liveforge runtime's current flags.
static func current() -> Dictionary:
	return parse(Liveforge.is_enabled(FEATURE), Liveforge.get_json(FEATURE, {}))
