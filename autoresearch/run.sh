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

  # Install the metrics toolchain.
  #   record-metrics.sh   writes a row per run
  #   collect-usage.sh    measures that row's tokens from the session transcript
  #   analyze-metrics.sh  reads the rows back so Veles can act on them
  #   pricing.json        turns measured tokens into a measured cost — the kit's
  #                       table: Anthropic's list prices (your own rates go in
  #                       ../prices.json, which the kit never writes)
  #   prices.jq           the one price lookup over both tables
  #   prices.sh           edits prices.json; `missing` lists unpriced models
  #   fetch-pricing.sh    refreshes pricing.json from the published price list
  #   estimate.sh         estimates a feature from the measured cost of similar past ones
  #   model-trial.sh      opt-in model trials: a coin picks the model per feature and worker
  #
  # A copy the project has edited is never overwritten. A copy nobody touched
  # is refreshed: "never overwrite" used to mean a project installed before a
  # tool gained a flag (record-metrics.sh --mark-start, issue #34) kept the old
  # copy forever, while the agent prompts — which ARE refreshed — called the new
  # flag and every metrics row silently came out null.
  #
  # "Untouched" means the copy's content (CRs stripped, as git would store it)
  # is a blob this kit shipped: either the one recorded in .kit-blobs when it
  # was installed, or any earlier version of the template in the kit's history.
  _blob_of() { tr -d '\r' < "$1" | git hash-object --stdin 2>/dev/null || true; }
  _BLOBS_FILE="$TOOLS_DIR/.kit-blobs"
  _KIT_ROOT="$(cd "$PKG_DIR/.." && pwd)"
  _shipped_blob() {  # _shipped_blob <tool> <blob> — did the kit ever ship it?
    local t="$1" b="$2"
    [ -n "$b" ] || return 1
    [ -f "$_BLOBS_FILE" ] && grep -qx "$b $t" "$_BLOBS_FILE" && return 0
    grep -qx -- "$b" < <(git -C "$_KIT_ROOT" log --format= --raw --no-abbrev \
        -- "templates/autoresearch/tools/$t" 2>/dev/null | awk '{print $3; print $4}')
  }
  _record_blob() {   # _record_blob <tool> <blob>
    local t="$1" b="$2" tmp
    [ -n "$b" ] || return 0
    tmp="$_BLOBS_FILE.tmp.$$"
    { [ -f "$_BLOBS_FILE" ] && grep -v " $t\$" "$_BLOBS_FILE" || true; echo "$b $t"; } > "$tmp"
    mv "$tmp" "$_BLOBS_FILE"
  }
  # pricing.json is the kit's own table (#118): a hand-edited copy is not kept
  # forever, or the kit's new models never reach the project. Migration 002 has
  # already moved hand-made rates into prices.json; the old copy is kept as
  # pricing.json.bak. A copy fetch-pricing.sh wrote after this seed was cut is
  # newer than the seed and is kept.
  _json_date() { sed -n 's/^ *"'"$1"'": *"\([0-9-]\{10\}\).*/\1/p' "$2" | head -n 1; }
  for _t in record-metrics.sh collect-usage.sh analyze-metrics.sh fetch-pricing.sh estimate.sh model-trial.sh prices.sh prices.jq pricing.json; do
    _src="$TEMPLATES_DIR/tools/$_t"
    _dest="$TOOLS_DIR/$_t"
    _new_blob=$(_blob_of "$_src")
    if [ ! -f "$_dest" ]; then
      cp "$_src" "$_dest"
      case "$_t" in *.sh) chmod +x "$_dest" ;; esac
      _record_blob "$_t" "$_new_blob"
      echo "  Installed: $_dest"
      continue
    fi
    _cur_blob=$(_blob_of "$_dest")
    if [ -n "$_cur_blob" ] && [ "$_cur_blob" = "$_new_blob" ]; then
      _record_blob "$_t" "$_new_blob"
      echo "  Up to date: $_dest"
    elif _shipped_blob "$_t" "$_cur_blob"; then
      cp "$_src" "$_dest"
      case "$_t" in *.sh) chmod +x "$_dest" ;; esac
      _record_blob "$_t" "$_new_blob"
      echo "  Updated (unmodified copy of an older kit version): $_dest"
    elif [ "$_t" = pricing.json ]; then
      _fetched=$(_json_date _fetched "$_dest"); _seeded=$(_json_date _seeded "$_src")
      if [ -n "$_fetched" ] && { [ -z "$_seeded" ] || [[ ! "$_fetched" < "$_seeded" ]]; }; then
        echo "  Kept existing (fetched $_fetched, newer than the kit's seed): $_dest"
      elif [ -e "$_dest.bak" ]; then
        echo "  Kept existing (locally modified; $_dest.bak already exists): $_dest" >&2
        echo "           Put your own rates in $ARTEFACTS/autoresearch/prices.json (prices.sh set …)," >&2
        echo "           then delete $_dest and re-run, so the kit's new models reach this project." >&2
      else
        mv "$_dest" "$_dest.bak"
        cp "$_src" "$_dest"
        _record_blob "$_t" "$_new_blob"
        echo "  Refreshed (the kit's table; your edited copy is $_dest.bak): $_dest"
        echo "           Your own rates belong in $ARTEFACTS/autoresearch/prices.json — see prices.sh."
      fi
    else
      echo "  Kept existing (locally modified): $_dest"
    fi
  done

  # Agent prompts now mark their start with `record-metrics.sh --mark-start`
  # (a file, not a shell variable — issues #9, #10). A copy from before that
  # rejects the flag, and every row silently loses its measured tokens.
  if [ -f "$TOOLS_DIR/record-metrics.sh" ] \
     && ! grep -q -- '--mark-start' "$TOOLS_DIR/record-metrics.sh"; then
    echo "  WARNING: $TOOLS_DIR/record-metrics.sh predates --mark-start, which agent prompts now call." >&2
    echo "           Rows will record tokens as null until it is refreshed. Merge your edits into" >&2
    echo "           $TEMPLATES_DIR/tools/record-metrics.sh, or delete the copy and re-run --init." >&2
  fi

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
  echo "$out" | grep -v '^\s*\[' | grep -E '^\s*(ACCEPT|REJECT)' | sed 's/^/  /' || true
  echo "$out" | grep '^\s*\[' | sed 's/^/  /' || true

  if [[ "$out" =~ (^|$'\n')ACCEPT ]]; then
    accepted=$((accepted+1)); consecutive_rejects=0
  elif [[ "$out" =~ (^|$'\n')REJECT ]]; then
    rejected=$((rejected+1)); consecutive_rejects=$((consecutive_rejects+1))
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
echo "Done. Accepted: $accepted. Rejected: $rejected. Aborted: $aborted. Logs: $RUNS_DIR/"
