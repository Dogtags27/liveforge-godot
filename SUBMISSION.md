# Submission form: final answers

Paste-ready text for the WeMakeDevs × Flagsmith Toggle Wars form. Every number matches the README, the demo video, `experiments/onboarding/results.json`, `ANALYSIS.md` and `docs/TRACK4_SKILL.md`.

---

## Part 1: Project details

**Project title**
```text
Liveforge: change a shipped Godot game live, on self-hosted Flagsmith
```

**Tracks:** Track 1 (Test Something Real) · Track 3 (Build on Open Source Flagsmith) · Track 4 (Flagsmith Agent Skills)

**Demo video:** https://youtu.be/GPFZjTHMofo

**GitHub repository:** https://github.com/Dogtags27/liveforge-godot

**Live demo:** https://play.maplestreettax.site

**What did you build, and what problem does it solve? Who would use it, and how does it work?**
```text
Godot developers ship blind. When a boss is too hard or a tutorial loses players, the only fix is rebuild, re-upload, wait for store review and hope. Unity has Gaming Services and Roblox has Experiments; when we started on Nov 26, Godot had no Flagsmith integration on GitHub or the Asset Library and no open-source live-ops at all.

Liveforge closes that gap: a GDScript-only Godot 4.7 addon (an 86 KB release zip) plus a one-command self-hosted Flagsmith stack.

- In the game: a Liveforge autoload whose getters never block a frame (live value, then cached, then baked defaults, then the code default), typed remote config, traits, exposures and events with an offline queue. Desktop, web and phone builds.
- In the editor: a Flagsmith dock (flip flags, edit values inline; flags inside a running experiment lock themselves), "Bind to Flagsmith" on any inspector property with a live slider, typed code generation, view-as-player for segments, in-editor experiment results with a guardrail-aware Ship winner, and an export guard that fails the build if the admin key is inside it.
- For coding agents: AGENTS.md, a headless CLI (status, flags, codegen, create, set, experiments, check) and the flagsmith-prove-it Agent Skill.

Flagsmith is not bolted on; it is the whole back end. Liveforge has no server of its own: every flag, segment, identity, trait, rollout, experiment and result lives in Flagsmith. Remove it and the game is a frozen build again.

Proof you can check right now:
- Patch Day, a 4-room game where every lever is a flag, is live at https://play.maplestreettax.site (it plays on phones).
- In the demo video, a Flagsmith write of warden_speed 118 → 40 reached the running game through its normal polling and showed on screen 0.9 s later, with in-game patch notes. No rebuild.
- One pre-registered A/B test ran end to end in Flagsmith Experimentation. The variant won, and we kept control because a pre-registered guardrail broke.
- Change the live game yourself at https://play.maplestreettax.site/live/, and inspect the real self-hosted Flagsmith at https://dash.maplestreettax.site (judge@maplestreettax.site / toggle-wars-judge).

Who it is for: indie and game-jam Godot teams who want hotfixes, staged rollouts, live events and experiments without a data team or a per-player SaaS bill. Reuse in three steps: download the release zip, run docker compose up, click "Import local stack" in the dock.
```

**Which parts of Flagsmith did you use?**
```text
Each one does real work in the shipped game:

- Self-hosted Flagsmith 2.295.2 (Docker Compose: API, task processor, Postgres, Caddy HTTPS) with Experimentation on the Flagsmith-database warehouse. Our bootstrap creates the project, three environments, keys, seed flags and the warehouse connection.
- Feature flags and typed remote config: player_speed, boss_speed, dash_enabled, heart_pickups, difficulty, patch_notes_enabled, story_enabled and more (22 features).
- JSON remote config as live content: room_order (also the kill switch), room_layouts (whole room layouts), room_tuning (enemy speeds and bursts), splash_texts. All of it is validated and clamped in-game, and applied mid-run with patch notes.
- Identities and traits: platform, locale, game_version, engine_version, local_day, cohort, runs_completed. Transient identities power the editor's view-as-player.
- Segments and segment overrides:
  - new_rooms_rollout: a 50% percentage split that stages rooms 2–4.
  - local_day: a live event that starts at each player's own midnight, with JSON content.
  - veterans: on runs_completed, it serves hard mode.
  - testers: an IN rule.
- Multivariate flags and Experimentation:
  - onboarding_style and a concurrent aa_check;
  - $flag_exposure events;
  - Occurrence and Mean metrics, with guardrails;
  - Bayesian results (lift, 95% credible interval, chance to win);
  - complete with a rollout decision.
- Environments: Development (the live game and the real experiment), Playtest (rehearsals and Track 4 benchmark runs), Production.
- The Admin API, used by the editor dock, the headless CLI and the Live Ops controls.
- Flagsmith CLI v2, used by the Agent Skill: feature create, feature variant add, evaluate --test, api, --jq.
- The SDK REST API from the game, through an SDK-only edge: identities, flags and events only. Admin and dashboard routes return 404, checked in CI.
```

---

## Part 2: Track details

