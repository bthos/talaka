#!/usr/bin/env bash
# Why is it like this? The history of a decision, from what the kit wrote down.
#
# Walks the curated memory (L3) for entries about <what>: an entity, a file, a
# word in the fact, or a mem_ id. Each match is shown with its whole
# supersedes chain, newest first: when each version was decided, by which
# feature (source), and what it replaced. Then the archived features whose
# handoff-logs mention <what> in a Result: or Why: line, so the reasoning
# around a decision is one command away.
#
# Usage (from the project root):
#   memory/tools/why.sh <what>           # e.g. why.sh auth · why.sh src/session.ts · why.sh mem_1a2b3c4d
#   memory/tools/why.sh <what> --logs N  # at most N log lines (default 10; 0 = none)
#   memory/tools/why.sh                  # the most recent supersessions
#   tlk why <what>
#
# Read-only. Nothing logged means nothing to show: it says so instead of
# guessing. Override the artefacts directory with $ARTEFACTS_DIR.
#
# Exit codes: 0 found something · 1 found nothing · 2 bad arguments.

set -euo pipefail

ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"
MEM_DIR="$ARTEFACTS/memory"
WHAT="" LOGS=10
while [ $# -gt 0 ]; do
  case "$1" in
    --logs)    LOGS="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)        echo "why: unknown option $1" >&2; exit 2 ;;
    *)         WHAT+="${WHAT:+ }$1"; shift ;;
  esac
done
case "$LOGS" in ''|*[!0-9]*) echo "why: --logs takes a whole number" >&2; exit 2 ;; esac

# --- Parse L3 into one record per entry ------------------------------------------
# Fields (tab-separated): id decided type entities confidence supersedes source file text
FILES=()
for f in preferences system projects decisions; do
  [ -f "$MEM_DIR/$f.md" ] && FILES+=( "$MEM_DIR/$f.md" )
done

