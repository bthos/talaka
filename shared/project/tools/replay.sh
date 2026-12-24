#!/usr/bin/env bash
# replay.sh — did the coordinator follow its own routing table? (#90)
#
# Replays a feature's handoff-log.md offline, with no model calls, against the
# Routing Table in PIPELINE.md. For every return entry it reads the step the
# coordinator launched next and compares it with what the table says for
# (worker, context, status). The table is read from the PIPELINE.md the project
# runs on, so the report follows the table you have, not a copy in this script.
#
# Usage (from the project root):
#   talaka/shared/project/tools/replay.sh <feature>         one feature: path or slug,
#                                                           active or archived
#   talaka/shared/project/tools/replay.sh --all             every archived feature, one line each
#   … [--tsv] [--table <PIPELINE.md>]
#   talaka/shared/project/tools/replay.sh --rows             the table as this script reads it
#   talaka/shared/project/tools/replay.sh --entries <log>    a log as this script reads it
#
# Each step gets one verdict:
#   ok           the next step is one the table names
#   stop         the table says STOP, and the log stopped: a [User] entry, a
#                coordinator STOP note, or nothing after it
#   no-stop      the table says STOP, and a worker ran without the user
#   judgement    the table leaves it to the coordinator (blocked, "continue where
#                the pipeline was", loop breaking, …) — reported, not judged
#   explained    not what the table says, but a [Coordinator] note in between
#                gives the reason (loop breaking, pace, the user asked)
#   recommended  not what the table says; the worker's Recommend: named it
#   deviation    not what the table says, and nothing in the log says why
#   open         the log ends while a next step is due (an active feature)
#   unknown      no table row for this (worker, context, status)
# Mokash runs in parallel and routes nowhere: its entries are not steps.
#
# --tsv prints: when, worker, context, status, verdict, next, expected, note.
# Exit 0 whatever the verdicts; 2 on bad usage. Needs bash and awk only.

set -euo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIT_DIR="$(cd "$SELF_DIR/../../.." && pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"
# shellcheck source=../../lifecycle/tools/artefacts-dir.sh
source "$KIT_DIR/shared/lifecycle/tools/artefacts-dir.sh"

TABLE="" TSV=false ALL=false FEATURE="" DUMP=""
while [ $# -gt 0 ]; do
  case "$1" in
    --table) TABLE="${2:-}"; shift 2 ;;
    --tsv)   TSV=true; shift ;;
    --all)   ALL=true; shift ;;
    --rows)  DUMP=rows; shift ;;
    --entries) DUMP=entries; FEATURE="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,34p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "replay: unknown arg: $1" >&2; exit 2 ;;
    *)  [ -z "$FEATURE" ] || { echo "replay: one feature at a time (or --all)" >&2; exit 2; }
        FEATURE="$1"; shift ;;
  esac
done
# A named feature wins over --all: `tlk replay <slug>` reaches here as --all <slug>.
[ -z "$FEATURE" ] || [ -n "$DUMP" ] || ALL=false
[ -n "$DUMP" ] || $ALL || [ -n "$FEATURE" ] || { echo "replay: name a feature, or --all (see --help)" >&2; exit 2; }

if [ -z "$TABLE" ]; then
  if [ -f "$ARTEFACTS/PIPELINE.md" ]; then TABLE="$ARTEFACTS/PIPELINE.md"
  else TABLE="$KIT_DIR/templates/PIPELINE.md.template"; fi
fi
[ -f "$TABLE" ] || { echo "replay: no routing table at $TABLE" >&2; exit 2; }

