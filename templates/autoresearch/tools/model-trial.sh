#!/usr/bin/env bash
# Opt-in model trials on real features: a fair comparison between two models.
#
# Installed from talaka/templates/autoresearch/tools/ by run.sh --init. Edit
# this copy freely — run.sh --init refreshes it only while it is an unmodified
# copy of what the kit shipped.
#
# Why: comparing what models cost on the work they happened to get is biased —
# whoever picked the model picked it for the work, so a model given the hard
# features looks expensive. The only clean answer is to let chance decide. With
# `Model trials` set in .tlk/PROJECT.md, the coordinator asks this script before
# it invokes a listed worker on a feature; the script flips a weighted coin ONCE
# per feature and worker, and the answer sticks for every run of that worker on
# that feature:
#
#   trial    the worker runs on the trial model; this prints `model=<model>`
#   control  the worker runs on its own front-matter model; this prints nothing
#
# The roll is saved in <feature>/trials.json. record-metrics.sh tags the rows
# (variant `model:<model>` or `trial-control`), estimate.sh --close carries the
# arm into runs/estimates.jsonl, and analyze-metrics.sh --by-model compares the
# two arms. Fix loops count: a cheaper model that needs more rounds through
# Bagnik shows up as more cost, not less.
#
# Setting (.tlk/PROJECT.md):
#   - **Model trials:** `cmok=sonnet rate=10`
# One or more `<worker>=<model>` pairs (the model as the agent invocation takes
# it: sonnet, opus, haiku, or a full id) and `rate=<percent>` of features that
# get the trial model (default 10). Unset or placeholder: no trials, ever.
# Bagnik (the quality gate) and Zlydni (commits) are never trial targets.
#
# Usage (from the project root):
#   model-trial.sh <feature> --agent NAME [--json]
#
# Exit codes: 0 always for a valid call (nothing printed means "run as usual");
#             2 bad arguments.

set -euo pipefail

PROJECT_ROOT="$(pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-$PROJECT_ROOT/.tlk}"
FEATURE=""
AGENT=""
JSON=false

while [ $# -gt 0 ]; do
  case "$1" in
    --agent) AGENT="${2:-}"; shift 2 ;;
    --json)  JSON=true; shift ;;
    -h|--help) sed -n '2,35p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "model-trial: unknown arg: $1" >&2; exit 2 ;;
    *)  FEATURE="$1"; shift ;;
  esac
done
[ -n "$FEATURE" ] && [ -n "$AGENT" ] || { echo "model-trial: usage: model-trial.sh <feature> --agent NAME" >&2; exit 2; }
case "$AGENT" in *[!A-Za-z0-9_.-]*) echo "model-trial: bad --agent '$AGENT'" >&2; exit 2 ;; esac
dir="$FEATURE"
if [ ! -d "$dir" ]; then
  for c in "$ARTEFACTS/features/$FEATURE" "$ARTEFACTS/side-tasks/$FEATURE"; do
    [ -d "$c" ] && { dir="$c"; break; }
  done
fi
[ -d "$dir" ] || { echo "model-trial: '$FEATURE' is not a feature folder" >&2; exit 2; }
dir=${dir%/}

say() {  # say ARM MODEL — print the answer
  if $JSON; then
    printf '{"agent":"%s","arm":%s,"model":%s}\n' "$AGENT" \
      "$([ -n "$1" ] && printf '"%s"' "$1" || echo null)" "$([ -n "$2" ] && printf '"%s"' "$2" || echo null)"
  elif [ "$1" = trial ]; then
    echo "model=$2"
  fi
}

# --- The setting -----------------------------------------------------------------
model=""; rate=10
if [ -f "$ARTEFACTS/PROJECT.md" ]; then
  line=$(grep -E '^[[:space:]]*-[[:space:]]+\*\*Model trials:\*\*' "$ARTEFACTS/PROJECT.md" 2>/dev/null | head -n1 || true)
  spec=${line#*\`}; spec=${spec%%\`*}
  case "$spec" in '<'*|"$line") spec="" ;; esac
  for kv in $spec; do
    case "$kv" in
      rate=*) v=${kv#rate=}; [[ $v =~ ^[0-9]+$ ]] && [ "$v" -le 100 ] && rate=$v ;;
      "$AGENT"=*) model=${kv#*=} ;;
    esac
  done
fi
case "$AGENT" in
  bagnik|zlydni)
    [ -z "$model" ] || echo "model-trial: $AGENT is never a trial target (the quality gate and commits are not experiments) — ignoring." >&2
    model="" ;;
esac
case "$model" in *[!A-Za-z0-9_.:@/-]*) echo "model-trial: model '$model' is not a model name — ignoring." >&2; model="" ;; esac
if [ -z "$model" ]; then say "" ""; exit 0; fi

# --- Sticky per feature and worker ---------------------------------------------------
file="$dir/trials.json"
if [ -f "$file" ]; then
  prev=$(grep -E "\"$AGENT\":" "$file" 2>/dev/null | head -n1 || true)
  if [ -n "$prev" ]; then
    arm=$(printf '%s' "$prev" | sed -n 's/.*"arm":"\([a-z]*\)".*/\1/p')
    pm=$(printf '%s' "$prev" | sed -n 's/.*"model":"\([^"]*\)".*/\1/p')
    say "$arm" "$pm"; exit 0
  fi
fi

roll="${TLK_TRIAL_ROLL:-$(( RANDOM % 100 ))}"   # TLK_TRIAL_ROLL: tests only
if [ "$roll" -lt "$rate" ]; then arm=trial; else arm=control; fi
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
entry=$(printf '  "%s": {"arm":"%s","model":"%s","rate":%s,"rolled_at":"%s"}' "$AGENT" "$arm" "$model" "$rate" "$now")

# One entry per line, so the sticky read above needs no JSON parser.
if [ -f "$file" ] && grep -q '"arm"' "$file"; then
  body=$(grep -E '^[[:space:]]*"[A-Za-z0-9_.-]+": \{' "$file" | sed 's/,[[:space:]]*$//; s/$/,/')
  { echo "{"; printf '%s\n%s\n' "$body" "$entry"; echo "}"; } > "$file.tmp.$$"
else
  { echo "{"; printf '%s\n' "$entry"; echo "}"; } > "$file.tmp.$$"
fi
mv -f "$file.tmp.$$" "$file"
say "$arm" "$model"
