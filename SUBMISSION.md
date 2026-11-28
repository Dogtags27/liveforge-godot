# Submission form — draft answers

> Fill the `⟨…⟩` placeholders with real numbers on Sunday. Every number must match the README, the video and `experiments/onboarding/results.json`.
> Write plainly. No superlatives you can't back up, and no text aimed at graders.

---

## Part 1 — Project details

**Project title**
Liveforge — open-source live-ops for Godot, on self-hosted Flagsmith

**Tracks:** Track 3 (Build on Open Source Flagsmith) · Track 1 (Test Something Real) · Track 4 (Flagsmith Agent Skills)

**Demo video:** ⟨YouTube/Loom URL, under 3:00⟩
**GitHub repository:** https://github.com/Dogtags27/liveforge-godot
**Live demo:**
- Play *Patch Day* (desktop or phone): https://play.maplestreettax.site
- Live Ops dashboard (live usage, the A/B test, game controls anyone can change): https://play.maplestreettax.site/live/
- Flagsmith dashboard: https://dash.maplestreettax.site. Log in as `judge@maplestreettax.site` / `toggle-wars-judge`. The account can view and change flags but not delete them, and its password resets every 10 minutes.

**What did you build, and what problem does it solve? Who would use it, and how does it work?**
> Godot developers have no open-source way to change a shipped game without a rebuild. Unity has Unity Gaming Services and Roblox has Experiments; as of Nov 26 there was no Flagsmith integration for Godot on GitHub or the Asset Library.
>
> Liveforge is a Godot 4.7 addon plus a one-command self-hosted Flagsmith stack. You run `docker compose up` in `stack/`, click *Import local stack* in the Liveforge dock, then pick any exported property in the inspector's Liveforge panel and click *Bind*. From then on its value can be tuned live in running builds, targeted to player segments, and A/B tested. Results (lift, 95% credible interval, chance to beat control, guardrails, sample-ratio check) and a *Ship winner* button live inside the Godot editor.
>
> It's for indie and jam developers who want hotfixes, staged rollouts and experiments without a data team or a SaaS bill. It works over Flagsmith's REST API, so web, desktop and mobile builds are all supported.
>
> We proved it on *Patch Day*, a small Godot game, by running one pre-registered onboarding experiment with a concurrent A/A check (Track 1). A reusable Agent Skill, `flagsmith-prove-it`, set up and started both experiments through the Flagsmith CLI (Track 4). The variant won on its primary metric, but it breached a pre-registered guardrail, so the binding rule keeps control. The editor's Ship winner applies that same rule.

**Which parts of Flagsmith did you use?**
> - Self-hosted Flagsmith (Docker Compose) with Experimentation and the Flagsmith-database warehouse.
> - Feature flags and typed remote config.
> - Identities and traits, including `game_version`, an int `local_day` and `cohort`. Transient identities power the editor's "view as player".
> - **Segments and segment overrides:**
>   - a live event switches on at each player's local midnight with JSON content;
>   - a 50% percentage-split staged rollout of new rooms, plus a `testers` segment (`IN`);
>   - a `veterans` segment on a gameplay trait (`runs_completed`) that serves hard mode.
> - **JSON remote config as live content:**
>   - room order (a kill switch), whole room layouts, enemy tuning and par times;
>   - home-screen splash lines;
>   - validated and clamped in the game, applied mid-run with patch notes.
> - Multivariate flags.
> - Experiments:
>   - exposures (`$flag_exposure`);
>   - Occurrence and Mean metrics, with guardrails;
>   - Bayesian results;
>   - `complete` with a rollout decision.
>
>   We compute the sample-ratio check locally because 2.295.2 returns `srm_p_value: null`.
> - Admin API (from the editor) and the Flagsmith CLI (`feature create`, `feature variant add`, `evaluate --test`, `api`, `--json/--jq`).
> - Environments: Development / Playtest / Production.

---

## Part 2 — Track details

