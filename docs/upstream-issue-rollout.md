# Draft upstream issue for Flagsmith (not filed; filing is the team's call)

**Title:** Docs: the coding-agent setup creates experiments with `experiment_rollout.enabled: true`, which serves the variant before the experiment is started

**Version:** self-hosted Flagsmith v2.295.2, `main` @ 98fa536 (Nov 26 2026).

**What the docs say**
- [Set up with a coding agent](https://docs.flagsmith.com/experimentation/set-up-with-a-coding-agent), step 6, gives this create body:
  `"experiment_rollout": {"enabled": true, "rollout_percentage": 100, …}`
- The same step says: "Don't start it yet: starting locks the flag and turns on the rollout."
- [Create an Experiment](https://docs.flagsmith.com/experimentation/create-an-experiment) says the UI flow "starts immediately", which contradicts the agent page's create-then-start sequence.

**What happens**
- `apply_experiment_rollout` (`api/experimentation/services.py:1115`) writes the rollout segment override with the request's `enabled` at any status except `completed`.
- So with `enabled: true`, the variant is served as soon as the experiment is **created**. The code's own comment says as much (line 970): "An enabled override is already enrolling identities, whatever the experiment's status says".
- **Seen in practice:**
  - A coding agent followed the documented body on Playtest.
  - Identities were served the variant for about 85 s while the experiment's status was `created`.
  - It noticed only through its own bucketing check.
- **Separately:** even with `enabled: false`, identities are *assigned* a variant before start, with the flag served disabled (we tallied 23 / 17 on 40 identities). SDK code that reads the variant without checking `enabled` would show it early.

**Expected**
- Either the agent docs create with `"enabled": false` (start then enables it, which is what we observe), or the API ignores `enabled: true` until `start/`.
- In either case, say plainly that the rollout serves traffic as soon as it is enabled, whatever the status.

**Workaround we use**
- The `flagsmith-prove-it` skill creates with `"enabled": false`.
- It checks `enabled=false` on 40 identities before asking for the `start` approval.
- Liveforge's `variant()` returns `""` for a disabled flag.
