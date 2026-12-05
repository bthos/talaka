#!/usr/bin/env bash
# Tell the user when the pipeline stops for them, and why.
#
# Claude Code can already say that a session is idle. This says *what* it waits
# for: the feature, who stopped, the reason, and a link that opens the item in
# the dashboard. A long build you walked away from tells you it needs you.
#
# Usage (from the project root):
#   shared/notify/tools/notify.sh run     # notify each new STOP once (the memory Stop hook calls this)
#   shared/notify/tools/notify.sh test    # send one test notification through the configured channel
#   shared/notify/tools/notify.sh status  # the channel in use, and what waits now
#
# What waits is `feature-status.sh --waiting` — the same rule as the dashboard's
# Today view, so a notification and Today never disagree. Each stop is notified
# once: the state is kept in .tlk/.notified, and a stop that clears and comes
# back is new.
#
# Settings (environment, e.g. .claude/settings.local.json → env):
#   TALAKA_NOTIFY      off (default) · desktop (macOS osascript, Linux
#                      notify-send, Windows balloon via powershell; the terminal
#                      bell when none works) · bell
#   TALAKA_NOTIFY_CMD  A command of your own, run as: <cmd> "<title>" "<message>" "<link>".
#                      Used instead of the desktop channel when TALAKA_NOTIFY is
#                      not off; for a phone push (ntfy, a chat webhook) write a
#                      one-line script. The kit itself makes no network call.
#
# Exit codes: 0 always for run (a hook must not fail the session) · 2 bad arguments.

set -uo pipefail

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"
MODE="${TALAKA_NOTIFY:-off}"
CMD="${TALAKA_NOTIFY_CMD:-}"
STATE="$ARTEFACTS/.notified"
FS="$SELF_DIR/../../project/tools/feature-status.sh"

case "$MODE" in off|desktop|bell) ;; *) echo "notify: TALAKA_NOTIFY must be off, desktop or bell (got '$MODE')" >&2; MODE=off ;; esac

bell() { { printf '\a' > /dev/tty; } 2>/dev/null || true; }

# send TITLE MESSAGE LINK — through the first channel that works.
send() {
  local title="$1" msg="$2" link="$3"
  if [ -n "$CMD" ]; then
    # Word-split on purpose: the setting may carry its own arguments.
    # shellcheck disable=SC2086
    $CMD "$title" "$msg" "$link" >/dev/null 2>&1 && return 0
  fi
  [ "$MODE" = bell ] && { bell; return 0; }
  case "$(uname -s 2>/dev/null)" in
    Darwin)
      if command -v osascript >/dev/null 2>&1; then
        local t=${title//\\/\\\\} m=${msg//\\/\\\\}
        t=${t//\"/\\\"}; m=${m//\"/\\\"}
        osascript -e "display notification \"$m\" with title \"$t\"" >/dev/null 2>&1 && return 0
      fi ;;
    MINGW*|MSYS*|CYGWIN*)
      if command -v powershell.exe >/dev/null 2>&1; then
        local t=${title//\'/\'\'} m=${msg//\'/\'\'}
        powershell.exe -NoProfile -NonInteractive -Command "Add-Type -AssemblyName System.Windows.Forms; \$n = New-Object System.Windows.Forms.NotifyIcon; \$n.Icon = [System.Drawing.SystemIcons]::Information; \$n.Visible = \$true; \$n.ShowBalloonTip(10000, '$t', '$m', 'Info'); Start-Sleep -Seconds 6; \$n.Dispose()" >/dev/null 2>&1 && return 0
      fi ;;
    *)
      if command -v notify-send >/dev/null 2>&1; then
        notify-send --app-name=Talaka "$title" "$msg" >/dev/null 2>&1 && return 0
      fi ;;
  esac
  bell
}

link_for() {  # link_for DIR — a deep link into the dashboard, when there is one
  local page="$ARTEFACTS/dashboard/index.html" abs
  [ -f "$page" ] || return 0
  abs=$(cd "$ARTEFACTS/dashboard" 2>/dev/null && pwd) || return 0
  case "$abs" in /[a-zA-Z]/*) abs="${abs:1:1}:${abs:2}" ;; esac   # Git Bash /c/… → c:/…
  printf 'file://%s%s/index.html#item/%s' "$( [ "${abs:0:1}" = / ] || printf /)" "$abs" "$1"
}

waiting() { [ -f "$FS" ] && ARTEFACTS_DIR="$ARTEFACTS" bash "$FS" --waiting --tsv 2>/dev/null; }

case "${1:-run}" in
  status)
    echo "channel: $MODE${CMD:+ (command: $CMD)}"
    w=$(waiting); if [ -n "$w" ]; then printf '%s\n' "$w" | cut -f1,4; else echo "nothing waits"; fi
    exit 0 ;;
  test)
    [ "$MODE" = off ] && { echo "notify: TALAKA_NOTIFY is off — set it to desktop or bell first" >&2; exit 2; }
    send "Talaka" "Notifications work. You will hear from the kit when a feature waits for you." ""
    echo "sent through: $MODE${CMD:+ (command)}"
    exit 0 ;;
  run) ;;
  -h|--help) sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) echo "notify: run | test | status" >&2; exit 2 ;;
esac

[ "$MODE" = off ] && exit 0
[ -d "$ARTEFACTS" ] || exit 0

current=$(waiting) || current=""
seen=""; [ -f "$STATE" ] && seen=$(cat "$STATE" 2>/dev/null)
keys=""
while IFS=$'\t' read -r dir when who why; do
  [ -n "$dir" ] || continue
  key="$dir"$'\t'"$when"
  keys+="$key"$'\n'
  case $'\n'"$seen"$'\n' in *$'\n'"$key"$'\n'*) continue ;; esac
  why=${why#STOP}; why=${why# }; why=${why#— }; why=${why#- }; why=${why#: }
  send "Talaka: ${dir##*/} waits for you" "$who: ${why:-user input needed}" "$(link_for "$dir")"
done <<< "$current"
# Keep only what still waits: a stop that clears and comes back is notified again.
printf '%s' "$keys" > "$STATE.tmp.$$" 2>/dev/null && mv -f "$STATE.tmp.$$" "$STATE" 2>/dev/null
exit 0
