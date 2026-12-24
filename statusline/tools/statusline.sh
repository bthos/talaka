#!/usr/bin/env bash
# talaka statusline — pipeline-aware status bar for Claude Code.
# Line 1 (always): agent | feature [STAGE] | context bar | cost | lines
# Line 2 (alerts): only rendered when something needs attention
# Requires: jq (hard dependency — without it the bar is a one-line install hint)
set -euo pipefail

# Every field below comes out of the stdin JSON through jq. Without it the
# script used to die with exit 127 and Claude Code showed an empty bar with no
# hint why (issue #13). Say so on the bar itself instead, and exit 0 so the
# line is actually rendered. Builtins only on this path: stdin is drained with
# `read`, not `cat`, so the hint prints even on a PATH that has nothing else.
if ! command -v jq >/dev/null 2>&1; then
  while IFS= read -r _line || [ -n "$_line" ]; do :; done
  printf 'talaka statusline: jq not found on PATH — install it: https://jqlang.github.io/jq/download/\n'
  exit 0
fi

input=$(cat)

# --- JSON fields ---
# Everything here is computed by Claude Code and handed to us on stdin: the
# cost is its own accounting, the context percentage its own token count, and
# the rate-limit percentages come from the service. Nothing on this line is
# estimated by the kit — see statusline docs for the full payload schema.
MODEL=$(echo "$input" | jq -r '.model.display_name // "?"')
PROJECT_DIR=$(echo "$input" | jq -r '.workspace.project_dir // .workspace.current_dir // "."')
PCT=$(echo "$input" | jq -r '.context_window.used_percentage // 0' | cut -d. -f1)
COST=$(echo "$input" | jq -r '.cost.total_cost_usd // 0')
LINES_ADD=$(echo "$input" | jq -r '.cost.total_lines_added // 0')
LINES_DEL=$(echo "$input" | jq -r '.cost.total_lines_removed // 0')

# Usage limits. Absent on older Claude Code builds and on plans without them —
# every field defaults to empty and the segment is simply not rendered. "-1"
# stands for absent so a real 0% still prints.
LIM_5H=$(echo "$input"  | jq -r '.rate_limits.five_hour.used_percentage   // -1' | cut -d. -f1)
LIM_7D=$(echo "$input"  | jq -r '.rate_limits.seven_day.used_percentage   // -1' | cut -d. -f1)
LIM_SPEND=$(echo "$input" | jq -r '.rate_limits.spend_limit.used_percentage // -1' | cut -d. -f1)
RESET_5H=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // 0')
RESET_7D=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // 0')

# Compact "time until" for a reset epoch: 3h, 45m, or empty when unknown/past.
fmt_until() {
  local at="$1" now delta
  [ -n "$at" ] && [ "$at" != "0" ] && [ "$at" != "null" ] || { printf ''; return; }
  now=$(date +%s); delta=$(( at - now ))
  [ "$delta" -le 0 ] && { printf ''; return; }
  if   [ "$delta" -ge 86400 ]; then printf '%dd' $(( delta / 86400 ))
  elif [ "$delta" -ge 3600 ];  then printf '%dh' $(( delta / 3600 ))
  else printf '%dm' $(( delta / 60 )); fi
}

# --- Colors ---
C='\033[36m'; M='\033[35m'; G='\033[32m'; Y='\033[33m'; R='\033[31m'
D='\033[2m'; B='\033[1m'; Z='\033[0m'