# ---------------------------------------------------------------------------
# The routing table → one TSV row per (worker, context, status):
#   worker  context  status  next(comma list)  flags(stop,recommend,judgement,nothing)
# Workers and next steps are bare lowercase names (`@bagnik` → bagnik,
# `/ux-designing` → ux-designing). `*` matches anything. Rows the user starts
# (`*(user asks)*`, a side-loop the user authorises) have no last worker and
# are left out: nothing in a log routes on them.
# ---------------------------------------------------------------------------
table_rows() {
  awk -F'|' '
    function trim(s) { gsub(/^[[:space:]]+|[[:space:]]+$/, "", s); return s }
    function clean(s) { gsub(/[*`]/, "", s); return trim(s) }
    function split_list(s, out,   n, i, parts) {
      n = split(s, parts, /[[:space:]]+\/[[:space:]]+/)
      for (i = 1; i <= n; i++) out[i] = trim(parts[i])
      return n
    }
    /^###[[:space:]]+Routing Table/ { on = 1; next }
    on && /^##/ { on = 0 }
    !on || !/^\|/ { next }
    /^\|[-[:space:]|]+\|[[:space:]]*$/ { next }
    {
      w = clean($2); c = clean($3); s = clean($4); nx = $5; st = $6
      if (w == "Last worker") next
      if (w ~ /^\(none/) w = "none"
      else if (w ~ /^\(/) next
      sub(/[[:space:]]*\(.*$/, "", w)
      w = tolower(w); if (w == "any worker") w = "*"
      c = tolower(c); sub(/[[:space:]]*\(.*$/, "", c); if (c == "any" || c == "—" || c == "") c = "*"
      s = tolower(s); if (s == "any" || s == "—" || s == "") s = "*"
      flags = ""
      if (st ~ /STOP/) flags = flags "stop,"
      if (nx ~ /Recommend:/) flags = flags "recommend,"
      if (nx ~ /continue where|Blockers|Check \*promotion|whose decision/) flags = flags "judgement,"
      next_s = ""; rest = nx
      while (match(rest, /`[@\/][a-z][a-z0-9-]*/)) {
        tok = substr(rest, RSTART + 2, RLENGTH - 2); rest = substr(rest, RSTART + RLENGTH)
        if (index("," next_s ",", "," tok ",") == 0) next_s = next_s (next_s == "" ? "" : ",") tok
      }
      # "on a T1 feature, the lenses challenge first" names a step in prose.
      if (nx ~ /lenses challenge/ && index("," next_s ",", ",assumptions-challenging,") == 0)
        next_s = next_s (next_s == "" ? "" : ",") "assumptions-challenging"
      if (next_s == "" && flags !~ /stop|recommend|judgement/) flags = flags "nothing,"
      sub(/,$/, "", flags)
      nw = split_list(w, W); nc = split_list(c, C); ns = split_list(s, S)
      for (i = 1; i <= nw; i++) for (j = 1; j <= nc; j++) for (k = 1; k <= ns; k++)
        print W[i] "\t" C[j] "\t" S[k] "\t" next_s "\t" flags
    }
  ' "$TABLE"
}

# ---------------------------------------------------------------------------
# A handoff-log → one line per entry, fields split by \037 (a tab is IFS
# whitespace to `read`, which would merge the empty fields):
#   kind(return|progress|note)  when  worker  context  status  recommend  result
# The header rules are the ones feature-status.sh --waiting and the dashboard
# use: `## <date> <time> <Worker> → Coordinator [context] <status>` for a
# return, `## <date> <time> <Worker> [context] progress` for progress, and any
# other `[Coordinator] …` header is a coordinator note.
# ---------------------------------------------------------------------------
log_entries() {
  awk -v US=$'\037' '
    function norm(s) { gsub(/[][@\/]/, "", s); return tolower(s) }
    function flush() {
      if (kind != "") {
        if (kind == "return" && st == "done" && res ~ /(^|[^A-Za-z])PASS([^A-Za-z]|$)/) st = "pass"
        if (kind == "return" && st == "done" && res ~ /(^|[^A-Za-z])FAIL([^A-Za-z]|$)/) st = "fail"
        gsub(/\t/, " ", rec); gsub(/\t/, " ", res); gsub(/\t/, " ", note)
        print kind US when US who US ctx US st US rec US (kind == "note" ? note : res)
      }
      kind = ""
    }
    /^##[[:space:]]/ {
      flush()
      h = $0; sub(/^##[[:space:]]+/, "", h)
      when = ""
      if (match(h, /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9][ T][0-9]?[0-9]:[0-9][0-9]/)) { when = substr(h, 1, RLENGTH); h = substr(h, RLENGTH + 1) }
      else if (match(h, /^[0-9]?[0-9]:[0-9][0-9]/)) { when = substr(h, 1, RLENGTH); h = substr(h, RLENGTH + 1) }
      sub(/^[[:space:]]+/, "", h)
      rec = ""; res = ""; note = ""; ctx = ""; st = ""
      if (index(h, "→") && h ~ /→[[:space:]]*Coordinator/) {
        kind = "return"; who = h; sub(/[[:space:]]*→.*/, "", who); who = norm(who)
        rest = h; sub(/^.*→[[:space:]]*Coordinator[[:space:]]*/, "", rest)
        if (match(rest, /^\[[^]]*\]/)) { ctx = substr(rest, 2, RLENGTH - 2); rest = substr(rest, RLENGTH + 1) }
        st = rest; gsub(/[][]/, "", st); gsub(/^[[:space:]]+|[[:space:]]+$/, "", st); st = tolower(st)
        ctx = tolower(ctx)
      } else {
        who = h; sub(/[[:space:]].*/, "", who); who = norm(who)
        rest = h; sub(/^[^[:space:]]+[[:space:]]*/, "", rest)
        if (who == "coordinator" && rest !~ /progress[[:space:]]*$/) { kind = "note"; note = rest }
        else if (rest ~ /progress[[:space:]]*$/) {
          kind = "progress"
          if (match(rest, /\[[^]]*\]/)) ctx = tolower(substr(rest, RSTART + 1, RLENGTH - 2))
        }
      }
      next
    }
    kind == "return" && /^[[:space:]]*Recommend[[:space:]]*:/ { rec = $0; sub(/^[[:space:]]*Recommend[[:space:]]*:[[:space:]]*/, "", rec); next }
    kind != "" && /^[[:space:]]*Result[[:space:]]*:/ { res = $0; sub(/^[[:space:]]*Result[[:space:]]*:[[:space:]]*/, "", res); next }
    END { flush() }
  ' "$1"
}

