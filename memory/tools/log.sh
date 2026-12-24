#!/usr/bin/env bash
# Append one structured entry to today's L2 daily memory file, then run the
# promotion state machine when the write can change L3/L4.
#
# This is the deterministic seam that closes the "agent forgets to remember"
# gap: agents call this single command instead of hand-writing YAML. A
# `--confidence high` entry is promoted to L3 immediately (single-shot
# curation); medium/low entries wait for the 2-strike rule.
#
# WHEN promote.sh RUNS. It is the expensive part — ~40 processes, which is
# 10–25s on Git Bash where every fork can cost up to a second (issue #8) — so
# it runs at most once per $TALAKA_MEMORY_PROMOTE_INTERVAL seconds (default
# 900), whatever the confidence:
#   - a --confidence high entry is curated to L3 right away (the single-shot
#     contract) by `promote.sh --single-shot <today's file>`: step 2a for that one
#     file and nothing else, a handful of processes instead of a full run. Only
#     the L4 index (MEMORY.md) waits for the next full promote.sh run.
#   - a medium/low entry can only be promoted by the 2-strike rule, so a later
#     run loses nothing; tick.sh, the Stop hook and workers' own promote.sh
#     calls pick it up.
#   - --promote forces a run; --no-promote skips promotion entirely (no L3
#     write either).
#   - a full run the interval triggers goes to the background (#76): this
#     command returns once the entry is written (and, for high, curated), and
#     L3/L4 refresh a few seconds later. promote.sh's lock keeps it from
#     overlapping another run. TALAKA_MEMORY_PROMOTE_BG=0 runs it in the
#     foreground, as --promote always does.
#
#   observed → logged (L2, here) → curated (L3, via promote.sh) → …
#
# Usage:
#   memory/tools/log.sh --type pattern "Prefer composition over inheritance."
#   memory/tools/log.sh --type decision --confidence high \
#       --entities "api,auth" --source "feat/login" "Adopt OAuth device flow."
#   echo "long fact on stdin" | memory/tools/log.sh --type tool
#
# Options:
#   --type TYPE         entity_type — one of:
#                       person project file tool library pattern anti-pattern decision
#   --confidence C      high | medium | low   (default: medium)
#                       high → curated straight to L3
#   --entities "a,b"    comma-separated related entities (default: none)
#   --source S          provenance note (default: "log.sh")
#   --supersedes ID     the L3 entry (mem_<id>) this one replaces: promote.sh tags
#                       the old one "[superseded by …]" once this one is in L3
#   --promote           run promote.sh even if it ran recently
#   --no-promote        append only; do not run promote.sh
#   --dry-run           print the entry to stdout; write nothing
#   -h, --help
#
# Override the artefacts directory with $ARTEFACTS_DIR (default: .tlk).
# Run from the project root; from a subfolder, the nearest .tlk/ above is used.

set -euo pipefail

