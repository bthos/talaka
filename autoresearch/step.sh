#!/usr/bin/env bash
# autoresearch/step.sh — the agent driver of the prompt ratchet (`tlk ratchet`).
#
# run.sh drives rounds of mutate → ratchet by calling a model CLI (claude -p,
# or the PROJECT.md commands). This drives the same rounds through the agent in
# the user's session — any harness: Claude Code, omp, … Every model call
# (mutator, generator, judge) becomes a task file that the agent hands to a
# FRESH subagent, so the call keeps the isolation the scores rely on: the
# generator sees only its variant, the judge only one criterion and one output,
# and no task says which variant it belongs to. The scripts still do all the
# rest — eval set, caching, invariants, the composite, accept or revert.
#
# Usage (from anywhere in the project; `tlk ratchet …` = `kit.sh ratchet …`):
#   step.sh start [--rounds=N] [--target=PATH]   begin a run (default 1 round)
#   step.sh [step]           advance as far as possible; print the tasks to run
#   step.sh status [--done]  where the run is; --done: exit 0 once it has ended
#   step.sh disputes …       rounds the two judges disagree about (disputes.sh)
#   step.sh stop             end the run now (the live prompt is the baseline)
#
# Each `step` replays the round from what is on disk: answers found are used,
# missing ones are queued, and it stops at the first point that needs the
# agent. A round takes about three steps: the mutation, the generations, the
# verdicts. To run it unattended, give the step to a loop — `start` prints how
# for Claude Code (/loop with an interval) and omp (/loop with a count and
# --until). Stops early, like run.sh, after three rejected or aborted rounds
# in a row.
#
# State: $ARTEFACTS/autoresearch/agent/state; queue: …/agent/tasks/ and
# …/agent/answers/ (agent-call.sh). Exit: 0 · 2 usage / not set up · 3 broken.

set -euo pipefail

PKG_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../shared/lifecycle/tools/lib.sh
source "$PKG_DIR/../shared/lifecycle/tools/lib.sh"
cd "$PROJECT_ROOT"

export ARTEFACTS_DIR="$ARTEFACTS"     # absolute, for every tool below
PROGRAM="$ARTEFACTS/autoresearch/program.md"
EVAL_DIR="$ARTEFACTS/autoresearch/eval-set"
VARIANTS_DIR="$ARTEFACTS/autoresearch/variants"
QUEUE="$ARTEFACTS/autoresearch/agent"
STATE="$QUEUE/state"
KITCMD="$SUBMODULE_DIR/kit.sh"

cmd="step"
if [ "${1:-}" = disputes ]; then shift; exec bash "$PKG_DIR/tools/disputes.sh" "$@"; fi
case "${1:-}" in start|step|status|stop) cmd="$1"; shift ;; -h|--help) sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
ROUNDS=1 TARGET_ARG="" WANT_DONE=false
for a in "$@"; do
  case "$a" in
    --rounds=*) ROUNDS="${a#--rounds=}" ;;
    --target=*) TARGET_ARG="${a#--target=}" ;;
    --done)     WANT_DONE=true ;;
    *) echo "step.sh: unknown argument: $a (try --help)" >&2; exit 2 ;;
  esac
done
[[ $ROUNDS =~ ^[1-9][0-9]*$ ]] || { echo "step.sh: --rounds takes a positive integer" >&2; exit 2; }

# ---------------------------------------------------------------------------
# State: key=value lines. finished="" while a run is going.
# ---------------------------------------------------------------------------
S_rounds=0 S_completed=0 S_accepted=0 S_rejected=0 S_aborted=0 S_disputed=0 S_streak=0
S_target="" S_round_id="" S_finished="" S_fixed_target=""
state_load() {
  [ -f "$STATE" ] || return 1
  local k v
  while IFS='=' read -r k v || [ -n "$k" ]; do
    case "$k" in
      rounds|completed|accepted|rejected|aborted|disputed|streak|target|round_id|finished|fixed_target) printf -v "S_$k" '%s' "$v" ;;
    esac
  done < "$STATE"
}
state_save() {
  mkdir -p "$QUEUE"
  { local k
    for k in rounds completed accepted rejected aborted disputed streak target round_id finished fixed_target; do
      local n="S_$k"; printf '%s=%s\n' "$k" "${!n}"
    done
  } > "$STATE.tmp.$$" && mv -f "$STATE.tmp.$$" "$STATE"
}

clear_queue() { rm -rf "$QUEUE/tasks" "$QUEUE/answers"; }

# Tasks queued and not answered yet, one path per line (relative to the root).
pending_tasks() {
  local t k
  [ -d "$QUEUE/tasks" ] || return 0
  for t in "$QUEUE/tasks/"*.md; do
    [ -f "$t" ] || continue
    k=$(basename "$t" .md)
    [ -s "$QUEUE/answers/$k" ] || printf '%s\n' "${t#"$PROJECT_ROOT"/}"
  done
}

