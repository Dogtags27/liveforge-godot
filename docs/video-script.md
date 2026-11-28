# Demo video: recording script (target 2:50, hard limit 3:00)

> **Superseded.** The final cut (2:57.5, two narrators) is transcribed with timestamps in [video-transcript.md](video-transcript.md). This file is the original shot plan.

One continuous story for all three tracks. The voice-over (VO) is about 400 words at a calm pace. Every number below matches [ANALYSIS.md](../experiments/onboarding/ANALYSIS.md) and [TRACK4_SKILL.md](TRACK4_SKILL.md). If one changes, change it here too.

**Before recording**
- Stack up (`docker compose up -d` in `stack/`).
- The project open in Godot 4.7.2, with the Liveforge dock imported.
- Patch Day running from the editor (F5) in a window beside it.
- Captions on. Name every Flagsmith feature out loud: a grader reading the transcript only gets what is said.

| Time | On screen | VO |
|---|---|---|
| 0:00–0:12 | The game runs. Inspector → Liveforge panel → `boss_speed` bound → drag the live slider from 140 to 80. The boss slows and a patch-note toast pops up. | "This is a running Godot game. I'm slowing its boss down from the Godot editor, through Flagsmith I host myself. No rebuild, no re-upload." |
| 0:12–0:25 | Terminal: `docker compose up -d`. Dock: **Import local stack** → the flag list fills in. | "Godot has no open-source live-ops. Liveforge is one addon plus one `docker compose up`: self-hosted Flagsmith with Experimentation, Postgres and HTTPS." |
| 0:25–1:00 | 1) Bind a new property → a feature appears in Flagsmith. 2) **Generate typed flags** → `Flags.boss_speed()`. 3) **View as** "already Saturday" → **Play as** → the *Toggle Wars Weekend* ribbon. Switch to "still Friday" → no ribbon. 4) Export with the admin key planted in a file → the export fails. | "Bind creates the Flagsmith feature and makes it remote config. Typed accessors come from your real project. View-as-player evaluates personas as transient identities: this live event is a segment override on a `local_day` trait, so it starts at each player's own midnight. The admin key can never ship: the export guard fails the build." |
| 1:00–1:25 | Claude Code runs `flagsmith-prove-it`: the dry-run plan → "approve" → the Flagsmith CLI creates metrics and the experiment → 40-identity bucketing check → start. A token counter is on screen. | "Our Agent Skill takes a coding agent from hypothesis to a started experiment with the Flagsmith CLI, and asks a human at plan, start and ship. Same job, same model: about 760 thousand tokens with the skill, 2.6 million without, 3.4 times fewer. And without it, the agent served the variant before the experiment started." |
| 1:25–2:10 | The hypothesis card (commit `7acc6e0`, before traffic) → bots playing headless → Flagsmith results page: 87.4% vs 99.7%, > 99.99% → the guardrail row: room time up → the A/A row: inconclusive → the by-profile table. | "We pre-registered one experiment: does learn-by-doing beat a tutorial screen? 700 bot players that never read the flag played the real build. Room-1 completion went from 87.4 to 99.7 percent. Flagsmith gives it a better than 99.99 percent chance of beating control. But the pre-registered guardrail, time in room 1, got worse, by about two seconds. A concurrent A/A test was inconclusive, as it should be, and the split is healthy. The gain is all novices who quit at the text wall." |
| 2:10–2:35 | Godot editor → Experiments tab → **Ship winner…** → the dialog: "guardrail room_1_time was breached: keep control" → **Keep control** → Flagsmith `complete` (control) → the flag list updates. | "So the editor's Ship winner applies the rule we wrote in advance, and keeps control. The variant won, and we still didn't ship it, because we said up front what would stop us. We also found that our guardrail didn't count reading time in the guided arm, and that's in the write-up." |
| 2:35–2:55 | End card: *Liveforge* · Tracks 3 · 1 · 4 · the Flagsmith features used · the repo URL · the live demo URL. | "Liveforge: open-source live-ops for Godot on Flagsmith you host. Everything is in the repo, including the raw results." |

**Don't**
- Don't claim humans played unless a human cohort exists by Sunday. If it does, add one sentence with its count, labelled directional.
- Don't show `stack/.liveforge/credentials.json` or the EditorSettings admin key on screen.

**After recording:** paste the final VO into `docs/video-transcript.md` and commit it.
