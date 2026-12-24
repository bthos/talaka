#!/usr/bin/env bash
# Turn runs/cost.jsonl into a decision. Read by Veles before it picks a target.
#
# The kit has been writing metrics.jsonl per feature and cost.jsonl fleet-wide
# for a while, and nothing ever read them back. This closes that loop: it ranks
# the agents and skills by what they actually cost, pairs each with the accuracy
# it bought, and names the one worth mutating next.
#
# Usage:
#   analyze-metrics.sh [--days N] [--last N] [--agent NAME] [--json|--report]
#
#   --days N    Only rows from the last N days (default: 30).
#   --last N    Only the last N rows, after the day filter (default: 200).
#   --agent     Restrict to one agent/skill.
#   --json      Machine-readable (default for Veles).
#   --report    Human-readable table.
#   --by-model  With --report: the model-efficiency tables instead (always in --json
#               as by_model_adjusted and by_model).
#
# SIZE-ADJUSTED (by_model_adjusted), from runs/estimates.jsonl: per worker and
# provider/model, the median cost per 1M tokens the estimate expected of it, over
# features that were estimated and then closed. The estimate already reflects
# how big each feature was, so this is the fair comparison; a verdict needs
# TALAKA_MODEL_MIN_RUNS features on each side.
#
# TRIALS (trials): features where model-trial.sh let a coin choose the model.
# Trial arm vs control arm per worker, on the same size-adjusted measure. The
# only comparison not biased by who picked the model for what.
#
# RAW (by_model), from the cost log: per agent, per provider/model pair, runs whose
# tokens were ≥ 90% on that pair, their median tokens and cost per run, and mean
# accuracy. Each pair is compared with the agent's most-used pair; a verdict
# ("cheaper", "costlier", "no clear difference") is given only when both have at
# least TALAKA_MODEL_MIN_RUNS (3) runs; a cheaper pair whose accuracy is more
# than 0.02 lower is "cheaper, less accurate", never just "cheaper". Runs were not randomised: a model picked
# for harder work looks costlier than it is. A verdict is a reason to try a
# model swap (Veles, `variant model:<provider>/<model>`), not proof.
#
# Exit codes:
#   0  produced an analysis
#   3  no usable rows — say so; do not invent a trend
#   2  bad arguments
#
# Rows tagged "source":"estimated" or "none" are counted separately and never
# mixed into the cost ranking. A ranking built on guessed tokens would send
# Veles after whichever agent guessed highest.

set -euo pipefail

PROJECT_ROOT="$(pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-$PROJECT_ROOT/.tlk}"
COST_LOG="$ARTEFACTS/autoresearch/runs/cost.jsonl"

DAYS=30
LAST=200
ONLY_AGENT=""
MODE="json"
BY_MODEL=false
MIN_PAIR_RUNS="${TALAKA_MODEL_MIN_RUNS:-3}"
case "$MIN_PAIR_RUNS" in ''|*[!0-9]*) MIN_PAIR_RUNS=3 ;; esac

while [ $# -gt 0 ]; do
  case "$1" in
    --days)   DAYS="$2"; shift 2 ;;
    --last)   LAST="$2"; shift 2 ;;
    --agent)  ONLY_AGENT="$2"; shift 2 ;;
    --json)   MODE="json"; shift ;;
    --report) MODE="report"; shift ;;
    --by-model) BY_MODEL=true; shift ;;
    --log)    COST_LOG="$2"; shift 2 ;;
    -h|--help) sed -n '2,46p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "analyze-metrics: unknown arg: $1" >&2; exit 2 ;;
  esac
done

command -v jq >/dev/null 2>&1 || { echo "analyze-metrics: jq required" >&2; exit 3; }
[ -f "$COST_LOG" ] || { echo "analyze-metrics: no $COST_LOG — nothing recorded yet" >&2; exit 3; }

