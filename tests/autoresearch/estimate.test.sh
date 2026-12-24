#!/usr/bin/env bash
# estimate.sh: estimate a feature from the measured cost of similar past
# features. Most of the point is in the refusals — too little history, a guess
# row, a closed estimate graded on itself — so a good share of these test those.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

TOOL="$KIT_ROOT/templates/autoresearch/tools/estimate.sh"
PRICING="$KIT_ROOT/templates/autoresearch/tools/pricing.json"

_need_jq() {
  command -v jq >/dev/null 2>&1 && return 0
  skip_test "jq absent — estimate.sh needs it"
  return 1
}

# _feature DIR AC WORDS FILES — spec.md with AC criteria, a plan of about
# WORDS words naming FILES source paths.
_feature() {
  local d="$1" ac="$2" words="$3" files="$4" i
  mkdir -p "$d"
  { echo "# Spec"; echo "## Acceptance Criteria"
    for ((i = 1; i <= ac; i++)); do echo "- [x] criterion number $i holds"; done; } > "$d/spec.md"
  { echo "# Tech plan"
    for ((i = 1; i <= files; i++)); do echo "- src/module$i/file$i.ts"; done
    for ((i = 1; i <= words / 10; i++)); do echo "one two three four five six seven eight nine ten"; done; } > "$d/tech-plan.md"
  echo "## log" > "$d/handoff-log.md"
}

# _row AGENT TOKENS [MODEL] [LIMITS-JSON] — one measured metrics row; all
# tokens are output tokens, so the re-priced cost is TOKENS × output price.
_row() {
  local model="${3:-claude-opus-5}" limits="${4:-null}"
  printf '{"ts":"2026-11-01T10:00:00Z","agent":"%s","tokens":%s,"cost_usd":99,"source":"measured","models":[{"provider":"anthropic","model":"%s","tokens":%s,"cost_usd":99,"price_source":"first-party","input":0,"output":%s,"cache_read":0,"cache_write_5m":0,"cache_write_1h":0,"cache_write_untyped":0}],"limits":%s}\n' \
    "$1" "$2" "$model" "$2" "$2" "$limits"
}

# Six archived features: three small (2 AC, ~100 words), three large (12 AC,
# ~2000 words, 15 files). Small ones cost 100k–120k tokens, large ones 1M–1.2M.
_history() {
  local p="$1" a="$1/.tlk/archive/features" i
  for i in 1 2 3; do
    _feature "$a/2026-10-0$i-small-$i" 2 100 1
    { _row cmok $(( 80000 + i * 10000 )); _row bagnik 10000; } > "$a/2026-10-0$i-small-$i/metrics.jsonl"
    _feature "$a/2026-10-1$i-large-$i" 12 2000 15
    { _row cmok $(( 900000 + i * 100000 )); _row bagnik 100000; } > "$a/2026-10-1$i-large-$i/metrics.jsonl"
  done
}

_est() {  # _est PROJ ARGS...
  local proj="$1"; shift
  ( cd "$proj" && ARTEFACTS_DIR="$proj/.tlk" bash "$TOOL" --pricing "$PRICING" "$@" )
}

test_refuses_without_enough_history() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  _feature "$proj/.tlk/archive/features/2026-10-01-only" 2 100 1
  _row cmok 1000 > "$proj/.tlk/archive/features/2026-10-01-only/metrics.jsonl"
  _feature "$proj/.tlk/features/2026-11-01-new" 2 100 1
  local err="$proj/err" rc=0
  _est "$proj" .tlk/features/2026-11-01-new >/dev/null 2>"$err" || rc=$?
  assert_eq "3" "$rc" "exit 3 with one past feature"
  assert_contains "$(cat "$err")" "No estimate" "and says why"
}

