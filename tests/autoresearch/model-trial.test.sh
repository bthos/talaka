#!/usr/bin/env bash
# model-trial.sh: opt-in, coin-decided model trials on real features. The coin
# is rolled once per feature and worker and sticks; gates and commits are never
# trial targets; nothing happens unless PROJECT.md asks for it.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

TOOL="$KIT_ROOT/templates/autoresearch/tools/model-trial.sh"
METRICS="$KIT_ROOT/templates/autoresearch/tools/record-metrics.sh"

_proj() {  # _proj [SETTING] → project with one feature and PROJECT.md
  local p; p=$(make_tmp_project)
  mkdir -p "$p/.tlk/features/2026-11-01-f"
  [ -z "${1:-}" ] || printf -- '- **Model trials:** `%s`\n' "$1" > "$p/.tlk/PROJECT.md"
  printf '%s' "$p"
}
_trial() {  # _trial PROJ ROLL ARGS...
  local p="$1" roll="$2"; shift 2
  ( cd "$p" && ARTEFACTS_DIR="$p/.tlk" TLK_TRIAL_ROLL="$roll" bash "$TOOL" .tlk/features/2026-11-01-f "$@" )
}

test_nothing_without_the_setting() {
  local p; p=$(_proj)
  assert_eq "" "$(_trial "$p" 0 --agent cmok)" "no setting, no trial"
  assert_file_absent "$p/.tlk/features/2026-11-01-f/trials.json" "and nothing written"
  printf -- '- **Model trials:** `<optional: …>`\n' > "$p/.tlk/PROJECT.md"
  assert_eq "" "$(_trial "$p" 0 --agent cmok)" "the template placeholder is no setting"
}

test_a_hit_runs_the_trial_model_and_sticks() {
  local p; p=$(_proj "cmok=sonnet rate=10")
  assert_eq "model=sonnet" "$(_trial "$p" 5 --agent cmok)" "a roll under the rate is a trial"
  assert_eq "model=sonnet" "$(_trial "$p" 99 --agent cmok)" "the next call keeps the same arm"
  assert_file_contains "$p/.tlk/features/2026-11-01-f/trials.json" '"cmok": {"arm":"trial","model":"sonnet"' "recorded"
}

test_a_miss_is_control_and_sticks() {
  local p; p=$(_proj "cmok=sonnet ux=haiku rate=10")
  assert_eq "" "$(_trial "$p" 50 --agent cmok)" "a roll over the rate is control: run as usual"
  assert_eq "" "$(_trial "$p" 0 --agent cmok)" "still control"
  _trial "$p" 0 --agent ux >/dev/null
  if command -v jq >/dev/null 2>&1; then
    assert_eq "control trial" "$(jq -r '"\(.cmok.arm) \(.ux.arm)"' "$p/.tlk/features/2026-11-01-f/trials.json")" \
      "one roll per worker, valid JSON with several entries"
  fi
}

test_unlisted_workers_and_gates_are_never_trialled() {
  local p; p=$(_proj "cmok=sonnet bagnik=haiku zlydni=haiku rate=100")
  assert_eq "" "$(_trial "$p" 0 --agent mokash)" "not listed"
  assert_eq "" "$(_trial "$p" 0 --agent bagnik 2>/dev/null)" "the quality gate is not an experiment"
  assert_eq "" "$(_trial "$p" 0 --agent zlydni 2>/dev/null)" "nor are commits"
}

test_record_metrics_tags_the_arm() {
  local p; p=$(_proj "cmok=sonnet ux=haiku rate=10")
  _trial "$p" 0 --agent cmok >/dev/null; _trial "$p" 90 --agent ux >/dev/null
  ( cd "$p" && ARTEFACTS_DIR="$p/.tlk" bash "$METRICS" --feature .tlk/features/2026-11-01-f --agent cmok --tokens 10 ) >/dev/null 2>&1
  ( cd "$p" && ARTEFACTS_DIR="$p/.tlk" bash "$METRICS" --feature .tlk/features/2026-11-01-f --agent ux --tokens 10 ) >/dev/null 2>&1
  local m="$p/.tlk/features/2026-11-01-f/metrics.jsonl"
  assert_file_contains "$m" '"agent":"cmok","variant":"model:sonnet"' "trial arm"
  assert_file_contains "$m" '"agent":"ux","variant":"trial-control"' "control arm"
}

test_analyze_compares_the_arms() {
  command -v jq >/dev/null 2>&1 || { skip_test "jq absent"; return; }
  local p i; p=$(make_tmp_project)
  mkdir -p "$p/.tlk/autoresearch/runs"
  printf '{"ts":"%s","agent":"cmok","tokens":1,"cost_usd":1,"source":"measured"}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$p/.tlk/autoresearch/runs/cost.jsonl"
  _e() { printf '{"ts":"%s","feature":"f","by_agent":{"cmok":{"pair":"anthropic/x","work_ratio":%s,"cost_per_unit":%s,"trial":{"arm":"%s","model":"sonnet"}}}}\n' \
           "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$3"; }
  { for i in 1 2 3; do _e 1.2 6 trial; _e 1.0 10 control; done; } > "$p/.tlk/autoresearch/runs/estimates.jsonl"
  local out; out=$( cd "$p" && ARTEFACTS_DIR="$p/.tlk" bash "$KIT_ROOT/templates/autoresearch/tools/analyze-metrics.sh" --json )
  assert_eq "0.6 cheaper" "$(printf '%s' "$out" | jq -r '.trials[0] | "\(.cost_ratio) \(.verdict)"')" \
    "sonnet needed 20% more work but cost 40% less per unit"
}

run_tests "$@"
