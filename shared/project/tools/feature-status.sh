#!/usr/bin/env bash
# Shows pipeline status for all active features in .tlk/features/.
# Usage: talaka/shared/project/tools/feature-status.sh            (from project root)
#        talaka/shared/project/tools/feature-status.sh --waiting  what waits for the user
#        talaka/shared/project/tools/feature-status.sh --waiting --tsv
#        talaka/shared/project/tools/feature-status.sh --watch [--interval N] [--once]
#        talaka/shared/project/tools/feature-status.sh --json     the same state, for kit tools
#
# --waiting lists every active feature, side-task, goal, investigation, audit,
# map and research folder whose last routing
# event is a STOP: a return entry with `Recommend: STOP …`, or a note the
# coordinator wrote for a stop of its own (`## <date> <time> [Coordinator] STOP — why`).
# Progress entries do not count either way. It is the same rule as the
# dashboard's Today view, and the STOP notification (shared/notify) reads it.
# --tsv prints one line per item: dir (relative to the artefacts folder),
# header date-time, who, why. Exit 0 either way.
#
# --watch is a live view for a second terminal or a tmux pane (#102): the
# feature in flight (the most recently written log), who is working on it and
# for how long, what waits for you, its measured spend, the usage-limit pace,
# and the latest log entries. Redrawn every N seconds (TALAKA_WATCH_INTERVAL,
# default 3); q or Ctrl-C quits. Strictly read-only. When stdout is not a
# terminal, or with --once, it prints one frame and exits.
#
# --json is what --watch knows, about every item, as one line of JSON: the
# current item, how many wait for the user, today's measured spend, the pace, and
# per item its stage, state (waiting, working, routing, note, empty), who, since
# when, and spend. INTERNAL: it exists so the kit's own tools read the state one
# way. Its shape may change in any update, so do not build on it outside the kit.
#
# On a terminal, worker names have the colour the dashboard gives them. NO_COLOR
# turns that off; CLICOLOR_FORCE=1 keeps it when the output is piped.
# Run from project root.

set -euo pipefail

ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"
FEATURES_DIR="$ARTEFACTS/features"
ARCHIVE_DIR="$ARTEFACTS/archive"
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIT_DIR="$(cd "$SELF_DIR/../../.." && pwd)"
# shellcheck source=../../lifecycle/tools/artefacts-dir.sh
source "$KIT_DIR/shared/lifecycle/tools/artefacts-dir.sh"

COLOR=false
if [ -n "${CLICOLOR_FORCE:-}" ] && [ "$CLICOLOR_FORCE" != 0 ]; then COLOR=true
elif [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != dumb ]; then COLOR=true; fi

# paint_who LINE WHO → REPLY: LINE with its first WHO in that worker's colour,
# the 256-colour neighbour of its chip in dashboard/viewer.html (--s1 … --s7).
paint_who() {
  local w="${2#[}" c; w="${w%]}"; w="${w#@}"
  REPLY="$1"
  $COLOR && [ -n "$w" ] || return 0
  case "${w,,}" in
    coordinator|каардынатар|Каардынатар|user) return 0 ;;
    zlydni|злыдні|Злыдні) c=202 ;;
    bagnik|багнік|Багнік) c=35 ;;
    veles|вялес|Вялес)    c=178 ;;
    yaga|яга|Яга)         c=175 ;;
    mokash|мокаш|Мокаш)   c=104 ;;
    cmok|цмок|Цмок)       c=167 ;;
    *)                    c=32 ;;    # a skill
  esac
  case "$1" in *"$2"*) REPLY="${1%%"$2"*}"$'\033'"[38;5;${c}m$2"$'\033[0m'"${1#*"$2"}" ;; esac
}

