#!/usr/bin/env bash
# Tests for autoresearch/step.sh (`tlk ratchet`) — the agent driver of the
# prompt ratchet. No model CLI runs: every mutator / generator / judge call is a
# task file (agent-call.sh) that a fresh subagent answers. Here a scripted
# "agent" answers them, and a `claude` on PATH that fails loudly proves the
# driver never falls back to it.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

REL=".claude/agents/cmok.md"

# _project LIVE_AGENT_TEXT — a project with AutoResearch set up: program.md, a
# two-entry eval set and one agent. Echoes the root.
_project() {
  local proj; proj=$(make_tmp_project); install_kit_into "$proj"
  local art="$proj/.tlk"
  mkdir -p "$art/autoresearch/eval-set" "$proj/.claude/agents" "$proj/.bin"
  printf 'λ = 0.3\n' > "$art/autoresearch/program.md"
  printf -- '- **Judge samples:** `1`\n' > "$art/PROJECT.md"
  local i
  for i in 1 2; do
    printf '# entry %s\n\n## Requirements\n\nMust do thing %s.\n\n## Reference output\n\nThing %s done at file.js:1.\n' \
      "$i" "$i" "$i" > "$art/autoresearch/eval-set/e$i.md"
  done
  printf -- '---\nname: cmok\n---\n%s\n' "$1" > "$proj/$REL"
  printf '#!/bin/sh\necho CLAUDE_WAS_RUN >> "%s/claude.log"; exit 1\n' "$proj" > "$proj/.bin/claude"
  chmod +x "$proj/.bin/claude"
  printf '%s' "$proj"
}

# _count GLOB… — how many of the expanded paths exist (0 for an unmatched glob).
_count() { local n=0 f; for f in "$@"; do [ -e "$f" ] && n=$((n + 1)); done; echo "$n"; }

_ratchet() { ( cd "$1" && PATH="$1/.bin:$PATH" bash talaka/autoresearch/step.sh "${@:2}" </dev/null ) 2>&1; }