candidates() {
  if [ -n "$S_fixed_target" ]; then printf '%s\n' "$S_fixed_target"; return; fi
  find .claude/agents -maxdepth 1 -name '*.md' 2>/dev/null
  find .claude/skills -mindepth 2 -maxdepth 2 -name 'SKILL.md' 2>/dev/null
}

loop_hint() {
  local n=$(( S_rounds * 4 + 2 ))
  printf '  To keep it going on its own, hand the step to a loop:\n'
  printf '    Claude Code:  /loop 15m Run `%s ratchet step` and do what it prints. Stop the loop when it says the ratchet is finished.\n' "$KITCMD"
  printf "    omp:          /loop %s --until '%s ratchet status --done' Run \`%s ratchet step\` and do what it prints.\n" "$n" "$KITCMD" "$KITCMD"
  printf '                  (with loop.mode set to reset, each iteration starts from a fresh session)\n'
}

summary() {
  printf '  Ratchet: round %s of %s done — accepted %s, rejected %s, aborted %s.' \
    "$S_completed" "$S_rounds" "$S_accepted" "$S_rejected" "$S_aborted"
  [ "${S_disputed:-0}" -eq 0 ] || printf ' Disputed %s: %s ratchet disputes.' "$S_disputed" "$KITCMD"
  if [ -n "$S_finished" ]; then printf ' Finished: %s.\n' "$S_finished"
  elif [ -n "$S_target" ]; then printf ' Now: round %s on %s.\n' "$(( S_completed + 1 ))" "$S_target"
  else printf '\n'; fi
}

finish_round() {   # finish_round accepted|rejected|disputed|aborted
  case "$1" in
    accepted) S_accepted=$((S_accepted + 1)); S_streak=0 ;;
    rejected) S_rejected=$((S_rejected + 1)); S_streak=$((S_streak + 1)) ;;
    disputed) S_disputed=$((${S_disputed:-0} + 1)); S_streak=$((S_streak + 1)) ;;
    aborted)  S_aborted=$((S_aborted + 1));   S_streak=$((S_streak + 1)) ;;
  esac
  S_completed=$((S_completed + 1)); S_target=""; S_round_id=""
  clear_queue
  if [ "$S_completed" -ge "$S_rounds" ]; then S_finished="all $S_rounds round(s) run"
  elif [ "$S_streak" -ge 3 ]; then S_finished="three rounds in a row without an accepted mutation — stopping early"; fi
  state_save
}

print_tasks() {
  local -a tasks=()
  local t m g j
  while IFS= read -r t; do [ -n "$t" ] && tasks+=("$t"); done < <(pending_tasks)
  m=0 g=0 j=0
  for t in "${tasks[@]}"; do
    case "${t##*/}" in mutator-*) m=$((m+1)) ;; generator-*) g=$((g+1)) ;; judge-*) j=$((j+1)) ;; esac
  done
  summary
  printf "\n${BOLD}  [AGENT ACTION REQUIRED]${RESET} %s ratchet task(s) wait for a subagent each" "${#tasks[@]}"
  printf ' (mutator %s, generator %s, judge %s).\n' "$m" "$g" "$j"
  printf "  An agent ran this? Do it now. Ran it yourself? Paste the text between the\n"
  printf "  scissor lines into your coding agent's chat.\n\n"
  printf -- '-------- 8< --------\n'
  cat <<EOF
Run the kit's prompt-ratchet tasks (project root: $PROJECT_ROOT). Each task file below
is one model call the kit needs answered:

- One FRESH subagent per task file, with no context from this conversation. Tell it
  only: "Read <task file> and do exactly what it says." Run them in parallel when your
  harness can. The file names the role, the model to use and the answer file to write.
- Do not open the task files or the answers yourself, and do not score, compare or edit
  anything: the kit keeps the tasks blind (none says which variant it belongs to) and
  scores the round itself.