# One line per log whose last routing event is a STOP: when, who, why.
waiting_in() {  # waiting_in LOG
  awk '
    function flush() {
      if (kind == "return" && rec ~ /^[Ss][Tt][Oo][Pp]([^A-Za-z]|$)/) { w = rec; if (why != "") w = w " — " why; last = when "\t" who "\t" w }
      else if (kind == "note") { last = (note ~ /^[Ss][Tt][Oo][Pp]([^A-Za-z]|$)/) ? when "\t" who "\t" note : "" }
      else if (kind == "return") last = ""
      kind = ""
    }
    /^##[[:space:]]/ {
      flush()
      h = $0; sub(/^##[[:space:]]+/, "", h)
      when = ""
      if (match(h, /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9][ T][0-9]?[0-9]:[0-9][0-9]/)) { when = substr(h, 1, RLENGTH); h = substr(h, RLENGTH + 1) }
      else if (match(h, /^[0-9]?[0-9]:[0-9][0-9]/)) { when = substr(h, 1, RLENGTH); h = substr(h, RLENGTH + 1) }
      sub(/^[[:space:]]+/, "", h)
      rec = ""; why = ""; note = ""
      if (index(h, "→") && h ~ /→[[:space:]]*Coordinator/) {
        kind = "return"; who = h; sub(/[[:space:]]*→.*/, "", who)
      } else {
        who = h; sub(/[[:space:]].*/, "", who)
        rest = h; sub(/^[^[:space:]]+[[:space:]]*/, "", rest)
        w = who; gsub(/[][@]/, "", w)
        if (tolower(w) == "coordinator" && rest !~ /progress[[:space:]]*$/) { kind = "note"; note = rest; gsub(/\[[^]]*\][[:space:]]*/, "", note) }
      }
      gsub(/[][@]/, "", who)
      next
    }
    kind == "return" && /^[[:space:]]*Recommend[[:space:]]*:/ { rec = $0; sub(/^[[:space:]]*Recommend[[:space:]]*:[[:space:]]*/, "", rec); next }
    kind == "return" && /^[[:space:]]*Why[[:space:]]*:/       { why = $0; sub(/^[[:space:]]*Why[[:space:]]*:[[:space:]]*/, "", why); next }
    END { flush(); if (last != "") print last }
  ' "$1"
}

# --- --watch ----------------------------------------------------------------

# epoch_of "YYYY-MM-DD HH:MM" — GNU date, then BSD date; empty when neither reads it.
epoch_of() {
  date -d "$1" +%s 2>/dev/null || date -j -f '%Y-%m-%d %H:%M' "$1" +%s 2>/dev/null || true
}
# ago SECONDS → "12m", "3h05m", "2d"
ago() {
  local s="$1"
  if [ "$s" -lt 3600 ]; then echo "$(( s / 60 ))m"
  elif [ "$s" -lt 86400 ]; then printf '%dh%02dm\n' $(( s / 3600 )) $(( s % 3600 / 60 ))
  else echo "$(( s / 86400 ))d"; fi
}
# file_mtime FILE → epoch seconds (GNU stat, then BSD stat)
file_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0; }

# log_state LOG — what is going on in one work item. The one reading of a log
# that --watch and --json share. Sets:
#   L_ITEM   its folder, relative to the artefacts folder
#   L_STAGE  the context of its last entry that has one
#   L_STATE  waiting (for the user) · working · routing (the coordinator's turn) ·
#            note (a coordinator note last) · empty
#   L_WHO L_WHEN L_CTX L_ST L_REC L_RES   the entry that state comes from; for
#            waiting, L_RES is what the user is asked
#   L_RECENT L_RECENT_WHO                 every entry as one line, oldest first
log_state() {
  local log="$1" entries waiting row k when who ctx st rec res last_k=""
  L_ITEM=${log%/handoff-log.md}; L_ITEM=${L_ITEM#"$ARTEFACTS"/}
  L_STAGE="" L_STATE=empty L_WHO="" L_WHEN="" L_CTX="" L_ST="" L_REC="" L_RES=""
  L_RECENT=() L_RECENT_WHO=()
  # The same entry parser as replay.sh; fields come back split by tabs.
  entries=$(bash "$SELF_DIR/replay.sh" --entries "$log" 2>/dev/null || true)
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    IFS=$'\037' read -r k when who ctx st rec res <<<"${row//$'\t'/$'\037'}"
    last_k=$k; L_WHEN=$when; L_WHO=$who; L_CTX=$ctx; L_ST=$st; L_REC=$rec; L_RES=$res
    [ "$k" != note ] && [ -n "$ctx" ] && L_STAGE=$ctx
    case "$k" in return|progress|note) L_RECENT_WHO+=( "$who" ) ;; esac
    case "$k" in
      return)   L_RECENT+=( "${when:-?}  $who → [$ctx] $st${res:+ — $res}" ) ;;
      progress) L_RECENT+=( "${when:-?}  $who [$ctx] progress${res:+ — $res}" ) ;;
      note)     L_RECENT+=( "${when:-?}  coordinator — $res" ) ;;
    esac
  done <<<"$entries"
  case "$last_k" in progress) L_STATE=working ;; return) L_STATE=routing ;; note) L_STATE=note ;; esac
  waiting=$(waiting_in "$log")
  if [ -n "$waiting" ]; then
    L_STATE=waiting
    IFS=$'\037' read -r L_WHEN L_WHO L_RES <<<"${waiting//$'\t'/$'\037'}"
  fi
}