# --- Pipeline state ---
# Artefacts dir: $ARTEFACTS_DIR, else the saved location, else .tlk.
# shellcheck source=../../shared/lifecycle/tools/artefacts-dir.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/shared/lifecycle/tools/artefacts-dir.sh"
kit_resolve_artefacts_dir "$PROJECT_DIR"
_art="${ARTEFACTS_DIR:-.tlk}"
case "$_art" in
  /*|?:*) AKT="$_art" ;;
  *)      AKT="$PROJECT_DIR/$_art" ;;
esac
ACTIVE_AGENT=""
SLUG=""
STAGE=""
FEAT_COUNT=0

if [ -d "$AKT" ]; then
  SESSION_STATE="$AKT/SESSION-STATE.md"

  if [ -f "$SESSION_STATE" ]; then
    sa=$(sed -n '/^## Active agent/{n;p;}' "$SESSION_STATE" 2>/dev/null || true)
    # "(none)" and the template's "_(none — …)_" both mean unset.
    if [ -n "$sa" ] && [[ ! "$sa" =~ ^_?\(none ]]; then
      [ -z "$ACTIVE_AGENT" ] && ACTIVE_AGENT="$sa"
    fi
    af=$(sed -n '/^## Active feature/{n;p;}' "$SESSION_STATE" 2>/dev/null || true)
    if [ -n "$af" ] && [[ ! "$af" =~ ^_?\(none ]]; then
      ACTIVE_FEATURE="$af"
    fi
  fi

  # Find the active feature's folder. session.sh records a slug ("f22-old"); a
  # folder name or a path also turns up. Resolve whichever it is — as a path, a
  # folder under features/, or the folder whose name ends in "-<slug>" — and
  # only with no match fall back to the newest folder (issue #44).
  FEAT_PATH=""
  af="${ACTIVE_FEATURE:-}"; af="${af%/}"
  if [ -n "$af" ]; then
    if [ -d "$af" ]; then FEAT_PATH="$af"
    elif [ -d "$PROJECT_DIR/$af" ]; then FEAT_PATH="$PROJECT_DIR/$af"
    elif [ -d "$AKT/features/$af" ]; then FEAT_PATH="$AKT/features/$af"
    else
      for d in "$AKT/features/"*-"$af"/; do [ -d "$d" ] && FEAT_PATH="${d%/}"; done   # last = newest date
    fi
  fi
  if [ -z "$FEAT_PATH" ] && [ -d "$AKT/features" ]; then
    FEAT_PATH=$(ls -1d "$AKT/features/"*/ 2>/dev/null | sort -r | head -1 || true)
  fi

  # Count active features
  if [ -d "$AKT/features" ]; then
    FEAT_COUNT=$(ls -1d "$AKT/features/"*/ 2>/dev/null | wc -l | tr -d ' ')
  fi

  # Determine pipeline stage from file presence
  if [ -n "$FEAT_PATH" ] && [ -d "$FEAT_PATH" ]; then
    SLUG=$(basename "$FEAT_PATH" | sed 's/^[0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}-//')
    if [ ! -f "$FEAT_PATH/spec.md" ] && { [ -f "$FEAT_PATH/adaptation.md" ] || [ -f "$FEAT_PATH/scorecard.md" ]; }; then
      # Designed by /patterns-adapting or /cli-designing: that design is the spec.
      if [ -f "$FEAT_PATH/tech-plan.md" ]; then STAGE="BUILD/QA"; else STAGE="ARCH"; fi
    elif [ ! -f "$FEAT_PATH/spec.md" ]; then STAGE="SPEC"
    elif [ ! -f "$FEAT_PATH/ux-design.md" ]; then STAGE="UX"
    elif [ ! -f "$FEAT_PATH/tech-plan.md" ]; then STAGE="ARCH"
    else STAGE="BUILD/QA"
    fi
  fi
fi

# === LINE 1: Compact always-visible bar ===
L1=""

# Agent
if [ -n "$ACTIVE_AGENT" ]; then
  L1="${C}@${ACTIVE_AGENT}${Z}"
else
  L1="${D}[${MODEL}]${Z}"
fi

# Feature + stage
if [ -n "$SLUG" ]; then
  L1="${L1} ${D}|${Z} ${M}${SLUG}${Z} ${D}[${STAGE}]${Z}"
fi