**[Track 1] Walk us through your experiment**
```text
Hypothesis: replacing the guided tutorial screen with learn-by-doing contextual prompts raises room-1 completion by at least 10 percentage points.
- It was pre-registered in git commit 7acc6e0 (2026-11-27 06:32 UTC), before any experiment existed.
- The binding rule was written in advance: a breached guardrail vetoes a win.

Versions behind a flag:
- Multivariate onboarding_style. Control is the guided tutorial panel; the variant is learn_by_doing prompts.
- 50/50 split, with 100% of identities enrolled.
- The exposure ($flag_exposure) fires on the first frame the onboarding is on screen, not when the flag is read.

Metrics, all from real in-game events:
- Primary: room_1_complete (Occurrence, higher is better).
- Guardrails: room_1_time (Mean, must not increase) and quit_before_room_1 (Occurrence, must not increase).

Traffic (simulated, and labelled as such):
- 700 sessions of the real build running headless, played by variant-blind bots. They never read the flag; they react only to on-screen text, using novice, casual and expert profiles fixed in the pre-registration.
- 688 sessions were exposed. The other 12 got flags too late to be shown a variant, so by design they sent no exposure.
- A concurrent A/A test (aa_check) ran on the same identities.
- Bots carry cohort=bot. Human players are a separate cohort.

Results (Flagsmith, results of record):
- Completion: control 319/365 (87.4%) vs learn_by_doing 322/323 (99.7%).
- Lift +14.1%, 95% credible interval +9.6% to +18.6%.
- Chance to beat control > 99.99%: a win at Flagsmith's thresholds.
- In absolute terms that is +12.3 pp (95% CI +8.8 to +15.8), so "at least 10 pp" is not established at 95%.

But the guardrail broke:
- room_1_time: finishers took 8.07 s vs 5.97 s (+2.1 s). Flagsmith's Mean shows +54.2%, with a 0.0% chance it improved.
- quit_before_room_1 went the good way: 12.6% → 0.3%.

Can we trust it?
- The A/A came back inconclusive, as it should: lift +1.2%, CI −2.9% to +5.3%, chance 72%.
- The sample ratio 365/323 gives p = 0.109, which is healthy. We compute it ourselves, because 2.295.2 returns srm_p_value: null.

Why it happened:
- The whole gain is novices: 65% → 99%. Casual and expert players finished 100% in both arms.
- One in ten players quit at the text wall before playing. Learn-by-doing removed that, at the cost of slower finishes.

Decision: keep control. The variant won and we still did not ship it, because we said in advance what would stop us. The editor's Ship winner applies the same rule and executes it with Flagsmith's complete (rollout decision = control).

What we learned, reported rather than hidden:
- Our time guardrail starts at the first movement input. It never counted reading the guided panel, but it did count reading the in-play prompts.
- Flagsmith's Mean counts non-finishers as 0 s. Both views show the breach.
- Analysing the results exposed a guardrail-verdict bug in our editor. We fixed it, with tests, before any decision.

Full write-up: experiments/onboarding/ANALYSIS.md. The raw Flagsmith payloads are in results.json and aa_results.json.

About the screenshots: they show the live Flagsmith page (28 Nov, 11:04 UTC). It includes two human players who joined after the results of record, so it reads 367/324 and +14.0%. The results of record above were taken at 06:41 UTC from bot traffic only.
```

**[Track 1] Screenshots (3):** `demo-video/out/submission/` (outside the repo):
1. `t1_1_onboarding_experiment_results.jpg`
2. `t1_2_aa_check_results.jpg`
3. `t1_3_metrics_from_real_events.jpg`

**[Track 3] How did you build on self-hosted Flagsmith?**
```text
How we run it: self-hosted Flagsmith 2.295.2 on Docker Compose.
- The stack: Postgres, the Flagsmith API and task processor, Caddy for HTTPS, and a one-shot bootstrap.
- The bootstrap creates the project, the Development, Playtest and Production environments, the client and admin keys and seed flags, and connects the Flagsmith-database warehouse so Experimentation works.
- docker compose up -d in stack/ runs it on a laptop. The same stack plus one overlay file runs our public demo on one small AWS EC2 server.

What we built around it:
1. A Godot 4.7 plugin, GDScript only with no native code: a runtime SDK plus editor tooling.
   - The Liveforge dock: connection status, flags with switches and inline edits, locks on flags inside a running experiment, and experiment results with a guardrail-aware Ship winner that calls complete.
   - Inspector "Bind to Flagsmith": any exported property becomes remote config, with a live slider that tunes the running game.
   - Typed code generation (Flags.boss_speed()), view-as-player for segments through transient identities, and an export guard that fails any build containing the admin key.
   - A headless CLI and AGENTS.md, so coding agents and CI can drive it too.
2. An SDK-only public edge in Caddy. Only identities, flags and events are reachable from the internet; admin and dashboard routes return 404.
3. A Live Ops dashboard. It reads live players, the funnel and the A/B results straight from Flagsmith's own Postgres through a read-only role. Its controls are clamped and rate-limited, and write through the Admin API: https://play.maplestreettax.site/live/
4. Patch Day, a starter game that demonstrates every pattern: staged rollout, kill switch, live event at local midnight, veteran hard mode, JSON content, patch notes and an A/B test.

How another developer reuses it, in three steps:
1. Download liveforge-0.1.0.zip from GitHub Releases. It's 86 KB and contains only the addon, with no server names or keys.
2. Run docker compose up in stack/.
3. Click "Import local stack".

Proof it keeps working: on every push, CI boots the real stack in GitHub Actions, runs headless Godot against it and checks the edge allow-list. The addon has 106 unit tests.
```

