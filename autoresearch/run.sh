#!/usr/bin/env bash
# Drives N rounds of (mutate → ratchet) over installed agent/skill files.
#
# Usage:
#   talaka/autoresearch/run.sh --rounds=3
#   talaka/autoresearch/run.sh --init                 # install templates + build eval-set
#   talaka/autoresearch/run.sh --rounds=2 --target .claude/agents/cmok.md
#
# Run from project root.
#
# Environment:
#   ARTEFACTS_DIR  Path to the project artefacts folder (default: .tlk)

set -euo pipefail

# Enable verbose tracing if VERBOSE=1 or DEBUG=1
if [ "${VERBOSE:-}" = "1" ] || [ "${DEBUG:-}" = "1" ]; then
  export PS4='+ $(date -u "+%Y-%m-%dT%H:%M:%SZ")\040 '
  set -x
fi

# If LOG_FILE set, redirect stdout+stderr to the file (append)
if [ -n "${LOG_FILE:-}" ]; then
  mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true
  touch "$LOG_FILE" 2>/dev/null || true
  exec 1> >(tee -a "$LOG_FILE") 2> >(tee -a "$LOG_FILE" >&2)
fi

PKG_DIR="$(cd "$(dirname "$0")" && pwd)"
TEMPLATES_DIR="$(cd "$PKG_DIR/../templates/autoresearch" && pwd)"
PROJECT_ROOT="$(pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-$PROJECT_ROOT/.tlk}"

EVAL_DIR="$ARTEFACTS/autoresearch/eval-set"
RUNS_DIR="$ARTEFACTS/autoresearch/runs"
VARIANTS_DIR="$ARTEFACTS/autoresearch/variants"
PROGRAM="$ARTEFACTS/autoresearch/program.md"
TOOLS_DIR="$ARTEFACTS/autoresearch/tools"

ROUNDS=1
TARGET=""
INIT=false

for arg in "$@"; do
  case "$arg" in
    --verbose) VERBOSE=1; shift ;;
    --log-file=*) LOG_FILE="${arg#--log-file=}"; shift ;;
    --log-file) LOG_FILE="${1:-}"; shift 2 ;;
    --rounds=*) ROUNDS="${arg#--rounds=}" ;;
    --target=*) TARGET="${arg#--target=}" ;;
    --target)   shift; TARGET="${1:-}";;
    --init)     INIT=true ;;
    -h|--help)  sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  esac
done

mkdir -p "$EVAL_DIR" "$RUNS_DIR" "$VARIANTS_DIR" "$TOOLS_DIR"

# Default log file: .tlk/autoresearch/runs/YYYYMMDD-HH.log
if [ -z "${LOG_FILE:-}" ]; then
  LOG_FILE="$RUNS_DIR/$(date -u +%Y%m%d-%H).log"
fi
mkdir -p "$(dirname "$LOG_FILE")"
exec 1> >(tee -a "$LOG_FILE") 2> >(tee -a "$LOG_FILE" >&2)
echo "── run.sh started $(date -u +%Y-%m-%dT%H:%M:%SZ)  rounds=$ROUNDS  log=$LOG_FILE"

if $INIT; then
  echo "Initialising autoresearch loop…"

  # Install program.md template (never overwrite if project has already edited it)
  if [ ! -f "$PROGRAM" ]; then
    cp "$TEMPLATES_DIR/program.md" "$PROGRAM"
    echo "  Installed: $PROGRAM"
  else
    echo "  Kept existing: $PROGRAM"
  fi

  # The metrics toolchain (record-metrics.sh, estimate.sh, …). init.sh installs
  # it without AutoResearch too; AutoResearch cannot work without it.
  ARTEFACTS_DIR="$ARTEFACTS" bash "$PKG_DIR/install-tools.sh"

  ARTEFACTS_DIR="$ARTEFACTS" "$PKG_DIR/tools/build-eval-set.sh"
  echo "OK. Eval entries:"
  ls -1 "$EVAL_DIR" 2>/dev/null || echo "  (none yet — archive a feature first)"
  exit 0
fi

# Guard: program.md must exist (run --init first)
if [ ! -f "$PROGRAM" ]; then
  echo "autoresearch not initialised — run: bash talaka/autoresearch/run.sh --init" >&2
  exit 1
fi

# Build any new eval-set entries from archive (idempotent, never edits existing)
ARTEFACTS_DIR="$ARTEFACTS" "$PKG_DIR/tools/build-eval-set.sh" >/dev/null

# Default candidate set: all installed kit agents/skills
candidates=()
if [ -n "$TARGET" ]; then
  candidates=( "$TARGET" )