# First @agent or /skill named in a Recommend: line, as a bare name.
rec_target() {
  local r="$1" t
  case "$r" in [Ss][Tt][Oo][Pp]*) echo STOP; return ;; [Ee][Nn][Dd]*) echo END; return ;; esac
  t=$(printf '%s' "$r" | grep -oE '[@/][a-z][a-z0-9-]*' | head -n 1 || true)
  printf '%s' "${t#?}"
}

in_list() { case ",$2," in *",$1,"*) return 0 ;; esac; return 1; }

if [ "$DUMP" = entries ]; then log_entries "$FEATURE" | tr '\037' '\t'; exit 0; fi
TABLE_TSV=$(table_rows)
if [ "$DUMP" = rows ]; then printf '%s\n' "$TABLE_TSV"; exit 0; fi

# lookup WORKER CONTEXT STATUS → "next<TAB>flags" from the most specific rows
# (named worker before `*`), every matching row merged.
lookup() {
  local w="$1" c="$2" s="$3" pass
  for pass in exact any; do
    local out
    out=$(awk -F'\t' -v w="$w" -v c="$c" -v s="$s" -v pass="$pass" '
      (pass == "exact" ? $1 == w : $1 == "*") && ($2 == c || $2 == "*") && ($3 == s || $3 == "*") {
        n = split($4, a, ","); for (i = 1; i <= n; i++) if (a[i] != "" && !(a[i] in seen)) { seen[a[i]]; nx = nx (nx == "" ? "" : ",") a[i] }
        m = split($5, b, ","); for (i = 1; i <= m; i++) if (b[i] != "" && !(b[i] in fl)) { fl[b[i]]; f = f (f == "" ? "" : ",") b[i] }
        hit = 1
      }
      END { if (hit) print nx "\t" f }' <<<"$TABLE_TSV")
    if [ -n "$out" ]; then printf '%s' "$out"; return 0; fi
  done
  return 1
}

# replay_log LOG — prints the step TSV for one log.
replay_log() {
  local log="$1" entries n i
  entries=$(log_entries "$log")
  [ -n "$entries" ] || return 0
  local -a K W WH C S R RS
  n=0
  while IFS=$'\037' read -r k wh w c s r rs; do
    K[n]=$k; WH[n]=$wh; W[n]=$w; C[n]=$c; S[n]=$s; R[n]=$r; RS[n]=$rs; n=$((n + 1))
  done <<<"$entries"

  for ((i = 0; i < n; i++)); do
    [ "${K[i]}" = return ] || continue
    [ "${W[i]}" = mokash ] && continue
    local w="${W[i]}" c="${C[i]}" s="${S[i]}" hit nxt flags verdict note="" actual="" j stopped=false explain=""
    if ! hit=$(lookup "$w" "$c" "$s"); then
      printf '%s\t%s\t%s\t%s\tunknown\t\t\tno table row\n' "${WH[i]}" "$w" "$c" "$s"; continue
    fi
    nxt=${hit%%$'\t'*}; flags=${hit#*$'\t'}
    # The next step: the first worker after this entry that is not Mokash or
    # the coordinator. A [User] entry or a coordinator STOP note before it is a stop.
    for ((j = i + 1; j < n; j++)); do
      case "${W[j]}" in
        mokash) continue ;;
        coordinator)
          if [ "${K[j]}" = note ]; then
            explain="${RS[j]}"
            case "${RS[j]}" in [Ss][Tt][Oo][Pp]*) stopped=true ;; esac
          fi
          continue ;;
        user) stopped=true; actual=user; break ;;
        *) actual="${W[j]}"; break ;;
      esac
    done
    local rec; rec=$(rec_target "${R[i]}")
    if in_list stop "$flags"; then
      if [ -z "$actual" ] || $stopped; then verdict=stop
      else verdict=no-stop; note="${actual} ran without a stop"; fi
    elif [ -z "$actual" ]; then
      if in_list nothing "$flags" || [ "$rec" = END ] || [ "$rec" = STOP ]; then verdict=ok
      else verdict=open; fi
      $stopped && verdict=stop
    elif [ "$actual" = user ]; then
      verdict=stop
    elif in_list "$actual" "$nxt"; then verdict=ok
    elif in_list recommend "$flags" && [ "$actual" = "$rec" ]; then verdict=ok
    elif in_list judgement "$flags"; then verdict=judgement
    elif [ -n "$explain" ]; then verdict=explained; note="$explain"
    elif [ -n "$rec" ] && [ "$actual" = "$rec" ]; then verdict=recommended; note="Recommend: ${R[i]}"
    elif [ "$s" = blocked ]; then verdict=judgement
    else verdict=deviation
    fi
    if [ "$verdict" = ok ] && [ "$s" = blocked ]; then verdict=judgement; fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "${WH[i]}" "$w" "$c" "$s" "$verdict" "$actual" "${nxt:--}" "$note"
  done
}