**[Track 1] Walk us through your experiment**
> - **Hypothesis:**
>   - Pre-registered in commit `7acc6e0` (Nov 27, 06:32 UTC), before any experiment existed.
>   - Replacing the guided tutorial screen with learn-by-doing contextual prompts raises room-1 completion by at least 10 percentage points within the first 36 hours of traffic.
> - **Flag:**
>   - Multivariate `onboarding_style`: control is the guided panel, the variant is `learn_by_doing`.
>   - Split 50/50 across 100% of identities.
>   - The exposure fires on the first frame the onboarding is on screen.
> - **Metrics:**
>   - **Primary:** `room_1_complete` (Occurrence, higher is better).
>   - **Guardrails:** `room_1_time` (Mean, lower is better, should not increase) and `quit_before_room_1` (Occurrence, should not increase).
>   - All come from real in-game events.
> - **Traffic:**
>   - **Bots:** 700 sessions of headless Godot playing the real build. 688 were exposed; the other 12 got flags too late to be shown their variant, so by design they sent no exposure.
>   - **Variant-blind:** the bots never read the flag. They react only to on-screen text, with behaviour profiles committed in the pre-registration.
>   - **Concurrent A/A:** a second flag, `aa_check`, ran on the same identities.
>   - **Human players:** none yet. They will be reported separately, as directional only.
> - **Results (Flagsmith):**
>   - **Completion:** control 319/365 (87.4%) vs learn_by_doing 322/323 (99.7%).
>   - **Lift:** +14.1%, 95% credible interval +9.6% to +18.6% (clear of zero).
>   - **Chance to beat control:** > 99.99%, so a **win** by Flagsmith's 95% / 5% thresholds. In absolute terms that is +12.3 pp, 95% interval +8.8 to +15.8 pp.
>   - **SRM:** p = 0.109, healthy.
>   - **A/A:** lift +1.2%, CI −2.9% to +5.3%, chance 72%, so inconclusive, as expected.
> - **Guardrails:**
>   - `room_1_time` **breached:** completers took 8.07 s vs 5.97 s, ≈ 100% likely slower.
>   - `quit_before_room_1` moved the good way: 12.6% → 0.3%.
> - **By bot profile:** the whole completion gain is novices (65% → 99%); casual and expert players finished 100% in both arms. The time cost was largest for novices (+3.5 s).
> - **Decision:** **keep control.**
>   - The pre-registered rule lets a breached guardrail veto a win, and we followed it.
>   - It is executed through Flagsmith `complete` (rollout decision = control) from the editor's Ship winner, which applies the same rule.
> - **What we learned:**
>   - One in ten players quit at a text wall before playing.
>   - Our time guardrail starts at the first movement input, so it never counted reading the guided panel but did count reading the in-play prompts. A follow-up should time from the first frame.
>   - Flagsmith's Mean counts non-finishers as 0 s.
>   - Analysing the results exposed a double-flip bug in our editor's guardrail verdicts. It is fixed, with tests, and was fixed before any decision.
> - **Full write-up:** `experiments/onboarding/ANALYSIS.md`. The raw Flagsmith payloads are in `results.json` and `aa_results.json`.

**[Track 1] Screenshots (max 3)**
1. The Flagsmith results analysis table.
2. The exposures / enrolment chart.
3. The experiment setup or segment breakdown.

**[Track 3] How did you build on self-hosted Flagsmith?**
> - **How we run it:** Flagsmith v2.295.2 via Docker Compose behind Caddy (HTTPS, so web builds can call it). The public demo runs this stack on one small AWS EC2 server. `stack/bootstrap` creates the project, dev/playtest/prod environments, a client key and seed flags, and enables the Flagsmith-database warehouse.
> - **What we built around it:** a Godot addon (runtime SDK plus editor plugin) covering:
>   - one-click *Import local stack*;
>   - flags dock;
>   - inspector *Bind to Flagsmith* with live tuning;
>   - typed code generation;
>   - view-as-player for segments, using transient identities;
>   - in-editor experiment results with a guardrail-aware Ship winner;
>   - an export guard that blocks admin keys from builds;
>   - an SDK-only public edge in Caddy, which allows only identities, flags and events and returns 404 for admin and dashboard routes.
>
>   Also *Patch Day*, a small demo game, and a variant-blind bot crowd for testing experiments before players arrive.
> - **Verification:** CI starts the real stack in GitHub Actions on every push, runs a headless Godot smoke test against it, and checks the edge allow-list.
> - **How others reuse it:**
>   - Download the versioned addon zip from GitHub Releases. It contains only `addons/liveforge`, with no server names or keys.
>   - Run `docker compose up` in `stack/`, and follow the 3-step quickstart.
>   - Coding agents get `addons/liveforge/AGENTS.md` and a headless CLI (`godot --headless -s res://addons/liveforge/cli.gd -- help`).
>   - MIT licensed.

