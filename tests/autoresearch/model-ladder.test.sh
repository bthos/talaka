#!/usr/bin/env bash
# model-ladder.sh (#91): the rung comes from the Bagnik failures in the handoff
# log. On by default for Cmok; PROJECT.md changes it or turns it off.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

TOOL="$KIT_ROOT/templates/autoresearch/tools/model-ladder.sh"
METRICS="$KIT_ROOT/templates/autoresearch/tools/record-metrics.sh"
F=.tlk/features/2026-11-01-f

_proj() {  # _proj [SETTING]
  local p; p=$(make_tmp_project); mkdir -p "$p/$F"
  [ -z "${1:-}" ] || printf -- '- **Model ladder:** `%s`\n' "$1" > "$p/.tlk/PROJECT.md"
  printf '%s' "$p"
}
_ladder() { local p="$1"; shift; ( cd "$p" && ARTEFACTS_DIR="$p/.tlk" bash "$TOOL" "$@" ); }
_cmok()   { _ladder "$1" "$F" --agent cmok; }
_log()    { local l; for l in "${@:2}"; do printf '## 2026-11-01 10:00 %s\nResult: x\n' "$l" >> "$1/$F/handoff-log.md"; done; }
QA_FAIL='Bagnik → Coordinator [code QA] fail'

test_the_default_starts_where_cmok_always_did() {
  local p; p=$(_proj)
  assert_eq "model=sonnet" "$(_cmok "$p")" "no setting: sonnet first"
  assert_eq "" "$(_ladder "$p" "$F" --agent mokash)" "only cmok is on it"
  printf -- '- **Model ladder:** `<optional: e.g. cmok=haiku>sonnet>`\n' > "$p/.tlk/PROJECT.md"
  _log "$p" "$QA_FAIL"
  assert_eq "model=opus" "$(_cmok "$p")" "the template placeholder means the default too"
}

test_off_and_a_model_of_your_own_win_over_the_default() {
  local p; p=$(_proj off)
  assert_eq "" "$(_cmok "$p")" "off is off"
  assert_file_absent "$p/$F/ladder.json"
  p=$(_proj); mkdir -p "$p/.claude/agents"
  printf -- '---\nname: cmok\nmodel: opus\n---\n' > "$p/.claude/agents/cmok.md"
  assert_eq "" "$(_cmok "$p")" "a model set by hand is not lowered"
  printf -- '---\nname: cmok\nmodel: sonnet\n---\n' > "$p/.claude/agents/cmok.md"
  assert_eq "model=sonnet" "$(_cmok "$p")" "the kit's own model is"
}

test_each_failure_is_a_rung_up_to_the_top() {
  local p; p=$(_proj "cmok=haiku>sonnet>opus")
  assert_eq "model=haiku" "$(_cmok "$p")" "the first rung"
  _log "$p" "Cmok → Coordinator [build] done" "$QA_FAIL"
  assert_eq "model=sonnet" "$(_cmok "$p")" "one failure"
  assert_eq "model=sonnet" "$(_cmok "$p")" "asking again changes nothing"
  _log "$p" "Cmok [build] progress"
  assert_eq "model=sonnet" "$(_cmok "$p")" "nor does the run it was asked for"
  _log "$p" "Cmok → Coordinator [build] done" "$QA_FAIL" "Yaga → Coordinator [investigation] done"
  assert_eq "model=opus" "$(_cmok "$p")" "a side-loop in between keeps the failure"
  _log "$p" "Cmok → Coordinator [build] done" "$QA_FAIL"
  assert_eq "model=opus" "$(_cmok "$p")" "the top is the top"
}

test_a_failure_another_worker_fixed_is_not_this_workers() {
  local p; p=$(_proj "cmok=haiku>sonnet")
  _log "$p" "Bagnik → Coordinator [test gate] fail" "architecture-planning → Coordinator [arch + tests] done" "Bagnik → Coordinator [test gate] pass"
  assert_eq "model=haiku" "$(_cmok "$p")"
}

test_start_and_after() {
  local p; p=$(_proj "cmok=haiku>sonnet>opus@sonnet after=2")
  assert_eq "model=sonnet" "$(_cmok "$p")" "@ names the start"
  _log "$p" "$QA_FAIL" "Cmok → Coordinator [build] done"
  assert_eq "model=sonnet" "$(_cmok "$p")" "after=2: one failure is not enough"
  _log "$p" "$QA_FAIL"
  assert_eq "model=opus" "$(_cmok "$p")"
}

test_gates_trials_and_bad_ladders_run_as_usual() {
  local p; p=$(_proj "bagnik=haiku>opus cmok=haiku>sonnet ux=haiku>>opus")
  assert_eq "" "$(_ladder "$p" "$F" --agent bagnik 2>/dev/null)" "the quality gate keeps its model"
  assert_eq "" "$(_ladder "$p" "$F" --agent ux 2>/dev/null)" "a ladder with a hole"
  assert_eq "" "$(_ladder "$p" "$F" --agent mokash)" "not listed"
  printf -- '- **Model trials:** `cmok=sonnet rate=10`\n' >> "$p/.tlk/PROJECT.md"
  assert_eq "" "$(_cmok "$p" 2>/dev/null)" "a worker on trial is left to the coin"
}

test_record_metrics_writes_the_rung() {
  local p; p=$(_proj "cmok=haiku>sonnet ux=haiku>opus")
  _log "$p" "$QA_FAIL"
  _cmok "$p" >/dev/null; _ladder "$p" "$F" --agent ux >/dev/null; _cmok "$p" >/dev/null
  assert_eq "2" "$(grep -c '"rung"' "$p/$F/ladder.json")" "one entry per worker"
  ! command -v jq >/dev/null 2>&1 || assert_eq "2" "$(jq -r .cmok.rung "$p/$F/ladder.json")" "valid JSON"
  ( cd "$p" && ARTEFACTS_DIR="$p/.tlk" bash "$METRICS" --feature "$F" --agent cmok --tokens 10 ) >/dev/null 2>&1
  assert_file_contains "$p/$F/metrics.jsonl" '"agent":"cmok","variant":"ladder:2/2"'
}

test_suggest_needs_a_full_row_of_the_same_outcome() {
  local p i; p=$(_proj "cmok=haiku>sonnet>opus@sonnet")
  _arch() { mkdir -p "$p/.tlk/archive/features/2026-10-0$1-x"
    printf '{\n  "cmok": {"rung":%s,"start":2,"of":3,"model":"m","fails":0,"ladder":"haiku>sonnet>opus"}\n}\n' "$2" \
      > "$p/.tlk/archive/features/2026-10-0$1-x/ladder.json"; }
  _arch 1 3; for i in 2 3 4; do _arch "$i" 2; done
  assert_eq "" "$(_ladder "$p" --suggest)" "four features are too few for five"
  assert_contains "$(_ladder "$p" --suggest=3)" "cmok=haiku>sonnet>opus@haiku" "three clean passes: a lower start"
  assert_eq "" "$(_ladder "$p" --suggest=4)" "one climb among them: no advice"
  for i in 2 3 4; do _arch "$i" 3; done
  assert_contains "$(_ladder "$p" --suggest=4)" "cmok=haiku>sonnet>opus@opus" "all climbed: a higher start"
}

run_tests "$@"
