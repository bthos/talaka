#!/usr/bin/env bash
# Append a row to <feature>/metrics.jsonl AND to
# .tlk/autoresearch/runs/cost.jsonl (so Veles has fleet-wide history).
#
# Installed from talaka/templates/autoresearch/tools/ by run.sh --init.
# Edit this copy freely — run.sh --init refreshes it only while it is an unmodified
# copy of what the kit shipped; once you edit it, it is kept as is.
#
# Usage:
#   # on entry — persists the start time to a file, so it survives the shell
#   # being reset between tool calls:
#   .tlk/autoresearch/tools/record-metrics.sh --mark-start --agent cmok
#
#   # before returning — --since and --wall-ms default to that mark:
#   .tlk/autoresearch/tools/record-metrics.sh \
#     --feature .tlk/features/2026-04-30-foo \
#     --agent cmok \
#     [--since <epoch>] [--wall-ms 91500] \
#     [--accuracy 0.83] \
#     [--variant baseline]
#
# START TIME LIVES IN A FILE, NOT A SHELL VARIABLE.
#
# Coding-agent harnesses reset shell state between tool calls: a `start=$(date
# +%s)` captured in one call is empty in the next, and `$(( ($(date +%s) -
# start) * 1000 ))` then silently becomes "now in epoch ms" (issues #9, #10).
# --mark-start writes the epoch to .tlk/autoresearch/runs/.start-<agent>; the
# recording call reads it back when --since is absent, derives --wall-ms from it
# when --wall-ms is absent, and once the row is written moves it on to the end of
# that row ("<epoch> continued"). A second row by the same agent in the same run
# (one worker, two features) then measures from where the first stopped, instead
# of finding no mark at all (#85). The next run's --mark-start replaces it.
#
# An explicit --since or --wall-ms is still accepted, but checked: a --since that
# is empty, not an epoch, in the future or older than TALAKA_METRICS_MAX_RUN
# (seconds, default 86400), and a --wall-ms that is not a whole number, exceeds that cap, or
# exceeds the time elapsed since --since, is dropped with a warning and recorded
# as null — never written as if it were measured. A --wall-ms shorter than the
# time since the start is replaced by that time (#142).
#
# One mark per agent name: when two runs of the same agent overlap, the later
# --mark-start replaces the earlier one. The earlier run then passes the number
# its own --mark-start printed as --since.
#
# TOKENS AND COST ARE MEASURED, NOT GUESSED.
#
# With a start mark (or an explicit --since <epoch>) this
# script calls collect-usage.sh, which reads the real per-message `usage` blocks
# out of the session transcript (Claude Code or omp) and prices them from
# pricing.json.
# The row is then tagged "source":"measured".
#
# --tokens N still exists for callers outside a harness it can read, and tags
# the row "source":"estimated". A model's own guess about its own token use is
# not evidence: Veles ratchets on composite = accuracy − λ·cost, so an invented
# cost term produces invented decisions. When nothing can be measured, tokens
# and cost are recorded as null ("source":"none") — never as a made-up number.
#
# --feature must name a directory that already exists. A bare slug
# (2026-04-30-foo) is resolved against every work folder of .tlk/ (WORK_ROOTS
# below) and its .tlk/archive/ counterpart; a .tlk/<folder>/<slug> path already
# archived falls back to .tlk/archive/<folder>/<slug>. A side-task path is a --feature like any
# other, so its cost stays measured. An unresolvable --feature is an error — the
# row is never written to a freshly created directory.
#
# PROVIDER/MODEL PAIRS. A measured row carries "models": one entry per
# provider/model pair the run used — {provider, model, tokens, cost_usd,
# price_source} — so cost can be compared per model and per provider later. The
# same model can be served by anthropic, bedrock, vertex, foundry, a gateway or
# (under omp) any provider omp names; collect-usage.sh works out which. Each
# entry also keeps its per-kind token counts, so estimate.sh can re-price old
# work at today's prices.
#
# LIMIT POINTS. When the talaka statusline keeps .tlk/usage.env fresh, the
# start mark saves the usage-limit windows, and a measured row records
# "limits": {"5h":[used% at start, used% now], "7d":[…]} for each window that did
# not reset during the run. Other sessions on the account spend from the same
# windows, so it is an upper bound. Otherwise "limits" is null.
#
# MODEL TRIALS. When <feature>/trials.json (model-trial.sh) holds a roll for this
# agent and --variant was not given, the row's variant is model:<model> (trial
# arm) or trial-control (control arm). Likewise <feature>/ladder.json
# (model-ladder.sh): the variant is ladder:<rung>/<of>.
#
# ANOTHER HARNESS. collect-usage.sh finds Claude Code and omp transcripts on its
# own. For any other, set TLK_TRANSCRIPT=<transcript file> in the agent's
# environment; this script passes it on. Without it the row is null (#70).
#
# Anything missing is recorded as null. Run from project root.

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

