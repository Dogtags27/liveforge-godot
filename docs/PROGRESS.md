# Build progress log

Living log so any session (or teammate) can pick up where the last one stopped. Newest first. Gates and owners are in [PLAN.md](../PLAN.md) §7.

## Status by stage

| Stage | Gate | State |
|---|---|---|
| 1 | First flag read in a running game; event accepted (202) | ✅ Fri Nov 27: `tools/smoke.ps1` PASS, CI green |
| 2 | Pre-registration committed; A/A run with bots | 🚧 game, bots and skill in progress (agents) |
| 3 | Real experiment running (bots + humans) | ⏳ humans need the public edge (ping list) |
| 4 | Every core wow works | 🚧 addon side done (see below); game side in progress |
| 5 | Feature freeze; winner shipped | ⏳ |
| 6 | Video uploaded | ⏳ needs the team (recording) |
| 7 | Submit | ⏳ needs the team (form) |

## Addon features, all verified on Godot 4.7.2

| Feature | Verified by |
|---|---|
| Runtime SDK: typed getters, cache → live → defaults, events with retry and offline queue, bindings | 27 GUT tests; `tools/smoke.ps1` PASS against the live stack |
| Dock: Import local stack, live flag list | headless editor boot, no errors |
| Inspector **Bind to Flagsmith** and live tuning | `tools/admin_probe.ps1` (create feature → set value → SDK serves it) |
| Experiments tab: hero tiles, forest plot, table, SRM warning, **Ship winner** | verdict unit tests; awaiting a running experiment for a live check |
| View as player: personas, Play as, forced variants, events off in preview | live run: forced `learn_by_doing`, 0 events sent |
| Export guard (admin-key leak = skipped file + failed export) and baked defaults | unit tests |
| Debug overlay (F10) and preview badge | parse and boot checked; a visual check comes with the game |
| Typed codegen `Flags.<name>()` | unit tests, plus a live probe that generates and compiles from the real project |
| SDK-only public edge (Caddy :8090) | local allow-list test: SDK 200/202; admin, dashboard and DELETE 404 |
| Web export preset and `tools/export_web.ps1` | templates installed (SHA512 verified); export runs once the game's main scene lands |

## Log

### Fri Nov 27
- **Stage 1 done:** stack, runtime, dock and tests. Smoke test PASS; CI green on GitHub.
- **Inspector:** Bind to Flagsmith, live tuning, and the editor Admin API client. Verified live.
- **Parse check:** CI now has a real parse check. `--import` and `--check-only` miss errors, so a headless project scene compiles every script with `can_instantiate()`. Verified that it fails on a broken script.
- **Editor tooling:**
  - Experiments tab with Ship winner.
  - View as player.
  - Export guard.
  - Overlay.
  - Typed codegen.
- **Web:** SDK-only edge, web export pipeline, and web templates.
- **Fixes:**
  - `localhost` → `127.0.0.1`, because Godot resolves `localhost` to IPv6 and Docker listens on IPv4 only.
  - The colour round-trip test allows 8-bit quantisation.

## Needs a human (ping list)

1. **Approve the public tunnel** when we want real human players: `powershell -ExecutionPolicy Bypass -File tools\public_edge.ps1`. It exposes only the SDK edge, not admin or the dashboard. The agent's permissions blocked opening a public tunnel, which is the right call for an internet-facing action.
2. **Hosting the web build**: an itch.io page (needs your account), or GitHub Pages on this repo (say yes and the agent can publish it with `gh`).
3. **One-minute UI check** in the Godot editor: open the project, select the Boss node in `demo/patch_day`, use the inspector's Liveforge panel to **Bind** a property, drag the live slider, and watch the running game change. Headless runs can't click the inspector.
4. **Push to GitHub** when convenient (CI runs on push).
5. **Sunday:**
   - Record the video (≤ 2:55).
   - Fill the submit form (SUBMISSION.md).
   - Post the web build in Discord for the human cohort.
6. **Optional:** rename `stack/env.example` → `stack/.env.example`. The agent's permission rules block `.env*` paths.
