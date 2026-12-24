#!/usr/bin/env bash
# Estimate a feature's cost from what similar past work in THIS project cost.
#
# Installed from talaka/templates/autoresearch/tools/ by run.sh --init. Edit
# this copy freely — run.sh --init refreshes it only while it is an unmodified
# copy of what the kit shipped.
#
# The estimate is by analogy, never by guess. The model does not say "this
# will take 300k tokens": this script finds the archived features that look
# most like this one (acceptance criteria, size of the spec and plan, files the
# plan names, kind of work) and reports what THEY measurably cost — a range,
# the features it rests on, and how many there were. Too little history and it
# says so (exit 3) instead of producing a number.
#
# Usage (from the project root):
#   estimate.sh <feature> [--agent NAME] [--json|--report|--need|--line] [--write] [--k N]
#   estimate.sh --agent NAME [--json|--report|--need|--line]
#   estimate.sh --close <feature>
#   estimate.sh --receipt <feature> [--json] [--write]
#   estimate.sh --calibration [--json|--report]
#
#   <feature>      A feature, side-task or goal folder (path or bare slug).
#   --agent NAME   The step about to run. With a feature: that agent's share in
#                  similar features. Alone: that agent's runs across the project.
#   --json         Full estimate (default).
#   --report       Human-readable summary.
#   --need         One line for `pace.sh --need`: limit points the step (or, with
#                  no --agent, the rest of the feature) is expected to take at
#                  p75, e.g. `5h=12 7d=3`. Empty when points are not learned yet.
#   --line         One line for the coordinator's routing message: what the
#                  --agent step cost in similar features, and what this feature
#                  has spent so far. History, not a forecast. Empty when the
#                  similar features never ran that agent.
#   --write        Save the estimate as <feature>/estimate.json.
#   --k N          Similar features to use (default TALAKA_ESTIMATE_K, 7).
#   --close        Compare <feature>/estimate.json with what the feature actually
#                  spent; write "actual" into it and append a row to
#                  runs/estimates.jsonl. Zlydni runs it before archiving. Per
#                  worker the row keeps the provider/model it ran on and its
#                  tokens ÷ what the estimate expected of it (work_ratio), and
#                  cost per million expected tokens (cost_per_unit): model cost
#                  adjusted for how big the feature was. analyze-metrics.sh
#                  --by-model compares models on these.
#   --calibration  How far off past estimates were (actual ÷ estimated p50).
#   --receipt      What a feature cost, as it happened: measured cost per worker,
#                  wall time, fix loops (Bagnik FAILs), UAT rounds, limit points,
#                  and the estimate beside the actual when there was one. Needs
#                  no history. With --write it is also saved as <feature>/
#                  receipt.md; Zlydni runs it before archiving. Only measured
#                  rows are priced; the others are counted and named.
#
# What it reports:
#   tokens, cost_usd    p25 / p50 / p75 / p90 (percentiles) over the similar
#                       features. --report says them in words: typical = p50
#                       (the middle), usual range = p25–p75 (the middle half),
#                       bad case = p90 (only 1 in 10 cost more). Cost is
#                       re-priced at TODAY's pricing.json from each run's
#                       per-kind token counts, so a price change does not skew
#                       it; rows recorded before those counts existed keep
#                       their recorded cost.
#   size                S / M / L / XL: which quartile of this project's own
#                       features the p50 falls in.
#   pairs               provider/model mix the similar features ran on.
#   by_agent            the same ranges per agent (Cmok, Bagnik, …).
#   window_points       limit points (5h / 7d windows) expected, from rows that
#                       recorded them, per provider/model pair. null until at
#                       least TALAKA_ESTIMATE_MIN_POINTS rows per pair have.
#   spent, remaining    what the feature has spent so far, and p50 / p90 left.
#   overrun             spent is already past p90 — worth a look before more.
#   calibration         median actual ÷ estimate over closed estimates (≥ 3),
#                       applied to the ranges; the raw p50 is kept beside it.
#   gate                when .tlk/PROJECT.md sets `Estimate gate` (`cost=10
#                       size=XL`): stop=true when p75 cost is above cost or the
#                       size is size or larger — the coordinator asks first.
#
# History: archived features and side-tasks (.tlk/archive/features,
# .tlk/archive/side-tasks) with measured rows in metrics.jsonl. Rows tagged
# "estimated" or "none" never count.
#
# Exit codes:
#   0  produced an estimate (or closed one)
#   3  not enough measured history (fewer than TALAKA_ESTIMATE_MIN_HISTORY, 5),
#      or nothing to close — say so; do not invent a number
#   2  bad arguments
#
# Requires: jq. Without it, exit 3.

set -euo pipefail

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-$PROJECT_ROOT/.tlk}"
RUNS_DIR="$ARTEFACTS/autoresearch/runs"
COST_LOG="$RUNS_DIR/cost.jsonl"
EST_LOG="$RUNS_DIR/estimates.jsonl"
# Two price tables, as in collect-usage.sh: the kit's list prices and the
# user's own (prices.json: this project's, then yours for every project in
# ~/.config/talaka/, #121). price.jq holds the one lookup over them.
PRICING="$SELF_DIR/pricing.json"
[ -f "$ARTEFACTS/autoresearch/tools/pricing.json" ] && PRICING="$ARTEFACTS/autoresearch/tools/pricing.json"
USER_PRICES="$ARTEFACTS/autoresearch/prices.json"
GLOBAL_PRICES="${TALAKA_USER_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/talaka}/prices.json"
PRICES_JQ="$SELF_DIR/price.jq"