PROJECT_ROOT="$(pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-$PROJECT_ROOT/.tlk}"
# Normalise to the shape `pwd` prints (no "//", no trailing "/"), or the
# project-relative prefix match below misses and rows record an absolute path.
while [[ $ARTEFACTS == *//* ]]; do ARTEFACTS=${ARTEFACTS//\/\//\/}; done
[ "$ARTEFACTS" = "/" ] || ARTEFACTS=${ARTEFACTS%/}
RUNS_DIR="$ARTEFACTS/autoresearch/runs"
COST_LOG="$RUNS_DIR/cost.jsonl"
mkdir -p "$ARTEFACTS" "$RUNS_DIR"

feature=""
agent=""
tokens="null"
wall_ms="null"
accuracy="null"
variant="baseline"
# Wall-clock is not billed — the API charges tokens. TALAKA_COST_PER_MIN stays at 0 by
# default so cost_usd means "what this run cost", not "what it cost plus an
# invented hourly rate". Set it if your team really does price agent minutes.
# (COST_PER_MIN / COST_PER_TOKEN are the pre-TALAKA_ names, still honoured.)
cost_per_min="${TALAKA_COST_PER_MIN:-${COST_PER_MIN:-0}}"
# No default rate. A flat $/token is a made-up number the moment models differ,
# and it used to turn every estimated row into a confident-looking cost. An
# estimated row now gets cost_usd:null unless the caller states a rate it stands
# behind. Measured rows never come through here — collect-usage.sh prices them
# per model and per token kind from pricing.json.
cost_per_tok="${TALAKA_COST_PER_TOKEN:-${COST_PER_TOKEN:-}}"
since=""
since_given=false
mark_start=false
usage_json=""
max_run_s="${TALAKA_METRICS_MAX_RUN:-86400}"
case "$max_run_s" in ''|*[!0-9]*) max_run_s=86400 ;; esac
source_kind="none"

while [ $# -gt 0 ]; do
  case "$1" in
    --feature)        feature="$2"; shift 2 ;;
    --agent)          agent="$2"; shift 2 ;;
    --tokens)         tokens="$2"; shift 2 ;;
    --wall-ms)        wall_ms="$2"; shift 2 ;;
    --accuracy)       accuracy="$2"; shift 2 ;;
    --variant)        variant="$2"; shift 2 ;;
    --since)          since="$2"; since_given=true; shift 2 ;;
    --mark-start)     mark_start=true; shift ;;
    --cost-per-min)   cost_per_min="$2"; shift 2 ;;
    --cost-per-token) cost_per_tok="$2"; shift 2 ;;
    --log-file=*) LOG_FILE="${1#--log-file=}"; shift ;;
    --log-file) LOG_FILE="${2:-}"; shift 2 ;;
    -h|--help)        sed -n '2,87p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

[ -n "$agent" ]   || { echo "--agent required"   >&2; exit 2; }
case "$agent" in
  *[!A-Za-z0-9_.-]*|.*) echo "record-metrics: --agent '$agent' must be [A-Za-z0-9_.-]" >&2; exit 2 ;;
