#!/usr/bin/env bash
# Shows pipeline status for all active features in .tlk/features/.
# Usage: talaka/shared/project/tools/feature-status.sh            (from project root)
#        talaka/shared/project/tools/feature-status.sh --waiting  what waits for the user
#        talaka/shared/project/tools/feature-status.sh --waiting --tsv
#
# --waiting lists every active feature, side-task and goal whose last routing
# event is a STOP: a return entry with `Recommend: STOP …`, or a note the
# coordinator wrote for a stop of its own (`## <date> <time> [Coordinator] STOP — why`).
# Progress entries do not count either way. It is the same rule as the
# dashboard's Today view, and the STOP notification (shared/notify) reads it.
# --tsv prints one line per item: dir (relative to the artefacts folder),
# header date-time, who, why. Exit 0 either way.
# Run from project root.

set -euo pipefail

ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"
FEATURES_DIR="$ARTEFACTS/features"
ARCHIVE_DIR="$ARTEFACTS/archive"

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

if [ "${1:-}" = "--waiting" ]; then
  tsv=false; [ "${2:-}" = "--tsv" ] && tsv=true
  n=0
  for log in "$ARTEFACTS"/features/*/handoff-log.md "$ARTEFACTS"/side-tasks/*/handoff-log.md "$ARTEFACTS"/goals/*/handoff-log.md; do
    [ -f "$log" ] || continue
    line=$(waiting_in "$log")
    [ -n "$line" ] || continue
    rel=${log#"$ARTEFACTS"/}; rel=${rel%/handoff-log.md}
    n=$((n + 1))
    if $tsv; then printf '%s\t%s\n' "$rel" "$line"
    else
      IFS=$'\t' read -r when who why <<< "$line"
      printf '■ %s waits for you (since %s, %s): %s\n' "${rel##*/}" "${when:-?}" "$who" "$why"
    fi
  done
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
  [ -n "$last_line" ] && echo "  last: $last_line"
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
