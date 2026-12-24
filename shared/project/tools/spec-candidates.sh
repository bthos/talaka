#!/usr/bin/env bash
# spec-candidates.sh — which other specs may a new spec contradict? (#95)
#
#   talaka/shared/project/tools/spec-candidates.sh <feature> [--last N] [--tsv]
#
# <feature>  the feature's folder, its slug, or a path to its spec.md
# --last N   archived features to look at, newest first (default 15); open
#            features are always looked at
# --tsv      spec path <TAB> open|archived <TAB> score <TAB> shared terms
#
# Prints up to five specs that talk about the same things as this one, closest
# first, with the terms they share. It only gathers: whether two specs give the
# same thing different rules is for the reader (/requirements-eliciting) to
# judge. No output means nothing overlaps.
#
# A term is a `code span`, a file path, or a word of four letters or more.
# Spans and paths count three, words one; a candidate needs a score of 3. Words
# of the spec skeleton, common words, and words found in more than half of the
# specs (from four specs up) do not count.
#
# Exit codes: 0 done, with or without candidates · 2 usage, or no such spec.
# Needs bash and awk only.

set -euo pipefail

ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"; ARTEFACTS="${ARTEFACTS%/}"
FEATURE="" LAST=15 TSV=false
while [ $# -gt 0 ]; do
  case "$1" in
    --last)    LAST="${2:-}"; shift; [ $# -eq 0 ] || shift ;;
    --tsv)     TSV=true; shift ;;
    -h|--help) sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)        echo "spec-candidates: unknown option: $1" >&2; exit 2 ;;
    *)         FEATURE="${1%/}"; shift ;;
  esac
done
case "$LAST" in ''|*[!0-9]*) echo "spec-candidates: --last takes a whole number" >&2; exit 2 ;; esac
[ -n "$FEATURE" ] || { echo "spec-candidates: name a feature (see --help)" >&2; exit 2; }

self=""
for c in "$FEATURE" "$FEATURE/spec.md" "$ARTEFACTS/features/$FEATURE/spec.md" "$ARTEFACTS"/features/*-"$FEATURE"/spec.md; do
  [ -f "$c" ] && { self="$c"; break; }
done
[ -n "$self" ] || { echo "spec-candidates: no spec.md for '$FEATURE'" >&2; exit 2; }

others=()
for c in "$ARTEFACTS"/features/*/spec.md; do
  [ -f "$c" ] && ! [ "$c" -ef "$self" ] && others+=("$c")
done
# Folder names start with the date, so the glob's order reversed is newest first.
archived=("$ARTEFACTS"/archive/features/*/spec.md)
for ((i = ${#archived[@]} - 1, n = 0; i >= 0 && n < LAST; i--)); do
  [ -f "${archived[i]}" ] || continue
  others+=("${archived[i]}"); n=$((n + 1))
done
[ ${#others[@]} -gt 0 ] || exit 0

# Bytes, not characters: in a UTF-8 locale gawk rejects the \200-\377 ranges below.
LC_ALL=C awk -v tsv="$TSV" '
  BEGIN {
    n = split("about above after again against also always another because been before being below between both cannot could does done down each either else every from have having here into just like made make many more most much must need never none only other over same shall should some such than that their them then there these they this those through under until upon user users using very want were what when where which while will with within without would your " \
              "acceptance architecture criteria criterion decision decisions deferred dependencies depends docs documentation feature implications know known list open paragraph question questions spec storage surface summary test tests tier appear", w, " ")
    for (i = 1; i <= n; i++) stop[w[i]] = 1
  }
  function term(t, weight) {
    if (t == "" || (FILENAME SUBSEP t) in has) return
    has[FILENAME, t] = 1; df[t]++; wt[t] = weight
    if (FILENAME == ARGV[1]) mine[++m] = t
  }
  FNR == 1 { files++; code = 0; comment = 0 }
  { sub(/\r$/, "") }
  /^```/ { code = !code; next }
  code || /^#+ / && FNR > 1 { next }
  /<!--/ { comment = 1 }
  comment { if (/-->/) comment = 0; next }
  {
    line = $0
    while (match(line, /`[^`]+`/)) {
      t = tolower(substr(line, RSTART + 1, RLENGTH - 2))
      if (length(t) > 2) term(t, 3)
      line = substr(line, 1, RSTART - 1) " " substr(line, RSTART + RLENGTH)
    }
    k = split(line, w, /[ \t]+/)
    for (i = 1; i <= k; i++) {
      t = tolower(w[i])
      gsub(/^[^a-z0-9_.\/\200-\377]+|[^a-z0-9_\/\200-\377]+$/, "", t)
      if (t ~ /^[a-z0-9_.-]*\/[a-z0-9_.\/-]*\.[a-z0-9]+$/) { term(t, 3); continue }
      kk = split(t, p, /[^a-z0-9_\200-\377]+/)
      for (j = 1; j <= kk; j++) {
        t = p[j]
        if (length(t) < 4 || t in stop || t ~ /^[0-9]+$/) continue
        if (length(t) > 4 && t ~ /[^s]s$/) t = substr(t, 1, length(t) - 1)
        if (!(t in stop)) term(t, 1)
      }
    }
  }
  END {
    for (a = 2; a < ARGC; a++) {
      f = ARGV[a]; score[f] = 0; shared[f] = ""
      for (pass = 3; pass >= 1; pass -= 2) for (i = 1; i <= m; i++) {
        t = mine[i]
        if (wt[t] != pass || !((f SUBSEP t) in has)) continue
        if (pass == 1 && files >= 4 && df[t] * 2 > files) continue
        score[f] += pass
        if (++cnt[f] <= 8) shared[f] = shared[f] (shared[f] == "" ? "" : ", ") t
      }
    }
    for (r = 0; r < 5; r++) {
      best = ""
      for (a = 2; a < ARGC; a++) if (score[ARGV[a]] >= 3 && (best == "" || score[ARGV[a]] > score[best])) best = ARGV[a]
      if (best == "") break
      state = best ~ /\/archive\// ? "archived" : "open"
      if (tsv == "true") printf "%s\t%s\t%d\t%s\n", best, state, score[best], shared[best]
      else printf "%s (%s) — shares: %s%s\n", best, state, shared[best], (cnt[best] > 8 ? ", …" : "")
      score[best] = 0
    }
  }
' "$self" "${others[@]}"