# _agent PROJ MUTATION — play the subagents: answer every queued task.
#   mutator   → the target file with MUTATION appended
#   generator → claims the work only when its worker prompt has "GOOD RULE"
#   judge     → 1 iff the output it judges claims the work
_agent() {
  local proj="$1" mutation="$2" t ans role
  for t in "$proj"/.tlk/autoresearch/agent/tasks/*.md; do
    [ -f "$t" ] || continue
    ans=$(sed -n 's/^- \*\*Answer file:\*\* `\(.*\)`$/\1/p' "$t")
    [ -s "$proj/$ans" ] && continue
    role=$(sed -n 's/^# Ratchet task — role: //p' "$t")
    case "$role" in
      mutator)   { cat "$proj/$REL"; printf '%s\n' "$mutation"; } > "$proj/$ans" ;;
      generator) if grep -q 'GOOD RULE' "$t"; then echo "Thing done at file.js:1." > "$proj/$ans"
                 else echo "Nothing done." > "$proj/$ans"; fi ;;
      judge)     if awk '/^Output:/{o=1} o' "$t" | grep -q 'Thing done'; then printf 1 > "$proj/$ans"
                 else printf 0 > "$proj/$ans"; fi ;;
    esac
  done
}

# _drive PROJ MUTATION — step + answer until the run finishes (bounded).
_drive() {
  local i out
  for i in 1 2 3 4 5 6 7 8; do
    out=$(_ratchet "$1" step)
    case "$out" in *"ratchet is finished"*) printf '%s' "$out"; return 0 ;; esac
    _agent "$1" "$2"
  done
  printf '%s' "$out"; return 1
}

# ---------------------------------------------------------------------------

test_start_queues_the_mutation_for_the_agent() {
  local proj out; proj=$(_project "AGENT ORIGINAL")
  out=$(_ratchet "$proj" start --rounds=1) || fail "start failed: $out"
  assert_contains "$out" "[AGENT ACTION REQUIRED] 1 ratchet task(s)"
  assert_contains "$out" "(mutator 1, generator 0, judge 0)"
  assert_contains "$out" "/loop 15m Run \`talaka/kit.sh ratchet step\`" "Claude Code loop with an interval"
  assert_contains "$out" "/loop 6 --until 'talaka/kit.sh ratchet status --done'" "omp loop with a count and --until"
  local t; t=$(ls "$proj"/.tlk/autoresearch/agent/tasks/mutator-*.md)
  assert_file_contains "$t" "## Role: mutator"
  assert_file_contains "$t" "Answer file:"
  assert_file_contains "$proj/$REL" "AGENT ORIGINAL" "the live prompt is untouched while waiting"
}

test_a_full_round_accepts_a_better_mutation() {
  local proj out; proj=$(_project "AGENT ORIGINAL")
  _ratchet "$proj" start --rounds=1 >/dev/null
  _agent "$proj" "GOOD RULE"
  out=$(_ratchet "$proj" step)
  assert_contains "$out" "(mutator 0, generator 4, judge 0)" "both variants × both entries, queued in one step"
  _agent "$proj" "GOOD RULE"
  out=$(_ratchet "$proj" step)
  assert_contains "$out" "(mutator 0, generator 0, judge 4)" "then every verdict, in one step"
  _agent "$proj" "GOOD RULE"
  out=$(_ratchet "$proj" step)
  assert_contains "$out" "ACCEPT"
  assert_contains "$out" "ratchet is finished"
  assert_file_contains "$proj/$REL" "GOOD RULE" "the accepted mutation is live"
  assert_file_contains "$proj/.tlk/autoresearch/runs/ratchet.jsonl" '"file":".claude/agents/cmok.md"'
  assert_file_absent "$proj/claude.log" "no model CLI was run"
  assert_eq "" "$(ls "$proj/.tlk/autoresearch/agent/tasks" 2>/dev/null)" "the queue is cleared after the round"
}

test_a_worse_mutation_is_rejected_and_reverted() {
  local proj out; proj=$(_project "GOOD RULE")
  _ratchet "$proj" start --rounds=1 >/dev/null
  # The mutator's answer drops the rule that made the worker claim the work.
  _agent_worse() {
    local t ans
    for t in "$proj"/.tlk/autoresearch/agent/tasks/mutator-*.md; do
      [ -f "$t" ] || continue
      ans=$(sed -n 's/^- \*\*Answer file:\*\* `\(.*\)`$/\1/p' "$t")
      printf -- '---\nname: cmok\n---\nWORSE\n' > "$proj/$ans"
    done
  }
  _agent_worse
  out=$(_drive "$proj" "unused") || fail "the run did not finish: $out"
  assert_contains "$out" "REJECT"
  assert_file_contains     "$proj/$REL" "GOOD RULE" "baseline restored"
  assert_file_not_contains "$proj/$REL" "WORSE"
}

test_tasks_are_blind_to_the_variant() {
  local proj f; proj=$(_project "AGENT ORIGINAL")
  _ratchet "$proj" start --rounds=1 >/dev/null
  _agent "$proj" "GOOD RULE"; _ratchet "$proj" step >/dev/null
  _agent "$proj" "GOOD RULE"; _ratchet "$proj" step >/dev/null
  for f in "$proj"/.tlk/autoresearch/agent/tasks/generator-*.md "$proj"/.tlk/autoresearch/agent/tasks/judge-*.md; do
    [ -f "$f" ] || continue
    if grep -qiE 'baseline|proposal|variants/' "$f"; then fail "$(basename "$f") names the variant"; fi
  done
  assert_eq "4" "$(_count "$proj"/.tlk/autoresearch/agent/tasks/judge-*.md)" "judge tasks were checked"
}

test_status_done_and_stop() {
  local proj rc; proj=$(_project "AGENT ORIGINAL")
  rc=0; _ratchet "$proj" status --done >/dev/null || rc=$?
  assert_eq 0 "$rc" "no run: done (a loop with --until stops)"
  _ratchet "$proj" start --rounds=2 >/dev/null
  rc=0; _ratchet "$proj" status --done >/dev/null || rc=$?
  assert_eq 1 "$rc" "a run going: not done"
  rc=0; _ratchet "$proj" start >/dev/null || rc=$?
  assert_eq 2 "$rc" "a second start is refused while one runs"
  _ratchet "$proj" stop >/dev/null
  rc=0; _ratchet "$proj" status --done >/dev/null || rc=$?
  assert_eq 0 "$rc" "stopped: done"
  assert_file_contains "$proj/$REL" "AGENT ORIGINAL"
}

test_judge_queues_every_call_in_one_pass_and_a_known_zero_decides() {
  local proj rc out t ans; proj=$(_project "X")
  local req=$'## Acceptance\n- Does A.\n- Does B.'
  _judge() { ( cd "$proj" && TLK_AGENT_DRIVER=1 bash talaka/autoresearch/tools/judge.sh \
                 --samples 2 --requirement "$req" --output "A and B done" ) 2>/dev/null; }
  rc=0; _judge >/dev/null || rc=$?
  assert_eq 75 "$rc" "queued, no verdict"
  assert_eq 4 "$(_count "$proj"/.tlk/autoresearch/agent/tasks/judge-*.md)" "2 criteria × 2 samples, all at once"
  # One sample of criterion B says 0: the verdict is 0 though others still wait.
  for t in "$proj"/.tlk/autoresearch/agent/tasks/judge-*.md; do
    if awk '/^The criterion to judge:/{c=1} c' "$t" | grep -q 'Does B'; then
      ans=$(sed -n 's/^- \*\*Answer file:\*\* `\(.*\)`$/\1/p' "$t"); printf 0 > "$proj/$ans"; break
    fi
  done
  rc=0; out=$(_judge) || rc=$?
  assert_eq 0 "$rc"
  assert_eq 0 "$out" "a known 0 decides"
}

test_unset_up_autoresearch_is_refused() {
  local proj out rc=0; proj=$(_project "X")
  rm -f "$proj/.tlk/autoresearch/program.md"
  out=$(_ratchet "$proj" start) || rc=$?
  assert_eq 2 "$rc"
  assert_contains "$out" "AutoResearch is not set up"
}

run_tests "$@"
