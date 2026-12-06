#!/usr/bin/env bash
# diet.sh — context diet: what the project carries and never uses (#99)
#
# Two lists, for you to decide on. Nothing is removed.
#
#   Never invoked   skills in .claude/skills/ and agents in .claude/agents/
#                   with no run in the window: no row in
#                   .tlk/autoresearch/runs/cost.jsonl and no call in this
#                   project's Claude Code transcripts (a Skill call, a subagent
#                   launch or a /slash command).
#   Never returned  curated memory entries (L3: preferences, system, projects,
#                   decisions) that no memory search returned in the window,
#                   from the hit log memory/tools/search.sh keeps
#                   (.tlk/memory/search-hits.tsv).
#
# The window is the last N features (active and archived, by the date in their
# folder name): it starts on the day the oldest of them was opened. Counting
# features rather than days keeps a quiet month from making everything look dead.
#
# What it saves is small: Claude Code keeps only a skill's description in
# context until the skill runs. The list is worth more as a map of the kit parts
# your project never reaches.
#
# Without transcripts (another harness, or Claude Code's 30-day cleanup) a skill
# that records no metrics of its own cannot be told apart from an unused one:
# those are listed as "unknown", not as unused.
#
# Usage (from the project root):
#   talaka/shared/project/tools/diet.sh [--features N] [--json]
#   … [--transcripts DIR]   read transcripts from DIR instead of finding them
#   … [--no-transcripts]
#
# Default N: 10. Exit 0 with a report; 2 on bad usage. Needs bash, awk, sed, grep.

set -euo pipefail

ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"
N=10 JSON=false TR_DIR="" USE_TR=true
while [ $# -gt 0 ]; do
  case "$1" in
    --features) N="${2:-}"; shift 2 ;;
    --json) JSON=true; shift ;;
    --transcripts) TR_DIR="${2:-}"; shift 2 ;;
    --no-transcripts) USE_TR=false; shift ;;
    -h|--help) sed -n '2,33p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "diet: unknown arg: $1" >&2; exit 2 ;;
  esac
done
case "$N" in ''|*[!0-9]*|0) echo "diet: --features takes a number above 0" >&2; exit 2 ;; esac

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# ---------------------------------------------------------------------------
# Window: the last N features by the date their folder name starts with.
# ---------------------------------------------------------------------------
shopt -s nullglob
feats=()
for d in "$ARTEFACTS"/features/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-*/ \
         "$ARTEFACTS"/archive/features/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-*/; do
  d=${d%/}; feats+=("${d##*/}")