K="${TALAKA_ESTIMATE_K:-7}"
MIN_HISTORY="${TALAKA_ESTIMATE_MIN_HISTORY:-5}"
MIN_POINTS="${TALAKA_ESTIMATE_MIN_POINTS:-3}"
FEATURE=""
AGENT=""
MODE="json"
WRITE=false
JSON_ASKED=false
ACTION="estimate"

while [ $# -gt 0 ]; do
  case "$1" in
    --agent)       AGENT="${2:-}"; shift 2 ;;
    --json)        MODE=json; JSON_ASKED=true; shift ;;
    --report)      MODE=report; shift ;;
    --need)        MODE=need; shift ;;
    --line)        MODE=line; shift ;;
    --receipt)     ACTION=receipt; FEATURE="${2:-}"; shift 2 ;;
    --write)       WRITE=true; shift ;;
    --k)           K="${2:-}"; shift 2 ;;
    --close)       ACTION=close; FEATURE="${2:-}"; shift 2 ;;
    --calibration) ACTION=calibration; shift ;;
    --pricing)     PRICING="${2:-}"; shift 2 ;;
    --prices)      USER_PRICES="${2:-}"; shift 2 ;;
    -h|--help)     sed -n '2,87p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)            echo "estimate: unknown arg: $1" >&2; exit 2 ;;
    *)             [ -z "$FEATURE" ] || { echo "estimate: one feature at a time" >&2; exit 2; }
                   FEATURE="$1"; shift ;;
  esac
done

for n in "$K" "$MIN_HISTORY" "$MIN_POINTS"; do
  case "$n" in ''|*[!0-9]*) echo "estimate: --k and the TALAKA_ESTIMATE_* settings take whole numbers" >&2; exit 2 ;; esac
done
[ "$K" -ge 1 ] || K=1
if [ "$ACTION" = estimate ] && [ -z "$FEATURE" ] && [ -z "$AGENT" ]; then
  echo "estimate: name a feature, an --agent, or both (see --help)" >&2; exit 2
fi
if [ "$MODE" = line ] && [ -z "$AGENT" ]; then
  echo "estimate: --line needs --agent (the step about to run)" >&2; exit 2