test_a_small_feature_is_estimated_from_the_small_ones() {
  _need_jq || return
  local proj; proj=$(make_tmp_project); _history "$proj"
  _feature "$proj/.tlk/features/2026-11-01-new-small" 2 120 1
  local out; out=$(_est "$proj" .tlk/features/2026-11-01-new-small --k 3 2>/dev/null)
  assert_eq "small-1 small-2 small-3" "$(printf '%s' "$out" | jq -r '[.neighbors[].slug | sub("^[0-9-]+"; "")] | sort | join(" ")')" \
    "the nearest features are the small ones"
  assert_eq "110000" "$(printf '%s' "$out" | jq -r '.tokens.p50')" "p50 is their median (100k, 110k, 120k)"
  assert_eq "S" "$(printf '%s' "$out" | jq -r '.size')" "and that is this project's S"
  # Re-priced at today's Opus 5 output price ($25/MTok), not the recorded $99.
  assert_eq "2.75" "$(printf '%s' "$out" | jq -r '.cost_usd.p50')" "cost is re-priced: 110k × \$25/MTok = \$2.75"
  assert_eq "100000" "$(printf '%s' "$out" | jq -r '.by_agent.cmok.p50')" "per-agent ranges"
}

test_a_large_feature_is_estimated_from_the_large_ones() {
  _need_jq || return
  local proj; proj=$(make_tmp_project); _history "$proj"
  _feature "$proj/.tlk/features/2026-11-01-new-large" 11 1800 14
  local out; out=$(_est "$proj" .tlk/features/2026-11-01-new-large --k 3 2>/dev/null)
  assert_eq "1200000" "$(printf '%s' "$out" | jq -r '.tokens.p50')" "p50 from the large features"
  assert_eq "XL" "$(printf '%s' "$out" | jq -r '.size')" "XL in this project"
}

test_unmeasured_rows_never_count() {
  _need_jq || return
  local proj; proj=$(make_tmp_project); _history "$proj"
  local d="$proj/.tlk/archive/features/2026-10-01-small-1"
  printf '{"agent":"cmok","tokens":999999999,"source":"estimated"}\n' >> "$d/metrics.jsonl"
  _feature "$proj/.tlk/features/2026-11-01-new" 2 120 1
  local out; out=$(_est "$proj" .tlk/features/2026-11-01-new --k 3 2>/dev/null)
  assert_eq "100000" "$(printf '%s' "$out" | jq -r '.neighbors[] | select(.slug == "2026-10-01-small-1") | .tokens')" \
    "an estimated row is not added to the feature's tokens"
}

test_spent_remaining_and_overrun() {
  _need_jq || return
  local proj; proj=$(make_tmp_project); _history "$proj"
  local d="$proj/.tlk/features/2026-11-01-new"
  _feature "$d" 2 120 1
  _row cmok 50000 > "$d/metrics.jsonl"
  local out; out=$(_est "$proj" .tlk/features/2026-11-01-new --k 3 2>/dev/null)
  assert_eq "50000 60000 false" "$(printf '%s' "$out" | jq -r '"\(.spent.tokens) \(.remaining.p50) \(.overrun)"')" "spent and left"
  _row cmok 500000 >> "$d/metrics.jsonl"
  out=$(_est "$proj" .tlk/features/2026-11-01-new --k 3 2>/dev/null)
  assert_eq "true" "$(printf '%s' "$out" | jq -r '.overrun')" "past p90 is an overrun"
  assert_contains "$(_est "$proj" .tlk/features/2026-11-01-new --k 3 --report 2>/dev/null)" "OVERRUN" "and the report says so"
}