# Price-table provenance. A cost ranking is only as current as the prices under
# it, so say how old they are rather than presenting dollars as settled fact.
# The same kit table collect-usage.sh and estimate.sh read (issue #118).
PRICE_FILE="$ARTEFACTS/autoresearch/tools/pricing.json"
[ -f "$PRICE_FILE" ] || PRICE_FILE="$(dirname "$0")/pricing.json"
price_note=""
if [ -f "$PRICE_FILE" ]; then
  _fetched=$(jq -r '._fetched // ""' "$PRICE_FILE" 2>/dev/null || echo "")
  if [ -z "$_fetched" ] || [ "$_fetched" = "null" ]; then
    price_note="prices: seed values, never fetched — run fetch-pricing.sh"
  else
    _fs=$(jq -r '(._fetched // "") | try fromdateiso8601 catch 0' "$PRICE_FILE" 2>/dev/null || echo 0)
    if [ "$_fs" -gt 0 ]; then
      price_note="prices: fetched $(( ( $(date +%s) - _fs ) / 86400 ))d ago"
    fi
  fi
fi
if [ -f "${TALAKA_USER_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/talaka}/prices.json" ]; then
  price_note="${price_note:+$price_note; }your rates for every project: ~/.config/talaka/prices.json"
fi
if [ -f "$ARTEFACTS/autoresearch/prices.json" ]; then
  price_note="${price_note:+$price_note; }this project's rates: prices.json"
fi

cutoff=$(( $(date +%s) - DAYS * 86400 ))

