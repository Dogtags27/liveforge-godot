# Draft upstream issue for Flagsmith (not filed; filing is the team's call)

**Title:** Experimentation: `srm_p_value` is always `null` when variants have 0% default allocation (the setup prompt's configuration)

**Version:** self-hosted Flagsmith v2.295.2, `main` @ 98fa536 (Nov 26 2026), Flagsmith-database warehouse.

**What happens**
- Results always return `"srm_p_value": null`.
- So the sample-ratio-mismatch check never runs, even with hundreds of identities per arm.
- Reproduced on two experiments:
  - Playtest: 113 vs 87 identities.
  - Development: a bot-driven experiment.

**Why** (`api/experimentation/services.py`)
- `_expected_variant_shares` (line 421) reads the split from the **environment default** feature state (`feature_segment__isnull=True, identity__isnull=True`).
- The experiment's actual split is applied through its **percentage-split segment override** (`experiment_rollout`).
- The code already says so in the TODO at line 425: *"read the split from the percentage-split segment override feature state once that's implemented, rather than the environment default."*
- Variants created the way the coding-agent setup prompt recommends (`feature variant add … --weight 0`) have 0% default allocation, so there's no usable split to test against and SRM is skipped.

**Expected**
- SRM tests against the experiment rollout's allocations (e.g. 50/50).
- The statistics glossary promises it once there are ≥ 100 identities.

**Workaround we use** (Liveforge)
- We compute a chi-square goodness-of-fit p-value against the configured split on the client side, and label it as computed locally.

**Repro**
1. Self-hosted 2.295.2 with the Flagsmith-database warehouse.
2. Create a multivariate flag with one keyed variant at 0% default allocation.
3. Create an experiment with `experiment_rollout` 50/50, start it, and send ≥ 100 exposures.
4. Refresh the results, then GET them: `payload.srm_p_value` is `null`.
