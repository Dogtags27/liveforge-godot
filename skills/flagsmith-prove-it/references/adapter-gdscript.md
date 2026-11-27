# Adapter: Godot 4 / GDScript (Liveforge addon)

Detect: `project.godot` plus `addons/liveforge/`. The `Liveforge` autoload is the SDK: it identifies
the player (anonymous UUID or `set_identity`), caches flags, and batches events to
`/api/v1/events` with the client key from Project Settings. No init code is needed.

## Exposure: in the node that shows the variant (e.g. its `_ready`)

```gdscript
# experiment() = variant() + expose(). expose() records one $flag_exposure only when the flag is
# enabled, the player is enrolled (in_experiment) and flags are fresh from the server.
if not Liveforge.is_ready():
	await Liveforge.flags_ready
match Liveforge.experiment("FEATURE"):
	"VARIANT":
		_show_variant()
	_:
		_show_control()    # "control", "" (flag disabled, e.g. before start; not enrolled; offline): the safe default
```

Read-only (no exposure), e.g. in a loading screen: `Liveforge.variant("FEATURE")`.

## Conversion: where the metric event happens

```gdscript
Liveforge.track("EVENT")            # Liveforge.track("EVENT", value) for count/sum/mean metrics
```

## Cleanup after `complete`

Inline the winning branch, delete the `match`, the `experiment()` call and the loser's scenes or
scripts if nothing else uses them. Keep `track()` calls that still feed analytics.

## Pitfalls

- Call `experiment()` once per shown surface; repeated calls are de-duplicated per
  (feature, player, variant, experiment).
- Bots or test harnesses must be variant-blind: never read the flag from bot code.
- Web exports need the HTTPS API URL (no mixed content).
- Don't quit in the same frame as `track()` on Web; call `await Liveforge.drain()` first.
