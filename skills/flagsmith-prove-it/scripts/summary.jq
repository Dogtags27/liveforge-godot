# Usage: flagsmith api "$A/experiments/$XID/results/" --jq "def share: 0.5; $(cat summary.jq)"
# `share` = the variant's pre-registered share of enrolled identities (control gets the rest).
def pct: if . == null then "?" else (. * 1000 | round / 10 | tostring) + "%" end;
def rate($v): if ($v.n // 0) > 0 then "\($v.sum)/\($v.n)=\($v.sum / $v.n | pct)" else "-" end;
# Chi-square SRM for control vs one variant (df=1): p = erfc(sqrt(chi2/2)). Flagsmith 2.295 reads
# the expected split from the environment default, which an experiment resets to control, so its
# own srm_p_value is null; this recomputes it from the pre-registered share.
def local_srm($v):
  [($v | to_entries[] | select(.key == "control") | .value.n),
   ($v | to_entries[] | select(.key != "control") | .value.n)] as $obs
  | if ($obs | length) != 2 or ($obs | add) < 100 then null
    else ($obs | add) as $tot | [$tot * (1 - share), $tot * share] as $exp
      | ((($obs[0] - $exp[0]) | . * .) / $exp[0] + (($obs[1] - $exp[1]) | . * .) / $exp[1]) / 2
      | sqrt | erfc end;
.results as $r
| if $r == null or $r.payload == null then
    "no results yet: POST results/refresh/, wait a few seconds, then GET results/ again"
  else $r.payload as $p
  | (($p.metrics[0].variants) // {}) as $v
  | ($v | to_entries | map("\(.key) n=\(.value.n)") | join(", ")
     | if . == "" then "no exposures yet (is the code deployed and calling the exposure?)" else . end) as $n
  | (if $p.srm_p_value != null then {p: $p.srm_p_value, src: ""} else {p: local_srm($v), src: " (local)"} end) as $srm
  | "as_of \($r.as_of)\(if ($r.is_final | not) and ($r.refresh_requested_at // "") > ($r.as_of // "") then " (refresh pending)" else "" end) final=\($r.is_final) | \($n) | SRM p=\(if $srm.p == null then "n/a (<100 ids)" else ($srm.p * 1000 | round / 1000 | tostring) + $srm.src end)\(if ($srm.p // 1) < 0.001 then " MISMATCH: do not trust" else "" end)",
    ($p.metrics[] as $m | ($m.inference // {}) | to_entries[] | .key as $k | .value as $i
      | "metric \($m.metric_id) \($k) vs control: \(rate($m.variants.control)) -> \(rate($m.variants[$k])); "
        + (if $i == null then "collecting data (needs >=50 identities and >=5 conversions per arm)"
           else "lift \($i.lift | pct), 95% CI [\($i.ci_low | pct), \($i.ci_high | pct)], chance to win \($i.chance_to_win | pct) => "
             + (if $i.chance_to_win > 0.95 then "WINNING"
                elif $i.chance_to_win < 0.05 then "LOSING (very likely worse; on a guardrail, a breach)"
                else "INCONCLUSIVE" end)
             + (if $i.ci_low < 0 and $i.ci_high > 0 then " (CI crosses 0)" else "" end)
           end))
  end