test_write_then_close_calibrates_later_estimates() {
  _need_jq || return
  local proj; proj=$(make_tmp_project); _history "$proj"
  local i d
  # Three features, each estimated at 110k and actually spending twice that.
  for i in 1 2 3; do
    d="$proj/.tlk/features/2026-11-0$i-run-$i"
    _feature "$d" 2 120 1
    _est "$proj" "$d" --k 3 --write >/dev/null 2>&1
    assert_file_exists "$d/estimate.json" "estimate.json written"
    _row cmok 220000 > "$d/metrics.jsonl"
    _est "$proj" --close "$d" >/dev/null 2>&1
    assert_eq "2" "$(jq -r '.actual.ratio' "$d/estimate.json")" "actual is ×2 the estimate"
  done
  assert_eq "3" "$(grep -c . "$proj/.tlk/autoresearch/runs/estimates.jsonl")" "one calibration row per close"
  assert_eq "true" "$(tail -n1 "$proj/.tlk/autoresearch/runs/estimates.jsonl" \
    | jq -r '.est_p25_tokens <= .est_p50_tokens and .est_p50_tokens <= .est_p75_tokens and .est_p25_tokens != null')" \
    "the row keeps the usual range (p25–p75) for the calibration chart"
  assert_eq "2" "$(_est "$proj" --calibration 2>/dev/null | jq -r '.factor')" "median ratio ×2"

  _feature "$proj/.tlk/features/2026-11-09-next" 2 120 1
  local out; out=$(_est "$proj" .tlk/features/2026-11-09-next --k 3 2>/dev/null)
  assert_eq "220000 110000" "$(printf '%s' "$out" | jq -r '"\(.tokens.p50) \(.raw_p50_tokens)"')" \
    "the next estimate is scaled by the calibration, raw p50 kept beside it"
}

test_rewrite_keeps_the_first_estimate_for_grading() {
  _need_jq || return
  local proj; proj=$(make_tmp_project); _history "$proj"
  local d="$proj/.tlk/features/2026-11-01-new"
  _feature "$d" 2 120 1
  _est "$proj" "$d" --k 3 --write >/dev/null 2>&1
  _feature "$d" 12 2000 15                       # the plan grew
  _est "$proj" "$d" --k 3 --write >/dev/null 2>&1
  assert_eq "110000 1200000" "$(jq -r '"\(.first.tokens.p50) \(.tokens.p50)"' "$d/estimate.json")" \
    "the latest estimate updates, the first stays for calibration"
}

test_agent_alone_estimates_one_run_from_the_cost_log() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/autoresearch/runs"
  local i
  for i in 1 2 3 4 5; do _row bagnik $(( i * 1000 )); done > "$proj/.tlk/autoresearch/runs/cost.jsonl"
  local out; out=$(_est "$proj" --agent bagnik 2>/dev/null)
  assert_eq "3000" "$(printf '%s' "$out" | jq -r '.tokens.p50')" "median bagnik run"
  local rc=0; _est "$proj" --agent cmok >/dev/null 2>&1 || rc=$?
  assert_eq "3" "$rc" "no cmok runs, no estimate"
}

test_need_prints_limit_points_once_learned() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/autoresearch/runs"
  local i
  # Each 1M-token run took 4 points of 5h and 1 of 7d.
  for i in 1 2 3 4 5; do _row cmok 1000000 claude-opus-5 '{"5h":[10,14],"7d":[30,31]}'; done \
    > "$proj/.tlk/autoresearch/runs/cost.jsonl"
  assert_eq "5h=4 7d=1" "$(_est "$proj" --agent cmok --need 2>/dev/null)" "p75 of a run, in points"
  for i in 1 2 3 4 5; do _row bagnik 1000; done >> "$proj/.tlk/autoresearch/runs/cost.jsonl"
  assert_eq "" "$(_est "$proj" --agent bagnik --need 2>/dev/null)" "nothing when no row recorded points"
}

test_close_without_an_estimate_is_exit_3() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/features/2026-11-01-x"
  local rc=0; _est "$proj" --close .tlk/features/2026-11-01-x >/dev/null 2>&1 || rc=$?
  assert_eq "3" "$rc" "nothing to close"
}

test_estimate_gate_from_project_md() {
  _need_jq || return
  local proj; proj=$(make_tmp_project); _history "$proj"
  _feature "$proj/.tlk/features/2026-11-01-big" 12 2000 15
  printf '## Project-Specific Configuration\n- **Estimate gate:** `cost=10 size=XL`\n' > "$proj/.tlk/PROJECT.md"
  local out; out=$(_est "$proj" .tlk/features/2026-11-01-big --k 3 2>/dev/null)
  assert_eq "true" "$(printf '%s' "$out" | jq -r '.gate.stop')" "an XL over \$10 stops"
  assert_contains "$(printf '%s' "$out" | jq -r '.gate.why')" "size XL" "and names why"
  _feature "$proj/.tlk/features/2026-11-01-small" 2 120 1
  assert_eq "false" "$(_est "$proj" .tlk/features/2026-11-01-small --k 3 2>/dev/null | jq -r '.gate.stop')" "a small one passes"
  printf -- '- **Estimate gate:** `<optional: …>`\n' > "$proj/.tlk/PROJECT.md"
  assert_eq "null" "$(_est "$proj" .tlk/features/2026-11-01-small --k 3 2>/dev/null | jq -r '.gate')" "the template placeholder is no gate"
}

