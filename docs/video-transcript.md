# Demo video transcript

Watch it: https://youtu.be/GPFZjTHMofo · Length 2:57.5. Two narrator voices made with Gradium text-to-speech. The music and sound effects are synthesised; there are no third-party samples.
Every number below matches [ANALYSIS.md](../experiments/onboarding/ANALYSIS.md), `results.json` and [TRACK4_SKILL.md](TRACK4_SKILL.md).

**On screen:**
- Real recordings of *Patch Day*, the Godot editor with the Liveforge dock, the Live Ops dashboard and the self-hosted Flagsmith dashboard.
- Charts drawn from the real results.
- Gameplay is driven by a scripted autopilot pressing the game's real input actions.
- **Live changes:** both were recorded in a temporary clone of the Playtest environment, through the Admin API and the game's normal polling.
  - The Warden's `room_tuning.keep.warden_speed`: 118 → 40.
  - The room-1 `boss_speed`: 140 → 60.
- **Recording aids:**
  - The learn-by-doing room-1 clip was recorded with the game's QA switch that forces that variant.
  - The 2D room view in the editor shots is a recording-only preview; the game draws rooms in code at runtime.
- **The Ship winner dialog** is the live editor view. It includes players who joined after the results of record (06:41 UTC), and it was cancelled, not confirmed.
- The 700 sessions are bots, labelled as bots.


## Cold open (0:00.0)

- `0:00.6` **Narrator 1:** This game is already shipped. Watch the boss.
- `0:02.8` **Narrator 2:** One change in Flagsmith, and it slows down. Live. No rebuild, no store review.
- `0:07.8` **Narrator 1:** This is Liveforge: live-ops for Godot, on Flagsmith you host yourself.

## 01 · The why (0:12.2)

- `0:12.5` **Narrator 2:** Games are live services now, but Godot devs still patch blind.
- `0:16.0` **Narrator 1:** Rebuild, re-upload, wait, and hope. Unity has Gaming Services, Roblox has Experiments. Godot had no open-source live-ops.
- `0:23.2` **Narrator 2:** So we built it.

## 02 · Flagsmith is the brain (0:24.1)

- `0:24.5` **Narrator 1:** And Flagsmith isn't bolted on. It's the brain.
- `0:27.1` **Narrator 2:** Liveforge has no backend of its own. Flags, segments, traits, rollouts, experiments, results: all of it lives in Flagsmith.
- `0:34.5` **Narrator 1:** Pull Flagsmith out, and Patch Day is a frozen build. No tuning, no kill switch, no experiment.
- `0:39.7` **Narrator 2:** Self-hosted and open source: player data stays on your server, with no per-player bill.

## 03 · Track 3 · Build on self-hosted Flagsmith (0:44.1)

- `0:44.4` **Narrator 1:** One docker compose up: Flagsmith with Experimentation, Postgres and HTTPS. One click inside Godot connects it.
- `0:51.1` **Narrator 2:** Flip flags and edit values right in the editor. Experiment flags lock themselves.
- `0:55.5` **Narrator 1:** Bind any property in the inspector, drag the slider, and the running game follows.
- `0:59.7` **Narrator 2:** Typed flag code, view-as-player for any segment, and an export guard that blocks your admin key.
- `1:04.9` **Narrator 1:** In Patch Day, segments run a 50% rollout, a live event at each player's midnight, and hard mode for veterans. Layouts and tuning are JSON remote config.
- `1:13.6` **Narrator 2:** Agents get an AGENTS.md and a headless CLI. Reuse takes three steps: zip, compose up, import. And CI boots real Flagsmith on every push.

## 04 · Track 1 · Test something real (1:21.9)

- `1:22.3` **Narrator 1:** Then we tested something real.
- `1:23.7` **Narrator 2:** We pre-registered one hypothesis in git, before any traffic: learn-by-doing beats the tutorial screen on room-1 completion.
- `1:30.1` **Narrator 1:** Both versions sit behind one multivariate flag, 50/50, with exposures and metrics from real game events.
- `1:36.1` **Narrator 2:** 700 bot sessions that never read the flag played the real build.
- `1:39.3` **Narrator 1:** Completion went from 87.4% to 99.7%. Over 99.99% chance to win.
- `1:46.3` **Narrator 2:** But! The pre-registered guardrail broke: finishers took about 2 seconds longer.
- `1:50.8` **Narrator 1:** The A/A test is clean, the split is healthy, and our rule says a broken guardrail vetoes a win.
- `1:56.1` **Narrator 2:** So Ship winner, right in Godot, says keep control. The variant won, and we didn't ship it.

## 05 · Track 4 · Agent Skill (2:01.4)

- `2:01.8` **Narrator 1:** Who set that experiment up? Our Agent Skill: flagsmith-prove-it.
- `2:05.3` **Narrator 2:** It does the whole job with the Flagsmith CLI: pre-register, create the flag, metric and experiment, wire the code, check bucketing, start, complete, clean up.
- `2:14.1` **Narrator 1:** Humans approve at plan, start and ship. Production needs a quoted yes, and keys never hit the logs.
- `2:19.4` **Narrator 2:** Same job, same model: 764k tokens with the skill, 2.6M without. 3.4× fewer.
- `2:27.2` **Narrator 1:** Without it, the agent served the variant 85 s early. The skill creates it switched off, and checks before start.

## 06 · Try it live (2:33.2)

- `2:33.5` **Narrator 2:** Judges, it's all live: play on your phone, change the game from Live Ops, or log in to the real Flagsmith.

## 07 · Roadmap (2:39.2)

- `2:39.6` **Narrator 1:** Next: the Godot Asset Library, our skill upstreamed to the Flagsmith CLI, real-time push, and C# support.
- `2:46.1` **Narrator 2:** Liveforge. Ship your Godot game, then keep making it better.

## End card (2:49.5)

- `2:49.9` **Narrator 1:** Scan to play!

## End card

- **QR code:** https://play.maplestreettax.site
- **Live Ops:** https://play.maplestreettax.site/live/
- **Flagsmith:** https://dash.maplestreettax.site (judge login `judge@maplestreettax.site` / `toggle-wars-judge`)
- **Code:** https://github.com/Dogtags27/liveforge-godot
- **Tracks:** T3, T1, T4.