**[Track 4] What does your skill do?**
> - **Workflow:** `flagsmith-prove-it` takes an agent through the whole "prove it works" job:
>   - preflight;
>   - dry-run plan and pre-registration;
>   - flag and variants (`flagsmith feature create`, `feature variant add --key`);
>   - metric and experiment (`flagsmith api …/experiment-metrics/`, `…/experiments/` with `--input -`);
>   - wiring code from SDK adapters (JS, Python, GDScript);
>   - bucketing check (`flagsmith evaluate --identity … --test`);
>   - start;
>   - compact monitoring (`--json --jq`);
>   - human decision;
>   - `…/complete/` with the rollout decision;
>   - a cleanup PR via `gh`.
>
>   It's resumable through a state file, so a multi-day experiment spans sessions.
> - **Safety:**
>   - A dry-run plan comes before any write.
>   - A human approves at plan, start and ship.
>   - It refuses production environments unless the user explicitly confirms.
>   - It never deletes, it's safe to re-run, and every API call is logged.
> - **Tested with:**
>   - Claude Code, model `claude-opus-5-5`, on self-hosted Flagsmith 2.295.2 with CLI v2.0.0.
>   - It ran end to end in a Playtest rehearsal (complete included).
>   - It also started the real Track 1 experiment and its A/A check (phases 0–7, both jobs), followed literally with no failed step.

**[Track 4] Token count for the demo run**
> - **The demo run** (starting the real Track 1 experiment and its A/A check, phases 0–7):
>   - **614,458 tokens:** 597,485 input (557,177 of them cache reads) and 16,973 output.
>   - 17 tool calls in 3 min.
>   - Claude Code with `claude-opus-5-5`, measured from the session transcript.
> - **Like-for-like on fresh features:**
>   - With the skill: 763,977 tokens, 20 tool calls, 3 min 5 s.
>   - The same agent and job without the skill: 2,617,215 tokens, 38 tool calls, 6 min 32 s. That is 3.4× more tokens.
>   - The no-skill run also served the variant before the experiment started.
> - **Details:** `docs/TRACK4_SKILL.md` (one run each, so read it as an order of magnitude).

---

## Part 3 — Feedback (required; rewrite from your own experience)

Notes collected during research — keep only what you actually ran into:

**Worked well:**
- The REST API and Admin API cover everything an engine integration needs.
- CORS is open by default for SDK calls.
- Results JSON includes chance-to-win and the credible interval.
- `complete` with a rollout decision maps neatly to a "Ship winner" button.

**Got in the way:**
- **The coding-agent setup page's create body** (`experiment_rollout.enabled: true`) serves the variant as soon as the experiment is created, before `start`. Our no-skill baseline agent followed it and served the variant for about 85 s ([draft issue](docs/upstream-issue-rollout.md)).
- **`srm_p_value` is always `null`** for experiments, because the expected split is read from the environment default ([draft issue](docs/upstream-issue-srm.md)).
- **Mean metrics average over every exposed identity:** a player who never sent the event counts as 0. For a time-to-finish metric, completion leaks into the mean. This is worth documenting.
- The docs disagree on self-hosted warehouses: one self-hosting page still mentions ClickHouse in compose, while compose now uses Postgres.
- The CLI has no experiment or metric commands.
- Segment-rule edits don't fire `FLAG_UPDATED`.
- On v2.295.2, Feature Health requires both reason block lists.
- The experimentation demo app repo linked from Resources is not public.

**Want next:**
- An official Godot or GDScript SDK, or adoption of Liveforge.
- CLI `experiment` commands.
- Local-evaluation experiments.
