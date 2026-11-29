# Liveforge

**Change your Godot game after it ships.** Flags, live tuning, player segments and A/B tests, on Flagsmith you host yourself, right inside the Godot editor.

[![Godot 4.7](https://img.shields.io/badge/Godot-4.7-478cbf?logo=godotengine&logoColor=white)](https://godotengine.org)
[![Flagsmith self-hosted](https://img.shields.io/badge/Flagsmith-self--hosted%202.295-6837fc)](stack/)
[![CI](https://github.com/Dogtags27/liveforge-godot/actions/workflows/ci.yml/badge.svg)](https://github.com/Dogtags27/liveforge-godot/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

Built for **WeMakeDevs × Flagsmith Toggle Wars**. Entered in Track 3 (Build on Open Source Flagsmith), Track 1 (Test Something Real) and Track 4 (Agent Skills).

## Try it live

| | |
|---|---|
| 🎬 **Demo video** (2:58) | **https://youtu.be/GPFZjTHMofo** |
| 🎮 **Play *Patch Day*** (desktop or phone, landscape) | **https://play.maplestreettax.site** |
| 📊 **Live Ops dashboard**: live players, the A/B test, and controls that change the game while you play | **https://play.maplestreettax.site/live/** (or in the game: Settings → Live Ops dashboard) |
| 🛠️ **The real Flagsmith dashboard** | **https://dash.maplestreettax.site**: log in as `judge@maplestreettax.site` / `toggle-wars-judge` |

The judge account can view everything and change flag values, but can't delete anything. Anyone may use it, and its password resets every 10 minutes.

## What's in the box

- **The Liveforge addon** (`addons/liveforge`, ~170 KB of GDScript, no native code):
  - **Runtime:** a `Liveforge` autoload with typed flags, live tuning, experiments, events and an offline queue.
  - **Editor:** a dock (flags, experiments, *Ship winner*), and inspector **Bind to Flagsmith** with live sliders.
  - **Tooling:** view-as-player, typed code generation, an export guard for admin keys, and a headless CLI for agents and CI.
- **A one-command self-hosted Flagsmith** in [`stack/`](stack/): run it on your laptop with `docker compose up`, or on a server (see [stack/README.md](stack/README.md)).
- ***Patch Day*:** a small demo game where everything is live-ops.
  - Four rooms: room 1 is the experiment; rooms 2–4 are a staged rollout, with a kill switch, live layouts, live tuning and hard mode for veterans.
  - Rooms 2–4 run three screens wide. The camera scrolls with the knight through chambers of boost pads, gates you open and shut with levers, and checkpoints.
  - Story slides with voices, and it plays on phones.
- **[`flagsmith-prove-it`](skills/flagsmith-prove-it/):** an Agent Skill that takes a coding agent from a hypothesis to a decided experiment with the Flagsmith CLI.

## Use it in your game

1. Download `liveforge-<version>.zip` from [Releases](https://github.com/Dogtags27/liveforge-godot/releases). It contains only the addon. Unzip it into your project and enable **Liveforge** in *Project → Project Settings → Plugins*.
2. Run a Flagsmith: `cd stack && docker compose up -d` from this repo, or use Flagsmith SaaS.
3. In the **Liveforge** dock, click **Import local stack**, or set your API URL and client key in *Project Settings → Liveforge*. Then:

```gdscript
var speed: float = Liveforge.get_value("player_speed", 220.0)   # remote config, never blocks a frame
if Liveforge.is_enabled("double_jump"):
    can_double_jump = true
match Liveforge.experiment("onboarding_style"):                  # A/B variant + exposure
    "learn_by_doing": show_prompts()
    _: show_tutorial()
Liveforge.track("level_1_complete")                              # conversion event
```

**Coding agents:**
- Read [`addons/liveforge/AGENTS.md`](addons/liveforge/AGENTS.md).
- Use the headless CLI: `godot --headless -s res://addons/liveforge/cli.gd -- help`.
- Install the skill per [skills/flagsmith-prove-it/README.md](skills/flagsmith-prove-it/README.md).

## Results

- **Track 1: one pre-registered experiment.** Learn-by-doing raised room-1 completion from **87.4% to 99.7%**, with a > 99.99% chance of being better.
  - It **broke the pre-registered time guardrail**, so the pre-registered rule says **keep the tutorial**.
  - A concurrent A/A test came back clean.
  - Details: [ANALYSIS.md](experiments/onboarding/ANALYSIS.md), [pre-registration](experiments/onboarding/PREREGISTRATION.md).
- **Track 4: the Agent Skill.** For the same job and model, it used **3.4× fewer tokens** than without it: 764k vs 2.62M.
  - With no skill, the agent served the test variant before the experiment started.
  - Details: [docs/TRACK4_SKILL.md](docs/TRACK4_SKILL.md).
- **Track 3: verified on every push.** CI starts the real self-hosted Flagsmith, runs headless Godot against it, and checks the public API only exposes what games need.
  - The project has 116 unit tests.
  - What Flagsmith powers in *Patch Day*: [docs/LIVEOPS.md](docs/LIVEOPS.md).

## Repo map

```
addons/liveforge/   the addon (runtime, editor, CLI, AGENTS.md); the only thing in the release zip
stack/              self-hosted Flagsmith: docker compose, bootstrap, server and demo overlays
demo/patch_day/     the demo game
liveops/            the public demo's Live Ops dashboard (web) and its small backend
skills/             the flagsmith-prove-it Agent Skill
experiments/        Track 1 pre-registration, data and analysis
docs/               progress log, Track 4 measurements, live-ops detail, deployment notes
tools/, test/, bots/  checks, QA scenes, unit tests, the bot crowd
```

Built with GDScript, Python (standard library), Docker Compose and Caddy, with three.js for the dashboard's 3D. Art by Kenney (CC0); voices made with Gradium; font Press Start 2P (SIL OFL). AI coding assistants were used during development.

**License:** [MIT](LICENSE). Flagsmith is BSD-3-Clause.