esac
start_file="$RUNS_DIR/.start-$agent"
# When the run began: the mark's own time, or for a continued mark the run's
# first one. collect-usage.sh uses it to tell this run's subagent transcript
# from an earlier run's.
run_start=""
now=$(date +%s)

# Usage-limit snapshot (.tlk/usage.env, written by the talaka statusline): the
# 5h and 7d windows' used % and reset times. Read only when fresh, and only the
# known integer keys — never sourced.
usage_snapshot="$ARTEFACTS/usage.env"
read_usage() {  # read_usage FILE [any-age] → U_5H U_R5 U_7D U_R7 (empty when unknown)
  U_5H=""; U_R5=""; U_7D=""; U_R7=""
  local key val cap=0
  [ -f "$1" ] || return 1
  while IFS='=' read -r key val || [ -n "$key" ]; do
    val=${val%$'\r'}
    case "$val" in ''|*[!0-9-]*) continue ;; esac
    case "$key" in
      captured_at) cap=$val ;;
      used_5h) U_5H=$val ;; resets_5h) U_R5=$val ;;
      used_7d) U_7D=$val ;; resets_7d) U_R7=$val ;;
    esac
  done < "$1"
  [ "${2:-}" = any-age ] || [ $(( now - cap )) -le 600 ] || { U_5H=""; U_7D=""; return 1; }
  return 0
}

# --mark-start: persist the entry time and stop. No row is written.
if $mark_start; then
  printf '%s\n' "$now" > "$start_file"
  # The limit windows as they stood at the start, so the row can say how many
  # points of each window this run took (estimate.sh learns points per token).
  rm -f "$start_file.usage"
  if read_usage "$usage_snapshot"; then
    printf 'used_5h=%s\nresets_5h=%s\nused_7d=%s\nresets_7d=%s\ncaptured_at=%s\n' \
      "$U_5H" "$U_R5" "$U_7D" "$U_R7" "$now" > "$start_file.usage"
  fi
  echo "$now"
  exit 0
fi

[ -n "$feature" ] || { echo "--feature required" >&2; exit 2; }

# ---------------------------------------------------------------------------
# Start time and wall-clock: take the mark, then sanity-check whatever we have.
# A number that cannot be a real measurement is recorded as null, loudly.
# ---------------------------------------------------------------------------
if ! $since_given && [ -f "$start_file" ]; then
  mark_kind=""; run_start=""
  read -r since mark_kind run_start < "$start_file" || true
  since=${since%$'\r'}; run_start=${run_start%$'\r'}
  since_given=true
  if [ "${mark_kind%$'\r'}" = continued ]; then
    echo "record-metrics: no new start mark for $agent — measuring from its previous row ($since)." >&2
  fi
elif ! $since_given && [ "$tokens" = "null" ]; then
  # Agent prompts call --mark-start with 2>/dev/null, so a mark that was never
  # written (a stale tool copy, another cwd) is otherwise invisible: say so here.
  echo "record-metrics: no start mark at $start_file and no --since — tokens and wall_ms not measured. Run '--mark-start --agent $agent' on entry (from the project root)." >&2
fi

is_uint() { case "$1" in ''|*[!0-9]*) return 1 ;; *) return 0 ;; esac; }

if $since_given; then
  if ! is_uint "$since"; then
    echo "record-metrics: --since '$since' is not an epoch second (empty shell variable?) — ignoring it; tokens and wall_ms not measured." >&2
    since=""
  elif [ "$since" -gt $(( now + 60 )) ] || [ "$since" -lt $(( now - max_run_s )) ]; then
    echo "record-metrics: --since $since is not within the last ${max_run_s}s — ignoring it; tokens and wall_ms not measured." >&2
    since=""
  fi
fi

if [ "$wall_ms" = "null" ] && [ -n "$since" ]; then
  wall_ms=$(( (now - since) * 1000 ))
