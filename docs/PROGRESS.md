# Build progress log

Living log so any session (or teammate) can pick up where the last one stopped. Newest first. Gates and owners are in [PLAN.md](../PLAN.md) §7.

## Status by stage

| Stage | Gate | State |
|---|---|---|
| 1 | First flag read in a running game; event accepted (202) | ✅ Fri Nov 27: `tools/smoke.ps1` PASS, CI green |
| 2 | Pre-registration committed; A/A run with bots | 🚧 in progress |
| 3 | Real experiment running (bots + humans) | ⏳ |
| 4 | Every core wow works | ⏳ |
| 5 | Feature freeze; winner shipped | ⏳ |
| 6 | Video uploaded | ⏳ (needs the team: recording) |
| 7 | Submit | ⏳ (needs the team: form) |

## Log

### Fri Nov 27
- Stage 1 done:
  - **Stack:** `stack/` (Flagsmith 2.295.2, Postgres, task processor, Caddy HTTPS, idempotent bootstrap).
  - **Runtime SDK, dock and tests:** 13 tests, 659 asserts.
  - **Smoke test:** PASS against the live stack. CI is green on GitHub.
- **Fix:** Godot resolves `localhost` to `::1` while Docker binds IPv4, so the runtime now normalises `localhost` to `127.0.0.1` outside browsers.
- **Seed flags:** `double_jump` was replaced by `dash_enabled`, since *Patch Day* is a top-down game. Existing stacks keep the old flag until reset; the bootstrap adds the new one on its next run.
- **Started:**
  - *Patch Day* room 1 with a bot interface (agent).
  - The `flagsmith-prove-it` skill (agent).
  - Inspector binding and live tuning (main).

## Needs a human (ping list)

- Push to GitHub when a milestone lands. CI runs on push.
- **Sunday:**
  - Record the video.
  - Fill the submit form (SUBMISSION.md has drafts).
  - Post the web build in Discord for the human cohort.
- **Optional:** rename `stack/env.example` → `stack/.env.example`. The agent's permission rules block `.env*` paths.