**[Track 4] What does your skill do?**
```text
flagsmith-prove-it takes an agent through the whole "prove this change works" job, not a single command:
- Preflight: checks the CLI, auth, Experimentation and the warehouse (flagsmith api version/, …/warehouse-connections/).
- A dry-run plan and a pre-registration, committed to git.
- The multivariate flag: flagsmith feature create, then feature variant add --key --weight 0.
- The metric and the experiment: flagsmith api "$A/experiment-metrics/" --input -, then "$A/experiments/" --input -. The experiment is created with its rollout OFF.
- Wiring exposures and conversions into the code, with JavaScript, Python or GDScript adapters.
- A bucketing check on 40 identities: flagsmith evaluate --identity … --test --jq.
- Start, then compact monitoring through --jq and a summary.jq filter.
- A human decision, then …/complete/ with the rollout decision.
- A cleanup branch that deletes the losing code path.

A state file makes it resumable across sessions, so a multi-day experiment doesn't need one long chat.

How it stays safe around production:
- Nothing is written until a human approves the plan. Start and complete each need their own recorded "yes", and the state script refuses to continue without it.
- Any production-looking environment needs the human's exact words quoted back.
- Keys are redacted from the state file and the audit log. It never deletes, and every Flagsmith call is logged.
- It closes a real gap. The coding-agent docs create experiments with experiment_rollout.enabled: true, which serves the variant before start; our no-skill baseline agent did exactly that for about 85 s. The skill creates the rollout disabled and proves enabled=false on 40 identities before it asks to start.

Tested with Claude Code (model claude-opus-5-5) on self-hosted Flagsmith 2.295.2 and Flagsmith CLI v2.0.0:
- It set up and started the real Track 1 experiment and its A/A check.
- It ran the full flow, complete included, in a Playtest rehearsal.
- Stdlib tests cover the approval gates, the production guard and key redaction.
- It uses only the released CLI, so it can drop straight into the skills collection (flagsmith-cli issue #67).
```

**[Track 4] Token count for your demo run**
```text
The run that created and started the real Track 1 experiment and its A/A check (phases 0–7):
- 614,458 tokens: 597,485 input (557,177 of them cache reads) and 16,973 output.
- 17 tool calls, about 3 minutes.
- Claude Code with claude-opus-5-5, counted from the session transcript.

The like-for-like benchmark shown in the video: the same job on fresh features, the same model, one run each.
- With the skill: 763,977 tokens, 20 tool calls, 3 min 5 s, and no premature exposure.
- Without the skill: 2,617,215 tokens, 38 tool calls, 6 min 32 s, and the variant was live to players about 85 s before start.
- That is 3.4× fewer tokens with the skill.
```

---

## Part 3: Feedback

**What did you like about Flagsmith, and what would you improve?**
```text
What worked:
- Self-hosting really is one compose file. The API, task processor and Postgres came up together, and Experimentation runs on the Flagsmith-database warehouse with no extra infrastructure.
- Experiment results are decision-ready. Lift, the 95% credible interval and chance to win come per metric, and guardrails are first-class, so they mapped one to one onto our "Ship winner" button. complete with a rollout decision turns a result into an action.
- evaluate --identity --test and --jq turned a 40-identity bucketing check into one loop with tiny output. That is a big part of why the skill uses 3.4× fewer tokens.
- Transient identities let the editor preview any segment without creating real identities.

What got in the way (the evidence is in our repo):
- The "set up with a coding agent" docs create experiments with experiment_rollout.enabled: true, which serves the variant before start. An agent following them exposed players for about 85 s. We drafted an issue: docs/upstream-issue-rollout.md.
- srm_p_value is always null on 2.295.2, so we compute the sample ratio ourselves (docs/upstream-issue-srm.md).
- Mean metrics count every exposed identity, so a non-finisher counts as 0 s and completion leaks into a time metric. A "converters only" option, or a clear note in the docs, would help.
- Reading experiment results requires environment admin. A view-only reviewer gets 403, and the UI says "Data warehouse not configured" rather than naming a missing permission.
- The results banner says "71% Winner Probability Confirmed … Consider rolling out b" for our A/A test, which is 71%, well below the 95% win threshold. A "not yet conclusive" state would stop teams shipping noise.
- The CLI has no experiment or metric commands yet, so everything goes through flagsmith api.

What we would like next: CLI experiment and metric commands, a read-only experiments permission, converter-only Means, and a Godot SDK listed in the docs. We would love Liveforge to be it.
```