# Context bar (8-wide)
BAR_WIDTH=8
FILLED=$((PCT * BAR_WIDTH / 100))
EMPTY=$((BAR_WIDTH - FILLED))
if [ "$PCT" -lt 50 ]; then BAR_COLOR="$G"
elif [ "$PCT" -lt 80 ]; then BAR_COLOR="$Y"
else BAR_COLOR="$R"; fi
BAR=""
[ "$FILLED" -gt 0 ] && printf -v FILL "%${FILLED}s" && BAR="${BAR_COLOR}${FILL// /▓}"
[ "$EMPTY" -gt 0 ] && printf -v PAD "%${EMPTY}s" && BAR="${BAR}${D}${PAD// /░}"
BAR="${BAR}${Z}"

# Cost + lines
COST_FMT=$(printf '$%.2f' "$COST")
LINES_FMT="${G}+${LINES_ADD}${Z}/${R}-${LINES_DEL}${Z}"

L1="${L1} ${D}|${Z} ${BAR} ${PCT}% ${D}|${Z} ${COST_FMT} ${D}|${Z} ${LINES_FMT}"

# Usage limits — a pace badge, then one bar per window.
# The rules and thresholds live in pace.sh, shared with the coordinator:
#   ▲ speed-up · ● normal · ▼ slow-down · ■ stop   (suffix: the deciding window)
# Each window renders as `5h ▓▓▓░┆░░░ 30% ↻ 2h`: the fill is quota used, the ┆
# replaces the cell the elapsed share of the window falls into. Fill past the ┆
# means spending faster than straight-line pace. Inputs are the payload and the
# clock only.
NOW=$(date +%s)
PACE_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pace.sh"
PACE_MODE=""; PACE_WINDOW=""; PACE_T5=""; PACE_T7=""; PACE_S5=""; PACE_S7=""
if [ -f "$PACE_LIB" ]; then
  # shellcheck source=pace.sh
  PACE_LIB_ONLY=1 . "$PACE_LIB"
  pace_load_thresholds "$AKT/PROJECT.md"
  pace_decide "$LIM_5H" "$RESET_5H" "$LIM_7D" "$RESET_7D" "$NOW"
  # Hand the measurement to the coordinator (pace.sh --mode). Only this script
  # ever sees rate_limits, so the snapshot is the coordinator's one source.
  if [ -d "$AKT" ] && { [ "$LIM_5H" -ge 0 ] || [ "$LIM_7D" -ge 0 ]; }; then
    pace_write_snapshot "$AKT/usage.env" "$NOW" "$LIM_5H" "$RESET_5H" "$LIM_7D" "$RESET_7D" "$LIM_SPEND"
  fi
fi

BADGE=""
case "$PACE_MODE" in
  stop)      BADGE="${R}■ stop·${PACE_WINDOW}${Z}" ;;
  slow-down) BADGE="${Y}▼ slow-down·${PACE_WINDOW}${Z}" ;;
  speed-up)  BADGE="${G}▲ speed-up·${PACE_WINDOW}${Z}" ;;
  normal)    BADGE="${D}● normal${Z}" ;;
esac

# lim_bar USED ELAPSED COLOR — always 8 cells, same ▓/░ as the context bar. The fill
# rounds up to whole cells, so any use at all shows. When ELAPSED (0..100) is known,
# the cell it falls into is drawn as ┆ in place of its fill, so the width never
# changes. Style codes are emitted only where the style changes.
lim_bar() {
  local used="$1" elapsed="$2" col="$3" cells=8 full i mark=-1 out="" cur="" sty ch
  [ "$used" -gt 100 ] && used=100
  full=$(( (used * cells + 99) / 100 ))
  if [ -n "$elapsed" ]; then
    mark=$(( elapsed * cells / 100 )); [ "$mark" -ge "$cells" ] && mark=$(( cells - 1 ))
  fi
  for (( i = 0; i < cells; i++ )); do
    if   [ "$i" -eq "$mark" ]; then sty="$B"; ch="┆"
    elif [ "$i" -lt "$full" ]; then sty="$col"; ch="▓"
    else sty="$D"; ch="░"; fi
    [ "$cur" = "$sty" ] || out="${out}${Z}${sty}"; cur="$sty"
    out="${out}${ch}"
  done
  printf '%s' "${out}${Z}"
}