# A feature path or slug → its folder (active first, then archived).
feature_dir() {
  local f="$1" d r
  [ -f "$f/handoff-log.md" ] && { printf '%s' "${f%/}"; return 0; }
  for r in $KIT_WORK_ROOTS; do
    for d in "$ARTEFACTS/$r/$f" "$ARTEFACTS/archive/$r/$f"; do
      [ -f "$d/handoff-log.md" ] && { printf '%s' "${d%/}"; return 0; }
    done
  done
  return 1
}

summary() {  # summary <steps TSV> → "N steps · a ok · …"
  awk -F'\t' 'NF { n++; v[$5]++ }
    END {
      if (!n) { print "no routing steps"; exit }
      out = n " step" (n == 1 ? "" : "s")
      split("ok stop judgement explained recommended deviation no-stop open unknown", order, " ")
      for (i = 1; i <= 9; i++) if (v[order[i]]) out = out " · " v[order[i]] " " order[i]
      print out
    }' <<<"$1"
}

symbol() {
  case "$1" in
    ok) echo "✓" ;; stop) echo "■" ;; judgement) echo "~" ;; explained) echo "≈" ;;
    recommended) echo "↪" ;; open) echo "…" ;; *) echo "✗" ;;
  esac
}

if $ALL; then
  shopt -s nullglob
  dirs=( "$ARTEFACTS"/archive/features/*/ )
  [ ${#dirs[@]} -gt 0 ] || { $TSV || echo "No archived features in $ARTEFACTS/archive/features."; exit 0; }
  for d in "${dirs[@]}"; do
    d=${d%/}; [ -f "$d/handoff-log.md" ] || continue
    steps=$(replay_log "$d/handoff-log.md")
    if $TSV; then
      [ -z "$steps" ] || while IFS= read -r l; do printf '%s\t%s\n' "${d##*/}" "$l"; done <<<"$steps"
    else
      printf '%s  %s\n' "${d##*/}" "$(summary "$steps")"
    fi
  done
  exit 0
fi

dir=$(feature_dir "$FEATURE") || { echo "replay: no handoff-log.md for '$FEATURE'" >&2; exit 2; }
steps=$(replay_log "$dir/handoff-log.md")
if $TSV; then [ -z "$steps" ] || printf '%s\n' "$steps"; exit 0; fi

echo "Replay of ${dir##*/} against ${TABLE#"$PWD"/}"
if [ -z "$steps" ]; then echo "  no return entries yet"; exit 0; fi
while IFS= read -r row; do
  IFS=$'\037' read -r when w c s verdict actual expected note <<<"${row//$'\t'/$'\037'}"
  line="  $(symbol "$verdict") ${when:-?}  $w [$c] $s → ${actual:-(end of log)}"
  case "$verdict" in
    ok|stop) ;;
    *) line="$line  — $verdict${expected:+; table: ${expected//,/ or }}${note:+; $note}" ;;
  esac
  printf '%s\n' "$line"
done <<<"$steps"
echo "Conformance: $(summary "$steps")"