records=""
if [ ${#FILES[@]} -gt 0 ]; then
  records=$(awk '
    function flush() {
      if (id != "") {
        gsub(/\t/, " ", text); sub(/[[:space:]]*\[superseded by mem_[0-9a-f]+\][[:space:]]*$/, "", text)
        printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", id, f["decided"], f["entity_type"], f["entities"], f["confidence"], f["supersedes"], f["source"], fname, text
      }
      id = ""; text = ""; intext = 0; split("", f)
    }
    FNR == 1 { flush(); fname = FILENAME; sub(/^.*\//, "", fname) }
    /^- id:[[:space:]]*/ { flush(); id = $0; sub(/^- id:[[:space:]]*/, "", id); sub(/[[:space:]]+$/, "", id); next }
    id == "" { next }
    /^[^[:space:]]/ { flush(); next }
    intext && /^[[:space:]][[:space:]][[:space:]][[:space:]]+[^[:space:]]/ { l = $0; sub(/^[[:space:]]+/, "", l); text = text (text == "" ? "" : " ") l; next }
    /^[[:space:]][[:space:]]?[[:space:]]?[a-z_]+:/ {
      intext = 0; k = $0; sub(/^[[:space:]]+/, "", k); v = k; sub(/:.*/, "", k); sub(/^[a-z_]+:[[:space:]]*/, "", v)
      sub(/[[:space:]]+#.*$/, "", v); gsub(/^["\047]|["\047]$/, "", v)
      if (k == "text") { if (v == "|" || v == ">" || v == "") intext = 1; else text = v; next }
      f[k] = v; next
    }
    END { flush() }
  ' "${FILES[@]}")
fi

declare -A REC NEWER
while IFS=$'\t' read -r id decided type ents conf sup src file text; do
  [ -n "$id" ] || continue
  REC[$id]="$decided"$'\t'"$type"$'\t'"$ents"$'\t'"$conf"$'\t'"$sup"$'\t'"$src"$'\t'"$file"$'\t'"$text"
  [ -n "$sup" ] && NEWER[$sup]="$id"
done <<< "$records"

show() {  # show ID MARK
  local id="$1" mark="$2" decided type ents conf sup src file text
  IFS=$'\t' read -r decided type ents conf sup src file text <<< "${REC[$id]:-}"
  printf '  %s %s  %s  %s · %s%s\n' "$mark" "$id" "${decided:-undated}" "${type:-?}" "${conf:-?}" \
    "$( [ "$mark" = "○" ] && printf '  [superseded]' || true)"
  printf '      %s\n' "$text"
  [ -n "$src" ] && printf '      from %s\n' "$src"
  return 0
}

chain() {  # chain ID — newest version first, down to the oldest
  local id="$1" top="$1" guard=0
  while [ -n "${NEWER[$top]:-}" ] && [ $guard -lt 50 ]; do top="${NEWER[$top]}"; guard=$((guard + 1)); done
  printf '%s' "$top"
  id="$top"; guard=0
  while :; do
    local sup; sup=$(printf '%s' "${REC[$id]:-}" | cut -f5)
    [ -n "$sup" ] && [ -n "${REC[$sup]:-}" ] && [ $guard -lt 50 ] || break
    printf ' %s' "$sup"; id="$sup"; guard=$((guard + 1))
  done
}

# --- No argument: the latest supersessions ---------------------------------------
if [ -z "$WHAT" ]; then
  n=0
  latest=$(for old in "${!NEWER[@]}"; do
    new="${NEWER[$old]}"
    [ -n "${REC[$new]:-}" ] || continue
    printf '%s\t%s\t%s\n' "$(printf '%s' "${REC[$new]:-}" | cut -f1)" "$new" "$old"
  done | sort -r | head -n 10)
  if [ -z "$latest" ]; then
    echo "No decision has replaced another yet. Ask about something: why.sh <entity | file | word | mem_id>"
    exit 1
  fi
  echo "Recent changes of mind (newest first):"
  while IFS=$'\t' read -r _ new old; do
    echo ""; show "$new" "●"; show "$old" "○"; n=$((n + 1))
  done <<< "$latest"
  exit 0
fi

# --- Match: id, entity, source, or text ------------------------------------------
lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
q=$(lc "$WHAT")
declare -A SEEN
heads=()
for id in "${!REC[@]}"; do
  IFS=$'\t' read -r _ _ ents _ _ src _ text <<< "${REC[$id]:-}"
  hay=$(lc "$id $ents $src $text")
  case "$hay" in *"$q"*) ;; *) continue ;; esac
  top=$(chain "$id"); top=${top%% *}
  [ -n "${SEEN[$top]:-}" ] && continue
  SEEN[$top]=1; heads+=( "$(printf '%s' "${REC[$top]:-}" | cut -f1)"$'\t'"$top" )
done

found=0
if [ ${#heads[@]} -gt 0 ]; then
  found=1
  printf 'Decisions about "%s" — %d in memory, newest first:\n' "$WHAT" "${#heads[@]}"
  while IFS=$'\t' read -r _ top; do
    echo ""
    first=1
    for id in $(chain "$top"); do
      if [ $first -eq 1 ]; then show "$id" "●"; first=0; else printf '      replaced ↓\n'; show "$id" "○"; fi
    done
  done < <(printf '%s\n' "${heads[@]}" | sort -r)
fi

# --- What the archived logs said around it ---------------------------------------
if [ "$LOGS" -gt 0 ] && [ -d "$ARTEFACTS/archive/features" ]; then
  hits=$(grep -iHF -- "$WHAT" "$ARTEFACTS"/archive/features/*/handoff-log.md 2>/dev/null \
         | grep -E ':(Result|Why)[[:space:]]*:' | tail -n "$LOGS" || true)
  if [ -n "$hits" ]; then
    found=1
    echo ""
    echo "In archived handoff-logs:"
    while IFS= read -r h; do
      f=${h%%:*}; line=${h#*:}; feat=${f%/handoff-log.md}; feat=${feat##*/}
      printf '  %s  %s\n' "$feat" "$line"
    done <<< "$hits"
  fi
fi

if [ $found -eq 0 ]; then
  echo "Nothing recorded about \"$WHAT\" in curated memory or archived logs."
  echo "Try a broader word, or: memory/tools/search.sh \"$WHAT\" (searches every layer)."
  exit 1
fi