lim_seg() {  # lim_seg LABEL USED SURPLUS TIME_LEFT RESETS_AT — empty when the window is absent
  local lbl="$1" used="$2" surplus="$3" tleft="$4" at="$5" col until elapsed=""
  [ "$used" -ge 0 ] || return 0
  if   [ "$used" -ge 95 ]; then col="$R"
  elif [ -n "$surplus" ] && [ "$surplus" -lt -5 ]; then col="$Y"
  elif [ -n "$surplus" ]; then col="$G"
  elif [ "$used" -ge 80 ]; then col="$R"
  elif [ "$used" -ge 50 ]; then col="$Y"
  else col="$G"; fi
  [ -n "$tleft" ] && elapsed=$(( 100 - tleft ))
  printf '%s' "${lbl} $(lim_bar "$used" "$elapsed" "$col") ${col}${used}%${Z}"
  until=$(fmt_until "$at")
  [ -n "$until" ] && printf '%s' " ${D}↻ ${until}${Z}"
  return 0
}

LIM_SEGS=""
for _seg in "$BADGE" "$(lim_seg 5h "$LIM_5H" "$PACE_S5" "$PACE_T5" "$RESET_5H")" \
            "$(lim_seg 7d "$LIM_7D" "$PACE_S7" "$PACE_T7" "$RESET_7D")"; do
  [ -n "$_seg" ] && LIM_SEGS="${LIM_SEGS:+$LIM_SEGS ${D}|${Z} }${_seg}"
done
[ "$LIM_SPEND" -ge 50 ] && LIM_SEGS="${LIM_SEGS:+$LIM_SEGS ${D}|${Z} }$(lim_seg spend "$LIM_SPEND" "" "" 0)"
[ -n "$LIM_SEGS" ] && L1="${L1} ${D}|${Z} ${LIM_SEGS}"

echo -e "$L1"

# === LINE 2: Conditional alerts (only if something fires) ===
ALERTS=()

# --- Alert: usage limit running out ---
# Computed before the .tlk guard below: running out of quota matters whether or
# not this project has the kit installed.
# Line 1 carries the pace verdict; line 2 names every window that is actually
# tight, because "7d at 92%" and "5h at 85%" mean different things for the day.
for _lim in "5h:$LIM_5H:$RESET_5H" "7d:$LIM_7D:$RESET_7D" "spend:$LIM_SPEND:0"; do
  _lbl="${_lim%%:*}"; _rest="${_lim#*:}"; _pct="${_rest%%:*}"; _at="${_rest##*:}"
  [ "$_pct" -ge 80 ] 2>/dev/null || continue
  _until=$(fmt_until "$_at")
  _msg="${_lbl} limit ${_pct}%"
  [ -n "$_until" ] && _msg="${_msg} (resets ${_until})"
  if [ "$_pct" -ge 95 ]; then ALERTS+=("${R}${_msg}${Z}"); else ALERTS+=("${Y}${_msg}${Z}"); fi
done