test_close_records_each_workers_pair_and_size_adjusted_cost() {
  _need_jq || return
  local proj; proj=$(make_tmp_project); _history "$proj"
  local d="$proj/.tlk/features/2026-11-01-new"
  _feature "$d" 2 120 1
  _est "$proj" "$d" --k 3 --write >/dev/null 2>&1
  { _row cmok 200000; _row bagnik 10000 claude-sonnet-5; } > "$d/metrics.jsonl"
  _est "$proj" --close "$d" >/dev/null 2>&1
  local row; row=$(tail -n1 "$proj/.tlk/autoresearch/runs/estimates.jsonl")
  # Cmok was expected to take 100k (median of 90k, 100k, 110k) and took 200k on Opus 5 ($25/MTok output).
  assert_eq "anthropic/claude-opus-5 2 50" "$(printf '%s' "$row" | jq -r '.by_agent.cmok | "\(.pair) \(.work_ratio) \(.cost_per_unit)"')" \
    "pair, tokens ÷ expected, and cost per 1M expected tokens"
  assert_eq "anthropic/claude-sonnet-5" "$(printf '%s' "$row" | jq -r '.by_agent.bagnik.pair')" "each worker its own pair"

  # A feature where model-trial.sh rolled for a worker carries the arm.
  local d2="$proj/.tlk/features/2026-11-02-trial"
  _feature "$d2" 2 120 1
  _est "$proj" "$d2" --k 3 --write >/dev/null 2>&1
  printf '{\n  "cmok": {"arm":"trial","model":"sonnet","rate":10,"rolled_at":"x"}\n}\n' > "$d2/trials.json"
  _row cmok 100000 claude-sonnet-5 > "$d2/metrics.jsonl"
  _est "$proj" --close "$d2" >/dev/null 2>&1
  assert_eq "trial sonnet" "$(tail -n1 "$proj/.tlk/autoresearch/runs/estimates.jsonl" | jq -r '.by_agent.cmok.trial | "\(.arm) \(.model)"')" \
    "the trial arm reaches the calibration log"
}

test_line_names_the_step_cost_and_the_spend_so_far() {
  _need_jq || return
  local proj; proj=$(make_tmp_project); _history "$proj"
  local d="$proj/.tlk/features/2026-11-01-new"
  _feature "$d" 2 120 1
  _row bagnik 40000 > "$d/metrics.jsonl"
  # cmok in the three small features: 90k, 100k, 110k output tokens at $25/MTok.
  assert_eq '→ cmok · similar features: typical $2.50, bad case $2.70 (n=3) · this feature so far $1.00' \
    "$(_est "$proj" .tlk/features/2026-11-01-new --k 3 --agent cmok --line 2>/dev/null)" "one line, history only"
  assert_eq "" "$(_est "$proj" .tlk/features/2026-11-01-new --k 3 --agent yaga --line 2>/dev/null)" \
    "silent for a step the similar features never ran"
  local rc=0; _est "$proj" .tlk/features/2026-11-01-new --line >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "--line needs --agent"
}

test_receipt_sums_what_was_measured_and_counts_the_rest() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  local d="$proj/.tlk/features/2026-11-01-export"
  mkdir -p "$d"
  { _row cmok 100000 claude-opus-5 '{"5h":[10,14],"7d":[30,31]}'; _row bagnik 20000
    printf '{"agent":"mokash","tokens":5000,"source":"estimated"}\n{"agent":"zlydni","source":"none"}\n'; } > "$d/metrics.jsonl"
  cat > "$d/handoff-log.md" <<'LOG'
