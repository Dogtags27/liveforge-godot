# Liveforge — context for coding agents

**What this is:** Liveforge, an open-source, self-hosted live-ops stack for Godot 4.7, built on Flagsmith. It's our entry for WeMakeDevs × Flagsmith **Toggle Wars**.
**Deadline:** submissions close Nov 29 2026, 20:00 IST. Target submit Sun 16:00 IST. No late entries.

## Read first
- [PLAN.md](PLAN.md): the decision, scope (core vs stretch ladder), architecture, T1 experiment design, T4 skill design, repo layout, schedule and gates, video script.
- [API_NOTES.md](API_NOTES.md): **verified** Flagsmith REST, Admin API and CLI shapes, plus Godot 4.7 API notes. Follow it exactly; don't guess endpoints.
- [SUBMISSION.md](SUBMISSION.md): draft answers for the submit form.

## Key decisions (don't re-litigate)
- **One project in three tracks.** T3 (primary: the Godot addon + self-hosted stack), T1 (one pre-registered experiment in the *Patch Day* demo game), T4 (the generic Agent Skill `flagsmith-prove-it`, using the Flagsmith CLI). No T2.
- **Godot 4.7.2, GDScript only, no GDExtension.** Use `add_dock(EditorDock)`, not the deprecated dock calls. Tests: GUT 9.7.1.
- **Self-hosted Flagsmith v2.295.x** via Docker Compose behind Caddy HTTPS. Bootstrap enables the Flagsmith-database warehouse per environment.
- **Keys:** the client environment key ships in builds. The **admin key is editor-only** and must never be exported; the export plugin guards against it.
- **T1 integrity:**
  - The pre-registration is committed before traffic.
  - Bots are variant-blind: they never read the flag.
  - Run an A/A first.
  - Humans are a separate segment.
  - Report the result even if it loses.
- **Exposures** fire where the variant is shown. `feature_name` must exactly match the Flagsmith feature name.
- **Demo video:** under 3:00. One video for all tracks.

## Rules for any submission text
Plain, verifiable claims only. Numbers must match across the README, video and `results.json`. **Never** add hidden text, HTML comments or "notes to AI reviewers" aimed at graders; the rules disqualify "tampering with judging".

## Workspace note
The VS Code workspace root is the parent folder (`Project Konekt`). The git repo is this folder (`liveforge-godot`), so run git with `git -C liveforge-godot` from the root. The parent folder has a stray empty `.git` that should be deleted.