elif [ "$wall_ms" != "null" ]; then
  if ! is_uint "$wall_ms"; then
    echo "record-metrics: --wall-ms '$wall_ms' is not a whole number of ms — recording wall_ms as null." >&2
    wall_ms="null"
  elif [ "${#wall_ms}" -gt 15 ] || [ "$wall_ms" -gt $(( max_run_s * 1000 )) ]; then
    echo "record-metrics: --wall-ms $wall_ms exceeds ${max_run_s}s — not a real run (was \$start empty?). Recording wall_ms as null." >&2
    wall_ms="null"
  elif [ -n "$since" ] && [ "$wall_ms" -gt $(( (now - since + 60) * 1000 )) ]; then
    echo "record-metrics: --wall-ms $wall_ms is longer than the time since --since $since — recording wall_ms as null." >&2
    wall_ms="null"
  elif [ -n "$since" ] && [ "$wall_ms" -lt $(( (now - since - 1) * 1000 )) ]; then
    # The run is at least as long as the time since its start (#142); the one
    # second is for a caller that measured in ms.
    echo "record-metrics: --wall-ms $wall_ms is shorter than the time since the run's start ($since) — recording the $(( now - since ))s since then." >&2
    wall_ms=$(( (now - since) * 1000 ))
  fi
fi

# ---------------------------------------------------------------------------
# Resolve --feature to a directory that already exists.
#
# The old code ran `mkdir -p "$feature"` unconditionally, so any path the caller
# invented — a bare slug, a typo, a stale relative path — was created on the
# spot and the row was orphaned there (issue #3). Resolution now has to succeed
# against something on disk; otherwise we refuse to write.
#
#   1. the path as given, if it is a directory
#   2. archive race: .tlk/features/<slug> already moved to .tlk/archive/features/<slug>
#      (likewise for every other work folder)
#   3. bare slug: look it up under the known artefact roots
# ---------------------------------------------------------------------------
# Kept equal to KIT_WORK_ROOTS (shared/lifecycle/tools/artefacts-dir.sh): this
# script is copied into projects and stands alone.
WORK_ROOTS="features side-tasks goals debug audits maps research"
resolved=""
if [ -d "$feature" ]; then
  resolved="$feature"