# ${0%/*} rather than $(dirname …): every fork counts on Git Bash (issue #8).
case "$0" in */*) SELF_DIR="${0%/*}" ;; *) SELF_DIR="." ;; esac
# shellcheck source=../../shared/lifecycle/tools/artefacts-dir.sh
source "$SELF_DIR/../../shared/lifecycle/tools/artefacts-dir.sh"
kit_nearest_artefacts "${ARTEFACTS_DIR:-.tlk}"; ARTEFACTS=$REPLY
MEM_DIR="$ARTEFACTS/memory"

TYPE=""
CONFIDENCE="medium"
ENTITIES=""
SOURCE="log.sh"
SUPERSEDES=""
NO_PROMOTE=false
FORCE_PROMOTE=false
DRY_RUN=false
TEXT=""

while [ $# -gt 0 ]; do
  case "$1" in
    --type)        TYPE="$2"; shift 2 ;;
    --confidence)  CONFIDENCE="$2"; shift 2 ;;
    --entities)    ENTITIES="$2"; shift 2 ;;
    --source)      SOURCE="$2"; shift 2 ;;
    --supersedes)  SUPERSEDES="$2"; shift 2 ;;
    --no-promote)  NO_PROMOTE=true; shift ;;
    --promote)     FORCE_PROMOTE=true; shift ;;
    --dry-run)     DRY_RUN=true; shift ;;
    -h|--help)     sed -n '2,47p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    --)            shift; break ;;
    -*)            echo "Unknown option: $1" >&2; exit 2 ;;
    *)             TEXT="${TEXT:+$TEXT }$1"; shift ;;
  esac
done
# Any remaining args after `--`
[ $# -gt 0 ] && TEXT="${TEXT:+$TEXT }$*"

# Text may also arrive on stdin (when not a TTY and no positional text given).
if [ -z "$TEXT" ] && [ ! -t 0 ]; then
  TEXT="$(cat)"
fi

# --- Validation -----------------------------------------------------------
case "$TYPE" in
  person|project|file|tool|library|pattern|anti-pattern|decision) ;;
  "") echo "--type is required (person|project|file|tool|library|pattern|anti-pattern|decision)" >&2; exit 2 ;;
  *)  echo "Invalid --type '$TYPE'. Allowed: person project file tool library pattern anti-pattern decision" >&2; exit 2 ;;
esac
case "$CONFIDENCE" in
  high|medium|low) ;;
  *) echo "Invalid --confidence '$CONFIDENCE'. Allowed: high medium low" >&2; exit 2 ;;
esac
if [ -n "$SUPERSEDES" ]; then
  [[ $SUPERSEDES =~ ^mem_[0-9a-f]+$ ]] || { echo "Invalid --supersedes '$SUPERSEDES'. Expected an L3 id: mem_<hex>" >&2; exit 2; }
  # promote.sh resolves ids inside one L3 file, the one this TYPE goes to.
  case "$TYPE" in
    decision) _l3=decisions.md ;; project) _l3=projects.md ;; tool|library) _l3=system.md ;; *) _l3=preferences.md ;;
  esac
  grep -qsE "^- id:[[:space:]]*${SUPERSEDES}[[:space:]]*\$" "$MEM_DIR/$_l3" \
    || echo "log.sh: warning: no $SUPERSEDES in $MEM_DIR/$_l3 — nothing will be marked superseded. Check the id and --type." >&2
fi
# Trim with parameter expansion — no sed fork.
TEXT="${TEXT#"${TEXT%%[![:space:]]*}"}"
TEXT="${TEXT%"${TEXT##*[![:space:]]}"}"
[ -n "$TEXT" ] || { echo "No text provided (positional arg or stdin)." >&2; exit 2; }

# Normalise --entities "a, b , c" → [a, b, c]
# Sets $ENTITIES_FMT (a global, not $(...), so it forks nothing).
ENTITIES_FMT=""
fmt_entities() {
  local raw="$1" out="" tok
  raw="${raw//,/ }"
  for tok in $raw; do out="${out:+$out, }$tok"; done
  ENTITIES_FMT="[$out]"
}

# Builtin strftime (bash >= 4.2) — no date fork.
printf -v TODAY '%(%Y-%m-%d)T' -1
printf -v NOW '%(%s)T' -1
DAILY="$MEM_DIR/$TODAY.md"

FOLDED=$(fold -s -w 100 <<< "$TEXT")   # here-string, not printf |: one fork fewer

render_entry() {
  local line
  printf -- '\n- id: pending\n'
  printf -- '  decided: %s\n' "$TODAY"
  printf -- '  entity_type: %s\n' "$TYPE"
  fmt_entities "$ENTITIES"
  printf -- '  entities: %s\n' "$ENTITIES_FMT"
  printf -- '  confidence: %s\n' "$CONFIDENCE"
  [ -z "$SUPERSEDES" ] || printf -- '  supersedes: %s\n' "$SUPERSEDES"
  printf -- '  source: %s\n' "$SOURCE"
  printf -- '  text: |\n'
  while IFS= read -r line; do printf '    %s\n' "$line"; done <<< "$FOLDED"
}

if $DRY_RUN; then
  echo "(dry-run) would append to $DAILY:"
  render_entry
  exit 0
fi

mkdir -p "$MEM_DIR"
if [ ! -f "$DAILY" ]; then
  printf '# Daily memory — %s (L2)\n\n_Append-only log. Rolled into L3 by `memory/tools/promote.sh`._\n\n## Observations\n' "$TODAY" > "$DAILY"
fi
render_entry >> "$DAILY"
echo "Logged ($TYPE, $CONFIDENCE) → $DAILY"

# promote.sh stamps the epoch of its last run here.
STAMP="$MEM_DIR/.last-promote"
INTERVAL="${TALAKA_MEMORY_PROMOTE_INTERVAL:-900}"
case "$INTERVAL" in ''|*[!0-9]*) INTERVAL=900 ;; esac

run_promote=false
if $NO_PROMOTE; then
  run_promote=false
elif $FORCE_PROMOTE; then
  run_promote=true
else
  last=0
  [ -f "$STAMP" ] && { read -r last < "$STAMP" || true; }
  case "$last" in ''|*[!0-9]*) last=0 ;; esac
  [ $(( NOW - last )) -ge "$INTERVAL" ] && run_promote=true
fi

if $run_promote && [ -x "$SELF_DIR/promote.sh" ]; then
  if $FORCE_PROMOTE || [ "${TALAKA_MEMORY_PROMOTE_BG:-1}" = 0 ]; then
    ARTEFACTS_DIR="$ARTEFACTS" "$SELF_DIR/promote.sh" >/dev/null 2>&1 || true
    echo "Promotion run complete (L3/L4 refreshed)."
  else
    # The single-shot contract does not wait for the background run.
    if [ "$CONFIDENCE" = "high" ]; then
      ARTEFACTS_DIR="$ARTEFACTS" bash "$SELF_DIR/promote.sh" --single-shot "$DAILY" || true
    fi
    # Claim the interval now, so writes in the next seconds do not start more.
    printf '%s\n' "$NOW" > "$STAMP" 2>/dev/null || true
    # Every stream closed: a harness waiting for the command's output would
    # otherwise wait for promote.sh too.
    ( ARTEFACTS_DIR="$ARTEFACTS" "$SELF_DIR/promote.sh" </dev/null >/dev/null 2>&1 & )
    echo "Promotion started in the background (L3/L4 refresh in a few seconds)."
  fi
elif ! $NO_PROMOTE; then
  # Single-shot contract: a high entry reaches L3 now; promote.sh writes it.
  if [ "$CONFIDENCE" = "high" ] && [ -x "$SELF_DIR/promote.sh" ]; then
    ARTEFACTS_DIR="$ARTEFACTS" bash "$SELF_DIR/promote.sh" --single-shot "$DAILY" || true
  fi
  echo "Promotion deferred (ran <${INTERVAL}s ago; the L4 index refreshes on the next run). Force with --promote."
fi
