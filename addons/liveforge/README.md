# Liveforge for Godot

Feature flags, remote config, player segments and A/B experiments for Godot 4.7, on your own
[Flagsmith](https://flagsmith.com). GDScript only, MIT licensed.

- **`Liveforge` autoload:** synchronous getters backed by a cache and your defaults, so no frame
  waits on the network. Also traits, experiment exposures and events.
- **Editor:** a Flagsmith dock, *Bind to Flagsmith* on inspector properties, and typed `Flags`
  codegen. An export guard fails any build that contains the admin key.
- **`cli.gd`:** headless commands for agents and CI. Coding agents should read [AGENTS.md](AGENTS.md).

## Install

1. Copy `addons/liveforge` into your project's `addons/` folder.
2. **Project > Project Settings > Plugins:** enable **Liveforge**. This adds the `Liveforge` autoload.
3. **Project Settings > Liveforge > Connection:** set `api_url`, `environment_key` (the
   client-side key, which ships in builds) and `project_id`.
4. For the editor tooling (dock edits, bindings, codegen), put your Flagsmith admin key in Editor
   Settings as `liveforge/admin_api_key`. Never put it in Project Settings or any project file.

## Point it at your Flagsmith

- **Self-hosted** (what Liveforge is built and tested on): the repo's
  [`stack/`](https://github.com/Dogtags27/liveforge-godot/tree/main/stack) runs Flagsmith 2.295
  with Experimentation, Postgres and Caddy HTTPS from a single `docker compose up -d`. It writes the
  URLs and keys to `stack/.liveforge/credentials.json`. If `stack/` is inside your project, the
  dock's *Import local stack* fills in the settings for you.
- **Flagsmith SaaS:** set `api_url` to `https://api.flagsmith.com/api/v1/`. Liveforge uses the
  standard SDK and Admin REST endpoints, so flags, segments and remote config should work, but this
  is untested. Experiments are untested too: Liveforge posts events to `<api_url>events`, which is
  the self-hosted endpoint.

## Example

```gdscript
func _ready() -> void:
	if not Liveforge.is_ready():
		await Liveforge.flags_ready                       # live, cached or defaults; never hangs
	$Player.speed = Liveforge.get_value("player_speed", 220.0)
	$Dash.visible = Liveforge.is_enabled("dash_enabled")
	match Liveforge.experiment("onboarding_style"):       # records the exposure where it's shown
		"learn_by_doing": $Tutorial.start_hands_on()
		_: $Tutorial.start_guided()                         # control, disabled or offline
	Liveforge.flag_changed.connect(func(name, _old, value): print(name, " is now ", value))

func _on_level_complete() -> void:
	Liveforge.track("level_1_complete")                   # conversion event for a metric
```

## Links

- Repository, demo game and issues: https://github.com/Dogtags27/liveforge-godot
- Experiments with a coding agent: the `flagsmith-prove-it` Agent Skill in the repo's
  [`skills/`](https://github.com/Dogtags27/liveforge-godot/tree/main/skills/flagsmith-prove-it)
- License: MIT (see `LICENSE`)