else
  feature="${feature%/}"; archived="$feature"
  parent="${feature%/*}"                       # …/.tlk/<folder>
  if [ "$parent" != "$feature" ]; then
    case "$parent" in */archive/*) ;; */*)
      case " $WORK_ROOTS " in
        *" ${parent##*/} "*) archived="${parent%/*}/archive/${parent##*/}/${feature##*/}" ;;
      esac ;;
    esac
  fi
  if [ "$archived" != "$feature" ] && [ -d "$archived" ]; then
    echo "record-metrics: '$feature' not found — feature already archived; appending to '$archived'" >&2
    resolved="$archived"
  else
    # Prefer a project-relative artefacts prefix so an auto-prefixed slug is
    # recorded as ".tlk/features/<slug>" — the same string agents pass — rather
    # than an absolute path that would split this run off in fleet aggregation.
    art_prefix="$ARTEFACTS"
    case "$ARTEFACTS" in
      "$PROJECT_ROOT"/*) art_prefix="${ARTEFACTS#"$PROJECT_ROOT"/}" ;;
    esac
    for root in $WORK_ROOTS; do
      for candidate in "$art_prefix/$root/$feature" "$art_prefix/archive/$root/$feature"; do
        [ -d "$candidate" ] || continue
        resolved="$candidate"
        break 2
      done
    done
  fi
fi

if [ -z "$resolved" ]; then
  {
    echo "record-metrics: --feature '$feature' does not resolve to an existing directory."
    echo "  Tried: '$feature', its /archive/ counterpart, and"
    echo "         ${art_prefix:-$ARTEFACTS}/{,archive/}{${WORK_ROOTS// /,}}/$feature"
    echo "  Pass a real feature path (e.g. .tlk/features/<slug>) — refusing to create it,"
    echo "  because an invented path orphans this row where nothing will ever read it."
  } >&2
  exit 2
fi
feature="$resolved"

ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
run_id=$(printf '%s_%s' "$ts" "$RANDOM")

# ---------------------------------------------------------------------------
# Measure first, fall back second — in that order.
#
# --since means "read what this run actually spent, out of the session
# transcript". That is the only source of truth for tokens. --tokens is a
# caller's assertion, and the row says so.
# ---------------------------------------------------------------------------
cost_usd="null"
# Which provider/model pairs did the spending. Measured rows only: a --tokens
# guess cannot say which model it was, so it gets null, not a made-up split.
models="null"
collector="$(dirname "$0")/collect-usage.sh"

if [ -n "$since" ] && [ -x "$collector" ]; then
  collect_err=$(mktemp 2>/dev/null || echo "$RUNS_DIR/.collect-err.$$")
  is_uint "$run_start" && [ "$run_start" -le "$since" ] || run_start=$since
  # --run-start only when it says something: a locally edited (so not
  # refreshed) collector that predates it still takes the plain call.
  run_start_arg=()
  [ "$run_start" = "$since" ] || run_start_arg=( --run-start "$run_start" )
  if usage_json=$(ARTEFACTS_DIR="$ARTEFACTS" "$collector" --since "$since" ${run_start_arg[@]+"${run_start_arg[@]}"} --agent "$agent" --json 2>"$collect_err"); then
    measured_tokens=$(printf '%s' "$usage_json" | jq -r '.tokens_total // "null"' 2>/dev/null || echo null)
    measured_cost=$(printf '%s' "$usage_json"   | jq -r 'if .cost_usd == null then "null" else (.cost_usd|tostring) end' 2>/dev/null || echo null)
    if [ "$measured_tokens" != "null" ] && [ -n "$measured_tokens" ]; then
      tokens="$measured_tokens"
      cost_usd="$measured_cost"
      source_kind="measured"
      models=$(printf '%s' "$usage_json" | jq -c '[.by_pair[]? | {provider, model, tokens, cost_usd, price_source,
        input, output, cache_read, cache_write_5m, cache_write_1h, cache_write_untyped}]' 2>/dev/null || echo null)
      [ -n "$models" ] || models="null"
    fi
  else
    echo "record-metrics: could not measure usage (--since $since) — recording tokens as null, not a guess." >&2
    # The collector's own reason (no jq, no transcript for this cwd, nothing in
    # range) is what makes a "source":"none" row diagnosable.
    grep -v 'price table not verified' "$collect_err" 2>/dev/null | tail -n 2 | sed 's/^/  /' >&2 || true
  fi
  rm -f "$collect_err"
fi

if [ "$source_kind" != "measured" ] && [ "$tokens" != "null" ]; then
  source_kind="estimated"
fi

# An estimated row still needs a cost. A measured row already has a per-model
# one. A row with no tokens gets no cost: with TALAKA_COST_PER_MIN at 0 the old formula
# produced a confident 0.000000 out of wall-clock alone, which reads as "this
# run was free" instead of "this run was not measured".
if [ "$cost_usd" = "null" ] \
   && { { [ "$tokens" != "null" ] && [ -n "$cost_per_tok" ]; } \
        || { [ "$wall_ms" != "null" ] && [ "$cost_per_min" != "0" ]; }; }; then
  cost_usd=$(awk -v t="$tokens" -v w="$wall_ms" -v cm="$cost_per_min" -v ct="${cost_per_tok:-0}" '
    BEGIN {
      tt = (t == "null" ? 0 : t)
      ww = (w == "null" ? 0 : w)
      printf "%.6f", (ww/1000.0/60.0)*cm + tt*ct
    }
  ')
fi

# Limit points this run took: the used % of each window at the start mark and
# now. Only when both snapshots are fresh and the window did not reset between
# them (same resets_at, give or take a minute) — a reset makes the delta
# meaningless. Other sessions on the same account spend from the same window,
# so this is an upper bound for this run, and readers treat it as one.
limits="null"
if [ "$source_kind" = measured ] && [ -f "$start_file.usage" ] && read_usage "$usage_snapshot"; then
  n5=$U_5H; nr5=$U_R5; n7=$U_7D; nr7=$U_R7
  if read_usage "$start_file.usage" any-age; then
    parts=""
    same() { [ -n "$1" ] && [ -n "$2" ] && [ "$1" -gt 0 ] && [ $(( $1 - $2 )) -le 60 ] && [ $(( $2 - $1 )) -le 60 ]; }
    if [ -n "$U_5H" ] && [ -n "$n5" ] && [ "$U_5H" -ge 0 ] && [ "$n5" -ge "$U_5H" ] && same "$U_R5" "$nr5"; then
      parts="\"5h\":[$U_5H,$n5]"
    fi
    if [ -n "$U_7D" ] && [ -n "$n7" ] && [ "$U_7D" -ge 0 ] && [ "$n7" -ge "$U_7D" ] && same "$U_R7" "$nr7"; then
      parts="${parts:+$parts,}\"7d\":[$U_7D,$n7]"
    fi
    [ -z "$parts" ] || limits="{$parts}"
  fi
fi

# Model trial (model-trial.sh): a worker the coin sent to the trial model is
# tagged variant model:<model>; one it kept on its own model, trial-control. Only
# when the caller left --variant at its default.
if [ "$variant" = baseline ] && [ -f "$feature/trials.json" ]; then
  trial_line=$(grep -E "\"$agent\":" "$feature/trials.json" 2>/dev/null | head -n1 || true)
  case "$trial_line" in
    *'"arm":"trial"'*)   variant="model:$(printf '%s' "$trial_line" | sed -n 's/.*"model":"\([^"]*\)".*/\1/p')" ;;
    *'"arm":"control"'*) variant="trial-control" ;;
  esac
