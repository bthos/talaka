#!/usr/bin/env bash
# Model ladder: a worker that fails the quality gate comes back on a dearer model.
#
# Installed from talaka/templates/autoresearch/tools/ by run.sh --init. Edit
# this copy freely — run.sh --init refreshes it only while it is an unmodified
# copy of what the kit shipped.
#
# The coordinator asks this script before it invokes a worker on the ladder. The answer comes from the feature's
# handoff-log.md: each Bagnik `fail` that sends the work back to that worker is
# one rung up, never past the top. Nothing is remembered between calls, so
# asking twice gives the same answer.
#
# Setting (.tlk/PROJECT.md):
#   - **Model ladder:** `cmok=haiku>sonnet>opus@sonnet after=1`
#   worker=a>b>c   the rungs, cheapest first (sonnet, opus, haiku, or a full id)
#   @b             where a feature starts (default: the first rung)
#   after=N        Bagnik failures per rung (default 1)
#   off            no ladder
# Unset or placeholder: the default, `cmok=haiku>sonnet>opus@sonnet` — Cmok starts
# on sonnet as always and gets opus after a failure. The default stands aside when
# the installed cmok.md names another model: that was your choice. Bagnik (the quality gate) and Zlydni
# (commits) are never on one. A worker that `Model trials` names is left to the
# trial: climbing would spoil the comparison.
#
# The rung is saved in <feature>/ladder.json, and record-metrics.sh tags the row
# with it (variant `ladder:<rung>/<of>`).
#
# Usage (from the project root):
#   model-ladder.sh <feature> --agent NAME   prints model=<model>, or nothing:
#                                            run the worker as usual
#   model-ladder.sh --suggest[=N]            from the last N archived features per
#                                            worker (default 5): all passed at the
#                                            starting rung → try a lower start; all
#                                            had to climb → a higher one. Prints
#                                            nothing otherwise, and changes nothing.
#
# Exit codes: 0 for a valid call; 2 bad arguments.

set -euo pipefail

ARTEFACTS="${ARTEFACTS_DIR:-$(pwd)/.tlk}"
FEATURE="" AGENT="" SUGGEST=""
while [ $# -gt 0 ]; do
  case "$1" in
    --agent) AGENT="${2:-}"; shift; [ $# -eq 0 ] || shift ;;
    --suggest)   SUGGEST=5; shift ;;
    --suggest=*) SUGGEST="${1#--suggest=}"; shift
                 [[ $SUGGEST =~ ^[1-9][0-9]*$ ]] || { echo "model-ladder: --suggest takes a positive number" >&2; exit 2; } ;;
    -h|--help) sed -n '2,38p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "model-ladder: unknown arg: $1" >&2; exit 2 ;;
    *)  FEATURE="$1"; shift ;;
  esac
done