fi
command -v jq >/dev/null 2>&1 || { echo "estimate: jq required — no estimate" >&2; exit 3; }
# No price table: jq reads a literal null (not /dev/null, which a native Windows
# jq cannot open), and costs fall back to what each row recorded.
TMP_FILES=()
cleanup() { [ ${#TMP_FILES[@]} -eq 0 ] || rm -f "${TMP_FILES[@]}"; return 0; }
trap cleanup EXIT
[ -f "$PRICES_JQ" ] || { echo "estimate: price.jq missing next to this script — re-run update.sh" >&2; exit 3; }
_NULL_JSON=""
_null_json() {
  [ -n "$_NULL_JSON" ] || { _NULL_JSON=$(mktemp); TMP_FILES+=( "$_NULL_JSON" ); printf 'null\n' > "$_NULL_JSON"; }
}
if [ ! -f "$PRICING" ]; then _null_json; PRICING=$_NULL_JSON; fi
if [ -f "$USER_PRICES" ] && ! jq empty "$USER_PRICES" >/dev/null 2>&1; then
  echo "estimate: $USER_PRICES is not valid JSON — ignored." >&2
  USER_PRICES=""
fi
if [ ! -f "$USER_PRICES" ]; then _null_json; USER_PRICES=$_NULL_JSON; fi
if [ -f "$GLOBAL_PRICES" ] && ! jq empty "$GLOBAL_PRICES" >/dev/null 2>&1; then
  echo "estimate: $GLOBAL_PRICES is not valid JSON — ignored." >&2
  GLOBAL_PRICES=""
fi
if [ ! -f "$GLOBAL_PRICES" ]; then _null_json; GLOBAL_PRICES=$_NULL_JSON; fi

# Kept equal to KIT_WORK_ROOTS (shared/lifecycle/tools/artefacts-dir.sh): this
# script is copied into projects and stands alone.
WORK_ROOTS="features side-tasks goals debug audits maps research"

# --- A feature path or bare slug → its folder (not named `resolve`: some
# harness shells ship a builtin by that name that wins, issue #82) -------------
feature_dir() {
  local f="$1" c a
  [ -d "$f" ] && { printf '%s' "${f%/}"; return 0; }
  for a in "" archive/; do
    for c in $WORK_ROOTS; do
      [ -d "$ARTEFACTS/$a$c/$f" ] && { printf '%s' "$ARTEFACTS/$a$c/$f"; return 0; }
    done
  done
  return 1
}

# --- Signals: what a feature looks like before it is built -------------------------
#   ac     acceptance criteria in spec.md (the template's "AC1"/"AC2" placeholders
#          do not count)
#   words  words in the feature's own documents (spec, UX, tech plan, …), not
#          its logs
#   files  distinct source paths those documents name
#   kind   side-task | cli | fix | goal | feature
kind_of() {
  local d="$1" slug="${1##*/}"
  case "$d" in */side-tasks/*) echo side-task; return ;; */goals/*) echo goal; return ;; esac
  case "$slug" in
    *-cli-*|cli-*) echo cli ;;
    *fix*|*bug*)   echo fix ;;
    *)             echo feature ;;
  esac
}
signals() {  # signals DIR → "ac words files"
  local d="$1" ac=0 words=0 files=0 f
  local -a docs=()
  for f in "$d"/*.md; do
    [ -f "$f" ] || continue
    case "${f##*/}" in handoff-log.md|LESSONS.md|deferred.md|outcome.md) continue ;; esac
    docs+=( "$f" )
  done
  if [ -f "$d/spec.md" ]; then
    ac=$(grep -E '^[[:space:]]*- \[[ xX]\] ' "$d/spec.md" 2>/dev/null \
         | grep -Evc '^[[:space:]]*- \[[ xX]\] AC[0-9]+[[:space:]]*$' || true)
  fi
  if [ ${#docs[@]} -gt 0 ]; then
    words=$(cat "${docs[@]}" | wc -w | tr -d ' ')
    files=$(grep -ohE '[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)+\.[A-Za-z]{1,5}' "${docs[@]}" 2>/dev/null | sort -u | wc -l | tr -d ' ')
  fi
  echo "${ac:-0} ${words:-0} ${files:-0}"
}

# A feature's measured rows, as one JSON array (lines that do not parse skipped).
rows_of() {
  [ -f "$1/metrics.jsonl" ] || { echo '[]'; return; }
  jq -R -s -c 'split("\n") | map(fromjson? // empty) | map(select(.source == "measured")
    | {agent, tokens: (.tokens // 0), cost_usd, models, limits})' "$1/metrics.jsonl"
}

feature_json() {  # feature_json DIR → {slug,path,kind,ac,words,files,rows}
  local d="$1" s; s=$(signals "$d")
  # shellcheck disable=SC2086
  set -- $s
  rows_of "$d" | jq -c --arg slug "${d##*/}" --arg path "$d" --arg kind "$(kind_of "$d")" \
    --argjson ac "$1" --argjson words "$2" --argjson files "$3" \
    '{slug: $slug, path: $path, kind: $kind, ac: $ac, words: $words, files: $files, rows: .}'
}

# Shared jq: pricing (price.jq, the same rules as collect-usage.sh) and
# quantiles. $pr is any_table: false when neither price table exists.
JQ_LIB="$(cat "$PRICES_JQ")"'
  def price($pr; $prov; $model):
    if ($pr | not) then null else (price_lookup($prov; $model).price // default_price) end;
  # Cost of one models[] entry at today'"'"'s prices; null when it lacks per-kind counts.
  def entry_cost($pr):
    . as $e | price($pr; $e.provider; $e.model) as $p
    | if $p == null or $e.input == null then null else $e | cost_at($p) end;
  # A row re-priced today when every entry can be; else what it recorded.
  def row_cost($pr):
    if (.models | type) == "array" and (.models | length) > 0
       and ([.models[] | entry_cost($pr)] | all(. != null))
    then [.models[] | entry_cost($pr)] | add
    else (.cost_usd // 0) end;
  def q($p): sort as $s | ($s | length) as $n
    | if $n == 0 then null
      elif $n == 1 then $s[0]
      else (($n - 1) * $p) as $i | ($i | floor) as $lo | ($i | ceil) as $hi
        | $s[$lo] + ($s[$hi] - $s[$lo]) * ($i - $lo) end;
  def spread: { p25: q(0.25), p50: q(0.5), p75: q(0.75), p90: q(0.9) };
  def r0: if . == null then null else round end;
  def r3: if . == null then null else (. * 1000 | round / 1000) end;
  def rr: with_entries(.value |= r0);
  def rc: with_entries(.value |= r3);
  # Limit points per million tokens, per window, per dominant provider/model
  # pair (≥ 90% of a row'"'"'s tokens), from rows that recorded "limits".
  def point_rates($rows; $min):
    [ $rows[] | select(.limits != null and (.models | type) == "array" and (.tokens // 0) > 0)
      | . as $r | (.models | max_by(.tokens)) as $top
      | select($top.tokens >= 0.9 * $r.tokens)
      | { pair: ($top.provider + "/" + $top.model), tokens: $r.tokens, limits: $r.limits } ]
    | group_by(.pair)
    | map({ key: .[0].pair, value: (
        . as $g
        | [ "5h", "7d" ] | map(. as $w
            | [ $g[] | select(.limits[$w] != null) ] as $h
            | select(($h | length) >= $min)
            | { key: $w, value: (($h | map(.limits[$w][1] - .limits[$w][0]) | add)
                                 / (($h | map(.tokens) | add) / 1000000)) })
        | from_entries) })
    | map(select(.value != {})) | from_entries;
  # Points for a token budget split like $pairs ({pair: share}); null when a
  # pair carrying more than 10% of the tokens has no learned rate.
  def points($tokens; $pairs; $rates):
    if $tokens == null then null else
      [ "5h", "7d" ] | map(. as $w
        | ([ $pairs | to_entries[] | select(.value > 0.1 and ($rates[.key][$w] == null)) ] | length) as $gaps
        | select($gaps == 0 and ($pairs | length) > 0)
        | { key: $w, value: ([ $pairs | to_entries[] | ($rates[.key][$w] // 0) * .value * $tokens / 1000000 ] | add | . * 10 | round / 10) })
      | from_entries | if . == {} then null else . end end;
'

# --- --calibration --------------------------------------------------------------
calibration_json() {
  if [ ! -f "$EST_LOG" ]; then echo '{"n":0,"factor":null,"by_kind":{}}'; return; fi
  jq -R -s -c "$JQ_LIB"'
    split("\n") | map(fromjson? // empty) | map(select(.ratio != null and .ratio > 0)) as $r
    | { n: ($r | length),
        factor: (if ($r | length) >= 3 then ($r | map(.ratio) | q(0.5) | . * 100 | round / 100) else null end),
        by_kind: ($r | group_by(.kind) | map(select(length >= 3)
                   | { key: .[0].kind, value: (map(.ratio) | q(0.5) | . * 100 | round / 100) }) | from_entries),
        recent: ($r | .[-10:] | map({feature, kind, size, est_p50_tokens, actual_tokens, ratio})) }' "$EST_LOG"
}

if [ "$ACTION" = calibration ]; then
  cal=$(calibration_json)
  if [ "$MODE" = report ]; then
    printf '%s' "$cal" | jq -r '
      "Estimate calibration — \(.n) closed estimate(s)",
      (if .factor == null then "Not enough closed estimates to calibrate (needs 3)."
       else "Actual ÷ the typical estimate, middle of all closed ones: ×\(.factor)" end),
      (.by_kind | to_entries[] | "  \(.key): ×\(.value)"),
      "",
      (.recent[] | "  \(.feature | split("/") | last)  estimated \(.est_p50_tokens)  actual \(.actual_tokens)  ×\(.ratio)")'
  else
    printf '%s\n' "$cal"
  fi
  exit 0
fi

# --- --close ------------------------------------------------------------------------
if [ "$ACTION" = close ]; then
  [ -n "$FEATURE" ] || { echo "estimate: --close needs a feature" >&2; exit 2; }
  dir=$(feature_dir "$FEATURE") || { echo "estimate: '$FEATURE' is not a feature folder" >&2; exit 2; }
  est="$dir/estimate.json"
  [ -f "$est" ] || { echo "estimate: $dir has no estimate.json — nothing to close" >&2; exit 3; }
  rows=$(rows_of "$dir")
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  trials='null'
  [ -f "$dir/trials.json" ] && trials=$(jq -c '.' "$dir/trials.json" 2>/dev/null || echo null)
  [ -n "$trials" ] || trials=null
  closed=$(jq -c --argjson rows "$rows" --arg now "$now" --argjson trials "$trials" --slurpfile kit_arr "$PRICING" --slurpfile user_arr "$USER_PRICES" --slurpfile global_arr "$GLOBAL_PRICES" "$JQ_LIB"'
    any_table as $pr
    | (.first.by_agent // .by_agent // {}) as $exp
    # Per worker: what it spent, on which provider/model, against what the
    # estimate expected of it. tokens ÷ expected is a size-adjusted measure:
    # the estimate already reflects how big this feature is, so a model handed
    # the hard features is not made to look expensive by them.
    | ([ $rows[].agent ] | unique | map(. as $a
        | [ $rows[] | select(.agent == $a) ] as $ar
        | ($ar | map(.tokens) | add // 0) as $t
        | ($ar | map(row_cost($pr)) | add // 0) as $c
        | ([ $ar[] | .models // [] | .[] | { k: ((.provider // "unknown") + "/" + .model), t: (.tokens // 0) } ]
           | group_by(.k) | map({ k: .[0].k, t: (map(.t) | add) }) | max_by(.t)) as $top
        | ($exp[$a].p50 // null) as $e
        | { key: $a, value: {
              tokens: $t, cost_usd: ($c | r3),
              pair: (if $top != null and $t > 0 and $top.t >= 0.9 * $t then $top.k else null end),
              expected_tokens: $e,
              work_ratio: (if $e != null and $e > 0 then ($t / $e * 100 | round / 100) else null end),
              cost_per_unit: (if $e != null and $e > 0 then ($c / ($e / 1000000) * 1000 | round / 1000) else null end),
              trial: ($trials[$a] // null) } }) | from_entries) as $per_agent
    | . + { actual: {
        by_agent: $per_agent,
        closed_at: $now,
        runs: ($rows | length),
        tokens: ($rows | map(.tokens) | add // 0),
        cost_usd: ($rows | map(row_cost($pr)) | add // 0 | r3),
        ratio: ((.first.tokens.p50 // .tokens.p50 // 0) as $e
                | if $e > 0 and ($rows | length) > 0
                  then (($rows | map(.tokens) | add) / $e * 100 | round / 100) else null end) } }' \
    "$est" 2>/dev/null) || closed=""
  [ -n "$closed" ] || { echo "estimate: $est does not parse" >&2; exit 3; }
  printf '%s\n' "$closed" | jq '.' > "$est.tmp.$$" && mv -f "$est.tmp.$$" "$est"
  mkdir -p "$RUNS_DIR"
  rel="$dir"; case "$dir" in "$PROJECT_ROOT"/*) rel="${dir#"$PROJECT_ROOT"/}" ;; esac
  printf '%s' "$closed" | jq -c --arg f "$rel" '{ts: .actual.closed_at, feature: $f, kind,
      est_p25_tokens: (.first.tokens.p25 // .tokens.p25), est_p50_tokens: (.first.tokens.p50 // .tokens.p50),
      est_p75_tokens: (.first.tokens.p75 // .tokens.p75), est_p90_tokens: (.first.tokens.p90 // .tokens.p90),
      est_p50_cost: (.first.cost_usd.p50 // .cost_usd.p50), size: (.first.size // .size),
      actual_tokens: .actual.tokens, actual_cost: .actual.cost_usd, ratio: .actual.ratio, n: .n,
      by_agent: .actual.by_agent}' >> "$EST_LOG"
  printf '%s' "$closed" | jq -r '"estimate: closed — estimated typical \(.first.tokens.p50 // .tokens.p50) tokens, actual \(.actual.tokens)" + (if .actual.ratio == null then "" else " (×\(.actual.ratio))" end)' >&2
  exit 0
fi

# --- --receipt ------------------------------------------------------------------------
# What the feature cost, as it happened. No history needed and nothing estimated:
# every number is a sum or a count of something a file records.
if [ "$ACTION" = receipt ]; then
  [ -n "$FEATURE" ] || { echo "estimate: --receipt needs a feature" >&2; exit 2; }
  dir=$(feature_dir "$FEATURE") || { echo "estimate: '$FEATURE' is not a feature folder" >&2; exit 2; }
  metrics_file="$dir/metrics.jsonl"; log_file="$dir/handoff-log.md"; est_file="$dir/estimate.json"
  [ -f "$metrics_file" ] || { metrics_file=$(mktemp); TMP_FILES+=( "$metrics_file" ); }
  [ -f "$log_file" ]     || { log_file=$(mktemp);     TMP_FILES+=( "$log_file" ); }
  est='null'
  [ -f "$est_file" ] && est=$(jq -c '.' "$est_file" 2>/dev/null || echo null)
  [ -n "$est" ] || est=null
  receipt=$(jq -n -c --rawfile m "$metrics_file" --rawfile log "$log_file" --argjson est "$est" \
    --arg slug "${dir##*/}" --arg kind "$(kind_of "$dir")" --slurpfile kit_arr "$PRICING" --slurpfile user_arr "$USER_PRICES" --slurpfile global_arr "$GLOBAL_PRICES" "$JQ_LIB"'
    any_table as $pr
    | ($m | split("\n") | map(fromjson? // empty)) as $all
    | [ $all[] | select(.source == "measured") ] as $meas
    | ([ $meas[].agent ] | unique | map(. as $a
        | { agent: $a, runs: ([ $meas[] | select(.agent == $a) ] | length),
            tokens: ([ $meas[] | select(.agent == $a) | .tokens // 0 ] | add),
            cost_usd: ([ $meas[] | select(.agent == $a) | row_cost($pr) ] | add | r3) })
       | sort_by(-.cost_usd)) as $by_agent
    # The handoff-log, entry by entry: header, then its Result line.
    | ($log | split("\n") | reduce .[] as $l ([];
        if ($l | test("^##[[:space:]]")) then . + [{ h: ($l | sub("^##\\s+"; "")), result: null }]
        elif length > 0 and .[-1].result == null and ($l | test("^\\s*Result\\s*:"; "i"))
          then .[-1].result = ($l | sub("^\\s*Result\\s*:\\s*"; ""; "i"))
        else . end)) as $entries
    | [ $entries[] | (.h | capture("^(?<d>[0-9]{4}-[0-9]{2}-[0-9]{2})[ T](?<t>[0-9]{1,2}:[0-9]{2})")?) as $c
        | select($c != null) | ($c.d + " " + ($c.t | if length == 4 then "0" + . else . end)) ] as $stamps
    | [ $entries[] | select(.h | test("→\\s*Coordinator"))
        | (.h | sub("^([0-9]{4}-[0-9]{2}-[0-9]{2}[ T])?[0-9]{1,2}:[0-9]{2}\\s+"; "")) as $h
        | ($h | split("→")[0] | gsub("[\\[\\]@]"; "") | gsub("^\\s+|\\s+$"; "") | ascii_downcase) as $who
        | ($h | split("→")[1:] | join("→") | sub("^\\s*Coordinator"; "")) as $rest
        | { who: $who,
            ctx: ((($rest | capture("\\[(?<c>[^\\]]+)\\]")? | .c) // "") | ascii_downcase | gsub("^\\s+|\\s+$"; "")),
            status: ($rest | gsub("\\[[^\\]]*\\]"; " ") | gsub("^\\s+"; "") | split(" ")[0] // "" | ascii_downcase),
            result: (.result // "") } ] as $returns
    | ([ $returns[] | select((.who == "bagnik" or .who == "багнік")
         and (.status == "fail" or (.result | test("^FAIL\\b")))) ] | length) as $fails
    | [ $returns[] | select(.ctx == "uat") ] as $uat
    | (if ($stamps | length) >= 2 then
         (($stamps | sort) as $s | (($s[-1] + ":00Z" | sub(" "; "T") | fromdate) - ($s[0] + ":00Z" | sub(" "; "T") | fromdate)))
       else null end) as $secs
    | { feature: $slug, kind: $kind,
        cost_usd: ($by_agent | map(.cost_usd) | add // 0 | r3),
        tokens: ($by_agent | map(.tokens) | add // 0),
        by_agent: $by_agent,
        rows: { measured: ($meas | length),
                estimated: ([ $all[] | select(.source == "estimated") ] | length),
                unmeasured: ([ $all[] | select(.source != "measured" and .source != "estimated") ] | length) },
        started: ($stamps | sort | .[0] // null), finished: ($stamps | sort | .[-1] // null),
        wall_seconds: $secs,
        fix_loops: $fails,
        uat: { rounds: ($uat | length), rejected: ([ $uat[] | select(.status == "fail") ] | length) },
        limit_points: ([ "5h", "7d" ] | map(. as $w
            | [ $meas[] | select(.limits != null and .limits[$w] != null) | (.limits[$w][1] - .limits[$w][0]) ] as $d
            | select(($d | length) > 0) | { key: $w, value: ($d | add) }) | from_entries
            | if . == {} then null else . end),
        estimate: (if $est == null then null else
            { size: ($est.first.size // $est.size),
              typical_usd: ($est.first.cost_usd.p50 // $est.cost_usd.p50),
              bad_case_usd: ($est.first.cost_usd.p90 // $est.cost_usd.p90),
              ratio: ($est.actual.ratio // null) } end) }') \
    || { echo "estimate: could not read $dir" >&2; exit 3; }
  text=$(printf '%s' "$receipt" | jq -r '
    def money: if . == null then "?" else (. * 100 | round) as $c
      | "$" + (($c / 100 | floor) | tostring) + "." + (($c % 100) | tostring | if length == 1 then "0" + . else . end) end;
    def kt: if . == null then "?" elif . >= 1000000 then ((. / 100000 | round) / 10 | tostring) + "M"
            else ((. / 1000 | round) | tostring) + "k" end;
    def dur: if . == null then "?" else (. / 60 | floor) as $m | ($m / 1440 | floor) as $d | (($m % 1440) / 60 | floor) as $h
      | if $d > 0 then "\($d) d \($h) h" elif $h > 0 then "\($h) h \($m % 60) min" else "\($m) min" end end;
    # One narrow column, one label and value per line, a rule between blocks (#140).
    # A pair that does not fit puts its value on the next line.
    def width: 44;
    def rule(c): [range(width) | c] | add;
    def gap(n): if n > 0 then [range(n) | " "] | add else "" end;
    def row(l; v): (v | tostring) as $v | (width - 1 - (l | length) - ($v | length)) as $n
      | if $n >= 2 then " " + l + gap($n) + $v else " " + l, gap(width - ($v | length)) + $v end;
    "RECEIPT",
    (if (.feature + .kind | length) + 4 <= width then "\(.feature)  (\(.kind))" else .feature, "(\(.kind))" end),
    rule("═"),
    (if (.by_agent | length) == 0 then empty
     else (.by_agent[] | row(.agent; .cost_usd | money)), rule("─") end),
    row("TOTAL"; .cost_usd | money),
    row("tokens"; .tokens | kt),
    (if .estimate == null then empty else .estimate | rule("─"),
      row("estimate size"; .size // "?"),
      row("typical"; .typical_usd | money),
      row("bad case"; .bad_case_usd | money),
      (if .ratio == null then empty else row("actual vs typical tokens"; "×\(.ratio)") end) end),
    rule("─"),
    (if .started == null then row("time"; "not dated in the log")
     else row("started"; .started), row("finished"; .finished), row("duration"; .wall_seconds | dur) end),
    rule("─"),
    row("fix loops (Bagnik FAILs)"; .fix_loops),
    (if .uat.rounds == 0 then empty else row("UAT rounds"; .uat.rounds), row("UAT rejected"; .uat.rejected) end),
    (if .limit_points == null then empty else rule("─"),
      (.limit_points | to_entries[] | row("limit used, \(.key)"; "\(.value) pts")) end),
    rule("─"),
    row("rows measured"; .rows.measured),
    row("rows estimated, not priced"; .rows.estimated),
    row("rows unmeasured, not priced"; .rows.unmeasured),
    rule("═")')
  if $WRITE; then
    { printf '# Receipt — %s\n\n```\n%s\n```\n\n<!-- estimate.sh --receipt; data: -->\n<!-- %s -->\n' "${dir##*/}" "$text" "$receipt"; } > "$dir/receipt.md"
    echo "estimate: wrote $dir/receipt.md" >&2
  fi
  if [ "$MODE" = json ] && [ "$JSON_ASKED" = true ]; then printf '%s\n' "$receipt" | jq '.'; else printf '%s\n' "$text"; fi
  exit 0
fi

# --- Estimate ------------------------------------------------------------------------
target_dir=""
target='null'
if [ -n "$FEATURE" ]; then
  target_dir=$(feature_dir "$FEATURE") || { echo "estimate: '$FEATURE' is not a feature folder" >&2; exit 2; }
  target=$(feature_json "$target_dir")
fi

if [ -z "$FEATURE" ]; then
  # An agent's runs across the project, one run per sample.
  [ -f "$COST_LOG" ] || { echo "estimate: no $COST_LOG — nothing measured yet" >&2; exit 3; }
  result=$(jq -R -s -c --arg agent "$AGENT" --argjson min "$MIN_HISTORY" --argjson minp "$MIN_POINTS" \
    --slurpfile kit_arr "$PRICING" --slurpfile user_arr "$USER_PRICES" --slurpfile global_arr "$GLOBAL_PRICES" "$JQ_LIB"'
    any_table as $pr
    | split("\n") | map(fromjson? // empty)
    | map(select(.source == "measured" and .agent == $agent)) as $rows
    | ($rows | length) as $n
    | if $n < $min then { n: $n, enough: false } else
        ([ $rows[] | .models // [] | .[] | { k: (.provider + "/" + .model), t: (.tokens // 0) } ]
         | group_by(.k) | map({ key: .[0].k, value: (map(.t) | add) }) | from_entries) as $pt
        | ([ $pt[] ] | add // 0) as $ptot
        | ($pt | if $ptot > 0 then map_values(. / $ptot) else {} end) as $pairs
        | ($rows | map(.tokens) | spread) as $tok
        | { n: $n, enough: true, agent: $agent, basis: "runs",
            tokens: ($tok | rr),
            cost_usd: ($rows | map(row_cost($pr)) | spread | rc),
            pairs: ($pairs | map_values(. * 100 | round / 100)),
            window_points: { p50: points($tok.p50; $pairs; point_rates($rows; $minp)),
                             p75: points($tok.p75; $pairs; point_rates($rows; $minp)) } }
      end' "$COST_LOG")
else
  # Every archived feature and side-task with measured rows.
  hist_file=$(mktemp); TMP_FILES+=( "$hist_file" )
  for d in "$ARTEFACTS"/archive/features/*/ "$ARTEFACTS"/archive/side-tasks/*/; do
    [ -d "$d" ] || continue
    d=${d%/}
    [ "$d" = "$target_dir" ] && continue
    [ -f "$d/metrics.jsonl" ] || continue
    feature_json "$d" >> "$hist_file"
  done
  cal=$(calibration_json)
  spent_rows=$(rows_of "$target_dir")
  result=$(jq -s -c --argjson t "$target" --argjson k "$K" --argjson min "$MIN_HISTORY" \
    --argjson minp "$MIN_POINTS" --arg agent "$AGENT" --argjson cal "$cal" --argjson spent_rows "$spent_rows" \
    --slurpfile kit_arr "$PRICING" --slurpfile user_arr "$USER_PRICES" --slurpfile global_arr "$GLOBAL_PRICES" "$JQ_LIB"'
    any_table as $pr
    | map(select((.rows | length) > 0)) as $hist
    | ($hist | length) as $n
    | if $n < $min then { n: $n, enough: false } else
      def lg: (1 + .) | log;
      # Distance between two features: log-scaled signals, plus 1 for a different kind.
      ($hist | map(. + { d: (
          ((.ac | lg) - ($t.ac | lg) | fabs)
        + ((.words / 100 | lg) - ($t.words / 100 | lg) | fabs)
        + ((.files | lg) - ($t.files | lg) | fabs)
        + (if .kind == $t.kind then 0 else 1 end)) })
        | sort_by(.d) | .[:$k]) as $near
      | ($near | map(. + {
          tokens: (.rows | map(.tokens) | add),
          cost_now: (.rows | map(row_cost($pr)) | add) })) as $near
      | ($hist | map(.rows | map(.tokens) | add)) as $all_tokens
      | ($near | [ .[].rows[] ]) as $near_rows
      | ([ $near_rows[] | .models // [] | .[] | { k: (.provider + "/" + .model), t: (.tokens // 0) } ]
         | group_by(.k) | map({ key: .[0].k, value: (map(.t) | add) }) | from_entries) as $pt
      | ([ $pt[] ] | add // 0) as $ptot
      | ($pt | if $ptot > 0 then map_values(. / $ptot) else {} end) as $pairs
      | (($cal.by_kind[$t.kind] // $cal.factor) // 1) as $f
      | ($near | map(.tokens) | spread | map_values(. * $f)) as $tok
      | ($near | map(.cost_now) | spread | map_values(. * $f)) as $cost
      | point_rates([ $hist[].rows[] ]; $minp) as $rates
      | ($spent_rows | map(.tokens) | add // 0) as $spent_t
      | ([ $near[].rows[].agent ] | unique) as $agents
      | ($agents | map(. as $a | { key: $a, value: (
          $near | map([ .rows[] | select(.agent == $a) | .tokens ] | add // 0) | spread | map_values(. * $f) | rr) })
        | from_entries) as $by_agent
      | ($agents | map(. as $a | { key: $a, value: (
          $near | map([ .rows[] | select(.agent == $a) | row_cost($pr) ] | add // 0) | spread | map_values(. * $f) | rc) })
        | from_entries) as $by_agent_cost
      | (if $agent == "" then null else $by_agent[$agent] end) as $step
      | ($all_tokens | { q1: q(0.25), q2: q(0.5), q3: q(0.75) }) as $qs
      | { n: $n, enough: true, k: ($near | length), basis: "features",
          feature: $t.path, kind: $t.kind, signals: { ac: $t.ac, words: $t.words, files: $t.files },
          size: (if $tok.p50 <= $qs.q1 then "S" elif $tok.p50 <= $qs.q2 then "M"
                 elif $tok.p50 <= $qs.q3 then "L" else "XL" end),
          tokens: ($tok | rr), cost_usd: ($cost | rc),
          raw_p50_tokens: ($near | map(.tokens) | q(0.5) | r0),
          calibration: { factor: (if $f == 1 then null else $f end), n: $cal.n },
          pairs: ($pairs | map_values(. * 100 | round / 100)),
          by_agent: $by_agent,
          by_agent_cost: $by_agent_cost,
          step: (if $step == null then null else { agent: $agent, tokens: $step, cost_usd: $by_agent_cost[$agent],
                   window_points: { p50: points($step.p50; $pairs; $rates), p75: points($step.p75; $pairs; $rates) } } end),
          window_points: { p50: points($tok.p50; $pairs; $rates), p75: points($tok.p75; $pairs; $rates) },
          spent: { runs: ($spent_rows | length), tokens: $spent_t,
                   cost_usd: ($spent_rows | map(row_cost($pr)) | add // 0 | r3) },
          remaining: { p50: ([$tok.p50 - $spent_t, 0] | max | r0), p75: ([$tok.p75 - $spent_t, 0] | max | r0),
                       p90: ([$tok.p90 - $spent_t, 0] | max | r0) },
          remaining_points: points([$tok.p75 - $spent_t, 0] | max; $pairs; $rates),
          overrun: ($spent_t > $tok.p90),
          neighbors: ($near | map({ slug, kind, distance: (.d * 100 | round / 100),
                                    tokens, cost_usd: (.cost_now | r3) })) }
      end' "$hist_file")
fi

if [ "$(printf '%s' "$result" | jq -r '.enough')" != true ]; then
  echo "estimate: only $(printf '%s' "$result" | jq -r '.n') measured $( [ -n "$FEATURE" ] && echo "past feature(s)" || echo "run(s) of $AGENT") — need $MIN_HISTORY before an estimate means anything. No estimate." >&2
  exit 3
fi

estimated_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
result=$(printf '%s' "$result" | jq -c --arg at "$estimated_at" '{estimated_at: $at} + .')

# Budget gate from .tlk/PROJECT.md:  - **Estimate gate:** `cost=10 size=XL`
gate_cost=""; gate_size=""
if [ -f "$ARTEFACTS/PROJECT.md" ]; then
  line=$(grep -E '^[[:space:]]*-[[:space:]]+\*\*Estimate gate:\*\*' "$ARTEFACTS/PROJECT.md" 2>/dev/null | head -n1 || true)
  spec=${line#*\`}; spec=${spec%%\`*}
  case "$spec" in '<'*|"$line") spec="" ;; esac
  for kv in $spec; do
    case "$kv" in
      cost=*) v=${kv#cost=}; [[ $v =~ ^[0-9]+(\.[0-9]+)?$ ]] && gate_cost=$v ;;
      size=*) v=${kv#size=}; case "$v" in S|M|L|XL) gate_size=$v ;; esac ;;
    esac
  done
fi
if [ -n "$gate_cost$gate_size" ] && [ -n "$FEATURE" ]; then
  result=$(printf '%s' "$result" | jq -c --arg c "$gate_cost" --arg z "$gate_size" '
    def rank: {"S":1,"M":2,"L":3,"XL":4}[.] // 0;
    ([ (if $c != "" and (.cost_usd.p75 // 0) > ($c | tonumber) then "cost at the top of the usual range ($\(.cost_usd.p75)) is above $\($c)" else empty end),
       (if $z != "" and (.size | rank) >= ($z | rank) then "size \(.size) is \($z) or larger" else empty end) ]) as $why
    | . + { gate: { cost: (if $c == "" then null else ($c | tonumber) end), size: (if $z == "" then null else $z end),
                    stop: (($why | length) > 0), why: ($why | join("; ")) } }')
fi

if $WRITE && [ -n "$target_dir" ]; then
  # Keep the first estimate's figures for calibration: an estimate re-run after
  # the build started would grade itself against what it already saw.
  if [ -f "$target_dir/estimate.json" ] && jq -e '.actual == null and .first != null' "$target_dir/estimate.json" >/dev/null 2>&1; then
    first=$(jq -c '.first' "$target_dir/estimate.json")
  else
    first=$(printf '%s' "$result" | jq -c '{estimated_at, tokens, cost_usd, size, by_agent}')
  fi
  printf '%s' "$result" | jq --argjson first "$first" '. + {first: $first}' > "$target_dir/estimate.json.tmp.$$"
  mv -f "$target_dir/estimate.json.tmp.$$" "$target_dir/estimate.json"
  echo "estimate: wrote $target_dir/estimate.json" >&2
fi

case "$MODE" in
  json) printf '%s\n' "$result" | jq '.' ;;
  need)
    printf '%s' "$result" | jq -r '
      (if .step != null then .step.window_points.p75
       elif .basis == "runs" then .window_points.p75
       else .remaining_points end) as $p
      | if $p == null then empty else ($p | to_entries | map("\(.key)=\(.value | ceil)") | join(" ")) end' ;;
  line)
    printf '%s' "$result" | jq -r '
      def money: if . == null then "?" else (. * 100 | round) as $c
        | "$" + (($c / 100 | floor) | tostring) + "." + (($c % 100) | tostring | if length == 1 then "0" + . else . end) end;
      if .basis == "runs" then
        "→ \(.agent) · past runs: typical \(.cost_usd.p50 | money), bad case \(.cost_usd.p90 | money) (n=\(.n))"
      elif .step == null then empty
      else
        "→ \(.step.agent) · similar features: typical \(.step.cost_usd.p50 | money), bad case \(.step.cost_usd.p90 | money) (n=\(.k))"
        + " · this feature so far \(.spent.cost_usd | money)"
      end' ;;
  report)
    # Plain words, not percentile codes. The JSON keeps p25/p50/p75/p90.
    #   typical      p50: the middle of the similar features — half cost less, half more
    #   usual range  p25–p75: where the middle half of them landed
    #   bad case     p90: only 1 in 10 cost more than this
    printf '%s' "$result" | jq -r '
      def money: if . == null then "?" else (. * 100 | round) as $c
        | "$" + (($c / 100 | floor) | tostring) + "." + (($c % 100) | tostring | if length == 1 then "0" + . else . end) end;
      def kt: if . == null then "?" elif . >= 1000000 then ((. / 100000 | round) / 10 | tostring) + "M"
              else ((. / 1000 | round) | tostring) + "k" end;
      def pts: if . == null then "not learned yet" else (to_entries | map("\(.key) ~\(.value) pts") | join(", ")) + " (top of the usual range)" end;
      def span(f): "typical \(.p50 | f) · usual \(.p25 | f)–\(.p75 | f) · bad case \(.p90 | f)";
      def legend: "  typical = the middle of the similar features · usual = where the middle half landed · bad case = only 1 in 10 cost more";
      if .basis == "runs" then
        "Estimate for one \(.agent) run — from \(.n) measured run(s)",
        "  tokens  \(.tokens | span(kt))",
        "  cost    \(.cost_usd | span(money)), at today'"'"'s prices",
        "  limits  \(.window_points.p75 | pts)",
        legend
      else
        "Estimate: \(.size) — \(.feature | split("/") | last) (\(.kind); \(.signals.ac) AC, \(.signals.words) words, \(.signals.files) files named)",
        "  tokens  \(.tokens | span(kt))",
        "  cost    \(.cost_usd | span(money)), at today'"'"'s prices",
        "  limits  \(.window_points.p75 | pts)",
        (if .calibration.factor == null then empty else "  adjusted ×\(.calibration.factor) for how far off \(.calibration.n) earlier estimates were; unadjusted typical \(.raw_p50_tokens|kt)" end),
        (if (.pairs | length) == 0 then empty else "  models  " + (.pairs | to_entries | map("\(.key) \(.value * 100 | round)%") | join(", ")) end),
        (if .step == null then empty else "  step    \(.step.agent): typical \(.step.tokens.p50|kt), bad case \(.step.tokens.p90|kt); limits \(.step.window_points.p75 | pts)" end),
        (if .spent.runs == 0 then empty else "  spent   \(.spent.tokens|kt) so far (\(.spent.cost_usd|money)); \(if .remaining.p50 > 0 then "about \(.remaining.p50|kt) left if it turns out typical" else "already past typical" end)" end),
        (if (.gate.stop // false) then "  ⛔ GATE — \(.gate.why). Ask the user before the build (PROJECT.md → Estimate gate)." else empty end),
        (if .overrun then "  ⚠ OVERRUN — already past the bad case of similar features. Worth a look before spending more." else empty end),
        "  based on \(.k) of \(.n) past features:",
        (.neighbors[] | "    \(.slug)  \(.tokens|kt)  \(.cost_usd|money)  (\(.kind), distance \(.distance))"),
        legend
      end' ;;
esac
