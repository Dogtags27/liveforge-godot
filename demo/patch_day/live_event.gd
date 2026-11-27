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


## Pure: {} when no event is live, else {"title": String, "banner": String} (trimmed, length-capped).
static func parse(enabled: bool, data: Variant) -> Dictionary:
	if not enabled or not (data is Dictionary):
		return {}
	var title := str(data.get("title", "")).strip_edges().left(MAX_TITLE)
	if title.is_empty():
		return {}
	return {"title": title, "banner": str(data.get("banner", "")).strip_edges().left(MAX_BANNER)}


## The event for this player right now, from the Liveforge runtime's current flags.
static func current() -> Dictionary:
	return parse(Liveforge.is_enabled(FEATURE), Liveforge.get_json(FEATURE, {}))