else
  if [ -d .claude/agents ]; then
    while IFS= read -r f; do candidates+=( "$f" ); done < <(find .claude/agents -maxdepth 1 -name '*.md' 2>/dev/null)
  fi
  if [ -d .claude/skills ]; then
    while IFS= read -r f; do candidates+=( "$f" ); done < <(find .claude/skills -mindepth 2 -maxdepth 2 -name 'SKILL.md' 2>/dev/null)
  fi
fi

if [ ${#candidates[@]} -eq 0 ]; then
  echo "No installed agent/skill files found — run bash talaka/shared/lifecycle/tools/init.sh first." >&2
  exit 1
fi

shopt -s nullglob
eval_pairs=( "$EVAL_DIR"/*.md )
shopt -u nullglob
if [ ${#eval_pairs[@]} -eq 0 ]; then
  echo "Eval-set is empty (no archived features yet). Veles needs evidence to ratchet."
  echo "Archive at least one feature, then re-run."
  exit 0
fi

consecutive_rejects=0
accepted=0
rejected=0
aborted=0
disputed=0

for ((round=1; round <= ROUNDS; round++)); do
  idx=$(( RANDOM % ${#candidates[@]} ))
  target="${candidates[$idx]}"
  echo
  echo "── Round $round/$ROUNDS — target: $target"

  set +e
  round_id=$(ARTEFACTS_DIR="$ARTEFACTS" "$PKG_DIR/tools/mutate-agent.sh" --target "$target" --reason "round $round" 2>&1)
  rc=$?
  set -e
  if [ $rc -ne 0 ] || [ -z "$round_id" ]; then
    echo "  mutate failed (rc=$rc) — skipping"
    # round_id holds mutate-agent.sh's stderr here: keep the reason in the log.
    [ -n "$round_id" ] && printf '%s\n' "$round_id" | sed 's/^/    /'
    consecutive_rejects=$((consecutive_rejects+1))
    [ "$consecutive_rejects" -ge 3 ] && { echo "Three consecutive failures — stopping."; break; }
    continue
  fi

  # Show what changed in the proposal vs baseline
  base_file="$VARIANTS_DIR/$round_id/baseline/${target#./}"
  prop_file="$VARIANTS_DIR/$round_id/proposal/${target#./}"
  if [ -f "$base_file" ] && [ -f "$prop_file" ]; then
    echo "  diff (baseline → proposal):"
    diff "$base_file" "$prop_file" | grep '^[<>]' | head -20 | sed 's/^/    /' || true
  fi

  set +e
  out=$(ARTEFACTS_DIR="$ARTEFACTS" "$PKG_DIR/tools/ratchet.sh" --round-id "$round_id" --target "$target" 2>&1)
  rc=$?
  set -e
  # Verdict line first, then the per-entry [0]/[1] lines.
  echo "$out" | grep -v '^\s*\[' | grep -E '^\s*(ACCEPT|REJECT|DISPUTE)' | sed 's/^/  /' || true
  echo "$out" | grep '^\s*\[' | sed 's/^/  /' || true

  if [[ "$out" =~ (^|$'\n')ACCEPT ]]; then
    accepted=$((accepted+1)); consecutive_rejects=0
  elif [[ "$out" =~ (^|$'\n')REJECT ]]; then
    rejected=$((rejected+1)); consecutive_rejects=$((consecutive_rejects+1))
  elif [[ "$out" =~ (^|$'\n')DISPUTE ]]; then
    disputed=$((disputed+1)); consecutive_rejects=$((consecutive_rejects+1))
  else
    # No verdict: ratchet.sh aborted (broken judge/generator, missing variant…)
    # and wrote no row to ratchet.jsonl or rejected.jsonl. Its reason is in the
    # non-[ lines — print them, or the log shows a round that silently vanished.
    aborted=$((aborted+1)); consecutive_rejects=$((consecutive_rejects+1))
    echo "  ABORTED (ratchet.sh rc=$rc) — no verdict recorded:"
    echo "$out" | grep -v '^\s*\[' | sed 's/^/    /' || true
  fi

  if [ "$consecutive_rejects" -ge 3 ]; then
    if [ "$aborted" -ge 3 ] && [ "$accepted" -eq 0 ] && [ "$rejected" -eq 0 ]; then
      echo "Three consecutive aborts — stopping. The pipeline is broken, not the prompts; see the reasons above."
    else
      echo "Three consecutive rejections — stopping (signals diminishing returns)."
    fi
    break
  fi
done

echo
echo "Done. Accepted: $accepted. Rejected: $rejected. Aborted: $aborted. Disputed: $disputed. Logs: $RUNS_DIR/"
[ "$disputed" -eq 0 ] || echo "The two judges disagree on $disputed round(s). Settle them: tlk ratchet disputes"
