# Submission form — draft answers

> Fill the `⟨…⟩` placeholders with real numbers on Sunday. Every number must match the README, the video and `experiments/onboarding/results.json`.
> Write plainly. No superlatives you can't back up, and no text aimed at graders.

---

## Part 1 — Project details

**Project title**
Liveforge — open-source live-ops for Godot, on self-hosted Flagsmith

**Tracks:** Track 3 (Build on Open Source Flagsmith) · Track 1 (Test Something Real) · Track 4 (Flagsmith Agent Skills)

**Demo video:** ⟨YouTube/Loom URL, under 3:00⟩
**GitHub repository:** ⟨https://github.com/…/liveforge⟩
**Live demo:** ⟨itch.io URL of *Patch Day* web build⟩

**What did you build, and what problem does it solve? Who would use it, and how does it work?**
> Godot developers have no open-source way to change a shipped game without a rebuild. Unity has Unity Gaming Services and Roblox has Experiments; as of Nov 26 there was no Flagsmith integration for Godot on GitHub or the Asset Library.
>
> Liveforge is a Godot 4.7 addon plus a one-command self-hosted Flagsmith stack. You install the addon, click *Start local Flagsmith*, then right-click any exported property and choose *Bind to Flagsmith*. From then on its value can be tuned live in running builds, targeted to player segments, and A/B tested, with results (lift, 95% credible interval, chance to beat control) and a *Ship winner* button inside the Godot editor.
>
> It's for indie and jam developers who want hotfixes, staged rollouts and experiments without a data team or a SaaS bill. It works over Flagsmith's REST API, so web, desktop and mobile builds are all supported.
>
> We proved it on *Patch Day*, a small web game, by running one pre-registered onboarding experiment (Track 1). A reusable Agent Skill, `flagsmith-prove-it`, set that experiment up and shipped the winner (Track 4).

**Which parts of Flagsmith did you use?**
> - Self-hosted Flagsmith (Docker Compose) with Experimentation and the Flagsmith-database warehouse.
> - Feature flags and typed remote config.
> - Identities and traits (including SemVer `game_version` and an int `local_day`).
> - Segments, segment overrides and multivariate flags.
> - Experiments: exposures, Occurrence and Mean metrics, guardrails, Bayesian results, SRM check, and `complete` with a rollout decision.
> - Admin API (from the editor) and the Flagsmith CLI (`feature create`, `feature variant add`, `evaluate --test`, `api`, `--json/--jq`).
> - Environments (dev / playtest / prod) and webhooks.
> - ⟨add Feature Health / prerequisites if stretch items shipped⟩

---

## Part 2 — Track details

**[Track 1] Walk us through your experiment**
> - **Hypothesis (pre-registered in commit ⟨hash⟩ before any traffic):** replacing the guided tutorial screen with learn-by-doing contextual prompts raises room-1 completion by at least 10 percentage points within the first 36 hours of traffic.
> - **Flag:** multivariate `onboarding_style`, with control `guided` and variant `learn_by_doing`, split 50/50 across 100% of identities. The exposure fires where the onboarding is actually shown.
> - **Primary metric:** `room_1_complete` (Occurrence, higher is better). **Guardrails:** `room_1_time` (Mean, lower is better) and `quit_before_room_1` (should not increase). All come from real in-game events.
> - **Traffic:**
>   - ⟨N⟩ simulated players: headless Godot instances playing the real build. The bots never read the flag and react only to what's on screen. Their behaviour profiles were committed in the pre-registration.
>   - ⟨M⟩ real human players as a separate, directional segment.
>   - An A/A run first validated bucketing (⟨result⟩).
> - **Results:** control ⟨n, rate⟩ vs learn_by_doing ⟨n, rate⟩. Lift ⟨x%⟩, 95% credible interval ⟨[a, b]⟩ (⟨crosses / clear of⟩ zero), chance to beat control ⟨p%⟩, so the result is ⟨winning / losing / inconclusive⟩ by Flagsmith's 95% / 5% thresholds. SRM: ⟨none⟩. Guardrails: ⟨…⟩. By segment: ⟨…⟩.
> - **Decision:** ⟨shipped learn_by_doing to 100% via `complete` / kept control⟩, approved in the Godot editor.
> - Full write-up: `experiments/onboarding/ANALYSIS.md`.

**[Track 1] Screenshots (max 3)**
1. The Flagsmith results analysis table.
2. The exposures / enrolment chart.
3. The experiment setup or segment breakdown.

**[Track 3] How did you build on self-hosted Flagsmith?**
> - **How we run it:** Flagsmith v⟨2.295.x⟩ via Docker Compose behind Caddy (HTTPS, so web builds can call it). `stack/bootstrap` creates the project, dev/playtest/prod environments, a client key and seed flags, and enables the Flagsmith-database warehouse.
> - **What we built around it:** a Godot addon (runtime SDK plus editor plugin) covering:
>   - setup wizard;
>   - flags dock;
>   - inspector "Bind to Flagsmith";
>   - typed code generation;
>   - view-as-player for segments;
>   - in-editor experiment results with Ship winner;
>   - an export guard that blocks admin keys from builds.
>
>   Also a roguelite starter template.
> - **How others reuse it:** install from the Godot Asset Library ⟨link⟩ or copy `addons/liveforge`, run `docker compose up` in `stack/`, and follow the 3-step quickstart. An outside tester got from clone to a first live flag in ⟨t⟩ minutes. MIT licensed.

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
> - **Tested with:** ⟨agent + model⟩.

**[Track 4] Token count for the demo run**
> ⟨total⟩ tokens (⟨input⟩ in / ⟨output⟩ out, ⟨k⟩ tool calls, ⟨t⟩ min), compared with ⟨baseline⟩ tokens for the same job by the same agent without the skill. Details are in `docs/TRACK4_SKILL.md`.

---

## Part 3 — Feedback (required; rewrite from your own experience)

Notes collected during research — keep only what you actually ran into:

**Worked well:**
- The REST API and Admin API cover everything an engine integration needs.
- CORS is open by default for SDK calls.
- Results JSON includes chance-to-win and the credible interval.
- `complete` with a rollout decision maps neatly to a "Ship winner" button.

**Got in the way:**
- The docs disagree on self-hosted warehouses: one self-hosting page still mentions ClickHouse in compose, while compose now uses Postgres.
- The CLI has no experiment or metric commands.
- Segment-rule edits don't fire `FLAG_UPDATED`.
- On v2.295.2, Feature Health requires both reason block lists.
- The experimentation demo app repo linked from Resources is not public.

**Want next:**
- An official Godot or GDScript SDK, or adoption of Liveforge.
- CLI `experiment` commands.
- Local-evaluation experiments.