render_alerts() {
  [ ${#ALERTS[@]} -gt 0 ] || return 0
  local line2="" i
  for i in "${!ALERTS[@]}"; do
    [ "$i" -gt 0 ] && line2="${line2} ${D}|${Z} "
    line2="${line2}${ALERTS[$i]}"
  done
  echo -e "${Y}⚠${Z} ${line2}"
}

# Everything below reads the kit's own state. Without .tlk there is none, so
# emit whatever limit alerts fired and stop.
if [ ! -d "$AKT" ]; then render_alerts; exit 0; fi

# --- Alert: kit setup left unfinished (next.sh) — only the cheap signals, no
# forks: work parked in .conflicts/ (a template change to bring into PROJECT.md,
# a kit update to merge) and a PROJECT.md still holding a required placeholder.
# `tlk next` prints the full prompt.
SETUP_LEFT=0
if [ -d "$AKT/.conflicts" ]; then
  shopt -s globstar nullglob dotglob
  for _c in "$AKT/.conflicts/"**/*.newkit "$AKT/.conflicts/"**/*.oldtemplate; do SETUP_LEFT=$((SETUP_LEFT + 1)); done
  shopt -u globstar nullglob dotglob
fi
if [ -f "$AKT/PROJECT.md" ]; then
  while IFS= read -r _l || [ -n "$_l" ]; do
    case "$_l" in
      "- **Test command:**"*"<"*|"- **Build command:**"*"<"*|"- **Version files:**"*"<"*) SETUP_LEFT=$((SETUP_LEFT + 1)); break ;;
    esac
  done < "$AKT/PROJECT.md"
fi
[ "$SETUP_LEFT" -gt 0 ] && ALERTS+=("${Y}setup: ${SETUP_LEFT} left → tlk next${Z}")

# --- Alert: Memory stale (SESSION-STATE.md > 24h) ---
if [ -f "$AKT/SESSION-STATE.md" ]; then
  if command -v stat &>/dev/null; then
    case "$(uname -s)" in
      Darwin*) MTIME=$(stat -f %m "$AKT/SESSION-STATE.md" 2>/dev/null || echo 0) ;;
      *)       MTIME=$(stat -c %Y "$AKT/SESSION-STATE.md" 2>/dev/null || echo 0) ;;
    esac
    NOW=$(date +%s)
    AGE_H=$(( (NOW - MTIME) / 3600 ))
    if [ "$AGE_H" -ge 24 ]; then
      AGE_D=$((AGE_H / 24))
      ALERTS+=("${Y}mem:stale ${AGE_D}d${Z}")
    fi
  fi
fi

# --- Alert: Feature stuck (handoff-log.md last entry > 48h) ---
if [ -n "$FEAT_PATH" ] && [ -d "$FEAT_PATH" ]; then
  HANDOFF="$FEAT_PATH/handoff-log.md"
  if [ -f "$HANDOFF" ]; then
    case "$(uname -s)" in
      Darwin*) HO_MTIME=$(stat -f %m "$HANDOFF" 2>/dev/null || echo 0) ;;
      *)       HO_MTIME=$(stat -c %Y "$HANDOFF" 2>/dev/null || echo 0) ;;
    esac
    HO_AGE_H=$(( ($(date +%s) - HO_MTIME) / 3600 ))
    if [ "$HO_AGE_H" -ge 48 ]; then
      HO_AGE_D=$((HO_AGE_H / 24))
      ALERTS+=("${R}${SLUG} STUCK ${HO_AGE_D}d${Z}")
    fi
  fi
fi

# --- Alert: Yaga investigation active ---
if [ -d "$AKT/debug" ]; then
  ACTIVE_INV=$(ls -1d "$AKT/debug/"*/ 2>/dev/null | sort -r | head -1 || true)
  if [ -n "$ACTIVE_INV" ] && [ -d "$ACTIVE_INV" ]; then
    # Determine phase from file state
    HYPO="$ACTIVE_INV/hypothesis.md"
    INST_LOG="$ACTIVE_INV/instrumentation-log.md"
    FINDINGS="$ACTIVE_INV/findings.md"

    YAGA_PHASE="hypothesize"
    if [ -f "$HYPO" ] && [ "$(wc -l < "$HYPO" 2>/dev/null)" -gt 5 ]; then
      YAGA_PHASE="instrument"
      if [ -f "$INST_LOG" ] && [ "$(wc -l < "$INST_LOG" 2>/dev/null)" -gt 3 ]; then
        YAGA_PHASE="observe"
      fi
      if [ -f "$FINDINGS" ] && [ "$(wc -l < "$FINDINGS" 2>/dev/null)" -gt 3 ]; then
        YAGA_PHASE="strip"
      fi
    fi
    ALERTS+=("${C}yaga:${YAGA_PHASE}${Z}")
  fi
