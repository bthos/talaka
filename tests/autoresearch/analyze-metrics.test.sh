#!/usr/bin/env bash
# analyze-metrics.sh --by-model: which provider/model pairs each agent ran on,
# what a run cost on each, and a verdict only when both sides have enough runs.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

TOOL="$KIT_ROOT/templates/autoresearch/tools/analyze-metrics.sh"

_need_jq() {
  command -v jq >/dev/null 2>&1 && return 0
  skip_test "jq absent — analyze-metrics needs it"
  return 1
}

# _row AGENT PROVIDER MODEL TOKENS COST ACCURACY
_row() {
  printf '{"ts":"%s","agent":"%s","tokens":%s,"cost_usd":%s,"accuracy":%s,"source":"measured","models":[{"provider":"%s","model":"%s","tokens":%s,"cost_usd":%s}]}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$4" "$5" "$6" "$2" "$3" "$4" "$5"
}

_analyze() {  # _analyze PROJ ARGS...
  local proj="$1"; shift
  ( cd "$proj" && ARTEFACTS_DIR="$proj/.tlk" bash "$TOOL" "$@" )
}

_log() { mkdir -p "$1/.tlk/autoresearch/runs"; cat > "$1/.tlk/autoresearch/runs/cost.jsonl"; }

test_a_cheaper_pair_at_the_same_accuracy_is_called_cheaper() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  { for i in 1 2 3 4; do _row cmok anthropic claude-opus-5 100000 2.0 0.9; done
    for i in 1 2 3;   do _row cmok anthropic claude-sonnet-5 120000 1.0 0.9; done; } | _log "$proj"
  local out; out=$(_analyze "$proj" --json)
  assert_eq "anthropic/claude-opus-5" "$(printf '%s' "$out" | jq -r '.by_model[0].baseline')" "most-used pair is the baseline"
  assert_eq "0.5 cheaper" "$(printf '%s' "$out" | jq -r '.by_model[0].pairs[1].vs_baseline | "\(.cost_ratio) \(.verdict)"')" \
    "half the cost per run, same accuracy"
  assert_contains "$(_analyze "$proj" --report --by-model)" "×0.5 cost" "the report shows it"
}

test_no_verdict_on_too_few_runs() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  { for i in 1 2 3; do _row cmok anthropic claude-opus-5 100000 2.0 0.9; done
    _row cmok bedrock claude-opus-5 100000 0.5 0.9; } | _log "$proj"
  assert_eq "too few runs" "$(_analyze "$proj" --json | jq -r '.by_model[0].pairs[1].vs_baseline.verdict')" "one run is not evidence"
}

test_same_model_on_two_providers_is_two_pairs() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  { for i in 1 2 3; do _row bagnik anthropic claude-opus-5 1000 0.02 1; _row bagnik vertex claude-opus-5 1000 0.03 1; done; } | _log "$proj"
  assert_eq "2" "$(_analyze "$proj" --json | jq -r '.by_model[0].pairs | length')" "provider is part of the key"
}

test_cheaper_but_less_accurate_is_not_cheaper() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  { for i in 1 2 3; do _row cmok anthropic claude-opus-5 100000 2.0 0.95; _row cmok anthropic claude-haiku-4-5 50000 0.4 0.7; done
    _row cmok anthropic claude-opus-5 100000 2.0 0.95; } | _log "$proj"
  assert_eq "cheaper, less accurate" "$(_analyze "$proj" --json | jq -r '.by_model[0].pairs[1].vs_baseline.verdict')" \
    "a pass-rate drop is named, never hidden in \"cheaper\""
}

test_rows_without_models_are_left_out() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  printf '{"ts":"%s","agent":"cmok","tokens":100,"cost_usd":1,"source":"measured"}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" | _log "$proj"
  assert_eq "0" "$(_analyze "$proj" --json | jq -r '.by_model | length')" "older rows carry no pair"
  assert_contains "$(_analyze "$proj" --report --by-model)" "No measured run records its provider/model yet" "and the report says so"
}

run_tests "$@"