## 2026-11-01 09:00 [Cmok] [build] progress
Result: started — build
## 2026-11-01 10:00 Bagnik → Coordinator [code QA] fail
Result: FAIL — 3 tests
## 2026-11-01 11:00 [User] → Coordinator [UAT] fail
Result: rejected — needs paging
## 2026-11-01 12:00 [Bagnik] → Coordinator [code QA] [done]
Result: FAIL — 1 test
## 2026-11-02 13:30 [Bagnik] → Coordinator [code QA] [pass]
Result: PASS
LOG
  local out; out=$(_est "$proj" --receipt .tlk/features/2026-11-01-export --json 2>/dev/null)
  assert_eq "3 2 1 1" "$(printf '%s' "$out" | jq -r '"\(.cost_usd) \(.fix_loops) \(.uat.rounds) \(.uat.rejected)"')" \
    "120k × \$25/MTok; two Bagnik FAILs (by status and by Result); one rejected UAT round"
  assert_eq "1 1 1" "$(printf '%s' "$out" | jq -r '"\(.rows.estimated) \(.rows.unmeasured) \(.limit_points["7d"])"')" "the rest counted, not priced"
  assert_eq "102600" "$(printf '%s' "$out" | jq -r '.wall_seconds')" "first to last dated entry: 28 h 30 min"
  local txt; txt=$(_est "$proj" --receipt .tlk/features/2026-11-01-export --write 2>/dev/null)
  assert_contains "$txt" "1 d 4 h" "wall time in words"
  assert_eq "1 1" "$(printf '%s\n' "$txt" | awk '/^ rows (estimated|unmeasured), not priced/ { printf "%s%s", s, $NF; s = " " }')" "names what it left out"
  assert_contains "$(cat "$d/receipt.md")" "Receipt — 2026-11-01-export" "--write saves receipt.md"
}

test_receipt_of_an_empty_feature_still_prints() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/features/2026-11-01-empty"
  local out; out=$(_est "$proj" --receipt .tlk/features/2026-11-01-empty 2>/dev/null)
  assert_eq '$0.00' "$(printf '%s\n' "$out" | awk '$1 == "TOTAL" { print $2 }')" "zero, not an error"
  assert_contains "$out" "not dated" "and says the log has no dates"
}

test_receipt_is_one_narrow_column() {
  # Issue #140: per-agent costs were one long line that wrapped.
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  local d="$proj/.tlk/features/2026-11-01-export"
  mkdir -p "$d"
  { _row requirements-eliciting 100000 claude-opus-5 '{"5h":[10,14],"7d":[30,31]}'; _row cmok 20000
    _row a-worker-with-a-name-as-wide-as-the-column 1000; } > "$d/metrics.jsonl"
  printf '## 2026-11-01 09:00 [Cmok] x\n## 2026-11-01 11:00 [User] → Coordinator [UAT] fail\nResult: no\n' > "$d/handoff-log.md"
  printf '{"size":"L","cost_usd":{"p50":17.34,"p90":40.38},"actual":{"ratio":0.68}}\n' > "$d/estimate.json"
  local txt wide; txt=$(_est "$proj" --receipt "$d" 2>/dev/null); txt=${txt//$'\r'/}
  wide=$(printf '%s' "$txt" | jq -R -r 'select(length > 44)')   # jq counts characters, not bytes
  assert_eq "" "$wide" "no line is wider than the receipt"
  assert_not_contains "$txt" " · " "no chains"
  # Every value ends in the last column.
  assert_eq "" "$(printf '%s' "$txt" | jq -R -r 'select(test("^ .*(\\$|TOTAL|tokens|rounds|pts|rows|duration)")) | select(length != 44)')" "values are right-aligned"
  local flat; flat=$(printf '%s' "$txt" | tr -s ' ')
  assert_contains "$flat" ' cmok $0.50'
  assert_contains "$flat" ' actual vs typical tokens ×0.68'
  assert_contains "$flat" ' limit used, 5h 4 pts'
}

run_tests "$@"