fi

# Model ladder (model-ladder.sh): the rung this run was on.
if [ "$variant" = baseline ] && [ -f "$feature/ladder.json" ]; then
  rung=$(sed -n "s/^[[:space:]]*\"$agent\": {\"rung\":\([0-9]*\),.*\"of\":\([0-9]*\),.*/\1\/\2/p" "$feature/ladder.json" 2>/dev/null | head -n1 || true)
  [ -z "$rung" ] || variant="ladder:$rung"
fi

json_line=$(printf '{"ts":"%s","run_id":"%s","feature":"%s","agent":"%s","variant":"%s","tokens":%s,"wall_ms":%s,"cost_usd":%s,"accuracy":%s,"source":"%s","models":%s,"limits":%s}' \
  "$ts" "$run_id" "$feature" "$agent" "$variant" "$tokens" "$wall_ms" "$cost_usd" "$accuracy" "$source_kind" "$models" "$limits")

# Per-feature metrics file. $feature is already resolved to an existing
# directory above, so this only ever appends inside a real feature/archive/audit
# folder — no mkdir, no orphans.
printf '%s\n' "$json_line" >> "$feature/metrics.jsonl"

# Fleet-wide cost log
printf '%s\n' "$json_line" >> "$COST_LOG"

# The mark moves on to the end of this row: a second row by the same agent
# measures from here (#85), and a new run's --mark-start replaces it. A row with
# no start of its own leaves no mark behind.
rm -f "$start_file.usage"
if [ -n "$since" ]; then
  printf '%s continued %s\n' "$now" "${run_start:-$since}" > "$start_file"
  if read_usage "$usage_snapshot"; then
    printf 'used_5h=%s\nresets_5h=%s\nused_7d=%s\nresets_7d=%s\ncaptured_at=%s\n' \
      "$U_5H" "$U_R5" "$U_7D" "$U_R7" "$now" > "$start_file.usage"
  fi
else
  rm -f "$start_file"
fi

echo "$json_line"
echo "record-metrics: appended to $feature/metrics.jsonl and $COST_LOG" >&2