# setting LABEL → REPLY: the value between backticks, empty when unset or a placeholder.
setting() {
  local line=""
  REPLY=""
  [ ! -f "$ARTEFACTS/PROJECT.md" ] || line=$(grep -E "^[[:space:]]*-[[:space:]]+\*\*$1:\*\*" "$ARTEFACTS/PROJECT.md" | head -n 1 || true)
  case "$line" in *\`*\`*) REPLY=${line#*\`}; REPLY=${REPLY%%\`*} ;; esac
  case "$REPLY" in '<'*) REPLY="" ;; esac
}

DEFAULT_LADDER='cmok=haiku>sonnet>opus@sonnet'
setting "Model ladder"; spec=$REPLY
if [ "$spec" = off ]; then spec=""
elif [ -z "$spec" ]; then
  spec=$DEFAULT_LADDER
  agent_file="$(dirname "$ARTEFACTS")/.claude/agents/cmok.md"
  own=""
  [ ! -f "$agent_file" ] || own=$(sed -n 's/^model:[[:space:]]*\([^[:space:]]*\).*/\1/p' "$agent_file" | head -n 1)
  case "$own" in ''|sonnet) ;; *) spec="" ;; esac
fi
after=1
for kv in $spec; do
  case "$kv" in after=*) v=${kv#after=}; if [[ $v =~ ^[1-9][0-9]*$ ]]; then after=$v; fi ;; esac
done

# ladder_of WORKER → RUNGS (array), START (1-based), LADDER (a>b>c). 1 when it has none.
ladder_of() {
  local kv val="" start_model="" i
  RUNGS=(); START=1; LADDER=""
  for kv in $spec; do case "$kv" in "$1"=*) val=${kv#*=} ;; esac; done
  [ -n "$val" ] || return 1
  case "$1" in bagnik|zlydni)
    echo "model-ladder: $1 is never on a ladder (the quality gate and commits keep their model) — ignoring." >&2; return 1 ;; esac
  case "$val" in *@*) start_model=${val##*@}; val=${val%@*} ;; esac
  case "$val" in
    *[!A-Za-z0-9_.:/\>@-]*|\>*|*\>|*\>\>*) echo "model-ladder: '$val' is not a ladder (a>b>c) — ignoring." >&2; return 1 ;;
  esac
  IFS='>' read -ra RUNGS <<<"$val"
  LADDER=$val
  [ -n "$start_model" ] || return 0
  for i in "${!RUNGS[@]}"; do
    if [ "${RUNGS[i]}" = "$start_model" ]; then START=$((i + 1)); return 0; fi
  done
  echo "model-ladder: the start '$start_model' is not a rung of $val — starting at ${RUNGS[0]}." >&2
}

# --- --suggest ----------------------------------------------------------------
if [ -n "$SUGGEST" ]; then
  shopt -s nullglob
  files=( "$ARTEFACTS"/archive/features/*/ladder.json )   # named by date: newest last
  for kv in $spec; do
    worker=${kv%%=*}
    [ "$worker" != after ] && [ "$worker" != "$kv" ] && ladder_of "$worker" || continue
    n=0 stayed=0
    for (( i = ${#files[@]} - 1; i >= 0 && n < SUGGEST; i-- )); do
      # Only features that ran on this ladder from this start say anything about it.
      row=$(grep -F "\"$worker\": " "${files[i]}" | grep -F "\"start\":$START,\"of\":${#RUNGS[@]}," | grep -F "\"ladder\":\"$LADDER\"" || true)
      [ -n "$row" ] || continue
      n=$((n + 1))
      case "$row" in *"\"rung\":$START,"*) stayed=$((stayed + 1)) ;; esac
    done
    [ "$n" -eq "$SUGGEST" ] || continue
    if [ "$stayed" -eq "$n" ] && [ "$START" -gt 1 ]; then
      echo "Model ladder: $worker passed at ${RUNGS[START-1]} without climbing in the last $n features — a lower start may do: $worker=$LADDER@${RUNGS[START-2]}"
    elif [ "$stayed" -eq 0 ] && [ "$START" -lt "${#RUNGS[@]}" ]; then
      echo "Model ladder: $worker had to climb from ${RUNGS[START-1]} in each of the last $n features — a higher start may cost less: $worker=$LADDER@${RUNGS[START]}"
    fi
  done
  exit 0
fi

# --- One feature, one worker ----------------------------------------------------
[ -n "$FEATURE" ] && [ -n "$AGENT" ] || { echo "model-ladder: usage: model-ladder.sh <feature> --agent NAME" >&2; exit 2; }
case "$AGENT" in *[!A-Za-z0-9_.-]*) echo "model-ladder: bad --agent '$AGENT'" >&2; exit 2 ;; esac
dir="$FEATURE"
if [ ! -d "$dir" ]; then
  for c in "$ARTEFACTS/features/$FEATURE" "$ARTEFACTS/side-tasks/$FEATURE"; do
    [ -d "$c" ] && { dir="$c"; break; }
  done
fi
[ -d "$dir" ] || { echo "model-ladder: '$FEATURE' is not a feature folder" >&2; exit 2; }
dir=${dir%/}

ladder_of "$AGENT" || exit 0
setting "Model trials"
case " $REPLY " in *" $AGENT="*)
  echo "model-ladder: Model trials names $AGENT too — the trial decides its model." >&2; exit 0 ;; esac

# Failures that came back to this worker: a Bagnik `fail` return counts once the
# worker runs after it, or while it is the last word. A later Bagnik return that
# is not a fail settles it (a test gate another worker fixed).
fails=0
if [ -f "$dir/handoff-log.md" ]; then
  fails=$(awk -v agent="$AGENT" '
    /^##[[:space:]]/ {
      h = $0; sub(/\r$/, "", h)
      sub(/^##[[:space:]]+([0-9-]+[ T])?[0-9]+:[0-9]+[[:space:]]+/, "", h)
      who = h; sub(/[[:space:]].*/, "", who); gsub(/[][@\/]/, "", who)
      if (tolower(who) == "bagnik" || who == "Багнік") {
        if (h ~ /→[[:space:]]*Coordinator/) pending = (h ~ /[]][[:space:]]*fail[[:space:]]*$/)
      } else if (tolower(who) == tolower(agent) && pending) { n++; pending = 0 }
    }
    END { print n + pending }' "$dir/handoff-log.md")
fi

rung=$(( START + fails / after ))
[ "$rung" -le "${#RUNGS[@]}" ] || rung=${#RUNGS[@]}
model=${RUNGS[rung-1]}

# One entry per line, like trials.json: record-metrics.sh reads it without a parser.
file="$dir/ladder.json"
entry=$(printf '  "%s": {"rung":%s,"start":%s,"of":%s,"model":"%s","fails":%s,"ladder":"%s"}' \
  "$AGENT" "$rung" "$START" "${#RUNGS[@]}" "$model" "$fails" "$LADDER")
others=""
[ ! -f "$file" ] || others=$(grep -E '^[[:space:]]*"[A-Za-z0-9_.-]+": \{' "$file" | grep -vF "\"$AGENT\": " | sed 's/,[[:space:]]*$//; s/$/,/' || true)
{ echo "{"; [ -z "$others" ] || printf '%s\n' "$others"; printf '%s\n}\n' "$entry"; } > "$file.tmp.$$"
mv -f "$file.tmp.$$" "$file"
echo "model=$model"
