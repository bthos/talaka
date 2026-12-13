#!/usr/bin/env bash
# agent-call.sh ROLE — the agent driver's stand-in for an LLM command line.
#
# The ratchet's mutator, generator and judge each pipe a prompt into a command
# (`claude -p …`, or what PROJECT.md names). Under the agent driver
# (autoresearch/step.sh, `tlk ratchet`) that command is this script. It runs no
# model: the agent in the user's session runs each call as a fresh subagent.
#
#   answer on disk → print it, exit 0. The pipeline goes on as if a CLI answered.
#   no answer yet  → write a task file for the agent, exit 75 ("pending"). The
#                    pipeline queues every call it can, then stops; the agent
#                    runs the tasks and calls `tlk ratchet step` again.
#
# A call is keyed on ROLE + the prompt + TLK_CALL_SALT (judge.sh sets the sample
# number there: the same prompt asked three times is three calls). Prompts are
# deterministic, so the step after the agent answered finds every answer.
#
# Task file:   $ARTEFACTS/autoresearch/agent/tasks/<key>.md
# Answer file: $ARTEFACTS/autoresearch/agent/answers/<key>   (the subagent writes it)
#
# A task names no variant: nothing in it says baseline or proposal, so neither
# the subagent nor the agent handing it out can tell which side it scores.
# The variant's model (TLK_GEN_MODEL, generator only) is passed on as a hint.
#
# Exit codes: 0 answered · 2 usage · 75 pending (task written)

set -euo pipefail

role="${1:-}"
case "$role" in
  mutator|generator|judge) ;;
  *) echo "agent-call.sh: ROLE must be mutator, generator or judge (got: ${role:-none})" >&2; exit 2 ;;
esac

PKG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../../shared/lifecycle/tools/lib.sh
source "$PKG_DIR/../shared/lifecycle/tools/lib.sh"

PROJECT_ROOT_HERE="$(pwd)"
ART="${ARTEFACTS_DIR:-$PROJECT_ROOT_HERE/.tlk}"
case "$ART" in /*|?:*) ;; *) ART="$PROJECT_ROOT_HERE/$ART" ;; esac
QUEUE="$ART/autoresearch/agent"

prompt=$(cat)
key=$(kit_sha256_string "role=$role"$'\n'"salt=${TLK_CALL_SALT:-}"$'\n'"$prompt") \
  || { echo "agent-call.sh: could not hash the prompt" >&2; exit 2; }
key="${role}-${key:0:24}"

answer="$QUEUE/answers/$key"
if [ -s "$answer" ]; then
  cat "$answer"
  exit 0
fi

task="$QUEUE/tasks/$key.md"
mkdir -p "$QUEUE/tasks" "$QUEUE/answers"
[ -f "$task" ] && exit 75

rel_answer="${answer#"$PROJECT_ROOT_HERE"/}"
role_text=$(<"$PKG_DIR/roles/$role.md")
model_hint="your harness's default"
case "$role" in
  generator) [ -n "${TLK_GEN_MODEL:-}" ] && model_hint="$TLK_GEN_MODEL (the variant's front-matter)" ;;
  judge)     model_hint="a small, fast model — under omp, the \`judge\` model role" ;;
esac

{
  printf '# Ratchet task — role: %s\n\n' "$role"
  printf -- '- **Answer file:** `%s`\n' "$rel_answer"
  printf -- '- **Model:** %s\n\n' "$model_hint"
  printf '%s\n\n' "$role_text"
  printf '## Prompt\n\n'
  printf '%s\n' "$prompt"
} > "$task.tmp.$$" && mv -f "$task.tmp.$$" "$task"

exit 75