- omp: judge tasks go to the \`judge\` model role, as their file says.
- When every subagent has written its answer file, run:  $KITCMD ratchet step
  and do what it prints next.

Task files:
EOF
  local i=0
  for t in "${tasks[@]}"; do
    i=$((i + 1))
    if [ "$i" -le 40 ]; then printf -- '- %s\n' "$t"; fi
  done
  [ "${#tasks[@]}" -le 40 ] || printf -- '- … and %s more in %s/ (each *.md without a matching file in answers/)\n' \
    "$(( ${#tasks[@]} - 40 ))" "${QUEUE#"$PROJECT_ROOT"/}/tasks"
  printf -- '-------- 8< --------\n\n'
}

# ---------------------------------------------------------------------------
# step: advance until the agent is needed or the run ends.
# ---------------------------------------------------------------------------
run_step() {
  local rc out prop
  while :; do
    if [ -n "$S_finished" ]; then summary; echo "  The ratchet is finished. Stop the loop, if one runs."; return 0; fi
    if [ -n "$(pending_tasks)" ]; then print_tasks; return 0; fi

    if [ -z "$S_round_id" ]; then
      local -a cands=()
      while IFS= read -r t; do [ -n "$t" ] && cands+=("$t"); done < <(candidates)
      if [ ${#cands[@]} -eq 0 ]; then
        S_finished="no installed agent or skill to mutate"; state_save; continue
      fi
      "$PKG_DIR/tools/build-eval-set.sh" >/dev/null 2>&1 || true
      if ! compgen -G "$EVAL_DIR/*.md" >/dev/null; then
        S_finished="the eval set is empty — archive a feature first"; state_save; continue
      fi
      S_target="${cands[$(( RANDOM % ${#cands[@]} ))]}"
      S_round_id="agent-$(date -u +%Y%m%dT%H%M%SZ)-$RANDOM"
      clear_queue
      state_save
      echo "  ── Round $(( S_completed + 1 ))/$S_rounds — target: $S_target"
    fi

    prop="$VARIANTS_DIR/$S_round_id/proposal/${S_target#./}"
    if [ ! -f "$prop" ]; then
      rc=0
      out=$(TLK_AGENT_DRIVER=1 "$PKG_DIR/tools/mutate-agent.sh" --target "$S_target" \
              --round-id "$S_round_id" --reason "round $(( S_completed + 1 ))" 2>&1) || rc=$?
      if [ "$rc" -eq 75 ]; then
        [ -n "$(pending_tasks)" ] || { echo "step.sh: mutation reported queued, but no task is waiting" >&2; return 3; }
        continue
      fi
      if [ "$rc" -ne 0 ]; then
        echo "  mutation failed (exit $rc) — round aborted:"
        printf '%s\n' "$out" | tail -n 5 | sed 's/^/    /'
        finish_round aborted; continue
      fi
    fi

    rc=0
    out=$(TLK_AGENT_DRIVER=1 "$PKG_DIR/tools/ratchet.sh" --round-id "$S_round_id" --target "$S_target" 2>&1) || rc=$?
    if [ "$rc" -eq 75 ]; then
      [ -n "$(pending_tasks)" ] || { echo "step.sh: scoring reported queued, but no task is waiting" >&2; printf '%s\n' "$out" >&2; return 3; }
      continue
    fi
    if [[ "$out" =~ (^|$'\n')ACCEPT ]]; then
      printf '%s\n' "$out" | grep -E '^ACCEPT' | sed 's/^/  /'
      finish_round accepted
    elif [[ "$out" =~ (^|$'\n')REJECT ]]; then
      printf '%s\n' "$out" | grep -E '^REJECT' | sed 's/^/  /'
      finish_round rejected
    elif [[ "$out" =~ (^|$'\n')DISPUTE ]]; then
      printf '%s\n' "$out" | grep -E '^DISPUTE' | sed 's/^/  /'
      finish_round disputed
    else
      echo "  scoring aborted (ratchet.sh exit $rc) — no verdict recorded:"
      printf '%s\n' "$out" | grep -v '^\s*\[' | tail -n 5 | sed 's/^/    /'
      finish_round aborted
    fi
  done
}

# ---------------------------------------------------------------------------
[ -f "$PROGRAM" ] || {
  echo "AutoResearch is not set up here — run: $SUBMODULE_DIR/autoresearch/run.sh --init" >&2
  echo "(or $SUBMODULE_DIR/shared/lifecycle/tools/init.sh --with-autoresearch)" >&2
  exit 2
}

case "$cmd" in
  start)
    if state_load && [ -z "$S_finished" ]; then
      summary
      echo "  A ratchet run is still going. Go on with: $KITCMD ratchet step — or end it: $KITCMD ratchet stop" >&2
      exit 2
    fi
    if [ -n "$TARGET_ARG" ] && [ ! -f "$TARGET_ARG" ]; then
      echo "step.sh: --target $TARGET_ARG: no such file" >&2; exit 2
    fi
    S_rounds=$ROUNDS S_completed=0 S_accepted=0 S_rejected=0 S_aborted=0 S_disputed=0 S_streak=0
    S_target="" S_round_id="" S_finished="" S_fixed_target="$TARGET_ARG"
    clear_queue; state_save
    echo "  Ratchet run started: $ROUNDS round(s)${TARGET_ARG:+ on $TARGET_ARG}."
    loop_hint; echo
    run_step
    ;;
  step)
    state_load || { echo "  No ratchet run. Start one: $KITCMD ratchet start --rounds=N"; exit 0; }
    run_step
    ;;
  status)
    if ! state_load; then
      echo "  No ratchet run. Start one: $KITCMD ratchet start --rounds=N"
      exit 0
    fi
    summary
    n=$(pending_tasks | grep -c . || true)
    [ -n "$S_finished" ] || echo "  Tasks waiting for a subagent: $n. Go on with: $KITCMD ratchet step"
    if $WANT_DONE; then [ -n "$S_finished" ] && exit 0; exit 1; fi
    ;;
  stop)
    if ! state_load || [ -n "$S_finished" ]; then echo "  No ratchet run is going."; exit 0; fi
    S_finished="stopped by the user"; S_target=""; S_round_id=""
    clear_queue; state_save
    summary
    ;;
esac
