# Pre-registration: {FEATURE}

Written {DATE} before any traffic. Do not edit after the experiment starts; record changes in a
new dated section at the end instead.

## Hypothesis

Changing **{CHANGE}** will move **{METRIC_EVENT}** ({AGGREGATION}) **{DIRECTION} by at least
{MAGNITUDE}** within **{TIMEFRAME}**, because {REASON}.

## Design

| Item | Value |
|---|---|
| Flagsmith environment | {ENV} |
| Flag | `{FEATURE}` (multivariate). control = current behaviour; variant key `{VARIANT}` = the change |
| Split / rollout | control {CONTROL_PCT} % / `{VARIANT}` {VARIANT_PCT} %, of {ROLLOUT_PCT} % of identities |
| Unit | Flagsmith identity ({UNIT}) |
| Primary metric | `{METRIC_EVENT}`: {AGGREGATION}, direction {up/down}, expected {increase/decrease} |
| Guardrails | {none, or event: aggregation, should not increase/decrease} |
| Exposure point | {file:line where the variant is shown} |
| Stopping rule | at least {N} identities per variant, or {DATE_TIME}, whichever comes first |

## Decision rule (Flagsmith's thresholds, primary metric only)

- chance to win > 95 %: ship `{VARIANT}` (`rollout_decision: variant`).
- chance to win < 5 %: keep control (`rollout_decision: control`).
- otherwise inconclusive: keep control unless the human decides otherwise; report it as inconclusive.
- Before deciding: SRM p ≥ 0.001, and report whether the 95 % credible interval crosses 0.
- The result is reported even if the hypothesis loses.

## Planned changes (dry run)

| # | Phase | Change | Command | Undo |
|---|---|---|---|---|
| 1 | 2 | Create feature `{FEATURE}` (disabled in every environment), or reuse | `flagsmith feature create` | archive |
| 2 | 2 | Add variant `{VARIANT}` at weight 0 (nobody sees it yet), or reuse | `flagsmith feature variant add --weight 0` | n/a |
| 3 | 3 | Create metric `{METRIC_EVENT}`, or reuse | `flagsmith api …/experiment-metrics/` | n/a |
| 4 | 3 | Create experiment (rollout dark until start), or reuse | `flagsmith api …/experiments/` | n/a |
| 5 | 4 | Code: exposure at the variant's surface, conversion at `{METRIC_EVENT}` | file edits, shown as a diff | git revert |
| 6 | 6 | Start (approval gate) | `…/experiments/{id}/start/` | pause |
| 7 | 8 | Complete with the decision (approval gate, final) | `…/experiments/{id}/complete/` | flag update |
| 8 | 9 | Cleanup branch removing the losing path; PR only if asked | git | revert |

Nothing is deleted in Flagsmith.