# spend_in FILE [SINCE] → "<usd> <tokens> <rows> <measured rows>", rows with a ts
# at or after SINCE (UTC, ISO). Only measured rows count: an estimated row holds
# a number a model guessed.
spend_in() {
  awk -v since="${2:-}" '
    since != "" { if (!match($0, /"ts":"[^"]*"/) || substr($0, RSTART + 6, RLENGTH - 7) < since) next }
    { rows++
      if ($0 !~ /"source":"measured"/) next
      mrows++
      if (match($0, /"cost_usd":[0-9.eE+-]+/)) c += substr($0, RSTART + 11, RLENGTH - 11) + 0
      if (match($0, /"tokens":[0-9]+/)) t += substr($0, RSTART + 9, RLENGTH - 9) + 0 }
    END { printf "%.4f %.0f %d %d\n", c, t, rows, mrows }' "$1"
}

# read_pace → P_MODE and P_REASON, from the statusline's snapshot. P_MODE is
# empty without pace.sh, and "unmeasured" when there is no fresh snapshot.
read_pace() {
  local pace rc=0
  P_MODE="" P_REASON=""
  [ -f "$KIT_DIR/statusline/tools/pace.sh" ] || return 0
  pace=$(bash "$KIT_DIR/statusline/tools/pace.sh" --mode 2>/dev/null) || rc=$?
  if [ "$rc" -eq 4 ]; then P_MODE=unmeasured
  elif [ -n "$pace" ]; then
    P_MODE=${pace#mode=}; P_MODE=${P_MODE%% *}
    P_REASON=${pace#*reason=\"}; P_REASON=${P_REASON%\"}
  fi
}

# all_logs → LOGS (every active item's log) and NEWEST (the one written last).
all_logs() {
  local root log m best_m=0
  LOGS=() NEWEST=""
  for root in $KIT_WORK_ROOTS; do for log in "$ARTEFACTS/$root"/*/handoff-log.md; do
    [ -f "$log" ] || continue
    LOGS+=( "$log" )
    m=$(file_mtime "$log")
    if [ "$m" -gt "$best_m" ]; then best_m=$m; NEWEST=$log; fi
  done; done
}

# One frame of the live view.
watch_frame() {
  local now log
  now=$(date +%s)
  all_logs
  printf 'talaka · %s · %s\n\n' "${PWD##*/}" "$(date '+%H:%M:%S')"
  if [ -z "$NEWEST" ]; then
    echo "Nothing in flight: no handoff-log.md under $ARTEFACTS/."
    return 0
  fi
  log_state "$NEWEST"

  printf '▶ %s' "$L_ITEM"
  [ -z "$L_STAGE" ] || printf '   stage: %s' "$L_STAGE"
  printf '\n'
  paint_who "$L_WHO" "$L_WHO"
  case "$L_STATE" in
    waiting) printf '  ■ waits for you (since %s, %s): %s\n' "${L_WHEN:-?}" "$REPLY" "$L_RES" ;;
    working)
      local since="" e; e=$(epoch_of "$L_WHEN")
      [ -z "$e" ] || since=" for $(ago $(( now - e )))"
      printf '  ● %s is working%s [%s]%s\n' "$REPLY" "$since" "$L_CTX" "${L_RES:+ — $L_RES}" ;;
    routing) printf '  ○ %s returned [%s] %s — the coordinator routes next%s\n' "$REPLY" "$L_CTX" "$L_ST" "${L_REC:+: $L_REC}" ;;
    note)    printf '  ○ coordinator: %s\n' "$L_RES" ;;
    *)       echo "  no entries yet" ;;
  esac

  # Measured spend: this item's metrics rows (record-metrics.sh writes them).
  local m="$ARTEFACTS/$L_ITEM/metrics.jsonl"
  if [ -f "$m" ]; then
    spend_in "$m" | awk '{ c = $1; t = $2
      if ($3) printf "  spend: $%.2f measured · %s tokens%s\n", c, (t >= 1e6 ? sprintf("%.1fM", t / 1e6) : t >= 1e3 ? sprintf("%dk", t / 1e3) : t), ($3 > $4 ? sprintf(" · %d row(s) not measured", $3 - $4) : "") }'
  fi
  # Usage-limit pace, from the statusline's snapshot.
  read_pace
  case "$P_MODE" in
    "") ;;
    unmeasured) echo "  pace: not measured (the statusline writes usage.env)" ;;
    *) printf '  pace: %s%s\n' "$P_MODE" "${P_REASON:+ — $P_REASON}" ;;
  esac

  local total=${#L_RECENT[@]} i start
  if [ "$total" -gt 0 ]; then
    printf '\nLatest entries:\n'
    start=$(( total > 6 ? total - 6 : 0 ))
    for (( i = total - 1; i >= start; i-- )); do
      local line="${L_RECENT[i]}"
      [ ${#line} -le 110 ] || line="${line:0:109}…"
      paint_who "$line" "${L_RECENT_WHO[i]}"
      printf '  %s\n' "$REPLY"
    done
  fi

  if [ ${#LOGS[@]} -gt 1 ]; then
    printf '\nAlso in flight:\n'
    for log in "${LOGS[@]}"; do
      [ "$log" = "$NEWEST" ] && continue
      local d=${log%/handoff-log.md} wl
      wl=$(waiting_in "$log")
      printf '  %s  %s ago%s\n' "${d#"$ARTEFACTS"/}" "$(ago $(( now - $(file_mtime "$log") )))" "${wl:+  ■ waits for you}"
    done
  fi
}

# --- --json -----------------------------------------------------------------

# js TEXT → REPLY: a JSON string, or null when empty.
js() {
  if [ -z "$1" ]; then REPLY=null; return 0; fi
  REPLY=${1//\\/\\\\}; REPLY=${REPLY//\"/\\\"}; REPLY=${REPLY//$'\t'/ }
  REPLY="\"${REPLY//[[:cntrl:]]/}\""
}

# js_spend FILE [SINCE] → REPLY: {"usd":…,"tokens":…}, or null with nothing measured.
js_spend() {
  local usd=0 tok=0 _ mrows=0
  REPLY=null
  [ -f "$1" ] || return 0
  read -r usd tok _ mrows <<<"$(spend_in "$@")"
  [ "$mrows" -eq 0 ] || REPLY="{\"usd\":$usd,\"tokens\":$tok}"
}

state_json() {
  local now log sep="" items="" waiting=0 key val row
  now=$(date +%s)
  all_logs
  for log in ${LOGS[@]+"${LOGS[@]}"}; do
    log_state "$log"
    [ "$L_STATE" != waiting ] || waiting=$((waiting + 1))
    row=""
    for key in item:L_ITEM stage:L_STAGE state:L_STATE who:L_WHO since:L_WHEN text:L_RES next:L_REC; do
      val=${key#*:}; js "${!val}"
      [ "$key" != next:L_REC ] || [ "$L_STATE" = routing ] || REPLY=null
      row+="\"${key%%:*}\":$REPLY,"
    done
    js_spend "$ARTEFACTS/$L_ITEM/metrics.jsonl"
    items+="$sep{${row}\"idle_seconds\":$(( now - $(file_mtime "$log") )),\"spend\":$REPLY}"
    sep=","
  done
  # Today starts at local midnight; the rows carry UTC times.
  local h m s midnight today pace current
  IFS=: read -r h m s <<<"$(date '+%H:%M:%S')"
  midnight=$(( now - 10#$h * 3600 - 10#$m * 60 - 10#$s ))
  midnight=$(date -u -d "@$midnight" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$midnight" +%Y-%m-%dT%H:%M:%SZ)
  js_spend "$ARTEFACTS/autoresearch/runs/cost.jsonl" "$midnight"; today=$REPLY
  read_pace
  js "$P_MODE"; pace="{\"mode\":$REPLY"; js "$P_REASON"; pace+=",\"reason\":$REPLY}"
  current=${NEWEST%/handoff-log.md}; js "${current#"$ARTEFACTS"/}"
  printf '{"current":%s,"waiting":%s,"spend_today":%s,"pace":%s,"items":[%s]}\n' \
    "$REPLY" "$waiting" "$today" "$pace" "$items"
}

if [ "${1:-}" = "--json" ]; then state_json; exit 0; fi

if [ "${1:-}" = "--watch" ]; then
  shift
  # TALAKA_WATCH_INTERVAL from .claude/settings.local.json → env when this
  # shell does not export it (#120): tlk config set keeps it there.
  kit_env_from_settings "$(cd "$(dirname "$0")/../../../.." && pwd)" TALAKA_WATCH_INTERVAL
  interval="${TALAKA_WATCH_INTERVAL:-3}" once=false
  while [ $# -gt 0 ]; do
    case "$1" in
      --interval) interval="${2:-}"; shift 2 ;;
      --once)     once=true; shift ;;
      *) echo "feature-status: unknown --watch option: $1" >&2; exit 2 ;;
    esac
  done
  case "$interval" in ''|*[!0-9]*|0) echo "feature-status: --interval takes whole seconds (1 or more)" >&2; exit 2 ;; esac
  if $once || [ ! -t 1 ]; then watch_frame; exit 0; fi
  # The terminal's alternate screen, so quitting gives the scrollback back.
  printf '\033[?1049h\033[?25l'
  trap 'printf "\033[?25h\033[?1049l"' EXIT
  trap 'exit 0' INT TERM
  while :; do
    frame=$(watch_frame 2>&1 || true)
    printf '\033[H\033[2J%s\n\n%s' "$frame" "q quits · redraws every ${interval}s"
    if [ -t 0 ]; then
      key=""
      read -rsn1 -t "$interval" key || true
      [ "$key" = q ] || [ "$key" = Q ] && break
    else
      sleep "$interval"
    fi
  done
  exit 0
fi

if [ "${1:-}" = "--waiting" ]; then
  tsv=false; [ "${2:-}" = "--tsv" ] && tsv=true
  n=0
  for root in $KIT_WORK_ROOTS; do for log in "$ARTEFACTS/$root"/*/handoff-log.md; do
    [ -f "$log" ] || continue
    line=$(waiting_in "$log")
    [ -n "$line" ] || continue
    rel=${log#"$ARTEFACTS"/}; rel=${rel%/handoff-log.md}
    n=$((n + 1))
    if $tsv; then printf '%s\t%s\n' "$rel" "$line"
    else
      IFS=$'\t' read -r when who why <<< "$line"
      paint_who "$who" "$who"
      printf '■ %s waits for you (since %s, %s): %s\n' "${rel##*/}" "${when:-?}" "$REPLY" "$why"
    fi
  done; done
  $tsv || [ "$n" -gt 0 ] || echo "Nothing waits for you."
  exit 0
fi

check() {
  local label="$1"
  local path="$2"
  if [ -e "$path" ]; then
    echo "  ✓ $label"
    return 0
  else
    echo "  ✗ $label"
    return 1
  fi
}

suggest_next() {
  local dir="$1"
  # A CLI design or an adaptation is the spec of its feature: planning is next.
  if [ ! -f "$dir/spec.md" ] && { [ -f "$dir/adaptation.md" ] || [ -f "$dir/scorecard.md" ]; }; then
    if [ ! -f "$dir/tech-plan.md" ]; then echo "  → Next: /architecture-planning (arch + tests)"
    else echo "  → Check handoff-log.md for current state"; fi
    return
  fi
  if [ ! -f "$dir/spec.md" ];        then echo "  → Next: /requirements-eliciting (write spec)"; return; fi
  if [ ! -f "$dir/ux-design.md" ];   then echo "  → Next: /ux-designing (UX design)"; return; fi
  if [ ! -f "$dir/tech-plan.md" ];   then echo "  → Next: /architecture-planning (arch + tests)"; return; fi
  echo "  → Check handoff-log.md for current state"
}

last_activity() {
  local log="$1/handoff-log.md"
  [ -f "$log" ] || return
  local last_line
  last_line=$(grep '^## ' "$log" 2>/dev/null | tail -1 || true)
  [ -n "$last_line" ] || return 0
  # "## <date> <time> Cmok → …": the name is the first word after the time.
  local who="${last_line#\#\# }"
  [[ $who =~ ^([0-9]{4}-[0-9]{2}-[0-9]{2}[\ T])?[0-9]{1,2}:[0-9]{2}[[:space:]]+(.*)$ ]] && who="${BASH_REMATCH[2]}"
  paint_who "$last_line" "${who%%[[:space:]]*}"
  echo "  last: $REPLY"
}

if [ ! -d "$FEATURES_DIR" ]; then
  echo "No active features ($FEATURES_DIR/ does not exist)."
  echo "Start one with: /requirements-eliciting"
  exit 0
fi

found=0
for feature_dir in "$FEATURES_DIR"/*/; do
  [ -d "$feature_dir" ] || continue
  found=$((found + 1))
  name=$(basename "$feature_dir")
  echo "$name"
  check "spec.md"         "$feature_dir/spec.md"        || true
  check "ux-design.md"    "$feature_dir/ux-design.md"   || true
  check "tech-plan.md"    "$feature_dir/tech-plan.md"   || true
  check "handoff-log.md"  "$feature_dir/handoff-log.md" || true
  check "LESSONS.md"      "$feature_dir/LESSONS.md"     || true
  # Deferred decisions count
  if [ -f "$feature_dir/deferred.md" ]; then
    open_count=$(grep -c '^\- \*\*Status:\*\* open$' "$feature_dir/deferred.md" 2>/dev/null || true)
    if [ "${open_count:-0}" -gt 0 ]; then
      echo "  ⚠ $open_count deferred decision(s) open"
    fi
  fi
  last_activity "$feature_dir" || true
  suggest_next "$feature_dir"
  echo ""
done

if [ $found -eq 0 ]; then
  echo "No active features in $FEATURES_DIR"
  echo "Start one with: /requirements-eliciting"
fi

# Side-tasks are not features and are not listed here — just say they exist,
# so a glance at feature status does not hide work in flight (issue #45).
if [ -d "$ARTEFACTS/side-tasks" ]; then
  st_live=0
  for d in "$ARTEFACTS"/side-tasks/*/; do
    [ -f "$d/brief.md" ] && st_live=$((st_live + 1))
  done
  [ "$st_live" -gt 0 ] && echo "$st_live side-task(s) in flight — talaka/shared/side-tasks/tools/side-task.sh status"
fi

if [ -d "$ARCHIVE_DIR" ]; then
  # Archived features live in archive/features/<slug>/ (init.sh moves the older
  # flat layout there); archive/debug/ and other kinds are not features.
  archived=0
  for d in "$ARCHIVE_DIR"/features/*/; do
    [ -d "$d" ] && archived=$((archived + 1))
  done
  [ "$archived" -gt 0 ] && echo "$archived archived feature(s) in $ARCHIVE_DIR/features"
fi