analysis=$(jq -s \
  --argjson cutoff "$cutoff" \
  --argjson last "$LAST" \
  --arg only "$ONLY_AGENT" \
  --arg price_note "$price_note" \
  --argjson min_pair "$MIN_PAIR_RUNS" '
  [ .[]
    | select(.agent != null)
    | select($only == "" or .agent == $only)
    | select((.ts // "" | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601? // 0) >= $cutoff)
  ] as $all
  | ($all | length) as $seen
  | ($all[-($last):] // []) as $rows
  | ($rows | map(select(.source == "measured"))) as $measured
  | ($rows | map(select(.source != "measured"))) as $unmeasured
  | ($measured
     | group_by(.agent)
     | map({
         agent: .[0].agent,
         runs: length,
         tokens_total: (map(.tokens // 0) | add // 0),
         cost_usd: ((map(.cost_usd // 0) | add // 0) * 1000 | round / 1000),
         cost_per_run: (((map(.cost_usd // 0) | add // 0) / length) * 1000 | round / 1000),
         accuracy_n: (map(select(.accuracy != null)) | length),
         accuracy_mean: (
           (map(select(.accuracy != null) | .accuracy)) as $a
           | if ($a | length) == 0 then null
             else (($a | add) / ($a | length) * 100 | round / 100) end)
       })
     | sort_by(-.cost_usd)) as $by_agent
  | {
      window_days: ($cutoff | todate),
      price_note: (if $price_note == "" then null else $price_note end),
      rows_in_window: $seen,
      rows_analysed: ($rows | length),
      measured: ($measured | length),
      unmeasured: ($unmeasured | length),
      measured_share: (if ($rows|length) == 0 then 0
                       else (($measured|length) / ($rows|length) * 100 | round) end),
      total_cost_usd: (($measured | map(.cost_usd // 0) | add // 0) * 1000 | round / 1000),
      by_agent: $by_agent,
      by_model: (
        def med: sort as $s | ($s | length) as $n
          | if $n == 0 then null elif $n % 2 == 1 then $s[($n - 1) / 2]
            else ($s[$n / 2 - 1] + $s[$n / 2]) / 2 end;
        [ $measured[] | select((.models | type) == "array" and (.models | length) > 0 and (.tokens // 0) > 0)
          | . as $r | (.models | max_by(.tokens // 0)) as $top
          | select(($top.tokens // 0) >= 0.9 * $r.tokens)
          | { agent, pair: (($top.provider // "unknown") + "/" + $top.model),
              tokens, cost_usd: (.cost_usd // 0), accuracy, trial: ((.variant // "") | startswith("model:")) } ]
        | group_by(.agent)
        | map(. as $g
            | ($g | group_by(.pair) | map({
                pair: .[0].pair, runs: length, trials: (map(select(.trial)) | length),
                tokens_per_run: (map(.tokens) | med | round),
                cost_per_run: (map(.cost_usd) | med | . * 1000 | round / 1000),
                accuracy_n: (map(select(.accuracy != null)) | length),
                accuracy_mean: ((map(select(.accuracy != null) | .accuracy)) as $a
                  | if ($a | length) == 0 then null else (($a | add) / ($a | length) * 100 | round / 100) end) })
              | sort_by(-.runs)) as $pairs
            | ($pairs[0]) as $base
            | { agent: $g[0].agent, baseline: $base.pair,
                pairs: ($pairs | map(. + (
                  if .pair == $base.pair then { vs_baseline: null }
                  else
                    (if $base.cost_per_run > 0 then (.cost_per_run / $base.cost_per_run * 100 | round / 100) else null end) as $ratio
                    | (if .accuracy_mean != null and $base.accuracy_mean != null
                       then ((.accuracy_mean - $base.accuracy_mean) * 100 | round / 100) else null end) as $dacc
                    | { vs_baseline: { cost_ratio: $ratio, accuracy_delta: $dacc,
                        verdict: (if .runs < $min_pair or $base.runs < $min_pair or $ratio == null then "too few runs"
                                  elif $ratio <= 0.8 and ($dacc == null or $dacc >= -0.02) then "cheaper"
                                  elif $ratio <= 0.8 then "cheaper, less accurate"
                                  elif $ratio >= 1.25 and ($dacc == null or $dacc <= 0.02) then "costlier"
                                  else "no clear difference" end) } }
                  end))) })
        | map(select((.pairs | length) > 0))),
      # What Veles should mutate next: the costliest agent, preferring one whose
      # accuracy is not already perfect — there is no composite headroom in
      # making a 1.0-accuracy agent cheaper if the cheapening costs accuracy.
      suggested_target: (
        ($by_agent | map(select(.accuracy_mean == null or .accuracy_mean < 1.0)) | .[0])
        // ($by_agent | .[0]) // null),
      caveat: (if ($measured|length) == 0
               then "No measured rows. Every row here was estimated or empty — do not rank on it. Pass --since \"$start\" to record-metrics.sh."
               elif ($unmeasured|length) > ($measured|length)
               then "More unmeasured rows than measured ones. Treat the ranking as provisional."
               else null end)
    }
' "$COST_LOG")

# Size-adjusted comparison from closed estimates (estimate.sh --close). Each row
# says, per worker, which provider/model it ran on and its cost per million
# tokens the estimate EXPECTED of it. The estimate already reflects how big the
# feature was, so this compares models on the same amount of work: a model
# handed the hard features is not made to look expensive by them.
EST_LOG="$(dirname "$COST_LOG")/estimates.jsonl"
adjusted='[]'
if [ -f "$EST_LOG" ]; then
  adjusted=$(jq -R -s -c --argjson min_pair "$MIN_PAIR_RUNS" --argjson cutoff "$cutoff" --arg only "$ONLY_AGENT" '
    def med: sort as $s | ($s | length) as $n
      | if $n == 0 then null elif $n % 2 == 1 then $s[($n - 1) / 2]
        else ($s[$n / 2 - 1] + $s[$n / 2]) / 2 end;
    split("\n") | map(fromjson? // empty)
    | map(select((.ts // "" | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601? // 0) >= $cutoff))
    | [ .[] | . as $e | (.by_agent // {}) | to_entries[]
        | select(.value.pair != null and .value.cost_per_unit != null)
        | select($only == "" or .key == $only)
        | { agent: .key, pair: .value.pair, feature: $e.feature, size: $e.size,
            work_ratio: .value.work_ratio, cost_per_unit: .value.cost_per_unit,
            trial: (.value.trial.arm // null) } ]
    | group_by(.agent)
    | map(. as $g
        | ($g | group_by(.pair) | map({
            pair: .[0].pair, features: length,
            sizes: (map(.size // "?") | group_by(.) | map({ key: .[0], value: length }) | from_entries),
            work_ratio: (map(.work_ratio) | med | . * 100 | round / 100),
            cost_per_unit: (map(.cost_per_unit) | med | . * 1000 | round / 1000) })
          | sort_by(-.features)) as $pairs
        | ($pairs[0]) as $base
        | { agent: $g[0].agent, baseline: $base.pair,
            pairs: ($pairs | map(. + (
              if .pair == $base.pair then { vs_baseline: null } else
                (if $base.cost_per_unit > 0 then (.cost_per_unit / $base.cost_per_unit * 100 | round / 100) else null end) as $r
                | { vs_baseline: { cost_ratio: $r,
                    verdict: (if .features < $min_pair or $base.features < $min_pair or $r == null then "too few features"
                              elif $r <= 0.8 then "cheaper" elif $r >= 1.25 then "costlier"
                              else "no clear difference" end) } } end))) })' "$EST_LOG" 2>/dev/null) || adjusted='[]'
  [ -n "$adjusted" ] || adjusted='[]'
fi
# Model trials (model-trial.sh): the coin decided which features a worker ran on
# the trial model, so trial vs control is a fair comparison. Per worker: both
# arms' features, median work ratio and cost per unit of expected work.
trials='[]'
if [ -f "$EST_LOG" ]; then
  trials=$(jq -R -s -c --argjson min_pair "$MIN_PAIR_RUNS" --arg only "$ONLY_AGENT" '
    def med: sort as $s | ($s | length) as $n
      | if $n == 0 then null elif $n % 2 == 1 then $s[($n - 1) / 2]
        else ($s[$n / 2 - 1] + $s[$n / 2]) / 2 end;
    def arm: { features: length,
               work_ratio: (map(.work_ratio) | med | if . == null then null else (. * 100 | round / 100) end),
               cost_per_unit: (map(.cost_per_unit) | med | if . == null then null else (. * 1000 | round / 1000) end) };
    split("\n") | map(fromjson? // empty)
    | [ .[] | (.by_agent // {}) | to_entries[]
        | select(.value.trial.arm != null and .value.cost_per_unit != null)
        | select($only == "" or .key == $only)
        | { agent: .key, arm: .value.trial.arm, model: .value.trial.model,
            work_ratio: .value.work_ratio, cost_per_unit: .value.cost_per_unit } ]
    | group_by(.agent + "|" + .model)
    | map(. as $g
        | ($g | map(select(.arm == "trial")) | arm) as $t
        | ($g | map(select(.arm == "control")) | arm) as $c
        | (if ($c.cost_per_unit // 0) > 0 and $t.cost_per_unit != null
           then ($t.cost_per_unit / $c.cost_per_unit * 100 | round / 100) else null end) as $r
        | { agent: $g[0].agent, model: $g[0].model, trial: $t, control: $c, cost_ratio: $r,
            verdict: (if $t.features < $min_pair or $c.features < $min_pair or $r == null then "too few features"
                      elif $r <= 0.8 then "cheaper" elif $r >= 1.25 then "costlier"
                      else "no clear difference" end) })' "$EST_LOG" 2>/dev/null) || trials='[]'
  [ -n "$trials" ] || trials='[]'
fi
analysis=$(printf '%s' "$analysis" | jq -c --argjson adj "$adjusted" --argjson tr "$trials" '. + {by_model_adjusted: $adj, trials: $tr}')

rows=$(printf '%s' "$analysis" | jq -r '.rows_analysed')
if [ "$rows" -eq 0 ]; then
  echo "analyze-metrics: no rows in the last $DAYS days" >&2
  exit 3
fi

if [ "$MODE" = "json" ]; then
  printf '%s\n' "$analysis"
  exit 0
fi

if $BY_MODEL; then
  printf '%s' "$analysis" | jq -r '
    def pad($n): (tostring) as $s | $s + (" " * ([$n - ($s|length), 0] | max));
    def lpad($n): (tostring) as $s | (" " * ([$n - ($s|length), 0] | max)) + $s;
    "Model efficiency",
    (if .price_note == null then empty else .price_note end),
    "",
    "Model trials — the coin chose the model, so this is the fair comparison",
    (if (.trials | length) == 0 then "  None yet: set Model trials in .tlk/PROJECT.md to run some." else empty end),
    (.trials[] | "  \(.agent) on \(.model): \(.trial.features) trial vs \(.control.features) control feature(s); work ×\(.trial.work_ratio // "?") vs ×\(.control.work_ratio // "?"); cost per unit ×\(.cost_ratio // "?") — \(.verdict)"),
    "",
    "Adjusted for feature size — cost per 1M tokens the estimate expected of the worker (closed estimates)",
    (if (.by_model_adjusted | length) == 0 then "  None yet: needs features that were estimated, then closed by Zlydni." else empty end),
    (.by_model_adjusted[]
     | "", "\(.agent)  (baseline \(.baseline))",
       ("  " + ("pair" | pad(40)) + ("feat" | lpad(5)) + ("work" | lpad(7)) + ("$/unit" | lpad(9)) + "  vs baseline"),
       (.pairs[]
        | "  " + (.pair | pad(40)) + (.features | lpad(5)) + ("×\(.work_ratio)" | lpad(7)) + (.cost_per_unit | lpad(9))
          + "  " + (if .vs_baseline == null then "—" else "×\(.vs_baseline.cost_ratio // "?") cost — \(.vs_baseline.verdict)" end))),
    "  work = tokens ÷ what the estimate expected (×1 = as expected). $/unit = cost per 1M expected tokens.",
    "",
    "Raw — every measured run, not adjusted for how hard the work was",
    (if (.by_model | length) == 0 then "No measured run records its provider/model yet (rows from before the \"models\" field)." else empty end),
    (.by_model[]
     | "", "\(.agent)  (baseline \(.baseline))",
       ("  " + ("pair" | pad(40)) + ("runs" | lpad(5)) + ("tok/run" | lpad(10)) + ("$/run" | lpad(9)) + ("  acc" | pad(7)) + "  vs baseline"),
       (.pairs[]
        | "  " + (.pair | pad(40)) + (.runs | lpad(5)) + (.tokens_per_run | lpad(10)) + (.cost_per_run | lpad(9))
          + "  " + ((if .accuracy_mean == null then "-" else (.accuracy_mean | tostring) end) | pad(5))
          + "  " + (if .vs_baseline == null then "—"
                   else "×\(.vs_baseline.cost_ratio // "?") cost, \(if .vs_baseline.accuracy_delta == null then "acc ?" else "acc \(if .vs_baseline.accuracy_delta >= 0 then "+" else "" end)\(.vs_baseline.accuracy_delta)" end) — \(.vs_baseline.verdict)" end))),
    "",
    "Raw numbers are not adjusted: a model picked for harder work looks costlier here. Prefer the trials and adjusted tables above; set Model trials in .tlk/PROJECT.md for a fair answer."'
  exit 0
fi

# Fixed-width in jq rather than piping through `column`: column is absent on
# plenty of Git Bash installs and re-flows the header lines when it is present.
printf '%s' "$analysis" | jq -r '
  def pad($n): (tostring) as $s | $s + (" " * ([$n - ($s|length), 0] | max));
  def lpad($n): (tostring) as $s | (" " * ([$n - ($s|length), 0] | max)) + $s;
  "AutoResearch metrics — last \(.rows_analysed) rows (\(.rows_in_window) in window)",
  "Measured: \(.measured)/\(.rows_analysed) (\(.measured_share)%)   Measured cost: $\(.total_cost_usd)",
  (if .price_note == null then empty else .price_note end),
  "",
  ("agent" | pad(24)) + ("runs" | lpad(6)) + ("cost $" | lpad(11)) + ("$/run" | lpad(9)) + ("  acc"),
  ("-" * 54),
  (.by_agent[]
   | (.agent | pad(24)) + (.runs | lpad(6)) + (.cost_usd | lpad(11)) + (.cost_per_run | lpad(9))
     + "  " + (if .accuracy_mean == null then "-" else (.accuracy_mean|tostring) end)),
  "",
  (if .suggested_target == null then "Next target: none"
   else "Next target: \(.suggested_target.agent) — $\(.suggested_target.cost_usd) over \(.suggested_target.runs) run(s)" end),
  (if .caveat == null then empty else "⚠ \(.caveat)" end)
'