fi

# --- Alert: artefact sync (tlk sync) — quiet while in sync; speaks up when a
# conflict, a held-back push or an unreachable remote needs the user. One read.
if [ -f "$AKT/.sync/state" ] && [ -d "$AKT/.git" ]; then
  IFS= read -r SYNC_STATE < "$AKT/.sync/state" || true
  case "${SYNC_STATE%% *}" in
    conflict*) ALERTS+=("${R}sync:conflict${Z}") ;;
    secrets)   ALERTS+=("${Y}sync:held${Z}") ;;
    offline|behind|error) ALERTS+=("${Y}sync:${SYNC_STATE%% *}${Z}") ;;
  esac
fi

# --- Alert: side-tasks — small tracked work outside any feature (issue #45) ---
# "ST: 2 open · 1 uncommitted": open/in-progress/blocked count as open, verified
# (Bagnik passed, Zlydni not yet) as uncommitted. Read with builtins — no forks.
if [ -d "$AKT/side-tasks" ]; then
  ST_OPEN=0; ST_UNCOMMITTED=0
  for st_brief in "$AKT/side-tasks/"*/brief.md; do
    [ -f "$st_brief" ] || continue
    while IFS= read -r st_line || [ -n "$st_line" ]; do
      case "$st_line" in
        "- **Status:** "*)
          case "${st_line#- \*\*Status:\*\* }" in
            open*|in-progress*|blocked*) ST_OPEN=$((ST_OPEN + 1)) ;;
            verified*)                   ST_UNCOMMITTED=$((ST_UNCOMMITTED + 1)) ;;
          esac
          break ;;
      esac
    done < "$st_brief"
  done
  if [ "$ST_OPEN" -gt 0 ] || [ "$ST_UNCOMMITTED" -gt 0 ]; then
    ST_BADGE="ST: ${ST_OPEN} open"
    [ "$ST_UNCOMMITTED" -gt 0 ] && ST_BADGE+=" · ${ST_UNCOMMITTED} uncommitted"
    ALERTS+=("${C}${ST_BADGE}${Z}")
  fi
fi

# --- Alert: Autoresearch ratchet status ---
RATCHET_LOG="$AKT/autoresearch/runs/ratchet.jsonl"
REJECTED_LOG="$AKT/autoresearch/runs/rejected.jsonl"
if [ -f "$RATCHET_LOG" ]; then
  ACCEPTED=$(wc -l < "$RATCHET_LOG" 2>/dev/null | tr -d ' ')
  REJECTED=0
  [ -f "$REJECTED_LOG" ] && REJECTED=$(wc -l < "$REJECTED_LOG" 2>/dev/null | tr -d ' ')
  GEN=$((ACCEPTED + REJECTED))
  # Get latest composite score
  SCORE=$(tail -1 "$RATCHET_LOG" 2>/dev/null | jq -r '.proposal_composite // empty' 2>/dev/null || true)
  if [ -n "$SCORE" ]; then
    SCORE_FMT=$(printf '%.2f' "$SCORE")
    ALERTS+=("${G}ratchet:gen${GEN} ↑${SCORE_FMT}${Z}")
  fi
fi

# --- Alert: Multiple active features ---
if [ "$FEAT_COUNT" -gt 1 ]; then
  ALERTS+=("${D}${FEAT_COUNT} feats${Z}")
fi

# Output line 2 only if alerts exist
render_alerts