done
shopt -u nullglob
SINCE="" NFEAT=0
if [ ${#feats[@]} -gt 0 ]; then
  printf '%s\n' "${feats[@]}" | sort -u | tail -n "$N" > "$TMP/feats"
  NFEAT=$(wc -l < "$TMP/feats"); NFEAT=${NFEAT// /}
  SINCE=$(head -n1 "$TMP/feats" | cut -c1-10)
fi
SINCE_TS="${SINCE:+${SINCE}T00:00:00Z}"   # "" = all of history

# ---------------------------------------------------------------------------
# Installed skills and agents.
# ---------------------------------------------------------------------------
: > "$TMP/installed"   # kind<TAB>name<TAB>records-metrics(yes|no)
shopt -s nullglob
for f in .claude/skills/*/SKILL.md; do
  name=${f%/SKILL.md}; name=${name##*/}
  rm_="no"; grep -q 'record-metrics' "$f" 2>/dev/null && rm_="yes"
  printf 'skill\t%s\t%s\n' "$name" "$rm_" >> "$TMP/installed"
done
for f in .claude/agents/*.md; do
  name=${f##*/}; name=${name%.md}
  rm_="no"; grep -q 'record-metrics' "$f" 2>/dev/null && rm_="yes"
  printf 'agent\t%s\t%s\n' "$name" "$rm_" >> "$TMP/installed"
done
shopt -u nullglob

# ---------------------------------------------------------------------------
# Evidence 1: cost rows in the window.
# ---------------------------------------------------------------------------
: > "$TMP/used"
COST_ROWS=0
COST="$ARTEFACTS/autoresearch/runs/cost.jsonl"
if [ -f "$COST" ]; then
  awk -v since="$SINCE_TS" '
    {
      ts = ""; ag = ""
      if (match($0, /"ts":"[^"]*"/))    ts = substr($0, RSTART + 6, RLENGTH - 7)
      if (match($0, /"agent":"[^"]*"/)) ag = substr($0, RSTART + 9, RLENGTH - 10)
      if (ag == "" || (since != "" && ts < since)) next
      print ag
    }' "$COST" > "$TMP/cost-agents"
  COST_ROWS=$(wc -l < "$TMP/cost-agents"); COST_ROWS=${COST_ROWS// /}
  cat "$TMP/cost-agents" >> "$TMP/used"
fi

# ---------------------------------------------------------------------------
# Evidence 2: Claude Code transcripts for this project, touched in the window.
# ---------------------------------------------------------------------------
_epoch() {  # YYYY-MM-DD → epoch (GNU, then BSD)
  date -u -d "$1" +%s 2>/dev/null || date -u -j -f '%Y-%m-%d' "$1" +%s 2>/dev/null || echo 0
}
TRANSCRIPTS=0
if $USE_TR; then
  if [ -z "$TR_DIR" ]; then
    # Claude Code names the folder after the project path, every
    # non-alphanumeric character turned into "-" (C:\Users\me → C--Users-me).
    src=$(pwd)
    case "$src" in
      /[A-Za-z]/*) src="$(printf '%s' "${src:1:1}" | tr '[:lower:]' '[:upper:]'):${src:2}" ;;
    esac
    TR_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/$(printf '%s' "$src" | sed 's/[^A-Za-z0-9]/-/g')"
  fi
  if [ -d "$TR_DIR" ]; then
    age=()
    if [ -n "$SINCE" ]; then
      se=$(_epoch "$SINCE")
      [ "$se" -gt 0 ] && age=(-mtime "-$(( ( $(date +%s) - se ) / 86400 + 1 ))")
    fi
    find "$TR_DIR" -type f -name '*.jsonl' ${age[@]+"${age[@]}"} > "$TMP/tr" 2>/dev/null || true
    TRANSCRIPTS=$(wc -l < "$TMP/tr"); TRANSCRIPTS=${TRANSCRIPTS// /}
    if [ "$TRANSCRIPTS" -gt 0 ]; then
      while IFS= read -r t; do
        grep -h '"name":"Skill"' "$t" 2>/dev/null | grep -o '"skill":"[^"]*"' | sed 's/^"skill":"//; s/"$//' || true
        grep -ho '"subagent_type":"[^"]*"' "$t" 2>/dev/null | sed 's/^"subagent_type":"//; s/"$//' || true
        grep -ho '<command-name>/[^<]*</command-name>' "$t" 2>/dev/null \
          | sed 's:^<command-name>/::; s:</command-name>$::' || true
      done < "$TMP/tr" | sed 's/^.*://' >> "$TMP/used"   # plugin:skill → skill
    fi
  fi
fi

sort -u "$TMP/used" -o "$TMP/used"
: > "$TMP/unused"; : > "$TMP/unknown"
INSTALLED=0
while IFS=$'\t' read -r kind name rec; do
  INSTALLED=$((INSTALLED + 1))
  grep -qxF -- "$name" "$TMP/used" && continue
  if [ "$TRANSCRIPTS" -gt 0 ] || [ "$rec" = yes ]; then
    printf '%s\t%s\t%s\n' "$kind" "$name" "$rec" >> "$TMP/unused"
  else
    printf '%s\t%s\t%s\n' "$kind" "$name" "$rec" >> "$TMP/unknown"
  fi
done < "$TMP/installed"

# ---------------------------------------------------------------------------
# Memory: curated entries no search returned in the window.
# ---------------------------------------------------------------------------
: > "$TMP/l3"   # id<TAB>decided<TAB>file<TAB>text
for f in preferences system projects decisions; do
  p="$ARTEFACTS/memory/$f.md"
  [ -f "$p" ] || continue
  awk -v file="$f.md" '
    function out() { if (id != "") { gsub(/\t/, " ", txt); print id "\t" dec "\t" file "\t" txt }; id = ""; dec = ""; txt = ""; intext = 0 }
    /^- id: mem_/ { out(); id = $3; next }
    id == "" { next }
    /^- / || /^#/ { out(); next }
    /^  decided:/ { dec = $2; next }
    /^  text: *\|/ { intext = 1; next }
    /^  text:/ { t = $0; sub(/^  text: */, "", t); txt = t; next }
    intext && txt == "" && /^    *[^ ]/ { t = $0; sub(/^ */, "", t); txt = t; next }
    END { out() }' "$p" >> "$TMP/l3"
done
L3_TOTAL=$(wc -l < "$TMP/l3"); L3_TOTAL=${L3_TOTAL// /}
SEARCHES=0
: > "$TMP/returned"
HITS="$ARTEFACTS/memory/search-hits.tsv"
if [ -f "$HITS" ]; then
  awk -F '\t' -v since="$SINCE_TS" -v out="$TMP/returned" '
    since == "" || $1 >= since { n++; k = split($2, a, " "); for (i = 1; i <= k; i++) print a[i] > out }
    END { print n + 0 }' "$HITS" > "$TMP/nsearch"
  SEARCHES=$(cat "$TMP/nsearch")
fi
sort -u "$TMP/returned" -o "$TMP/returned"
: > "$TMP/unreturned"
if [ "$SEARCHES" -gt 0 ]; then
  while IFS=$'\t' read -r id dec file txt; do
    grep -qxF -- "$id" "$TMP/returned" || printf '%s\t%s\t%s\t%s\n' "$id" "$dec" "$file" "$txt" >> "$TMP/unreturned"
  done < "$TMP/l3"
  sort -t $'\t' -k2,2 "$TMP/unreturned" -o "$TMP/unreturned"
fi

count() { local n; n=$(wc -l < "$1"); printf '%s' "${n// /}"; }

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------
if $JSON; then
  js() { local s=$1; s=${s//\\/\\\\}; s=${s//\"/\\\"}; printf '"%s"' "$s"; }
  list3() {  # kind name rec → objects
    local first=true kind name rec
    while IFS=$'\t' read -r kind name rec; do
      $first || printf ','; first=false
      printf '{"kind":%s,"name":%s,"records_metrics":%s}' "$(js "$kind")" "$(js "$name")" "$([ "$rec" = yes ] && echo true || echo false)"
    done < "$1"
  }
  printf '{"window":{"features":%s,"since":%s},' "$NFEAT" "$([ -n "$SINCE" ] && js "$SINCE" || echo null)"
  printf '"evidence":{"cost_rows":%s,"transcripts":%s,"searches":%s},' "$COST_ROWS" "$TRANSCRIPTS" "$SEARCHES"
  printf '"installed":%s,"unused":[' "$INSTALLED"; list3 "$TMP/unused"
  printf '],"unknown":['; list3 "$TMP/unknown"
  printf '],"memory":{"curated":%s,"unreturned":[' "$L3_TOTAL"
  first=true
  while IFS=$'\t' read -r id dec file txt; do
    $first || printf ','; first=false
    printf '{"id":%s,"decided":%s,"file":%s,"text":%s}' "$(js "$id")" "$(js "$dec")" "$(js "$file")" "$(js "$txt")"
  done < "$TMP/unreturned"
  printf ']}}\n'
  exit 0
fi

if [ -n "$SINCE" ]; then
  echo "Context diet — the last $NFEAT feature(s), since $SINCE"
else
  echo "Context diet — all history (no features yet)"
fi
echo "Evidence: $COST_ROWS cost row(s), $TRANSCRIPTS transcript(s), $SEARCHES memory search(es)"
echo

echo "Never invoked — $(count "$TMP/unused") of $INSTALLED installed skills and agents"
if [ "$INSTALLED" -eq 0 ]; then
  echo "  Nothing installed under .claude/skills/ or .claude/agents/."
elif [ -s "$TMP/unused" ]; then
  while IFS=$'\t' read -r kind name rec; do
    printf '  %-6s %s\n' "$kind" "$name"
  done < "$TMP/unused"
else
  echo "  None: every one ran at least once."
fi
if [ -s "$TMP/unknown" ]; then
  echo
  echo "Unknown — $(count "$TMP/unknown"): no transcripts to look in, and they record no metrics of their own"
  while IFS=$'\t' read -r kind name rec; do
    printf '  %-6s %s\n' "$kind" "$name"
  done < "$TMP/unknown"
fi
echo

if [ "$SEARCHES" -eq 0 ]; then
  echo "Curated memory: no searches logged in the window, so nothing to say yet."
  echo "  memory/tools/search.sh logs what it returns to $HITS."
else
  echo "Curated memory (L3) no search returned — $(count "$TMP/unreturned") of $L3_TOTAL"
  while IFS=$'\t' read -r id dec file txt; do
    [ ${#txt} -gt 70 ] && txt="${txt:0:69}…"
    printf '  %s  %-10s  %-15s %s\n' "$id" "${dec:--}" "$file" "$txt"
  done < "$TMP/unreturned"
fi
echo
echo "Nothing is removed. A skill costs one description line until it runs; an entry"
echo "no search returns may still be read through MEMORY.md. Drop what you recognise as dead."
